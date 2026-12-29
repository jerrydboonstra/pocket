#!/usr/bin/env bash
# Every Shortcut pocket makes reads only what an earlier action set, and holds no bare variable in a text field.
# Run with: bash tests/unit-shortcut-links.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
links() { python3 -I "$here/helpers/check_shortcut_links.py" "$1" >"$T/out" 2>&1; echo $?; }
has() { grep -c -F -e "$1" "$T/out"; }

check "the trial's faulty shortcut fails the link check" "$(links "$here/fixtures/faulty-lob-trial.plist")" 1
check "it names the bare text field" "$(has "text.match 'text' holds a bare variable")" 1
check "an output read before it is set fails" "$(links "$here/fixtures/faulty-lob-order.plist")" 1
check "it names the unset output" "$(has 'reads an output no earlier action set')" 1

make() { python3 -I "$here/../lib/shortcut.py" "$@" >"$T/out" 2>&1; echo $?; }
one=(Mac mac.example.test alice)
two=(Mac mac.example.test alice box box.example.test bob)
for spec in "approval one" "approval two" "read-first one" "handoff-app two" "attach" "lob one" "lob two"; do
  case $spec in
    "approval one") args=("$T/p" "${one[@]}") ;;
    "approval two") args=("$T/p" "${two[@]}") ;;
    "read-first one") args=("$T/p" --read-before-go on "${one[@]}") ;;
    "handoff-app two") args=("$T/p" --handoff-app com.example.Term "${two[@]}") ;;
    attach) args=(--attach "$T/p" "herd attach" com.example.Term) ;;
    "lob one") args=(--lob "$T/p" "${one[@]}") ;;
    "lob two") args=(--lob "$T/p" "${two[@]}") ;;
  esac
  rm -f "$T/p"
  check "$spec: made" "$(make "${args[@]}")" 0
  check "$spec: every read is set, every text field wrapped" "$(links "$T/p")" 0
done
exit $fail
