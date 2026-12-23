#!/usr/bin/env bash
# unit-contrib-kit.sh: the files a contributor to the published repo finds: how to contribute, how to report a security
# problem, the issue forms, Actions updates, and the public repo's CI. Bash 3.2 compatible.
# Usage: tests/unit-contrib-kit.sh
set -uo pipefail
pass=0 fail=0
ok()  { pass=$((pass + 1)); echo "  ok    $*"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $*"; }
cd "$(dirname "$0")/.." || exit 2
repo=jerrydboonstra/pocket

# has <file> <fixed text> <label>
has() { if grep -qF -e "$2" "$1" 2>/dev/null; then ok "$3"; else bad "$3"; fi; }

kit="CONTRIBUTING.md SECURITY.md .github/ISSUE_TEMPLATE/bug_report.yml .github/ISSUE_TEMPLATE/idea.yml
.github/ISSUE_TEMPLATE/config.yml .github/dependabot.yml .github/workflows/tests.yml
.github/workflows/dco.yml tools/dco-check.sh tests/unit-dco-check.sh"

echo "== each file is there"
for f in $kit; do
  if [ -s "$f" ]; then ok "$f"; else bad "$f is missing or empty"; fi
done

echo "== what they say"
# shellcheck disable=SC2016 # the backticks are the text searched for
has CONTRIBUTING.md '`make test`' "CONTRIBUTING says how to run the tests"
has CONTRIBUTING.md 'Apache License 2.0' "CONTRIBUTING names the license"
has CONTRIBUTING.md '(SECURITY.md)' "CONTRIBUTING sends security reports to SECURITY.md"
has CONTRIBUTING.md '- After addressing review feedback, tap **Re-request review** on the pull request.' "CONTRIBUTING says how to re-request review"
has CONTRIBUTING.md $'- **Pick up an issue:** ones marked `help wanted` are open to anyone. Say so on the issue before you start, unless it\'s already assigned to you.' "CONTRIBUTING says how to pick up an issue"
has CONTRIBUTING.md '- **Want to do it differently?** Say so on the issue first. Once we agree, the issue is updated, so it always shows the current plan. Extra work gets its own issue.' "CONTRIBUTING says how to change the plan"
has CONTRIBUTING.md $'- pocket runs on macOS\'s own bash 3.2 as well as bash 5.' "CONTRIBUTING names both Bash versions"
has CONTRIBUTING.md '- Add a test for each change in behavior, and see it fail before your change. Paste the failing line in the pull request.' "CONTRIBUTING asks for a test that fails before the change"
# shellcheck disable=SC2016 # the backticks are the text searched for
has CONTRIBUTING.md '- **Two pull requests that change the same files:** build the later one on top of the earlier one'"'"'s branch, and say so in its description. Once the earlier one merges, rebase the later one on `main` and tap **Re-request review**.' "CONTRIBUTING says how to stack overlapping pull requests"
# shellcheck disable=SC2016 # the backticks are the text searched for
has CONTRIBUTING.md '- **Before a release:** reviewed pull requests that are ready merge before we start the next release. The release'"'"'s own changes are rebased on them, and we resolve any conflict on our side.' "CONTRIBUTING says ready pull requests merge before a release"
has CONTRIBUTING.md '- **Work in progress:** open it as a draft pull request, and mark it ready for review once the tests pass.' "CONTRIBUTING says when to use a draft pull request"
# shellcheck disable=SC2016 # the backticks are the text searched for
has CONTRIBUTING.md '- **When `main` moves:** rebase on `main` and push with `--force-with-lease`, before or after a review. A push clears an earlier approval, and the new head gets a fresh review.' "CONTRIBUTING says how to update a branch before and after review"
has SECURITY.md 'private vulnerability reporting' "SECURITY names private vulnerability reporting"
has SECURITY.md "$repo" "SECURITY names the public repo"
has .github/ISSUE_TEMPLATE/config.yml 'blank_issues_enabled: false' "blank issues are off"
has .github/ISSUE_TEMPLATE/config.yml "https://github.com/$repo/security/advisories/new" "the contact link goes to the advisories"
eco=$(sed -n 's/^[[:space:]]*-\{0,1\}[[:space:]]*package-ecosystem:[[:space:]]*//p' .github/dependabot.yml 2>/dev/null)
if [ "$eco" = github-actions ]; then ok "dependabot watches Actions only"; else bad "dependabot's ecosystems: $eco"; fi
# Read the group pattern and cooldown only inside the github-actions entry and their own nested keys.
settings=$(awk '
  /^  - package-ecosystem:/ { actions = ($0 ~ /: github-actions[[:space:]]*$/); groups = cooldown = member = patterns = 0 }
  actions && /^    [^[:space:]]/ {
    groups = ($0 ~ /^    groups:[[:space:]]*$/)
    cooldown = ($0 ~ /^    cooldown:[[:space:]]*$/)
    member = patterns = 0
  }
  groups && /^      [^[:space:]]/ { member = ($0 ~ /:[[:space:]]*$/); patterns = 0 }
  member && /^        [^[:space:]]/ { patterns = ($0 ~ /^        patterns:[[:space:]]*$/) }
  patterns && /^          - / {
    value = $0; sub(/^          - /, "", value); sub(/[[:space:]]*$/, "", value)
    if (value == "github/codeql-action/*" || value == "\"github/codeql-action/*\"" || value == "\047github/codeql-action/*\047") grouped = 1
  }
  cooldown && /^      default-days: 7[[:space:]]*$/ { seven = 1 }
  END { if (grouped) print "group"; if (seven) print "cooldown" }
' .github/dependabot.yml)
if grep -qxF group <<< "$settings"; then ok "dependabot groups github/codeql-action/* under github-actions"; else bad "dependabot has no CodeQL group under github-actions"; fi
if grep -qxF cooldown <<< "$settings"; then ok "dependabot Actions cooldown is 7 days"; else bad "dependabot Actions cooldown is not 7 days"; fi

# Init and analyze must always advance together, including the version comments. Keep this check valid for later bumps.
codeql_pin() {
  sed -n -E "s|^[[:space:]]*- uses: github/codeql-action/$1@([0-9a-f]{40})[[:space:]]+# (v[0-9]+\.[0-9]+\.[0-9]+)[[:space:]]*$|\1 \2|p" .github/workflows/codeql.yml
}
init=$(codeql_pin init); analyze=$(codeql_pin analyze)
pin_format='^[0-9a-f]{40} v[0-9]+\.[0-9]+\.[0-9]+$'
if [[ $init =~ $pin_format ]] && [ "$init" = "$analyze" ]; then
  ok "CodeQL init and analyze have the same commit and version comment"
else bad "CodeQL pins differ or are missing: init='$init', analyze='$analyze'"; fi

echo "== the review rules"
n=$(cat REVIEW.md 2>/dev/null | wc -l | tr -d ' ')
if [ -s REVIEW.md ] && [ "$n" -le 40 ]; then ok "REVIEW.md is there, at most 40 lines"; else bad "REVIEW.md is missing or over 40 lines: $n"; fi
if [ -f dev-only.txt ] && grep -qxF -e REVIEW.md dev-only.txt; then bad "REVIEW.md is on dev-only.txt"; else ok "REVIEW.md is in the export"; fi

echo "== the public CI"
w=.github/workflows/tests.yml
has "$w" 'name: CI' "it is named CI"
# the published copy's Makefile keeps the test target
has "$w" "if: github.repository == '$repo'" "its job runs only on the public repo"
has "$w" 'run: make test' "it runs the tests"
has "$w" 'contents: read' "it can only read"
if grep -q 'pull_request:' "$w" 2>/dev/null && ! grep -qE '^[[:space:]]*(push|pull_request_target):' "$w" 2>/dev/null; then
  ok "it runs on pull requests, not on push or pull_request_target"
else bad "its triggers are wrong"; fi

has "$w" '    name: CI' "the check it posts is named CI"

has CONTRIBUTING.md '## Sign off each commit (DCO)' "CONTRIBUTING has the sign-off section"
has CONTRIBUTING.md '(https://developercertificate.org)' "it links the certificate"
# shellcheck disable=SC2016 # the text searched for, unexpanded
has CONTRIBUTING.md '`git commit -s`' "it says how to sign"
# shellcheck disable=SC2016 # the text searched for, unexpanded
has CONTRIBUTING.md '`git rebase --signoff <base>`' "and how to add a missing line"

echo "== the sign-off check"
d=.github/workflows/dco.yml
has "$d" 'name: DCO' "it is named DCO"
has "$d" '    name: DCO sign-off' "the check it posts is named DCO sign-off"
has "$d" "if: github.repository == '$repo'" "its job runs only on the public repo"
has "$d" 'contents: read' "it can only read"
has "$d" 'persist-credentials: false' "it keeps no credential"
has "$d" 'fetch-depth: 0' "it fetches the whole history"
# shellcheck disable=SC2016 # the text searched for, unexpanded
has "$d" 'BASE: ${{ github.event.pull_request.base.sha }}' "the base id comes through env"
# shellcheck disable=SC2016 # the text searched for, unexpanded
has "$d" 'HEAD: ${{ github.event.pull_request.head.sha }}' "the head id comes through env"
# shellcheck disable=SC2016 # the text searched for, unexpanded
has "$d" 'run: bash tools/dco-check.sh "$BASE" "$HEAD"' "it runs the script"
if grep -q 'pull_request:' "$d" 2>/dev/null && ! grep -qE '^[[:space:]]*(push|pull_request_target):' "$d" 2>/dev/null; then
  ok "it runs on pull requests, not on push or pull_request_target"
else bad "its triggers are wrong"; fi

echo "== the kit is published"
# dev-only.txt is in the dev repo alone; in a published copy there is nothing to check
if [ -f dev-only.txt ]; then
  for f in $kit tests/unit-contrib-kit.sh; do
    if grep -qxF -e "$f" dev-only.txt; then bad "$f is on dev-only.txt"; else ok "$f is not on dev-only.txt"; fi
  done
  has dev-only.txt '.github/workflows/check.yml' "the dev CI stays on dev-only.txt"
fi

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
