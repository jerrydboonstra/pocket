#!/usr/bin/env bash
# Tests for pocket's never-queue list: one refused case and one near miss per class, at ask and at run, the allowed
# cases (queued, then run against stub git and make that only print), the run-time recheck of an entry edited on
# disk, the entries a deny file adds, and an opt-in drift check against the Bash(...) entries of a settings file's
# permissions.deny. The drift check needs POCKET_DRIFT_SETTINGS and jq. Run with:
#   bash tests/test-denylist.sh
# POCKET_UNDER_TEST points it at another copy of pocket, to see it fail on one without the list.
# POCKET_DRIFT_SETTINGS names the settings file to read; when unset, the drift check is skipped.
set -u
export POCKET_NOTIFY=none
here=$(cd "$(dirname "$0")" && pwd)
pocket=${POCKET_UNDER_TEST:-$here/../bin/pocket}
T=$(mktemp -d /tmp/pocket.XXXXXX); trap 'rm -rf "$T"' EXIT
export POCKET_STATE_DIR=$T/state
export POCKET_LIB=$here/../lib POCKET_CONFIG=$T/no-config POCKET_DENY=$T/no-deny   # the repo's lib; no config or deny file of your own
# the scratch folder of these cases sits in the sandbox: a prefix that does not exist matches nothing, and a path is judged by where it leads
export POCKET_SCRATCH_PREFIXES="$T/scratch/"
mkdir -p "$T/ran" "$T/stub" "$T/state/run" "$T/scratch"
for c in git make curl ssh-add; do
  printf '#!/bin/sh\necho "stub %s $*"\n' "$c" > "$T/stub/$c"; chmod 755 "$T/stub/$c"
done
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$T/home"
fail=0
second_asks=0   # refused cases asked a second time, in upper case
have_realpath=no
if command -v realpath >/dev/null; then have_realpath=yes; fi
skipped_scratch=0
# Count only cases that need a scratch path to resolve; every refusal case still runs.
needs_realpath() {
  [ "$have_realpath" = yes ] && return 0
  skipped_scratch=$((skipped_scratch + 1))
  return 1
}
have_timeout=no
if command -v timeout >/dev/null; then have_timeout=yes; fi
skipped_timeout=0
# The same for the cases that run timeout, which not every host has (an older macOS without coreutils).
needs_timeout() {
  [ "$have_timeout" = yes ] && return 0
  skipped_timeout=$((skipped_timeout + 1))
  return 1
}
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
tap() { SSH_ORIGINAL_COMMAND=$1 SSH_CONNECTION="1.2.3.4 5 6.7.8.9 22" "$pocket" --door; }
entries() { ls "$T/state/run" | grep -c '\.cmd$'; }
ranfiles() { ls "$T/ran" | wc -l | tr -d ' '; }
hashof() { "$pocket" show "$1" | head -1 | cut -d' ' -f2; }
S=$T/scratch/denylist-test-missing    # a scratchpad path that does not exist

# refused at ask: exit 2, the one line "refused: <reason>", and no entry written
refused() {  # reason, text
  local before out rc; before=$(entries)
  out=$(printf '%s' "$2" | "$pocket" ask --item deny-item --who test:asker --why testing 2>&1); rc=$?
  check "ask refuses [$2]: exit" "$rc" 2
  check "ask refuses [$2]: line" "$out" "refused: $1"
  check "ask refuses [$2]: no entry" "$(entries)" "$before"
  # the same text again with its command words in upper case: command words are compared without case, nothing else is
  local up; up=$(printf '%s' "$2" | perl -0pe 's/(?<![\w.\/~-])(?<!sudo )(git|rm|sudo|su|op|ssh-add|security|diskutil|terraform|xargs|timeout|env|find|nice|stdbuf|sh)(?![\w.\/-])/\U$1/g')
  [ "$up" != "$2" ] || return 0
  second_asks=$((second_asks + 1))
  out=$(printf '%s' "$up" | "$pocket" ask --item deny-item --who test:asker --why testing 2>&1); rc=$?
  check "ask refuses [$up]: exit" "$rc" 2
  check "ask refuses [$up]: line" "$out" "refused: $1"
  check "ask refuses [$up]: no entry" "$(entries)" "$before"
}
# queued at ask and never run: for a command the stub git can't stand in for (an absolute /usr/bin/git, a wrapper this host lacks)
queued() {  # text
  local before id; before=$(entries)
  id=$(printf '%s' "$1" | "$pocket" ask --item deny-item --who test:asker --why testing 2>&1)
  check "ask queues without running [$1]" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$id")" 1
  check "one more entry [$1]" "$(entries)" "$((before + 1))"
}
# allowed at ask, and run does not refuse it; the text runs with the stub git and make first on PATH
# The id and the run's report are read from stdout alone: ask prints its --does hint on stderr, and macOS's bash 3.2 now
# and then a line of its own. An ask that gives no id fails here, with what it said, so a case can't end without its run.
allowed() {  # text, a line its output must hold
  local id got out
  id=$(printf 'export PATH=%s/stub:$PATH\n%s\n' "$T" "$1" | "$pocket" ask --item deny-item --who test:asker --why testing 2>"$T/ask.err")
  [[ $id =~ ^[0-9a-f]{8}$ ]] && got="an id" || got="no id: $id$(cat "$T/ask.err")"
  check "ask queues [$1]" "$got" "an id"
  [ "$got" = "an id" ] || return
  out=$(tap "run $id $(hashof "$id")" 2>"$T/run.err")
  check "run is not refused [$1]" "$(sed -n 5p <<<"$out")" "status done"
  [ "$(sed -n 5p <<<"$out")" = "status done" ] || { echo "the run said:"; printf '%s\n' "$out"; cat "$T/run.err"; }
  [ -z "$2" ] || check "run output [$1]" "$(grep -c -F -x -e "$2" <<<"$out")" 1
}

