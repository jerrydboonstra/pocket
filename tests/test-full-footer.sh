#!/usr/bin/env bash
# Tests for Full command's own lines: the counts right above the command, and the footer under it (network commands it
# names, a pipe into a shell, and the start of the hash `pocket show` prints). Run with:
#   bash tests/test-full-footer.sh
# The temp dir is short on purpose, as in test-run.sh: the secret filter refuses a long run of path characters.
# shellcheck disable=SC2016 # the single quotes keep the dollar signs for the file or command written: they are the text under test
set -u
export POCKET_NOTIFY=none
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
T=$(mktemp -d /tmp/pocket.XXXXXX)
trap 'rm -rf "$T"' EXIT
export POCKET_STATE_DIR=$T/state POCKET_KILL_GRACE=1
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
tap() { SSH_ORIGINAL_COMMAND=$1 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door; }
ask() { printf '%s' "$1" | "$pocket" ask --item footer-item --who test:asker --why "asker words" --does "footer test"; }
handoff() { printf '%s' "$1" | "$pocket" ask --item footer-item --who test:asker --why "asker words" --does "footer test" --handoff; }
# an entry edited on disk, with the fingerprint written to match (as in test-run.sh): for text ask itself refuses, like sudo
refp() { chmod u+w "$T/state/run/$1.meta"; { printf 'text %s\n' "$({ shasum -a 256 2>/dev/null || sha256sum; } < "$T/state/run/$1.cmd" | cut -d' ' -f1)"; sed 1d "$T/state/run/$1.meta"; } > "$T/meta.refp"; cat "$T/meta.refp" > "$T/state/run/$1.meta"; }
edited() { local id; id=$(ask $'echo placeholder\n'); chmod u+w "$T/state/run/$id.cmd"; printf '%s' "$1" > "$T/state/run/$id.cmd"; refp "$id"; echo "$id"; }
hashof() { "$pocket" show "$1" | head -1 | cut -d' ' -f2; }
full() { tap "full $1"; }
# the lines between the counts line and the first footer line: the command as Full command shows it
body() { full "$1" | awk 'f && /^end of command · fingerprint /{exit} f{print} /^[0-9]+ lines? · [0-9]+ bytes?$/{f=1}'; }
counts() { full "$1" | grep -E '^[0-9]+ lines? · [0-9]+ bytes?$'; }
footer() { full "$1" | sed -n '/^end of command · fingerprint /,$p' | sed '/^--- output$/,$d' | sed '/^$/d'; }

# ---- where the lines go ----
id=$(ask $'echo one\necho two\n'); h=$(hashof "$id")
out=$(full "$id")
check "the counts line is right above the command" "$(grep -A1 -E '^[0-9]+ lines? · ' <<<"$out" | tr '\n' '|')" "2 lines · 18 bytes|echo one|"
check "below the asker's words: the from line, then a blank line, then the counts" "$(grep -A2 '^from test:asker on footer-item$' <<<"$out" | tr '\n' '|')" "from test:asker on footer-item||2 lines · 18 bytes|"
check "the footer comes right after the command" "$(grep -A1 '^echo two$' <<<"$out" | tr '\n' '|')" "echo two|end of command · fingerprint ${h:0:12}|"
check "a waiting ask ends with the footer" "$(tail -1 <<<"$out")" "end of command · fingerprint ${h:0:12}"
check "the fingerprint is the start of the hash pocket show prints" "$(footer "$id" | sed -n 's/^end of command · fingerprint //p')" "${h:0:12}"
check "the card is unchanged: two lines, no counts or footer" "$(tap "card $id" | wc -l | tr -d ' ') $(tap "card $id" | grep -c -E 'fingerprint|bytes')" "2 0"
check "show is unchanged: no counts or footer" "$("$pocket" show "$id" | grep -c -E 'fingerprint|[0-9] bytes')" 0

