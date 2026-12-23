#!/usr/bin/env bash
# Tests for pocket's run queue (ask, show, run, skip, result). Run with:
#   bash tests/test-run.sh
# The temp dir is short on purpose: the secret filter refuses a 40+ character run of letters, digits, / + and =,
# which a long path would be.
# Every command a test queues touches a marker in $T/ran, so "nothing ran" is checked, not assumed.
set -u
export POCKET_NOTIFY=none     # the tests never send a notification; test-notify.sh covers that with a stub
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX)
# the escaped sleeper of the last test, if the script stops before it kills it
trap '[ -s "$T/escaped.pid" ] && kill "$(cat "$T/escaped.pid")" 2>/dev/null; rm -rf "$T"' EXIT
export POCKET_STATE_DIR=$T/state POCKET_KILL_GRACE=1
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny   # the repo's lib; no config or deny file of your own
mkdir -p "$T/ran"
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
# what the phone does: the forced command, with the variables sshd sets
tap() { SSH_ORIGINAL_COMMAND=$1 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door; }
ask() { printf '%s' "$1" | "$pocket" ask --item run-item --who test:asker --why "${2:-testing}"; }   # prints the id
hashof() { "$pocket" show "$1" | head -1 | cut -d' ' -f2; }
# an entry edited on disk, with the fingerprint written to match: so a check after the fingerprint's own is tested alone
refp() { chmod u+w "$T/state/run/$1.meta"; { printf 'text %s\n' "$({ shasum -a 256 2>/dev/null || sha256sum; } < "$T/state/run/$1.cmd" | cut -d' ' -f1)"; sed 1d "$T/state/run/$1.meta"; } > "$T/meta.refp"; cat "$T/meta.refp" > "$T/state/run/$1.meta"; }
ranfiles() { ls "$T/ran" | wc -l | tr -d ' '; }
run_snapshot() {  # bytes, absence and the status mtime all stay unchanged when a stuck entry is read
  local suffix
  for suffix in status rc out; do
    if [ -f "$T/state/run/$1.$suffix" ]; then shasum "$T/state/run/$1.$suffix"; else echo "$suffix absent"; fi
  done
  stat -c %Y "$T/state/run/$1.status" 2>/dev/null || stat -f %m "$T/state/run/$1.status"
}

# A local caller must not turn its own queued text into an approval by setting ssh variables.
q=$(ask "touch $T/ran/forged"); qh=$(hashof "$q")
for marker in absent present; do
  argv=(); [ "$marker" != present ] || argv=(--door)
  printf 'self 1 501 bash\n' > "$T/no-sshd"
  out=$(POCKET_TEST_PROCESS_TABLE=$T/no-sshd SSH_ORIGINAL_COMMAND="run $q $qh" SSH_CONNECTION=test "$pocket" ${argv[@]+"${argv[@]}"} 2>&1); rc=$?
  check "forged ssh environment ($marker marker): exit 2" "$rc" 2
  check "forged ssh environment ($marker marker): nothing ran" "$([ -e "$T/ran/forged" ] && echo ran || echo clean)" clean
  if [ "$marker" = absent ]; then
    check "old key line names pocket key add" "$(grep -c 'pocket key add' <<<"$out")" 1
    check "old key line refusal is one line" "$(wc -l <<<"$out" | tr -d ' ')" 1
  fi
done
rm -f "$T/ran/forged"

# 1: show, run once, exit code and output
id=$(ask $'touch '"$T"$'/ran/one; echo out-line; echo err-line >&2; exit 7\n' "why text")
check "ask prints an 8-hex id" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$id")" 1
h=$(hashof "$id")
check "show line 1 is id and hash" "$("$pocket" show "$id" | head -1)" "$id $h"
check "show line 2" "$("$pocket" show "$id" | sed -n 2p)" "why text"
check "show line 3" "$("$pocket" show "$id" | sed -n 3p)" "from test:asker on run-item"
check "show line 4 is blank" "$("$pocket" show "$id" | sed -n 4p)" ""
# a reader that stops early (head -1) is no error, even with SIGPIPE ignored; the sleep lets the reader close first
unread() { (trap '' PIPE; { sleep 1; "$pocket" "$@" 2>"$T/pipe.err"; } | true); cat "$T/pipe.err"; }
check "show into a closed pipe prints nothing on stderr" "$(unread show "$id")" ""
check "result into a closed pipe prints nothing on stderr" "$(unread result "$id")" ""
echo x > "$T/state/run/$id.push"; chmod 000 "$T/state/run/$id.push"
check "result still reports another error" "$("$pocket" result "$id" 2>&1 >/dev/null | grep -c 'Permission denied')" 1
rm -f "$T/state/run/$id.push"
check "show prints the text exactly" "$("$pocket" show "$id" | tail -n +5 | cmp - <(printf 'touch %s/ran/one; echo out-line; echo err-line >&2; exit 7\n' "$T") && echo same)" same
check "the hash is the sha256 of the text" "$h" "$(printf 'touch %s/ran/one; echo out-line; echo err-line >&2; exit 7\n' "$T" | shasum -a 256 | cut -d' ' -f1)"
check "entry files are read-only" "$(stat -c %a "$T/state/run/$id.cmd" 2>/dev/null || stat -f %Lp "$T/state/run/$id.cmd")" 444
check "state dir is 700" "$(stat -c %a "$T/state/run" 2>/dev/null || stat -f %Lp "$T/state/run")" 700
started_before=$(date +%s)
out=$(POCKET_RUN_LIMIT=47 POCKET_KILL_GRACE=9 tap "run $id $h"); rc=$?
started_after=$(date +%s)
recorded_start='' recorded_limit='' recorded_grace='' extra=''
if [ -f "$T/state/run/$id.started" ]; then read -r recorded_start recorded_limit recorded_grace extra < "$T/state/run/$id.started"; fi
check "a run records its own limit and grace" "$recorded_limit $recorded_grace $extra" "47 9 "
check "a run records its start epoch" "$([[ $recorded_start =~ ^[0-9]+$ ]] && [ "$recorded_start" -ge "$started_before" ] && [ "$recorded_start" -le "$started_after" ] && echo yes)" yes
check "run exit status" "$rc" 0
check "run says what, why and do, then a blank line" "$(sed -n 1,4p <<<"$out" | tr '\n' '|')" "What: test:asker on run-item: ran (exit 7)|Why: why text|Do: check the output below||"
check "run reports status failed for a nonzero exit" "$(sed -n 5p <<<"$out")" "status failed"
check "run reports the exit code" "$(sed -n 6p <<<"$out")" "exit 7"
check "run output has stdout and stderr" "$(grep -c -E '^(out-line|err-line)$' <<<"$out")" 2
check "the command ran once" "$(ranfiles)" 1
check "result shows the same for the asker" "$("$pocket" result "$id" | head -6 | tr '\n' '|')" "What: test:asker on run-item: ran (exit 7)|Why: why text|Do: check the output below||status failed|exit 7|"
at() { sed 's/ at [0-9][0-9]:[0-9][0-9]/ at HH:MM/'; }   # the clock time a finished entry names
report() { # name, command, expected stdout; a repeat tap reports without running anything
  local before out rc
  before=$(ranfiles); out=$(tap "$2" 2>"$T/report.err"); rc=$?
  check "$1: exit 0" "$rc" 0
  check "$1: stdout" "$(at <<<"$out")" "$3"
  check "$1: no stderr" "$(cat "$T/report.err")" ""
  check "$1: nothing ran" "$(ranfiles)" "$before"
}
report "a second run says how it ended" "run $id $h" "Already handled: failed at HH:MM, exit 7."
report "skip says the same sentence" "skip $id" "Already handled: failed at HH:MM, exit 7."
card=$(tap "card $id" | at)
check "a finished entry's card says how it ended, in place of the Go and Skip line" "$(sed -n 2p <<<"$card")" "Already handled: failed at HH:MM, exit 7."
check "and offers no Go line" "$(grep -c 'Go runs it' <<<"$card")" 0
check "a finished entry's card is two lines, no command or output" "$(wc -l <<<"$card" | tr -d ' ')" 2
check "its full view shows the command and the output" "$(tap "full $id" | grep -c -x -e '--- output' -e 'out-line' -e 'err-line')" 3
id=$(ask $'echo fine\n'); h=$(hashof "$id")
check "a zero exit is status done" "$(tap "run $id $h" | head -6 | tr '\n' '|')" "What: test:asker on run-item: ran (exit 0)|Why: testing|Do: nothing||status done|exit 0|"
check "a done entry's card has the done-at line" "$(tap "card $id" | at | sed -n 2p)" "Already handled: done at HH:MM, exit 0."
report "run after done names the exit code" "run $id $h" "Already handled: done at HH:MM, exit 0."
report "skip after done names the exit code" "skip $id" "Already handled: done at HH:MM, exit 0."
id=$(ask $'printf \'one\\ntwo\\nthree\\nfour\\n\'; printf \'x%.0s \' {1..200}\n'); h=$(hashof "$id"); tap "run $id $h" >/dev/null
card=$(tap "full $id")
check "a finished entry's full view shows the output's first three lines" "$(sed -n '/^--- output$/,$p' <<<"$card" | tr '\n' '|')" "--- output|one|two|three|"
id=$(ask $'printf \'y%.0s \' {1..300}\n'); h=$(hashof "$id"); tap "run $id $h" >/dev/null
check "a long output line is cut in the full view" "$(tap "full $id" | sed -n '/^--- output$/{n;p;}' | awk '{ print (length($0) <= 170) }')" 1
id=$(ask $'printf \'a\\033[31mb\\r\\n\'\n'); h=$(hashof "$id"); tap "run $id $h" >/dev/null
check "the full view drops control bytes from the output" "$(tap "full $id" | sed -n '/^--- output$/{n;p;}')" "a[31mb"
check "result drops them the same way" "$("$pocket" result "$id" | sed -n '/^--- output$/{n;p;}')" "a[31mb"
check "result keeps no control byte but newline" "$("$pocket" result "$id" | LC_ALL=C tr -d '\n' | LC_ALL=C grep -c '[[:cntrl:]]')" 0
id=$(ask $'printf \'x\\ty\\033]0;title\\007\\n\'\n'); h=$(hashof "$id")
check "Go's result keeps tabs, drops other control bytes" "$(tap "run $id $h" | sed -n '/^--- output$/{n;p;}')" "$(printf 'x\ty]0;title')"
# what is shown holds no C1 control, direction mark or separator; everything else comes through byte for byte
id=$(ask $'printf hi\n'); h=$(hashof "$id"); tap "run $id $h" >/dev/null
shown() { "$pocket" result "$id" | sed -n '1,/^--- output$/d;p'; }
carded() { tap "full $id" | sed -n '1,/^--- output$/d;p'; }
# shellcheck disable=SC2059 # the first argument is the format
same() { cmp -s - <(printf "$1" "$2") && echo exact; }   # format, text
kept=$'caf\xc3\xa9\t\xf0\x9f\x91\xa9\xe2\x80\x8d\xf0\x9f\x92\xbb \xc2\xa0\xc2\xad\xe2\x80\x80\xe2\x80\xaf\xe2\x81\xa5\xe3\x80\x80end\nsecond re\xc2\xadentry'
printf '%s' "$kept" > "$T/state/run/$id.out"
check "result keeps display text byte for byte" "$(shown | same %s "$kept")" exact
check "the full view keeps display text" "$(carded | same '%s\n' "$kept")" exact
printf 'a\xc2\x80\xc2\x9f\xd8\x9c\xe2\x80\x8e\xe2\x80\x8fb\n\xe2\x80\xa8\xe2\x80\xae\xe2\x81\xa6\xe2\x81\xa9c\nd\xc2\xc2\x9b\x9be\xc2\x1b\x9bf\xe2\xe2\x80\xae\x80\xaeg\n' > "$T/state/run/$id.out"
check "result takes out every range and what removal joins up" "$(shown | same '%s\n' $'ab\nc\ndefg')" exact
check "the full view does the same" "$(carded | same '%s\n' $'ab\nc\ndefg')" exact
{ printf '\xc2\x80%.0s' {1..499}; printf 'a\xc3\xa9'; } > "$T/state/run/$id.out"
check "the full view's byte cut leaves no half character" "$(carded | same '%s\n' a)" exact
{ printf '\xc2\x80%.0s' {1..499}; printf '\xc3\xa9'; } > "$T/state/run/$id.out"
check "a whole two-byte character at the cut stays" "$(carded | same '%s\n' $'\xc3\xa9')" exact
{ printf '\xc2\x80%.0s' {1..498}; printf 'a\xe2\x82\xac'; } > "$T/state/run/$id.out"
check "a whole three-byte character at the cut stays" "$(carded | same '%s\n' $'a\xe2\x82\xac')" exact
printf 'push: NOT sent (exit 1: a\xc2\x9bb\xe2\x09\x80\xaec)\n' > "$T/state/run/$id.push"
check "result cleans a push record written earlier" "$("$pocket" result "$id" | grep '^push:')" "push: NOT sent (exit 1: abc)"
chmod u+w "$T/state/run/$id.cmd"; echo "why-it-was-refused" > "$T/state/run/$id.reason"; echo refused > "$T/state/run/$id.status"
check "a refused entry's full view gives the reason" "$(tap "full $id" | grep -c -x 'refused: why-it-was-refused')" 1

# what a tap reads when it is refused: all of it, one plain sentence with no verb list under it
said() { { tap "$1" >/dev/null; } 2>&1; }
NO_ENTRY='pocket: Nothing to run: this request was a test, or it was already handled and cleared.'
EXPIRED='pocket: This request expired (older than 4 hours). Ask the session to send it again.'
handled() { printf 'Already handled: %s.' "$1"; }

