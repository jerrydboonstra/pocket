#!/usr/bin/env bash
# docs/where-this-holds.md: its table has the three column headers and the eight rows' labels, in order, one line a cell,
# each cell filled and at most 60 characters; the page ends with a one-line "How we checked" citing each mode's official
# page; the README links it once, as the last line of its "Why it's safe" section.
# Usage: bash tests/unit-where-this-holds.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
fail=0
# sets: fail
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
page=$root/docs/where-this-holds.md
check "the page is there" "$([ -f "$page" ] && echo yes)" yes
check "the local push can expose the link in ps" "$(grep -F 'local push' "$page" | grep -F 'link' | grep -cF 'ps')" 1
check "Keep it tight names the settings file and says to keep its contents" \
  "$(grep -E '^- \*\*Keep it tight:\*\*' "$page" | grep -F \~/.claude/settings.json | grep -cF 'keep everything already in that file')" 1
# the table: its first line, then its rows after the |---| line
check "the column headers" "$(grep -m 1 -E '^\|' "$page" 2>/dev/null)" "| How it's run | What Pocket guards | What it doesn't |"
check "the separator line" "$(grep -E '^\|' "$page" 2>/dev/null | sed -n 2p)" "| --- | --- | --- |"
check "the row labels, in order" "$(grep -E '^\|' "$page" 2>/dev/null | sed '1,2d' | awk -F ' [|] ' '{ sub(/^\| /, "", $1); sub(/: .*/, "", $1); print $1 }' | tr '\n' '|')" \
  "Claude Code, default mode|Claude Code, auto mode|Claude Code, bypass permissions|Codex, read-only|Codex, workspace-write|Codex, full access|A plain script|cron or launchd|"
# short cells: each cell of the eight rows at most 60 characters, so the table reads on a phone
check "every cell is 60 characters or fewer" \
  "$(grep -E '^\|' "$page" 2>/dev/null | sed '1,2d' | python3 -I -c 'import sys
print(sum(len(c.strip()) > 60 for l in sys.stdin for c in l.strip().strip("|").split("|")))')" 0
check "every row has three filled cells and nothing breaks a cell's line" \
  "$(grep -E '^\|' "$page" 2>/dev/null | sed '1,2d' | awk -F '|' 'NF != 5 || $2 ~ /^ *$/ || $3 ~ /^ *$/ || $4 ~ /^ *$/ || /<br/ { bad++ } END { print bad + 0 }')" 0
check "the How we checked list" "$(grep -c -x '## How we checked' "$page" 2>/dev/null)" 1
check "How we checked is one line, with a link" \
  "$(awk '/^## How we checked$/ { on = 1; next } on && NF { n++; if ($0 ~ /\]\(/) l++ } END { print n + 0, l + 0 }' "$page" 2>/dev/null)" "1 1"
# the ssh verb count and list match bin/pocket's SSH_VERBS, so a verb added there must be added here too
check "the page's ssh verbs are bin/pocket's" "$(python3 -I - "$root/bin/pocket" "$page" <<'PYV' 2>&1
import re, sys
code, page = (open(f, encoding="utf-8").read() for f in sys.argv[1:3])
verbs = re.search(r'^SSH_VERBS="([^"]*)"', code, re.M).group(1).split()
words = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen".split()
found = re.findall(r"pocket's (\w+) ssh verbs \(([^)]*)\)", page)
want = (words[len(verbs)], ", ".join("`%s`" % v for v in verbs[:-1]) + " and `%s`" % verbs[-1])
print("ok" if found == [want] else "page says %r, bin/pocket has %r" % (found, want))
PYV
)" ok
# Done when 3: How we checked cites each provider's official page, at the sections the rows lean on
checked=$(awk '/^## How we checked$/ { on = 1; next } on' "$page" 2>/dev/null)
for url in code.claude.com/docs/en/permission-modes#available-modes code.claude.com/docs/en/permission-modes#eliminate-prompts-with-auto-mode \
  code.claude.com/docs/en/permission-modes#skip-all-checks-with-bypasspermissions-mode learn.chatgpt.com/docs/sandboxing#configure-defaults \
  learn.chatgpt.com/docs/agent-approvals-security#common-sandbox-and-approval-combinations; do
  check "How we checked cites $url" "$(grep -c -F "https://$url)" <<<"$checked")" 1
done
# The trust model pins the shipped entry check and names both ssh-session limits.
for phrase in 'root-owned' '--door' 'BASH_ENV' 'POCKET_LIB' 'another ssh login as the same user' 'agents started over ssh'; do
  check "trust model names $phrase" "$([ "$(grep -c -F -- "$phrase" "$page")" -ge 1 ] && echo yes)" yes
done
check "old environment-only door claim is gone" "$(grep -c -F 'today any caller that sets' "$page")" 0
# the page's sections, in order: who it's for, the trust model, one per Claude Code mode, the roadmap, the closing, then the table; one line of lead before the first
check "the page's headings" "$(grep -E '^#' "$page" 2>/dev/null | tr '\n' '|')" "# Where this holds|## Who it's for|## The trust model|## Default mode (Manual)|## Auto mode|## Bypass permissions|## Where it's heading|## Why this already serves auto mode|## Every way it's run|## How we checked|"
check "one line of lead before the first section" "$(awk '/^## / { exit } NR > 1 && NF { n++ } END { print n + 0 }' "$page" 2>/dev/null)" 1
# the README: one link, the last line of "Why it's safe" (the last non-blank line before the next ## heading)
readme=$root/README.md
check "README links the page once" "$(grep -o -F '](docs/where-this-holds.md)' "$readme" | wc -l | tr -d ' ')" 1
check "README's link ends its Why it's safe section" \
  "$(awk '/^## Why it.s safe$/ { on = 1; next } on && /^## / { exit } on && NF { last = $0 } END { print last }' "$readme" | grep -c -F '](docs/where-this-holds.md)')" 1
exit $fail
