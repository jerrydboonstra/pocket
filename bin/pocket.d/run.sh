verb_run() {
  local id=$1 given=$2 reason text text_hash created started work script_bash pid writer watchdog rc status timed cut _
  need_id "$id"
  # A Shortcut whose Go reaches a handoff (one from before handoffs, or one whose If could not branch) sends what hash
  # printed, "handoff", in the hash's place. A pending handoff's kind is checked before the hash, so it hears what to do,
  # not "not a hash"; a handled or expired one still says how it ended.
  if [ -f "$RUN_DIR/$id.meta" ] && is_handoff "$id"; then refuse_go_on_handoff "$id"; fi
  need_hash "$given"; entry_exists "$id"
  # again, now the entry is known to exist: one written after the check above must never reach the run below
  if is_handoff "$id"; then refuse_go_on_handoff "$id"; fi
  [ "$(status_of "$id")" = pending ] || report_handled "$id"     # status_of marks a stale entry expired before the age check below sees it
  created=$(meta_get "$id" created)
  [[ $created =~ ^[0-9]+$ ]] || refuse_tap "the entry has no creation time"
  [ $(( $(date +%s) - created )) -le "$MAX_AGE" ] || refuse_tap "$EXPIRED"
  read_text "$id"                                   # the bytes that are hashed are the bytes that run
  reason=$(printf '%s' "$text" | text_problem) && refuse_tap "$reason"
  reason=$(printf '%s' "$text" | blank_run_problem) && refuse_tap "$reason"
  reason=$(printf '%s' "$text" | gap_problem) && refuse_tap "$reason"
  [ "$text_hash" = "$given" ] || refuse_tap "the hash does not match the text on file"
  take_lock "$id" || report_handled "$id"
  [ "$(status_of "$id")" = pending ] || report_handled "$id"
  if reason=$(printf '%s' "$text" | deny_problem); then   # again here: the entry may have been edited since ask
    echo "$reason" > "$RUN_DIR/$id.reason"
    echo refused > "$RUN_DIR/$id.status"
    tap_word=refused
    log_before_answer 2
    print_result "$id"
    exit 2
  fi
  started=$(date +%s) || run_unprepared "$id"
  # bash's own error for a failed write goes nowhere: with the phone gone, printing it would kill pocket right here
  { printf '%s %s %s\n' "$started" "$LIMIT" "$GRACE" > "$RUN_DIR/$id.started"; } 2>/dev/null || run_unprepared "$id"
  echo running > "$RUN_DIR/$id.status"

  work=$(mktemp -d "$RUN_DIR/$id.work.XXXXXX") || run_unprepared "$id"
  script_bash=/opt/homebrew/bin/bash; [ -x "$script_bash" ] || script_bash=$(command -v bash)
  # BEGIN CHECKOUT TEST SEAM
  # tests/helpers/suite.sh marks its old bash this way, to stand in for a Mac without Homebrew's
  [ ! -e "$(command -v bash).no-homebrew" ] || script_bash=$(command -v bash)
  # END CHECKOUT TEST SEAM
  mkfifo "$work/pipe" || run_unprepared "$id"
  # The raw output is not yet redacted, so it never has a name while it holds anything: 7 writes it, 8 reads it, and the
  # name is gone before the command starts. The system frees it when the last holder ends, however that happens.
  { exec 7> "$work/raw" && exec 8< "$work/raw" && rm -f "$work/raw"; } 2>/dev/null || run_unprepared "$id"
  tap_word=started; tap_log_now 0                   # as late as it can be: nothing from here on keeps the command from starting
  set -m                                            # the writer and the command each get their own process group
  # The writer of the output file. The file-size limit is its alone, never the command's, whose files are not limited.
  # With SIGXFSZ ignored, a write past the limit fails: that marks the output cut, and the rest is read and thrown
  # away, so the command never blocks or gets SIGPIPE.
  ( ulimit -f "$MAX_RAW_KB"; trap '' XFSZ
    exec < "$work/pipe" 8<&-
    cat >&7 || : > "$work/cut"
    exec cat 7>&- ) > /dev/null 2>&1 &
  writer=$!
  ( exec 7>&- 8<&-
    cd "$HOME" || exit 1
    export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.local/bin"   # last: nothing that resolves today changes; tools you installed there are found
    # the command runs as from the caller's shell: its umask and locale, and none of the door's ssh session, so a
    # pocket it calls is a local call, not one read as from the device
    umask "$CALLER_UMASK"
    if [ -n "$CALLER_LC_ALL_SET" ]; then export LC_ALL=$CALLER_LC_ALL; else unset LC_ALL; fi
    unset SSH_ORIGINAL_COMMAND SSH_CONNECTION SSH_CLIENT SSH_TTY
    exec "$script_bash" -c "$text" ) < /dev/null > "$work/pipe" 2>&1 &   # the bytes in memory, hashed above; stdin is empty so no command can eat a later line
  pid=$!
  set +m
  echo "$pid" > "$RUN_DIR/$id.pgid"
  # At the limit the watchdog stands down only for a command that has already ended: gone, or a zombie that pocket has
  # not yet waited for (it was busy or held), so such a command keeps its own exit code. Anything else is marked and
  # stopped, a `ps` that says nothing included.
  ( exec 7>&- 8<&-
    sleep "$LIMIT"; kill -0 "$pid" 2>/dev/null || exit 0
    case $(ps -o stat= -p "$pid" 2>/dev/null) in
      Z*) exit 0 ;;
      '') kill -0 "$pid" 2>/dev/null || exit 0 ;;   # reaped between the two looks
    esac
    : > "$work/timedout"; kill -TERM -- "-$pid" 2>/dev/null; sleep "$GRACE"; kill -KILL -- "-$pid" 2>/dev/null ) 2>/dev/null &
  watchdog=$!
  disown "$watchdog" 2>/dev/null
  { wait "$pid"; rc=$?; } 2>/dev/null           # the shell reports a killed job on stderr; a timeout is not an error here
  pkill -P "$watchdog" 2>/dev/null; kill "$watchdog" 2>/dev/null
  kill -KILL -- "-$pid" 2>/dev/null                 # anything the command left behind
  # The writer ends by itself at end of file. A process that left the command's group may still hold the pipe, so give
  # it a second to take what is there and then stop it.
  for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$writer" 2>/dev/null || break; sleep 0.1; done
  { kill -KILL -- "-$writer"; wait "$writer"; } 2>/dev/null
  cut=no; [ -e "$work/cut" ] && cut=yes
  timed=no; [ -e "$work/timedout" ] && { timed=yes; rc=124; }
  if [ "$rc" -eq 0 ]; then status=done; else status=failed; fi
  { redact <&8 | head -c "$MAX_OUT"
    [ "$cut" = yes ] && printf '\n[output cut at %s MB]\n' $((MAX_RAW_KB / 1024))
    [ "$timed" = yes ] && printf '\n[stopped after %s seconds]\n' "$LIMIT"; } > "$RUN_DIR/$id.out"
  exec 7>&- 8<&-                                    # nothing started from here on can read the raw output
  echo "$rc" > "$RUN_DIR/$id.rc"
  [ "$timed" = no ] || echo "$LIMIT" > "$RUN_DIR/$id.stopped"   # before the status, so a reader never sees a stopped run as merely failed
  echo "$status" > "$RUN_DIR/$id.status"
  rm -rf "$work"
  [ "$timed" = no ] || notify_stopped "$id"
  print_result "$id"
}

