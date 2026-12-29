# ---- the flag: two lines, on or off, then the epoch seconds when it was set ----
set_flag() {
  mkdir -p "$STATE_DIR" || exit 1
  chmod 700 "$STATE_DIR" 2>/dev/null
  local tmp
  tmp=$(mktemp "$STATE_DIR/flag.XXXXXX") || exit 1
  printf '%s\n%s\n' "$1" "$(date +%s)" > "$tmp" && mv "$tmp" "$FLAG" || exit 1
}
verb_on() { set_flag on; tap_word=on; log_before_answer 0; echo "on 0s"; }
verb_off() { set_flag off; tap_word=off; log_before_answer 0; echo "off 0s"; }
verb_state() {
  local value set_at
  [ -r "$FLAG" ] || { echo none; return; }
  { read -r value; read -r set_at; } < "$FLAG"
  case $value in on|off) ;; *) echo none; return ;; esac
  case $set_at in ''|*[!0-9]*) echo none; return ;; esac
  echo "$value $(( $(date +%s) - set_at ))s"
}

# ---- where: is the user likely at this computer or on the phone? One line, `phone`, `here` or `unknown`, then why ----
# Two inputs: the flag (only a fresh `on` counts: under 4 hours old) and the keyboard and mouse idle time, which only
# ioreg gives (POCKET_IDLE_S replaces that read, for tests). Anything at the computer beats an `on` flag: input in the last
# 60 s means here. With no fresh `on` flag, 300 s of idle means phone. Nothing goes to stderr and it exits 0 on every path.
idle_seconds() {  # prints the idle time in whole seconds; 1 when there is no reading
  local s ns
  if [ -n "${POCKET_IDLE_S:-}" ]; then
    s=$POCKET_IDLE_S
  else
    command -v ioreg >/dev/null 2>&1 || return 1
    ns=$(ioreg -c IOHIDSystem 2>/dev/null | awk '/HIDIdleTime/ {print $NF; exit}')
    case $ns in ''|*[!0-9]*) return 1 ;; esac
    s=$((ns / 1000000000))
  fi
  case $s in ''|*[!0-9]*) return 1 ;; esac
  echo $((10#$s))
}
verb_where() {
  local value= set_at= flag= age=0 s
  if [ -f "$FLAG" ] && [ -r "$FLAG" ]; then
    { read -r value; read -r set_at; } < "$FLAG" 2>/dev/null
    case $set_at in
      ''|*[!0-9]*) ;;
      *) age=$(( $(date +%s) - 10#$set_at ))      # 10#: a leading zero is not octal
         if [ "$age" -ge 0 ] && [ "$age" -lt 14400 ] && [ "$value" = on ]; then flag=on; fi ;;
    esac
  fi
  if ! s=$(idle_seconds); then
    [ "$flag" = on ] && echo "phone flag on, idle unknown" || echo "unknown no idle reading"
  elif [ "$flag" = on ] && [ "$s" -lt 60 ]; then
    echo "here input ${s}s ago"
  elif [ "$flag" = on ]; then
    echo "phone flag on, set $((age / 60)) min ago"
  elif [ "$s" -ge 300 ]; then
    echo "phone idle $((s / 60)) min"
  else
    echo "here input ${s}s ago"
  fi
}

# ---- the run queue: <id>.cmd (the text, write-once) and <id>.meta (who, item, created, why, write-once),
# <id>.status, <id>.rc, <id>.out and <id>.reason (why run refused it) beside them, <id>.started (start epoch, LIMIT and GRACE), <id>.stopped (the run limit a run was stopped at), <id>.withdrawn (write-once: the why of a
# withdrawn entry, or the id that replaced a superseded one) and <id>.lock (one run or one end per entry) ----
need_id() { [[ $1 =~ ^[0-9a-f]{8}$ ]] || refuse_tap "not an id"; }
need_hash() { [[ $1 =~ ^[0-9a-f]{64}$ ]] || refuse_tap "not a hash"; }
HIDDEN='(hidden characters removed)'
GAPPED='(a long gap was removed)'
# does and why are shown on the card above the command, so a stored one holding a hidden character (queued before this
# check, or edited on disk) is replaced where it is read, and no printer can miss it.
meta_get() {
  local v
  v=$(sed -n "s/^$2 //p" "$RUN_DIR/$1.meta" | head -1)
  case $2 in why|does)
    if hidden_chars "$v"; then v=$HIDDEN; elif printf '%s' "$v" | gap_problem >/dev/null; then v=$GAPPED; fi ;;
  esac
  [ -z "$v" ] || printf '%s\n' "$v"
}
withdrawn_text() { local v; v=$(cat -- "$RUN_DIR/$1.withdrawn"); ! hidden_chars "$v" || v=$HIDDEN; printf '%s' "$v"; }
# Unicode that changes what a screen shows, or shows as nothing: C1 controls (U+0080-009F), soft hyphen (U+00AD),
# zero-width and bidi marks (U+200B-200F, U+061C), line and paragraph separators and bidi overrides (U+2028-202E), word
# joiner, bidi isolates and the deprecated format controls (U+2060-206F), the byte order mark (U+FEFF), the Hangul
# fillers (U+115F, U+1160, U+3164, U+FFA0), the tag characters and the rest of U+E0000-E0FFF (its variation selectors
# among them), the interlinear annotation marks (U+FFF9-FFFB), and Unicode's other default-ignorable code points: the
# combining grapheme joiner (U+034F), the Khmer inherent vowels (U+17B4, U+17B5), the Mongolian selectors and vowel
# separator (U+180B-180F), the variation selectors U+FE00-FE0D, the unassigned U+FFF0-FFF8, the shorthand format
# controls (U+1BCA0-1BCA3) and the musical formatting controls (U+1D173-1D17A). U+FE0E and U+FE0F, which pick text or emoji
# style in everyday emoji such as a warning sign, are allowed. Also the spaces that draw as a blank but are not one to
# the blank-line check or to bash, so a line of them looks empty while the next line runs: no-break and narrow no-break
# space (U+00A0, U+202F), the Ogham, typographic, math and ideographic spaces (U+1680, U+2000-200A, U+205F, U+3000) and
# the braille blank (U+2800). The one list, matched on the UTF-8 bytes under LC_ALL=C, so the locale sshd passes does
# not matter.
hidden_chars() {  # text; 0 when it holds one
  local LC_ALL=C
  case $1 in
    *$'\xc2'[$'\x80'-$'\x9f'$'\xa0'$'\xad']*|*$'\xd8\x9c'*|*$'\xe2\x80'[$'\x80'-$'\x8f'$'\xa8'-$'\xaf']*|*$'\xe2\x81'[$'\x9f'-$'\xaf']*|*$'\xef\xbb\xbf'*) return 0 ;;
    *$'\xe1\x85'[$'\x9f'$'\xa0']*|*$'\xe3\x85\xa4'*|*$'\xef\xbe\xa0'*|*$'\xf3\xa0'[$'\x80'-$'\xbf']*) return 0 ;;
    *$'\xe1\x9a\x80'*|*$'\xe3\x80\x80'*|*$'\xe2\xa0\x80'*) return 0 ;;
    *$'\xcd\x8f'*|*$'\xe1\x9e'[$'\xb4'$'\xb5']*|*$'\xe1\xa0'[$'\x8b'-$'\x8f']*|*$'\xef\xb8'[$'\x80'-$'\x8d']*) return 0 ;;
    *$'\xef\xbf'[$'\xb0'-$'\xbb']*|*$'\xf0\x9b\xb2'[$'\xa0'-$'\xa3']*|*$'\xf0\x9d\x85'[$'\xb3'-$'\xba']*) return 0 ;;
  esac
  return 1
}
# A handoff is an entry Go never runs: the phone copies it (copy) and opens the terminal app, and you run it yourself.
is_handoff() { [ "$(meta_get "$1" kind)" = handoff ]; }
buttons_of() { if is_handoff "$1"; then printf '%s' "$HANDOFF_BUTTONS"; else printf '%s' "$BUTTONS"; fi; }
# The queued fingerprint: ask writes `text <sha256 of the command's bytes>` as the first line of <id>.meta. Only line 1 is
# read, so a line in the asker's words can never stand in for it. A waiting entry or copied handoff whose text no longer
# matches it, or that has none, is refused by every verb that shows or uses the text; other handled entries show as before.
CHANGED="This request was changed after it was sent, so it won't run. Ask the session to send it again."
UNCHECKABLE="This request was queued by an older pocket, so it can't be checked. Ask the session to send it again."
fingerprint_of() {  # id; prints the stored fingerprint, or nothing when line 1 is not one
  local l
  IFS= read -r l < "$RUN_DIR/$1.meta" || true
  [[ $l =~ ^text\ ([0-9a-f]{64})$ ]] && printf '%s' "${BASH_REMATCH[1]}"
}
# check_waiting <id>: refuse a pending or handed entry whose raw bytes don't match its fingerprint.
# Keep that fingerprint in waiting_fp for read_text. The raw hash catches NUL bytes that bash drops.
check_waiting() {
  waiting_fp=
  case $(status_of "$1") in pending|handed) ;; *) return 0 ;; esac
  [ -f "$RUN_DIR/$1.cmd" ] && [ -f "$RUN_DIR/$1.meta" ] || refuse_tap "$NO_ENTRY"
  waiting_fp=$(fingerprint_of "$1")
  [ -n "$waiting_fp" ] || refuse_tap "$UNCHECKABLE"
  [ "$(sha < "$RUN_DIR/$1.cmd")" = "$waiting_fp" ] || refuse_tap "$CHANGED"   # cmd-read-ok
}
# Keep the trailing newlines (the x) and hash the text in memory even for a finished entry.
# Check those bytes against the same fingerprint in case the file changed between reads.
read_text() {  # id
  local waiting_fp=
  check_waiting "$1"
  text=$(cat -- "$RUN_DIR/$1.cmd"; printf x); text=${text%x}   # cmd-read-ok
  text_hash=$(printf '%s' "$text" | sha)
  [ -z "$waiting_fp" ] || [ "$text_hash" = "$waiting_fp" ] || refuse_tap "$CHANGED"
}
# The refusals a tap can reach are read on the phone, so they say what happened and what to do.
NO_ENTRY="Nothing to run: this request was a test, or it was already handled and cleared."
EXPIRED="This request expired (older than 4 hours). Ask the session to send it again."
entry_exists() { [ -f "$RUN_DIR/$1.cmd" ] && [ -f "$RUN_DIR/$1.meta" ] || refuse_tap "$NO_ENTRY"; }
# An entry its session took back reads the same from every tap: one sentence, then exit 2.
refuse_ended() {  # id status; returns when the status is not one of these
  case $2 in
    withdrawn)  refuse_tap "This request was withdrawn by the session that sent it." ;;
    superseded) refuse_tap "This request was replaced by a newer one ($(cat -- "$RUN_DIR/$1.withdrawn")); use that notification." ;;
  esac
}
# A wording check only: no process probe, status change or rerun. A damaged record leaves the answer uncertain.
run_past_end() {  # id; 0 strictly after start + the run's limit + grace
  local started limit grace extra
  if [ -f "$RUN_DIR/$1.started" ]; then
    read -r started limit grace extra < "$RUN_DIR/$1.started" || return 1
    [[ $started =~ ^[0-9]{1,12}$ && $limit =~ ^[1-9][0-9]{0,8}$ && $grace =~ ^[1-9][0-9]{0,8}$ && -z $extra ]] || return 1
  else
    started=$(stat -c %Y "$RUN_DIR/$1.status" 2>/dev/null || stat -f %m "$RUN_DIR/$1.status" 2>/dev/null) || return 1
    [[ $started =~ ^[0-9]{1,12}$ ]] || return 1
    limit=$LIMIT; grace=$GRACE
  fi
  [ "$(date +%s)" -gt "$((10#$started + 10#$limit + 10#$grace))" ]
}

