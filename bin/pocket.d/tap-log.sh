# ---- the tap log: one line in state_dir/taps.log for each run, skip, copy, lob, on and off from the device ----
# Time (UTC), verb, id, the first 12 of the entry's stored fingerprint (not the hash the device sent), one outcome word and
# the first field of SSH_CLIENT, with `-` for a field that doesn't apply or isn't valid: nothing the device sends is written
# unchecked, and no command text or output. It is written just before the tap's answer (log_before_answer), or for a run
# just before the command starts; an EXIT trap covers any other ending. A tap never fails or waits because of the log: it writes
# only to a regular file, made if missing, that is yours and that it has made private (mode bits only, not ACLs), ignores
# a failed write, and leaves a roll another tap holds to a later tap. Past
# TAP_LOG_MAX bytes the log is renamed taps-rolled-<UTC time>.log, and older rolled files are removed. It is a record, not
# proof: anything running as you can edit it.
TAP_LOG_MAX=262144     # bytes
TAP_LOCK_SLOT=60       # seconds; a roll takes far less, so a lock from two slots back was left by a tap that died
# Only these names are pocket's rolled files: a taps-rolled-mine.log you made is never read or removed.
TAP_ROLLED_GLOB='taps-rolled-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9][0-9][0-9][0-9][0-9]Z.log'
tap_verb='' tap_id='' tap_word='' tap_refusal=''
tap_outcome() {  # exit code; prints the outcome word. A word the tap set wins; else the refusal it gave says it
  if [ -n "$tap_word" ]; then printf '%s' "$tap_word"; return; fi
  case $tap_refusal in
    '') if [ "$1" -eq 2 ]; then printf bad-request; else printf refused; fi ;;   # refuse: the wrong words for the verb
    'not an id'|'not a hash') printf bad-request ;;
    "$NO_ENTRY") printf no-entry ;;
    "$EXPIRED") printf expired ;;
    "$CHANGED"|"$UNCHECKABLE") printf changed ;;
    'This request was withdrawn by '*) printf withdrawn ;;
    'This request was replaced by '*) printf superseded ;;
    'the hash does not match the text on file') printf hash-mismatch ;;
    'This request is being withdrawn or replaced'*) printf busy ;;
    *) printf refused ;;
  esac
}
plain_file() { [ -f "$1" ] && [ ! -L "$1" ]; }
# taps.log is yours and no one else's: owned by you (test -O, which tests can stub), and its mode, as ls shows it, has
# nothing for the group or others. If it has, chmod takes those bits off and the mode is looked at again: chmod's exit
# code alone isn't trusted, as a file system that ignores modes says 0 and an append-only file fails even when private.
# A log pocket can't make private gets no line, and isn't rolled.
tap_log_mode_private() {  # -???------ (a trailing @, + or . for extended attributes, an ACL or a security context is fine)
  local mode
  mode=$(ls -ld -- "$TAP_LOG" 2>/dev/null) || return 1
  case $mode in -???------*) return 0 ;; esac
  return 1
}
tap_log_private() {
  plain_file "$TAP_LOG" && test -O "$TAP_LOG" || return 1
  tap_log_mode_private && return 0
  chmod -- go-rwx "$TAP_LOG" 2>/dev/null   # its exit code doesn't say: the look after does
  tap_log_mode_private
}
# The roll lock is taps.roll.<slot>.lock, a slot being TAP_LOCK_SLOT seconds of the clock, and a roll holds two: its own
# slot's and the next's. Any two taps whose clocks read within a slot of each other want the same name, and link gives
# it to one. No tap removes a lock to get past it: a crash's locks just stop being in the way two slots later, and each
# roll tidies away those named two or more slots before its own, which no tap can take any more, along with temp files
# a killed tap left: only names in exactly the form a tap makes (taps.roll.<slot>.lock, taps.roll.<slot>.tmp.XXXXXX),
# and only empty regular files, never a symlink, so a file of yours that looks like one stays. Each lock is published
# with a hard link, as take_lock's ending lock is: link never opens its target, so a FIFO, directory or symlink already
# there makes it fail at once, where noclobber's create would open a FIFO and wait.
tap_roll_take() {  # slot
  local tmp rc=1
  tmp=$(mktemp "$STATE_DIR/taps.roll.$1.tmp.XXXXXX") || return 1   # the slot in its name, so a killed tap's is tidied too
  if link "$tmp" "$STATE_DIR/taps.roll.$1.lock" 2>/dev/null; then rc=0; fi
  rm -f -- "$tmp"
  return "$rc"
}
tap_roll_lock() {  # prints the slot when this tap holds the roll lock; never waits
  local now slot
  now=$(date +%s) && [[ $now =~ ^[0-9]{1,12}$ ]] || return 1
  slot=$(( 10#$now / TAP_LOCK_SLOT ))
  tap_roll_take "$slot" || return 1
  if tap_roll_take $(( slot + 1 )); then echo "$slot"; return 0; fi
  tap_roll_rm "$STATE_DIR/taps.roll.$slot.lock"   # this tap's own: it just made it
  return 1
}
tap_roll_rm() { if plain_file "$1" && [ ! -s "$1" ]; then rm -f -- "$1"; fi; }   # a lock or temp file is empty
tap_roll_unlock() {  # slot: drops this tap's two locks, and any lock or temp file left two or more slots back
  local f k files
  tap_roll_rm "$STATE_DIR/taps.roll.$1.lock"; tap_roll_rm "$STATE_DIR/taps.roll.$(( $1 + 1 )).lock"
  set +f; files=("$STATE_DIR"/taps.roll.[0-9]*); set -f
  for f in "${files[@]}"; do
    [[ ${f##*/} =~ ^taps\.roll\.(0|[1-9][0-9]{0,10})\.(lock|tmp\.[A-Za-z0-9]{6})$ ]] || continue
    k=$(( 10#${BASH_REMATCH[1]} ))
    if [ "$k" -le $(( $1 - 2 )) ]; then tap_roll_rm "$f"; fi   # no tap can take a name that far back
  done
}
# Still holding the lock: its two slots haven't run out. A tap stopped that long (a sleep, SIGSTOP) leaves the roll to a
# later tap, which may have rolled already, rather than rename a short new log over a full one's place.
tap_roll_held() {  # slot
  local now
  now=$(date +%s) && [[ $now =~ ^[0-9]{1,12}$ ]] && [ $(( 10#$now / TAP_LOCK_SLOT )) -le $(( $1 + 1 )) ]
}
tap_log_roll() {
  local rolled stamp f files slot
  plain_file "$TAP_LOG" && [ $(( $(wc -c < "$TAP_LOG") )) -ge "$TAP_LOG_MAX" ] || return 0
  slot=$(tap_roll_lock) || return 0
  # again under the lock: another tap may have rolled it a moment ago
  if plain_file "$TAP_LOG" && [ $(( $(wc -c < "$TAP_LOG") )) -ge "$TAP_LOG_MAX" ]; then
    stamp=$(date -u +%Y-%m-%dT%H%M%SZ) || stamp=''
    rolled=$STATE_DIR/taps-rolled-$stamp.log
    # The rolled files this roll removes are chosen now, before the rename: one that another tap rolls while this one
    # is stopped after its rename is never in the list.
    set +f
    # shellcheck disable=SC2206 # the unquoted glob is the point: it lists the rolled logs
    files=("$STATE_DIR"/$TAP_ROLLED_GLOB); set -f
    # no time, no roll: any other name would be one that log never reads and no roll removes
    if [[ $stamp =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}Z$ ]] && [ ! -e "$rolled" ] && [ ! -L "$rolled" ] &&
       tap_log_private && tap_roll_held "$slot" && mv -f -- "$TAP_LOG" "$rolled"; then
      # Only a full log's roll removes the others, a second guard beside the list: a tap stopped between its last look at
      # the clock and the mv may have renamed the new, short log of a tap that rolled meanwhile.
      if plain_file "$rolled" && [ $(( $(wc -c < "$rolled") )) -ge "$TAP_LOG_MAX" ]; then
        for f in "${files[@]}"; do
          if [ "$f" != "$rolled" ] && plain_file "$f"; then rm -f -- "$f"; fi
        done
      fi
    fi
  fi
  tap_roll_unlock "$slot"
}
# The line goes only to a regular file pocket has made private. A missing one is made first, empty (under umask 077), and
# looked at like any other: a disk that ignores permissions gets an empty log and no line. A roll
# moves the log from one to the other, so a look that finds neither looks again: another tap may have rolled it, or
# started the new one, between two looks.
tap_log_writable() {
  local _
  for _ in 1 2 3; do
    if plain_file "$TAP_LOG"; then tap_log_private && return 0
    elif [ ! -e "$TAP_LOG" ] && [ ! -L "$TAP_LOG" ]; then
      : >> "$TAP_LOG"
      tap_log_private && return 0
    fi
  done
  return 1
}
tap_log_write() {  # exit code
  local id=- fp=- addr word now
  flush_unread                                     # a write that failed before this (a full disk) must not end up in the line
  word=$(tap_outcome "$1")
  if [[ $tap_id =~ ^[0-9a-f]{8}$ ]]; then
    id=$tap_id
    if [ "$tap_verb" != lob ] && plain_file "$RUN_DIR/$id.meta"; then fp=$(fingerprint_of "$id"); fp=${fp:0:12}; fi
    [ -n "$fp" ] || fp=-
  fi
  addr=${SSH_CLIENT-}; addr=${addr%% *}
  [[ $addr =~ ^[0-9A-Fa-f.:]{1,45}$ ]] || addr=-
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ) || return 0
  [ -d "$STATE_DIR" ] || { mkdir -p "$STATE_DIR" && chmod 700 "$STATE_DIR"; } || return 0
  tap_log_roll
  if tap_log_writable; then
    printf '%s %s %s %s %s %s\n' "$now" "$tap_verb" "$id" "$fp" "$word" "$addr" >> "$TAP_LOG" || flush_unread   # one short write: two taps leave two whole lines; a failed one must not end up in the answer
  fi
}
# Writes the tap's line now, once: whichever comes first of a run's start, the answer and the EXIT trap.
tap_log_now() {  # exit code
  [ -n "$tap_verb" ] || return 0
  trap - EXIT
  tap_log_write "$1" > /dev/null 2>&1 7>&- 8<&-   # nothing it starts may hold the run's raw output
  tap_verb=''
}
tap_logged() {  # the EXIT trap: the tap keeps its own exit code
  local rc=$?
  tap_log_now "$rc"
  exit "$rc"
}

# log [n]: the last n lines, 20 by default, newest last: the newest rolled file, then taps.log. A roll between the two
# reads would hide lines, so it looks for the newest rolled file again after them, and reads both again if that changed.
newest_rolled() {  # prints its path, or nothing
  local f files rolled=''
  set +f
  # shellcheck disable=SC2206 # the unquoted glob is the point: it lists the rolled logs
  files=("$STATE_DIR"/$TAP_ROLLED_GLOB); set -f
  for f in "${files[@]}"; do if plain_file "$f"; then rolled=$f; fi; done   # the names sort by time
  printf '%s' "$rolled"
}
cat_log() { ! plain_file "$1" || cat -- "$1" 2>/dev/null || [ ! -e "$1" ] || cat -- "$1"; }   # quiet only for a file a roll just moved
verb_log() {
  local n=${1-20} rolled out _
  [[ $n =~ ^[1-9][0-9]{0,8}$ ]] || refuse "log takes: [n], a whole number above zero"
  for _ in 1 2 3; do
    rolled=$(newest_rolled)
    out=$( { [ -z "$rolled" ] || cat_log "$rolled"; cat_log "$TAP_LOG"; } | tr -d '\000-\010\013-\037\177' | tail -n "$n")   # no control bytes, as result shows output
    [ "$(newest_rolled)" != "$rolled" ] || break
  done
  if [ -z "$out" ]; then echo "no taps logged yet"; else printf '%s\n' "$out"; fi
}