# the one line that says a run was stopped at the limit
stopped_note() { printf 'stopped at the run limit (%s s), not finished: run it from a terminal' "$(cat "$RUN_DIR/$1.stopped")"; }

# What / Why / Do first (plain text: Show Result renders no markup), then the status, exit code and output set apart.
print_result() {  # id [status [when-done]]: with a status already read, it prints that reading
  local st what next
  if [ $# -ge 2 ]; then st=$2; else st=$(status_of "$1"); fi
  what=$st
  case $st in
    done|failed)  what="ran (exit $(cat "$RUN_DIR/$1.rc"))" ;;
  esac
  case $st in
    done|skipped|withdrawn) next="nothing" ;;
    superseded)   next="use the newer request ($(cat -- "$RUN_DIR/$1.withdrawn"))" ;;
    pending)      if is_handoff "$1"; then next="copy it from the card and run it yourself, or Skip"; else next="tap Go to run it, or Skip"; fi ;;
    handed)       what="handed off"; next="run it yourself, if you have not yet"
                  if is_handoff "$1"; then next="copy it again from the card and run it yourself, or withdraw it"; fi ;;
    running)      if run_past_end "$1"; then next="pocket was stopped before this run ended; whether the command finished is not known: check by hand"
                  else next="wait for it to finish"; fi ;;
    expired)      next="ask again if it is still needed" ;;
    *)            next="check the output below" ;;
  esac
  if [ -f "$RUN_DIR/$1.stopped" ]; then   # stopped at the run limit: not finished, whatever the command had done by then
    what="stopped at the limit (exit $(cat "$RUN_DIR/$1.rc"))"
    next=$(stopped_note "$1")
  fi
  printf 'What: %s on %s: %s\nWhy: %s\n' "$(meta_get "$1" who)" "$(meta_get "$1" item)" "$what" "$(meta_get "$1" why)"
  [ -f "$RUN_DIR/$1.reason" ] && echo "refused: $(cat "$RUN_DIR/$1.reason")"
  # the why of a withdrawn entry (no line when none was given), or the id that replaced it
  grep -qs . "$RUN_DIR/$1.withdrawn" && echo "$st: $(withdrawn_text "$1")"
  printf 'Do: %s\n\nstatus %s\n' "$next" "$st"
  [ -f "$RUN_DIR/$1.rc" ] && echo "exit $(cat "$RUN_DIR/$1.rc")"
  # cleaned here too: a record kept by an older pocket still holds what it was given
  [ -f "$RUN_DIR/$1.push" ] && printf '%s\n' "$(LC_ALL=C tr -d '[:cntrl:]' < "$RUN_DIR/$1.push" | clean_text)"
  # only `result` asks for it: the reports a tap sends the phone never name the asker's command
  [ "${3-}" != when-done ] || whendone_line "$1"
  # cleaned, as the full view: kept output must not move the cursor, recolour the screen or reorder what is read
  if [ -f "$RUN_DIR/$1.out" ]; then echo "--- output"; clean_text < "$RUN_DIR/$1.out"; fi
}
verb_result() {
  need_id "$1"; entry_exists "$1"; detach whendone_catch_up
  quiet_pipe print_result "$1" "$(status_of "$1")" when-done
}