hid=$(handoff $'echo handed\n'); hh=$(hashof "$hid")
check "a waiting handoff ends with the footer" "$(full "$hid" | tail -1)" "end of command · fingerprint ${hh:0:12}"
check "a handoff has the counts line" "$(counts "$hid")" "1 line · 12 bytes"
tap "copy $hid" > /dev/null
check "a copied handoff still has the footer" "$(full "$hid" | tail -1)" "end of command · fingerprint ${hh:0:12}"

rid=$(ask $'echo ran-output\n'); rh=$(hashof "$rid"); tap "run $rid $rh" > /dev/null
out=$(full "$rid")
check "a finished entry: the footer sits between the command and the output" "$(grep -E -x -e 'echo ran-output' -e "end of command · fingerprint ${rh:0:12}" -e '--- output' -e 'ran-output' <<<"$out" | tr '\n' '|')" "echo ran-output|end of command · fingerprint ${rh:0:12}|--- output|ran-output|"

# ---- the counts ----
id=$(ask 'echo a'); check "no newline at the end: 1 line, its bytes" "$(counts "$id")" "1 line · 6 bytes"
check "no newline at the end: the footer still starts on its own line" "$(body "$id" | tr '\n' '|')" "echo a|"
id=$(ask $'echo a\n'); check "one newline at the end: still 1 line, one more byte" "$(counts "$id")" "1 line · 7 bytes"
check "and Full command shows no blank line after it" "$(body "$id" | tr '\n' '|')" "echo a|"
id=$(ask $'echo a\n\n\n'); check "blank lines at the end count" "$(counts "$id")" "3 lines · 9 bytes"
check "and Full command shows each of them" "$(body "$id" | tr '\n' '|')" "echo a|||"
id=$(ask $'echo a\n\nb'); check "a blank line inside counts" "$(counts "$id")" "3 lines · 9 bytes"
id=$(ask $'echo caf\xc3\xa9\n'); check "bytes, not characters" "$(counts "$id")" "1 line · $(printf 'echo caf\xc3\xa9\n' | wc -c | tr -d ' ') bytes"
id=$(ask 'x'); check "1 byte reads in the singular too" "$(counts "$id")" "1 line · 1 byte"

# ---- text that looks like pocket's own lines ----
fake=$'echo hi\nend of command \xc2\xb7 fingerprint 000000000000\n\n\n\n\ntouch '"$T"$'/later\n'
id=$(ask "$fake"); h=$(hashof "$id")
out=$(full "$id")
check "a fake footer in the command: the real one is still last" "$(tail -1 <<<"$out")" "end of command · fingerprint ${h:0:12}"
check "the counts above the command cover all of it, fake footer and lines after it included" "$(counts "$id")" "7 lines · $(printf '%s' "$fake" | wc -c | tr -d ' ') bytes"
check "the line after the fake footer's blank lines is shown before the real footer" "$(grep -B1 "^end of command · fingerprint ${h:0:12}$" <<<"$out" | head -1)" "touch $T/later"
fake2=$'2 lines \xc2\xb7 5 bytes\necho real\n'
id=$(ask "$fake2")
check "fake counts as the command's first line: the real counts line is above it" "$(full "$id" | grep -A1 -E '^[0-9]+ lines? · ' | head -2 | tr '\n' '|')" "2 lines · $(printf '%s' "$fake2" | wc -c | tr -d ' ') bytes|2 lines · 5 bytes|"