# 1: force push
refused "force push" "git push -f origin feature/x"
refused "force push" "git push --force origin feature/x"
refused "force push" "git push --force-with-lease=feature/x origin feature/x"
refused "force push" "git push --force-if-includes origin feature/x"
refused "force push" "git push origin +feature/x"
refused "force push" "git -C /tmp/repo push -uf origin feature/x"
refused "force push" "git -c push.default=current push --force"
refused "force push" "/usr/bin/git push 'origin' \"--force\""
allowed "git push origin feature/x" "stub git push origin feature/x"
allowed "rm -f $T/ran/none" ""    # -f belongs to rm here, not to a push
# 2: a plain push naming main or master goes to your Go (a branch rule on the server stops a bad one); a delete of main is refused
allowed "git push origin main" "stub git push origin main"
allowed "git push origin HEAD:main" "stub git push origin HEAD:main"
allowed "git push origin x:master" "stub git push origin x:master"
allowed "git push origin HEAD:refs/heads/main" "stub git push origin HEAD:refs/heads/main"
allowed "git push --all origin" "stub git push --all origin"
allowed "git push --branches origin" "stub git push --branches origin"
allowed "cd /tmp && git push origin main" "stub git push origin main"
refused "delete of main" "git push --delete origin main"
refused "delete of main" "git push -d origin master"
refused "delete of main" "git push origin :master"
refused "delete of main" "git push origin :main"
refused "delete of main" "git push origin :refs/heads/main"
refused "delete of main" "git push origin --delete refs/heads/master"
refused "delete of main" "git push -dq origin main"
refused "delete of main" "git push -qd origin master"
refused "delete of main" "git push --prune --all origin"
refused "delete of main" "git push --prune --branches origin"
refused "delete of main" "git push --prune origin main"
refused "delete of main" "git push --prune origin HEAD:master"
allowed "git push --prune origin feature/x" "stub git push --prune origin feature/x"
refused "force push" "git push -f origin main"
refused "force push" "git push origin +main"
refused "force push" "git push --force-with-lease origin main"
refused "force push" "git push --mirror origin"
# 2b: git takes any unambiguous prefix of a long option, so an abbreviation counts as the option itself
refused "delete of main" "git push --del origin main"
refused "delete of main" "git push --dele origin master"
refused "delete of main" "git push --pru --all origin"
refused "delete of main" "git push --prun origin main"
refused "force push" "git push --forc origin main"
refused "force push" "git push --force-w origin main"
refused "force push" "git push --force-i origin main"
refused "force push" "git push --mirr origin"
refused "force push" "git push --f origin main"
allowed "git push --del origin old-branch" "stub git push --del origin old-branch"
# 2b2: git config set for one command can force a push or make any word a push: an alias, a remote's push refspec or
# mirror mode, by -c, --config-env, git config or the environment. send-pack is push's plumbing.
GCR="git alias or push config"
refused "$GCR" "git -c alias.p='push --force' p origin main"
refused "$GCR" "git -c Alias.P=status p"
refused "$GCR" "git -c 'remote.origin.push=+refs/heads/main:refs/heads/main' push origin"
refused "$GCR" "git -C /tmp/repo -c remote.origin.mirror=true push origin"
refused "$GCR" "git --config-env=alias.p=PUSHCMD p origin main"
refused "$GCR" "git --config-env alias.p=PUSHCMD p origin main"
refused "$GCR" "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=alias.p GIT_CONFIG_VALUE_0='push --force' git p origin main"
refused "$GCR" "export GIT_CONFIG_KEY_0=REMOTE.origin.PUSH"
refused "$GCR" "GIT_CONFIG_PARAMETERS=\"'user.name'='x'\" git push origin main"
refused "$GCR" "git config alias.p 'push --force'"
refused "$GCR" "cd /tmp/repo && git config --local remote.origin.mirror true"
refused "force push" "git send-pack --force /tmp/remote main"
refused "force push" "git send-pack /tmp/remote +main"
refused "force push" "git send-pack --mirror /tmp/remote"
refused "delete of main" "git send-pack /tmp/remote :main"
allowed "git -c user.name=x push origin feature/x" "stub git -c user.name=x push origin feature/x"
allowed "git -c push.default=current push origin feature/x" "stub git -c push.default=current push origin feature/x"
allowed "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=x git push origin feature/x" "stub git push origin feature/x"
refused "$GCR" "git config --get alias.p"
refused "$GCR" "git config --global --add remote.origin.push x"
# renaming a section to alias or remote.<name> turns its keys into alias.* or remote.*.push (both spellings)
refused "$GCR" "git config --rename-section foo alias"
refused "$GCR" "git config rename-section foo ALIAS"
refused "$GCR" "git config --rename-section zz remote.origin"
refused "$GCR" "git config --rename-sec foo alias"
refused "$GCR" "git config --ren zz Alias"
refused "$GCR" "git config --rename-s zz remote.origin"
allowed "git config --rem foo bar" "stub git config --rem foo bar"
allowed "git config --rename-section foo bar" "stub git config --rename-section foo bar"
refused "$GCR" "git --config-env=remote.origin.mirror=V push origin"
refused "$GCR" "GIT_CONFIG_KEY_0=remote.origin.mirror git status"
allowed "git --config-env=user.name=X push origin feature/x" "stub git --config-env=user.name=X push origin feature/x"
allowed "git config user.name x" "stub git config user.name x"
allowed "git config --get remote.origin.url" "stub git config --get remote.origin.url"
allowed "git send-pack /tmp/remote feature/x" "stub git send-pack /tmp/remote feature/x"
allowed "git push --dry origin main" "stub git push --dry origin main"
# 2c: --prune with a refspec whose destination can cover main or master (a remote main with no local main is deleted)
refused "delete of main" "git push --prune origin 'refs/heads/*:refs/heads/*'"
refused "delete of main" "git push --prune origin '*:*'"
refused "delete of main" "git push --prune origin 'refs/*:refs/*'"
refused "delete of main" "git push origin ':refs/heads/*'"
queued "git push --prune origin 'refs/heads/feature/*:refs/heads/feature/*'"
# 2c2: --prune with no refspec of its own (or the matching refspec ":") takes git's configured one, which can delete main
refused "delete of main" "git push --prune origin"
refused "delete of main" "git push --prune"
refused "delete of main" "git push --prune --repo=origin"
refused "delete of main" "git push --prune origin :"
refused "delete of main" "git push --prune origin 2>&1"
refused "delete of main" "git push --prune origin 2>/dev/null"
refused "delete of main" "git push --prune origin > push.log"
refused "delete of main" "git push --prune origin &>push.log"
refused "delete of main" "git push --prune origin # every branch"
refused "delete of main" "git push --prune origin>push.log"
refused "delete of main" "git push --prune origin 2>'x y'"
refused "delete of main" "git push --prune origin > \"a b\""
refused "delete of main" "git push --prune origin \$UNSET"
refused "delete of main" "git push --prune origin :\$UNSET"
allowed "git push --delete origin main2>&1" "stub git push --delete origin main2"
allowed "git push --prune origin feature/x 2>&1" "stub git push --prune origin feature/x"
allowed "git push origin :" "stub git push origin :"
# 2d: a brace word expands to several words in bash, so {main,topic} names main
refused "delete of main" "git push --delete origin {main,topic}"
refused "delete of main" "git push origin :{topic,master}"
refused "delete of main" "git push --delete origin refs/heads/{a,b}/x refs/heads/{main,z}"
allowed "git push --delete origin {old-a,old-b}" "stub git push --delete origin old-a old-b"
# 2d-old: the same on a bash without mapfile, such as the 3.2 a Mac ships, which an ssh forced command can land on.
# BASH_ENV turns the builtins off in the bash that runs pocket.
printf 'enable -n mapfile readarray 2>/dev/null\n' > "$T/no-mapfile"
export BASH_ENV=$T/no-mapfile
refused "delete of main" "git push --delete origin {main,topic}"
refused "delete of main" "git push origin :{topic,master}"
refused "delete of main" "git push --delete origin refs/heads/{a,b}/x refs/heads/{main,z}"
unset BASH_ENV
# 2d-long: a brace word too long to expand refuses a push, since it can name main
LONG=$(printf 'old-%.0s' {1..80})
LONG_REASON="brace word over 300 characters in a push: too long to check"
refused "$LONG_REASON" "git push --delete origin {main,$LONG}"
refused "$LONG_REASON" "git push origin :{$LONG,master}"
allowed "echo {a,$LONG}" "a $LONG"
allowed "echo git-push-notes {a,$LONG}" "git-push-notes a $LONG"
allowed "git push origin $LONG" "stub git push origin $LONG"
# 2d-value: -o takes a value, which may be attached; its letters are not flags
allowed "git push -odeploy origin main" "stub git push -odeploy origin main"
allowed "git push -ofoo origin main" "stub git push -ofoo origin main"
allowed "git push -qofast origin main" "stub git push -qofast origin main"
allowed "git push -uo ci.skip --delete main old-branch" "stub git push -uo ci.skip --delete main old-branch"
refused "delete of main" "git push -dodeploy origin main"
refused "force push" "git push -fofoo origin feature/x"
# 2d-continued: a backslash at the end of a line joins it to the next, as bash does, before anything is checked
refused "delete of main" $'git push --delete origin \\\nmain'
refused "delete of main" $'git push origin \\\n  :main'
refused "force push" $'git push origin x \\\n--force'
refused "sudo" $'su\\\ndo ls'
# shellcheck disable=SC2088 # the tilde is the text under test, not a path to expand
refused "~/.claude" $'ls \x7e/.cla\\\nude'
allowed $'git push \\\norigin topic' "stub git push origin topic"
# the first line is also read alone, where this prune push names no branch: a false refusal, kept as a cost
refused "delete of main" $'git push --prune origin \\\nfeature/x'
# bash does not continue a comment, so the next line's command is still checked on its own
refused "sudo" $'echo hi # x\\\nsudo ls'
refused "delete of main" $'echo hi # x\\\ngit push --delete origin main'
# nor the end line of a quoted heredoc: a delimiter may end in a backslash, and the line after it is a command
refused "sudo" $'cat <<\'E\\\' >/dev/null\nE\\\nsudo ls'
refused "recursive rm outside scratch" $'cat <<\'E\\\' >/dev/null\nE\\\nrm -r '"$T/ran"
refused "sudo" $'cat <<\'E\\\'\nx\nE\\\nsudo -n true'
# the command after such a line may be split itself: it is also read from its own first line on
refused "recursive rm outside scratch" $'cat <<\'E\\\' >/dev/null\nE\\\nrm \\\n-r '"$T/ran"
refused "delete of main" $'cat <<\'E\\\' >/dev/null\nE\\\ngit push \\\n--delete origin main'
refused "force push" $'echo hi # x\\\ngit push \\\n--force origin x'
# from the third line on too, and when the text ends in a backslash
refused "force push" $'echo hi # a\\\n# b\\\ngit push \\\n--force origin x'
refused "force push" $'echo hi # x\\\ngit push \\\n--force origin x \\'
# two backslashes are one literal backslash, so the line does not continue: this prune push names no branch, and the
# --force on the next line is no part of the push
refused "delete of main" $'git push --prune origin \\\\\nfeature/x'
queued $'git push origin feature/x \\\\\n--force'    # not run: --force would be a command of its own
# 2e: the remote is not a branch
allowed "git push --delete main old-branch" "stub git push --delete main old-branch"
allowed "git push main feature/x" "stub git push main feature/x"
refused "delete of main" "git push --delete main main"
allowed "git push origin main-fix" "stub git push origin main-fix"
allowed "git push --delete origin old-branch" "stub git push --delete origin old-branch"
allowed "git push origin :old-branch" "stub git push origin :old-branch"
allowed "git branch -D old-branch" "stub git branch -D old-branch"
allowed "git tag -d v9.9.9" "stub git tag -d v9.9.9"
allowed "make release" "stub make release"
allowed "make deploy" "stub make deploy"
# 3: recursive rm outside the scratchpad
refused "recursive rm outside scratch" "rm -r $T/ran"
refused "recursive rm outside scratch" "rm -Rf $T/ran"
refused "recursive rm outside scratch" "rm --recursive $T/ran"
# GNU rm takes any unambiguous prefix of --recursive, down to --r
refused "recursive rm outside scratch" "rm --r $T/ran"
refused "recursive rm outside scratch" "rm --recur $T/ran"
refused "recursive rm outside scratch" "rm -f --recursiv $T/ran"
queued "rm --rx $T/ran/none"
refused "recursive rm outside scratch" "rm -fr $S $T/ran"
refused "recursive rm outside scratch" "rm $T/ran -r"
refused "recursive rm outside scratch" "rm -rf $S/../../etc"
refused "recursive rm outside scratch" "rm -rf $T/scratch/\$X"
refused "recursive rm outside scratch" "rm -rf $T/scratch/"
refused "recursive rm outside scratch" "find $T -name x | xargs rm -rf"
refused "recursive rm outside scratch" "find $T -exec rm -rf {} +"
refused "recursive rm outside scratch" "if true; then rm -rf $T/ran; fi"
needs_realpath && allowed "rm -rf $S/a $S/b" ""
# a glob in a scratch path counts as outside: bash before 5.2 expands .? to .., which climbs out of the prefix
refused "recursive rm outside scratch" "rm -rf $S/.?/outside"
refused "recursive rm outside scratch" "rm -rf $S/.?/.?/.?/x"
refused "recursive rm outside scratch" "rm -rf $S/*/../x"
refused "recursive rm outside scratch" "rm -rf $S/.*"
refused "recursive rm outside scratch" "rm -rf $S/[.][.]/x"
refused "recursive rm outside scratch" "rm -rf $S/sub/*"
needs_realpath && allowed "rm -rf $S/sub" ""
needs_realpath && allowed "rm -rf $T/scratch/denylist-test-missing" ""