# 2: refusals, each exits 2 and runs nothing
rm -f "$T"/ran/*
refuse() { # name, command
  local before; before=$(ranfiles); tap "$2" >/dev/null 2>&1; local rc=$?
  check "$1: exit 2" "$rc" 2; check "$1: nothing ran" "$(ranfiles)" "$before"
}
id=$(ask "touch $T/ran/a"); h=$(hashof "$id")
refuse "wrong hash" "run $id $(printf '0%.0s' {1..64})"
refuse "an id with no entry" "run deadbeef $h"
refuse "id that is not 8 hex" "run xyz12345 $h"
refuse "id too short" "run abc $h"
refuse "id in capitals" "run ABCDEF12 $h"
refuse "hash that is not 64 hex" "run $id notahash"
refuse "hash too short" "run $id ${h:0:63}"
refuse "hash in capitals" "run $id $(tr a-f A-F <<<"$h")"
refuse "run with one argument" "run $id"
refuse "run with three arguments" "run $id $h extra"
refuse "show with an unknown id" "show deadbeef"
for v in "run deadbeef $h" "card deadbeef" "hash deadbeef" "text deadbeef" "show deadbeef" "skip deadbeef"; do
  check "no entry, ${v%% *}: says so in plain words" "$(said "$v")" "$NO_ENTRY"
  refuse "no entry, ${v%% *}" "$v"
done
# the checks on what a tap sends: one sentence too
for v in "run xyz12345 $h" "card xyz12345" "hash xyz12345" "text xyz12345" "show xyz12345" "skip xyz12345"; do
  check "not an id, ${v%% *}: one line" "$(said "$v")" "pocket: not an id"
done
check "not a hash, run: one line" "$(said "run $id notahash")" "pocket: not a hash"
# a tap on a verb with the wrong words is not one a card sends: it still lists the verbs
check "a verb with a missing word still lists the verbs" "$(said "run $id" | sed -n '2s/:.*//p')" verbs
check "an unknown verb still lists the verbs" "$(said "ls" | sed -n '2s/:.*//p')" verbs
skipid=$(ask "touch $T/ran/s"); sh=$(hashof "$skipid")
check "skip" "$(tap "skip $skipid" | tr '\n' '|')" "What: test:asker on run-item: skipped|Why: testing|Do: nothing||status skipped|"
report "run after a skip names the skip" "run $skipid $sh" "$(handled 'skipped at HH:MM')"
report "skip twice names the skip" "skip $skipid" "$(handled 'skipped at HH:MM')"
check "a skipped entry's card says so" "$(tap "card $skipid" | at | sed -n 2p)" "Already handled: skipped at HH:MM."
touch -t 202601021405 "$T/state/run/$skipid.status"
check "the time is when the status was written" "$(tap "card $skipid" | sed -n 2p)" "Already handled: skipped at 14:05."
# Guard: run and skip report every handled status. Copy belongs to pocket-handoff-recopy; withdrawn and superseded
# are refusals, not handled statuses, and are guarded separately below.
for pair in done=done failed=failed running=started skipped=skipped refused=refused 'handed=handed off'; do
  sid=$(ask "touch $T/ran/state"); sh1=$(hashof "$sid"); echo "${pair%=*}" > "$T/state/run/$sid.status"
  want=$(handled "${pair#*=} at HH:MM")
  [ "${pair%=*}" != running ] || want='Still running: started at HH:MM; tap again later for its result.'
  before=$(run_snapshot "$sid")
  report "run on a ${pair%=*} entry" "run $sid $sh1" "$want"
  report "skip on a ${pair%=*} entry" "skip $sid" "$want"
  check "a ${pair%=*} entry's card says so" "$(tap "card $sid" | at | sed -n 2p)" "$(handled "${pair#*=} at HH:MM")"
  check "a ${pair%=*} entry's full view says so" "$(tap "full $sid" | at | sed -n 2p)" "$(handled "${pair#*=} at HH:MM")"
  check "a report leaves a ${pair%=*} entry's status and results unchanged" "$(run_snapshot "$sid")" "$before"
done
# A pocket cut short leaves running on disk. Reading it reports uncertainty after start + limit + grace,
# using the recorded settings for new runs and the status mtime with today's settings for old ones.
stuck_note='pocket was stopped before this run ended; whether the command finished is not known: check by hand'
# Freeze only the reading calls, so the exact deadline can be checked without a sleep or a race.
mkdir "$T/clock"
export POCKET_TEST_DATE
POCKET_TEST_DATE=$(command -v date)
cat > "$T/clock/date" <<'CLOCK'
#!/usr/bin/env bash
if [ "$#" -eq 1 ] && [ "$1" = +%s ]; then printf '%s\n' "$POCKET_TEST_NOW"
else exec "$POCKET_TEST_DATE" "$@"; fi
CLOCK
chmod +x "$T/clock/date"
read_at() { PATH=$T/clock:$PATH POCKET_TEST_NOW=$now POCKET_RUN_LIMIT=$read_limit POCKET_KILL_GRACE=$read_grace "$@"; }
for timing in recorded-past recorded-empty-past recorded-live recorded-grace recorded-boundary recorded-invalid recorded-truncated legacy-past legacy-live legacy-config-past legacy-config-grace; do
  sid=$(ask "touch $T/ran/stuck"); sh1=$(hashof "$sid")
  echo running > "$T/state/run/$sid.status"
  now=$(date +%s)
  read_limit=120; read_grace=1
  case $timing in
    recorded-past|recorded-empty-past) printf '%s 1 1\n' "$((now - 300))" > "$T/state/run/$sid.started" ;;
    recorded-live) printf '%s 900 1\n' "$((now - 300))" > "$T/state/run/$sid.started" ;;
    recorded-grace) printf '%s 1 900\n' "$((now - 300))" > "$T/state/run/$sid.started" ;;
    recorded-boundary) printf '%s 1 1\n' "$((now - 2))" > "$T/state/run/$sid.started" ;;
    recorded-invalid)
      # shellcheck disable=SC2016 # hostile stored data: the command substitution must stay literal
      printf '0[$(touch %s/ran/stuck)] 1 1\n' "$T" > "$T/state/run/$sid.started" ;;
    recorded-truncated) printf '%s\n' "$((now - 300))" > "$T/state/run/$sid.started" ;;
    legacy-past) touch -t 202601021405 "$T/state/run/$sid.status" ;;
    legacy-config-*)
      python3 - "$T/state/run/$sid.status" "$((now - 60))" <<'PY'
import os, sys
os.utime(sys.argv[1], (int(sys.argv[2]), int(sys.argv[2])))
PY
      case $timing in legacy-config-past) read_limit=30 ;; *) read_limit=20; read_grace=90 ;; esac ;;
  esac
  case $timing in recorded-*) touch -t 202601021405 "$T/state/run/$sid.status" ;; esac
  # Readers must leave absent results absent, and even a partial output and exit code alone.
  if [ "$timing" != recorded-empty-past ]; then
    printf 'partial output\n' > "$T/state/run/$sid.out"; printf '17\n' > "$T/state/run/$sid.rc"
  fi
  before=$(run_snapshot "$sid")
  case $timing in
    *-past) want_next=$stuck_note; want_line='Stopped at an unknown point: started at HH:MM.'; want_tap=$want_line ;;
    *) want_next='wait for it to finish'; want_line='Already handled: started at HH:MM.'
       want_tap='Still running: started at HH:MM; tap again later for its result.' ;;
  esac
  out=$(read_at "$pocket" result "$sid"); result_rc=$?
  check "$timing: result exit 0" "$result_rc" 0
  check "$timing: result advice" "$(grep '^Do: ' <<<"$out")" "Do: $want_next"
  check "$timing: result still says running" "$(grep '^status ' <<<"$out")" 'status running'
  check "$timing: card" "$(read_at tap "card $sid" | at | sed -n 2p)" "$want_line"
  check "$timing: full view" "$(read_at tap "full $sid" | at | grep -F -x "$want_line")" "$want_line"
  read_at report "$timing: run tap" "run $sid $sh1" "$want_tap"
  read_at report "$timing: skip tap" "skip $sid" "$want_tap"
  check "$timing: status, output and exit code unchanged" "$(run_snapshot "$sid")" "$before"
  check "$timing: nothing ran" "$([ -e "$T/ran/stuck" ] && echo ran || echo clean)" clean
done
lk=$(ask "touch $T/ran/locked"); lh=$(hashof "$lk"); : > "$T/state/run/$lk.lock"
report "run while another tap holds the lock" "run $lk $lh" "$(handled 'this request was tapped')"   # still pending: how it ends is not yet written
report "skip while another tap holds the lock" "skip $lk" "$(handled 'this request was tapped')"
check "a tap reported on the lock leaves the entry pending" "$(cat "$T/state/run/$lk.status")" pending
oldid=$(ask "touch $T/ran/old"); oh=$(hashof "$oldid")
meta=$T/state/run/$oldid.meta; created=$(sed -n 's/^created //p' "$meta")
chmod 600 "$meta"; sed "s/^created .*/created $(( created - 14460 ))/" "$meta" > "$meta.new" && mv "$meta.new" "$meta"
check "an entry 4h01m old is refused as expired" "$(said "run $oldid $oh")" "$EXPIRED"
check "an entry already marked expired says the same" "$(said "run $oldid $oh")" "$EXPIRED"
for v in card full hash text show skip; do check "$v on an expired entry: the one sentence" "$(said "$v $oldid")" "$EXPIRED"; done
refuse "an entry older than 4 hours" "run $oldid $oh"
check "run on a stale entry records nothing new" "$("$pocket" result "$oldid" | tr '\n' '|')" "What: test:asker on run-item: expired|Why: testing|Do: ask again if it is still needed||status expired|"
# an entry nobody has run: every reading verb finds it expired, and the Mac's status file agrees once it is read
staleid=$(ask "touch $T/ran/stale"); sh2=$(hashof "$staleid")
meta=$T/state/run/$staleid.meta; created=$(sed -n 's/^created //p' "$meta")
chmod 600 "$meta"; sed "s/^created .*/created $(( created - 14460 ))/" "$meta" > "$meta.new" && mv "$meta.new" "$meta"
check "result on a stale entry says expired" "$("$pocket" result "$staleid" | sed -n '1p;5,$p' | tr '\n' '|')" "What: test:asker on run-item: expired|status expired|"
check "the status file says expired" "$(cat "$T/state/run/$staleid.status")" expired
gone=$(ask "touch $T/ran/gone"); gh=$(hashof "$gone"); rm -f "$T/state/run/$gone.status"
check "an entry with no status file reads as nothing to run" "$(said "run $gone $gh")" "$NO_ENTRY"
staleid2=$(ask "touch $T/ran/stale2")
meta=$T/state/run/$staleid2.meta; created=$(sed -n 's/^created //p' "$meta")
chmod 600 "$meta"; sed "s/^created .*/created $(( created - 14460 ))/" "$meta" > "$meta.new" && mv "$meta.new" "$meta"
for v in card full hash text show; do
  check "$v on a stale entry says it expired" "$(said "$v $staleid2")" "$EXPIRED"
  check "$v on a stale entry prints nothing on stdout" "$(tap "$v $staleid2" 2>/dev/null)" ""
  refuse "$v on a stale entry" "$v $staleid2"
done
check "skip on a stale entry says it expired" "$(said "skip $staleid2")" "$EXPIRED"
refuse "skip on a stale entry" "skip $staleid2"
check "no stale entry ran" "$([ -e "$T/ran/stale" ] || [ -e "$T/ran/stale2" ] && echo ran || echo clean)" clean
newid=$(ask "touch $T/ran/new"); nh=$(hashof "$newid")
meta=$T/state/run/$newid.meta; created=$(sed -n 's/^created //p' "$meta")
chmod 600 "$meta"; sed "s/^created .*/created $(( created - 14340 ))/" "$meta" > "$meta.new" && mv "$meta.new" "$meta"
check "an entry 3h59m old still runs" "$(tap "run $newid $nh" | sed -n 5p)" "status done"
# rewritten after show: the text and any stored hash changed, the shown hash no longer matches
rw=$(ask "touch $T/ran/rw-original"); rh=$(hashof "$rw")
chmod 600 "$T/state/run/$rw.cmd"; printf 'touch %s/ran/rw-evil\n' "$T" > "$T/state/run/$rw.cmd"
refuse "text rewritten after show" "run $rw $rh"
check "the evil text did not run" "$([ -e "$T/ran/rw-evil" ] && echo ran || echo clean)" clean
# the phone's door is the ssh path: run and skip are refused from a plain shell, ask and result from the phone
sh2=$(ask "touch $T/ran/local"); sh2h=$(hashof "$sh2")
check "run from a shell without the forced command is refused" "$("$pocket" run "$sh2" "$sh2h" >/dev/null 2>&1; echo $?)" 2
check "skip from a shell is refused" "$("$pocket" skip "$sh2" >/dev/null 2>&1; echo $?)" 2
refuse "ask over ssh" "ask --item x --who test:asker --why z"
refuse "result over ssh" "result $sh2"
check "neither local refusal ran anything" "$([ -e "$T/ran/local" ] && echo ran || echo clean)" clean

