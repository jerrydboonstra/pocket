#!/usr/bin/env bash
# Tests for install.sh and the ~/.local/bin/phone wrapper it leaves, in a throwaway HOME: an existing forced-command line
# naming phone keeps opening the same door. Run with: bash tests/unit-wrapper.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$here/..
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
[ -f "$root/install.sh" ] || { echo "FAIL install.sh is not there"; exit 1; }
H=$T/home; mkdir -p "$H"
# nothing from this machine's environment or config reaches the installed copy: pocket finds lib/ by its installed path
clean() { env -i HOME="$H" PATH="$PATH" "$@"; }
install_pocket() { clean bash "$root/install.sh" "$@" >"$T/inst.out" 2>&1; echo $?; }
snap() { (cd "$H" && find . -path ./.local/state -prune -o -print | sort && find . -path ./.local/state -prune -o -type f -exec cksum {} + | sort -k3); }
bin=$H/.local/bin

check "install: exit" "$(install_pocket)" 0
check "pocket is installed and runs" "$([ -x "$bin/pocket" ] && echo yes)" yes
check "lib is installed" "$(cmp -s "$root/lib/config.sh" "$H/.local/share/pocket/lib/config.sh" && echo same)" same
check "the shortcut's icon is installed" "$(cmp -s "$root/assets/shortcut-icon.png" "$H/.local/share/pocket/assets/shortcut-icon.png" && echo same)" same
check "tell-meow is installed and executable" "$([ -x "$H/.local/share/pocket/tell-meow" ] && echo yes)" yes
check "tell-meow is a byte-identical copy" "$(cmp -s "$root/examples/tell-meow" "$H/.local/share/pocket/tell-meow" && echo same)" same
check "plain install leaves config alone" "$([ ! -e "$H/.config/pocket" ] && echo yes)" yes
check "phone is a two-line wrapper" "$(wc -l < "$bin/phone" | tr -d ' ')" 2
check "which execs pocket's absolute path" "$(sed -n 2p "$bin/phone")" "exec $bin/pocket \"\$@\""

bash_bin=/opt/homebrew/bin/bash; [ -x "$bash_bin" ] && [ ! -e "$(command -v bash).no-homebrew" ] || bash_bin=$(command -v bash)
check "pocket has an absolute privileged shebang" "$(head -1 "$bin/pocket")" "#!$bash_bin -p"
check "phone has an absolute privileged shebang" "$(head -1 "$bin/phone")" "#!$bash_bin -p"
d=$(clean "$bin/pocket" state 2>&1); drc=$?
w=$(clean "$bin/phone" state 2>&1); wrc=$?
check "state through the wrapper: output" "$w" "$d"
check "state through the wrapper: exit" "$wrc:$drc" "0:0"
for entry in pocket phone; do
  out=$(clean SSH_ORIGINAL_COMMAND=state "$bin/$entry" 2>&1); rc=$?
  check "$entry: old key line refused" "$rc:$(grep -c 'pocket key add' <<<"$out")" 2:1
done

# An installed copy should use its own config loader even when the general lib folder exists.
mkdir -p "$H/.local/lib"
printf '# unrelated library fixture, no pocket config loader\n' > "$H/.local/lib/config.sh"
out=$(clean "$bin/pocket" state 2>&1); rc=$?
check "install layout: own config loader takes precedence" "$rc:$out" "0:$d"
rm "$H/.local/lib/config.sh"; rmdir "$H/.local/lib"

# A standalone copy uses the account's install if present; a missing one names the account path.
# where only reads state and all caller paths are confined to the scratch fixture.
mkdir -p "$T/standalone/bin" "$T/other-home/.local/share/pocket/lib"
# shellcheck source=tests/helpers/assembled.bash
. "$here/helpers/assembled.bash"
cp "$(assembled_pocket "$root/bin/pocket")" "$T/standalone/bin/pocket"
printf '# unrelated library fixture, no pocket config loader\n' > "$T/other-home/.local/share/pocket/lib/config.sh"
account_home=$(bash -c '. "$1"; _pocket_account_home' _ "$root/lib/config.sh")
account_lib=$account_home/.local/share/pocket/lib/config.sh
out=$(env -i HOME="$T/other-home" PATH="$PATH" POCKET_CONFIG="$T/no-config" POCKET_DENY="$T/no-deny" \
  POCKET_STATE_DIR="$T/standalone-state" POCKET_IDLE_S=600 bash "$T/standalone/bin/pocket" where 2>&1); rc=$?
if [ -r "$account_lib" ]; then
  check "standalone: account library answers with the caller HOME isolated" "$rc:$out" "0:phone idle 10 min"
else
  check "standalone: missing library names the account path" "$rc:$out" "0:pocket: $account_lib is missing: run pocket's install.sh"$'\n'"unknown bad config"
fi
# Upgrade a recognised legacy wrapper without --force, then prove both forms are idempotent.
printf '#!/usr/bin/env bash\nexec %q "$@"\n' "$bin/pocket" > "$bin/phone"
check "install over the old wrapper: exit" "$(install_pocket)" 0
check "upgrade over an old wrapper again: exit" "$(install_pocket)" 0
check "old wrapper upgraded" "$(head -1 "$bin/phone")" "#!$bash_bin -p"

before=$(snap)
check "a second install: exit" "$(install_pocket)" 0
check "a second install changes nothing" "$(snap)" "$before"

printf '#!/bin/sh\necho someone-elses-phone\n' > "$bin/phone"; chmod 755 "$bin/phone"
rm "$bin/pocket"
before=$(snap)
check "over a phone that is not the wrapper: refused" "$([ "$(install_pocket)" != 0 ] && echo refused)" refused
check "and nothing changed" "$(snap)" "$before"
check "it says how to go on" "$(grep -c -e '--force' "$T/inst.out")" 1
check "--force replaces it" "$(install_pocket --force)" 0
check "with the wrapper" "$(sed -n 2p "$bin/phone")" "exec $bin/pocket \"\$@\""

# a link is replaced, never written through
rm "$bin/phone"; printf 'keep me\n' > "$T/target"; ln -s "$T/target" "$bin/phone"
check "a phone that is a link is refused without --force" "$([ "$(install_pocket)" != 0 ] && echo refused)" refused
check "--force over a link: exit" "$(install_pocket --force)" 0
check "the link's target is untouched" "$(cat "$T/target")" "keep me"
check "phone is a file now" "$([ -L "$bin/phone" ] && echo link || echo file)" file
check "an unknown argument is refused" "$([ "$(install_pocket --bogus)" != 0 ] && echo refused)" refused
exit $fail