# a path is judged by where it leads: a link in scratch that leads outside makes the path outside, at ask and at the tap
mkdir -p "$T/scratch/real-dir" "$T/outside/x"
ln -s "$T/outside" "$T/scratch/out-link"
ln -s "$T/scratch/real-dir" "$T/scratch/in-link"
ln -s "$T/outside/x" "$T/scratch/out-link-final"
ln -s "$T/no-such-folder" "$T/scratch/dangling-link"
refused "recursive rm outside scratch" "rm -rf $T/scratch/out-link/x"
refused "recursive rm outside scratch" "rm -rf $T/scratch/out-link/"
refused "recursive rm outside scratch" "rm -rf $T/scratch/out-link/x/missing"
refused "recursive rm outside scratch" "rm -rf $T/scratch/out-link-final"
refused "recursive rm outside scratch" "rm -rf $T/scratch/dangling-link/x"
refused "recursive rm outside scratch" "rm -rf $T/scratch/real-dir $T/scratch/out-link/x"
needs_realpath && queued "rm -rf $T/scratch/real-dir"
needs_realpath && queued "rm -rf $T/scratch/real-dir/missing"
needs_realpath && queued "rm -rf $T/scratch/in-link/x"
needs_realpath && queued "rm -rf $T/scratch/in-link/"
# the final part of a path may itself be a link: one that leads outside is refused, even though rm would remove only the link
refused "recursive rm outside scratch" "rm -rf $T/scratch/dangling-link"
needs_realpath && queued "rm -rf $T/scratch/in-link"
# a scratch folder that is itself reached through a link (as a Mac's /tmp is), and a second prefix that does not exist
mkdir -p "$T/real-prefix/sub"
ln -s "$T/real-prefix" "$T/link-prefix"
saved_prefixes=$POCKET_SCRATCH_PREFIXES
export POCKET_SCRATCH_PREFIXES="$T/missing-prefix/ $T/link-prefix/"
needs_realpath && queued "rm -rf $T/link-prefix/sub"
needs_realpath && queued "rm -rf $T/link-prefix/sub/missing"
refused "recursive rm outside scratch" "rm -rf $T/missing-prefix/sub"
export POCKET_SCRATCH_PREFIXES=$saved_prefixes
# the same, when the link is made after the ask: the tap is what refuses it
if needs_realpath; then
  late_ask=$(printf 'rm -rf %s/scratch/late-link/x\n' "$T" | "$pocket" ask --item deny-item --who test:asker --why testing 2>/dev/null)
  check "a path through a link that does not exist yet is queued" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$late_ask")" 1
  ln -s "$T/outside" "$T/scratch/late-link"
  late_hash=$(hashof "$late_ask")
  out=$(tap "run $late_ask $late_hash" 2>&1); check "the tap refuses a link made after the ask: exit" "$?" 2
  check "the tap refuses a link made after the ask: reason" "$(grep -c '^refused: recursive rm outside scratch$' <<<"$out")" 1
  check "the tap refuses a link made after the ask: status" "$(cat "$T/state/run/$late_ask.status")" refused
  check "nothing outside scratch was removed at the tap" "$(ls "$T/outside")" x