# Whether an entry has finished: the one place that decides it. Prints the exit code a wait ends with and returns 0 once
# it has, returns 1 while it can still change, and 2 when the entry is gone. done and failed end with the command's own
# code (124 for a run stopped at the limit, as recorded); every other end, a copied handoff (pocket never learns how it
# went) and a status pocket doesn't know end with 125. A run still marked running past its start + limit + grace was cut
# short: it never ends by itself, so it counts as finished, with 125. An empty status is one being rewritten, not an end,
# unless the caller has seen it empty for more than WAIT_EMPTY seconds: then it is damaged, and ends as a status pocket
# doesn't know. Given a status already read, it decides from that reading. Reading a stale pending entry marks it expired
# (status_of), as every read does; nothing else is written.
WAIT_SETTLE=3          # seconds a wait gives a run past its end to write its result before it calls it cut short
WAIT_EMPTY=5           # seconds an empty status counts as one being rewritten (echo > leaves it empty for an instant)
finished_code() {  # id [status [seconds seen empty]]
  local st rc
  [ -f "$RUN_DIR/$1.cmd" ] && [ -f "$RUN_DIR/$1.meta" ] || return 2
  if [ $# -ge 2 ]; then st=$2; else st=$(status_of "$1"); fi
  case $st in
    missing) return 2 ;;
    pending) return 1 ;;
    '') # being rewritten (echo > truncates first), as handled_tap reads it, unless it has been empty that long
      [ "${3:-0}" -gt "$WAIT_EMPTY" ] || return 1
      echo 125 ;;
    running) run_past_end "$1" || return 1; echo 125 ;;
    done|failed)
      rc=$(cat "$RUN_DIR/$1.rc" 2>/dev/null)
      if [[ $rc =~ ^[0-9]{1,3}$ ]] && [ "$((10#$rc))" -le 255 ]; then echo "$((10#$rc))"; else echo 125; fi ;;
    *) echo 125 ;;
  esac
}
# The one wait: checks about once a second until the entry has finished. 0: finished, WAITED_ST the status read and
# WAITED_CODE finished_code's code; 124: the deadline (epoch seconds) passed first, WAITED_ST as it stands; 2: gone.
# It prints nothing, so `result --wait` and the --when-done waiter share it.
wait_finished() {  # id [deadline]
  local id=$1 deadline=${2-} st code fin settled=no late=no now empty_since='' empty_for
  while :; do
    # one reading of the status per look: the code and the printed result both come from it
    st=$(status_of "$id")
    # how long this wait has seen the status empty at every look: from its own looks, not the file's time
    empty_for=0
    if [ -z "$st" ]; then now=$(date +%s); empty_since=${empty_since:-$now}; empty_for=$(( now - empty_since )); else empty_since=''; fi
    code=$(finished_code "$id" "$st" "$empty_for"); fin=$?
    WAITED_ST=$st WAITED_CODE=$code
    case $fin in
      2) return 2 ;;
      0) # a run just past its end may be writing its result: give it a few seconds, once, then look again
         if [ "$settled" = no ] && [ "$st" = running ]; then settled=yes; sleep "$WAIT_SETTLE"; continue; fi
         return 0 ;;
    esac
    # -gt: the clock counts whole seconds, so -ge could give up up to a second early. An empty reading is most likely a
    # status being rewritten: rather than report it, look once more.
    if [ -n "$deadline" ] && [ "$(date +%s)" -gt "$deadline" ]; then
      if [ -n "$st" ] || [ "$late" = yes ]; then return 124; fi
      late=yes
    fi
    sleep 1
  done
}
# result <id> --wait [seconds]: waits until the entry has finished, then prints what result prints and exits with
# finished_code's code. With seconds, it gives up after that long: the result as it stands, exit 124.
verb_result_wait() {  # id [seconds]
  local id=$1 deadline='' rc
  need_id "$id"; entry_exists "$id"; detach whendone_catch_up
  if [ $# -ge 2 ]; then deadline=$(( $(date +%s) + 10#$2 )); fi
  wait_finished "$id" "$deadline"; rc=$?
  [ "$rc" -ne 2 ] || refuse_tap "$NO_ENTRY"
  [ "$rc" -ne 0 ] || detach whendone_catch_up
  quiet_pipe print_result "$id" "$WAITED_ST" when-done
  [ "$rc" -eq 124 ] || rc=$WAITED_CODE
  exit "$rc"
}

