#!/usr/bin/env bash
# Tests for the door verb `lob txt`: text from the phone is stored on the computer, one file each, with a receipt. Run with:
#   bash tests/test-lob.sh
# Bash 3.2 compatible. No test here puts text in a place a person reads: a marker is looked for in the log and the answers.
set -u
export POCKET_NOTIFY=none
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$T"' EXIT
export POCKET_STATE_DIR=$T/state POCKET_KILL_GRACE=1
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
L=$T/state/lobs LOG=$T/state/taps.log
# lob <words...>: stdin goes to the verb; prints "<exit>" and leaves stdout in $T/out, stderr in $T/err
lob() { SSH_ORIGINAL_COMMAND="${*:-lob txt}" SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door > "$T/out" 2> "$T/err"; echo $?; }
send() { printf '%s' "$1" | lob lob txt; }   # text from a string
nfiles() { find "$L" -mindepth 1 2>/dev/null | wc -l | tr -d ' '; }
errlines() { wc -l < "$T/err" | tr -d ' '; }
lastlog() { tail -n 1 "$LOG" 2>/dev/null | cut -d' ' -f2-5; }
logcount() { wc -l < "$LOG" 2>/dev/null | tr -d ' '; }
real_head=$(command -v head)
refused() {  # <name> <exit now> <log word> <reason text>; exit 2, one stderr line with its own reason, nothing in lobs, one log line `lob - - <word>`
  check "$1: exit 2, one line on stderr, nothing stored" "$2:$(errlines):$(nfiles)" "2:1:0"
  check "$1: the line gives its own reason" "$(grep -c -F -- "$4" "$T/err")" 1
  check "$1: the log says $3 with no id" "$(lastlog)" "lob - - $3"
}