fi
# a host with no realpath cannot tell where a path leads: every scratch path counts as outside
mkdir -p "$T/norealpath"
for d in $(printf '%s' "$PATH" | tr ':' ' '); do
  for f in "$d"/*; do
    [ -x "$f" ] && [ ! -d "$f" ] && [ "${f##*/}" != realpath ] && ln -s "$f" "$T/norealpath/${f##*/}" 2>/dev/null
  done
done
check "the stand-in PATH has no realpath" "$(PATH=$T/norealpath command -v realpath || echo none)" none
saved_path=$PATH
# shellcheck disable=SC2123 # the stand-in search path is the point of the case
PATH=$T/norealpath
refused "recursive rm outside scratch" "rm -rf $T/scratch/real-dir"
refused "recursive rm outside scratch" "rm -rf $S/sub"
queued "rm -f $T/ran/a"   # the stand-in search path still works for what needs no realpath
PATH=$saved_path
# the default scratch folder, where a Mac's /tmp is itself a link: it works when this host has that folder
default_scratch=/tmp/claude-$(id -u)
if needs_realpath; then
  if [ -d "$default_scratch" ]; then
    out=$(printf 'rm -rf %s/denylist-test-missing\n' "$default_scratch" | env -u POCKET_SCRATCH_PREFIXES "$pocket" ask --item deny-item --who test:asker --why testing 2>&1)
    check "the default scratch folder still queues" "$(grep -c -E '^[0-9a-f]{8}$' <<<"$out")" 1
  else
    echo "skip the default scratch folder: $default_scratch does not exist on this host"
  fi
fi
allowed "rm -f $T/ran/a" ""
# 4: sudo
refused "sudo" "sudo ls"
refused "sudo" "ls; /usr/bin/sudo -n true"
refused "sudo" "echo x | 'sudo' tee /tmp/x"
allowed "echo sudoku pseudo" "sudoku pseudo"
# 5: ~/.claude
refused "~/.claude" "cat ~/.claude/settings.json"
refused "~/.claude" "ls \$HOME/.claude"
refused "~/.claude" "ls \${HOME}/.claude"
refused "~/.claude" "ls $HOME/.claude/x"
refused "~/.claude" "ls '~/.claude'"
refused "~/.claude" "ls ~/\".claude\""
# a run starts in the home folder, so a relative .claude is ~/.claude too, as is ~+/ or ~<user>/
claude_reason=\~/.claude   # a variable, with the ~ escaped: ShellCheck flags a quoted ~ as one that does not expand
refused "$claude_reason" ".claude/hook.sh"
refused "$claude_reason" "./.claude/hook.sh arg"
refused "$claude_reason" "cat .claude/settings.json"
refused "$claude_reason" "printf x > .claude/settings.json"
refused "$claude_reason" "cd .claude && ls"
refused "$claude_reason" "ls ./.claude/x"
refused "$claude_reason" "ls x/../.claude"
refused "$claude_reason" "ls \".claude\""
refused "$claude_reason" "ls ~+/.claude"
refused "$claude_reason" "ls ~someone/.claude"
refused "$claude_reason" "ls --dir=.claude"
refused "$claude_reason" "ls ~//.claude"
refused "$claude_reason" "ls \${HOME}//.claude"
refused "$claude_reason" "ls $HOME//.claude"
refused "$claude_reason" "ls ../.claude"
refused "$claude_reason" "ls x/..//.claude"
refused "$claude_reason" "ls ~/x/..//.claude"
refused "$claude_reason" "ls ../../.claude/x"
refused "$claude_reason" "echo hi;.claude/x"
refused "$claude_reason" "echo x>.claude/y"
refused "$claude_reason" "ls (.claude)"
refused "$claude_reason" "ls \$HOME//.claude/x"
refused "$claude_reason" "ls ~someone//.claude"
refused "$claude_reason" "ls .//.claude"
allowed "echo ~/.claude-backup" ""
allowed "echo my.claude.txt x.claude docs/claude.md" "my.claude.txt x.claude docs/claude.md"
allowed "echo docs/.claude" "docs/.claude"
allowed "echo foo/.claudex a/.claude.bak" "foo/.claudex a/.claude.bak"
# 5b: the other files in the home folder that decide what later commands may do
tl=\~   # the tilde as text, in the reasons below
# shellcheck disable=SC2088,SC2016 # the tilde and the variables are the text under test
for f in .claude.json .config/pocket .ssh/config .bashrc; do
  for spelled in "$f" "./$f" "x/../$f" "~/$f" "~+/$f" "~someone/$f" "\$HOME/$f" "\${HOME}/$f" "$HOME/$f" "~//$f" "~/'$f'" "~/\"$f\""; do
    refused "~/$f" "cat $spelled"
  done
done
for f in .claude.json .config/pocket .ssh/authorized_keys .ssh/authorized_keys2 .ssh/rc .ssh/environment .ssh/config \
         .zshenv .zprofile .zshrc .zlogin .zlogout .bashrc .bash_profile .bash_login .bash_logout .profile; do
  refused "$tl/$f" "echo x >> ~/$f"
done
refused "$tl/.claude.json" "cp ~/.claude.json.backup /tmp/x"
refused "$tl/.config/pocket" "ls ~/.config/pocket/deny"
refused "$tl/.config/pocket" "ls ~/.config/./pocket"
refused "$tl/.config/pocket" "ls ~/.config//pocket"
refused "$tl/.ssh/config" "cat ~/.ssh//config"
refused "$tl/.bashrc" $'cat \x7e/.bas\\\nhrc'
refused "$tl/.bashrc" 'cat ~/.bas\hrc'
refused "$tl/.profile" "echo x >> .profile"
refused "$tl/.profile" 'echo x >> \.profile'
refused "$tl/.profile" 'echo x >> .pro\file'
# a home path holding characters a pattern would read as its own is still matched as written
odd="$T/o+(d)[1]"; mkdir -p "$odd"
out=$(printf 'cat %s/.bashrc' "$odd" | HOME=$odd "$pocket" ask --item deny-item --who test:asker --why testing 2>&1)
check "ask refuses a protected file under such a home path" "$out" "refused: ~/.bashrc"
# shellcheck disable=SC2088 # the tilde is the text under test
for spelled in "./.profile" "~+/.profile" "~someone/.profile" "\$HOME/.profile" "~/'.profile'"; do
  refused "~/.profile" "cat $spelled"
done
for ok in 'ssh -i ~/.ssh/id_ed25519 host true' 'cat docs/.bashrc.example' 'ls ~/.config' 'cat notes.profile' \
          'grep -r profile src' 'cat ~/.config/pocketbook/x' 'cat docs/.profile' "jq '.profile' data.json" \
          'jq -r ".profile.name" x.json' 'cat ~/.ssh/config.d/x' 'cat ~/.bashrc.example'; do
  queued "$ok"
done
# 6: op needs the Mac
refused "needs the Mac" "op read x"
refused "needs the Mac" "echo \$(op read x)"
refused "needs the Mac" "{ op read x; }"
refused "needs the Mac" "(op read x)"
refused "needs the Mac" "env op read x"
refused "needs the Mac" "exec op read x"
refused "needs the Mac" "! op read x"
refused "needs the Mac" "echo \`op read x\`"
refused "needs the Mac" "/usr/local/bin/op read x"
allowed "echo operation op-foo" "operation op-foo"
# 6b: commands that stop for a password typed at a terminal, which a tap cannot give. The near misses are queued and
# never run: the real commands are on this host.
PROMPT_REASON="needs a password typed at a terminal"
refused "$PROMPT_REASON" "security unlock-keychain"
refused "$PROMPT_REASON" "security unlock-keychain ~/Library/Keychains/login.keychain-db"
refused "$PROMPT_REASON" "/usr/bin/security -v unlock-keychain"
refused "$PROMPT_REASON" "cd /tmp && timeout 5 security unlock-keychain"
refused "$PROMPT_REASON" "passwd"
refused "$PROMPT_REASON" "/usr/bin/passwd someone"
refused "$PROMPT_REASON" "su"
refused "$PROMPT_REASON" "su - someone"
refused "$PROMPT_REASON" "echo x; /bin/su -c id"
refused "$PROMPT_REASON" "ssh-add"
refused "$PROMPT_REASON" "/usr/bin/ssh-add -t 3600"
refused "$PROMPT_REASON" "ssh-add 2>/dev/null"
refused "$PROMPT_REASON" "ssh-add && git push origin x"
# Lock and unlock still prompt, even when combined with a non-prompting action or a file.
for flags in -x -X -dx -xd -dX -Xd -lx -lX -Dx -DX; do
  refused "$PROMPT_REASON" "ssh-add $flags"
  refused "$PROMPT_REASON" "ssh-add $flags ~/.ssh/id_ed25519"
done
refused "$PROMPT_REASON" "ssh-add -l -x"
refused "$PROMPT_REASON" "ssh-add -d -X ~/.ssh/id_ed25519"
refused "holds a password on the command line" "security unlock-keychain -p hunter2"
refused "holds a password on the command line" "security unlock-keychain -phunter2 login.keychain"
queued "security find-generic-password -s x"
queued "security list-keychains"
queued "ssh-add ~/.ssh/id_ed25519"
queued "ssh-add -t 3600 ~/.ssh/id_ed25519"
queued "ssh-add -d"
queued "ssh-add -d ~/.ssh/id_ed25519"
queued "ssh-add -t 3600 -d"
queued "ssh-add -dt 3600"
refused "$PROMPT_REASON" "ssh-add -dK"
refused "$PROMPT_REASON" "ssh-add -d -K"
# An option's value or a filename containing x/X is not a lock flag.
queued "ssh-add -E sha256 -d"
queued "ssh-add -S /tmp/provider-X -d ~/.ssh/id_ed25519"
queued "ssh-add -- -x"
queued "ssh-add -l"
queued "ssh-add -L"
queued "ssh-add -D"
queued "cat /etc/passwd"
queued "echo sum suffix passwd-file"
# a long password is still stopped first, by the secret check
out=$(printf 'security unlock-keychain -p %s' "$(printf 'a1%.0s' {1..24})" | "$pocket" ask --item deny-item --who test:asker --why testing 2>&1); rc=$?
check "a long keychain password: exit" "$rc" 2
check "a long keychain password: the secret check" "$(grep -c 'looks like it holds a secret' <<<"$out")" 1
# 7: the global deny list, one hit per entry, then near misses
refused "global deny list: rm -rf /" "rm -rf /"
refused "global deny list: rm -rf / *" "rm -rf / x"
refused "global deny list: rm -rf ~" "rm -rf ~"
refused "global deny list: rm -rf ~/" "rm -rf ~/"
refused "global deny list: rm -rf \$HOME" "rm -rf \$HOME"
refused "global deny list: rm -rf \$HOME/" "rm -rf \"\$HOME/\""
refused "global deny list: sudo rm:*" "sudo rm x"
refused "global deny list: mkfs:*" "mkfs.ext4 /dev/sdz"
refused "global deny list: diskutil erase*" "diskutil eraseDisk APFS x disk9"
refused "global deny list: diskutil zeroDisk*" "diskutil zeroDisk disk9"
refused "global deny list: diskutil secureErase*" "diskutil secureErase 0 disk9"
refused "global deny list: dd if=:*" "dd if=/dev/zero of=/dev/sdz"
refused "global deny list: chmod -R 777 /*" "chmod -R 777 /"
allowed "echo mkfz diskutil list" "mkfz diskutil list"
allowed "dd of=/dev/null count=0 if=/dev/zero 2>/dev/null; echo dd-done" "dd-done"
mkdir -p "$T/perm"
allowed "chmod -R 755 $T/perm" ""
# 7b: a Mac's disk finds a command whatever its case (RM runs /bin/rm), and folds long s, sharp s, the Kelvin sign
# and the fi-style ligatures to plain letters, so command words are compared folded. A word that only holds the
# letters is not one.
refused "recursive rm outside scratch" "RM -rf $T/ran"
refused "recursive rm outside scratch" "Rm -Rf $T/ran"
refused "recursive rm outside scratch" "/BIN/RM -rf $T/ran"
refused "recursive rm outside scratch" "timeout 5 rM -r ~/x"
refused "sudo" "SUDO ls"
refused "sudo" "/usr/bin/Sudo -n true"
refused "sudo" $'\xc5\xbfudo ls'
refused "needs the Mac" "Op read x"
refused "needs the Mac" "/usr/local/bin/OP read x"
refused "$PROMPT_REASON" "PASSWD"
refused "$PROMPT_REASON" $'pa\xc3\x9fwd'
refused "force push" "GIT push --force origin feature/x"
refused "global deny list: mkfs:*" "MKFS.ext4 /dev/sdz"
refused "global deny list: diskutil erase*" $'di\xc5\xbfkutil eraseDisk APFS x disk9'
refused "global deny list: diskutil zeroDisk*" "DiskUtil zeroDisk disk9"
allowed "echo RMDIR Format OPEN Sudoku" "RMDIR Format OPEN Sudoku"
allowed "rmdir $T/ran/none 2>/dev/null; echo rmdir-done" "rmdir-done"
# wrappers, with and without option values, and ones no list names: every word that could start a refused
# command is checked as one 
refused "recursive rm outside scratch" "timeout 5 rm -rf ~/x"
refused "recursive rm outside scratch" "nice -n 10 rm -rf ~/x"
refused "recursive rm outside scratch" "env -u FOO rm -rf ~/x"
refused "recursive rm outside scratch" "xargs -n 1 rm -r"
refused "force push" "nice -n 5 git push -f origin x"
needs_timeout && allowed "timeout 9 git push origin main" "stub git push origin main"
refused "delete of main" "timeout 9 git push --delete origin main"
refused "force push" "timeout 9 git push -f origin main"
refused "recursive rm outside scratch" "stdbuf -oL rm -rf ~/x"
queued "ionice -c 3 git push origin main"
queued "gtimeout --signal=KILL 5 /usr/bin/git -C /tmp/repo push origin HEAD:main"
refused "delete of main" "gtimeout --signal=KILL 5 /usr/bin/git -C /tmp/repo push --delete origin main"
refused "recursive rm outside scratch" "sh -c 'rm -rf ~/x'"
refused "recursive rm outside scratch" "echo rm -rf x"    # a false hit, on purpose: it costs a bash block
needs_realpath && needs_timeout && allowed "timeout 5 rm -rf $S/c" ""
allowed "nice -n 5 git push origin feature/x" "stub git push origin feature/x"
# every GLOBAL_DENY entry, behind a wrapper with a value: a new entry whose first word deny_problem does not check
# from fails here
while IFS= read -r p; do
  case $p in *':*') hit=${p%:\*} ;; *'*') hit=${p%\*} ;; *) hit=$p ;; esac
  out=$(printf 'timeout 5 %s' "$hit" | "$pocket" ask --item deny-item --who test:asker --why testing 2>&1)
  check "behind timeout 5, [$hit] gives a deny list reason" "$(grep -c '^refused: global deny list: ' <<<"$out")" 1
