#!/usr/bin/env bash
# State writes refuse linked and foreign-owned directories before changing them.
# Uses scratch state only, no ssh server or notification. Usage: bash tests/unit-state-dir.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d /tmp/pocket-dir.XXXXXX) || exit 1
trap 'rm -rf "$T"' EXIT
export POCKET_LIB=$root/lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny POCKET_NOTIFY=none
pocket=${POCKET_TEST_POCKET:-$root/bin/pocket}
# shellcheck source=tests/helpers/assembled.bash
. "$root/tests/helpers/assembled.bash"
here=$root/tests
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
unset SSH_ORIGINAL_COMMAND SSH_CONNECTION
mkdir "$T/stub"
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/stub/shortcuts"
chmod 755 "$T/stub/shortcuts"
export PATH="$T/stub:$PATH"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
invoke() {
  case $1 in
    ask) printf 'echo safe\n' | "$pocket" ask --item test --who test:state --why testing ;;
    run|skip|copy|card|full|hash|text) SSH_ORIGINAL_COMMAND="$1 deadbeef${2:-}" SSH_CONNECTION='test' "$pocket" --door ;;
    withdraw) "$pocket" withdraw deadbeef --who test:state ;;
    show|result) "$pocket" "$1" deadbeef ;;
    shortcut) "$pocket" shortcut make attach ;;
    *) "$pocket" "$1" ;;
  esac
}
# Simulate just the ownership predicate on an otherwise ordinary directory. No chown or root access needed.
# All other test predicates run through bash's builtin unchanged.
# shellcheck disable=SC2329 # the pocket subprocess calls this exported function
test() {
  if builtin test "$#" = 2 && builtin test "$1" = -O && builtin test "$2" = "${FOREIGN_DIR:-}"; then return 1; fi
  builtin test "$@"
}
export -f test
locations=(state state-slash run)
kinds=(link dangling foreign file)
verbs=(on off ask run skip withdraw shortcut copy show result card full hash text)
if [ "${1:-}" = --foreign-only ]; then locations=(state run); kinds=(foreign); verbs=(on ask); fi
for location in "${locations[@]}"; do
  for kind in "${kinds[@]}"; do
    rm -rf "$T/state" "$T/target"
    mkdir -p "$T/target"
    echo untouched > "$T/target/marker"
    chmod 755 "$T/target"
    export POCKET_STATE_DIR=$T/state FOREIGN_DIR=
    if [ "$location" != run ]; then suspect=$T/state; else mkdir "$T/state"; suspect=$T/state/run; fi
    [ "$location" != state-slash ] || export POCKET_STATE_DIR=$T/state/
    case $kind in
      link) ln -s "$T/target" "$suspect" ;;
      dangling) ln -s "$T/missing" "$suspect" ;;
      foreign) mkdir "$suspect"; export FOREIGN_DIR=$suspect ;;
      file) echo untouched > "$suspect" ;;
    esac
    for verb in "${verbs[@]}"; do
      # Snapshot file bytes, symlink targets and directory modes, so chmod is a write too.
      before=$(python3 -I - "$T" <<'PY'
import os, pathlib, stat, sys
root = pathlib.Path(sys.argv[1])
for p in sorted(root.rglob('*')):
    if p.name in ('out',): continue
    s = p.lstat()
    print(p.relative_to(root), stat.S_IMODE(s.st_mode), os.readlink(p) if p.is_symlink() else p.read_bytes() if p.is_file() else '')
PY
)
      suffix=
      [ "$verb" != run ] || suffix=" $(printf '0%.0s' {1..64})"
      invoke "$verb" "$suffix" > "$T/out" 2>&1; rc=$?
      check "$location $kind, $verb: exit 2" "$rc" 2
      check "$location $kind, $verb: one-line directory refusal" "$(grep -c '^pocket: unsafe state directory:' "$T/out"):$(wc -l < "$T/out" | tr -d ' ')" 1:1
      after=$(python3 -I - "$T" <<'PY'
import os, pathlib, stat, sys
root = pathlib.Path(sys.argv[1])
for p in sorted(root.rglob('*')):
    if p.name in ('out',): continue
    s = p.lstat()
    print(p.relative_to(root), stat.S_IMODE(s.st_mode), os.readlink(p) if p.is_symlink() else p.read_bytes() if p.is_file() else '')
PY
)
      check "$location $kind, $verb: no change" "$after" "$before"
    done
  done
done
[ "${1:-}" != --foreign-only ] || exit "$fail"
# A stale result or copy would rewrite pending to expired without the shared directory check.
for kind in link foreign; do
  rm -rf "$T/state" "$T/target"
  mkdir -p "$T/state" "$T/target"
  export POCKET_STATE_DIR=$T/state FOREIGN_DIR=
  if [ "$kind" = link ]; then ln -s "$T/target" "$T/state/run"
  else mkdir "$T/state/run"; export FOREIGN_DIR=$T/state/run
  fi
  printf 'echo safe\n' > "$T/state/run/deadbeef.cmd"
  printf 'who test:state\nitem test\ncreated 0\nwhy testing\nkind handoff\n' > "$T/state/run/deadbeef.meta"
  for view in copy result; do
    echo pending > "$T/state/run/deadbeef.status"
    invoke "$view" > "$T/out" 2>&1; rc=$?
    check "stale $kind, $view: exit 2" "$rc" 2
    check "stale $kind, $view: directory refusal" "$(grep -c '^pocket: unsafe state directory:' "$T/out")" 1
    check "stale $kind, $view: status is unchanged" "$(cat "$T/state/run/deadbeef.status")" pending
  done
done
unset FOREIGN_DIR
rm -rf "$T/state"
"$pocket" on > "$T/out" 2>&1
check "missing state is created normally" "$?" 0
check "flag is written normally" "$(head -1 "$T/state/flag")" on
printf 'echo safe\n' | "$pocket" ask --item test --who test:state --why testing > "$T/out" 2>&1
check "missing run is created normally" "$?" 0
# The same foreign cases must fail if the ownership predicate is removed.
python3 -I - "$(assembled_pocket "$pocket")" "$T/mutant-pocket" <<'PY_MUTANT' || { echo "FAIL could not create ownership mutant"; exit 1; }
import pathlib
import sys
source = pathlib.Path(sys.argv[1]).read_text()
needle = 'elif ! test -O "$dir"; then'
assert source.count(needle) == 1
pathlib.Path(sys.argv[2]).write_text(source.replace(needle, 'elif false; then'))
PY_MUTANT
chmod 755 "$T/mutant-pocket" || exit 1
POCKET_TEST_POCKET=$T/mutant-pocket bash "$0" --foreign-only > "$T/mutant.out" 2>&1; rc=$?
check "ownership mutant fails the foreign-case assertions" "$rc" 1
check "ownership mutant is caught for state and run" "$(grep -c 'FAIL .* foreign, on: one-line directory refusal' "$T/mutant.out")" 2
exit "$fail"