# 3: nothing in the id, hash or extra arguments reaches a shell, and nothing is written outside the queue
rm -f "$T"/ran/*
snap() { (cd "$T" && find . -path ./state/run -prune -o -print | sort | cksum); }
before=$(snap)
nasty=('x;touch '"$T"'/ran/semi' 'x$(touch '"$T"'/ran/subst)' 'x`touch '"$T"'/ran/tick`' $'x\ntouch '"$T"$'/ran/nl' "x'touch $T/ran/q'" 'x"touch '"$T"'/ran/dq"' 'x|touch '"$T"'/ran/pipe' 'x&touch '"$T"'/ran/amp' 'x>'"$T"'/outside' '../../outside' '*' '~' '$HOME')
for n in "${nasty[@]}"; do
  for form in "run $n $h" "run $id $n" "show $n" "skip $n" "run $id $h $n" "$n"; do
    tap "$form" >/dev/null 2>&1
  done
done
check "injection: nothing ran" "$(ranfiles)" 0
check "injection: nothing outside the queue changed" "$(snap)" "$before"
check "injection: no file named outside" "$([ -e "$T/outside" ] && echo made || echo clean)" clean
check "injection: the real entry is still pending" "$(cat "$T/state/run/$id.status")" pending

# 4: one run per entry, and a time limit that kills the whole group
dt=$(ask "echo x >> $T/ran/counter; sleep 1"); dh=$(hashof "$dt")
( tap "run $dt $dh" >"$T/t1.out" 2>&1; echo $? > "$T/t1.rc" ) &
( tap "run $dt $dh" >"$T/t2.out" 2>&1; echo $? > "$T/t2.rc" ) &
wait
check "a double tap runs the command once" "$(wc -l < "$T/ran/counter" | tr -d ' ')" 1
check "a double tap: both taps report success" "$(cat "$T/t1.rc" "$T/t2.rc" | sort | tr '\n' ' ')" "0 0 "
# the same race 60 times with a command that ends at once. The window is a fraction of a millisecond, so this
# catches a bad lock only often, not always; the check after it always does. uutils' mkdir lets both of two racing
# calls succeed (282 of 1000 bare races on one Linux host), so no .lock may be taken with mkdir.
twice=0
for i in $(seq 60); do
  rid=$(ask "echo x >> $T/ran/race$i"); rh=$(hashof "$rid")
  tap "run $rid $rh" >/dev/null 2>&1 & tap "run $rid $rh" >/dev/null 2>&1 & wait
  [ "$(wc -l < "$T/ran/race$i" | tr -d ' ')" = 1 ] || twice=$((twice + 1))
done
check "60 double taps each run once" "$twice" 0
check "no lock is taken with mkdir" "$(grep -c -E 'mkdir[^#]*\.lock' "$pocket")" 0
rm -f "$T"/ran/race*
lid=$(ask "touch $T/ran/olderlock"); lh=$(hashof "$lid"); mkdir "$T/state/run/$lid.lock"
report "an entry locked by an older phone (a .lock directory) reports the tap" "run $lid $lh" "$(handled 'this request was tapped')"
check "and it did not run" "$([ -e "$T/ran/olderlock" ] && echo ran || echo clean)" clean
lt=$(ask $'sleep 60 & sleep 60\n'); lh=$(hashof "$lt")
start=$SECONDS
out=$(POCKET_RUN_LIMIT=2 tap "run $lt $lh")
check "a long command is stopped near the limit" "$(( SECONDS - start < 20 && SECONDS - start >= 2 ))" 1
check "a stopped command is recorded as failed" "$(sed -n 5,6p <<<"$out" | tr '\n' ' ')" "status failed exit 124 "
pg=$(cat "$T/state/run/$lt.pgid")
check "nothing is left in its process group" "$(pgrep -g "$pg" 2>/dev/null | wc -l | tr -d ' ')" 0
check "the stop is noted in the output" "$(grep -c 'stopped after 2 seconds' <<<"$out")" 1
# a run stopped at the limit says so: in the report the phone shows and in result, with a non-zero status
cut=$(ask $'sleep 5\n'); cuth=$(hashof "$cut")
out=$(PHONE_RUN_LIMIT=1 POCKET_RUN_LIMIT='' tap "run $cut $cuth")
note='stopped at the run limit (1 s), not finished: run it from a terminal'
check "a stopped run: the report says it was stopped" "$(grep -c -x -F "Do: $note" <<<"$out")" 1
check "a stopped run: and result says it" "$("$pocket" result "$cut" | grep -c -x -F "Do: $note")" 1
check "a stopped run: the What line does not say it ran" "$(grep -c -E '^What: .*: stopped at the limit \(exit 124\)$' <<<"$out")" 1
check "a stopped run: status failed, exit 124" "$(grep -E -x 'status failed|exit 124' <<<"$out" | tr '\n' ' ')" "status failed exit 124 "
own=$(ask $'exit 124\n'); ownh=$(hashof "$own")
out=$(tap "run $own $ownh")
check "a command that exits 124 by itself is not called stopped" "$(grep -c 'run limit' <<<"$out")" 0
check "and a run under the limit reads as before" "$(grep -c -x -E 'What: .*: ran \(exit 124\)' <<<"$out")" 1
# a command the limit reached is stopped even when it traps TERM and exits 0
tt=$(ask $'trap "exit 0" TERM\nsleep 30 & wait\n'); tth=$(hashof "$tt")
out=$(POCKET_RUN_LIMIT=1 tap "run $tt $tth")
check "a command that traps TERM and exits 0 at the limit: status failed, exit 124" "$(grep -E -x 'status failed|exit 124' <<<"$out" | tr '\n' ' ')" "status failed exit 124 "
check "and it reads as stopped" "$(grep -c -x -F 'Do: stopped at the run limit (1 s), not finished: run it from a terminal' <<<"$out")" 1
# a command that ignores TERM is ended by the KILL after kill_grace, with its whole process group
it=$(ask $'trap "" TERM\nsleep 30\n'); ith=$(hashof "$it")
start=$SECONDS
out=$(POCKET_RUN_LIMIT=1 tap "run $it $ith")
check "a command that ignores TERM is killed after the grace" "$(( SECONDS - start < 20 ))" 1
check "and reads as stopped: status failed, exit 124" "$(grep -E -x 'status failed|exit 124' <<<"$out" | tr '\n' ' ')" "status failed exit 124 "
check "and nothing is left in its process group" "$(pgrep -g "$(cat "$T/state/run/$it.pgid")" 2>/dev/null | wc -l | tr -d ' ')" 0
# a command that ends on its own before the limit keeps its exit code, even when pocket only sees it end after the
# limit: pocket is held (SIGSTOP) from just after the command starts until well after the limit, so the watchdog
# wakes first. The margins are seconds (held from 1 s, ends at 2 s, limit 4 s, held until 6 s), not a timing race.
he=$(ask $'sleep 2\necho ended-by-itself\nexit 3\n'); heh=$(hashof "$he")
POCKET_RUN_LIMIT=4 SSH_ORIGINAL_COMMAND="run $he $heh" SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door > "$T/held.out" 2>&1 &
held=$!
for _ in $(seq 100); do [ -s "$T/state/run/$he.pgid" ] && break; sleep 0.05; done
sleep 1   # the watchdog starts just after the pgid is written
kill -STOP "$held"; sleep 5; kill -CONT "$held"; wait "$held"
out=$(cat "$T/held.out")
check "a command that ended before the limit, seen after it: status failed, its own exit 3" "$(grep -E -x 'status failed|exit 3' <<<"$out" | tr '\n' ' ')" "status failed exit 3 "
check "and it is not called stopped" "$(grep -c 'run limit' <<<"$out")" 0
check "and its output is kept whole" "$(grep -c -x 'ended-by-itself' <<<"$out")" 1
# the command leads its own process group, so $$ names the group and a signal it sends that group reaches nothing of
# pocket's; the output holds only what the command printed, however it ends
ld=$(ask $'[ "$(ps -o pgid= -p $$ | tr -d " ")" = "$$" ] && echo leader\n'); ldh=$(hashof "$ld")
tap "run $ld $ldh" >/dev/null
check "the command leads its process group" "$(cat "$T/state/run/$ld.out")" leader
gs=$(ask $'trap "" HUP\nkill -HUP 0\nsleep 1\necho finished\n'); gsh=$(hashof "$gs")
out=$(tap "run $gs $gsh")
check "a command that signals its own group and carries on: it finishes" "$(grep -c -x finished <<<"$out")" 1
check "and keeps its own status and exit code" "$(grep -E -x 'status done|exit 0' <<<"$out" | tr '\n' ' ')" "status done exit 0 "
for sig in KILL TERM; do
  sg=$(ask $'echo to-out\necho to-err >&2\nkill -'"$sig"$' $$\n'); sgh=$(hashof "$sg")
  tap "run $sg $sgh" >/dev/null
  check "a command ended by $sig: the output holds only what it printed" "$(tr '\n' ' ' < "$T/state/run/$sg.out")" "to-out to-err "
done
sl=$(ask $'echo to-out\nsleep 30\n'); slh=$(hashof "$sl")
POCKET_RUN_LIMIT=3 tap "run $sl $slh" >/dev/null
check "a stopped run: the output holds what it printed and the stop note" "$(grep . "$T/state/run/$sl.out" | tr '\n' ' ')" "to-out [stopped after 3 seconds] "
bg=$(ask $'sleep 60 &\necho launched\n'); bgh=$(hashof "$bg")
tap "run $bg $bgh" >/dev/null
check "a background child is cleaned up at exit" "$(pgrep -g "$(cat "$T/state/run/$bg.pgid")" 2>/dev/null | wc -l | tr -d ' ')" 0
# a run gets the caller's umask and LC_ALL back, and none of the door's ssh session variables, so pocket works inside it
envtext=$'umask\necho "LC_ALL=${LC_ALL-unset}"\nenv | grep -c -E \'^SSH_(ORIGINAL_COMMAND|CONNECTION|CLIENT|TTY)=\'\n'"\"$pocket\" state"$'\n'
en=$(ask "$envtext"); enh=$(hashof "$en")
out=$(umask 027; unset LC_ALL; SSH_CLIENT="1.2.3.4 5 22" SSH_TTY=/dev/ttys009 tap "run $en $enh")
check "a run has the caller's umask, not pocket's" "$(sed -n '/^--- output$/{n;p;}' <<<"$out")" 0027
check "a run has no LC_ALL when the caller had none" "$(grep -c -x 'LC_ALL=unset' <<<"$out")" 1
check "a run has no ssh session variables" "$(sed -n '/^--- output$/{n;n;n;p;}' <<<"$out")" 0
check "pocket works inside a tapped run" "$(sed -n '/^--- output$/{n;n;n;n;p;}' <<<"$out" | grep -c -E '^(none|on|off)')" 1
en2=$(ask "$envtext"); en2h=$(hashof "$en2")
out=$(umask 022; LC_ALL=POSIX tap "run $en2 $en2h")
check "a run has the caller's umask (022)" "$(sed -n '/^--- output$/{n;p;}' <<<"$out")" 0022
check "a run has the caller's LC_ALL" "$(grep -c -x 'LC_ALL=POSIX' <<<"$out")" 1
# the run starts in $HOME with a Homebrew PATH
pe=$(ask $'pwd; echo $PATH\n'); peh=$(hashof "$pe")
check "runs from HOME" "$(tap "run $pe $peh" | sed -n 8p)" "$HOME"
check "PATH has Homebrew first" "$(tap "show $pe" >/dev/null; "$pocket" result "$pe" | sed -n 9p | cut -d: -f1)" /opt/homebrew/bin
# the run's PATH also reaches ~/.local/bin, after Homebrew, so a tool sessions run by name is found.
# The stub lives in a throwaway HOME, never the real ~/.local/bin.
mkdir -p "$T/home/.local/bin"; printf '#!/bin/sh\necho stub-tool\n' > "$T/home/.local/bin/mytool"; chmod +x "$T/home/.local/bin/mytool"
me=$(ask $'command -v mytool; mytool\n'); meh=$(hashof "$me")
out=$(HOME=$T/home tap "run $me $meh")
check "a queued command finds a tool in ~/.local/bin: status" "$(sed -n 5p <<<"$out")" "status done"
check "a queued command finds a tool in ~/.local/bin: exit 0" "$(sed -n 6p <<<"$out")" "exit 0"
check "the tool resolves to a path under ~/.local/bin" "$(grep -c "^$T/home/.local/bin/mytool\$" <<<"$out")" 1
check "and the stub ran" "$(grep -c '^stub-tool$' <<<"$out")" 1
pp=$(ask $'echo "P=$PATH"\n'); pph=$(hashof "$pp")
pathline=$(HOME=$T/home tap "run $pp $pph" | grep '^P=' | head -1)
check "PATH keeps today's entries in order and adds ~/.local/bin last" "${pathline#P=}" "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$T/home/.local/bin"
bv=$(ask $'echo "BV=${BASH_VERSION%%.*}"\n'); bvh=$(hashof "$bv")
# Homebrew's bash where there is one (5), else the bash on PATH; tests/helpers/suite.sh marks a run that stands in for none
tap_bash=/opt/homebrew/bin/bash; [ -x "$tap_bash" ] && [ ! -e "$(command -v bash).no-homebrew" ] || tap_bash=$(command -v bash)
# shellcheck disable=SC2016 # the version is read by the bash under test
check "a queued command runs in Homebrew's bash, else the one on PATH" "$(tap "run $bv $bvh" | grep '^BV=')" "BV=$("$tap_bash" -c 'echo "${BASH_VERSINFO[0]}"')"

# 5: ask refusals
check "ask refuses empty text" "$(printf '' | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 2
check "ask refuses whitespace only" "$(printf ' \n\t\n' | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 2
check "ask accepts exactly 2000 bytes" "$(yes 'ab cd' | head -c 2000 | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
check "ask refuses 2001 bytes" "$(yes 'ab cd' | head -c 2001 | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 2
check "ask refuses a NUL byte" "$(printf 'echo a\0b' | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 2
check "ask refuses a missing option" "$(echo hi | "$pocket" ask --item x --who test:asker >/dev/null 2>&1; echo $?)" 2
check "ask refuses an unknown option" "$(echo hi | "$pocket" ask --item x --who test:asker --why z --bogus 1 >/dev/null 2>&1; echo $?)" 2
check "ask refuses a bad item" "$(echo hi | "$pocket" ask --item 'X;y' --who y --why z >/dev/null 2>&1; echo $?)" 2
check "ask refuses a multi-line why" "$(echo hi | "$pocket" ask --item x --who test:asker --why $'a\nb' >/dev/null 2>&1; echo $?)" 2
for sec in 'echo xoxb-123' 'echo ops_abc' 'echo ghp_abc' 'echo -----BEGIN KEY' "echo $(head -c 45 /dev/zero | tr '\0' 'A')"; do
  check "ask refuses a secret-looking text: ${sec:0:14}" "$(echo "$sec" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 2
done
# a long absolute path is not a secret: a run that starts with / (or ~/) and whose segments are all under 40 characters and hold no + or =
asks() { echo "$1" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?; }   # exit status of an ask for one line
seg39=$(head -c 39 /dev/zero | tr '\0' 'a')
for ok in 'touch /srv/projects/clientwork/reports/quarterly/summaries/latestfile' \
          'ls ~/Library/Developer/Workspaces/LongProjectFolderName/Sources/Modules' "ls /$seg39/$seg39" 'ls /srv/projects/clientwork/reports/quarterly/summaries/'; do
  check "ask queues a long path: ${ok:0:30}" "$(asks "$ok")" 0
done
# a leading NAME= or --option= is dropped first, so the path after it is judged
for ok in 'TMPDIR=/srv/projects/clientwork/reports/quarterly/summaries/latest true' \
          'ls --directory=/srv/projects/clientwork/reports/quarterly/summaries/latest'; do
  check "ask queues a long path after =: ${ok:0:30}" "$(asks "$ok")" 0
done
for sec in 'echo name=abcdefghij/klmnopqrst/uvwxyzABCD/EFGHIJKLMN' "echo ${seg39}a=/srv/projects" \
           'echo a=b=/srv/projects/clientwork/reports/quarterly/summaries/latest'; do
  check "ask still refuses after =: ${sec:0:50}" "$(asks "$sec")" 2
done
check "ask takes a long path in --why" "$(echo hi | "$pocket" ask --item x --who test:asker --why 'run /srv/projects/clientwork/reports/quarterly/summaries/latestfile' >/dev/null 2>&1; echo $?)" 0
for sec in 'echo abcdefghij/klmnopqrst/uvwxyzABCD/EFGHIJKLMN' 'echo abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMN' \
           'echo /abcdefghij/klmnopqrst/uvwxyz+BCD/EFGHIJKLMN' 'echo /abcdefghij/klmnopqrst/uvwxyz=BCD/EFGHIJKLMN' \
           "echo /srv/a${seg39}/b" "echo /srv/projects/clientwork/reports/quarterly/summaries/latestfile $(head -c 45 /dev/zero | tr '\0' 'A')" \
           'echo /srv/projects/clientwork/reports/quarterly/ghp_abc'; do
  check "ask still refuses: ${sec:0:50}" "$(asks "$sec")" 2
done
check "no temp files are left in the queue" "$(ls "$T/state/run" | grep -c '^tmp\.')" 0
# a release line's TIP=<40 lowercase hex> is not a secret; every other long token still is
sha=0123456789abcdef0123456789abcdef01234567
rl="cd /tmp && { make release FROM=integrate/0.1.1 TIP=$sha && make deploy; } 2>&1 | tee /tmp/release.log"
check "ask queues a release line with TIP=<40 hex>" "$(echo "$rl" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 0
check "ask queues TIP=<40 hex> at the end of the text" "$(echo "make release TIP=$sha" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 0
check "ask queues TIP=<40 hex> in single quotes" "$(echo "make release 'TIP=$sha'" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 0
for sec in "echo $sha" "echo TIP=${sha:1}" "echo TIP=${sha}0" "echo TIP=$(tr a-f A-F <<<"$sha")" "echo TIP=${sha}x" "echo XTIP=$sha" "echo ABCDEFGHIJKLMNTIP=$sha" "echo XTIP=$sha$sha" "echo TIP=$sha$sha" "echo $sha TIP=$sha"; do
  check "ask still refuses: ${sec:0:60}" "$(echo "$sec" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 2
done
tr=$(ask "echo TIP=$sha done"$'\n'); trh=$(hashof "$tr")
check "the stored text keeps the sha byte for byte" "$("$pocket" show "$tr" | tail -n +5)" "echo TIP=$sha done"
check "a run's output shows the sha, not [redacted]" "$(tap "run $tr $trh" | grep -c "TIP=$sha done")" 1
# output redaction before the cap, and the cap
rd=$(ask $'echo "token xo""xb-12345-abcdef and gh""p_abcdef123 and op""s_secret.x"; head -c 50 /dev/zero | tr "\\0" "B"; echo\n'); rdh=$(hashof "$rd")
rout=$(tap "run $rd $rdh")
check "output is redacted" "$(grep -c -E 'xoxb-12345|ghp_abcdef|ops_secret|BBBBBBBBBB' <<<"$rout")" 0
check "output shows [redacted]" "$(grep -c '\[redacted\]' <<<"$rout")" 2
cap=$(ask $'yes "ab cd ef" | head -c 200000\n'); caph=$(hashof "$cap")
tap "run $cap $caph" >/dev/null
check "output is capped at 64 KB" "$(wc -c < "$T/state/run/$cap.out" | tr -d ' ')" 65536
# 6: what you see is what runs
rm -f "$T"/ran/*
# a command that reads stdin must not swallow the lines after it
sd=$(ask $'cat >/dev/null\ntouch '"$T"$'/ran/after-cat\necho second-line\n'); sdh=$(hashof "$sd")
sout=$(tap "run $sd $sdh")
check "a stdin-reading command does not swallow the next line" "$([ -e "$T/ran/after-cat" ] && echo ran || echo lost)" ran
check "the line after it prints" "$(grep -c '^second-line$' <<<"$sout")" 1
check "status done" "$(sed -n 5p <<<"$sout")" "status done"
# control characters other than newline and tab are refused at ask and at run
for c in $'\r' $'\033' $'\b' $'\177' $'\001' $'\v' $'\f'; do
  printf 'echo safe%srm -rf /nonexistent' "$c" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; rc=$?
  check "ask refuses control character $(printf '%s' "$c" | od -An -tx1 | tr -d ' ')" "$rc" 2
done
check "ask accepts tab and newline" "$(printf 'echo a\tb\necho c\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
check "ask accepts non-ASCII text" "$(printf 'echo caf\303\251\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
cr=$(ask "touch $T/ran/cr"); crh=$(hashof "$cr")
chmod 600 "$T/state/run/$cr.cmd"; printf 'echo safe\rtouch %s/ran/cr-evil\n' "$T" > "$T/state/run/$cr.cmd"
crh2=$(printf 'echo safe\rtouch %s/ran/cr-evil\n' "$T" | shasum -a 256 | cut -d' ' -f1)
refp "$cr"
check "run refuses a rewritten entry with a carriage return, even with its matching hash" "$(tap "run $cr $crh2" >/dev/null 2>&1; echo $?)" 2
check "the carriage-return text did not run" "$([ -e "$T/ran/cr-evil" ] && echo ran || echo clean)" clean
# blank lines cannot push a line off the screen
check "ask accepts 5 blank lines in a row" "$(printf 'echo a\n\n\n\n\n\necho b\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
check "ask refuses 6 blank lines in a row" "$(printf 'echo a\n\n\n\n\n\n\necho b\n' | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 2
# the two allowed selectors draw as nothing on a line of their own, so such a line counts as blank
for sel in $'\xef\xb8\x8f' $'\xef\xb8\x8e'; do
  check "ask refuses 7 lines that hold only a selector" "$(printf 'echo a\n%s\n%s\n%s\n \n%s\n%s\n%s\necho b\n' "$sel" "$sel" "$sel" "$sel" "$sel$sel" "$sel" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; echo $?)" 2
done
check "ask accepts emoji lines between 5 blank lines" "$(printf 'echo \342\232\240\357\270\217\n\n\n\n\n\necho \342\232\240\357\270\217\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
bl=$(ask "touch $T/ran/bl"); chmod 600 "$T/state/run/$bl.cmd"
{ echo "echo a"; for i in 1 2 3 4 5 6 7; do echo; done; echo "touch $T/ran/bl-evil"; } > "$T/state/run/$bl.cmd"
refp "$bl"
blh=$(shasum -a 256 < "$T/state/run/$bl.cmd" | cut -d' ' -f1)
check "run refuses a rewritten entry with 7 blank lines" "$(tap "run $bl $blh" >/dev/null 2>&1; echo $?)" 2
check "the blank-run text did not run" "$([ -e "$T/ran/bl-evil" ] && echo ran || echo clean)" clean
# run's refusals are read on the phone: one sentence, no verb list under it
check "a blank-run refusal is one line for the phone" "$(said "run $bl $blh" | wc -l | tr -d ' '):$(said "run $bl $blh" | grep -c '^verbs:')" 1:0
check "and it is the blank-run sentence" "$(said "run $bl $blh")" "pocket: the command text has more than 5 blank lines in a row"
check "a control-character refusal reads as one sentence" "$(said "run $cr $crh2")" "pocket: the command text has a control character other than newline and tab"
# a gap wider than 40 columns (a tab counts 8) can push the rest of a line off the screen
GAP='the command text has a gap wider than 40 columns in a line (a tab counts as 8)'
sp() { printf '%*s' "$1" ''; }
tabs() { local i; for ((i = 0; i < $1; i++)); do printf '\t'; done; }
asked() { printf '%s' "$1" | "$pocket" ask --item x --who test:asker --why z 2>&1 | sed -E 's/^[0-9a-f]{8}$/queued/' | grep -v '^pocket: ask: no --does' | head -1; }
vs=$'\xef\xb8\x8f' vt=$'\xef\xb8\x8e'
for c in "41 spaces:$(sp 41)" "6 tabs:$(tabs 6)" "41 tabs:$(tabs 41)" "4 tabs and 9 spaces:$(tabs 4)$(sp 9)" "41 spaces split by selectors:$(sp 20)$vs$vt$(sp 20)$vs "; do
  check "ask refuses a gap of ${c%%:*}" "$(asked "echo a${c#*:}echo b")" "pocket: ask: $GAP"
done
check "ask refuses a wide indent on a later line" "$(asked $'echo a\n'"$(sp 41)echo b")" "pocket: ask: $GAP"
for c in "40 spaces:$(sp 40)" "5 tabs:$(tabs 5)" "4 tabs and 8 spaces:$(tabs 4)$(sp 8)" "40 spaces and selectors:$(sp 20)$vs$vt$(sp 20)$vs"; do
  check "ask queues a gap of ${c%%:*}" "$(asked "echo a${c#*:}echo b")" queued
done
check "ask queues an indented script" "$(asked "$(printf 'if true; then\n'; for i in 1 2 3 4 5 6 7 8; do printf '        echo %s\n' "$i"; done; printf 'fi\n')")" queued
check "ask queues a lined-up table" "$(asked "$(printf 'echo a%sone\necho bb%stwo\n' "$(sp 20)" "$(sp 19)")")" queued
for f in why does; do
  other=(--why z); [ "$f" = does ] || other=()
  out=$(echo 'echo x' | "$pocket" ask --item x --who test:asker ${other[@]+"${other[@]}"} "--$f" "a$(sp 41)b" 2>&1); rc=$?
  check "ask refuses a --$f with a wide gap" "$rc $(head -1 <<<"$out")" "2 pocket: ask: --$f has a gap wider than 40 columns (a tab counts as 8)"
  out=$(echo 'echo x' | "$pocket" ask --item x --who test:asker ${other[@]+"${other[@]}"} "--$f" "a$(sp 40)b" 2>/dev/null); rc=$?
  check "ask takes a --$f with a gap of 40" "$rc" 0
  id=$(echo 'echo x' | "$pocket" ask --item x --who test:asker --why plain --does doing 2>/dev/null)
  chmod u+w "$T/state/run/$id.meta"; { grep -v "^$f " "$T/state/run/$id.meta"; printf '%s a%sFORGED\n' "$f" "$(sp 41)"; } > "$T/meta.gap"; cat "$T/meta.gap" > "$T/state/run/$id.meta"
  out=$("$pocket" show "$id" 2>&1; tap "card $id" 2>&1)
  check "a stored --$f with a wide gap is not shown" "$(grep -c FORGED <<<"$out") $(grep -c -F '(a long gap was removed)' <<<"$out" | sed 's/[1-9][0-9]*/some/')" "0 some"
