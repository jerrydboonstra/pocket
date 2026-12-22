#!/usr/bin/env bash
# Tests for the optional tell-meow delivery program. No real meow or real HOME is used.
set -u
here=$(cd "$(dirname "$0")" && pwd)
example=$here/../examples/tell-meow
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'rm -rf "$T"' EXIT
export HOME=$T/home
mkdir -p "$HOME/.config/pocket" "$T/stub" "$T/first queue" "$T/second" "$T/third"
export MEOW_TEST_ARGS=$T/args MEOW_TEST_INPUT=$T/input MEOW_TEST_OK=
cat > "$T/stub/meow" <<'STUB'
#!/usr/bin/env bash
set -u
printf '%s\0' "$@" >> "$MEOW_TEST_ARGS"
cat >> "$MEOW_TEST_INPUT"
printf '\0' >> "$MEOW_TEST_INPUT"
if [[ $# -ne 7 || ! $7 =~ ^[A-Za-z0-9._-]+:[A-Za-z0-9._-]+$ ]]; then
  echo 'stand-in: invalid sender' >&2
  exit 1
fi
if [ "$2" = "$MEOW_TEST_OK" ]; then exit 0; fi
echo 'stand-in: no live session' >&2
exit 1
STUB
chmod +x "$T/stub/meow"
export PATH=$T/stub:$PATH
[ "$(command -v meow)" = "$T/stub/meow" ] || { echo 'FAIL stand-in meow is not first on PATH'; exit 1; }

fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
list=$HOME/.config/pocket/tell-queues
nowhere='tell-meow: session was rung nowhere'
run() {
  : > "$MEOW_TEST_ARGS"; : > "$MEOW_TEST_INPUT"
  "$example" "$1" "$2" > "$T/out" 2> "$T/err"
}
expect_calls() {  # session, message, then the expected queue folders in order
  local session=$1 message=$2 folder; shift 2
  : > "$T/want-args"; : > "$T/want-input"
  for folder in "$@"; do
    printf '%s\0' -C "$folder" tell "$session" status - local:pocket >> "$T/want-args"
    printf '%s\0' "$message" >> "$T/want-input"
  done
  check "tries only the expected folders, with exact arguments" "$(cmp -s "$T/want-args" "$MEOW_TEST_ARGS" && echo same)" same
  check "passes the whole message on stdin for each try" "$(cmp -s "$T/want-input" "$MEOW_TEST_INPUT" && echo same)" same
}

session=local:test-session
message='pocket test entry: done, exit 0'
printf '# queues to try\n\n%s\n%s\n%s' "$T/first queue" "$T/second" "$T/third" > "$list"
MEOW_TEST_OK=$T/second
run "$session" "$message"; rc=$?
check "the second queue rings: exit" "$rc" 0
expect_calls "$session" "$message" "$T/first queue" "$T/second"
check "one failed try before success" "$(cat "$T/err")" 'stand-in: no live session'

MEOW_TEST_OK=
run "$session" "$message"; rc=$?
check "every queue fails: exit" "$rc" 1
expect_calls "$session" "$message" "$T/first queue" "$T/second" "$T/third"
check "every queue fails: three stand-in lines" "$(grep -c -x 'stand-in: no live session' "$T/err")" 3
check "every queue fails: one final line" "$(grep -v -x 'stand-in: no live session' "$T/err")" "$nowhere"
check "every queue fails: stdout empty" "$(cat "$T/out")" ''

: > "$list"
run "$session" "$message"; rc=$?
check "empty queue list: exit" "$rc" 1
expect_calls "$session" "$message"
check "empty queue list: one line" "$(cat "$T/err")" "$nowhere"
rm "$list"
run "$session" "$message"; rc=$?
check "missing queue list: exit" "$rc" 1
expect_calls "$session" "$message"
check "missing queue list: one line" "$(cat "$T/err")" "$nowhere"

printf '%s\n' "$T/second" > "$list"
MEOW_TEST_OK=$T/second
session=$'local:test \'" $; `literal`\nnext line'
message=$'message \'" $; `literal`\n'"\$(touch \"$T/marker\")"$'\n'
run "$session" "$message"; rc=$?
check "literal session and message: exit" "$rc" 0
expect_calls "$session" "$message" "$T/second"
check "literal message does not create a marker" "$([ ! -e "$T/marker" ] && echo absent)" absent

exit "$fail"