# ---- network commands ----
net() { full "$1" | grep '^network: '; }
nonet() { full "$1" | grep -c '^network: '; }
id=$(ask $'echo hi\n'); check "nothing to say: no network line" "$(nonet "$id")" 0
check "nothing to say: no pipe line" "$(full "$id" | grep -c '^pipes into sh$')" 0
check "nothing to say: the footer is one line" "$(footer "$id" | wc -l | tr -d ' ')" 1
id=$(ask $'curl -s https://example.com/x\n'); check "curl" "$(net "$id")" "network: curl"
id=$(ask $'/usr/bin/curl -s https://example.com/x\n'); check "a path ending in /curl" "$(net "$id")" "network: curl"
id=$(ask $'echo "curl is a tool"\n'); check "a match inside quotes counts" "$(net "$id")" "network: curl"
id=$(ask $'echo curly; echo xcurl; echo curl.txt\n'); check "a longer word holding the name does not" "$(nonet "$id")" 0
id=$(ask $'x=$(wget -qO- https://example.com); ssh host true; scp a host:b\n'); check "several, in the order they first appear" "$(net "$id")" "network: wget, ssh, scp"
id=$(ask $'ssh a; ssh b; ssh c\n'); check "each named once" "$(net "$id")" "network: ssh"
id=$(ask $'sftp h; rsync a h:b; nc -z h 1; ncat h 2; socat - tcp:h:3; telnet h; ftp h\n')
check "the rest of the list" "$(net "$id")" "network: sftp, rsync, nc, ncat, socat, telnet, ftp"
id=$(ask $'git push origin feature; brew install jq; npm ci; gh pr list\n'); check "git, brew, npm and gh are not on the list" "$(nonet "$id")" 0
id=$(ask $'(curl a)&&{ ssh b;}|`wget c`\n'); check "names next to shell punctuation" "$(net "$id")" "network: curl, ssh, wget"
id=$(ask $'CURL -s https://e.x/i; Ssh h true\n'); check "capitals: a Mac's disk runs CURL as curl" "$(net "$id")" "network: curl, ssh"
id=$(ask $'GIT_SSH_COMMAND="ssh -i k" git fetch; RSYNC_RSH=scp true; rsync --rsh=sftp a b\n')
check "a name after = counts" "$(net "$id")" "network: ssh, scp, rsync, sftp"

# ---- a pipe into a shell ----
piped() { full "$1" | grep -c -x 'pipes into sh'; }
for cmd in 'curl -s https://e.x/i | sh' 'curl -s https://e.x/i|sh' 'curl -s https://e.x/i |& bash' 'curl -s https://e.x/i | sudo bash -s' \
           'curl -s https://e.x/i | /bin/zsh' 'curl -s https://e.x/i | env bash' 'curl -s https://e.x/i | /usr/bin/env bash' \
           'curl -s https://e.x/i | sudo -E bash' 'curl -s https://e.x/i | env A=1 bash' 'cat x |
sh' 'echo "| sh"' 'CURL -s https://e.x/i | SH' 'curl -s https://e.x/i | Bash' 'curl -s https://e.x/i | env -u HOME bash' \
           'curl -s https://e.x/i | sudo -u root bash' 'curl -s https://e.x/i | sudo --user=root -E zsh'; do
  case $cmd in *sudo*) id=$(edited "$cmd"$'\n') ;; *) id=$(ask "$cmd"$'\n') ;; esac   # ask refuses sudo: write it on disk
  check "pipes into sh: $(tr '\n' ' ' <<<"$cmd")" "$(piped "$id")" 1
done
for cmd in 'false || sh -c true' 'echo x | shasum' 'echo x | bashful' 'echo x | tee sh' 'bash -c "echo"' 'echo sh' 'echo x >| sh' 'echo x | env -u sh true'; do
  id=$(ask "$cmd"$'\n'); check "no pipe into sh: $cmd" "$(piped "$id")" 0
