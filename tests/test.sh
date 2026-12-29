#!/usr/bin/env bash
# Tests for pocket's verbs and its ssh door. Run with: bash tests/test.sh
# Part 1 runs the script directly. Part 2 starts a scratch sshd on loopback, as the current user, with a
# throwaway key and a scratch authorized_keys line shaped like the real one, and tries the three refusals
# from the item through real ssh. It touches neither ~/.ssh nor ~/.local/state. With POCKET_REQUIRE_SSH=1 a host that cannot run part 2 fails.
set -u
export POCKET_NOTIFY=none     # the tests never send a notification; test-notify.sh covers that with a stub
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
# shellcheck source=tests/helpers/assembled.bash
. "$here/helpers/assembled.bash"
src=$(assembled_pocket "$pocket") || exit 1   # the whole source, for the checks that read its text
# only an sshd that was started is killed: `kill 0` would signal this whole process group, the CI runner's included
T=$(mktemp -d); sshd_pid=; trap '[ -z "$sshd_pid" ] || kill "$sshd_pid" 2>/dev/null; rm -rf "$T"' EXIT
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
export POCKET_STATE_DIR=$T/state
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny   # the repo's lib; no config or deny file of your own

# 1: the verbs from a shell
check "state with no flag" "$("$pocket" state)" none
check "on" "$("$pocket" on)" "on 0s"
check "state after on" "$("$pocket" state | awk '{print $1}')" on
check "flag has two lines" "$(wc -l < "$POCKET_STATE_DIR/flag" | tr -d ' ')" 2
check "flag line 1" "$(sed -n 1p "$POCKET_STATE_DIR/flag")" on
check "flag line 2 is epoch seconds" "$(sed -n 2p "$POCKET_STATE_DIR/flag" | grep -c -E '^[0-9]{10}$')" 1
"$pocket" off >/dev/null
check "off keeps the file" "$(sed -n 1p "$POCKET_STATE_DIR/flag")" off
check "state after off" "$("$pocket" state | awk '{print $1}')" off
printf 'on\n%s\n' "$(( $(date +%s) - 120 ))" > "$POCKET_STATE_DIR/flag"
age=$("$pocket" state)      # a second may tick over between the write above and this read
check "state age" "$(grep -c -x -E 'on 12[01]s' <<<"$age"):${age%% *}" "1:on"
printf 'garbage\n' > "$POCKET_STATE_DIR/flag"
check "state with a bad flag" "$("$pocket" state)" none

# 2: refusals through SSH_ORIGINAL_COMMAND, with a marker that must not appear
refused() { # name command
  rm -f "$T/x"; local out rc
  out=$(SSH_ORIGINAL_COMMAND=$2 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door 2>&1); rc=$?
  check "$1 exit 2" "$rc" 2
  check "$1 lists the verbs" "$(grep -c 'verbs: on off state show card full hash text run skip copy lob' <<<"$out")" 1
  check "$1 ran nothing" "$([ -e "$T/x" ] && echo made || echo clean)" clean
}
refused "injection by semicolon" "on; touch $T/x"
refused "injection by substitution" "on \$(touch $T/x)"
refused "injection by backtick" 'on `touch '"$T"'/x`'
refused "injection by newline" $'on\ntouch '"$T"'/x'
refused "unknown verb" "ls"
refused "sudo" "sudo -n true"
refused "empty command" ""
refused "extra argument" "state now"
# key and shortcut are local verbs only: the device key reaches neither
export POCKET_AUTHORIZED_KEYS=$T/never-written
everything() { (cd "$T" && find . | sort && find . -type f -exec cksum {} + | sort) | cksum; }
for c in "key add -" "shortcut make"; do
  before=$(everything)
  refused "'$c' over the ssh door" "$c"
  check "'$c' changed nothing" "$(everything):$([ -e "$POCKET_AUTHORIZED_KEYS" ] && echo made || echo absent)" "$before:absent"
done
check "a listed verb through the variable" "$(SSH_ORIGINAL_COMMAND='  state  ' "$pocket" --door)" "$("$pocket" state)"

