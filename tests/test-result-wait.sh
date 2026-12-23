#!/usr/bin/env bash
# Tests for `pocket result <id> --wait [seconds]`: it blocks until the entry has finished, prints the usual result and
# exits with a code a script can use. Run with:
#   bash tests/test-result-wait.sh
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
tap() { SSH_ORIGINAL_COMMAND=$1 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door; }
ask() { printf '%s' "$1" | "$pocket" ask --item wait-item --who test:asker --why "${2:-testing}" --does "a wait test"; }   # prints the id
handoff() { printf '%s' "$1" | "$pocket" ask --item wait-item --who test:asker --why testing --does "a wait test" --handoff; }
hashof() { "$pocket" show "$1" | head -1 | cut -d' ' -f2; }
age() {  # id seconds: make the entry that many seconds older
  local meta=$T/state/run/$1.meta created
  created=$(sed -n 's/^created //p' "$meta")
  chmod 600 "$meta"; sed "s/^created .*/created $(( created - $2 ))/" "$meta" > "$meta.new" && cat "$meta.new" > "$meta"; rm -f "$meta.new"
}
# an entry edited on disk, with the fingerprint written to match (as in test-run.sh), so a tap reaches the run's own checks
refp() { chmod u+w "$T/state/run/$1.meta"; { printf 'text %s\n' "$({ shasum -a 256 2>/dev/null || sha256sum; } < "$T/state/run/$1.cmd" | cut -d' ' -f1)"; sed 1d "$T/state/run/$1.meta"; } > "$T/meta.refp"; cat "$T/meta.refp" > "$T/state/run/$1.meta"; }
now_ms() { python3 -c 'import time; print(int(time.time() * 1000))'; }
snapshot() {  # what a wait must leave alone: the entry's files and the status file's time
  local suffix
  for suffix in status rc out started; do
    if [ -f "$T/state/run/$1.$suffix" ]; then shasum "$T/state/run/$1.$suffix" | cut -d' ' -f1; else echo "$suffix absent"; fi
  done
  stat -c %Y "$T/state/run/$1.status" 2>/dev/null || stat -f %m "$T/state/run/$1.status"
}
wait_for() {  # id [args...]: run a wait, keep stdout in $T/w.out and stderr in $T/w.err, print the exit code
  "$pocket" result "$@" > "$T/w.out" 2> "$T/w.err"
  echo $?
}
status_line() { grep '^status ' "$T/w.out"; }

# ---- each row of the table ----
id=$(ask $'exit 0\n'); tap "run $id $(hashof "$id")" > /dev/null
check "done: exit 0" "$(wait_for "$id" --wait 5)" 0
check "done: the usual result" "$(status_line)" "status done"
check "done: prints exactly what result prints" "$("$pocket" result "$id" | cmp - "$T/w.out" && echo same)" same

id=$(ask $'echo some-output; exit 7\n'); tap "run $id $(hashof "$id")" > /dev/null
check "failed: the command's own exit code" "$(wait_for "$id" --wait 5)" 7
check "failed: the usual result, output included" "$(grep -c -x -e 'status failed' -e 'exit 7' -e 'some-output' "$T/w.out")" 3

id=$(ask $'sleep 5\n'); POCKET_RUN_LIMIT=1 tap "run $id $(hashof "$id")" > /dev/null
check "stopped at the run limit: 124, as recorded" "$(wait_for "$id" --wait 5)" 124
check "stopped at the run limit: the result says it was stopped" "$(grep -c '^Do: stopped at the run limit' "$T/w.out")" 1

id=$(ask $'touch '"$T"$'/ran/skipped\n'); tap "skip $id" > /dev/null
check "skipped: 125" "$(wait_for "$id" --wait 5)" 125
check "skipped: the usual result" "$(status_line)" "status skipped"

id=$(ask $'touch '"$T"$'/ran/expired\n'); age "$id" 14460
check "expired: 125" "$(wait_for "$id" --wait 5)" 125
check "expired: the usual result" "$(status_line)" "status expired"

