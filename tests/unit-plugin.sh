#!/usr/bin/env bash
# Tests for the optional Claude Code plugin in plugin/: its hook adapter against a fake pocket, and the shape of its files.
# Run with: bash tests/unit-plugin.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
plugin=$root/plugin
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
hook=$plugin/hooks/where.sh
[ -x "$hook" ] || { echo "FAIL plugin/hooks/where.sh is not there or not executable"; exit 1; }

# 1: the hook, with only bash and a fake pocket on PATH
mkdir -p "$T/fake" "$T/none"
ln -s "$(command -v bash)" "$T/fake/bash"; ln -s "$(command -v bash)" "$T/none/bash"
fake() { printf '#!/usr/bin/env bash\n[ "$*" = where ] || { echo "called with: $*"; exit 9; }\necho "%s"\necho noise >&2\nexit %s\n' "$1" "${2:-0}" > "$T/fake/pocket"; chmod +x "$T/fake/pocket"; }
run_hook() {  # PATH folder; sets out, err, rc
  out=$(printf '{"prompt":"x"}' | env -i PATH="$1" "$hook" 2>"$T/err"); rc=$?; err=$(cat "$T/err")
}
fake "phone idle 15 min"
run_hook "$T/fake"
check "phone: the hint line" "$out" "Device hint (pocket): the user is likely on their phone (idle 15 min). They may not have read your last reply."
check "phone: exit 0, stderr empty" "$rc:$err" "0:"
for line in "here input 3s ago" "unknown no idle reading" "phonebook x" ""; do
  fake "$line"; run_hook "$T/fake"
  check "'$line': nothing, exit 0, stderr empty" "$rc:$out:$err" "0::"
done
fake "" 2; run_hook "$T/fake"
check "a pocket that fails: nothing, exit 0" "$rc:$out:$err" "0::"
run_hook "$T/none"
check "no pocket on PATH: nothing, exit 0, stderr empty" "$rc:$out:$err" "0::"

# 2: the files
check "the plugin has no bin/" "$([ -e "$plugin/bin" ] && echo there || echo none)" none
skill=$plugin/skills/pocket/SKILL.md
front=$(awk 'NR == 1 && $0 == "---" { on = 1; next } on && $0 == "---" { exit } on' "$skill")
check "SKILL.md's frontmatter holds name and description only" "$(sed 's/:.*//' <<<"$front" | tr '\n' ' ')" "name description "
check "the skill is named pocket" "$(grep -x -c 'name: pocket' <<<"$front")" 1
desc=$(sed -n 's/^description: //p' <<<"$front")
check "the description is there and under 1,536 characters" "$([ "${#desc}" -gt 0 ] && [ "${#desc}" -lt 1536 ] && echo yes)" yes
check "the description is plain text a YAML reader takes" "$(grep -c -E '^description: [^\[{>|&*!%@`"'"'"']' <<<"$front"):$(grep -c ': ' <<<"$desc")" "1:0"
# Waiting for a result: Claude Code's Bash tool gives a call 2 minutes, so the skill teaches a loop of short waits, one
# call each. Every --wait it shows has a number pocket takes, at most 100, so a call ends well inside 2 minutes (a wait
# can run up to ~6 s past its number). No code block loops, since a shell loop is one call that runs past 2 minutes.
check "SKILL.md shows the wait: pocket result <id> --wait 100" "$(grep -c -F -- 'pocket result <id> --wait 100' "$skill")" 1
check "every --wait in SKILL.md has a number of 100 or less" \
  "$(grep -o -E -- '--wait( [^[:space:]`]+)?' "$skill" | awk '{ n++ } $2 !~ /^[1-9][0-9]*$/ || $2 + 0 > 100 { bad++ } END { print (n > 0 ? "some" : "none"), bad + 0 }')" "some 0"
check "no code block in SKILL.md loops" \
  "$(awk '/^[[:space:]]*```/ { on = !on; next } on && /(^|[;&|({]|then|do|else)[[:space:]]*(while|until|for)[[:space:]]/ { n++ } END { print n + 0 }' "$skill")" 0
check "SKILL.md: exit 124 with pending or running waits again" \
  "$(grep -E -- '^- \*\*124\*\*, status `pending` or `running`' "$skill" | grep -c -F 'Run the same command again.')" 1
check "SKILL.md: a refusal (2), a call with no status line, the 4 hours, the run limit, a stop and a plain read" \
  "$(for p in '**2** with no status line' 'no status line: the call did not finish' 'expires after 4 hours' 'ends by its run limit' 'stop and tell the user' 'exits 0 whatever the status'; do grep -c -F -- "$p" "$skill"; done | tr '\n' ' ')" "1 1 1 1 1 1 "
check "SKILL.md: --when-done does not replace the wait, said in both sections" \
  "$(for p in 'Do this even if you gave `--when-done`' 'these messages reach you, also wait'; do grep -c -F -- "$p" "$skill"; done | tr '\n' ' ')" "1 1 "

heading=$(sed -n 's/^## \([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' "$root/CHANGELOG.md" | head -1)
json() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2], {"d": d}))' "$@" 2>&1; }
manifest=$plugin/.claude-plugin/plugin.json
check "CHANGELOG has a version heading" "$([ -n "$heading" ] && echo yes)" yes
check "plugin.json's name" "$(json "$manifest" 'd["name"]')" pocket
check "plugin.json's public author name" "$(json "$manifest" 'd["author"]["name"]')" "Jerry D. Boonstra"
check "plugin.json's version is the CHANGELOG's top heading's" "$(json "$manifest" 'd["version"]')" "$heading"
check "plugin.json's license is the repo's" "$(json "$manifest" 'd["license"]'):$(head -3 "$root/LICENSE" | grep -c 'Apache License')" "Apache-2.0:1"
market=$root/.claude-plugin/marketplace.json
check "marketplace.json's name" "$(json "$market" 'd["name"]')" pocket
check "marketplace.json's public owner name" "$(json "$market" 'd["owner"]["name"]')" "Jerry D. Boonstra"
check "marketplace.json lists one plugin, pocket, from ./plugin" "$(json "$market" '[(p["name"], p["source"]) for p in d["plugins"]]')" "[('pocket', './plugin')]"
check "the one hook is where.sh on UserPromptSubmit, 5 s" \
  "$(json "$plugin/hooks/hooks.json" '[(e, h["type"], h["command"], h["timeout"]) for e, gs in d["hooks"].items() for g in gs for h in g["hooks"]]')" \
  "[('UserPromptSubmit', 'command', '\"\${CLAUDE_PLUGIN_ROOT}\"/hooks/where.sh', 5)]"

if command -v claude >/dev/null 2>&1; then
  out=$(claude plugin validate "$plugin" 2>&1); rc=$?
  check "claude plugin validate plugin" "$rc" 0
  [ "$rc" = 0 ] || echo "$out"
else
  echo "skip claude plugin validate: no claude on PATH"
fi
exit $fail