# How a handled entry ended; 1 for any other status. The time is when the status was last written. A report on a live
# run says to tap later; a copied handoff's card and full view say when it was first copied.
handled_line() {  # id status [report]
  local at rc=''
  case $2 in done|failed|skipped|refused|running|handed) ;; *) return 1 ;; esac
  at=$(date -r "$RUN_DIR/$1.status" +%H:%M 2>/dev/null)
  case $2 in
    done|failed) [ -f "$RUN_DIR/$1.rc" ] && rc=", exit $(cat "$RUN_DIR/$1.rc")" ;;
  esac
  case $2 in
    running) if run_past_end "$1"; then printf 'Stopped at an unknown point: started at %s.' "$at"
             elif [ "${3-}" = report ]; then printf 'Still running: started at %s; tap again later for its result.' "$at"
             else printf 'Already handled: started at %s.' "$at"; fi ;;
    handed)  if is_handoff "$1" && [ "${3-}" != report ]; then printf 'Copied before at %s' "$at"
             else printf 'Already handled: handed off at %s.' "$at"; fi ;;
    *)       printf 'Already handled: %s at %s%s.' "$2" "$at" "$rc" ;;
  esac
}
# An entry that is no longer free to tap: run and skip report on stdout; copy refuses except for a handed handoff. Ended, expired and missing
# entries are refusals for every tap. The lock-lost pending fallback is a report too, without changing the entry.
handled_tap() {  # id report|refuse
  local st line
  st=$(status_of "$1")
  refuse_ended "$1" "$st"
  case $st in
    expired) refuse_tap "$EXPIRED" ;;
    missing) refuse_tap "$NO_ENTRY" ;;
  esac
  # An end can hold the lock before its final status is written. Its marker is published with the lock, so a losing
  # tap must not claim another tap handled it. Re-read first to prefer the finished withdrawal/replacement message.
  if { [ "$st" = pending ] || [ -z "$st" ]; } && [ -f "$RUN_DIR/$1.lock" ] &&
      [ "$(cat -- "$RUN_DIR/$1.lock" 2>/dev/null)" = ending ]; then
    refuse_ended "$1" "$(status_of "$1")"
    refuse_tap "This request is being withdrawn or replaced; tap again for its status."
  fi
  # any other status is still pending: another tap holds the lock and has not written how it ends
  case $st in done|failed|skipped|refused|running|handed) tap_word=already-$st ;; *) tap_word=busy ;; esac
  line=$(handled_line "$1" "$st" "$2") || line="Already handled: this request was tapped."
  [ "$2" = report ] || refuse_tap "$line"
  log_before_answer 0
  printf '%s\n' "$line"
  exit 0
}
report_handled() { handled_tap "$1" report; }
refuse_handled() { handled_tap "$1" refuse; }
# A pending entry older than MAX_AGE reads `expired`, and the status file is rewritten to say so, so the file and
# `pocket result` agree. Nothing sweeps: the first read of a stale entry marks it. A cancel in the Shortcut sends
# nothing here; the entry expires on its own.
status_of() {
  local st created
  st=$(cat -- "$RUN_DIR/$1.status" 2>/dev/null) || { echo missing; return; }
  if [ "$st" = pending ]; then
    created=$(meta_get "$1" created)
    if [[ $created =~ ^[0-9]+$ ]] && [ $(( $(date +%s) - created )) -gt "$MAX_AGE" ]; then
      echo expired > "$RUN_DIR/$1.status"; st=expired
    fi
  fi
  echo "$st"
}
# The verbs that show an entry's command refuse, and print none of it, once it has expired, been withdrawn or been replaced.
still_shown() {
  local st
  st=$(status_of "$1")
  [ "$st" != expired ] || refuse_tap "$EXPIRED"
  refuse_ended "$1" "$st"
}
# The lock is bash's own exclusive create (noclobber opens with O_EXCL), not mkdir: uutils' mkdir (Ubuntu 26.04's
# coreutils 0.10.0) exits 0 for both of two racing calls, so a double tap ran twice there. An entry locked by
# an older version has a .lock directory, which this create also refuses. An ending lock must contain its purpose
# from the instant it exists: prepare that marker, then publish it with a same-directory hard link (no overwrite).
take_lock() {  # id [ending]
  local ending_tmp acquired
  if [ "${2-}" != ending ]; then
    ( set -C; : > "$RUN_DIR/$1.lock" ) 2>/dev/null
    return
  fi
  ending_tmp=$(mktemp "$RUN_DIR/ending.XXXXXX") || return 1
  if ! printf '%s\n' ending > "$ending_tmp"; then rm -f "$ending_tmp"; return 1; fi
  # link always uses the exact target; an existing file, directory or symlink makes acquisition fail.
  if link "$ending_tmp" "$RUN_DIR/$1.lock" 2>/dev/null; then acquired=0; else acquired=1; fi
  rm -f "$ending_tmp"
  return "$acquired"
}