id=$(ask $'touch '"$T"$'/ran/refused\n'); chmod u+w "$T/state/run/$id.cmd"; printf 'sudo rm %s/ran/refused\n' "$T" > "$T/state/run/$id.cmd"; refp "$id"
tap "run $id $(hashof "$id")" > /dev/null 2>&1   # a command put on the never-queue list after ask: the tap refuses it
check "refused: 125" "$(wait_for "$id" --wait 5)" 125
check "refused: the usual result" "$(status_line)" "status refused"

id=$(ask $'touch '"$T"$'/ran/withdrawn\n'); "$pocket" withdraw "$id" --who test:asker > /dev/null
check "withdrawn: 125" "$(wait_for "$id" --wait 5)" 125
check "withdrawn: the usual result" "$(status_line)" "status withdrawn"

old=$(ask $'touch '"$T"$'/ran/old\n')
new=$(printf 'touch %s/ran/new\n' "$T" | "$pocket" ask --item wait-item --who test:asker --why testing --does "a wait test" --replaces "$old")
check "superseded: 125" "$(wait_for "$old" --wait 5)" 125
check "superseded: the usual result" "$(status_line)" "status superseded"
"$pocket" withdraw "$new" --who test:asker > /dev/null

id=$(handoff $'echo handed\n'); tap "copy $id" > /dev/null
check "handed: 125" "$(wait_for "$id" --wait 5)" 125
check "handed: the usual result" "$(status_line)" "status handed"

id=$(ask $'touch '"$T"$'/ran/pending\n')
start=$SECONDS
check "not finished when the wait gives up: 124" "$(wait_for "$id" --wait 2)" 124
check "it waited about as long as it was told" "$(( SECONDS - start >= 2 && SECONDS - start <= 15 ))" 1
for i in 1 2 3; do
  ms=$(now_ms); wait_for "$id" --wait 1 > /dev/null; ms=$(( $(now_ms) - ms ))
  check "--wait 1 never gives up before a whole second (try $i: ${ms} ms)" "$(( ms >= 1000 ))" 1
done
check "and printed the current result" "$(status_line)" "status pending"

# ---- an entry that finishes while the wait runs ----
id=$(ask $'echo from-the-tap; exit 3\n'); h=$(hashof "$id")
( "$pocket" result "$id" --wait 20 > "$T/bg.out" 2>&1; echo $? > "$T/bg.rc" ) &
sleep 2; tap "run $id $h" > /dev/null; wait
check "a wait ends when the tap's run ends, with its exit code" "$(cat "$T/bg.rc")" 3
check "and prints the result after the run" "$(grep -c -x -e 'status failed' -e 'from-the-tap' "$T/bg.out")" 2

id=$(ask $'touch '"$T"$'/ran/never\n'); age "$id" $(( 14400 - 2 ))
start=$SECONDS
check "an entry nobody taps is noticed as expired during the wait" "$(wait_for "$id" --wait 30)" 125
check "soon after it expires" "$(( SECONDS - start <= 15 ))" 1
check "its status file says expired" "$(cat "$T/state/run/$id.status")" expired
check "nothing ran" "$(find "$T/ran" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" 0

# ---- a run that was cut short, and one that is only slow ----
cut_note='pocket was stopped before this run ended; whether the command finished is not known: check by hand'
id=$(ask $'touch '"$T"$'/ran/cut\n'); echo running > "$T/state/run/$id.status"
printf '%s 1 1\n' "$(( $(date +%s) - 300 ))" > "$T/state/run/$id.started"
before=$(snapshot "$id")
start=$SECONDS
check "cut short, no number given: 125" "$(wait_for "$id" --wait)" 125
check "after a few seconds more, in case the run is writing its result" "$(( SECONDS - start >= 2 && SECONDS - start <= 15 ))" 1
check "cut short: the message result already gives" "$(grep -c -x -F "Do: $cut_note" "$T/w.out")" 1
check "cut short: the status stays running" "$(status_line)" "status running"
check "cut short: nothing changed" "$(snapshot "$id")" "$before"
check "cut short: nothing ran again" "$([ -e "$T/ran/cut" ] && echo ran || echo clean)" clean