done
gp=$(ask "touch $T/ran/gap"); chmod 600 "$T/state/run/$gp.cmd"
printf 'echo safe%s; touch %s/ran/gap-evil\n' "$(sp 41)" "$T" > "$T/state/run/$gp.cmd"; refp "$gp"
gph=$(shasum -a 256 < "$T/state/run/$gp.cmd" | cut -d' ' -f1)
check "run refuses a rewritten entry with a wide gap" "$(said "run $gp $gph")" "pocket: $GAP"
check "the wide-gap text did not run" "$([ -e "$T/ran/gap-evil" ] && echo ran || echo clean)" clean
check "and the entry stays pending" "$(cat "$T/state/run/$gp.status")" pending
wh=$(ask "touch $T/ran/wh"); check "a wrong hash reads as one sentence" "$(said "run $wh $(printf '0%.0s' {1..64})")" "pocket: the hash does not match the text on file"
chmod u+w "$T/state/run/$wh.meta"; sed 's/^created .*/created soon/' "$T/state/run/$wh.meta" > "$T/meta.nc"; cat "$T/meta.nc" > "$T/state/run/$wh.meta"
check "an entry with no creation time reads as one sentence" "$(said "run $wh $(hashof "$wh")")" "pocket: the entry has no creation time"
check "and its exit is still 2" "$(tap "run $wh $(hashof "$wh")" >/dev/null 2>&1; echo $?)" 2
check "neither ran" "$([ -e "$T/ran/wh" ] && echo ran || echo clean)" clean
# 7: invisible and direction-changing Unicode is refused at ask and at run; ordinary non-ASCII is not
for u in 'c2 80:U+0080' 'c2 85:U+0085 NEL' 'c2 9b:U+009B CSI' 'c2 9f:U+009F' 'd8 9c:U+061C' 'e2 80 8b:U+200B' 'e2 80 8e:U+200E' 'e2 80 8f:U+200F' 'e2 80 a8:U+2028' 'e2 80 a9:U+2029' 'e2 80 aa:U+202A' 'e2 80 ae:U+202E override' 'e2 81 a0:U+2060' 'e2 81 a6:U+2066' 'e2 81 a9:U+2069' 'ef bb bf:U+FEFF'; do
  bytes=${u%%:*}; name=${u#*:}
  printf 'echo a; ' > "$T/uni"; for b in $bytes; do printf "\\x$b" >> "$T/uni"; done; printf ' echo b\n' >> "$T/uni"
  "$pocket" ask --item x --who test:asker --why z < "$T/uni" >/dev/null 2>&1; rc=$?
  check "ask refuses $name" "$rc" 2
done
check "ask accepts café" "$(printf 'echo caf\303\251\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
check "ask accepts CJK, an em dash and an emoji" "$(printf 'echo \346\227\245\346\234\254 \342\200\224 \360\237\230\200\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
check "ask accepts U+2027, U+205E, U+2070 and U+2030 (next to the refused ranges)" "$(printf 'echo \342\200\247 \342\201\236 \342\201\260 \342\200\260\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
# 7a: the rest of Unicode's default-ignorable code points, which show as nothing: refused in the command and in --why
for u in 'cd 8f:U+034F' 'e1 9e b4:U+17B4' 'e1 9e b5:U+17B5' 'e1 a0 8b:U+180B' 'e1 a0 8e:U+180E' 'e1 a0 8f:U+180F' \
         'e2 81 aa:U+206A' 'e2 81 af:U+206F' 'ef b8 80:U+FE00' 'ef b8 8d:U+FE0D' 'ef bf b0:U+FFF0' 'ef bf b8:U+FFF8' \
         'ef bf b9:U+FFF9' 'ef bf bb:U+FFFB' 'f0 9b b2 a0:U+1BCA0' 'f0 9b b2 a3:U+1BCA3' 'f0 9d 85 b3:U+1D173' \
         'f0 9d 85 ba:U+1D17A' 'f3 a0 84 80:U+E0100' 'f3 a0 87 af:U+E01EF' 'f3 a0 bf bf:U+E0FFF'; do
  bytes=${u%%:*}; name=${u#*:}; ig=''
  for b in $bytes; do ig=$ig$(printf '%b' "\\x$b"); done
  printf 'echo a%sb\n' "$ig" | "$pocket" ask --item x --who test:asker --why z >/dev/null 2>&1; rc=$?
  check "ask refuses $name" "$rc" 2
  printf 'echo a' | "$pocket" ask --item x --who test:asker --why "a${ig}b" >/dev/null 2>&1; rc=$?
  check "ask refuses a --why with $name" "$rc" 2
done
check "ask accepts U+FE0E and U+FE0F (text and emoji style), as in a warning sign" "$(printf 'echo \342\232\240\357\270\217 \342\232\240\357\270\216\n' | "$pocket" ask --item x --who test:asker --why $'\xe2\x9a\xa0\xef\xb8\x8f build' --does $'\xe2\x9c\x94\xef\xb8\x8f ok' 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
check "ask accepts U+034E, U+17B6, U+180A, U+1810, U+FE10, U+FFFC and U+1D17B (next to the refused ranges)" "$(printf 'echo \315\216 \341\236\266 \341\240\212 \341\240\220 \357\270\220 \357\277\274 \360\235\205\273\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
# the one table of every refused code point, as ranges: each one in a range is refused, and the one on either side is not.
# It asks hidden_chars itself, taken from the script, so that thousands of code points cost no pocket run each.
eval "$(sed -n '/^hidden_chars() {/,/^}/p' "$pocket")"
u8() {  # code point; sets C to its UTF-8 bytes
  local f
  if (($1 < 0x80)); then printf -v f '\\x%02x' "$1"
  elif (($1 < 0x800)); then printf -v f '\\x%02x\\x%02x' $((0xc0 | $1 >> 6)) $((0x80 | $1 & 63))
  elif (($1 < 0x10000)); then printf -v f '\\x%02x\\x%02x\\x%02x' $((0xe0 | $1 >> 12)) $((0x80 | $1 >> 6 & 63)) $((0x80 | $1 & 63))
  else printf -v f '\\x%02x\\x%02x\\x%02x\\x%02x' $((0xf0 | $1 >> 18)) $((0x80 | $1 >> 12 & 63)) $((0x80 | $1 >> 6 & 63)) $((0x80 | $1 & 63))
  fi
  printf -v C '%b' "$f"
}
missed='' extra=''
for r in 80-a0 ad-ad 34f-34f 61c-61c 115f-1160 1680-1680 17b4-17b5 180b-180f 2000-200f 2028-202f 205f-206f 2800-2800 \
         3000-3000 3164-3164 fe00-fe0d feff-feff ffa0-ffa0 fff0-fffb 1bca0-1bca3 1d173-1d17a e0000-e0fff; do
  lo=$((16#${r%-*})) hi=$((16#${r#*-}))
  for ((n = lo; n <= hi; n++)); do u8 "$n"; hidden_chars "a${C}b" || missed="$missed $n"; done
  for n in $((lo - 1)) $((hi + 1)); do u8 "$n"; ! hidden_chars "a${C}b" || extra="$extra $n"; done
done
check "every code point in the table is refused" "${missed:0:200}" ''
check "the code point on either side of each range is not" "$extra" ''
# 7b: spaces that draw as a blank but are no blank to the blank-line check: a line of one looks empty, so a run of them
# with blank lines between could hide the line that runs. Refused at ask, in --why, and at run on a rewritten entry.
rm -f "$T"/ran/*
for u in 'c2 a0:U+00A0' 'e1 9a 80:U+1680' 'e2 80 80:U+2000' 'e2 80 81:U+2001' 'e2 80 82:U+2002' 'e2 80 83:U+2003' \
         'e2 80 84:U+2004' 'e2 80 85:U+2005' 'e2 80 86:U+2006' 'e2 80 87:U+2007' 'e2 80 88:U+2008' 'e2 80 89:U+2009' \
         'e2 80 8a:U+200A' 'e2 80 af:U+202F' 'e2 81 9f:U+205F' 'e3 80 80:U+3000' 'e2 a0 80:U+2800'; do
  bytes=${u%%:*}; name=${u#*:}; sp=''
  for b in $bytes; do sp=$sp$(printf '%b' "\\x$b"); done
  printf 'echo a\n%s\ntouch %s/ran/blank-evil\n' "$sp" "$T" > "$T/uni"
  "$pocket" ask --item x --who test:asker --why z < "$T/uni" >/dev/null 2>&1; rc=$?
  check "ask refuses a line of $name" "$rc" 2
  err=$(printf 'echo a' | "$pocket" ask --item x --who test:asker --why "a${sp}b" 2>&1); rc=$?
  check "ask refuses a --why with $name" "$rc $(grep -c 'invisible or direction-changing' <<<"$err")" "2 1"
  id=$(ask "touch $T/ran/blank-orig"); chmod 600 "$T/state/run/$id.cmd"
  cat "$T/uni" > "$T/state/run/$id.cmd"; refp "$id"
  tap "run $id $(shasum -a 256 < "$T/state/run/$id.cmd" | cut -d' ' -f1)" >/dev/null 2>&1; rc=$?
  check "run refuses a rewritten entry with a line of $name" "$rc $(ranfiles)" "2 0"
done
check "ask accepts U+00A1, U+1681, U+2010, U+2030, U+205E, U+2801 and U+3001 (next to the blank spaces)" "$(printf 'echo \302\241 \341\232\201 \342\200\220 \342\200\260 \342\201\236 \342\240\201 \343\200\201\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
check "ask accepts ordinary spaces, tabs and up to 5 blank lines" "$(printf 'echo a\t b\n\n\n\n\n\necho c\n' | "$pocket" ask --item x --who test:asker --why z 2>&1 | grep -c -E '^[0-9a-f]{8}$')" 1
rm -f "$T"/ran/*
for u in 'e2 80 ae:bidi override' 'c2 9b:C1 control'; do
  bytes=${u%%:*}; name=${u#*:}
  id=$(ask "touch $T/ran/uni-orig"); chmod 600 "$T/state/run/$id.cmd"
  { printf 'touch %s/ran/uni-evil ' "$T"; for b in $bytes; do printf "\\x$b"; done; printf '\n'; } > "$T/state/run/$id.cmd"
  refp "$id"; hh=$(shasum -a 256 < "$T/state/run/$id.cmd" | cut -d' ' -f1)
  outu=$(tap "run $id $hh" 2>&1); rc=$?
  check "run's refusal of the $name is its own reason, not the changed-text one" "$(grep -c "changed after it was sent" <<<"$outu") $(grep -c 'pocket:' <<<"$outu")" "0 1"
  check "run refuses a rewritten entry with a $name, even with its matching hash" "$rc" 2
  check "the $name text did not run" "$([ -e "$T/ran/uni-evil" ] && echo ran || echo clean)" clean
done
# card, hash and text (card-item): what the shortcut reads instead of show
rm -f "$T"/ran/*
p139="echo $(printf 'ab %.0s' {1..45})"; p139=${p139:0:139}         # 139 characters, all ASCII
tail255=$(printf 'cd %.0s' {1..85})                                 # 255 characters
long="$p139"$'\303\251\303\274'"$tail255"                            # 396 characters, 398 bytes
lid=$(printf '%s' "$long" | "$pocket" ask --item card-item --who test:asker --why "card why")
card=$(tap "card $lid")
# the card is the shortcut's one popup prompt: two short lines, so Go, Skip and Full command fit under it on an iPhone
# at a large text size
check "with no --does, card line 1 is the why" "$(sed -n 1p <<<"$card")" "card why"
check "card line 2 says the ask is waiting and what the buttons do" "$(sed -n 2p <<<"$card")" "Waiting: Go runs it · Skip drops it"
check "the card is exactly two lines" "$(wc -l <<<"$card" | tr -d ' ')" 2
check "the card holds no command" "$(grep -c -F 'echo ab' <<<"$card")" 0
check "the card holds no 64-hex string" "$(grep -c -E '[0-9a-f]{64}' <<<"$card")" 0
check "the card holds no id" "$(grep -c -F "$lid" <<<"$card")" 0
d=$(printf '%s' "$long" | "$pocket" ask --item card-item --who test:asker --why "card why" --does "Prints a test line.")
check "with --does, card line 1 is the does line" "$(tap "card $d" | sed -n 1p)" "Prints a test line."
check "and line 2 is the why" "$(tap "card $d" | sed -n 2p)" "card why"
# two asks on one item read differently, by their --does lines or, with none, their --why lines (one was tapped twice)
d1=$(echo a | "$pocket" ask --item same-item --who test:asker --why "tidy" --does "Deletes branch one." 2>/dev/null)
d2=$(echo b | "$pocket" ask --item same-item --who test:asker --why "tidy" --does "Deletes branch two." 2>/dev/null)
check "two asks on one item: their cards differ on line 1" "$(tap "card $d1" | sed -n 1p) / $(tap "card $d2" | sed -n 1p)" "Deletes branch one. / Deletes branch two."
w1=$(echo a | "$pocket" ask --item same-item --who test:asker --why "delete branch one" 2>/dev/null)
w2=$(echo b | "$pocket" ask --item same-item --who test:asker --why "delete branch two" 2>/dev/null)
check "with only --why, they differ too" "$(tap "card $w1" | sed -n 1p) / $(tap "card $w2" | sed -n 1p)" "delete branch one / delete branch two"
w59="$(printf 'word %.0s' {1..11})abcd"   # 59 characters of words: a run of one letter reads as a token to the secret check
check "a 60-character why shows whole" "$(tap "card $(echo x | "$pocket" ask --item x --who test:asker --why "${w59}v" 2>/dev/null)" | sed -n 1p)" "${w59}v"
check "a 61-character why is cut to 60 with …" "$(tap "card $(echo x | "$pocket" ask --item x --who test:asker --why "${w59}vz" 2>/dev/null)" | sed -n 1p)" "${w59}v …"
check "the cut never splits a character" "$(tap "card $(echo x | "$pocket" ask --item x --who test:asker --why "${w59}"$'\303\251\303\274' 2>/dev/null)" | sed -n 1p)" "${w59}"$'\303\251'" …"
check "a long does line is cut to 60 with …" "$(tap "card $(echo x | "$pocket" ask --item x --who test:asker --why z --does "${w59}vz" 2>/dev/null)" | sed -n 1p)" "${w59}v …"
check "a long why under a does line is cut to 60 with …" "$(tap "card $(echo x | "$pocket" ask --item x --who test:asker --why "${w59}vz" --does z 2>/dev/null)" | sed -n 2p)" "${w59}v …"
# pocket ask holds the card to the limit and tells its caller, on stderr; the ask is still queued
err=$(echo x | "$pocket" ask --item x --who test:asker --why "${w59}vz" 2>&1 >/dev/null); rc=$?
check "an over-long why still queues" "$rc" 0
check "and says on stderr that the card cuts it at 60 characters" "$(grep -c "the card's first line (mark, label and --why) shows 60 characters" <<<"$err")" 1
err=$(echo x | "$pocket" ask --item x --who test:asker --why z --does "${w59}vz" 2>&1 >/dev/null)
check "an over-long does line says so too" "$(grep -c "the card's first line (mark, label and --does) shows 60 characters" <<<"$err")" 1
check "with --does, lines within the limit say nothing" "$(echo x | "$pocket" ask --item x --who test:asker --why z --does y 2>&1 >/dev/null | wc -c | tr -d ' ')" 0
err=$(echo x | "$pocket" ask --item x --who test:asker --why z 2>&1 >/dev/null); rc=$?
check "an ask with no --does still queues" "$rc" 0
check "and says once on stderr to add --does" "$(grep -c 'no --does, so the push and card lead with --why' <<<"$err")" 1
# Full command reads `full`: the whole why and does, who and item, then the command; never the hash
full=$(tap "full $d")
check "full line 1 is the whole action" "$(sed -n 1p <<<"$full")" "card why"
check "full names who asked and on what" "$(grep -c -x 'from test:asker on card-item' <<<"$full")" 1
check "full ends with the whole command, then its footer" "$(printf '%s' "$full" | tail -n 2 | head -1)" "$long"
check "the footer is pocket's own last line" "$(printf '%s' "$full" | tail -n 1 | grep -c -E '^end of command · fingerprint [0-9a-f]{12}$')" 1
check "full holds no 64-hex string" "$(grep -c -E '[0-9a-f]{64}' <<<"$full")" 0
check "full of a long why has it whole" "$(tap "full $(echo x | "$pocket" ask --item x --who test:asker --why "${w59}vz" 2>/dev/null)" | sed -n 1p)" "${w59}vz"
check "hash is the hash show and run use" "$(tap "hash $lid")" "$(hashof "$lid")"
check "hash is the sha256 of the stored text" "$(tap "hash $lid")" "$(printf '%s' "$long" | shasum -a 256 | cut -d' ' -f1)"
check "text is byte-identical to the stored text" "$(tap "text $lid" | cmp - "$T/state/run/$lid.cmd" && echo same)" same
check "text of a command ending in newlines keeps them" "$(nid=$(printf 'echo n\n\n' | "$pocket" ask --item x --who test:asker --why z); tap "text $nid" | od -c | tr -s ' ' | tr -d '\n')" "$(printf 'echo n\n\n' | od -c | tr -s ' ' | tr -d '\n')"
rid=$(ask "touch $T/ran/card-run")
check "run takes the hash the hash verb gave" "$(tap "run $rid $(tap "hash $rid")" | sed -n 5p)" "status done"
check "and the command ran" "$(ranfiles)" 1
for v in card full hash text; do
  refuse "$v with an unknown id" "$v deadbeef"
  refuse "$v with an id that is not 8 hex" "$v xyz12345"
  refuse "$v with no id" "$v"
  refuse "$v with two ids" "$v $lid $lid"
  "$pocket" "$v" "$lid" >/dev/null 2>&1; check "$v from a shell is refused (phone side only)" "$?" 2
done
# the dispatcher drops one trailing LF or CR LF (Shortcuts adds it), and nothing else
nl=$(ask "touch $T/ran/nl"); nlh=$(hashof "$nl")
check "run with a trailing LF goes through" "$(tap "run $nl $nlh"$'\n' | sed -n 5p)" "status done"
nl=$(ask "touch $T/ran/nl2"); nlh=$(hashof "$nl")
check "run with a trailing CR LF goes through" "$(tap "run $nl $nlh"$'\r\n' | sed -n 5p)" "status done"
nl=$(ask "touch $T/ran/nl3"); nlh=$(hashof "$nl")
check "run with two trailing LFs is refused" "$(tap "run $nl $nlh"$'\n\n' >/dev/null 2>&1; echo $?)" 2
check "run with a lone trailing CR is refused" "$(tap "run $nl $nlh"$'\r' >/dev/null 2>&1; echo $?)" 2
check "run with a LF in the middle is refused" "$(tap "run $nl"$'\n'"$nlh" >/dev/null 2>&1; echo $?)" 2
check "run with a tab in the middle is refused" "$(tap "run $nl"$'\t'"$nlh" >/dev/null 2>&1; echo $?)" 2
check "none of the refused lines ran" "$([ -e "$T/ran/nl3" ] && echo ran || echo clean)" clean
check "hash prints 64 characters and no newline" "$(tap "hash $nl" | wc -c | tr -d ' ')" 64
check "hash ends in its last hex digit" "$(tap "hash $nl" | od -An -c | tr -d ' \n' | tail -c 1)" "${nlh: -1}"
# the 8 MB limit is on the runner's own output file only: what the command and its children write is not limited
mkdir -p "$T/big"
size() { wc -c < "$1" 2>/dev/null | tr -d ' '; }
big=20971520   # 20 MB
id=$(ask "head -c $big /dev/zero > $T/big/one"); out=$(tap "run $id $(hashof "$id")")
check "a command can write a 20 MB file" "$(sed -n 6p <<<"$out") $(size "$T/big/one")" "exit 0 $big"
id=$(ask "head -c $big /dev/zero > $T/big/two & wait \$!"); out=$(tap "run $id $(hashof "$id")")
check "a child it starts can write a 20 MB file" "$(sed -n 6p <<<"$out") $(size "$T/big/two")" "exit 0 $big"
cutline='[output cut at 8 MB]'
id=$(ask "yes 'a line of output' | head -c 30000000 && exit 7"); out=$(tap "run $id $(hashof "$id")")
check "more than 8 MB of output keeps the command's own exit code" "$(sed -n 6p <<<"$out")" "exit 7"
check "the kept output is 64 KB plus the cut line" "$(size "$T/state/run/$id.out")" $(( 65536 + $(printf '\n%s\n' "$cutline" | wc -c) ))
check "the kept output ends with the cut line" "$(tail -n 1 "$T/state/run/$id.out")" "$cutline"
# guard: the cut line means something was cut
id=$(ask "head -c 8388608 /dev/zero | tr '\\0' ' '"); tap "run $id $(hashof "$id")" >/dev/null
check "output of exactly 8 MB has no cut line" "$(grep -a -c -F "$cutline" "$T/state/run/$id.out")" 0
# guard (it also passes with the output going straight to a file): a child that left for a session of its own and kept stdout does not hold the run open
cat > "$T/escape.pl" <<'ESCAPE'
use POSIX ();
if (fork) { select(undef, undef, undef, 0.1) until -s $ARGV[0]; exit 0 }
POSIX::setsid();
open my $f, '>', $ARGV[0] or die; print $f $$; close $f;
sleep 30;
ESCAPE
id=$(ask "perl $T/escape.pl $T/escaped.pid; echo parent-done"); h=$(hashof "$id")
start=$(date +%s); out=$(tap "run $id $h"); took=$(( $(date +%s) - start ))
check "a run ends soon after its command, though an escaped child holds stdout" "$([ "$took" -lt 10 ] && echo soon || echo "$took s")" soon
check "and keeps what the command printed" "$(grep -c '^parent-done$' <<<"$out")" 1
# 8: withdraw and ask --replaces: a queued ask is taken back or replaced, and a tap on the old card runs nothing
rm -f "$T"/ran/*
st() { cat "$T/state/run/$1.status"; }
WITHDRAWN='pocket: This request was withdrawn by the session that sent it.'
superseded() { printf 'pocket: This request was replaced by a newer one (%s); use that notification.' "$1"; }
withdraw() { "$pocket" withdraw "$@"; }                       # id --who who [why]
replace() { printf '%s' "$2" | "$pocket" ask --replaces "$1" --item run-item --who "${3:-test:asker}" --why "newer"; }
entries() { find "$T/state/run" -name '*.cmd' | wc -l | tr -d ' '; }
# everything the queue holds about one entry, so "nothing changed" is checked
kept() { (cd "$T/state/run" && for f in "$1".*; do echo "$f"; cat "$f" 2>/dev/null; done) | cksum; }
w=$(ask "touch $T/ran/w"); wh=$(hashof "$w")
check "withdraw: exit 0" "$(withdraw "$w" --who test:asker 'found a late bug' >/dev/null 2>&1; echo $?)" 0
check "withdraw: status withdrawn" "$(st "$w")" withdrawn
check "withdraw: the why is kept in .withdrawn" "$(cat "$T/state/run/$w.withdrawn" 2>/dev/null)" "found a late bug"
check "withdraw: the why is not in .reason" "$([ -e "$T/state/run/$w.reason" ] && echo there || echo none)" none
check "run on a withdrawn entry says so" "$(said "run $w $wh")" "$WITHDRAWN"
refuse "run on a withdrawn entry" "run $w $wh"
for v in card full hash text show skip; do
  check "$v on a withdrawn entry: the one sentence" "$(said "$v $w")" "$WITHDRAWN"
  check "$v on a withdrawn entry prints nothing on stdout" "$(tap "$v $w" 2>/dev/null)" ""
  refuse "$v on a withdrawn entry" "$v $w"
done
check "show from a shell says the same" "$("$pocket" show "$w" 2>&1)" "$WITHDRAWN"
check "result shows withdrawn and the why" "$("$pocket" result "$w" | tr '\n' '|')" "What: test:asker on run-item: withdrawn|Why: testing|withdrawn: found a late bug|Do: nothing||status withdrawn|"
nw=$(ask "touch $T/ran/nw")
withdraw "$nw" --who test:asker >/dev/null 2>&1
check "withdraw with no why: result has no withdrawn: line" "$("$pocket" result "$nw" | tr '\n' '|')" "What: test:asker on run-item: withdrawn|Why: testing|Do: nothing||status withdrawn|"
# a second withdraw, a done or skipped entry, another session, no entry: one line, exit 1, nothing changed
unchanged() { # name, id, line, command...
  local name=$1 id=$2 line=$3 before count out rc; shift 3
  before=$(kept "$id"); count=$(entries)
  out=$("$@" 2>&1); rc=$?
  check "$name: exit 1" "$rc" 1
  check "$name: one line" "$out" "$line"
  check "$name: nothing changed" "$(kept "$id") $(entries)" "$before $count"
}
unchanged "withdraw twice" "$w" "pocket: already withdrawn" withdraw "$w" --who test:asker again
d=$(ask $'echo fine\n'); tap "run $d $(hashof "$d")" >/dev/null
unchanged "withdraw a done entry" "$d" "pocket: $d is done, not pending: nothing changed" withdraw "$d" --who test:asker
k=$(ask "touch $T/ran/k"); tap "skip $k" >/dev/null
unchanged "withdraw a skipped entry" "$k" "pocket: $k is skipped, not pending: nothing changed" withdraw "$k" --who test:asker
o=$(ask "touch $T/ran/o")
unchanged "withdraw by another session" "$o" "pocket: $o was queued by another session, not test:other: nothing changed" withdraw "$o" --who test:other
unchanged "withdraw an id with no entry" deadbeef "pocket: deadbeef is missing, not pending: nothing changed" withdraw deadbeef --who test:asker
: > "$T/state/run/$o.lock"
unchanged "withdraw while a tap holds the lock" "$o" "pocket: $o is being handled right now: nothing changed" withdraw "$o" --who test:asker
check "withdraw needs --who" "$(withdraw "$o" >/dev/null 2>&1; echo $?)" 2
check "withdraw refuses a bad id" "$(withdraw xyz --who test:asker 2>&1)" "pocket: not an id"
check "withdraw refuses a multi-line why" "$(withdraw "$o" --who test:asker $'a\nb' >/dev/null 2>&1; echo $?)" 2
check "withdraw over ssh is refused" "$(tap "withdraw $o --who test:asker" >/dev/null 2>&1; echo $?)" 2
# ask --replaces
a=$(ask "touch $T/ran/old-a"); ah=$(hashof "$a")
b=$(replace "$a" "touch $T/ran/new-b")
check "replace prints the new id alone" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$b")" 1
check "replace: the old one reads superseded" "$(st "$a")" superseded
check "replace: .withdrawn names the new id" "$(cat "$T/state/run/$a.withdrawn" 2>/dev/null)" "$b"
check "run on the replaced entry names the new id" "$(said "run $a $ah")" "$(superseded "$b")"
refuse "run on the replaced entry" "run $a $ah"
for v in card full hash text show skip; do
  check "$v on a replaced entry: the one sentence" "$(said "$v $a")" "$(superseded "$b")"
done
check "result shows superseded and the new id" "$("$pocket" result "$a" | tr '\n' '|')" "What: test:asker on run-item: superseded|Why: testing|superseded: $b|Do: use the newer request ($b)||status superseded|"
check "the new one runs" "$(tap "run $b $(hashof "$b")" | sed -n 5p)" "status done"
check "only the new command ran" "$(ranfiles) $([ -e "$T/ran/new-b" ] && echo new-b)" "1 new-b"
unchanged "withdraw a replaced entry" "$a" "pocket: $a is superseded, not pending: nothing changed" withdraw "$a" --who test:asker
# --replaces on anything but a pending entry of your own queues nothing
noqueue() { unchanged "replace $1" "$2" "$3" replace "$2" "touch $T/ran/never" "${4:-test:asker}"; }
noqueue "a done entry" "$d" "pocket: ask: $d is done, not pending: nothing queued"
noqueue "a skipped entry" "$k" "pocket: ask: $k is skipped, not pending: nothing queued"
noqueue "a withdrawn entry" "$w" "pocket: ask: $w is withdrawn, not pending: nothing queued"
noqueue "a replaced entry" "$a" "pocket: ask: $a is superseded, not pending: nothing queued"
noqueue "no entry" deadbeef "pocket: ask: deadbeef is missing, not pending: nothing queued"
x=$(ask "touch $T/ran/x")
noqueue "another session's entry" "$x" "pocket: ask: $x was queued by another session, not test:other: nothing queued" test:other
check "and it is still pending" "$(st "$x")" pending
meta=$T/state/run/$x.meta; created=$(sed -n 's/^created //p' "$meta")
chmod 600 "$meta"; sed "s/^created .*/created $(( created - 14460 ))/" "$meta" > "$meta.new" && mv "$meta.new" "$meta"
count=$(entries)
out=$(replace "$x" "touch $T/ran/never" 2>&1); rc=$?
check "replace an expired entry: exit 1, one line" "$rc $out" "1 pocket: ask: $x is expired, not pending: nothing queued"
check "replace an expired entry: queues nothing" "$(entries) $(st "$x")" "$count expired"
r=$(ask "touch $T/ran/r"); : > "$T/state/run/$r.lock"
noqueue "an entry a tap holds" "$r" "pocket: ask: $r is being handled right now: nothing queued"
check "ask refuses a bad --replaces id" "$(replace xyz "echo n" 2>&1 | head -1)" "pocket: ask: --replaces must be an entry id"
# a new text pocket refuses leaves the old one as it was
y=$(ask "touch $T/ran/y")
check "a refused new text: exit 2" "$(replace "$y" "sudo rm x" >/dev/null 2>&1; echo $?)" 2
check "a refused new text: the old one is still pending and unlocked" "$(st "$y") $([ -e "$T/state/run/$y.lock" ] && echo locked || echo free)" "pending free"
# a new entry that cannot be written lets the old one go: a stub ln fails the write
mkdir -p "$T/noln"; printf '#!/bin/sh\nexit 1\n' > "$T/noln/ln"; chmod +x "$T/noln/ln"
count=$(entries)
out=$(PATH=$T/noln:$PATH replace "$y" "echo n" 2>&1); rc=$?
check "a failed write: exit 2" "$rc" 2
check "a failed write says the old one still waits" "$(head -1 <<<"$out")" "pocket: ask: could not write the entry; $y is not replaced and still waits"
check "a failed write: nothing queued, the old one pending and unlocked" "$(entries) $(st "$y") $([ -e "$T/state/run/$y.lock" ] && echo locked || echo free)" "$count pending free"
check "the verb lists name withdraw" "$("$pocket" nosuchverb 2>&1 | sed -n 2p)" "verbs: on off state ask withdraw show result log key shortcut where push version"
# Invoke the losing tap synchronously while replacement owns the lock but has not linked the new entry yet.
# No scheduler timing or retry is involved: the ln fixture calls the tap before allowing replacement to continue.
mkdir "$T/end-race"
cat > "$T/end-race/ln" <<'LINK'
#!/usr/bin/env bash
if [[ ${2:-} == *.meta ]] && [ ! -e "$POCKET_END_RACE_DIR/seen" ]; then
  : > "$POCKET_END_RACE_DIR/seen"
  cat "$POCKET_STATE_DIR/run/$POCKET_END_RACE_ID.status" > "$POCKET_END_RACE_DIR/status"
  SSH_ORIGINAL_COMMAND="run $POCKET_END_RACE_ID $POCKET_END_RACE_HASH" SSH_CONNECTION=test "$POCKET_END_RACE_POCKET" --door \
    > "$POCKET_END_RACE_DIR/run.out" 2> "$POCKET_END_RACE_DIR/run.err"
  echo $? > "$POCKET_END_RACE_DIR/run.rc"
fi
exec "$POCKET_END_RACE_LN" "$@"
LINK
cat > "$T/end-race/link" <<'LOCK'
#!/usr/bin/env bash
"$POCKET_END_RACE_LINK" "$@" || exit $?
SSH_ORIGINAL_COMMAND="run $POCKET_END_RACE_ID $POCKET_END_RACE_HASH" SSH_CONNECTION=test "$POCKET_END_RACE_POCKET" --door \
  > "$POCKET_END_RACE_DIR/lock-run.out" 2> "$POCKET_END_RACE_DIR/lock-run.err"
echo $? > "$POCKET_END_RACE_DIR/lock-run.rc"
exit 0
LOCK
chmod +x "$T/end-race/ln" "$T/end-race/link"
q=$(ask "touch $T/ran/end-race"); qh=$(hashof "$q")
end_race_ln=$(command -v ln); end_race_link=$(command -v link)
new=$(PATH="$T/end-race:$PATH" POCKET_END_RACE_DIR="$T/end-race" POCKET_END_RACE_ID="$q" POCKET_END_RACE_HASH="$qh" \
  POCKET_END_RACE_POCKET="$pocket" POCKET_END_RACE_LN="$end_race_ln" POCKET_END_RACE_LINK="$end_race_link" \
  replace "$q" 'echo newer' 2> "$T/end-race/replace.err"); rc=$?
check 'replacement with a synchronous losing tap succeeds' "$rc" 0
check 'the losing tap ran before replacement published its status' "$(cat "$T/end-race/status")" pending
check 'a tap while replacement owns the lock refuses' "$(cat "$T/end-race/run.rc")" 2
check 'a tap while replacement owns the lock returns no stdout' "$(cat "$T/end-race/run.out")" ''
check 'a tap while replacement owns the lock names the pending end' "$(cat "$T/end-race/run.err")" \
  'pocket: This request is being withdrawn or replaced; tap again for its status.'
check 'the ending purpose is visible at the instant its lock is published' "$(cat "$T/end-race/lock-run.rc")" 2
check 'a tap at lock publication returns no stdout' "$(cat "$T/end-race/lock-run.out")" ''
check 'a tap at lock publication names the pending end' "$(cat "$T/end-race/lock-run.err")" \
  'pocket: This request is being withdrawn or replaced; tap again for its status.'
check 'the losing tap ran no command' "$([ -e "$T/ran/end-race" ] && echo ran || echo not)" not
check 'replacement still publishes its final status' "$(st "$q")" superseded
check 'the replacement id is stored on the ended entry' "$(cat "$T/state/run/$q.withdrawn")" "$new"
# Ending operations must also respect legacy directory locks and dangling symlink locks, never link into them.
for legacy in directory symlink; do
  q=$(ask 'echo legacy')
  if [ "$legacy" = directory ]; then mkdir "$T/state/run/$q.lock"; else ln -s "$T/no-lock-target" "$T/state/run/$q.lock"; fi
  unchanged "withdraw with a legacy $legacy lock" "$q" "pocket: $q is being handled right now: nothing changed" withdraw "$q" --who test:asker
  noqueue "with a legacy $legacy lock" "$q" "pocket: ask: $q is being handled right now: nothing queued"
done
# 9: races on one entry, in two background processes: exactly one wins, the other is refused
both=0
for i in $(seq 40); do
  q=$(ask "echo x >> $T/ran/wrace$i")
  ( withdraw "$q" --who test:asker >/dev/null 2>&1; echo $? > "$T/w1.rc" ) &
  ( withdraw "$q" --who test:asker >/dev/null 2>&1; echo $? > "$T/w2.rc" ) &
  wait
  [ "$(cat "$T/w1.rc" "$T/w2.rc" | sort | tr '\n' ' ')" = "0 1 " ] && [ "$(st "$q")" = withdrawn ] || both=$((both + 1))
done
check "40 races of two withdraws: one wins each" "$both" 0
bad=0
for i in $(seq 40); do
  q=$(ask "echo x >> $T/ran/vrace$i"); qh=$(hashof "$q")
  ( tap "run $q $qh" >/dev/null 2>&1; echo $? > "$T/r.rc" ) &
  ( withdraw "$q" --who test:asker >/dev/null 2>&1; echo $? > "$T/w.rc" ) &
  wait
  ran=$([ -e "$T/ran/vrace$i" ] && echo ran || echo not)
  case "$(cat "$T/r.rc") $(cat "$T/w.rc") $ran $(st "$q")" in
    "0 1 ran done"|"2 0 not withdrawn") ;;
    *) bad=$((bad + 1)) ;;
  esac
done
check "40 races of a run and a withdraw: one wins each" "$bad" 0
bad=0
race_losses=''
for i in $(seq 40); do
  q=$(ask "echo x >> $T/ran/prace$i"); qh=$(hashof "$q"); count=$(entries)
  ( tap "run $q $qh" > "$T/r.out" 2> "$T/r.err"; echo $? > "$T/r.rc" ) &
  ( replace "$q" "echo newer" > "$T/w.out" 2> "$T/w.err"; echo $? > "$T/w.rc" ) &
  wait
  ran=$([ -e "$T/ran/prace$i" ] && echo ran || echo not)
  run_rc=$(cat "$T/r.rc"); replace_rc=$(cat "$T/w.rc")
  race_status=$(st "$q"); new_entries=$(( $(entries) - count ))
  case "$run_rc $replace_rc $ran $race_status $new_entries" in
    "0 1 ran done 0"|"2 0 not superseded 1") ;;
    *) bad=$((bad + 1))
       race_detail="race=$i id=$q run_rc=$run_rc replace_rc=$replace_rc ran=$ran status=$race_status new_entries=$new_entries"
       for race_stream in run_stdout=r.out run_stderr=r.err replace_stdout=w.out replace_stderr=w.err; do
         race_text=$(cat "$T/${race_stream#*=}"; printf x); race_text=${race_text%x}
         printf -v race_quoted '%q' "$race_text"
         race_detail+=" ${race_stream%%=*}=$race_quoted"
       done
       race_losses+="${race_losses:+ | }$race_detail" ;;
  esac