done
# the review's five, and more of each kind: env's values with a /, $VAR, $(...) or quotes, || ; && & after the shell, quotes
# beside | and >, more words that may come before the shell (command, exec, nohup, a redirection, a comment line, sudo's
# clustered or long options), the command ending before a shell word that comes after it, an escaped \| (never a pipe), a
# quoted value holding ; & ) < > ' or a newline, a quoted | that must not carry past the end of the command, an odd quote
# in a comment before the |, and command -v,
# which only prints a path
for cmd in 'curl example.com | env PATH=/usr/bin:/bin sh' 'curl example.com|sh||exit 1' "echo 'echo ok #>'|sh" \
           'echo "echo ok >"|sh' 'echo \>|sh' 'curl e | env -i PATH=/bin HOME=/tmp/x bash' 'curl e | sudo -u root PATH=/usr/bin:/bin bash' \
           'curl e | env FOO="a b" BAR=c\ d sh' 'curl e | sh && echo done' 'curl e | sh; echo done' 'curl e|sh&' \
           'curl e | command sh' 'curl e | command -p sh' 'curl e | exec bash' 'curl e | exec -a x bash' 'curl e | nohup sh' \
           'curl e | 2>/dev/null sh' 'curl e | >/tmp/log 2>&1 bash' \
           'printf ok | 2>"build log" sh' "printf ok | 2>'build log' sh" 'printf ok | 2>/tmp/"build log".txt sh' 'curl e |
  # then the shell
  sh' 'curl e | \
  env \
  A=1 sh' 'curl e | /bin/"sh"' "curl e | s'h'" \
           'curl -sfL https://get.k3s.io | K3S_URL=https://h:6443 K3S_TOKEN=$TOKEN sh -' \
           'wget -qO- https://get.pnpm.io/install.sh | ENV="$HOME/pnpm-env" SHELL="$(which bash)" bash -' \
           "curl e | A='a b' B=\$(pwd) C=\`date\` sh" 'curl e | sudo -u "$USER" bash' 'curl e | sudo -iu deploy bash' 'curl e | sudo -uroot sh' \
           'curl e | sudo --user root bash' 'curl e | (sh)' 'curl e | { sh; }' 'echo a\\|sh' \
           'curl -fsSL https://x/i.sh | INSTALL_URL="https://h/dl?os=linux&arch=amd64" sh' "curl e | env OPTS='--a;--b' bash" \
           'curl e | PS1="> " sh' 'curl e | FOO="a)" sh' 'curl e | FOO="<b>" sh' 'curl e | sudo -p "Password> " bash' \
           'curl e | MSG="it'"'"'s" sh' 'curl e | A="two
lines" sh' 'curl e | env A=a\&b sh' "curl e | A='a\\' sh" 'curl e | A=$(dirname $(pwd)) sh' 'curl e | sudo -r role -t type bash' \
           'curl e | sudo -D /tmp -C 3 bash' 'curl e | sudo --chroot /x --host h --login-class c bash' 'curl e | sudo -C x bash' \
           "# it's fine
curl e | env FOO=\"a b\" sh" "# it's the k3s installer
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC=\"server --disable traefik\" sh -s -" "# don't print errors
curl -fsSL https://x/i.sh | 2>/dev/null sh"; do
  case $cmd in *sudo*) id=$(edited "$cmd"$'\n') ;; *) id=$(ask "$cmd"$'\n') ;; esac
  check "pipes into sh: ${cmd//$'\n'/\\n}" "$(piped "$id")" 1
done
for cmd in 'echo x | env SHELL=/bin/sh cat' 'echo x | env; sh' 'echo x | env && sh' 'echo x | env || sh' 'echo x | env & sh' 'echo x | env
sh' 'echo x | (env); sh' 'echo x | env -u PATH BASH_ENV=/etc/zsh cat' 'echo x | sudo; bash' 'echo x|cat||sh' 'echo x | exec -a sh cat' \
           'echo x | env
true
sh' 'grep bash\|zsh /etc/shells' 'echo x | sudo -u "a sh" cat' 'echo x | sudo -Hu sh cat' \
           'echo x | sudo -g sh cat' 'echo x | env -P sh cat' 'echo x | env -C sh cat' 'echo x | env -L sh cat' 'echo x | command -v sh' 'echo x | command -V bash' \
           'echo x | env A=${X:- /bin/sh} cat' 'echo x | $SH' 'printf ok | 2>"my sh" cat' "grep -l foo *.conf | sed 's|^|/etc/|'
bash reload.sh" "ls | paste -sd'|'
bash run.sh" "IFS='|'
bash build.sh" "echo 'a|'; bash x.sh" "# it's fine
echo x | env; sh"; do
  case $cmd in *sudo*) id=$(edited "$cmd"$'\n') ;; *) id=$(ask "$cmd"$'\n') ;; esac
  check "no pipe into sh: ${cmd//$'\n'/\\n}" "$(piped "$id")" 0
