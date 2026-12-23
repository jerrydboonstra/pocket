#!/usr/bin/env bash
# Tests for the tap log: one line in state_dir/taps.log for each run, skip, copy, on and off from the device, and
# `pocket log [n]` to read it. Run with:
#   bash tests/test-tap-log.sh
# The temp dir is short on purpose, as in test-run.sh: the secret filter refuses a long run of path characters.
# shellcheck disable=SC2010,SC2012,SC2016,SC2034,SC2086,SC2097,SC2098,SC2329 # test code: ls output is matched by name on purpose, and the single quotes, unquoted pid lists, stand-in functions and one-command assignments are the cases under test
set -u
export POCKET_NOTIFY=none
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX)
trap 'jobs -p | xargs kill 2>/dev/null; rm -rf "$T"' EXIT
export POCKET_STATE_DIR=$T/state POCKET_KILL_GRACE=1
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny
mkdir -p "$T/ran"
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
ADDR=203.0.113.9
tap() { SSH_ORIGINAL_COMMAND=$1 SSH_CLIENT="$ADDR 50022 22" SSH_CONNECTION="$ADDR 50022 198.51.100.1 22" "$pocket" --door; }
ask() { printf '%s' "$1" | "$pocket" ask --item log-item --who test:asker --why testing --does "a log test"; }   # prints the id
handoff() { printf '%s' "$1" | "$pocket" ask --item log-item --who test:asker --why testing --does "a log test" --handoff; }
hashof() { "$pocket" show "$1" | head -1 | cut -d' ' -f2; }
fp12() { sed -n '1s/^text //p' "$T/state/run/$1.meta" | cut -c1-12; }   # the stored fingerprint's first 12
age() {  # id seconds: make the entry that many seconds older
  local meta=$T/state/run/$1.meta created
  created=$(sed -n 's/^created //p' "$meta")
  chmod 600 "$meta"; sed "s/^created .*/created $(( created - $2 ))/" "$meta" > "$meta.new" && cat "$meta.new" > "$meta"; rm -f "$meta.new"
}
# an entry edited on disk, with the fingerprint written to match (as in test-run.sh), so a tap reaches the run's own checks
refp() { chmod u+w "$T/state/run/$1.meta"; { printf 'text %s\n' "$({ shasum -a 256 2>/dev/null || sha256sum; } < "$T/state/run/$1.cmd" | cut -d' ' -f1)"; sed 1d "$T/state/run/$1.meta"; } > "$T/meta.refp"; cat "$T/meta.refp" > "$T/state/run/$1.meta"; }
LOG=$T/state/taps.log
lines() { if [ -f "$LOG" ]; then wc -l < "$LOG" | tr -d ' '; else echo 0; fi; }
last() { tail -n 1 "$LOG" 2>/dev/null; }
# the line without its time, which is checked once on its own
lastf() { last | cut -d' ' -f2-; }
TIME_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z '
newer() {  # runs a tap and prints how many lines it added
  local before; before=$(lines); "$@" > /dev/null 2>&1; echo $(( $(lines) - before ))
}
rc_of() { "$@" > /dev/null 2>&1; echo $?; }

# ---- on and off ----
check "on from the device: exit 0" "$(rc_of tap on)" 0
check "on from the device: one line" "$(lastf)" "on - - on $ADDR"
check "the line starts with the time in UTC" "$(last | grep -cE "$TIME_RE")" 1
a=$(date -u +%Y-%m-%dT%H); TZ=Pacific/Kiritimati tap on > /dev/null; b=$(date -u +%Y-%m-%dT%H)
case $(last | cut -c1-13) in "$a"|"$b") utc=yes ;; *) utc="no: $(last)" ;; esac
check "the time is UTC, whatever the local zone" "$utc" yes
check "off from the device: one line" "$(newer tap off):$(lastf)" "1:off - - off $ADDR"
check "taps.log is readable only by its owner" "$(ls -l "$LOG" | cut -c1-10)" "-rw-------"
check "on typed in a shell writes nothing" "$(newer "$pocket" on)" 0
check "off typed in a shell writes nothing" "$(newer "$pocket" off)" 0

# ---- run ----
id=$(ask "tail -n 1 $T/state/taps.log > $T/ran/seen; echo marker-out-$$"$'\n'); h=$(hashof "$id")
out=$(tap "run $id $h" 2>&1); rc=$?
check "run: the tap's own exit code" "$rc" 0
check "run: one line, started" "$(lastf)" "run $id $(fp12 "$id") started $ADDR"
check "run: the line is there before the command starts" "$(cut -d' ' -f2- "$T/ran/seen")" "run $id $(fp12 "$id") started $ADDR"
check "run: the hash is the stored fingerprint's first 12" "$(last | cut -d' ' -f4 | grep -cE '^[0-9a-f]{12}$')" 1
check "run: one line only, the result after it adds none" "$(grep -c " $id " "$LOG")" 1
check "no command text or output in the log" "$(grep -c "marker-out\|ran/seen" "$LOG")" 0
check "run again: already-done, exit 0" "$(rc_of tap "run $id $h"):$(lastf)" "0:run $id $(fp12 "$id") already-done $ADDR"

id=$(ask $'exit 7\n'); h=$(hashof "$id")
check "a failed run is still logged started, exit 0 as before" "$(rc_of tap "run $id $h"):$(lastf)" "0:run $id $(fp12 "$id") started $ADDR"
check "run again: already-failed" "$(newer tap "run $id $h"):$(lastf)" "1:run $id $(fp12 "$id") already-failed $ADDR"

id=$(ask $'touch '"$T"$'/ran/mismatch\n')
check "a hash that doesn't match: exit 2" "$(rc_of tap "run $id $(printf '%064d' 0)")" 2
check "a hash that doesn't match: hash-mismatch" "$(lastf)" "run $id $(fp12 "$id") hash-mismatch $ADDR"
check "not a hash: bad-request, with the id it checked" "$(rc_of tap "run $id nothex"):$(lastf)" "2:run $id $(fp12 "$id") bad-request $ADDR"
check "not an id: bad-request, the id is -" "$(rc_of tap "run ZZ;rm $(printf '%064d' 0)"):$(lastf)" "2:run - - bad-request $ADDR"
check "a wrong count of words: bad-request" "$(rc_of tap "run $id"):$(lastf)" "2:run $id $(fp12 "$id") bad-request $ADDR"
check "a run that was refused leaves the entry waiting" "$("$pocket" result "$id" | grep '^status ')" "status pending"
check "an id with no entry: no-entry, hash -" "$(rc_of tap "run 0badc0de $(printf '%064d' 0)"):$(lastf)" "2:run 0badc0de - no-entry $ADDR"

id=$(ask $'touch '"$T"$'/ran/old\n'); h=$(hashof "$id"); age "$id" 14460
check "an expired entry: expired" "$(rc_of tap "run $id $h"):$(lastf)" "2:run $id $(fp12 "$id") expired $ADDR"