# Exactly one marker is required, including a plain SSH login with no original command.
out=$(env -u SSH_ORIGINAL_COMMAND SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door 2>&1); rc=$?
check "marker login without command: exit 2" "$rc" 2
check "marker login without command: no verb" "$(grep -c '^pocket: no verb$' <<<"$out")" 1
check "marker and original command" "$(SSH_ORIGINAL_COMMAND=state "$pocket" --door)" "$("$pocket" state)"
check "marker with extra argv is local and refused" "$(env -u SSH_ORIGINAL_COMMAND -u SSH_CONNECTION "$pocket" --door state >/dev/null 2>&1; echo $?)" 2
# A single dispatcher function must own every assignment selecting door mode.
if ! python3 - "$src" <<'PYGUARD'
import pathlib, re, sys
code = pathlib.Path(sys.argv[1]).read_text()
assign = r"""(?m)(?:^|[;\s])(?:(?:local|declare)(?:\s+-[a-zA-Z]+)*\s+)?(?:mode=["']?ssh["']?|verbs=["']?\$(?:SSH_VERBS|\{SSH_VERBS\})["']?)(?=[;\s]|$)"""
def one_selector(source):
    selector = re.search(r'^dispatch_mode\(\) \{\n.*?^\}', source, re.M | re.S)
    return bool(selector and re.search(assign, selector[0]) and not re.search(assign, source[:selector.start()] + source[selector.end():]))
ok = one_selector(code)
print(('ok   ' if ok else 'FAIL ') + 'door mode has one dispatcher selector')
# Pin the guard itself: a bypass in any supported assignment spelling must be caught.
sample = 'dispatch_mode() {\n  mode=ssh; verbs=$SSH_VERBS\n}\n'
for bypass in ('mode=ssh', 'mode="ssh"', "mode='ssh'", 'verbs=$SSH_VERBS', 'verbs="$SSH_VERBS"', 'verbs=${SSH_VERBS}', 'local verbs=${SSH_VERBS}', 'declare -g verbs="${SSH_VERBS}"'):
    caught = not one_selector(sample + bypass + '\n')
    print(('ok   ' if caught else 'FAIL ') + 'dispatcher guard catches ' + bypass)
    ok = ok and caught
sys.exit(0 if ok else 1)
PYGUARD
then
  fail=1
fi

# 3: real ssh to a scratch sshd with a forced-command key
if ! command -v sshd >/dev/null && [ ! -x /usr/sbin/sshd ]; then
  [ "${POCKET_REQUIRE_SSH:-}" != 1 ] || { echo "FAIL ssh part: no sshd, and POCKET_REQUIRE_SSH=1"; exit 1; }
  echo "skip ssh part: no sshd"; exit $fail
fi
sshd=$(command -v sshd || echo /usr/sbin/sshd)
ssh-keygen -q -t ed25519 -N '' -f "$T/hostkey"
ssh-keygen -q -t ed25519 -N '' -f "$T/phonekey"
# The forced command uses a scratch launcher only to supply isolated test settings.
# key add itself must produce the authorized_keys line that sshd reads.
mkdir -p "$T/door"
printf '#!/usr/bin/env bash\nexport POCKET_STATE_DIR=%q POCKET_LIB=%q POCKET_CONFIG=%q POCKET_DENY=%q POCKET_TEST_PROCESS_TABLE=%q HOME=%q\nexec %q "$@"\n' \
  "$POCKET_STATE_DIR" "$POCKET_LIB" "$POCKET_CONFIG" "$POCKET_DENY" "$POCKET_TEST_PROCESS_TABLE" "$HOME" "$pocket" > "$T/door/pocket"