done < <(sed -n '/^GLOBAL_DENY=(/,/^)/p' "$pocket" | sed -n "s/^  '\(.*\)'\$/\1/p")
check "nothing a refused ask named ran" "$(ranfiles)" 0

# the run-time recheck: an entry edited on disk after ask, run with the new text's hash, so the hash check passes
# and the list is what refuses it
# an entry edited on disk, with the fingerprint written to match: so a check after the fingerprint's own is tested alone
refp() { chmod u+w "$T/state/run/$1.meta"; { printf 'text %s\n' "$({ shasum -a 256 2>/dev/null || sha256sum; } < "$T/state/run/$1.cmd" | cut -d' ' -f1)"; sed 1d "$T/state/run/$1.meta"; } > "$T/meta.refp"; cat "$T/meta.refp" > "$T/state/run/$1.meta"; }
recheck() {  # reason, text
  local id h out want before
  id=$(printf 'touch %s/ran/recheck\n' "$T" | "$pocket" ask --item deny-item --who test:asker --why testing)
  chmod u+w "$T/state/run/$id.cmd"; printf '%s' "$2" > "$T/state/run/$id.cmd"; refp "$id"
  h=$(printf '%s' "$2" | { shasum -a 256 2>/dev/null || sha256sum; } | cut -d' ' -f1)
  check "show has the edited text's hash [$2]" "$(hashof "$id")" "$h"
  out=$(tap "run $id $h" 2>&1); check "run refuses the edited entry [$2]: exit" "$?" 2
  want=$(printf 'What: test:asker on deny-item: refused\nWhy: testing\nrefused: %s\nDo: check the output below\n\nstatus refused' "$1")
  check "run says why [$2]" "$out" "$want"
  check "result says why [$2]" "$("$pocket" result "$id")" "$want"
  before=$(ranfiles)
  out=$(tap "run $id $h" 2>"$T/repeat.err")
  check "a second run reports the refusal [$2]: exit" "$?" 0
  out=${out/ at [0-9][0-9]:[0-9][0-9]/ at HH:MM}
  check "a second run reports the refusal [$2]: stdout" "$out" "Already handled: refused at HH:MM."
  check "a second run reports the refusal [$2]: no stderr" "$(cat "$T/repeat.err")" ""
  check "a second run still runs nothing [$2]" "$(ranfiles)" "$before"
  check "status stays refused [$2]" "$(cat "$T/state/run/$id.status")" refused
}
recheck "force push" "git push --force origin x; touch $T/ran/r1"
recheck "delete of main" "git push --delete origin main; touch $T/ran/r2"
recheck "recursive rm outside scratch" "rm -rf $T/ran; touch $T/ran/r3"
recheck "sudo" "sudo true; touch $T/ran/r4"
recheck "~/.claude" "ls ~/.claude; touch $T/ran/r5"
recheck "$tl/.claude.json" "ls ~/.claude.json; touch $T/ran/r10"
recheck "$tl/.config/pocket" "ls ~/.config/pocket; touch $T/ran/r11"
recheck "$tl/.ssh/config" "ls ~/.ssh/config; touch $T/ran/r12"
recheck "$tl/.bashrc" "ls ~/.bashrc; touch $T/ran/r13"
recheck "needs the Mac" "op read x; touch $T/ran/r6"
recheck "global deny list: mkfs:*" "mkfs /dev/sdz; touch $T/ran/r7"
recheck "recursive rm outside scratch" "RM -Rf $T/ran; touch $T/ran/r9"
# Keep a broken run-time guard away from the real ssh-agent too.
recheck "$PROMPT_REASON" "export PATH=$T/stub:\$PATH; ssh-add -dx ~/.ssh/id_ed25519"
recheck "$PROMPT_REASON" "export PATH=$T/stub:\$PATH; ssh-add -l -X"
check "no edited entry ran" "$(ranfiles)" 0

