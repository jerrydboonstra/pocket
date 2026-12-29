#!/usr/bin/env bash
# What `make test` runs: every tests/*.sh under one bash, which every `#!/usr/bin/env bash` script they start gets too.
# Usage: tests/helpers/suite.sh [bash]. With no bash, the first on PATH. BASH_WANT=3.2 (or 5) ends the run before any
# test when that bash is another version. A named bash older than 4 also stands in for a Mac without Homebrew's bash.
set -u
cd "$(dirname "$0")/../.." || exit 1
named=${1:-}
bash_bin=${named:-$(command -v bash)}
case $bash_bin in
  /*) ;;
  */*) bash_bin=$PWD/$bash_bin ;;
  *) bash_bin=$(command -v "$bash_bin") || bash_bin=$1 ;;
esac
# shellcheck disable=SC2016 # the version is read by the bash under test
version=$("$bash_bin" -c 'echo "$BASH_VERSION"' 2>/dev/null)
[ -n "$version" ] || { echo "test: cannot run $bash_bin" >&2; exit 1; }
want=${BASH_WANT:-}
if [ -n "$want" ] && [[ $version != "$want".* ]]; then
  echo "test: BASH_WANT is $want and $bash_bin is $version; nothing run" >&2
  exit 1
fi
echo "test: bash $bash_bin $version"

rc=0
if [ -n "$named" ]; then
  shim=$(mktemp -d) || exit 1; trap 'rm -rf "$shim"' EXIT
  ln -s "$bash_bin" "$shim/bash" || exit 1
  export PATH="$shim:$PATH"
  if [ "${version%%.*}" -lt 4 ]; then
    # install.sh and a checkout's bin/pocket then take the bash on PATH, as they do where Homebrew's is not installed
    : > "$shim/bash.no-homebrew"
    # a script an old bash cannot parse stops at the error and says nothing of the tests after it
    for f in install.sh bin/* lib/*.sh tests/*.sh tests/helpers/* tools/*.sh; do
      if [ -f "$f" ] && head -1 "$f" | grep -q bash; then "$bash_bin" -n "$f" || rc=1; fi
    done
    # the parts of bin/pocket have no shebang: named outright, since the check above skips any file without one
    for f in bin/pocket.d/*.sh; do
      [ -f "$f" ] || continue
      "$bash_bin" -n "$f" || rc=1
    done
    [ "$rc" = 0 ] || { echo "test: FAILED under bash $bash_bin $version"; exit 1; }
  fi
fi
for t in tests/*.sh; do
  echo "== $t"
  bash "$t" || { echo "== $t FAILED"; rc=1; }
done
if [ "$rc" = 0 ]; then echo "test: passed under bash $bash_bin $version"
else echo "test: FAILED under bash $bash_bin $version"; fi
exit "$rc"