id=$(ask $'touch '"$T"$'/ran/late\n'); echo running > "$T/state/run/$id.status"
printf '%s 1 1\n' "$(( $(date +%s) - 300 ))" > "$T/state/run/$id.started"
( sleep 1; printf 'late output\n' > "$T/state/run/$id.out"; echo 0 > "$T/state/run/$id.rc"; echo 'done' > "$T/state/run/$id.status" ) &
check "a run past its end that writes its result in the extra seconds ends with its own code" "$(wait_for "$id" --wait)" 0
check "and its result" "$(status_line)" "status done"
wait

id=$(ask $'touch '"$T"$'/ran/slow\n'); echo running > "$T/state/run/$id.status"
printf '%s 900 1\n' "$(date +%s)" > "$T/state/run/$id.started"
before=$(snapshot "$id")
check "a run that is only slow is not finished: the wait gives up with 124" "$(wait_for "$id" --wait 2)" 124
check "slow: the result says to wait" "$(grep -c -x 'Do: wait for it to finish' "$T/w.out")" 1
check "slow: nothing changed" "$(snapshot "$id")" "$before"

# ---- the result printed and the exit code come from one reading of the status ----
# The status file is a named pipe here, so the test decides what each read of it sees: the readings it is given in turn,
# then the last one for good (done, when only one is given). A wait must print the reading it decided on, not a later
# one. The feeder waits a second between writes, so a slow reader never gets two writes in one read.
racy() {  # id delay reading...: the first reading comes after delay seconds
  local fifo=$T/state/run/$1.status delay=$2
  printf '%s 1 1\n' "$(( $(date +%s) - 300 ))" > "$T/state/run/$1.started"; echo 0 > "$T/state/run/$1.rc"
  rm -f "$fifo"; mkfifo "$fifo"
  shift 2; [ $# -ge 2 ] || set -- "$1" 'done'
  ( sleep "$delay"
    while [ $# -gt 1 ]; do printf '%s\n' "$1" > "$fifo"; shift; sleep 1; done
    while :; do printf '%s\n' "$1" > "$fifo"; sleep 1; done ) & feeder=$!
}
unracy() { kill "$feeder" 2>/dev/null; wait "$feeder" 2>/dev/null; rm -f "$T/state/run/$1.status"; echo 'done' > "$T/state/run/$1.status"; }
id=$(ask $'touch '"$T"$'/ran/race\n'); racy "$id" 0 running
code=$(wait_for "$id" --wait 20); unracy "$id"
check "a run that ends just after the wait sees it past its end: it prints done and exits 0" "$(status_line) $code" "status done 0"
id=$(ask $'touch '"$T"$'/ran/race2\n'); racy "$id" 5 pending
code=$(wait_for "$id" --wait 1); unracy "$id"
check "a wait that gives up as the entry finishes prints what it gave up on" "$(status_line) $code" "status pending 124"
id=$(ask $'touch '"$T"$'/ran/race3\n'); racy "$id" 5 '' pending
code=$(wait_for "$id" --wait 1); unracy "$id"
check "a wait that gives up as the status is being rewritten looks once more before it prints" "$(status_line) $code" "status pending 124"
id=$(ask $'touch '"$T"$'/ran/race4\n'); racy "$id" 0 running running 'done'
code=$(wait_for "$id" --wait); unracy "$id"
check "a run still running after the extra seconds, done just after: it prints running and exits 125" "$(status_line) $code" "status running 125"
# the time a status is seen empty counts only while every look sees it empty: two rewrites far apart are not one damage
id=$(ask $'touch '"$T"$'/ran/race5\n'); racy "$id" 0 '' pending pending pending pending pending pending pending '' pending
code=$(wait_for "$id" --wait 14); unracy "$id"
check "a status empty at two looks 8 s apart, pending between: the wait gives up with 124" "$(status_line) $code" "status pending 124"

# ---- a status being rewritten ----
# pocket writes a status with echo >, which empties the file first: a read in that instant sees nothing. That is not an end.
id=$(ask $'touch '"$T"$'/ran/torn\n'); : > "$T/state/run/$id.status"
check "an empty status is not finished: the wait gives up with 124" "$(wait_for "$id" --wait 2)" 124
echo pending > "$T/state/run/$id.status"
( end=$((SECONDS + 4)); while [ "$SECONDS" -lt "$end" ]; do echo pending > "$T/state/run/$id.status"; done ) &
check "a status rewritten over and over during the wait never ends it early" "$(wait_for "$id" --wait 3)" 124
wait
check "and its result says pending" "$(status_line)" "status pending"
# one left empty is not being rewritten but damaged: it ends a wait with no number, as a status pocket doesn't know
id=$(ask $'touch '"$T"$'/ran/empty\n'); : > "$T/state/run/$id.status"
start=$SECONDS
"$pocket" result "$id" --wait > "$T/w.out" 2> "$T/w.err" & ew=$!
while kill -0 "$ew" 2>/dev/null && [ $(( SECONDS - start )) -lt 30 ]; do sleep 1; done
if kill -0 "$ew" 2>/dev/null; then kill "$ew"; wait "$ew" 2>/dev/null; got="still waiting after 30 s"; else wait "$ew"; got=$?; fi
check "a status left empty ends a wait with no number: 125" "$got" 125
check "a few seconds after it was emptied" "$(( SECONDS - start >= 4 && SECONDS - start <= 20 ))" 1
check "and prints the result as it stands" "$(status_line)" "status "

# ---- a wait that gives up changes nothing ----
id=$(ask $'touch '"$T"$'/ran/untouched\n')
before=$(snapshot "$id")
wait_for "$id" --wait 1 > /dev/null
check "giving up leaves the entry as it was" "$(snapshot "$id")" "$before"
check "and the lock untaken" "$([ -e "$T/state/run/$id.lock" ] && echo locked || echo free)" free

# ---- statuses outside the table ----
id=$(ask $'touch '"$T"$'/ran/gone\n')
( sleep 1; rm -f "$T/state/run/$id.status" ) &
check "an entry whose files go away during the wait: exit 2" "$(wait_for "$id" --wait 10)" 2
check "with the no-entry sentence" "$(cat "$T/w.err")" "pocket: Nothing to run: this request was a test, or it was already handled and cleared."
wait
id=$(ask $'touch '"$T"$'/ran/bogus\n'); echo bogus > "$T/state/run/$id.status"
check "a status pocket doesn't know: 125" "$(wait_for "$id" --wait 5)" 125
check "unknown id: exit 2" "$(wait_for 0123abcd --wait 1)" 2

# ---- result without --wait is unchanged ----
id=$(ask $'exit 9\n'); tap "run $id $(hashof "$id")" > /dev/null
"$pocket" result "$id" > "$T/plain.out"; rc=$?
check "plain result still exits 0 for a failed command" "$rc" 0
check "a wait on it exits with the command's code" "$(wait_for "$id" --wait 1)" 9
check "and prints the same as plain result" "$(cmp "$T/plain.out" "$T/w.out" && echo same)" same
id=$(ask $'touch '"$T"$'/ran/plain\n')
start=$SECONDS; "$pocket" result "$id" > /dev/null; rc=$?
check "plain result on a pending entry returns at once, exit 0" "$rc $(( SECONDS - start <= 15 ))" "0 1"

# ---- the number ----
for bad in 0 -1 1.5 abc 1e3 ' 5' 07x 1234567890 ''; do
  check "--wait '$bad' is refused with exit 2" "$(wait_for "$id" --wait "$bad")" 2
done
check "a whole number with a leading zero is refused too" "$(wait_for "$id" --wait 05)" 2
"$pocket" result "$id" --wait 999999999 > /dev/null 2> "$T/big.err" & big=$!
sleep 1
check "the largest allowed number is taken: still waiting after a second" "$(kill -0 "$big" 2>/dev/null && echo waiting || echo ended)" waiting
kill "$big" 2>/dev/null; wait "$big" 2>/dev/null
check "and nothing was said on stderr" "$(cat "$T/big.err")" ""
check "a word other than --wait is refused" "$(wait_for "$id" --wiat 5)" 2
check "a number with no --wait is refused" "$(wait_for "$id" 5)" 2
check "more words after the number are refused" "$(wait_for "$id" --wait 5 6)" 2
check "--wait before the id is refused (an id can be all digits)" "$(wait_for --wait 5 "$id")" 2

check "the wait never ran anything" "$(find "$T/ran" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" 0
exit $fail
