#!/usr/bin/env bash
# Installed entry points must ignore bash startup injection, including push's credential re-exec.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'rm -rf "$T"' EXIT
H=$T/home; mkdir -p "$H"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
env -i HOME="$H" PATH="$PATH" bash "$root/install.sh" > "$T/install.out" 2>&1
check "scratch install" "$?" 0
printf 'touch %q\n' "$T/env-ran" > "$T/bash-env"
# shellcheck disable=SC2329 # the child would import this function without bash -p
date() { touch "$T/function-ran"; command date "$@"; }
export T; export -f date
for entry in pocket phone; do
  rm -f "$T/env-ran" "$T/function-ran"
  env HOME="$H" BASH_ENV="$T/bash-env" "$H/.local/bin/$entry" state > "$T/out" 2>&1
  check "$entry: BASH_ENV never runs" "$([ -e "$T/env-ran" ] && echo ran || echo clean)" clean
  env HOME="$H" BASH_ENV="$T/bash-env" "$H/.local/bin/$entry" on > "$T/out" 2>&1
  check "$entry: exported function never runs" "$([ -e "$T/function-ran" ] && echo ran || echo clean)" clean
done
# Instrument the existing notification re-exec boundary, without changing its bash arguments.
rm -f "$T/env-ran" "$T/function-ran"
mkdir -p "$H/.config/pocket"
printf 'notify=pushover\npush_backend=none\n' > "$H/.config/pocket/config"
python3 -I - "$H/.local/bin/pocket" "$H/.local/bin/reexec" <<'REEXEC'
import pathlib, sys
s = pathlib.Path(sys.argv[1]).read_text()
needle = 'exec "$BASH"'
assert s.count(needle) == 1
s = s.replace(needle, 'export REEXEC_PROBE=yes BASH_ENV="$T/bash-env"; startup_probe() { :; }; export -f startup_probe; ' + needle)
s = s.replace('set -u', 'if [ "${REEXEC_PROBE:-}" = yes ]; then\n  : > "$T/reentered"\n  if declare -F startup_probe >/dev/null; then : > "$T/function-ran"; fi\nfi\nset -u', 1)
pathlib.Path(sys.argv[2]).write_text(s)
REEXEC
chmod 755 "$H/.local/bin/reexec"   # beside the install, so it finds the installed lib
printf 'echo harmless\n' | env HOME="$H" "$H/.local/bin/reexec" ask --item startup --who test --why startup > "$T/out" 2>&1
check "notification re-exec was reached" "$([ -e "$T/reentered" ] && echo yes)" yes
check "notification re-exec: BASH_ENV never runs" "$([ -e "$T/env-ran" ] && echo ran || echo clean)" clean
check "notification re-exec: exported function never imported" "$([ -e "$T/function-ran" ] && echo ran || echo clean)" clean
exit "$fail"