done
check "40 races of a run and a replace: one wins each" "$bad" 0
# One physical FAIL line keeps every losing tuple in the runner's bounded tail, with newlines escaped byte-for-byte.
[ "$bad" = 0 ] || printf 'FAIL run/replace losing tuples: %s\n' "$race_losses"
# the raw output has no name on disk: none while the run is going, and none after pocket is stopped
tok=ghp_$(printf 'A%.0s' {1..36})
held() { find "$T/state" -type f -exec grep -lF "$tok" {} + 2>/dev/null | wc -l | tr -d ' '; }   # regular files only: reading the pipe would block   # files under the run folder that hold the token
for sig in TERM KILL; do
  rm -f "$T/ran/printed"
  # shellcheck disable=SC2016  # the queued command expands these, not this script
  q=$(ask 'a=gh; printf "%sp_%s\n" "$a" "$(printf "A%.0s" {1..36})"; : > '"$T"'/ran/printed; sleep 60'); qh=$(hashof "$q")
  SSH_ORIGINAL_COMMAND="run $q $qh" SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door >"$T/int.out" 2>&1 &
  ppid=$!
  for _ in $(seq 600); do [ -e "$T/ran/printed" ] && break; sleep 0.1; done   # a loaded host starts it late
  sleep 1   # let the writer take it
  check "$sig: the command printed" "$([ -e "$T/ran/printed" ] && echo yes)" yes
  check "$sig: while the run goes, no file holds the token" "$(held)" 0
  kids=$(pgrep -P "$ppid" | tr '\n' ' ')
  kill -"$sig" "$ppid"; { wait "$ppid"; } 2>/dev/null
  check "$sig: once pocket is stopped, no file holds the token" "$(held)" 0
  kill -KILL -- "-$(cat "$T/state/run/$q.pgid")" 2>/dev/null
  for k in $kids; do pkill -KILL -P "$k" 2>/dev/null; kill -KILL "$k" 2>/dev/null; done
