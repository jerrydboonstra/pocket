#!/usr/bin/env bash
# Tests for tools/dco-check.sh BASE HEAD: every commit a pull request adds, merges aside, needs a Signed-off-by line.
# Everything runs in a scratch repo. Bash 3.2 compatible. Usage: bash tests/unit-dco-check.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1; trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
R=$T/repo
g() { git -C "$R" "$@"; }
commit() { g commit -q --allow-empty --no-verify --no-gpg-sign -m "$1"; g rev-parse HEAD; }
run() { (cd "$R" && bash "$root/tools/dco-check.sh" "$@") > "$T/out" 2>&1; echo $?; }
named() { grep -c -F -e "$1" "$T/out"; }
line='Signed-off-by: A Person <a@example.invalid>'

mkdir -p "$R"; g init -q
base=$(commit seed)                                   # the base itself is not looked at
signed=$(commit "one

$line")
check "all signed: exit 0" "$(run "$base" "$signed")" 0
bare=$(commit "two, unsigned")
check "an unsigned commit: exit 1" "$(run "$base" "$bare")" 1
check "and it is named, by id and subject" "$(named "$bare two, unsigned")" 1
check "the signed one is not" "$(named "$signed")" 0
check "it says how to add the line" "$([ "$(named 'git commit -s')" -gt 0 ] && echo yes)" yes
mid=$(commit "three

$line

more text after the line")
check "the line may sit anywhere in the message" "$(run "$bare" "$mid")" 0
for bad in 'Signed-off-by: A Person' 'Signed-off-by: <a@example.invalid>' 'signed off by A <a@example.invalid>' "  $line"; do
  g reset -q --hard "$mid"
  h=$(commit "four

$bad")
  check "not a sign-off: '$bad'" "$(run "$mid" "$h")" 1
done

g reset -q --hard "$mid"; g checkout -q -b side
commit "on a side branch

$line" > /dev/null
g checkout -q -b other "$mid"; commit "on the other

$line" > /dev/null
g merge -q --no-ff --no-gpg-sign -m "merge, unsigned" side
check "only the merge commit is unsigned: exit 0" "$(run "$mid" "$(g rev-parse HEAD)")" 0
m=$(g rev-parse HEAD)
check "a range holding only a merge commit: exit 0" "$(run "$(g rev-parse HEAD^1)" "$(g commit-tree -p HEAD^1 -p HEAD^1^ -m 'merge only' 'HEAD^1^{tree}')")" 0

check "no commits in the range: exit 2" "$(run "$m" "$m")" 2
check "a base that is not there: exit 2" "$(run 0123456789012345678901234567890123456789 "$m")" 2
check "and one line says it can't list them" "$(named 'cannot list the commits')" 1
check "no arguments: exit 64" "$(run)" 64
check "one argument: exit 64" "$(run "$base")" 64
check "an option for a base: exit 64" "$(run --all "$m")" 64
exit $fail