id=$(ask $'touch '"$T"$'/ran/edited\n'); h=$(hashof "$id"); chmod u+w "$T/state/run/$id.cmd"; printf 'touch %s/ran/other\n' "$T" > "$T/state/run/$id.cmd"
check "an entry changed on disk: changed" "$(rc_of tap "run $id $h"):$(lastf)" "2:run $id $(fp12 "$id") changed $ADDR"

id=$(ask $'touch '"$T"$'/ran/denied\n'); chmod u+w "$T/state/run/$id.cmd"; printf 'sudo rm %s/ran/denied\n' "$T" > "$T/state/run/$id.cmd"; refp "$id"
check "a command on the never-queue list at the tap: refused" "$(rc_of tap "run $id $(hashof "$id")"):$(lastf)" "2:run $id $(fp12 "$id") refused $ADDR"
check "then again: already-refused" "$(rc_of tap "run $id $(hashof "$id")"):$(lastf)" "0:run $id $(fp12 "$id") already-refused $ADDR"

id=$(ask $'touch '"$T"$'/ran/withdrawn\n'); h=$(hashof "$id"); "$pocket" withdraw "$id" --who test:asker > /dev/null
check "a withdrawn entry: withdrawn" "$(rc_of tap "run $id $h"):$(lastf)" "2:run $id $(fp12 "$id") withdrawn $ADDR"

old=$(ask $'touch '"$T"$'/ran/old2\n'); oh=$(hashof "$old")
new=$(printf 'touch %s/ran/new\n' "$T" | "$pocket" ask --item log-item --who test:asker --why testing --does "a log test" --replaces "$old")
check "a replaced entry: superseded" "$(rc_of tap "run $old $oh"):$(lastf)" "2:run $old $(fp12 "$old") superseded $ADDR"
"$pocket" withdraw "$new" --who test:asker > /dev/null

id=$(ask $'touch '"$T"$'/ran/held\n'); h=$(hashof "$id"); : > "$T/state/run/$id.lock"
check "another tap holds the entry: busy, exit 0 as before" "$(rc_of tap "run $id $h"):$(lastf)" "0:run $id $(fp12 "$id") busy $ADDR"
printf 'ending\n' > "$T/state/run/$id.lock"
check "a withdrawal holds the entry: busy" "$(rc_of tap "run $id $h"):$(lastf)" "2:run $id $(fp12 "$id") busy $ADDR"
rm -f "$T/state/run/$id.lock"

id=$(ask $'sleep 30\n'); h=$(hashof "$id"); echo running > "$T/state/run/$id.status"; printf '%s 30 1\n' "$(date +%s)" > "$T/state/run/$id.started"
check "a running entry: already-running" "$(rc_of tap "run $id $h"):$(lastf)" "0:run $id $(fp12 "$id") already-running $ADDR"

id=$(ask $'touch '"$T"$'/ran/unprepared\n'); h=$(hashof "$id"); mkdir "$T/state/run/$id.started"
check "a run pocket can't start: not-started, exit 1 as before" "$(rc_of tap "run $id $h"):$(lastf)" "1:run $id $(fp12 "$id") not-started $ADDR"
check "a run pocket can't start: the command didn't run" "$([ -e "$T/ran/unprepared" ] && echo ran || echo not)" not
check "a run pocket can't start: one line" "$(grep -c " $id " "$LOG")" 1

id=$(handoff $'echo handed\n')
check "Go on a handoff: refused" "$(rc_of tap "run $id handoff"):$(lastf)" "2:run $id $(fp12 "$id") refused $ADDR"

# ---- skip ----
id=$(ask $'touch '"$T"$'/ran/skipped\n')
check "skip: skipped, exit 0" "$(rc_of tap "skip $id"):$(lastf)" "0:skip $id $(fp12 "$id") skipped $ADDR"
check "skip again: already-skipped" "$(newer tap "skip $id"):$(lastf)" "1:skip $id $(fp12 "$id") already-skipped $ADDR"
check "skip with no entry: no-entry" "$(rc_of tap "skip 0badc0de"):$(lastf)" "2:skip 0badc0de - no-entry $ADDR"
check "skip with two ids: bad-request" "$(rc_of tap "skip $id $id"):$(lastf)" "2:skip $id $(fp12 "$id") bad-request $ADDR"

# ---- copy ----
id=$(handoff $'echo copy-me\n')
check "copy: copied, exit 0" "$(rc_of tap "copy $id"):$(lastf)" "0:copy $id $(fp12 "$id") copied $ADDR"
check "copy again: copied-again" "$(rc_of tap "copy $id"):$(lastf)" "0:copy $id $(fp12 "$id") copied-again $ADDR"
id2=$(ask $'echo not-a-handoff\n')
check "copy on an ask: refused" "$(rc_of tap "copy $id2"):$(lastf)" "2:copy $id2 $(fp12 "$id2") refused $ADDR"
id3=$(handoff $'echo skip-me\n'); tap "skip $id3" > /dev/null
check "copy on a skipped handoff: already-skipped, exit 2 as before" "$(rc_of tap "copy $id3"):$(lastf)" "2:copy $id3 $(fp12 "$id3") already-skipped $ADDR"

# ---- what writes nothing ----
id=$(ask $'echo read-only\n'); h=$(hashof "$id")
for c in state "show $id" "card $id" "full $id" "hash $id" "text $id"; do
  check "a read from the device writes nothing: ${c%% *}" "$(newer tap "$c")" 0
done
check "a verb pocket doesn't know writes nothing" "$(rc_of tap "nosuch $id"):$(newer tap "nosuch $id")" "2:0"
check "log from the device: exit 2, nothing written" "$(rc_of tap log):$(newer tap log)" "2:0"
check "control characters: nothing written" "$(newer tap "run $id"$'\t'"$h")" 0
check "no SSH_CLIENT: the address is -" "$(SSH_ORIGINAL_COMMAND=on env -u SSH_CLIENT "$pocket" --door > /dev/null 2>&1; lastf)" "on - - on -"
check "an address that isn't one is -" "$(SSH_ORIGINAL_COMMAND=on SSH_CLIENT='x;y 1 2' "$pocket" --door > /dev/null 2>&1; lastf)" "on - - on -"

