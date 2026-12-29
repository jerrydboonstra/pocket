#!/usr/bin/env bash
# Tests for `pocket version`: what an installed copy and a checkout print, and that the phone's key can't ask for it.
# Every case runs in a throwaway HOME. Run with: bash tests/unit-version.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
pocket=$root/bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }

# a copy of what install.sh needs, with a VERSION of its own, so the answer can only come from that file
C=$T/copy; mkdir -p "$C"; cp -R "$root/install.sh" "$root/bin" "$root/lib" "$root/assets" "$root/examples" "$C/"
echo 9.8.7 > "$C/VERSION"
H=$T/home; mkdir -p "$H"
clean() { env -i HOME="$H" PATH="$PATH" "$@"; }
says() { clean "$@" > "$T/out" 2> "$T/err"; echo "$? $(cat "$T/out")"; }
installed=$H/.local/bin/pocket

clean "$C/install.sh" > "$T/install.out" 2>&1; check "install: exit" "$?" 0
check "installed: version" "$(says "$installed" version)" "0 pocket 9.8.7"
check "installed: --version" "$(says "$installed" --version)" "0 pocket 9.8.7"
check "installed: the older name" "$(says "$H/.local/bin/phone" version)" "0 pocket 9.8.7"
check "installed: version takes no argument" "$(says "$installed" version now)" "2 "
# a VERSION file beside the install folder's parent is not pocket's, and is not read
echo 1.1.1 > "$H/.local/VERSION"
check "installed: an unrelated VERSION file is ignored" "$(says "$installed" version)" "0 pocket 9.8.7"
echo 9.9.0 > "$C/VERSION"
check "installed: the version stays what was installed" "$(says "$installed" version)" "0 pocket 9.8.7"
clean "$C/install.sh" > "$T/install.out" 2>&1
check "reinstalled: the new version" "$(says "$installed" version)" "0 pocket 9.9.0"
mkdir -p "$H/.config/pocket"; echo nonsense > "$H/.config/pocket/config"
check "a bad config does not stop version" "$(says "$installed" version)" "0 pocket 9.9.0"
rm -rf "$H/.config"
check "version writes nothing" "$([ -e "$H/.local/state" ] && echo state || echo none)" none
rm "$C/VERSION"
check "install.sh refuses a folder with no VERSION" "$(clean "$C/install.sh" > "$T/install.out" 2>&1; echo $?)" 1

# from a checkout: its own VERSION, with nothing installed
rm -rf "$H"; mkdir -p "$H"
check "checkout: version" "$(says "$root/bin/pocket" version)" "0 pocket $(cat "$root/VERSION")"
check "checkout: --version" "$(says "$root/bin/pocket" --version)" "0 pocket $(cat "$root/VERSION")"
check "checkout: run by a bare name from its folder" "$(cd "$root/bin" && says bash pocket version)" "0 pocket $(cat "$root/VERSION")"

# over the device's key it is as unknown as any other word
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/door"
for word in version --version; do
  SSH_ORIGINAL_COMMAND=$word "$pocket" --door > "$T/out" 2> "$T/err"
  check "phone: $word is refused" "$? $(cat "$T/out")" "2 "
  check "phone: $word gets the list of verbs" "$(tail -n 1 "$T/err")" "verbs: on off state show card full hash text run skip copy lob"
done
exit $fail
