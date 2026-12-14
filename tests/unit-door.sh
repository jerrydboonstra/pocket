#!/usr/bin/env bash
# Ancestry decisions use a checkout-only process table and captured ps rows, never the host's process tree.
set -u
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'rm -rf "$T"' EXIT
export POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny POCKET_NOTIFY=none
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
door() { SSH_ORIGINAL_COMMAND=state "$pocket" --door > "$T/out" 2>&1; echo $?; }
for daemon in sshd sshd-session /usr/sbin/sshd; do
  printf 'self 1 0 %s\n' "$daemon" > "$POCKET_TEST_PROCESS_TABLE"
  check "root $daemon admits the door" "$(door):$(cat "$T/out")" 0:none
done
for row in 'self 1 501 sshd' 'self 1 0 bash' 'self 1 0 fake-sshd' 'self 1 0 sshd-session-extra' 'malformed'; do
  printf '%s\n' "$row" > "$POCKET_TEST_PROCESS_TABLE"
  check "reject $row" "$(door)" 2
done
# Boundary: exactly eight ancestors, never the ninth.
for depth in 8 9; do
  : > "$POCKET_TEST_PROCESS_TABLE"
  for ((n=1; n<=depth; n++)); do
    pid=$n; [ "$n" != 1 ] || pid=self
    if [ "$n" = "$depth" ]; then uid=0; comm=sshd; else uid=501; comm=bash; fi
    printf '%s %s %s %s\n' "$pid" "$((n+1))" "$uid" "$comm" >> "$POCKET_TEST_PROCESS_TABLE"
  done
  want=2; [ "$depth" != 8 ] || want=0
  check "$depth ancestors" "$(door)" "$want"
done
printf 'self self 501 bash\n' > "$POCKET_TEST_PROCESS_TABLE"
check "a cyclic table terminates and refuses" "$(door)" 2
printf 'self 1 0 sshd\n' > "$POCKET_TEST_PROCESS_TABLE"
check "extra argv is refused" "$(SSH_ORIGINAL_COMMAND=state "$pocket" --door extra > /dev/null 2>&1; echo $?)" 2
check "empty original command is refused" "$(SSH_ORIGINAL_COMMAND="" "$pocket" --door > /dev/null 2>&1; echo $?)" 2
mkdir -p "$T/evil"
printf 'touch %q\n' "$T/lib-ran" > "$T/evil/config.sh"
check "door ignores POCKET_LIB" "$(POCKET_LIB=$T/evil door)" 0
check "chosen library never runs" "$([ -e "$T/lib-ran" ] && echo ran || echo clean)" clean
# A caller's tools must not be used by the production ancestry reader. Never invoke real ps in this fixture.
printf '#!/bin/sh\ntouch %s\n' "$T/fake-ps-ran" > "$T/evil/ps"; chmod 755 "$T/evil/ps"
check "fixture still works with a lying ps on PATH" "$(PATH=$T/evil:$PATH door)" 0
check "caller ps was never used" "$([ -e "$T/fake-ps-ran" ] && echo ran || echo clean)" clean
# Installed files ignore even a positive checkout seam. The marker fails before configuration or any verb.
env HOME="$HOME" bash "$here/../install.sh" > "$T/install.out" 2>&1
check "install for seam check" "$?" 0
# The caller might itself be in sshd's ancestry on a runner: pin ps to a failing absolute-reader stub in a scratch copy.
# The actual installed-file seam exclusion is checked below without relying on that host-specific answer.
python3 -I - "$HOME/.local/bin/pocket" "$HOME/.local/bin/installed-probe" <<'PY_SEAM'
import pathlib, sys
s = pathlib.Path(sys.argv[1]).read_text()
assert '/bin/ps' in s
s = s.replace('/bin/ps', '/usr/bin/false')
pathlib.Path(sys.argv[2]).write_text(s)
PY_SEAM
mkdir -p "$HOME/.local/.git"
chmod 755 "$HOME/.local/bin/installed-probe"
check "installed copy ignores fake process table" "$(SSH_ORIGINAL_COMMAND=state "$HOME/.local/bin/installed-probe" --door > /dev/null 2>&1; echo $?)" 2
# Contract samples: Linux keeps the same name for comm and ucomm; macOS rewrites comm to a title. The stub must
# honour the requested field, so asking for comm instead of ucomm cannot accidentally pass the macOS regression.
cat > "$T/ps-sample" <<'PS_SAMPLE'
#!/bin/sh
[ "$#" = 8 ] && [ "$1" = -p ] && [ "$3" = -o ] && [ "$4" = ppid= ] &&
  [ "$5" = -o ] && [ "$6" = uid= ] && [ "$7" = -o ] || exit 64
