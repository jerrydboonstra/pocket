#!/usr/bin/env bash
# Tests for the computer's half of `lob`: `pocket lob show|list|clear` from a shell, and the cleanup each arriving `lob txt` runs. Run with:
#   bash tests/test-lob-mac.sh
# Bash 3.2 compatible. Times are set with python's utime so they mean the same on macOS and GNU.
set -u
export POCKET_NOTIFY=none
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX)
trap 'kill $(jobs -p) 2>/dev/null; chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
export POCKET_STATE_DIR=$T/state POCKET_KILL_GRACE=1
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
L=$T/state/lobs LOG=$T/state/taps.log
# door <words...>: over the door, stdin to the verb; prints the exit, leaves stdout in $T/out and stderr in $T/err
door() { SSH_ORIGINAL_COMMAND="${*:-lob txt}" SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door > "$T/out" 2> "$T/err"; echo $?; }
send() { printf '%s' "$1" | door lob txt; }
# lm <words...>: from a shell on the computer
lm() { env -u SSH_ORIGINAL_COMMAND -u SSH_CONNECTION "$pocket" lob "$@" < /dev/null > "$T/out" 2> "$T/err"; echo $?; }
errlines() { wc -l < "$T/err" | tr -d ' '; }
fresh() { rm -rf "$L"; mkdir -p "$L"; chmod 700 "$L"; }
setage() { python3 -I -c 'import os, sys, time; t = time.time() - float(sys.argv[2]); os.utime(sys.argv[1], (t, t))' "$1" "$2"; }
mk() { printf '%s' "${3:-text}" > "$L/$1.txt"; chmod 600 "$L/$1.txt"; setage "$L/$1.txt" "$2"; }   # <id> <age in seconds> [text]
there() { [ -e "$1" ] || [ -L "$1" ] && echo yes || echo no; }
DAY=86400
export POCKET_LOB=on

# 1: show prints the path, the size, the time, an empty line, then the text; no control or direction character reaches the output
fresh; printf 'a\033[2Jb\xe2\x80\xaec\nsecond line\n' > "$L/abcd1234.txt"; chmod 600 "$L/abcd1234.txt"; setage "$L/abcd1234.txt" 100
before=$(cksum < "$L/abcd1234.txt")
rc=$(lm show abcd1234)
check "show: exit 0" "$rc" 0
check "show: the first line is the file's path" "$(sed -n 1p "$T/out")" "$L/abcd1234.txt"
check "show: the second line is the size" "$(sed -n 2p "$T/out")" "$(wc -c < "$L/abcd1234.txt" | tr -d ' ') bytes"
check "show: the third line is the time, in the tap log's form" "$(sed -n 3p "$T/out" | grep -c -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$')" 1
check "show: then an empty line" "$(sed -n 4p "$T/out" | wc -c | tr -d ' ')" 1
check "show: then the text, cleaned of the escape and the direction mark, the rest as sent" "$(sed -n '5,$p' "$T/out" | cksum)" "$(printf 'a[2Jbc\nsecond line\n' | cksum)"
check "show: no escape byte and no direction mark in the output" "$(LC_ALL=C grep -c -E $'\033|\xe2\x80\xae' "$T/out")" 0
check "show: the file keeps its exact bytes" "$(cksum < "$L/abcd1234.txt")" "$before"
for bad in '../x' 'abcd123' 'ABCD1234' 'abcd12345' 'abcd/234' '..' '0000zzzz' 'abcd1234.txt' '-all'; do
  rc=$(lm show "$bad"); check "show '$bad': exit 2, one line with the reason" "$rc:$(errlines):$(grep -c -F '8 lowercase hex' "$T/err")" "2:1:1"
done
rc=$(lm show 00000000); check "show: a well-formed id that is not there: exit 2, says so" "$rc:$(errlines):$(grep -c -F "isn't there" "$T/err")" "2:1:1"
ln -s "$L/abcd1234.txt" "$L/11111111.txt"
rc=$(lm show 11111111); check "show: a link named like a lob is not a lob: exit 2, nothing printed" "$rc:$(wc -c < "$T/out" | tr -d ' ')" "2:0"
check "show: the key off or on makes no difference" "$(POCKET_LOB=off lm show abcd1234)" 0