done

# the command gets neither handle on the raw output
# shellcheck disable=SC2016  # the queued command expands these, not this script
q=$(ask 'for f in 7 8; do { : >&$f; } 2>/dev/null && echo "open $f"; { : <&$f; } 2>/dev/null && echo "open $f"; done; echo looked'); qh=$(hashof "$q")
out=$(tap "run $q $qh")
check "the command sees neither handle" "$(grep -c '^open ' <<<"$out") $(grep -c '^looked$' <<<"$out")" "0 1"

# a run that cannot be prepared does not start the command, and says so
mkdir -p "$T/stub"
for broken in mktemp mkfifo rm; do
  rm -f "$T"/stub/*
  # shellcheck disable=SC2016  # the stub reads its own arguments
  printf '#!/usr/bin/env bash\ncase "$*" in *.work.*) exit 1 ;; esac\nexec %s "$@"\n' "$(command -v "$broken")" > "$T/stub/$broken"
  chmod +x "$T/stub/$broken"
  q=$(ask "touch $T/ran/prep-$broken"); qh=$(hashof "$q")
  out=$(PATH=$T/stub:$PATH tap "run $q $qh" 2>&1); rc=$?
  check "$broken fails: pocket exits 1" "$rc" 1
  check "$broken fails: the command did not run" "$([ -e "$T/ran/prep-$broken" ] && echo ran || echo not)" not
  check "$broken fails: the entry is failed, exit 1" "$(cat "$T/state/run/$q.status") $(cat "$T/state/run/$q.rc" 2>/dev/null)" "failed 1"
  check "$broken fails: the output says so" "$(grep -c 'pocket could not prepare the run; the command was not started' <<<"$out")" 1
done
# Recording the start is part of preparation: if it fails, the command must not start.
q=$(ask "touch $T/ran/prep-started"); qh=$(hashof "$q")
mkdir "$T/state/run/$q.started"
out=$(tap "run $q $qh" 2>&1); rc=$?
check "start record fails: pocket exits 1" "$rc" 1
check "start record fails: the command did not run" "$([ -e "$T/ran/prep-started" ] && echo ran || echo not)" not
check "start record fails: the entry is failed, exit 1" "$(cat "$T/state/run/$q.status") $(cat "$T/state/run/$q.rc" 2>/dev/null)" "failed 1"
check "start record fails: the output says so" "$(grep -c 'pocket could not prepare the run; the command was not started' <<<"$out")" 1
# hidden and direction-changing characters: refused in --why, --does and a withdraw reason, hidden in a stored entry
for u in '\xe2\x80\xa8:U+2028' '\xe2\x80\xae:U+202E' '\xe2\x80\x8b:U+200B' '\xc2\xad:U+00AD' '\xf3\xa0\x81\x81:a tag character' '\xc2\x9b:a C1 control' '\xe1\x85\x9f:U+115F' '\xe1\x85\xa0:U+1160' '\xe3\x85\xa4:U+3164' '\xef\xbe\xa0:U+FFA0'; do
  bad=$(printf '%b' "${u%%:*}"); name=${u#*:}
  count=$(find "$T/state/run" -name "*.meta" | wc -l)
  err=$(printf 'echo a' | "$pocket" ask --item run-item --who test:asker --why "a${bad}b" 2>&1); rc=$?
  check "ask refuses a --why with $name" "$rc $(grep -c 'ask: --why has an invisible or direction-changing Unicode character' <<<"$err")" "2 1"
  err=$(printf 'echo a' | "$pocket" ask --item run-item --who test:asker --why ok --does "a${bad}b" 2>&1); rc=$?
  check "ask refuses a --does with $name" "$rc $(grep -c 'ask: --does has an invisible or direction-changing Unicode character' <<<"$err")" "2 1"
  check "$name: nothing queued" "$(find "$T/state/run" -name "*.meta" | wc -l)" "$count"
  q=$(ask 'echo a')
  err=$("$pocket" withdraw "$q" --who test:asker "a${bad}b" 2>&1); rc=$?
  check "withdraw refuses a reason with $name" "$rc $(grep -c 'withdraw: the why has an invisible or direction-changing Unicode character' <<<"$err") $(cat "$T/state/run/$q.status")" "2 1 pending"
done
for u in '\xc2\xad:U+00AD' '\xf3\xa0\x81\x81:a tag character'; do
  bad=$(printf '%b' "${u%%:*}"); name=${u#*:}
  printf 'echo a%sb\n' "$bad" | "$pocket" ask --item run-item --who test:asker --why z >/dev/null 2>&1
  check "ask refuses a command with $name" "$?" 2
  q=$(ask "touch $T/ran/uni-orig"); chmod 600 "$T/state/run/$q.cmd"
  printf 'touch %s/ran/hidden%s\n' "$T" "$bad" > "$T/state/run/$q.cmd"; refp "$q"
  outq=$(tap "run $q $(shasum -a 256 < "$T/state/run/$q.cmd" | cut -d' ' -f1)" 2>&1)
  check "run refuses a rewritten entry with $name" "$? $(find "$T/ran" -name "hidden*" | wc -l | tr -d " ")" "2 0"
  check "and gives its own reason, not the changed-text one" "$(grep -c "changed after it was sent" <<<"$outq")" 0
done
check "ordinary Unicode fields still queue" "$(printf 'echo a' | "$pocket" ask --item run-item --who test:asker --why $'caf\xc3\xa9 \xe6\x97\xa5\xe6\x9c\xac \xf0\x9f\x98\x80' --does $'caf\xc3\xa9 \xf0\x9f\x98\x80' 2>/dev/null | grep -c -E '^[0-9a-f]{8}$')" 1
# a stored entry from before the upgrade, or edited on disk
bad=$(printf '\xe2\x80\xa8')
q=$(printf 'echo whole\n' | "$pocket" ask --item run-item --who test:asker --why plain --does plain 2>/dev/null)
chmod 600 "$T/state/run/$q.meta"
LC_ALL=C sed -e "s/^why .*/why FORGE${bad}why/" -e "s/^does .*/does FORGE${bad}does/" "$T/state/run/$q.meta" > "$T/meta" && cat "$T/meta" > "$T/state/run/$q.meta"
for v in card show full result; do
  case $v in show|result) out=$("$pocket" "$v" "$q" 2>&1) ;; *) out=$(tap "$v $q" 2>&1) ;; esac
  check "$v hides a stored field" "$(grep -c FORGE <<<"$out") $(grep -c 'hidden characters removed' <<<"$out" | sed 's/[1-9][0-9]*/some/')" "0 some"