case $8 in comm=|ucomm=) ;; *) exit 64 ;; esac
case $PS_CONTRACT_PLATFORM in
  linux)
    case $2 in
      332579) printf '1 %s sshd\n' "${PS_CONTRACT_OWNER:-0}" ;;
      *) cat "$PS_CONTRACT_SAMPLE" ;;
    esac ;;
  macos)
    found=no
    while read -r captured_pid parent owner ucomm comm; do
      if [ "$captured_pid" = "$2" ]; then found=yes; break; fi
    done < "$PS_CONTRACT_SAMPLE"
    # The first real lookup has this test's pid; map it to the captured child's row, then follow captured parents.
    if [ "$found" = no ]; then
      read -r captured_pid parent owner ucomm comm < "$PS_CONTRACT_SAMPLE" || exit 65
    fi
    [ -n "$captured_pid" ] && [ -n "$comm" ] || exit 65
    case $8 in ucomm=) name=${PS_CONTRACT_UCOMM:-$ucomm} ;; comm=) name=$comm ;; esac
    printf '%s %s %s\n' "$parent" "${PS_CONTRACT_OWNER:-$owner}" "$name" ;;
  *) exit 64 ;;
esac
PS_SAMPLE
chmod 755 "$T/ps-sample"
unset PS_CONTRACT_OWNER PS_CONTRACT_UCOMM
export PS_CONTRACT_SAMPLE=$here/fixtures/ps-linux.txt PS_CONTRACT_PLATFORM=linux
python3 -I - "$HOME/.local/bin/pocket" "$T/contract" "$T/ps-sample" <<'PY_CONTRACT'
import pathlib, sys
s = pathlib.Path(sys.argv[1]).read_text()
assert '/bin/ps' in s
pathlib.Path(sys.argv[2]).write_text(s.replace('/bin/ps', sys.argv[3]))
PY_CONTRACT
chmod 755 "$T/contract"
contract_door() { env -u POCKET_TEST_PROCESS_TABLE SSH_ORIGINAL_COMMAND=state "$T/contract" --door > "$T/out" 2>&1; echo $?; }
check "Linux ps format preserves parent, uid and name" "$(contract_door):$(cat "$T/out")" 0:none
check "Linux non-root sshd is refused" "$(PS_CONTRACT_OWNER=501 contract_door)" 2

# Captured by the planner on the Mac through ssh to localhost, 2026-12-13; the user name was replaced with "user".
# Columns: pid ppid uid ucomm comm. Command: /bin/ps -o pid= -o ppid= -o uid= -o ucomm= -o comm=.
# This is the planner's 19:42Z replacement capture; the red proof used the orchestrator's earlier bash-child capture.
export PS_CONTRACT_SAMPLE=$here/fixtures/ps-macos.txt PS_CONTRACT_PLATFORM=macos
check "macOS rewritten sshd-session title admits the root accounting name" "$(contract_door):$(cat "$T/out")" 0:none
for name in bash sshd-copy; do
  check "macOS title cannot admit accounting name $name" "$(PS_CONTRACT_UCOMM=$name contract_door)" 2
done
check "macOS non-root sshd-session is refused" "$(PS_CONTRACT_OWNER=501 contract_door)" 2
exit "$fail"
