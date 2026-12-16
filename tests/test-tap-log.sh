#!/usr/bin/env bash
# Tests for the tap log: one line in state_dir/taps.log for each run, skip, copy, on and off from the device, and
# `pocket log [n]` to read it. Run with:
#   bash tests/test-tap-log.sh
# The temp dir is short on purpose, as in test-run.sh: the secret filter refuses a long run of path characters.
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

# only the newest rolled file is kept
printf 'old\n' > "$T/state/taps-rolled-2000-01-01T000000Z.log"
cp "$T/state/$rolled" "$LOG"
sleep 1   # a new name for the next roll
tap on > /dev/null
check "a second roll keeps only the newest rolled file" "$(cd "$T/state" && ls taps-rolled-*.log | wc -l | tr -d ' ')" 1
check "the 2000 file is gone" "$([ -e "$T/state/taps-rolled-2000-01-01T000000Z.log" ] && echo kept || echo gone)" gone

# a held roll lock: the tap writes its line and goes on, without rolling
was=$(cd "$T/state" && ls taps-rolled-*.log)
cp "$T/state/$was" "$LOG"
big=$(wc -c < "$LOG" | tr -d ' ')
: > "$T/state/taps.roll.lock"
sleep 1   # a roll now would get a new name, so "no roll" below can tell
start=$SECONDS
tap on > /dev/null
check "a held roll lock: the tap doesn't wait" "$(( SECONDS - start < 3 ))" 1
check "a held roll lock: the line goes on the end of taps.log" "$(( $(wc -c < "$LOG") > big )):$(lastf)" "1:on - - on $ADDR"
check "a held roll lock: no roll" "$(cd "$T/state" && ls taps-rolled-*.log)" "$was"
# a FIFO at the lock path: the tap neither opens it nor waits
rm -f "$T/state/taps.roll.lock"; mkfifo "$T/state/taps.roll.lock"
big=$(wc -c < "$LOG" | tr -d ' ')
rm -f "$T/lockfifo.rc"
( tap on > /dev/null 2>&1; echo $? > "$T/lockfifo.rc" ) &
lockfifo_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -s "$T/lockfifo.rc" ] && break; sleep 0.25; done
check "a FIFO at the roll lock: the tap doesn't wait for a reader" "$(cat "$T/lockfifo.rc" 2>/dev/null)" 0
check "a FIFO at the roll lock: the line goes on the end of taps.log" "$(( $(wc -c < "$LOG") > big )):$(lastf)" "1:on - - on $ADDR"
if [ ! -s "$T/lockfifo.rc" ]; then cat "$T/state/taps.roll.lock" > /dev/null 2>&1 & sleep 1; fi   # free a stuck tap
kill "$lockfifo_pid" 2>/dev/null; wait "$lockfifo_pid" 2>/dev/null
rm -f "$T/state/taps.roll.lock"; : > "$T/state/taps.roll.lock"
# a lock a crash left behind doesn't stop rolling for good
touch -t 200001010000 "$T/state/taps.roll.lock"
sleep 1   # a new name: two rolls in one second would share it
tap on > /dev/null
check "an old roll lock: the log rolls" "$(lines):$(lastf)" "1:on - - on $ADDR"
check "an old roll lock: the lock is gone" "$([ -e "$T/state/taps.roll.lock" ] && echo held || echo gone)" gone

# ---- two taps at the same moment ----
mv "$LOG" "$T/saved2.log"
for i in 1 2 3 4 5 6 7 8 9 10; do tap on > /dev/null 2>&1 & done
wait
check "ten taps at once: ten lines" "$(lines)" 10
check "ten taps at once: each line whole" "$(grep -cE "${TIME_RE}on - - on $ADDR\$" "$LOG")" 10

check "the log never ran anything it was not told to" "$(ls "$T/ran" | sort | tr '\n' ' ')" "seen "
exit $fail