done
check "the command below stays whole" "$("$pocket" show "$q" | grep -c '^echo whole$')" 1
q=$(ask 'echo a'); "$pocket" withdraw "$q" --who test:asker plain >/dev/null
chmod 600 "$T/state/run/$q.withdrawn"; printf 'FORGE%sreason\n' "$bad" > "$T/state/run/$q.withdrawn"
out=$("$pocket" result "$q" 2>&1)
check "result hides a stored withdraw reason" "$(grep -c FORGE <<<"$out") $(grep -c '^withdrawn: (hidden characters removed)$' <<<"$out")" "0 1"

# A tapped release line can start a detached tmux session. Use only these two sockets in a private temp directory;
# a missing session after a successful tap reproduces the reported problem, while a failed install is a fixture fault.
detached_tmux_checks() (
  fail=0
  export TMUX_TMPDIR=$T/tmux
  mkdir -p "$TMUX_TMPDIR"
  unset TMUX TMUX_PANE
  socket1=pocket-${T##*.}-1; socket2=pocket-${T##*.}-2
  stop_tmux() { "$tmux_bin" -L "$1" -f /dev/null kill-server >/dev/null 2>&1 || :; }
  alive_tmux() { "$tmux_bin" -L "$1" -f /dev/null has-session -t t >/dev/null 2>&1; }
  trap 'stop_tmux "$socket1"; stop_tmux "$socket2"' EXIT

  tap_tmux() {  # label, socket, session command
    local label=$1 socket=$2 session_command=$3 command id out rc status
    printf -v command '%q -L %q -f /dev/null new-session -d -s t %q' "$tmux_bin" "$socket" "$session_command"
    if ! id=$(ask "$command" 2>"$T/tmux-ask.err") || ! [[ $id =~ ^[0-9a-f]{8}$ ]]; then
      echo "FAIL $label: ask failed (setup fault): $id"; cat "$T/tmux-ask.err"; return 1
    fi
    out=$(tap "run $id $(hashof "$id")" 2>"$T/tmux-run.err"); rc=$?
    status=$(sed -n 5p <<<"$out")
    check "$label: run ended status done" "$status" 'status done'
    if [ "$rc" != 0 ] || [ "$status" != 'status done' ]; then
      echo "FAIL $label: tap failed (setup fault), exit $rc"; printf '%s\n' "$out"; cat "$T/tmux-run.err"; return 1
    fi
  }

  tap_tmux 'detached tmux' "$socket1" "sleep 30; touch $T/tmux-one-finished" || exit 1
  sleep 2
  if alive_tmux "$socket1"; then
    check 'detached tmux: session alive two seconds after the run' alive alive
  else
    echo 'FAIL detached tmux: session died two seconds after status done (reproduced)'; exit 1
  fi
  stop_tmux "$socket1"

  # As in unit-door.sh, install into a scratch home, then patch only the absolute ps reader in a copy of the installed
  # file. This admits the simulated door without reintroducing the checkout seam into installed pocket.
  door_setup "$T/h2"
  export POCKET_STATE_DIR=$T/state2
  if ! "$BASH" "$here/../install.sh" > "$T/install-one.out" 2>&1; then
    echo 'FAIL detached tmux reinstall: first install failed (setup fault)'; cat "$T/install-one.out"; exit 1
  fi
  installed=$HOME/.local/bin/pocket; probe=$HOME/.local/bin/installed-probe
  printf '#!/bin/sh\nprintf "1 0 sshd\\n"\n' > "$T/ps-fixture"; chmod 755 "$T/ps-fixture"
  # Copy as install.sh does, using a rename so replacing the probe does not truncate an executing script.
  cat > "$T/copy-probe" <<'COPY_PROBE'
#!/bin/bash
set -eu
grep -qF '/bin/ps' "$1"
tmp=$(mktemp "$2.XXXXXX")
trap 'rm -f "$tmp"' EXIT
sed "s|/bin/ps|$3|g" "$1" > "$tmp"
chmod 755 "$tmp"
mv -f "$tmp" "$2"
COPY_PROBE
  chmod 755 "$T/copy-probe"
  if ! "$T/copy-probe" "$installed" "$probe" "$T/ps-fixture"; then
    echo 'FAIL detached tmux reinstall: first probe copy failed (setup fault)'; exit 1
  fi
  pocket=$probe
  C=$T/i2
  mkdir -p "$C/assets"
  cp -R "$here/../install.sh" "$here/../VERSION" "$here/../bin" "$here/../lib" "$here/../examples" "$C/" || exit 1
  cp "$here/../assets/shortcut-icon.png" "$C/assets/" || exit 1
  printf '\n# detached tmux second install\n' >> "$C/bin/pocket"

  # Keep the suite's bash selection for both installs, including its .no-homebrew marker under the bash 3.2 run.
  # The second install can overlap the tap. Its final marker waits for the tap to return, so an early successful
  # install alone cannot hide a session that pocket killed while finishing the run.
  {
    printf 'export HOME=%q PATH=%q\n' "$HOME" "$PATH"
    cat <<REINSTALL
"$BASH" "$C/install.sh" > "$T/install-two.out" 2>&1
rc=\$?
printf '%s\n' "\$rc" > "$T/install-two.rc"
[ "\$rc" = 0 ] || exit "\$rc"
"$T/copy-probe" "$installed" "$probe" "$T/ps-fixture" >> "$T/install-two.out" 2>&1
rc=\$?
printf '%s\n' "\$rc" > "$T/probe-two.rc"
[ "\$rc" = 0 ] || exit "\$rc"
for ((n=0; n<300; n++)); do [ -e "$T/tmux-tap-ended" ] && break; sleep 0.1; done
[ -e "$T/tmux-tap-ended" ] || exit 1
touch "$T/tmux-two-finished"
REINSTALL
  } > "$T/reinstall"
  tap_tmux 'detached tmux reinstall' "$socket2" "exec /bin/bash $T/reinstall" || exit 1
  : > "$T/tmux-tap-ended"
  for ((n=0; n<300; n++)); do
    [ -e "$T/tmux-two-finished" ] && break
    alive_tmux "$socket2" || break
    sleep 0.1
  done
  # Recheck the marker after has-session: the server can exit just as the last poll is made.
  still_alive=no
  if alive_tmux "$socket2"; then still_alive=yes; fi
  install_rc=$(cat "$T/install-two.rc" 2>/dev/null)
  probe_rc=$(cat "$T/probe-two.rc" 2>/dev/null)
  if [ -n "$install_rc" ] && [ "$install_rc" != 0 ]; then
    echo "FAIL detached tmux reinstall: install failed, exit $install_rc (setup fault)"
    cat "$T/install-two.out"; exit 1
  elif [ -n "$probe_rc" ] && [ "$probe_rc" != 0 ]; then
    echo "FAIL detached tmux reinstall: probe replacement failed, exit $probe_rc (setup fault)"
    cat "$T/install-two.out"; exit 1
  elif [ -e "$T/tmux-two-finished" ]; then
    check 'detached tmux reinstall: second install exit' "$install_rc" 0
    check 'detached tmux reinstall: probe copy exit' "$probe_rc" 0
    check 'detached tmux reinstall: changed pocket replaced the running probe' "$(grep -cFx '# detached tmux second install' "$probe")" 1
    check 'detached tmux reinstall: outcome' finished finished
  elif [ "$still_alive" = yes ]; then
    echo 'FAIL detached tmux reinstall: session alive but did not finish within 30 seconds (setup fault)'
    [ ! -f "$T/install-two.out" ] || cat "$T/install-two.out"
    exit 1
  else
    echo "FAIL detached tmux reinstall: session died (reproduced); install exit=${install_rc:-not recorded}, probe exit=${probe_rc:-not recorded}"
    [ ! -f "$T/install-two.out" ] || cat "$T/install-two.out"
    exit 1
  fi
  stop_tmux "$socket2"
  exit "$fail"
)
if tmux_bin=$(command -v tmux); then
  detached_tmux_checks || fail=1
else
  echo 'skipped detached tmux checks: no tmux on this host'
fi

rm -f "$T"/ran/*
exit $fail
