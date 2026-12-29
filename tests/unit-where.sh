#!/usr/bin/env bash
# Tests for `pocket where`: whether the user is likely at the computer or on the phone, from the phone flag and the idle
# time. Run with: bash tests/unit-where.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/config POCKET_DENY=$T/no-deny POCKET_STATE_DIR=$T/state
export POCKET_NOTIFY=none
mkdir -p "$T/state"
F=$T/state/flag
flag() { printf '%s\n%s\n' "$1" "$(( $(date +%s) - $2 ))" > "$F"; }
at() { POCKET_IDLE_S=$1 "$pocket" where; }        # idle seconds
word() { local out; out=$(at "$1"); echo "${out%% *}"; }

# 1: no flag
rm -f "$F"
check "no flag, idle 600 s" "$(at 600)" "phone idle 10 min"
check "no flag, idle 300 s" "$(at 300)" "phone idle 5 min"
check "no flag, idle 299 s" "$(at 299)" "here input 299s ago"
check "no flag, used 5 s ago" "$(at 5)" "here input 5s ago"

# 2: a fresh on flag
flag on 600
check "fresh on, input 20 s ago" "$(at 20)" "here input 20s ago"
check "fresh on, input 59 s ago" "$(at 59)" "here input 59s ago"
check "fresh on, idle 60 s" "$(at 60)" "phone flag on, set 10 min ago"
check "fresh on, idle 61 s" "$(word 61)" phone
check "fresh on, idle 1000 s" "$(word 1000)" phone
flag on 14390     # ten seconds inside, so a second ticking over between the write and the read changes nothing
check "an on flag 4 h less ten seconds old is fresh" "$(at 90)" "phone flag on, set 239 min ago"
printf 'on\n0%s\n' "$(date +%s)" > "$F"
check "a time with a leading zero is read as decimal" "$(at 600 2>&1)" "phone flag on, set 0 min ago"

# 3: no fresh on flag: only the idle time counts
only_idle() {  # name
  check "$1, idle 600 s" "$(word 600)" phone
  check "$1, idle 90 s" "$(word 90)" here
}
flag on 14400; only_idle "an on flag exactly 4 h old"
flag on 20000; only_idle "a stale on flag"
flag off 3000; only_idle "a fresh off flag"
flag off 20000; only_idle "a stale off flag"
flag on -500; only_idle "a flag set in the future"
printf 'maybe\n%s\n' "$(date +%s)" > "$F"; only_idle "a bad value"
printf 'on\nsoon\n' > "$F"; only_idle "a bad time"
printf 'on\n' > "$F"; only_idle "a one-line flag"
: > "$F"; only_idle "an empty flag"
printf '\xff\xfe\n\x00\n' > "$F"; only_idle "a binary flag"
rm -f "$F"; mkdir "$F"; only_idle "a folder named flag"; rmdir "$F"
if [ "$(id -u)" != 0 ]; then flag on 0; chmod 000 "$F"; only_idle "an unreadable flag"; chmod 600 "$F"; fi

# 4: nothing on stderr and exit 0, whatever the flag holds
for v in '08' '0777' '99999999999999999999' 'x[$(touch '"$T"'/ran)]'; do
  printf 'on\n%s\n' "$v" > "$F"
  err=$(POCKET_IDLE_S=600 "$pocket" where 2>&1 >/dev/null); rc=$?
  check "flag time ${v:0:20}: exit 0, stderr empty" "$rc:$err" "0:"
done
check "a flag's text is never run" "$([ -e "$T/ran" ] && echo ran || echo clean)" clean

# 5: no idle reading: no ioreg on PATH, or one that gives nothing readable
mkdir -p "$T/path" "$T/badioreg"
for c in bash env id date tr find awk mkdir cat uname; do
  p=$(command -v "$c") && ln -s "$p" "$T/path/$c" || { echo "FAIL no $c to put on the stub PATH"; fail=1; }
done
noidle() { env -u POCKET_IDLE_S PATH="$T/path" "$pocket" where 2>&1; }
rm -f "$F"
check "no ioreg, no flag" "$(noidle):$?" "unknown no idle reading:0"
flag off 10
check "no ioreg, a fresh off flag" "$(noidle)" "unknown no idle reading"
flag on 20000
check "no ioreg, a stale on flag" "$(noidle)" "unknown no idle reading"
flag on 10
check "no ioreg, a fresh on flag" "$(noidle):$?" "phone flag on, idle unknown:0"
check "an idle value that is not a number counts as no reading" "$(POCKET_IDLE_S=abc "$pocket" where 2>&1)" "phone flag on, idle unknown"
printf '#!/usr/bin/env bash\necho "  \\"HIDIdleTime\\" = %s"\n' 600000000000 > "$T/badioreg/ioreg"; chmod +x "$T/badioreg/ioreg"
rm -f "$F"
check "ioreg's nanoseconds are read as idle time" "$(env -u POCKET_IDLE_S PATH="$T/badioreg:$T/path" "$pocket" where 2>&1)" "phone idle 10 min"
printf '#!/usr/bin/env bash\necho "  \\"HIDIdleTime\\" = Yes"\n' > "$T/badioreg/ioreg"
check "an unreadable ioreg value counts as no reading" "$(env -u POCKET_IDLE_S PATH="$T/badioreg:$T/path" "$pocket" where 2>&1)" "unknown no idle reading"

# 6: a bad config, for where only: unknown, exit 0, the error on stderr
printf 'run_limit=abc\n' > "$T/config"; chmod 600 "$T/config"
out=$(POCKET_IDLE_S=600 "$pocket" where 2>"$T/err"); rc=$?
check "bad config: line and exit" "$out:$rc" "unknown bad config:0"
check "bad config: the reason is on stderr" "$(grep -c "run_limit must be a positive whole number, not 'abc'" "$T/err")" 1
check "bad config: another verb still exits 2" "$("$pocket" state >/dev/null 2>&1; echo $?)" 2
check "bad config: where with an argument is refused" "$("$pocket" where now >/dev/null 2>&1; echo $?)" 2
# an unknown key (a newer pocket's setting) is skipped with a warning: every verb still runs
printf 'bogus=1\n' > "$T/config"; chmod 600 "$T/config"
check "an unknown key: another verb exits 0" "$("$pocket" state >/dev/null 2>"$T/err"; echo $?)" 0
check "an unknown key: the verb warns on stderr" "$(grep -c -F "pocket: config line 1: unknown key 'bogus', ignored" "$T/err")" 1
out=$(POCKET_IDLE_S=600 "$pocket" where 2>/dev/null)
check "an unknown key: where does not answer bad config" "$(case $out in (phone*|here*) echo answered ;; (*) echo "$out" ;; esac)" answered
rm -f "$T/config"

# 7: a local verb only, with no arguments
check "where takes no arguments" "$("$pocket" where now >/dev/null 2>&1; echo $?)" 2
out=$(SSH_ORIGINAL_COMMAND=where "$pocket" --door 2>&1); rc=$?
check "over ssh, where is refused" "$rc:$(grep -c -x 'verbs: on off state show card full hash text run skip copy lob' <<<"$out")" "2:1"
exit $fail