# ---- a log that can't be written: the tap does exactly what it would have ----
mv "$LOG" "$T/saved.log"
mkdir "$LOG"
id=$(ask $'echo dir-case\n')
out=$(tap "run $id $(hashof "$id")" 2>&1); rc=$?
check "a directory at the log path: the run still runs, exit 0" "$rc:$("$pocket" result "$id" | grep '^status ')" "0:status done"
check "a directory at the log path: nothing written into it" "$(ls "$LOG" | wc -l | tr -d ' ')" 0
check "a directory at the log path: a refusal keeps its exit code" "$(rc_of tap "run $id nothex")" 2
rmdir "$LOG"
ln -s "$T/target.log" "$LOG"
check "a symlink at the log path: on still works" "$(rc_of tap on)" 0
check "a symlink at the log path: nothing written through it" "$([ -e "$T/target.log" ] && echo written || echo none)" none
rm -f "$LOG"
mkfifo "$LOG"
( tap off > /dev/null 2>&1; echo $? > "$T/fifo.rc" ) &
fifo_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -s "$T/fifo.rc" ] && break; sleep 0.25; done
check "a FIFO at the log path: the tap doesn't wait for a reader" "$(cat "$T/fifo.rc" 2>/dev/null)" 0
kill "$fifo_pid" 2>/dev/null; rm -f "$LOG"
mv "$T/saved.log" "$LOG"
chmod 400 "$LOG"
before=$(lines)
check "a log that can't be written: off still works" "$(rc_of tap off)" 0
check "a log that can't be written: no error on stderr" "$(tap off 2>&1 >/dev/null)" ""
check "a log that can't be written: unchanged" "$(lines)" "$before"
chmod 600 "$LOG"

# ---- a log others can read: made private before the line goes in ----
chmod 644 "$LOG"
check "a log others can read: on still works" "$(rc_of tap on)" 0
check "a log others can read: made private, then the line written" "$(ls -l "$LOG" | cut -c1-10):$(lastf)" "-rw-------:on - - on $ADDR"
chmod 606 "$LOG"
check "a log others can write: made private, then the line written" "$(newer tap off):$(ls -l "$LOG" | cut -c1-10)" "1:-rw-------"
chmod 444 "$LOG"; before=$(lines)
check "a read-only log others can read: made private, still read-only" "$(rc_of tap off):$(ls -l "$LOG" | cut -c1-10):$(lines)" "0:-r--------:$before"
chmod 600 "$LOG"
# a log pocket can't make private (chmod fails): the line is skipped, and the tap does exactly what it would have
mkdir -p "$T/nochmod"
cat > "$T/nochmod/chmod" <<'CHMOD'
#!/bin/bash
# chmod, failing for the tap log
case " $* " in *taps.log*) exit 1 ;; esac
exec /bin/chmod "$@"
CHMOD
/bin/chmod +x "$T/nochmod/chmod"
chmod 644 "$LOG"; before=$(lines)
check "a log pocket can't make private: off still works, nothing on stderr" "$(PATH="$T/nochmod:$PATH" tap off 2>&1 >/dev/null; echo "rc=$?")" "rc=0"
check "a log pocket can't make private: no line written" "$(lines)" "$before"
chmod 600 "$LOG"; before=$(lines)
check "a private log whose chmod would fail (append-only): the line is written" "$(PATH="$T/nochmod:$PATH" newer tap off)" 1
# a chmod that says 0 but changes nothing (a file system that ignores modes): the line is skipped
mkdir -p "$T/noopchmod"
cat > "$T/noopchmod/chmod" <<'CHMOD'
#!/bin/bash
# chmod, doing nothing for the tap log but saying it did
case " $* " in *taps.log*) exit 0 ;; esac
exec /bin/chmod "$@"
CHMOD
/bin/chmod +x "$T/noopchmod/chmod"
chmod 644 "$LOG"; before=$(lines)
check "a chmod that changes nothing: off still works" "$(PATH="$T/noopchmod:$PATH" rc_of tap off)" 0
check "a chmod that changes nothing: no line written" "$(lines)" "$before"
chmod 600 "$LOG"
# a log that isn't yours (test -O stubbed, as tests/unit-state-dir.sh does): the line is skipped
notmine() (
  STATE_DIR=$T/notmine RUN_DIR=$T/notmine/run TAP_LOG=$T/notmine/taps.log
  rm -rf "$STATE_DIR"; mkdir -p "$STATE_DIR"; printf 'an old line\n' > "$TAP_LOG"
  eval "$(sed -n '/^# ---- the tap log/,/^# log \[n\]/p' "$pocket")"
  test() { if [ "$1" = -O ]; then return 1; fi; builtin test "$@"; }
  tap_verb=on tap_word=on SSH_CLIENT="$ADDR 50022 22" tap_log_write 0 > /dev/null 2>&1
  cat "$TAP_LOG"
)
check "a log that isn't yours: no line written" "$(notmine)" "an old line"

# ---- the phone hangs up before the answer ----
# Both ends of the answer are closed before the tap starts, so its first write fails: with SIGPIPE as sshd leaves it (the
# write kills the tap) and with it ignored (the write fails and the tap goes on). Bash 3.2 keeps a failed write's text
# in its buffer, where it can end up in the log, so each line is compared whole.
cat > "$T/hangup.py" <<'PY'
import os, signal, subprocess, sys
how = signal.SIG_IGN if sys.argv[1] == "ignored" else signal.SIG_DFL
def closed():
    r, w = os.pipe()
    os.close(r)
    return w
subprocess.call(sys.argv[2:], stdin=subprocess.DEVNULL, stdout=closed(), stderr=closed(),
                preexec_fn=lambda: signal.signal(signal.SIGPIPE, how), restore_signals=False)
PY
hangup() { SSH_ORIGINAL_COMMAND=$2 SSH_CLIENT="$ADDR 50022 22" python3 "$T/hangup.py" "$1" "$pocket" --door; }
added() {  # default|ignored tap; prints every line the tap added, without the times
  local before; before=$(lines); hangup "$1" "$2"; tail -n "+$(( before + 1 ))" "$LOG" | cut -d' ' -f2- | tr '\n' '|'
}
for how in default ignored; do
  id=$(ask $'echo hangup-text\n')
  check "hung up, SIGPIPE $how: skip has its one line" "$(added $how "skip $id")" "skip $id $(fp12 "$id") skipped $ADDR|"
  check "hung up, SIGPIPE $how: skip took effect" "$("$pocket" result "$id" | grep '^status ')" "status skipped"
  check "hung up, SIGPIPE $how: skip again has its one line" "$(added $how "skip $id")" "skip $id $(fp12 "$id") already-skipped $ADDR|"
  id=$(handoff $'echo hangup-text\n')
  check "hung up, SIGPIPE $how: copy has its one line" "$(added $how "copy $id")" "copy $id $(fp12 "$id") copied $ADDR|"
  check "hung up, SIGPIPE $how: copy again has its one line" "$(added $how "copy $id")" "copy $id $(fp12 "$id") copied-again $ADDR|"
  check "hung up, SIGPIPE $how: on has its one line" "$(added $how on)" "on - - on $ADDR|"
  check "hung up, SIGPIPE $how: off has its one line" "$(added $how off)" "off - - off $ADDR|"
  check "hung up, SIGPIPE $how: a refusal has its one line" "$(added $how "skip 0badc0de")" "skip 0badc0de - no-entry $ADDR|"
  check "hung up, SIGPIPE $how: a bad request has its one line" "$(added $how "skip")" "skip - - bad-request $ADDR|"
  id=$(ask $'echo hangup-text\n'); chmod u+w "$T/state/run/$id.cmd"; printf 'sudo rm %s/ran/denied\n' "$T" > "$T/state/run/$id.cmd"; refp "$id"
  check "hung up, SIGPIPE $how: a refused run has its one line" "$(added $how "run $id $(hashof "$id")")" "run $id $(fp12 "$id") refused $ADDR|"
  id=$(ask $'echo hangup-text\n'); mkdir "$T/state/run/$id.started"
  check "hung up, SIGPIPE $how: a run pocket can't start has its one line" "$(added $how "run $id $(hashof "$id")")" "run $id $(fp12 "$id") not-started $ADDR|"
