#!/usr/bin/env bash
# dco-check.sh BASE HEAD: checks that every commit HEAD adds to BASE carries a Signed-off-by line (the Developer
# Certificate of Origin, see CONTRIBUTING.md). Merge commits are skipped: they add no work of their own. The published
# repo's DCO workflow runs it on pull requests. Bash 3.2 compatible.
# Exits 0 when all pass, 1 and names each unsigned commit when not, 2 when it cannot list the commits or there are none,
# 64 on a usage error.
set -Eeuo pipefail
trap '[ "$BASH_SUBSHELL" -gt 0 ] || echo "dco-check: failed at line $LINENO of tools/dco-check.sh" >&2' ERR

usage() { echo "usage: tools/dco-check.sh BASE HEAD" >&2; exit 64; }
[ $# -eq 2 ] || usage
base=$1 head=$2
case $base in ''|-*) usage ;; esac
case $head in ''|-*) usage ;; esac
cannot() { echo "dco-check: cannot list the commits from $base to $head" >&2; exit 2; }

all=$(git rev-list "$base..$head" -- 2>/dev/null) || cannot
[ -n "$all" ] || { echo "dco-check: there are no commits from $base to $head" >&2; exit 2; }
commits=$(git rev-list --no-merges --topo-order --reverse "$base..$head" --) || cannot

signed='^Signed-off-by:[[:space:]]+[^[:space:]].*<[^<>[:space:]]+@[^<>[:space:]]+>[[:space:]]*$'
count=0 missing=''
for c in $commits; do
  count=$((count + 1))
  message=$(git show -s --no-show-signature --format=%B "$c") || cannot
  grep -q -E "$signed" <<< "$message" || missing="$missing  - $c $(git show -s --no-show-signature --format=%s "$c")
"
done
if [ -n "$missing" ]; then
  {
    echo "dco-check: these commits have no Signed-off-by line (git commit -s adds one):"
    printf '%s' "$missing"
    echo "dco-check: before a review, amend the last commit (git commit --amend -s) or run git rebase --signoff <base>, then push with git push --force-with-lease. After a review, leave the commits as they are and start a new branch (CONTRIBUTING.md)."
  } >&2
  exit 1
fi
echo "dco-check: $count commit(s) checked, all signed off"