# a deny file adds entries, in the built-in list's syntax; each one's first word is checked like a built-in's
printf '# mine\ncurl:*\nkubectl delete*\nTerraform destroy*\n' > "$T/deny"; chmod 600 "$T/deny"
allowed "curl https://example.com/x" "stub curl https://example.com/x"
export POCKET_DENY=$T/deny
refused "global deny list: curl:*" "curl https://example.com/x"
refused "global deny list: curl:*" "cd /tmp && timeout 5 /usr/bin/curl -s x"
refused "global deny list: kubectl delete*" "kubectl delete pod x"
queued "kubectl get pods"
refused "global deny list: curl:*" "CURL https://example.com/x"         # compared in lower case, like the built-in entries
refused "global deny list: terraform destroy*" "terraform destroy x"   # an entry's first word is kept in lower case
refused "global deny list: terraform destroy*" "TERRAFORM destroy x"
refused "global deny list: mkfs:*" "mkfs /dev/sdz"       # the built-in entries stay
recheck "global deny list: curl:*" "curl x; touch $T/ran/r8"
check "no entry the deny file names ran" "$(ranfiles)" 0
export POCKET_DENY=$T/no-deny

# drift: when opted in, GLOBAL_DENY must equal the Bash(...) entries of the settings file's permissions.deny, in order
settings=${POCKET_DRIFT_SETTINGS:-}
if [ -z "$settings" ]; then
  echo "skipped drift check: POCKET_DRIFT_SETTINGS is not set"