done
check "hung up: none of the answer is in the log" "$(grep -c 'hangup-text\|What:\|Why:' "$LOG")" 0

# ---- a status that can't be saved: the log and the answer say so, and the entry can still be tapped ----
# Two ways: the folder takes no new file (so not even the entry's lock can be made), and the lock can be made but the
# status can't be written (its file is read-only and a fake mv on PATH won't replace it).
mkdir -p "$T/nomv"
cat > "$T/nomv/mv" <<'MV'
#!/bin/bash
# mv, failing onto a status file
for a in "$@"; do :; done
case $a in *.status) echo "mv: no space" >&2; exit 1 ;; esac
exec /bin/mv "$@"
MV
chmod +x "$T/nomv/mv"
unsaved() {  # folder|file id tap; prints the exit code and the whole answer
  local out rc
  case $1 in
    folder) chmod 500 "$T/state/run"; out=$(tap "$3" 2>&1); rc=$?; chmod 700 "$T/state/run" ;;
    file) chmod 400 "$T/state/run/$2.status"; out=$(PATH="$T/nomv:$PATH" tap "$3" 2>&1); rc=$?; chmod 600 "$T/state/run/$2.status" ;;
  esac
  printf '%s:%s' "$rc" "$out"
}
for how in folder file; do
  id=$(ask $'echo unsaved\n'); before=$(lines)
  check "skip not saved ($how): the answer" "$(unsaved $how "$id" "skip $id")" "2:pocket: could not save the skip; the entry is still waiting"
  check "skip not saved ($how): one line, failed" "$(( $(lines) - before )):$(lastf)" "1:skip $id $(fp12 "$id") failed $ADDR"
  check "skip not saved ($how): still pending, nothing left behind" "$("$pocket" result "$id" | grep '^status '):$(ls "$T/state/run" | grep -c "^$id\.lock\|^status\.")" "status pending:0"
  check "skip not saved ($how): Skip works later" "$(rc_of tap "skip $id"):$(lastf)" "0:skip $id $(fp12 "$id") skipped $ADDR"
  id=$(handoff $'echo unsaved\n'); before=$(lines)
  check "copy not saved ($how): the answer, without the command" "$(unsaved $how "$id" "copy $id")" "2:pocket: could not save the copy; the entry is still waiting"
  check "copy not saved ($how): one line, failed" "$(( $(lines) - before )):$(lastf)" "1:copy $id $(fp12 "$id") failed $ADDR"
  check "copy not saved ($how): still pending, nothing left behind" "$("$pocket" result "$id" | grep '^status '):$(ls "$T/state/run" | grep -c "^$id\.lock\|^status\.")" "status pending:0"
  check "copy not saved ($how): Copy works later" "$(tap "copy $id"):$(lastf)" "echo unsaved:copy $id $(fp12 "$id") copied $ADDR"
done
# a full disk: the file can be opened but not written. A file-size limit of 0 does the same, and the old status must stay.
full_disk() (
  RUN_DIR=$T/full; mkdir -p "$RUN_DIR"; echo pending > "$RUN_DIR/0badc0de.status"
  eval "$(sed -n '/^save_status() {/,/^}/p' "$pocket")"
  trap '' XFSZ; ulimit -f 0
  save_status 0badc0de skipped 2>/dev/null; echo "$?:$(cat "$RUN_DIR/0badc0de.status"):$(ls "$RUN_DIR" | wc -l | tr -d ' ')"
)
check "a full disk: the save fails, the old status stays, nothing left behind" "$(full_disk)" "1:pending:1"

# ---- a new log on a disk that ignores permissions: the first tap writes no line either ----
# chmod says 0 and does nothing, and ls shows every permission bit set, as on such a disk.
mkdir -p "$T/nomodes"
cat > "$T/nomodes/ls" <<'LS'
#!/bin/bash
# ls -ld of the tap log, as a disk that ignores permissions shows it
case " $* " in *' -ld '*taps.log*) /bin/ls "$@" | sed 's/^-........./-rwxrwxrwx/'; exit "${PIPESTATUS[0]}" ;; esac
exec /bin/ls "$@"
LS
cp "$T/noopchmod/chmod" "$T/nomodes/chmod"; chmod +x "$T/nomodes/ls"
mv "$LOG" "$T/saved.log"
check "no log yet, a disk that ignores permissions: on still works" "$(PATH="$T/nomodes:$PATH" tap on 2>&1; echo "rc=$?")" "$(printf 'on 0s\nrc=0')"
check "no log yet, a disk that ignores permissions: no line written" "$(lines)" 0
id=$(ask $'echo no-modes\n')
check "no log yet, a disk that ignores permissions: skip still works" "$(PATH="$T/nomodes:$PATH" rc_of tap "skip $id"):$("$pocket" result "$id" | grep '^status '):$(lines)" "0:status skipped:0"
rm -f "$LOG"; mv "$T/saved.log" "$LOG"

# ---- a full disk and the tap's answer ----
# Bash 3.2 keeps a failed write's text and prints it later. A log line that can't be written must not come out in the
# answer, and an earlier failed write must not stop the log. A file-size limit of 0 fails every write to a file.
log_unwritten() (  # [earlier]: with it, a write failed before the log's turn
  STATE_DIR=$T/unwritten RUN_DIR=$T/unwritten/run TAP_LOG=$T/unwritten/taps.log
  rm -rf "$STATE_DIR"; mkdir -p "$STATE_DIR"; ( umask 077; : > "$TAP_LOG" )
  eval "$(sed -n '/^flush_unread() /p; /^# ---- the tap log/,/^# log \[n\]/p' "$pocket")"
  trap '' XFSZ; ulimit -f 0
  [ -z "${1-}" ] || echo "12 34 x" 2>/dev/null > "$STATE_DIR/earlier"
  tap_verb=on tap_word=on SSH_CLIENT="$ADDR 50022 22"
  tap_log_now 0
  echo answer; echo "again $(echo answer)"
)
check "a log line that can't be written: not in the answer" "$(log_unwritten 2>&1 | tr '\n' '|')" "answer|again answer|"
check "a write that failed before the log's turn: the answer still comes, clean" "$(log_unwritten earlier 2>&1 | tr '\n' '|')" "answer|again answer|"