export POCKET_LOB=on
# 1: stored whole, with the modes, and the answer is the receipt
rc=$(send $'hello\nworld\n')
id=$(sed -n 's/^lob \([0-9a-f]\{8\}\)$/\1/p' "$T/out")
check "lob on: exit 0 and the answer is 'lob <8 hex>'" "$rc:$([ -n "$id" ] && echo receipt)" "0:receipt"
check "the file holds exactly the bytes sent" "$(cmp -s "$L/$id.txt" <(printf 'hello\nworld\n') && echo same)" same
check "the file is mode 600 and the folder 700" "$(find "$L/$id.txt" -perm 600 | wc -l | tr -d ' '):$(find "$L" -maxdepth 0 -perm 700 | wc -l | tr -d ' ')" "1:1"
check "the log line holds the id, no fingerprint, and stored" "$(lastlog)" "lob $id - stored"
check "no temporary file is left" "$(find "$L" -name '.new-*' | wc -l | tr -d ' ')" 0
rm -rf "$L"; mkdir -p "$L"; chmod 755 "$L"
rc=$(send "x"); check "a lobs folder at 755 is made 700" "$rc:$(find "$L" -maxdepth 0 -perm 700 | wc -l | tr -d ' ')" "0:1"
rm -rf "$L"
# 2: byte for byte
printf 'no newline at the end' | lob lob txt > /dev/null; f=$(ls "$L"/*.txt); check "text with no final newline is kept as it is" "$(cmp -s "$f" <(printf 'no newline at the end') && echo same)" same
rm -rf "$L"; printf '\n\n\na\n\n' | lob lob txt > /dev/null; f=$(ls "$L"/*.txt); check "several newlines are kept" "$(cmp -s "$f" <(printf '\n\n\na\n\n') && echo same)" same
rm -rf "$L"; printf 'caf\xc3\xa9 \xf0\x9f\x90\xb1 \xf4\x8f\xbf\xbf' | lob lob txt > /dev/null; f=$(ls "$L"/*.txt); check "multi-byte text up to U+10FFFF is kept" "$(cmp -s "$f" <(printf 'caf\xc3\xa9 \xf0\x9f\x90\xb1 \xf4\x8f\xbf\xbf') && echo same)" same
rm -rf "$L"; head -c 65536 /dev/zero | tr '\0' 'a' | lob lob txt > /dev/null; f=$(ls "$L"/*.txt); check "exactly 65,536 bytes is stored whole" "$(wc -c < "$f" | tr -d ' ')" 65536
rm -rf "$L"
# 3: off, unset, a bad value
unset POCKET_LOB; rc=$(send "x")
check "lob unset: exit 2, one line naming the key, nothing stored" "$rc:$(errlines):$(grep -c 'lob=on' "$T/err"):$(nfiles)" "2:1:1:0"
export POCKET_LOB=off; rc=$(send "x"); check "lob off: exit 2, one line naming the key, nothing stored" "$rc:$(errlines):$(grep -c 'lob=on' "$T/err"):$(nfiles)" "2:1:1:0"
export POCKET_LOB=maybe; rc=$(send "x"); check "lob maybe: a bad config naming the key, exit 2, nothing stored" "$rc:$(grep -c "lob must be on or off, not 'maybe'" "$T/err"):$(nfiles)" "2:1:0"
export POCKET_LOB=on
# 4: refusals, each with its own reason, nothing left
: > "$LOG"; rm -rf "$L"
rc=$(printf '' | lob lob txt); refused "empty text" "$rc" refused "the text is empty"
rc=$(head -c 65537 /dev/zero | tr '\0' 'a' | lob lob txt); refused "65,537 bytes" "$rc" refused "the text is over 65536 bytes"
rc=$(printf 'a\0b' | lob lob txt); refused "a NUL byte" "$rc" refused "the text holds a NUL byte"
for bad in 'ff' 'e2 82' 'ed a0 80' 'f4 90 80 80' 'c0 af'; do
  rc=$(printf '%b' "$(for b in $bad; do printf '\\x%s' "$b"; done)" | lob lob txt); refused "invalid UTF-8 ($bad)" "$rc" refused "the text is not valid UTF-8"
done
for words in 'lob' 'lob foo' 'lob txt x' 'lob TXT' 'lob txt txt'; do
  rc=$(printf 'x' | lob "$words"); refused "the words '$words'" "$rc" bad-request "lob takes the one word: txt"
done
# 5: a stall ends at 30 seconds, with one line, nothing left, no reader running
mkdir -p "$T/stub-pid"; printf '#!/bin/sh\necho $$ > "%s/headpid"\nexec "%s" "$@"\n' "$T" "$real_head" > "$T/stub-pid/head"; chmod 755 "$T/stub-pid/head"
mkfifo "$T/ff"; ( printf 'abc'; exec sleep 90 ) > "$T/ff" & wpid=$!
start=$SECONDS
rc=$(PATH=$T/stub-pid:$PATH lob lob txt < "$T/ff"); took=$((SECONDS - start))
writer_alive=$(kill -0 "$wpid" 2>/dev/null && echo yes)
kill "$wpid" 2>/dev/null
check "a stall: the writer was still sending when the reader gave up" "$writer_alive" yes
check "a stall: exit 2 after about 30 seconds" "$rc:$([ "$took" -ge 29 ] && [ "$took" -le 60 ] && echo about30)" "2:about30"
check "a stall: one line on stderr with its own reason, nothing stored" "$(errlines):$(grep -c -F 'did not all arrive' "$T/err"):$(nfiles)" "1:1:0"
check "a stall: the reader was started and is gone" "$([ -s "$T/headpid" ] && echo started):$(kill -0 "$(cat "$T/headpid")" 2>/dev/null && echo running || echo gone)" "started:gone"
# 5b: a signal while the text arrives leaves no temporary file and no reader
rm -f "$T/headpid"; rm -rf "$L"; mkfifo "$T/ff2"; ( printf 'abc'; exec sleep 90 ) > "$T/ff2" & wpid=$!
PATH=$T/stub-pid:$PATH SSH_ORIGINAL_COMMAND='lob txt' SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door < "$T/ff2" > "$T/out" 2> "$T/err" & ppid=$!
n=0; while [ $n -lt 50 ] && [ ! -s "$T/headpid" ]; do sleep 0.1; n=$((n + 1)); done
kill -TERM "$ppid" 2>/dev/null; wait "$ppid" 2>/dev/null; kill "$wpid" 2>/dev/null
check "a signal during the wait: nothing stored, no temporary file left" "$(nfiles)" 0
check "a signal during the wait: one line on stderr with its own reason, and the log says refused with no id" "$(errlines):$(grep -c -F 'stopped by a signal' "$T/err"):$(lastlog)" "1:1:lob - - refused"
check "a signal during the wait: the reader is gone" "$([ -s "$T/headpid" ] && echo started):$(kill -0 "$(cat "$T/headpid")" 2>/dev/null && echo running || echo gone)" "started:gone"
# 6: the reader fails part way
mkdir -p "$T/stub-headfail"; printf '#!/bin/sh\nprintf abc\nexit 1\n' > "$T/stub-headfail/head"; chmod 755 "$T/stub-headfail/head"
rc=$(printf 'text' | PATH=$T/stub-headfail:$PATH lob lob txt); refused "a reader that fails" "$rc" refused "the text could not be read all the way"
# 7: the limit
rm -rf "$L"; mkdir -p "$L"; chmod 700 "$L"
n=0; while [ $n -lt 199 ]; do printf 'x' > "$L/$(printf '%08x' "$n").txt"; n=$((n + 1)); done
mkdir "$L/0000ffff.txt"; ln -s /etc/hosts "$L/0000fffe.txt"; : > "$L/notalob.txt"; : > "$L/.new-abc"; : > "$L/0000fffg.txt"
rc=$(send "199 there, this one is stored"); check "199 lobs there, and things that are not lobs: the next is stored" "$rc" 0
rc=$(send "the 201st"); check "200 lobs there: the next is refused, exit 2, one line with its own reason" "$rc:$(errlines):$(grep -c -F 'texts here already' "$T/err")" "2:1:1"
check "the refusal removed none and left no file" "$(find "$L" -type f -name '[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f].txt' | wc -l | tr -d ' '):$(find "$L" -name '.new-*' | wc -l | tr -d ' ')" "200:1"
# 8: not from a shell, not without sshd
rc=$(printf 'x' | "$pocket" lob txt > /dev/null 2> "$T/err"; echo $?); check "from a shell on the computer: lob txt is refused with its own reason" "$rc:$(grep -c "works only over the phone's ssh door" "$T/err"):$(errlines)" "2:1:1"
printf 'self 1 1000 bash\n' > "$POCKET_TEST_PROCESS_TABLE"
rc=$(printf 'x' | SSH_ORIGINAL_COMMAND='lob txt' "$pocket" --door > /dev/null 2> "$T/err"; echo $?); check "--door with no sshd above: refused" "$rc:$(grep -c 'only through sshd' "$T/err")" "2:1"
printf 'self 1 0 sshd\n' > "$POCKET_TEST_PROCESS_TABLE"
# 9: an id that is taken, and a queue entry with the same id
rm -rf "$L"; : > "$LOG"
printf 'echo hi' | "$pocket" ask --item i --who test:asker --why t > /dev/null; qid=$(basename "$(ls "$T"/state/run/*.meta)" .meta)
mkdir -p "$L" "$T/stub-od"; chmod 700 "$L"; printf 'first' > "$L/$qid.txt"; cp "$T/state/run/$qid.meta" "$T/state/run/00112233.meta"
# shellcheck disable=SC2016 # the stub's own variables, expanded when it runs
printf '#!/bin/sh\nn=$(cat "%s/n" 2>/dev/null || echo 0); echo $((n+1)) > "%s/n"\nif [ "$n" = 0 ]; then echo " %s"; else echo " 00 11 22 33"; fi\n' "$T" "$T" "$(printf '%s' "$qid" | sed 's/../& /g')" > "$T/stub-od/od"; chmod 755 "$T/stub-od/od"
rc=$(printf 'second' | PATH=$T/stub-od:$PATH lob lob txt)
check "a taken id: the first file is unchanged, the next id is used" "$(cat "$L/$qid.txt"):$(cat "$L/00112233.txt" 2>/dev/null)" "first:second"
check "a queue entry with the same id: the log line has the lob's id and no fingerprint" "$(lastlog)" "lob 00112233 - stored"
# an od that always gives a taken id: refused after a few tries, the first file unchanged, nothing left
printf '#!/bin/sh\necho " %s"\n' "$(printf '%s' "$qid" | sed 's/../& /g')" > "$T/stub-od/od"
rc=$(printf 'third' | PATH=$T/stub-od:$PATH lob lob txt)
check "an od that always gives a taken id: exit 2, one line, the first file unchanged, nothing left" "$rc:$(errlines):$(cat "$L/$qid.txt"):$(find "$L" -name '.new-*' | wc -l | tr -d ' ')" "2:1:first:0"
rm -rf "$T/stub-od"
# 10: a lobs folder that is a link stops this verb and no other
rm -rf "$L"; mkdir "$T/elsewhere"; ln -s "$T/elsewhere" "$L"
rc=$(send "x"); check "a lobs folder that is a link: refused with its own reason, nothing written through it" "$rc:$(errlines):$(grep -c -F 'lobs folder is a link' "$T/err"):$(find "$T/elsewhere" | wc -l | tr -d ' ')" "2:1:1:1"
check "a lobs folder that is a link stops no other verb" "$(SSH_ORIGINAL_COMMAND=state SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door > /dev/null 2>&1; echo $?)" 0
rm -f "$L"
# 11: the text is nowhere but its file
rm -rf "$L"; : > "$LOG"
nomarker() { check "$1: the marker is in no log line, answer or error" "$(cat "$LOG" "$T/out" "$T/err" | grep -c LOBMARKER)" 0; }
send "LOBMARKER-7731 and more" > /dev/null; nomarker "a stored text"
head -c 70000 /dev/zero | tr '\0' 'a' | { printf 'LOBMARKER-7731'; cat; } | lob lob txt > /dev/null; nomarker "a text over the limit"
printf 'LOBMARKER-7731\377' | lob lob txt > /dev/null; nomarker "a text that is not UTF-8"
check "stored and refused each add one log line" "$(logcount)" 3
exit $fail