# Saves how a tap ended the entry it holds the lock on: whole or not at all, so a full disk leaves the old status, not an
# empty one. The subshell keeps a failed write's text out of this shell's buffer (bash 3.2 would print it later).
save_status() {  # id status
  local tmp
  tmp=$(mktemp "$RUN_DIR/status.XXXXXX") || return 1
  if ( echo "$2" ) > "$tmp" && mv -f -- "$tmp" "$RUN_DIR/$1.status"; then return 0; fi
  rm -f -- "$tmp"
  return 1
}
# Skip and Copy, on an entry read as pending: take the lock and save the new status, or say that the tap didn't take
# effect and leave the entry free for the next one. No lock there after a failed try means it couldn't be made.
end_by_tap() {  # id status skip|copy report|refuse
  if take_lock "$1"; then
    [ "$(status_of "$1")" = pending ] || handled_tap "$1" "$4"
    save_status "$1" "$2" 2>/dev/null && return
    rm -f -- "$RUN_DIR/$1.lock"
  elif [ -e "$RUN_DIR/$1.lock" ] || [ -L "$RUN_DIR/$1.lock" ] || [ "$(status_of "$1")" != pending ]; then
    handled_tap "$1" "$4"
  fi
  tap_word=failed
  refuse_tap "could not save the $3; the entry is still waiting"
}