chmod +x "$T/door/pocket"
add_ssh_key() { POCKET_BIN=$T/door/pocket POCKET_AUTHORIZED_KEYS=$T/authorized_keys "$pocket" key add "$T/phonekey.pub"; }
add_ssh_key > "$T/key-add.out" 2>&1
check "ssh: key add generated the line" "$?" 0
check "ssh: generated line uses the marker" "$(grep -c -- ' --door" ssh-ed25519 ' "$T/authorized_keys")" 1
port=$(( 20000 + RANDOM % 20000 ))
cat > "$T/sshd_config" <<CFG
Port $port
ListenAddress 127.0.0.1
HostKey $T/hostkey
AuthorizedKeysFile $T/authorized_keys
PidFile $T/sshd.pid
UsePAM no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
StrictModes no
CFG
"$sshd" -D -f "$T/sshd_config" -E "$T/sshd.log" &
sshd_pid=$!
for _ in $(seq 1 50); do nc -z 127.0.0.1 "$port" 2>/dev/null && break; sleep 0.1; done
rssh() { ssh -i "$T/phonekey" -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -p "$port" "$(id -un)@127.0.0.1" "$@" 2>&1; }

rm -f "$POCKET_STATE_DIR/flag"
check "ssh: state" "$(rssh state)" none
check "ssh: on" "$(rssh on)" "on 0s"
check "ssh: state after on" "$(rssh state | awk '{print $1}')" on
for c in "ls" "on; id" "sudo -n true"; do
  out=$(rssh "$c"); rc=$?
  check "ssh '$c' exit 2" "$rc" 2
  check "ssh '$c' lists the verbs" "$(grep -c 'verbs: on off state show card full hash text run skip copy lob' <<<"$out")" 1
done
rm -f "$T/x"; rssh "on; touch $T/x" >/dev/null
check "ssh: nothing ran" "$([ -e "$T/x" ] && echo made || echo clean)" clean
id=$(printf 'echo x >> ssh-runs; echo from-ssh\n' | "$pocket" ask --item flag-item --who test --why "ssh round trip")
h=$(rssh "show $id" | head -1 | cut -d' ' -f2)
check "ssh: show prints the id and hash on line 1" "$(rssh "show $id" | head -1 | cut -d' ' -f1)" "$id"
check "ssh: run with the shown hash runs the text" "$(rssh "run $id $h" | tail -1)" from-ssh
out=$(rssh "run $id $h"); rc=$?
check "ssh: a second run reports success" "$rc" 0
out=${out/ at [0-9][0-9]:[0-9][0-9]/ at HH:MM}
check "ssh: a second run reports the stored result" "$out" "Already handled: done at HH:MM, exit 0."
check "ssh: the command still ran only once" "$(wc -l < "$HOME/ssh-runs" | tr -d ' ')" 1
check "ssh: ask is not a verb for the phone" "$(rssh "ask --item x --who y --why z" >/dev/null; echo $?)" 2
check "ssh: result is not a verb for the phone" "$(rssh "result $id" >/dev/null; echo $?)" 2
check "ssh: a plain login gets no shell" "$(rssh </dev/null | grep -c 'verbs: on off state show card full hash text run skip copy lob')" 1
# Old forced-command lines refuse, with the repair named, until key add updates them.
sed 's/ --door"/"/' "$T/authorized_keys" > "$T/legacy_keys"
chmod 600 "$T/legacy_keys"
mv "$T/legacy_keys" "$T/authorized_keys"
out=$(rssh state); rc=$?
check "ssh legacy: refused" "$rc" 2
check "ssh legacy: repair named" "$(grep -c 'pocket key add' <<<"$out")" 1
check "ssh legacy: one line" "$(wc -l <<<"$out" | tr -d ' ')" 1

add_ssh_key > "$T/key-update.out" 2>&1
check "ssh: key add rewrote the legacy line" "$?" 0
check "ssh migrated: state through the rewritten line" "$(rssh state | awk '{print $1}')" "$("$pocket" state | awk '{print $1}')"
migrated_id=$(printf 'echo from-migrated-key\n' | "$pocket" ask --item migrated-key --who test --why "rewritten key round trip")
migrated_hash=$(rssh "show $migrated_id" | head -1 | cut -d' ' -f2)
check "ssh migrated: run uses the rewritten key line" "$(rssh "run $migrated_id $migrated_hash" | tail -1)" from-migrated-key

exit $fail