# 2: list, newest first, one line each; with none it says so
fresh; mk aaaa0001 300; mk bbbb0002 100 'twelve bytes'; mk cccc0003 200
rc=$(lm list)
check "list: exit 0, three lines" "$rc:$(wc -l < "$T/out" | tr -d ' ')" "0:3"
check "list: newest first" "$(cut -d' ' -f1 "$T/out" | tr '\n' ' ')" "bbbb0002 cccc0003 aaaa0001 "
check "list: each line is the id, the time and the size" "$(grep -c -E '^[0-9a-f]{8} [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z [0-9]+$' "$T/out")" 3
check "list: the size is the file's" "$(grep '^bbbb0002 ' "$T/out" | cut -d' ' -f3)" 12
: > "$L/notalob.txt"; : > "$L/.new-abc"; ln -s /etc/hosts "$L/dddd0004.txt"; mkdir "$L/eeee0005.txt"; : > "$L/ABCDEF12.txt"
rc=$(lm list); check "list: files that are not lobs are not listed" "$rc:$(wc -l < "$T/out" | tr -d ' ')" "0:3"
fresh; mk bbbb0002 100; mk aaaa0001 100; touch -r "$L/aaaa0001.txt" "$L/bbbb0002.txt"
rc=$(lm list); check "list: the same time: ordered by id" "$(cut -d' ' -f1 "$T/out" | tr '\n' ' ')" "aaaa0001 bbbb0002 "
fresh; rc=$(lm list); check "list: with none it says so, exit 0" "$rc:$(grep -c -i 'no lobs' "$T/out")" "0:1"
rm -rf "$L"; rc=$(lm list); check "list: no folder: none, exit 0, and the folder is not made" "$rc:$(grep -c -i 'no lobs' "$T/out"):$(there "$L")" "0:1:no"
rc=$(lm show abcd1234); check "show: no folder: isn't there, exit 2, and the folder is not made" "$rc:$(there "$L")" "2:no"
rc=$(lm clear abcd1234); check "clear <id>: no folder: isn't there, exit 2, and the folder is not made" "$rc:$(grep -c -F "isn't there" "$T/err"):$(there "$L")" "2:1:no"
rc=$(lm clear --all); check "clear --all: no folder: exit 0, and the folder is not made" "$rc:$(there "$L")" "0:no"

# 3: clear one, or all; only lobs
fresh; mk aaaa0001 10; mk bbbb0002 10; mk cccc0003 10
rc=$(lm clear bbbb0002); check "clear <id>: only that lob goes" "$rc:$(there "$L/aaaa0001.txt"):$(there "$L/bbbb0002.txt"):$(there "$L/cccc0003.txt")" "0:yes:no:yes"
rc=$(lm clear bbbb0002); check "clear <id>: one that has gone: exit 2, says it isn't there" "$rc:$(errlines):$(grep -c -F "isn't there" "$T/err")" "2:1:1"
for bad in '../aaaa0001' 'AAAA0001' 'aaaa001' 'aaaa0001.txt' ''; do rc=$(lm clear "$bad"); check "clear '$bad': exit 2, nothing removed" "$rc:$(there "$L/aaaa0001.txt")" "2:yes"; done
: > "$L/notalob.txt"; : > "$L/.new-abc"; ln -s "$L/aaaa0001.txt" "$L/dddd0004.txt"; mkdir "$L/eeee0005.txt"; : > "$L/ABCDEF12.txt"; : > "$L/123456789.txt"
rc=$(lm clear --all)
check "clear --all: exit 0, every lob goes" "$rc:$(there "$L/aaaa0001.txt"):$(there "$L/cccc0003.txt")" "0:no:no"
check "clear --all: nothing else goes (other names, a .new- file, a link, a folder)" "$(there "$L/notalob.txt"):$(there "$L/.new-abc"):$(there "$L/dddd0004.txt"):$(there "$L/eeee0005.txt"):$(there "$L/ABCDEF12.txt"):$(there "$L/123456789.txt")" "yes:yes:yes:yes:yes:yes"
fresh; rc=$(lm clear --all); check "clear --all with none: exit 0" "$rc" 0
if [ "$(id -u)" != 0 ]; then
  fresh; mk aaaa0001 10; chmod 500 "$L"
  rc=$(lm clear aaaa0001); check "clear <id> where the folder is read-only: says so, exits non-zero, the lob stays" "$([ "$rc" != 0 ] && echo nonzero):$(grep -c -i 'could not remove' "$T/err"):$(there "$L/aaaa0001.txt")" "nonzero:1:yes"
  rc=$(lm clear --all); check "clear --all where the folder is read-only: says so, exits non-zero" "$([ "$rc" != 0 ] && echo nonzero):$(grep -c -i 'could not remove' "$T/err")" "nonzero:1"
  chmod 700 "$L"