# ---- pocket log while a tap rolls the log ----
# rolls_away older|none new|none: the log rolls once, just after `pocket log` has looked for a rolled file. First word:
# there was a rolled file already, which the roll removes. Second: a tap has started the new log by the next look.
rolls_away() (
  STATE_DIR=$T/rolls RUN_DIR=$T/rolls/run TAP_LOG=$T/rolls/taps.log
  rm -rf "$STATE_DIR"; mkdir -p "$STATE_DIR"; printf 'line 1\nline 2\n' > "$TAP_LOG"
  old=$STATE_DIR/taps-rolled-2026-01-01T000000Z.log new=$2
  [ "$1" = none ] || printf 'an older line\n' > "$old"
  eval "$(sed -n '/^# ---- the tap log/,/^# ---- key add/p' "$pocket")"
  : > "$T/rolls.armed"   # a file: the looks may run in a subshell, where a variable would be lost
  plain_file() {
    if [ -e "$T/rolls.armed" ] && [ "$1" = "$TAP_LOG" ]; then
      rm -f "$T/rolls.armed"; mv "$TAP_LOG" "$STATE_DIR/taps-rolled-2026-01-02T000000Z.log"; rm -f "$old"
      [ "$new" = none ] || printf 'line 3\n' > "$TAP_LOG"
    fi
    [ -f "$1" ] && [ ! -L "$1" ]
  }
  set -f; verb_log 2>&1 | tr '\n' '|'
)
check "log while the log rolls, no new log yet: every line" "$(rolls_away none none)" "line 1|line 2|"
check "log while the log rolls, a new log started: every line, in order" "$(rolls_away none new)" "line 1|line 2|line 3|"
check "log while the log rolls, an older rolled file goes: every line" "$(rolls_away older none)" "line 1|line 2|"
check "log while the log rolls, an older rolled file goes, a new log started: every line, in order" "$(rolls_away older new)" "line 1|line 2|line 3|"

# ---- pocket log ----
check "log: the last 20 by default, newest last" "$("$pocket" log | wc -l | tr -d ' '):$("$pocket" log | tail -n 1)" "20:$(last)"
check "log 3: the last 3" "$("$pocket" log 3)" "$(tail -n 3 "$LOG")"
check "log 1: exit 0" "$(rc_of "$pocket" log 1)" 0
for n in 0 -1 abc 1.5 '' 01x 9999999999; do
  check "log '$n': exit 2" "$(rc_of "$pocket" log "$n")" 2
done
check "log with two numbers: exit 2" "$(rc_of "$pocket" log 2 3)" 2
check "log reads nothing new into the log" "$(newer "$pocket" log)" 0
mv "$LOG" "$T/saved.log"
check "an empty log says so, exit 0" "$("$pocket" log; echo "rc=$?")" "$(printf 'no taps logged yet\nrc=0')"
mv "$T/saved.log" "$LOG"
ln -s "$T/elsewhere" "$T/state-link"
check "log checks the state directory first" "$(POCKET_STATE_DIR=$T/state-link rc_of "$pocket" log)" 2

# ---- rolling at 256 KB ----
mv "$LOG" "$T/saved.log"
awk 'BEGIN { for (i = 1; i <= 3000; i++) printf "2026-01-01T00:00:00Z on - - on 192.0.2.%03d%s\n", i % 256, "-padding-padding-padding-padding-padding-padding-padding" }' > "$LOG"
chmod 600 "$LOG"   # as pocket makes it
check "the fixture is past 256 KB" "$(( $(wc -c < "$LOG") > 262144 ))" 1
big=$(wc -c < "$LOG" | tr -d ' ')
tap on > /dev/null
rolled=$(cd "$T/state" && ls taps-rolled-*.log 2>/dev/null)
check "past 256 KB: renamed to taps-rolled-<UTC time>.log" "$(echo "$rolled" | grep -cE '^taps-rolled-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}Z\.log$')" 1
check "past 256 KB: the rolled file holds the old lines whole" "$(wc -c < "$T/state/$rolled" | tr -d ' ')" "$big"
check "past 256 KB: the new taps.log holds the tap's line" "$(lines):$(lastf)" "1:on - - on $ADDR"
check "log reads the rolled file, then taps.log" "$("$pocket" log 2)" "$(tail -n 1 "$T/state/$rolled"; cat "$LOG")"
check "a rolled file is readable only by its owner" "$(ls -l "$T/state/$rolled" | cut -c1-10)" "-rw-------"