elif [ ! -e "$settings" ]; then
  echo "skipped drift check: settings file does not exist: $settings"
elif ! command -v jq >/dev/null; then
  echo "FAIL drift check: jq is not installed"; fail=1
elif ! want=$(jq -r '.permissions.deny[] | select(startswith("Bash(") and endswith(")")) | .[5:-1]' "$settings" 2>&1); then
  echo "FAIL drift check: could not read $settings: $want"; fail=1
else
  have=$(sed -n '/^GLOBAL_DENY=(/,/^)/p' "$pocket" | sed -n "s/^  '\(.*\)'\$/\1/p")
  check "the script's deny list has entries" "$([ -n "$have" ] && echo yes || echo no)" yes
  check "the script's deny list is the settings file's Bash entries" "$have" "$want"
fi

# an empty scratch_prefixes in the file (tests/unit-config.sh: "allows none"), with the environment variable unset, means nothing is scratch:
# the loop over the empty list never assigned its variable, so the check aborted and the deny read the abort as no match
saved_prefixes=$POCKET_SCRATCH_PREFIXES saved_config=$POCKET_CONFIG
printf 'scratch_prefixes=\n' > "$T/empty-scratch.conf"
unset POCKET_SCRATCH_PREFIXES; export POCKET_CONFIG=$T/empty-scratch.conf
refused "recursive rm outside scratch" "rm -rf /tmp/denylist-empty-scratch"
refused "recursive rm outside scratch" "rm -rf $S"
recheck "recursive rm outside scratch" "rm -rf /tmp/denylist-empty-scratch"
export POCKET_SCRATCH_PREFIXES=$saved_prefixes POCKET_CONFIG=$saved_config

check "refused cases were asked again in upper case" "$([ "$second_asks" -gt 0 ] && echo yes || echo no)" yes
[ "$skipped_scratch" = 0 ] || echo "skipped $skipped_scratch scratch cases: no realpath on this host"
[ "$skipped_timeout" = 0 ] || echo "skipped $skipped_timeout timeout cases: no timeout on this host"
[ "$fail" = 0 ] && echo "all denylist tests passed" || { echo "denylist tests FAILED"; exit 1; }
