# ---- --when-done: a session to tell once the entry has finished, never on the phone's say ----
# <id>.whendone (the session name and the run limit at ask), <id>.whendone.fired (`fired` or `gave up`, with a second
# line giving the redacted reason for a bad record, created once: whoever fails to create it does nothing),
# <id>.whendone.log (only the redacted output of the user's tell_command) and
# <id>.whendone.rc (the exit code, `stopped <seconds>`, or `logged` / `not logged` when tell_command is unset). The only
# thing the asker supplies is the session name, checked again when it fires. The message is pocket's own.
when_done_problem() {  # session name; prints the reason and returns 0 when it may not be used
  [ -n "$1" ] || { echo "is empty"; return 0; }
  [[ $1 =~ $WHEN_DONE_RE ]] || { echo "must be a session name: 1 to 80 letters, digits or . _ : @ -, starting with a letter or digit"; return 0; }
  return 1
}
# ask only: a name must match tell_names, the user's pattern for the names their tell program takes (empty: no check). The
# pattern is matched as written and the whole match compared with the name, since wrapping it in ^(...)$ would make a
# pattern like a)|(b valid. The tell program is never run to find out. Delivery doesn't check it again, so a later change
# of the pattern never stops a tell that is already queued.
tell_names_problem() {  # session name; prints the reason and returns 0 when tell_names refuses it
  [ -n "$cfg_tell_names" ] || return 1
  local rc
  { [[ $1 =~ $cfg_tell_names ]]; } 2>/dev/null; rc=$?
  if [ "$rc" -eq 2 ]; then echo "tell_names in your config is not a valid pattern"; return 0; fi
  if [ "$rc" -ne 0 ] || [ "${BASH_REMATCH[0]}" != "$1" ]; then echo "$1 does not match tell_names in your config"; return 0; fi
  return 1
}
# Runs a function on its own: its own process group and no standard or spare descriptor of the caller's, so nothing that
# reads pocket's output waits for it. PIPE goes back to its default, since ask ignores it.
detach() {
  # Save stderr on a descriptor the job closes. A group redirection would save it on a hidden descriptor the job inherits.
  exec 9>&2 2>/dev/null
  set -m
  ( trap - PIPE; flush_unread; "$@" ) < /dev/null > /dev/null 2>&1 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&- &
  disown $! 2>/dev/null
  set +m
  exec 2>&9 9>&-
}
mtime_of() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }
# A record pocket can trust to read: a plain file of the user's own, not a link to one.
whendone_readable() { [ -f "$RUN_DIR/$1.whendone" ] && [ ! -L "$RUN_DIR/$1.whendone" ] && test -O "$RUN_DIR/$1.whendone"; }
whendone_limit() {  # id; the run limit recorded at ask, else the configured one
  local v=''
  ! whendone_readable "$1" || v=$(sed -n 2p "$RUN_DIR/$1.whendone")
  [[ $v =~ ^[1-9][0-9]{0,8}$ ]] || v=$LIMIT
  echo "$v"
}
# When a waiter stops waiting: MAX_AGE, the run limit and a minute after the entry was queued; for a run that started, at
# least a minute after its own end too.
whendone_give_up() {  # id fallback-created
  local created started limit grace extra until end
  created=$(meta_get "$1" created)
  [[ $created =~ ^[0-9]{1,12}$ ]] || created=$2
  limit=$(whendone_limit "$1")
  until=$(( 10#$created + MAX_AGE + limit + 60 ))
  if read -r started limit grace extra 2>/dev/null < "$RUN_DIR/$1.started" &&
      [[ $started =~ ^[0-9]{1,12}$ && $limit =~ ^[1-9][0-9]{0,8}$ && $grace =~ ^[1-9][0-9]{0,8}$ && -z $extra ]]; then
    end=$(( 10#$started + limit + grace + WAIT_SETTLE + 60 ))
    [ "$end" -le "$until" ] || until=$end
  fi
  echo "$until"
}
# The once: noclobber opens with O_EXCL, as take_lock's plain path does. A bad record's reason is written before the link,
# so the claim and its reason become visible together.
whendone_claim() {  # id word [reason]
  if [ "$#" -eq 2 ]; then
    ( set -C; printf '%s\n' "$2" > "$RUN_DIR/$1.whendone.fired" ) 2>/dev/null
    return
  fi
  local reason tmp target=$RUN_DIR/$1.whendone.fired rc=1
  reason=$(printf '%s\n' "$3" | redact)
  [ -n "$reason" ] || return 1
  tmp=$(mktemp "$RUN_DIR/tmp.XXXXXX") || return 1
  # Refuse a directory at the claim name so ln cannot create a file inside it.
  if ( printf '%s\n%s\n' "$2" "$reason" > "$tmp" ) 2>/dev/null &&
     [ ! -d "$target" ] && ln "$tmp" "$target" 2>/dev/null; then rc=0; fi
  rm -f -- "$tmp"
  return "$rc"
}
whendone_waiter() {  # id
  local id=$1 born rc until look
  unset SSH_ORIGINAL_COMMAND SSH_CONNECTION SSH_CLIENT SSH_TTY BASH_ENV
  born=$(date +%s)
  while :; do
    # in stretches of 10 s, so a run that started since, or an edited record, moves the deadline
    until=$(whendone_give_up "$id" "$born"); look=$(( $(date +%s) + 10 ))
    [ "$until" -le "$look" ] || until=$look
    wait_finished "$id" "$until"; rc=$?
    case $rc in
      0) whendone_fire "$id" "$WAITED_ST" "$WAITED_CODE"; return ;;
      124)
         [ "$(whendone_give_up "$id" "$born")" -gt "$(date +%s)" ] || { whendone_claim "$id" 'gave up'; return; } ;;
      *) return ;;
    esac
  done
}
# For a waiter that died (a reboot, a logout): every ask and result from a shell starts one of these.
# debt: an asker who never runs pocket again after a reboot never hears, and each call reads the whole run folder once;
# the upgrade is a launchd or systemd timer.
whendone_catch_up() {
  [ -z "${SSH_ORIGINAL_COMMAND+x}" ] || return 0   # never on the device's say
  unset SSH_CONNECTION SSH_CLIENT SSH_TTY BASH_ENV
  local f id created now
  set +f
  for f in "$RUN_DIR"/*.whendone; do
    id=${f##*/}; id=${id%.whendone}
    [[ $id =~ ^[0-9a-f]{8}$ ]] || continue
    [ ! -e "$RUN_DIR/$id.whendone.fired" ] || continue
    created=$(meta_get "$id" created); now=$(date +%s)
    [[ $created =~ ^[0-9]{1,12}$ ]] || continue
    [ $(( now - 10#$created )) -lt $(( MAX_AGE + $(whendone_limit "$id") + 86400 )) ] || continue
    finished_code "$id" > /dev/null || continue
    ! wait_finished "$id" "$now" || whendone_fire "$id" "$WAITED_ST" "$WAITED_CODE"
  done
}
whendone_fire() {  # id status code
  local id=$1 st=$2 code=$3 record=$RUN_DIR/$1.whendone log=$RUN_DIR/$1.whendone.log
  local session='' limit='' extra='' problem='' ending item msg account_home account_user work pid reader watchdog rc result _
  if ! whendone_readable "$id"; then
    problem="its record is not a plain file of yours"
  else
    { IFS= read -r session; IFS= read -r limit; IFS= read -r extra; } < "$record"
    if [ -n "$extra" ]; then problem="its record is from an older pocket"
    elif ! [[ $limit =~ ^[1-9][0-9]{0,8}$ ]]; then problem="its record was changed after ask wrote it"
    else problem=$(when_done_problem "$session") && problem="the session name $problem"; fi
  fi
  if [ -n "$problem" ]; then
    whendone_claim "$id" 'gave up' "$problem"
    return 0
  fi
  case $st in
    running) ending='cut-short' ;;
    done|failed|skipped|withdrawn|superseded|refused|expired) ending=$st ;;
    *) ending=unknown ;;
  esac
  item=$(meta_get "$id" item); [[ $item =~ ^[a-z0-9][a-z0-9-]{0,80}$ ]] || item='?'
  msg="pocket $id ($item): $ending, exit $code"
  if [ -z "$cfg_tell_command" ]; then   # the default: a line in tells.log and nothing else
    whendone_claim "$id" fired || return 0
    if tells_log_append "$session $msg"; then result=logged; else result='not logged'; fi
    echo "$result" > "$RUN_DIR/$id.whendone.rc.tmp" && mv "$RUN_DIR/$id.whendone.rc.tmp" "$RUN_DIR/$id.whendone.rc"
    return 0
  fi
  # set up before the claim: if this fails, a later catch-up can still tell
  account_home=$(_pocket_account_home) || return 0
  [ -d "$account_home" ] && [ -x "$account_home" ] || return 0
  account_user=$(/usr/bin/id -un) || return 0
  [ -n "$account_user" ] || return 0
  work=$(mktemp -d "$RUN_DIR/$id.wd.XXXXXX") || return 0
  mkfifo "$work/pipe" || { rm -rf "$work"; return 0; }
  whendone_claim "$id" fired || { rm -rf "$work"; return 0; }
  rm -f "$log"
  ( umask 077; set -C; : > "$log" ) || { rm -rf "$work"; return 0; }
  chmod 600 "$log"
  set -m                                            # the reader and the command each get their own process group
  # The output is redacted on its way to disk, so the raw text never has a file. One byte past the cap marks a cut; the
  # rest is read and thrown away, so the command never blocks on a full pipe.
  ( exec < "$work/pipe"
    head -c $(( MAX_RAW_KB * 1024 )) | redact | { head -c $(( MAX_OUT + 1 )) >> "$log"; cat > /dev/null; }
    cat > /dev/null ) 2> /dev/null &
  reader=$!
  ( umask "$CALLER_UMASK"
    cd -- "$account_home" || exit 1
    # The tell gets only the account's identity and run path, the starting shell's LC_ALL and TMPDIR, and the entry's fields.
    exec /usr/bin/env -i \
      ${CALLER_LC_ALL_SET:+"LC_ALL=$CALLER_LC_ALL"} ${TMPDIR+"TMPDIR=$TMPDIR"} \
      HOME="$account_home" PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$account_home/.local/bin" \
      USER="$account_user" LOGNAME="$account_user" \
      POCKET_ID="$id" POCKET_EXIT="$code" POCKET_ENDING="$ending" POCKET_ITEM="$item" POCKET_SESSION="$session" \
      "$cfg_tell_command" "$session" "$msg" ) < /dev/null > "$work/pipe" 2>&1 &
  pid=$!
  set +m
  # as a run's watchdog: a command that has already ended keeps its own exit code
  ( sleep "$WD_LIMIT"; kill -0 "$pid" 2>/dev/null || exit 0
    case $(ps -o stat= -p "$pid" 2>/dev/null) in
      Z*) exit 0 ;;
      '') kill -0 "$pid" 2>/dev/null || exit 0 ;;
    esac
    : > "$work/timedout"; kill -TERM -- "-$pid" 2>/dev/null; sleep "$GRACE"; kill -KILL -- "-$pid" 2>/dev/null ) 2>/dev/null &
  watchdog=$!
  disown "$watchdog" 2>/dev/null
  { wait "$pid"; rc=$?; } 2>/dev/null
  pkill -P "$watchdog" 2>/dev/null; kill "$watchdog" 2>/dev/null
  kill -KILL -- "-$pid" 2>/dev/null                 # anything the command left behind
  for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$reader" 2>/dev/null || break; sleep 0.1; done
  { kill -KILL -- "-$reader"; wait "$reader"; } 2>/dev/null
  if [ "$(wc -c < "$log" | tr -d ' ')" -gt "$MAX_OUT" ]; then
    ( umask 077; { head -c "$MAX_OUT" "$log"; printf '\n[output cut at %s KB]\n' $(( MAX_OUT / 1024 )); } > "$work/cut" ) && mv "$work/cut" "$log"
  fi
  if [ -e "$work/timedout" ]; then result="stopped $WD_LIMIT"; else result=$rc; fi
  echo "$result" > "$work/rc" && mv "$work/rc" "$RUN_DIR/$id.whendone.rc"
  rm -rf "$work"
}
# The default delivery: one line, `<UTC time> <session> <message>`, in tells.log. Made private like taps.log; only a
# missing file or a plain file of yours is written to.
# debt: tells.log is never rolled; add the tap log's roll if it grows past a few MB.
tells_log_append() {  # text
  local now
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ) || return 1
  if [ -e "$TELL_LOG" ] || [ -L "$TELL_LOG" ]; then plain_file "$TELL_LOG" && test -O "$TELL_LOG" || return 1; fi
  ( umask 077; printf '%s %s\n' "$now" "$1" >> "$TELL_LOG" ) 2>/dev/null || return 1
  chmod go-rwx "$TELL_LOG" 2>/dev/null
  return 0
}
# The one line `result` adds for an entry with --when-done.
whendone_line() {  # id
  local rc='' word='' reason='' since
  [ -e "$RUN_DIR/$1.whendone" ] || [ -L "$RUN_DIR/$1.whendone" ] || return 0
  ! [ -f "$RUN_DIR/$1.whendone.rc" ] || rc=$(cat "$RUN_DIR/$1.whendone.rc")
  if [[ $rc =~ ^stopped\ ([0-9]{1,9})$ ]]; then echo "when-done: stopped after ${BASH_REMATCH[1]} s"
  elif [ "$rc" = logged ]; then echo "when-done: written to tells.log"
  elif [ "$rc" = 'not logged' ]; then echo "when-done: could not write tells.log"
  elif [[ $rc =~ ^[0-9]{1,3}$ ]]; then
    reason=
    # a refused delivery says why: the last line of the tell program's redacted output, cleaned and cut (not on exit 0)
    if [ "$rc" != 0 ] && plain_file "$RUN_DIR/$1.whendone.log"; then
      reason=$(grep -v '^[[:space:]]*$' "$RUN_DIR/$1.whendone.log" | tail -n 1 | head -c 200 | tr -d '[:cntrl:]' | clean_text cut)
    fi
    echo "when-done: ran, exit $rc${reason:+: $reason}"
  elif [ ! -e "$RUN_DIR/$1.whendone.fired" ]; then echo "when-done: not run yet"
  else
    { IFS= read -r word; IFS= read -r reason; } 2>/dev/null < "$RUN_DIR/$1.whendone.fired"
    since=$(mtime_of "$RUN_DIR/$1.whendone.fired")
    if [ "$word" = 'gave up' ]; then printf '%s\n' "when-done: gave up${reason:+: $reason}"
    elif [[ $since =~ ^[0-9]+$ ]] && [ $(( $(date +%s) - since )) -lt $(( WD_LIMIT + GRACE + 10 )) ]; then echo "when-done: running"
    else echo "when-done: no result recorded"; fi      # a reboot or a kill took whoever was running it
  fi
}