# only the newest rolled file is kept; a file that only looks like one is yours, and stays
ROLLED_RE='^taps-rolled-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}Z\.log$'
rolled_n() { (cd "$T/state" && ls) | grep -cE "$ROLLED_RE"; }
printf 'old\n' > "$T/state/taps-rolled-2000-01-01T000000Z.log"
printf 'mine-1\n' > "$T/state/taps-rolled-mine.log"
printf 'mine-2\n' > "$T/state/taps-rolled-2000-01-01T000000Z-copy.log"
check "log reads only a rolled file pocket named" "$("$pocket" log 100000 | grep -c mine)" 0
cp "$T/state/$rolled" "$LOG"
chmod 644 "$LOG"   # a full log others can read
sleep 1   # a new name for the next roll
tap on > /dev/null
check "a second roll keeps only the newest rolled file" "$(rolled_n)" 1
check "a full log others could read is rolled private" "$(ls -l "$T/state/$(cd "$T/state" && ls | grep -E "$ROLLED_RE")" | cut -c1-10)" "-rw-------"
check "the 2000 file is gone" "$([ -e "$T/state/taps-rolled-2000-01-01T000000Z.log" ] && echo kept || echo gone)" gone
check "a roll keeps a taps-rolled-mine.log you made" "$(cat "$T/state/taps-rolled-mine.log" 2>/dev/null)" mine-1
check "a roll keeps a taps-rolled-<time>-copy.log you made" "$(cat "$T/state/taps-rolled-2000-01-01T000000Z-copy.log" 2>/dev/null)" mine-2
rm -f "$T/state/taps-rolled-mine.log" "$T/state/taps-rolled-2000-01-01T000000Z-copy.log"
# a tap stopped mid-roll until its lock ran out (a sleep, SIGSTOP) leaves the roll to a later tap: another may have rolled
# meanwhile, and renaming a short new log would then delete the full rolled file. A fake date on PATH moves the clock,
# after the tap's first `date +%s` (the one that takes the lock), to the first second of the slot after the lock's two:
# the earliest moment another tap could hold the lock.
ours=$(cd "$T/state" && ls | grep -E "$ROLLED_RE")
cp "$T/state/$ours" "$LOG"
big=$(wc -c < "$LOG" | tr -d ' ')
mkdir -p "$T/stall"
cat > "$T/stall/date" <<'DATE'
#!/bin/bash
# date: the first +%s is the real time t; every later one is the first second of slot t/60 + 2
d=${0%/*}
if [ "$*" = +%s ]; then
  if [ -s "$d/t" ]; then t=$(cat "$d/t"); echo $(( (t / 60 + 2) * 60 )); exit; fi
  /bin/date +%s | tee "$d/t"; exit
fi
exec /bin/date "$@"
DATE
chmod +x "$T/stall/date"
sleep 1   # a roll now would get a new name, so "no roll" below can tell
PATH="$T/stall:$PATH" tap "skip 0badc0de" > /dev/null 2>&1
check "a roll whose lock ran out: no roll" "$(cd "$T/state" && ls | grep -E "$ROLLED_RE")" "$ours"
check "a roll whose lock ran out: the line goes on the end of taps.log" "$(( $(wc -c < "$LOG") > big )):$(lastf)" "1:skip 0badc0de - no-entry $ADDR"
check "a roll whose lock ran out: its locks are gone" "$(cd "$T/state" && ls | grep -c '^taps\.roll\.')" 0
rolled=$ours

# The roll lock's name holds the minute: taps.roll.<seconds since 1970 / 60>.lock. A tap takes this minute's and the
# next's, so a crash's lock is in the way for two minutes at most. The tests hold three in a row: a tap that starts in
# the next minute still finds its two taken.
slot() { echo $(( $(date +%s) / 60 )); }
hold_locks() { local s; s=$(slot); for k in "$s" $(( s + 1 )) $(( s + 2 )); do rm -f "$T/state/taps.roll.$k.lock"; "$@" "$T/state/taps.roll.$k.lock"; done; }
free_locks() { (cd "$T/state" && rm -f taps.roll.*.lock taps.roll.lock); }
# a held roll lock: the tap writes its line and goes on, without rolling
was=$(cd "$T/state" && ls | grep -E "$ROLLED_RE")
cp "$T/state/$was" "$LOG"
big=$(wc -c < "$LOG" | tr -d ' ')
hold_locks touch
sleep 1   # a roll now would get a new name, so "no roll" below can tell
start=$SECONDS
tap on > /dev/null
check "a held roll lock: the tap doesn't wait" "$(( SECONDS - start < 15 ))" 1
check "a held roll lock: the line goes on the end of taps.log" "$(( $(wc -c < "$LOG") > big )):$(lastf)" "1:on - - on $ADDR"
check "a held roll lock: no roll" "$(cd "$T/state" && ls | grep -E "$ROLLED_RE")" "$was"
# a FIFO at the lock path: the tap neither opens it nor waits
free_locks; hold_locks mkfifo
big=$(wc -c < "$LOG" | tr -d ' ')
rm -f "$T/lockfifo.rc"
( tap on > /dev/null 2>&1; echo $? > "$T/lockfifo.rc" ) &
lockfifo_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -s "$T/lockfifo.rc" ] && break; sleep 0.25; done
check "a FIFO at the roll lock: the tap doesn't wait for a reader" "$(cat "$T/lockfifo.rc" 2>/dev/null)" 0
check "a FIFO at the roll lock: the line goes on the end of taps.log" "$(( $(wc -c < "$LOG") > big )):$(lastf)" "1:on - - on $ADDR"
if [ ! -s "$T/lockfifo.rc" ]; then   # free a stuck tap, then the readers, whichever FIFO it opened
  freers=''; for f in "$T"/state/taps.roll.*.lock; do cat "$f" > /dev/null 2>&1 & freers="$freers $!"; done
  sleep 1; kill $freers 2>/dev/null; wait $freers 2>/dev/null
fi
kill "$lockfifo_pid" 2>/dev/null; wait "$lockfifo_pid" 2>/dev/null
free_locks
# a lock a crash left behind doesn't stop rolling for good: four minutes on, the same locks are in nobody's way. A temp
# file a tap killed while taking the lock left (taps.roll.<slot>.tmp.XXXXXX) goes then too. Nothing else goes: a file
# whose name only looks like pocket's, a file that isn't empty, a symlink or a directory stays.
hold_locks touch
: > "$T/state/taps.roll.$(slot).tmp.Ab12Cd"
oldslot=$(( $(slot) - 5 ))
printf 'my backup\n' > "$T/state/taps.roll.20261217.backup"
: > "$T/state/taps.roll.20261217.bkup01"
printf 'mine\n' > "$T/state/taps.roll.$oldslot.lock"
printf 'mine\n' > "$T/state/taps.roll.$oldslot.tmp.Xy34Zw"
: > "$T/link-target"; ln -s "$T/link-target" "$T/state/taps.roll.$(( oldslot - 1 )).lock"
ln -s "$T/link-target" "$T/state/taps.roll.$(( oldslot - 1 )).tmp.Pq56Rs"
mkdir "$T/state/taps.roll.$(( oldslot - 2 )).lock"
mkdir -p "$T/later"
printf '#!/bin/bash\n# date, four minutes on\nif [ "$*" = +%%s ]; then echo $(( $(/bin/date +%%s) + 240 )); else exec /bin/date "$@"; fi\n' > "$T/later/date"
chmod +x "$T/later/date"
sleep 1   # a new name: two rolls in one second would share it
PATH="$T/later:$PATH" tap on > /dev/null
check "a crash's roll lock, four minutes on: the log rolls" "$(lines):$(lastf)" "1:on - - on $ADDR"
check "a crash's roll lock, four minutes on: the old locks are gone" "$(cd "$T/state" && ls | grep -E '^taps\.roll\.[0-9]+\.lock$' | grep -vcE "^taps\.roll\.($oldslot|$(( oldslot - 1 ))|$(( oldslot - 2 )))\.lock$")" 0
check "a crash's temp file, four minutes on: gone" "$(ls "$T/state" | grep -c '\.Ab12Cd$')" 0
check "the lock cleanup keeps a taps.roll.20261217.backup of yours" "$(cat "$T/state/taps.roll.20261217.backup" 2>/dev/null)" "my backup"
check "the lock cleanup keeps an empty taps.roll.<n>.<six letters> of yours" "$([ -f "$T/state/taps.roll.20261217.bkup01" ] && echo kept || echo gone)" kept
check "the lock cleanup keeps a lock-named file that isn't empty" "$(cat "$T/state/taps.roll.$oldslot.lock" 2>/dev/null)" mine
check "the lock cleanup keeps a temp-named file that isn't empty" "$(cat "$T/state/taps.roll.$oldslot.tmp.Xy34Zw" 2>/dev/null)" mine
check "the lock cleanup keeps a symlink at a lock name, and its empty target" "$([ -L "$T/state/taps.roll.$(( oldslot - 1 )).lock" ] && echo kept || echo gone):$([ -f "$T/link-target" ] && echo kept || echo gone)" "kept:kept"
check "the lock cleanup keeps a symlink at a temp name" "$([ -L "$T/state/taps.roll.$(( oldslot - 1 )).tmp.Pq56Rs" ] && echo kept || echo gone)" kept
check "the lock cleanup keeps a directory at a lock name" "$([ -d "$T/state/taps.roll.$(( oldslot - 2 )).lock" ] && echo kept || echo gone)" kept
rmdir "$T/state/taps.roll.$(( oldslot - 2 )).lock"
rm -f "$T"/state/taps.roll.20261217.* "$T/state/taps.roll.$oldslot.tmp.Xy34Zw" "$T/state/taps.roll.$(( oldslot - 1 )).tmp.Pq56Rs"
free_locks
# The same, with the temp files a tap really makes: a fake rm on PATH leaves the tap's temp files behind, as a tap killed
# between mktemp and link would, and a roll four minutes on tidies them away by the name mktemp gave them.
fill() { awk 'BEGIN { for (i = 1; i <= 3000; i++) printf "2026-01-01T00:00:00Z on - - on 192.0.2.%03d%s\n", i % 256, "-padding-padding-padding-padding-padding-padding-padding" }' > "$LOG"; }
mkdir -p "$T/keeptmp"
cat > "$T/keeptmp/rm" <<'RM'
#!/bin/bash
# rm, leaving the roll lock's temp files (any taps.roll.* name that isn't a .lock) where they are
for a in "$@"; do case $a in */taps.roll.*.lock) ;; */taps.roll.*) exit 0 ;; esac; done
exec /bin/rm "$@"
RM
chmod +x "$T/keeptmp/rm"
fill; sleep 1   # a new name for this roll
PATH="$T/keeptmp:$PATH" tap on > /dev/null 2>&1
check "a tap's own temp files, left behind: there" "$(( $(ls "$T/state" | grep '^taps\.roll\.' | grep -vc '\.lock$') >= 2 ))" 1
fill; sleep 1
PATH="$T/later:$PATH" tap on > /dev/null 2>&1
check "a tap's own temp files, four minutes on: gone" "$(ls "$T/state" | grep -c '^taps\.roll\.')" 0
free_locks