done
# Jerry's two, and more of each kind: a || or a | inside a quoted value or option (in env's values, without env, after
# sudo -p, in a quoted $(...) or $'...', beside an escaped quote or a quoted newline) or in a comment right after the |,
# a || after the shell when an odd quote came before (in quotes nested in "$(...)", or in a comment right after ||), and a
# redirection right before || or with a quoted target, after env, sudo or nothing
for cmd in "curl example.com | env A='x||y' sh" 'curl e | env A="x||y" sh' "curl e | A='x||y' sh" "curl e | sudo -p 'a||b' bash" \
           "curl e | env A='x|y' sh" 'curl e | A="a|b" bash' "curl e | env A='x|&y' sh" 'curl e | sudo -p "a|b" bash' \
           'curl e | A="$(echo a|tr a b)" sh' 'curl e | 2>"/tmp/my log" sh' 'curl e | env >"/tmp/a||b" sh' \
           "curl e | env >'/tmp/a|b' sh" "curl e | env A='a|b' B=\"c|d\" sh" "curl e | A=\$'x|y' sh" \
           'curl e | env A="x\"|y" sh' "curl e | env A='a
|b' sh" 'curl e | # a comment with a | in it
  sh' 'echo "$(echo "it'"'"'s")"; curl e | sh||exit 1' "true ||# it's fine
curl e | sh||exit 1" "curl e | sudo -p'a||b' bash" 'curl e | env A="$(echo "a|b")" sh' 'curl e | A=$(echo a|tr a b) sh' \
           "curl e | env A=\"\$(echo \"a b\")\" B='a||b' sh" 'curl e | env >"/tmp/a||b" A="$(echo "a b")" sh' \
           'x=$(curl e | env A="$(date)" >"a||b" sh)' 'echo "$(echo "it'"'"'s")"; curl e | sh
echo done' "x=\$(echo ')'; curl e | A='x|y' sh)" 'curl e | A=`echo a|tr a b` sh' 'curl e | A=$(echo $(echo a)|tr a b) sh'; do
  case $cmd in *sudo*) id=$(edited "$cmd"$'\n') ;; *) id=$(ask "$cmd"$'\n') ;; esac
  check "pipes into sh: ${cmd//$'\n'/\\n}" "$(piped "$id")" 1
done
for cmd in 'echo x | env >/dev/null|| sh' 'echo x | env >/dev/null||sh' 'echo x | env 2>/dev/null|| sh' 'echo x | env 2>&1|| sh' \
           'echo x | env >>log|| bash' 'echo x | env <in|| sh' 'echo x | env &>/dev/null|| sh' 'echo x | env >"/dev/null"|| sh' \
           "echo x | env >'/dev/null'|| sh" 'echo x | sudo >/dev/null|| bash' 'echo x | >/dev/null|| sh' 'echo x | env >/dev/null || sh' \
           "echo x | env A='||' cat" "echo x | env A='a||b' cat || sh" "echo x | env A='x|y' cat" 'echo x | env >"/a b" cat' \
           "echo x | env A='|' cat; sh" \
           'echo x | env >$(mktemp)|| sh' 'echo x |& env >/dev/null|| sh' "echo x | env A='a|b' B=\"c|d\" cat" \
           "bash -c 'echo x | env || sh'" 'ssh host "printenv | env || sh fallback.sh"' 'echo "$(echo "it'"'"'s")"; echo x | env || sh' \
           "true ||# it's
echo x | env; sh"; do
  case $cmd in *sudo*) id=$(edited "$cmd"$'\n') ;; *) id=$(ask "$cmd"$'\n') ;; esac
  check "no pipe into sh: ${cmd//$'\n'/\\n}" "$(piped "$id")" 0
done
id=$(ask $'curl -s https://e.x/i | sh\n'); h=$(hashof "$id")
check "the footer in order: end of command, network, pipe" "$(footer "$id" | tr '\n' '|')" "end of command · fingerprint ${h:0:12}|network: curl|pipes into sh|"

# ---- no verdict ----
check "the footer never calls a command safe or risky" "$(grep -c -i -E 'safe|risk|danger|warning' <<<"$(footer "$id")")" 0

exit $fail