fi

# 3b: (the sort stub reads all of its input before it removes the file, so the lob is listed first and gone by the size read) a lob that goes while list or show looks at it is skipped: nothing raw on stderr, the lob left out, and no half answer
real_sort=$(command -v sort); real_stat=$(command -v stat)
mkdir -p "$T/stub-gone"
# shellcheck disable=SC2016 # the stub scripts are written with their variables unexpanded
printf '#!/bin/sh\nin=$(cat)\nrm -f "$LOBGONE"\nprintf "%%s\\n" "$in" | exec "%s" "$@"\n' "$real_sort" > "$T/stub-gone/sort"
# shellcheck disable=SC2016 # same: the stub script keeps its variables unexpanded
printf '#!/bin/sh\n"%s" "$@"; rc=$?\n[ $rc -eq 0 ] && rm -f "$LOBGONE"\nexit $rc\n' "$real_stat" > "$T/stub-gone/stat"
chmod 755 "$T/stub-gone/sort" "$T/stub-gone/stat"
fresh; mk 00000001 10; mk 00000002 20
LOBGONE=$L/00000001.txt PATH=$T/stub-gone:$PATH lm list > "$T/rc"; rc=$(cat "$T/rc")
check "list: a lob that goes while it lists is left out: exit 0, nothing on stderr, the other one listed" "$rc:$(errlines):$(cut -d' ' -f1 "$T/out" | tr '\n' ' '):$(grep -c -E '^[0-9a-f]{8} [0-9T:Z-]+ [0-9]+$' "$T/out")" "0:0:00000002 :1"
fresh; mk 00000001 10
LOBGONE=$L/00000001.txt PATH=$T/stub-gone:$PATH lm list > "$T/rc"; rc=$(cat "$T/rc")
check "list: the only lob goes while it lists: 'no lobs', exit 0, nothing on stderr" "$rc:$(errlines):$(grep -c 'no lobs' "$T/out")" "0:0:1"
fresh; mk 00000001 10 'some text'
LOBGONE=$L/00000001.txt PATH=$T/stub-gone:$PATH lm show 00000001 > "$T/rc"; rc=$(cat "$T/rc")
check "show: a lob that goes while it is shown: exit 2, one line saying it isn't there, nothing on stdout" "$rc:$(errlines):$(grep -c -F "isn't there" "$T/err"):$(wc -c < "$T/out" | tr -d ' ')" "2:1:1:0"

# 3c: show leaves no file behind, however it ends, and works with a state folder it cannot write to
fresh; mk 00000003 10 "$(head -c 60000 /dev/zero | tr '\0' 'a')"
before=$(find "$T/state" -maxdepth 1 | sort | tr '\n' ' ')
for _ in $(seq 40); do env -u SSH_ORIGINAL_COMMAND -u SSH_CONNECTION "$pocket" lob show 00000003 2> /dev/null < /dev/null | true; done
check "show piped into a reader that quits leaves no file in the state folder" "$(find "$T/state" -maxdepth 1 | sort | tr '\n' ' ')" "$before"
chmod 500 "$T/state"
rc=$(lm show 00000003); chmod 700 "$T/state"
check "show works with the state folder at mode 500: exit 0, nothing on stderr, the text there" "$rc:$(errlines):$(grep -c aaaa "$T/out")" "0:0:1"
fresh; mk 00000004 10 "$(printf 'tab\there\n\nno last newline')"
lm show 00000004 > /dev/null; printf 'tab\there\n\nno last newline' | cmp -s - <(tail -n +5 "$T/out"); check "show prints a text with a tab, an empty line and no last newline byte for byte" "$?" 0

# 4: a folder that is a link, or not a folder: the three refuse, nothing behind it is touched
rm -rf "$L"; mkdir "$T/elsewhere"; printf 'x' > "$T/elsewhere/abcd1234.txt"; ln -s "$T/elsewhere" "$L"
for w in "list" "show abcd1234" "clear abcd1234" "clear --all"; do
  # shellcheck disable=SC2086 # the words split on purpose
  rc=$(lm $w); check "a lobs folder that is a link: '$w' refuses, exit 2" "$rc:$(errlines)" "2:1"
done
check "a lobs folder that is a link: what is behind it is untouched" "$(there "$T/elsewhere/abcd1234.txt")" yes
rm -f "$L"; : > "$L"
rc=$(lm list); check "a lobs path that is a file: list refuses" "$rc:$(errlines)" "2:1"
rc=$(lm clear --all); check "a lobs path that is a file: clear --all refuses" "$rc:$(errlines)" "2:1"
rm -f "$L"