# both of the lock's names count: a tap that finds only the next minute's taken (another tap took it at the end of this
# minute, with the one after) doesn't roll. Holding the next two keeps this true across a minute tick.
was=$(cd "$T/state" && ls | grep -E "$ROLLED_RE"); fill; big=$(wc -c < "$LOG" | tr -d ' ')
s=$(slot); : > "$T/state/taps.roll.$(( s + 1 )).lock"; : > "$T/state/taps.roll.$(( s + 2 )).lock"
sleep 1   # a roll now would get a new name, so "no roll" below can tell
tap on > /dev/null
check "the next minute's lock held: no roll" "$(cd "$T/state" && ls | grep -E "$ROLLED_RE")" "$was"
check "the next minute's lock held: the line goes on the end of taps.log" "$(( $(wc -c < "$LOG") > big )):$(lastf)" "1:on - - on $ADDR"
free_locks

# no time for the rolled file's name (date fails): no roll, and nothing renamed to a name no one reads or removes
mkdir -p "$T/nodate"
cat > "$T/nodate/date" <<'DATE'
#!/bin/bash
# date, failing for the rolled file's name
if [ "$*" = '-u +%Y-%m-%dT%H%M%SZ' ]; then exit 1; fi
exec /bin/date "$@"
DATE
chmod +x "$T/nodate/date"
big=$(wc -c < "$LOG" | tr -d ' ')
PATH="$T/nodate:$PATH" tap on > /dev/null 2>&1
check "no time for the rolled name: nothing renamed, nothing removed" "$(cd "$T/state" && ls | grep '^taps-rolled-')" "$was"
check "no time for the rolled name: the line goes on the end of taps.log" "$(( $(wc -c < "$LOG") > big )):$(lastf)" "1:on - - on $ADDR"
check "no time for the rolled name: its locks are gone" "$(cd "$T/state" && ls | grep -c '^taps\.roll\..*\.lock$')" 0