# Ending an entry from a shell, for `withdraw` and `ask --replaces`: the one path both take. take_pending takes the entry's
# lock only for a pending entry that this --who queued, and exits 1 otherwise; end_entry then writes how it ended.
only_pending() {  # id what-did-not-happen prefix
  local st
  st=$(status_of "$1")
  [ "$st" = pending ] || refuse_end "$3$1 is $st, not pending: $2"
}
take_pending() {  # id who what-did-not-happen prefix
  local asker prefix=$4
  if [ -f "$RUN_DIR/$1.meta" ]; then
    asker=$(meta_get "$1" who)
    [ "$asker" = "$2" ] || refuse_end "$prefix$1 was queued by another session, not $2: $3"
  fi
  only_pending "$1" "$3" "$prefix"
  if ! take_lock "$1" ending; then
    only_pending "$1" "$3" "$prefix"             # it ended meanwhile: say how
    refuse_end "$prefix$1 is being handled right now: $3"
  fi
  only_pending "$1" "$3" "$prefix"
}
# The text first, so whoever reads the status finds it.
end_entry() {  # id status text
  printf '%s\n' "$3" > "$RUN_DIR/$1.withdrawn" && chmod 444 "$RUN_DIR/$1.withdrawn" && echo "$2" > "$RUN_DIR/$1.status"
}