# 5: argument counts; the door refuses the local words; a shell refuses the door's
fresh; mk aaaa0001 10
for w in "" "show" "show a b" "clear" "clear a b" "list x" "clear --all x" "frob" "show abcd1234 x"; do
  # shellcheck disable=SC2086 # the words split on purpose
  rc=$(lm $w); check "'lob $w': exit 2, nothing removed" "$rc:$(there "$L/aaaa0001.txt")" "2:yes"
done
rc=$(lm txt); check "a shell's 'lob txt' is refused with its reason, nothing stored" "$rc:$(errlines):$(grep -c -F 'door' "$T/err"):$(find "$L" -type f | wc -l | tr -d ' ')" "2:1:1:1"
for w in "lob list" "lob show aaaa0001" "lob clear aaaa0001" "lob clear --all"; do
  # shellcheck disable=SC2086 # the words split on purpose
  rc=$(door $w); check "over the door '$w': refused, exit 2, nothing removed" "$rc:$(errlines):$(there "$L/aaaa0001.txt")" "2:1:yes"
done
rc=$(door lob list); check "over the door the refusal is logged as bad-request, with no id" "$(tail -n 1 "$LOG" | cut -d' ' -f2-5)" "lob - - bad-request"

# 6: the local verbs write no tap-log line and no state
lines0=$(wc -l < "$LOG" | tr -d ' '); rc=$(send "x"); before=$(cksum < "$LOG"); lines=$(wc -l < "$LOG" | tr -d ' ')
check "a door text adds a line to taps.log (so the check below can tell)" "$((lines - lines0))" 1
lm list > /dev/null; id=''; for f in "$L"/[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f].txt; do id=${f##*/}; id=${id%.txt}; break; done; lm show "$id" > /dev/null; lm clear "$id" > /dev/null; lm clear --all > /dev/null; lm show 00000000 > /dev/null
check "show, list and clear leave taps.log as it was" "$(cksum < "$LOG"):$(wc -l < "$LOG" | tr -d ' ')" "$before:$lines"

# 7: the cleanup each arriving text runs
nolobs() { find "$L" -type f -name '[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f].txt' | wc -l | tr -d ' '; }
fresh; n=0; while [ $n -lt 199 ]; do mk "$(printf '%08x' "$((n + 1000))")" 100; n=$((n + 1)); done
mk 0000a001 $((15 * DAY))
rc=$(send "the new one"); check "200 there, one past 14 days: the old goes and the new is stored" "$rc:$(there "$L/0000a001.txt"):$(nolobs)" "0:no:200"
fresh; mk 0000a001 $((14 * DAY - 120)); mk 0000a002 $((14 * DAY + 120))
rc=$(send "x"); check "just inside 14 days stays, just past goes" "$rc:$(there "$L/0000a001.txt"):$(there "$L/0000a002.txt")" "0:yes:no"
fresh; mk 0000a001 $((14 * DAY + 120)); : > "$L/notalob.txt"; setage "$L/notalob.txt" $((30 * DAY)); : > "$L/ABCDEF12.txt"; setage "$L/ABCDEF12.txt" $((30 * DAY)); : > "$L/123456789.txt"; setage "$L/123456789.txt" $((30 * DAY))
: > "$T/target"; setage "$T/target" $((30 * DAY)); ln -s "$T/target" "$L/0000a003.txt"; ln -s "$T/target" "$L/.new-link"; mkdir "$L/.new-dir"; setage "$L/.new-dir" 7200; mkdir "$L/0000a004.txt"; setage "$L/0000a004.txt" $((30 * DAY))
: > "$L/.new-fresh"; setage "$L/.new-fresh" 60; : > "$L/.new-59"; setage "$L/.new-59" 3540; : > "$L/.new-61"; setage "$L/.new-61" 3660
rc=$(send "x")
check "the cleanup removes the old lob and the old .new- file only" "$rc:$(there "$L/0000a001.txt"):$(there "$L/.new-61")" "0:no:no"
check "the cleanup leaves other names, a link, a folder, and a .new- file of a minute or 59 minutes" "$(there "$L/notalob.txt"):$(there "$L/ABCDEF12.txt"):$(there "$L/123456789.txt"):$(there "$L/0000a004.txt"):$(there "$L/.new-fresh"):$(there "$L/.new-59")" "yes:yes:yes:yes:yes:yes"
check "the cleanup follows no link: a link named like a lob, a .new- link and a .new- folder stay, and so does the target" "$(there "$L/0000a003.txt"):$(there "$L/.new-link"):$(there "$L/.new-dir"):$(there "$T/target")" "yes:yes:yes:yes"
fresh; mk 0000a001 $((25 * 3600)); mk 0000a002 $((23 * 3600))
export POCKET_LOB_KEEP_DAYS=1; rc=$(send "x"); unset POCKET_LOB_KEEP_DAYS
check "lob_keep_days from the environment: 1 day: 25 hours goes, 23 hours stays" "$rc:$(there "$L/0000a001.txt"):$(there "$L/0000a002.txt")" "0:no:yes"
printf 'lob_keep_days=3\n' > "$T/conf"; chmod 600 "$T/conf"; fresh; mk 0000a001 $((4 * DAY)); mk 0000a002 $((2 * DAY))
export POCKET_CONFIG=$T/conf; rc=$(send "x"); export POCKET_CONFIG=$T/no-config
check "lob_keep_days from the config file: 3 days" "$rc:$(there "$L/0000a001.txt"):$(there "$L/0000a002.txt")" "0:no:yes"
# a refused text removes nothing, and so does the key off
fresh; mk 0000a001 $((15 * DAY))
rc=$(send ""); check "an empty text is refused and removes nothing" "$rc:$(there "$L/0000a001.txt")" "2:yes"
rc=$(printf 'a\0b' | door lob txt); check "a text with a NUL is refused and removes nothing" "$rc:$(there "$L/0000a001.txt")" "2:yes"
rc=$(printf '\377' | door lob txt); check "a text that is not UTF-8 is refused and removes nothing" "$rc:$(there "$L/0000a001.txt")" "2:yes"
rc=$(head -c 70000 /dev/zero | tr '\0' 'a' | door lob txt); check "a text over the limit is refused and removes nothing" "$rc:$(there "$L/0000a001.txt")" "2:yes"
rc=$(POCKET_LOB=off send "x"); check "lob off refuses and removes nothing" "$rc:$(there "$L/0000a001.txt")" "2:yes"
# a cleanup that fails stops nothing, says nothing to the phone, and leaves the answer as it was
mkdir -p "$T/stub-find"; printf '#!/bin/sh\necho boom from find >&2\nexit 1\n' > "$T/stub-find/find"; chmod 755 "$T/stub-find/find"
fresh; mk 0000a001 $((15 * DAY))
rc=$(printf 'x' | PATH=$T/stub-find:$PATH door lob txt)
check "a failing cleanup: the text is stored, the answer is the receipt, exit 0, nothing on stderr, and the old lob is still there (the stub ran)" "$rc:$(grep -c -E '^lob [0-9a-f]{8}$' "$T/out"):$(errlines):$(there "$L/0000a001.txt")" "0:1:0:yes"

# 8: lob_keep_days: a whole number, 1 to 365, checked by regex before any arithmetic
fresh; mk 0000a001 $((15 * DAY))
for v in 0 366 014 14.5 -1 abc '1 2' 1e1 '' ' '; do
  printf 'lob_keep_days=%s\n' "$v" > "$T/conf"; chmod 600 "$T/conf"
  export POCKET_CONFIG=$T/conf; rc=$(lm list); rs=$(send "x"); export POCKET_CONFIG=$T/no-config
  check "lob_keep_days='$v' in the config file: refused at load, naming the key, nothing removed" "$rc:$rs:$(grep -c lob_keep_days "$T/err"):$(there "$L/0000a001.txt")" "2:2:1:yes"
  rc=$(POCKET_LOB_KEEP_DAYS=$v lm list); [ -n "$v" ] && [ "$v" != ' ' ] && check "lob_keep_days='$v' in the environment: refused" "$rc:$(there "$L/0000a001.txt")" "2:yes"
done
rc=$(POCKET_LOB_KEEP_DAYS='' lm list); check "lob_keep_days empty in the environment counts as unset, as every key's does: accepted, the default applies" "$rc" 0
for v in 1 365 14; do
  rc=$(POCKET_LOB_KEEP_DAYS=$v lm list); check "lob_keep_days=$v is accepted" "$rc" 0
  printf 'lob_keep_days=%s\n' "$v" > "$T/conf"; chmod 600 "$T/conf"; export POCKET_CONFIG=$T/conf; rc=$(lm list); export POCKET_CONFIG=$T/no-config
  check "lob_keep_days=$v is accepted from the config file" "$rc" 0
done

exit $fail
