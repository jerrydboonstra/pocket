#!/usr/bin/env bash
# Tests for `make test BASH=<path>` (tests/helpers/suite.sh): the named bash runs every test file and every
# `#!/usr/bin/env bash` script they start, the run says which bash it used, and BASH_WANT stops it when the version is
# another. The named bash here is a stand-in that marks what it runs and reports whatever version a case gives it, so one
# real bash is enough. Each case runs a scratch copy of the tree whose only test is a probe. Usage: tests/unit-suite-bash.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1; trap 'rm -rf "$T"' EXIT
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }

C=$T/copy
mkdir -p "$C/tests/helpers" "$T/home" "$T/chosen"
cp -R "$root/Makefile" "$root/install.sh" "$root/VERSION" "$root/bin" "$root/lib" "$root/assets" "$root/examples" "$C/"
[ ! -f "$root/tests/helpers/suite.sh" ] || cp "$root/tests/helpers/suite.sh" "$C/tests/helpers/"
real=$(command -v bash)
chosen=$T/chosen/bash
cat > "$chosen" <<EOF
#!/bin/sh
case "\$*" in *'echo "\$BASH_VERSION"'*) echo "\${FAKE_VERSION:-3.2.57(1)-release}"; exit 0 ;; esac
exec env SEEN=chosen "$real" "\$@"
EOF
chmod 755 "$chosen"
# shellcheck disable=SC2016 # the script being written expands it, not this one
printf '#!/usr/bin/env bash\necho "probe: child ${SEEN:-other}"\n' > "$C/child"
chmod 755 "$C/child"
cat > "$C/tests/probe.sh" <<EOF
#!/usr/bin/env bash
echo "probe: file \${SEEN:-other}"
env -i PATH="\$PATH" "$C/child"
HOME="$T/home" bash "$C/install.sh" > /dev/null 2>&1 || echo "probe: install failed"
line=\$(head -1 "$T/home/.local/bin/pocket")
line=\${line#??}
echo "probe: installed \$(readlink "\${line% -p}")"
[ -e "\$(command -v bash).no-homebrew" ] && echo "probe: no Homebrew" || echo "probe: as this machine is"
EOF

# suite [NAME=value ...]: make test in the scratch copy, the names on make's command line; the output is in $T/out
suite() { env -u SEEN -u BASH -u BASH_WANT -u MAKEFLAGS -u MAKELEVEL make -s --no-print-directory -C "$C" test "$@" > "$T/out" 2>&1; echo $?; }
has() { grep -c -x -F -e "$1" "$T/out"; }

check "a named bash: the suite passes" "$(suite "BASH=$chosen")" 0
check "it runs the test files" "$(has 'probe: file chosen')" 1
check "it runs what they start with env bash" "$(has 'probe: child chosen')" 1
check "a bash older than 4: an installed pocket gets it, as on a Mac without Homebrew's" "$(has "probe: installed $chosen")" 1
# what install.sh and a checkout's pocket read; only where Homebrew's bash is installed does it change what they pick
check "a bash older than 4: the run stands in for a Mac without Homebrew's" "$(has 'probe: no Homebrew')" 1
check "the first line names the path and version" "$(head -1 "$T/out")" "test: bash $chosen 3.2.57(1)-release"
check "the last line says it again" "$(tail -1 "$T/out")" "test: passed under bash $chosen 3.2.57(1)-release"

check "BASH_WANT another version: the exit is not 0" "$([ "$(suite "BASH=$chosen" BASH_WANT=5)" != 0 ] && echo yes)" yes
check "and no test ran" "$(grep -c '^probe:' "$T/out")" 0
check "and it says why" "$(grep -c -F "BASH_WANT is 5 and $chosen is 3.2.57(1)-release; nothing run" "$T/out")" 1
check "BASH_WANT=3.2 on a 3.2: runs" "$(suite "BASH=$chosen" BASH_WANT=3.2):$(has 'probe: file chosen')" "0:1"
check "BASH_WANT=5 on a 5: runs" "$(suite "BASH=$chosen" BASH_WANT=5 'FAKE_VERSION=5.3.9(1)-release'):$(has 'probe: file chosen')" "0:1"
check "and a 5 leaves Homebrew's bash in place" "$(has 'probe: as this machine is')" 1
check "BASH_WANT=3 is not 3.2's neighbour 32" "$([ "$(suite "BASH=$chosen" BASH_WANT=3 'FAKE_VERSION=32.0(1)-release')" != 0 ] && echo refused)" refused

printf '#!/usr/bin/env bash\nexit 1\n' > "$C/tests/zz-fails.sh"
check "a failing test: the exit is not 0" "$([ "$(suite "BASH=$chosen")" != 0 ] && echo yes)" yes
check "and the last line says FAILED" "$(grep -c -x -F "test: FAILED under bash $chosen 3.2.57(1)-release" "$T/out")" 1
rm "$C/tests/zz-fails.sh"
printf '#!/usr/bin/env bash\nif then\n' > "$C/child-broken"
cp "$C/child-broken" "$C/bin/broken"
check "a bash older than 4: a script that does not parse ends the run before any test" \
  "$([ "$(suite "BASH=$chosen")" != 0 ] && echo yes):$(grep -c '^probe:' "$T/out")" "yes:0"
rm "$C/bin/broken"

check "no BASH: the first bash on PATH, as before" "$(suite):$(head -1 "$T/out" | grep -c -F "test: bash $(command -v bash) ")" "0:1"
exit $fail