# A tap stopped under the lock, after its size check, while another tap rolled the full log and started a new one,
# renames that new, short log. The other tap's full rolled file is then in its list of files to remove: only a full
# log's roll removes the others, so it stays. A fake date on PATH plays the other tap when the stopped tap asks for the
# rolled file's name, which comes before the list.
rm -f "$T"/state/taps-rolled-*; fill
mkdir -p "$T/late"
cat > "$T/late/date" <<'DATE'
#!/bin/bash
# date: at the call for the rolled file's name, another tap rolls the full log and starts a new one
d=${0%/*}
if [ "$*" = '-u +%Y-%m-%dT%H%M%SZ' ] && [ ! -e "$d/rolled" ]; then
  : > "$d/rolled"
  mv "$POCKET_STATE_DIR/taps.log" "$POCKET_STATE_DIR/taps-rolled-2099-01-01T000000Z.log"
  printf '2026-01-01T00:00:00Z on - - on 192.0.2.1\n' > "$POCKET_STATE_DIR/taps.log"
fi
exec /bin/date "$@"
DATE
chmod +x "$T/late/date"
sleep 1
PATH="$T/late:$PATH" tap "skip 0badc0de" > /dev/null 2>&1
check "a stopped tap's late roll: the other tap ran" "$([ -e "$T/late/rolled" ] && echo yes || echo no)" yes
check "a stopped tap's late roll: the full rolled file is kept" "$(wc -l < "$T/state/taps-rolled-2099-01-01T000000Z.log" 2>/dev/null | tr -d ' ')" 3000
check "a stopped tap's late roll: its line is written" "$(lastf)" "skip 0badc0de - no-entry $ADDR"
rm -f "$T"/state/taps-rolled-*
# A tap stopped after its rename, before it removes the older rolled files, while another tap rolls: the newer rolled
# file the other tap made must stay. A fake wc on PATH plays the other tap at the stopped tap's first wc after its rename
# (taps.log gone, a rolled file there). The other tap's clock reads four minutes on, so the stopped tap's locks have run
# out for it, as they would have.
free_locks; fill
mkdir -p "$T/paused"
cat > "$T/paused/wc" <<'WC'
#!/bin/bash
# wc: once the tap has renamed taps.log, another tap fills a new one and rolls it
d=${0%/*} s=$POCKET_STATE_DIR
if [ ! -e "$d/fired" ] && [ ! -e "$s/taps.log" ] && ls "$s" | grep -q '^taps-rolled-'; then
  : > "$d/fired"
  sleep 1   # the other tap's rolled file gets a later name
  awk 'BEGIN { for (i = 1; i <= 3000; i++) printf "2026-01-01T00:00:00Z on - - on 192.0.2.%03d%s\n", i % 256, "-other-tap-padding-padding-padding-padding-padding-padding" }' > "$s/taps.log"
  PATH=$OTHER_PATH SSH_ORIGINAL_COMMAND=on SSH_CLIENT="203.0.113.9 50022 22" "$OTHER_POCKET" --door > /dev/null 2>&1 < /dev/null
fi
PATH=$OTHER_PATH
exec wc "$@"
WC
chmod +x "$T/paused/wc"
OTHER_PATH="$T/later:$PATH" OTHER_POCKET=$pocket PATH="$T/paused:$PATH" tap "skip 0badc0de" > /dev/null 2>&1
check "a tap stopped after its rename: the other tap rolled meanwhile" "$([ -e "$T/paused/fired" ] && echo yes || echo no)" yes
check "a tap stopped after its rename: the other tap's newer rolled file is kept" "$(cat "$T"/state/taps-rolled-*.log 2>/dev/null | grep -c other-tap)" 3000
check "a tap stopped after its rename: one rolled file" "$(rolled_n)" 1
check "a tap stopped after its rename: both lines are in taps.log" "$(cut -d' ' -f2- "$LOG" | tr '\n' '|')" "on - - on $ADDR|skip 0badc0de - no-entry $ADDR|"
rm -f "$T"/state/taps-rolled-*
fill; tap on > /dev/null   # one rolled file again, for the tests below
free_locks

# Two taps at a full log, one already inside the roll: the other must not take the lock too. A fake date on PATH holds
# tap A in the roll (the call for the rolled file's name, made under the lock) while tap B runs into it; B's own first
# `date +%s` starts A and waits until A holds the roll. An old lock is left as a crash would leave it, so a tap that
# clears stale locks meets one here.
R=$T/race; mkdir -p "$R/bin"
cat > "$R/bin/date" <<'DATE'
#!/bin/bash
# date, with hooks for the race test: TAPROLE says which tap this is
r=$RACE_DIR
if [ "${TAPROLE-}" = B ] && [ "$*" = +%s ] && [ ! -e "$r/b-started" ]; then
  : > "$r/b-started"
  TAPROLE=A SSH_ORIGINAL_COMMAND=$RACE_TAP "$RACE_POCKET" --door > /dev/null 2>&1 < /dev/null &
  echo $! > "$r/a.pid"
  n=0; while [ ! -e "$r/a-holds" ] && [ $n -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
fi
if [ "$*" = '-u +%Y-%m-%dT%H%M%SZ' ]; then
  case ${TAPROLE-} in
    A) : > "$r/a-holds"; n=0; while [ ! -e "$r/a-go" ] && [ $n -lt 100 ]; do sleep 0.1; n=$((n + 1)); done ;;
    B) if [ -e "$r/a-holds" ] && [ ! -e "$r/a-go" ]; then : > "$r/both-held"; fi ;;
  esac
fi
exec /bin/date "$@"
DATE
chmod +x "$R/bin/date"
rm -f "$T"/state/taps-rolled-*
awk 'BEGIN { for (i = 1; i <= 3000; i++) printf "2026-01-01T00:00:00Z on - - on 192.0.2.%03d%s\n", i % 256, "-padding-padding-padding-padding-padding-padding-padding" }' > "$LOG"
: > "$T/state/taps.roll.lock"; touch -t 200001010000 "$T/state/taps.roll.lock"   # a crash's old lock, by the single name a
s=$(( 946684800 / 60 )); : > "$T/state/taps.roll.$s.lock"   # lock that clears stale locks would use, and by a slot's name
RACE_DIR=$R RACE_POCKET=$pocket RACE_TAP="skip 0badc0de" TAPROLE=B PATH="$R/bin:$PATH" tap "skip 0badc0de" > /dev/null 2>&1
check "the race test ran: A held the roll when B reached it" "$([ -e "$R/a-holds" ] && echo yes || echo no)" yes
sleep 1   # A's rolled file gets a name of its own
: > "$R/a-go"
apid=$(cat "$R/a.pid" 2>/dev/null)
n=0; while [ -n "$apid" ] && kill -0 "$apid" 2>/dev/null && [ $n -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
check "a tap that meets an old lock doesn't take the roll another tap holds" "$([ -e "$R/both-held" ] && echo "both held it" || echo one)" one
total=0; for f in "$T"/state/taps-rolled-*.log "$LOG"; do [ -f "$f" ] && total=$(( total + $(wc -l < "$f") )); done
check "two taps at a full log: every line kept (3000 old, 2 new)" "$total" 3002
check "two taps at a full log: both lines written" "$(cat "$T"/state/taps-rolled-*.log "$LOG" | grep -c ' skip 0badc0de - no-entry ')" 2
free_locks

# ---- a roll between two looks at taps.log ----
# The write looks at the path before it opens it, so a FIFO is never opened. If another tap rolls the log away between
# two of those looks, the line must still be written. Nothing outside bash runs between them, so this loads the tap
# log's functions and makes plain_file roll the log away the first time the write looks at it.
# gap [other]: with other, another tap also starts the new taps.log just after the first look, before the next one
gap() (
  STATE_DIR=$T/gap RUN_DIR=$T/gap/run TAP_LOG=$T/gap/taps.log
  rm -rf "$STATE_DIR"; mkdir -p "$STATE_DIR"; printf 'an old line\n' > "$TAP_LOG"
  eval "$(sed -n '/^# ---- the tap log/,/^# log \[n\]/p' "$pocket")"
  other=${1-}
  plain_file() {   # another tap rolls the log away just as this one looks
    local r
    if [ -n "${armed-}" ] && [ "$1" = "$TAP_LOG" ] && [ "${FUNCNAME[1]}" != tap_log_roll ]; then
      armed=''; mv "$TAP_LOG" "$STATE_DIR/taps-rolled-2026-01-01T000000Z.log"
      [ -f "$1" ] && [ ! -L "$1" ]; r=$?
      if [ -n "$other" ]; then printf 'another tap\n' >> "$TAP_LOG"; fi
      return "$r"
    fi
    [ -f "$1" ] && [ ! -L "$1" ]
  }
  tap_verb=on tap_word=on armed=1 SSH_CLIENT="$ADDR 50022 22" tap_log_write 0 > /dev/null 2>&1
  grep -v '^another tap$' "$TAP_LOG" 2>/dev/null | cut -d' ' -f2-
)
check "a roll between two looks at taps.log: the line is still written" "$(gap)" "on - - on $ADDR"
check "a roll, then another tap's new taps.log, between two looks: the line is still written" "$(gap other)" "on - - on $ADDR"

# ---- two taps at the same moment ----
mv "$LOG" "$T/saved2.log"
taps=''; for i in 1 2 3 4 5 6 7 8 9 10; do tap on > /dev/null 2>&1 & taps="$taps $!"; done
wait $taps   # only the ten: a stray reader left above must not hang the suite
check "ten taps at once: ten lines" "$(lines)" 10
check "ten taps at once: each line whole" "$(grep -cE "${TIME_RE}on - - on $ADDR\$" "$LOG")" 10

check "the log never ran anything it was not told to" "$(ls "$T/ran" | sort | tr '\n' ' ')" "seen "
exit $fail