# pocket withdraw <id> --who <who> [<why>]
verb_withdraw() {
  local id who why=${4:-}
  { [ $# -eq 3 ] || [ $# -eq 4 ]; } && [ "$2" = --who ] || refuse "withdraw takes: <id> --who <who> [<why>]"
  id=$1 who=$3
  need_id "$id"
  [[ $who =~ $WHO_RE ]] || refuse "withdraw: --who must be a session name"
  ! hidden_chars "$why" || refuse "withdraw: the why has an invisible or direction-changing Unicode character"
  [ ${#why} -le 200 ] && [[ $why != *[[:cntrl:]]* ]] || refuse "withdraw: the why must be one line of 200 characters at most"
  [ "$(status_of "$id")" != withdrawn ] || [ "$(meta_get "$id" who)" != "$who" ] || refuse_end "already withdrawn"
  if [ "$(status_of "$id")" = handed ] && is_handoff "$id"; then
    # Copy keeps its lock; only the session that queued this handoff may take it back.
    [ "$(meta_get "$id" who)" = "$who" ] || refuse_end "$id was queued by another session, not $who: nothing changed"
  else
    take_pending "$id" "$who" "nothing changed" ""
  fi
  end_entry "$id" withdrawn "$why" || refuse_end "could not write the entry $id"
  print_result "$id"
}

