#!/usr/bin/env bash
# Tests for README.md and docs/: that a step a reader needs is there, in its section and in order, and the front page's shape.
# Run with: bash tests/unit-readme.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
readme=$here/../README.md
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
phone=$here/../docs/phone.md reference=$here/../docs/reference.md
# section <heading line> [file]: the lines under that heading, up to the next heading (README.md by default)
section() { awk -v h="$1" '$0 == h { f = 1; next } /^#/ { f = 0 } f' "${2:-$readme}"; }
# line_of <text> <section text>: the number of the first line holding it, or nothing
line_of() { grep -n -F -e "$1" <<<"$2" | head -n 1 | cut -d: -f1; }

# The tell command's account environment and the two opt-in examples in the reference.
# shellcheck disable=SC2016 # the backticks are the literal Markdown being searched for
check "tell docs: account home, HOME and PATH" "$(grep -c -F 'in your account'\''s home, with `HOME` set to it and your account'\''s `PATH`' "$reference")" 1
# shellcheck disable=SC2016 # the backticks are the literal Markdown being searched for
check "tell docs: clean environment" "$(grep -c -F 'Pocket passes only `HOME`, `PATH` and the variables below. A tell program that needs another variable, such as `SSH_AUTH_SOCK`, must set it itself.' "$reference")" 1
# shellcheck disable=SC2016 # the backticks are the literal Markdown being searched for
check "tell docs: old reboot environment exception is gone" "$(grep -c -F 'Apart from `HOME`, `PATH` and the variables above' "$reference")" 0
check "tell docs: marked osascript example and linked tell-meow script, both valid bash" "$(python3 -I - "$reference" "$here/../examples/tell-meow" <<'PY'
import re
import subprocess
import sys

text = open(sys.argv[1], encoding="utf-8").read()
verbs = text.split("## Verbs\n", 1)[1].split("\n## ", 1)[0]
marker = "# Example: pocket does not install or run this by default\n"
blocks = re.findall(r"^```bash\n(.*?)^```$", verbs, re.M | re.S)
examples = [block for block in blocks if block.startswith(marker)]
if len(examples) != 1 or not re.search(r"^/usr/bin/osascript ", examples[0], re.M):
    print("expected one marked osascript example")
elif "[tell-meow](../examples/tell-meow)" not in verbs:
    print("missing tell-meow pointer")
elif any(re.search(r'^meow(?: -C "[^"\n]+")? tell ', block, re.M) for block in blocks):
    print("duplicate inline meow tell example")
elif (subprocess.run(["bash", "-n"], input=examples[0], text=True).returncode
      or subprocess.run(["bash", "-n", sys.argv[2]]).returncode):
    print("example syntax failed")
else:
    print("both examples valid")
PY
)" "both examples valid"

# Both tell-meow setup docs name the supported installer option. The osascript marker above is a separate example.
for page in "$reference" "$here/../examples/README.md"; do
  check "tell-meow docs (${page##*/}): name the install option" "$([ "$(grep -c -F -e '--tell-meow' "$page")" -ge 1 ] && echo yes)" yes
  check "tell-meow docs (${page##*/}): no old no-install claim" "$(grep -v -F '# Example: pocket does not install or run this by default' "$page" | grep -c -i -E 'pocket (does not|doesn.t) install')" 0
  check "tell-meow docs (${page##*/}): say how to disable delivery" "$([ "$(grep -i -E 'delete|remove' "$page" | grep -c -F 'tell_command')" -ge 1 ] && echo yes)" yes
done
check "tell-meow docs: SSH agent is absent" "$([ "$(grep -c -F 'SSH_AUTH_SOCK' "$here/../examples/README.md")" -ge 1 ] && echo yes)" yes

# "A Home Screen icon": the control is switched from icon to picture before the image is chosen
icon=$(section '## A Home Screen icon' "$phone")
switch=$(line_of 'switch the control from icon to picture' "$icon")
choose=$(line_of 'Choose Photo' "$icon")
check "icon section: the step that switches from icon to picture" "$([ -n "$switch" ] && echo there)" there
check "icon section: it comes before choosing the image" "$([ -n "$switch" ] && [ -n "$choose" ] && [ "$switch" -lt "$choose" ] && echo before)" before
check "icon section: its steps are numbered 1 to 4" "$(grep -o -E '^[0-9]+\.' <<<"$icon" | tr -d '\n')" "1.2.3.4."

# the first run on the phone: iOS asks to allow the shortcut's output, and Always Allow ends the asking
make=$(section '## 4. The first run' "$phone")
allow=$(grep -F 'Allow Pocket to output 1 text item?' <<<"$make")
check "make section: iOS's output question is named" "$([ -n "$allow" ] && echo there)" there
check "make section: and the answer is Always Allow" "$(grep -c -F 'tap Always Allow' <<<"$allow")" 1

# replacing a shortcut: after the import, earlier copies go too
replace=$(section '## Replacing a shortcut you already have' "$phone")
import=$(line_of 'Import the new one' "$replace")
copies=$(line_of 'earlier copies' "$replace")
check "replace section: delete earlier copies" "$(grep -F 'earlier copies' <<<"$replace" | grep -c -i -w delete)" 1
check "replace section: after the import step" "$([ -n "$copies" ] && [ -n "$import" ] && [ "$copies" -gt "$import" ] && echo after)" after
approve=$(line_of 'Approve one entry' "$replace")
check "replace section: and only after the new one has approved an entry" "$([ -n "$copies" ] && [ -n "$approve" ] && [ "$copies" -gt "$approve" ] && echo after)" after

# queued commands: the run limit is named where they are described, with the variable that sets it
verbs=$(section '## Verbs' "$reference")
limit=$(grep -F 'PHONE_RUN_LIMIT' <<<"$verbs")
check "verbs section: the run limit's variable is named" "$([ -n "$limit" ] && echo there)" there
check "verbs section: and what a stopped run needs" "$(grep -c -F 'from a terminal' <<<"$limit")" 1
# the iPad: its own key, the two ways to get the shortcut there, a harmless test tap, and where notifications go
ipad=$(section '## iPad' "$phone")
for want in 'pocket key add' 'iCloud Sync' 'AirDrop' 'pocket shortcut make' 'pocket ask --item' 'notify_command'; do
  check "iPad section: names $want" "$(grep -q -F -e "$want" <<<"$ipad" && echo there)" there
done
# Check picture sources and picture links, including each candidate in a srcset.
# A badge's link to a page or a license is a text link for this check.
check "pictures: no relative or raw GitHub addresses" "$(python3 -I - "$readme" "$phone" <<'PY'
from html.parser import HTMLParser
import re, sys
from urllib.parse import urlsplit

bad = []
def check(address, link=False):
    url = urlsplit(address.strip())
    if link and not url.path.lower().endswith((".png", ".svg", ".jpg", ".jpeg", ".gif", ".webp", ".avif", ".bmp", ".ico")):
        return
    if url.scheme not in ("http", "https") or not url.hostname or url.hostname == "raw.githubusercontent.com":
        bad.append(address)

class Pictures(HTMLParser):
    def handle_starttag(self, tag, attrs):
        for name, value in attrs:
            value = value or ""
            if (tag, name) == ("img", "src"):
                check(value)
            elif (tag, name) == ("source", "srcset"):
                for candidate in value.split(","):
                    check(candidate.split()[0] if candidate.strip() else "")
            elif (tag, name) == ("a", "href"):
                check(value, link=True)

for page in sys.argv[1:]:
    with open(page, encoding="utf-8") as f:
        text = f.read()
    Pictures().feed(text)
    for address in re.findall(r"\]\(\s*<?([^\s)>]+)", text):
        check(address, link=True)
print(" ".join(bad) if bad else "none")
PY
)" none

pictures=https://jerryboonstra.com/readme
# Each theme link wraps its own image. Ignore the alt text and size for this comparison.
linked_pair() {
  local light="$pictures/pocket/$1-light-v1.png" dark="$pictures/pocket/$1-dark-v1.png"
  local pair="<a href=\"$light#gh-light-mode-only\"><img src=\"$light\"></a><a href=\"$dark#gh-dark-mode-only\"><img src=\"$dark\"></a>"
  sed -E 's/<img src="([^"]+)" [^>]*>/<img src="\1">/g' <<<"$2" | grep -c -x -F "$pair"
}
check "README: the logo links each theme to its own picture" "$(linked_pair logo "$(head -n 1 "$readme")")" 1
check "README: the shortcut links each theme to its own picture" "$(linked_pair shortcut-card "$(section '### What it looks like')")" 1
check "phone: the shortcut links each theme to its own picture" "$(linked_pair shortcut-card "$(cat "$phone")")" 1

# the "What it looks like" grid: one picture per step, in order, Full command's own view among them, none called old
grid=$(section '### What it looks like' | sed -n '/^<table>$/,/^<\/table>$/p')
captures=$(grep -o -E '<img src="[^"]+"' <<<"$grid" | cut -d '"' -f 2)
expected=$(printf '%s\n' "$pictures"/pocket/push-{banner,opened,menu,full,result}-v1.png)
check "grid: the five captures, in step order" "$captures" "$expected"
check "grid: no picture is called an older capture" "$(grep -c -i -E 'older (capture|dialog)' "$readme")" 0
# the grid's columns are equal: the first row's cells set them, so no long caption squashes the other column
check "grid: each cell of the first row takes half the width" "$(grep -c -E '^<td width="50%" valign="middle"><b>[12]\.' "$readme")" 2
# install: the plugin first, in one line, then the pocket command from the stable branch, from the public repo (the owner's 33a)
install=$(section '## Install')
plugin="claude plugin install pocket --marketplace 'jerrydboonstra/pocket#stable'"
get_at=$(grep -n -x -F "$plugin" <<<"$install" | head -1 | cut -d: -f1)
clone_at=$(line_of 'git clone' "$install")
check "install: the plugin comes before the pocket command" "$([ -n "$get_at" ] && [ -n "$clone_at" ] && [ "$get_at" -lt "$clone_at" ] && echo before)" before
check "install: the plugin is one line, quoted" "$(awk '/^```bash$/ { b = 1; n = 0; next } b && /^```$/ { if (f) print n; b = f = 0; next } b { n++; if (/claude plugin/) f = 1 }' <<<"$install")" 1
clone=$(awk '/^```bash$/ { b = 1; t = ""; next } b && /^```$/ { if (t ~ /git clone/) { printf "%s", t; exit } b = 0; next } b { t = t $0 "\n" }' <<<"$install")
check "install: the clone block is three lines" "$(grep -c '' <<<"$clone")" 3
check "install: it clones the stable branch" "$(head -n 1 <<<"$clone")" "git clone -b stable https://github.com/jerrydboonstra/pocket &&"
check "install: it ends in make install" "$(tail -n 1 <<<"$clone")" "make install"
check "install: the plugin is named for a Claude Code agent" "$(grep -c -F 'for your Claude Code agent' <<<"$install")" 1
# shellcheck disable=SC2016 # the backticks are the text searched for
check "install: the in-session form is beside it" "$(grep -c -F 'In a session: `/plugin install pocket --marketplace jerrydboonstra/pocket#stable`.' <<<"$install")" 1
guide=$here/../docs/install.md
check "install: an older Claude Code's two commands are on the install page" "$(grep -c -x -F -e "claude plugin marketplace add 'jerrydboonstra/pocket#stable'" -e 'claude plugin install pocket@pocket' "$guide")" 2
check "install: neither page picks a release tag itself" "$(cat "$readme" "$guide" | grep -c -F 'git ls-remote --tags')" 0
check "install: no placeholder for the marketplace source" "$(grep -c -F '<path to this repo>' "$readme")" 0
# shellcheck disable=SC2016 # the backticks are the text searched for
check "install: the hook's sentence moved to the install page" "$(grep -c -F 'a hook runs `pocket where`' "$here/../docs/install.md")" 1
check "license: its line holds no changelog link" "$(grep -F 'Apache-2.0. See [LICENSE]' "$readme" | grep -c -v -F 'CHANGELOG')" 1
check "license: the page's last line of text, above the tile, is the changelog link" "$(grep -v -E '^ *<|^$' "$readme" | tail -n 1 | grep -c -F '](CHANGELOG.md)')" 1
# the imagegen credit is its tile at the foot, in both themes, beside Cat Herder's (the owner's words on the item)
foot=$(section '## License')
cat_tile=$pictures/pocket/built-with-cat-herder
check "Cat Herder tile: the dark version follows the theme" "$(grep -c -F "srcset=\"$cat_tile-dark-v1.svg\"" <<<"$foot")" 1
check "Cat Herder tile: the light version is the fallback, with its alt text and size" "$(grep -c -F "<img src=\"$cat_tile-light-v1.svg\" alt=\"Built with Cat Herder\" width=\"148\" height=\"48\">" <<<"$foot")" 1
tile=$pictures/imagegen/built-with-imagegen
check "tile: the dark version follows the theme" "$(grep -c -F "srcset=\"$tile-dark-v1.svg\"" <<<"$foot")" 1
check "tile: the light version is the fallback, with its alt text and size" "$(grep -c -F "<img src=\"$tile-light-v1.svg\" alt=\"Logo made with imagegen\" width=\"148\" height=\"48\">" <<<"$foot")" 1
check "tile: it links to imagegen" "$(grep -c -F '<a href="https://github.com/jerrydboonstra/imagegen">' <<<"$foot")" 1
check "tile: it shares a paragraph with the Cat Herder tile" "$(awk '/^<p>$/ { p = 1; c = i = 0 } p && /built-with-cat-herder-light/ { c = 1 } p && /built-with-imagegen-light/ { i = 1 } /^<\/p>$/ { if (p && c && i) n++; p = 0 } END { print n + 0 }' <<<"$foot")" 1
check "tile: it replaces the sentence's credit" "$(grep -c -F 'drawn with imagegen' "$readme")" 0
# the badge row under the title: release, license, CI, CodeQL, in that order, all about the published repo
row=$(grep -m 1 -F '[![' "$readme")
check "badges: the first badge line holds the four in order" "$(grep -o -E '\[!\[[^]]*\]' <<<"$row" | head -n 4 | sed 's/^...//; s/.$//' | tr '\n' ' ')" "release license: Apache-2.0 CI CodeQL "
for link in actions/workflows/tests.yml blob/main/LICENSE releases actions/workflows/codeql.yml; do
  check "badges: one links the published repo's $link" "$(grep -c -F "](https://github.com/jerrydboonstra/pocket/$link)" <<<"$row")" 1
done
check "badges: none names the dev repo" "$(grep -F '[![' "$readme" | grep -c -F 'pocket-dev')" 0
# the neckbeard report: committed with its badge file, made by a named neckbeard release from a tagged Pocket release, and its badge last in the
# row, in the endpoint form that reads the committed badge file, linked to the report
nb_report=$here/../docs/neckbeard-report.md
# shellcheck disable=SC2016 # the backticks are the text searched for
check "neckbeard: the report's header names the Pocket release tag and the neckbeard release that made it" "$(sed -n 3p "$nb_report" 2>/dev/null | grep -c -E '^`[0-9]{4}-[0-9]{2}-[0-9]{2}` · \[jerrydboonstra/pocket\]\(https://github\.com/jerrydboonstra/pocket\)( [0-9]+\.[0-9]+\.[0-9]+)? @ `v[0-9]+\.[0-9]+\.[0-9]+` · made by neckbeard [0-9]+\.[0-9]+\.[0-9]+$')" 1
check "neckbeard: the badge file sits beside the report" "$([ -s "$here/../docs/neckbeard-badge.json" ] && echo there)" there
check "neckbeard: the badge is the last in the row, the endpoint form, linked to the report" "$(grep -o -E '\[!\[[^]]*\]\([^)]*\)\]\([^)]*\)' <<<"$row" | tail -n 1)" '[![neckbeard report](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fjerrydboonstra%2Fpocket%2FHEAD%2Fdocs%2Fneckbeard-badge.json)](docs/neckbeard-report.md)'
# The report rule, in one function that takes a root folder (VERSION, plugin/.claude-plugin/plugin.json, docs/neckbeard-report.md and the files it
# links). The real report and every planted case below go through it. It prints `ok`, or one line: `<what>: <why>`, the what being `report`,
# `version`, `plugin.json`, `tag` or `links`.
nb_rule() {
  python3 -I - "$1" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
def read(path):
    try:
        return (root / path).read_text(encoding="utf-8")
    except OSError:
        return None
def done(msg):
    print(msg)
    sys.exit(0)
report, version, plugin = read("docs/neckbeard-report.md"), read("VERSION"), read("plugin/.claude-plugin/plugin.json")
if report is None:
    done("report: docs/neckbeard-report.md is missing")
src = re.search(r"^- Version: (\S+) \(from plugin\.json\)$", report, re.M)
head = report.split("\n")
tag = re.search(r" @ `v([0-9][0-9.]*)` · made by neckbeard ", head[2] if len(head) > 2 else "")
ver = (version or "").strip()
plug = re.search(r'^ *"version": "([^"]*)"', plugin or "", re.M)
def parts(s):  # numbers, not text: 1.1.10 is after 1.1.9
    return tuple(map(int, s.split("."))) if re.fullmatch(r"\d+\.\d+\.\d+", s or "") else None
s, v = parts(src and src.group(1)), parts(ver)
if v is None:
    done(f"version: VERSION holds {ver!r}, not a version number")
if s is None:
    done(f"version: the report names no usable source version ({src and src.group(1)})")
# a point release keeps the minor release's report: the same major and minor as VERSION, and not newer
if s[:2] != v[:2] or s > v:
    done(f"version: the report's source version {src.group(1)} is not VERSION {ver}'s major and minor, or is newer than it")
if not plug or plug.group(1) != ver:
    done(f"plugin.json: its version {plug and plug.group(1)} is not VERSION {ver}")
# the tag is the source version, or the next one while the report is made ahead of the version bump; it is compared with the source, not VERSION
t = parts(tag and tag.group(1))
if t is None or t != s and t not in ((s[0], s[1], s[2] + 1), (s[0], s[1] + 1, 0), (s[0] + 1, 0, 0)):
    done(f"tag: the report's release tag {tag and tag.group(1)} is neither its source version {src.group(1)} nor the next one")
# every link to the published repo (the bare repo link in the header is not one) is a blob link; when the report is current its lines are
# checked against the tree, and when it is older (lines move) each carries the report's own tag and the plugin folder
urls = re.findall(r"https://github\.com/jerrydboonstra/pocket/[^)\s]*", report)
older = s != v
bad = []
for url in urls:
    m = re.fullmatch(r"https://github\.com/jerrydboonstra/pocket/blob/([^/]+)/([^#]+)(?:#L(\d+))?", url)
    if not m:
        bad.append(url)
    elif older:
        if m.group(1) != "v" + tag.group(1) or not m.group(2).startswith("plugin/"):
            bad.append(url)
    elif not (root / m.group(2)).is_file() or (m.group(3) and int(m.group(3)) > len((root / m.group(2)).read_text(encoding="utf-8").splitlines())):
        bad.append(url)
done(f"links: {len(urls)} links, bad: {' '.join(sorted(set(bad)))}" if bad or not urls else "ok")
PY
}
check "neckbeard: the report follows the version and link rule" "$(nb_rule "$here/..")" ok
# Planted cases: a scratch root holding the report and what it links. Each case sets the variables it changes, and names the first word of the
# line it must print (`ok` for a report that passes). Each bad case has a good twin that differs only in the fault.
nb_dir=$(mktemp -d "${TMPDIR:-/tmp}/pocket-nb.XXXXXX") || exit 1
trap 'rm -rf "$nb_dir"' EXIT
# shellcheck disable=SC2016 # the backticks are the text of the report's header
nb_case() {  # <name> <first word wanted> [variable=value ...]
  local name=$1 want=$2 kv out
  shift 2
  p_ver=1.1.1 p_plug=1.1.1 p_src=1.1.0 p_tag=1.1.0 p_link=AUTO p_link2=''
  for kv in "$@"; do printf -v "${kv%%=*}" '%s' "${kv#*=}"; done
  [ "$p_link" != AUTO ] || p_link="blob/v$p_tag/plugin/skills/pocket/SKILL.md#L3"
  rm -rf "$nb_dir"; mkdir -p "$nb_dir/docs" "$nb_dir/plugin/.claude-plugin" "$nb_dir/plugin/skills/pocket"
  printf '%s\n' "$p_ver" >"$nb_dir/VERSION"
  printf '{\n  "name": "pocket",\n  "version": "%s"\n}\n' "$p_plug" >"$nb_dir/plugin/.claude-plugin/plugin.json"
  printf 'one\ntwo\nthree\nfour\nfive\n' >"$nb_dir/plugin/skills/pocket/SKILL.md"
  {
    printf '# pocket\n\n`2026-12-23` · [jerrydboonstra/pocket](https://github.com/jerrydboonstra/pocket) @ `v%s` · made by neckbeard 2.0.7\n\n' "$p_tag"
    printf -- '- Version: %s (from plugin.json)\n' "$p_src"
    [ -z "$p_link" ] || printf -- '- [a](https://github.com/jerrydboonstra/pocket/%s)\n' "$p_link"
    [ -z "$p_link2" ] || printf -- '- [b](https://github.com/jerrydboonstra/pocket/%s)\n' "$p_link2"
  } >"$nb_dir/docs/neckbeard-report.md"
  out=$(nb_rule "$nb_dir")
  check "neckbeard rule: $name" "${out%%:*}" "$want"
}
nb_case "a point release keeps 1.1.0's report as it is" ok
nb_case "an older report whose linked file has lost lines still passes" ok p_link=blob/v1.1.0/plugin/skills/pocket/SKILL.md#L99
nb_case "an older report whose linked file is gone still passes" ok p_link=blob/v1.1.0/plugin/skills/pocket/GONE.md
nb_case "a report made just before the bump (source 1.1.0, tag 1.1.1, VERSION 1.1.0) passes" ok p_ver=1.1.0 p_plug=1.1.0 p_tag=1.1.1
nb_case "a report whose source is an older minor release fails" version p_ver=1.2.0 p_plug=1.2.0
nb_case "a report from the same minor release, two patches back, passes" ok p_ver=1.1.9 p_plug=1.1.9
nb_case "a report whose source is newer than VERSION fails" version p_ver=1.1.0 p_plug=1.1.0 p_src=1.1.1 p_tag=1.1.1
nb_case "versions compare as numbers: source 1.1.9 under VERSION 1.1.10 passes" ok p_ver=1.1.10 p_plug=1.1.10 p_src=1.1.9 p_tag=1.1.9
nb_case "versions compare as numbers: source 1.1.10 over VERSION 1.1.9 fails" version p_ver=1.1.9 p_plug=1.1.9 p_src=1.1.10 p_tag=1.1.10
nb_case "the tag may be the next patch of the source, as numbers: 1.1.9 then 1.1.10" ok p_ver=1.1.9 p_plug=1.1.9 p_src=1.1.9 p_tag=1.1.10
nb_case "the tag may be the next minor release of the source" ok p_ver=1.1.0 p_plug=1.1.0 p_src=1.1.0 p_tag=1.2.0
nb_case "the tag may be the next major release of the source" ok p_ver=1.1.0 p_plug=1.1.0 p_src=1.1.0 p_tag=2.0.0
nb_case "a tag that is neither the source nor its next fails" tag p_tag=1.1.5
nb_case "a tag older than the source fails" tag p_tag=1.0.9
nb_case "a header with no tag fails with a message, not an empty match" tag p_tag=''
nb_case "plugin.json that differs from VERSION fails" plugin.json p_plug=1.1.0
nb_case "no source version line fails with a message" version p_src=''
nb_case "a source version that is not a number fails with a message" version p_src=1.x
nb_case "an older report's link that names another tag fails" links p_link=blob/v1.0.0/plugin/skills/pocket/SKILL.md#L3
nb_case "an older report's link without the plugin folder fails" links p_link=blob/v1.1.0/skills/pocket/SKILL.md#L3
nb_case "an older report's link that is not a blob link fails" links p_link=tree/v1.1.0/plugin/skills/pocket
nb_case "a bad link beside a good one is not skipped" links p_link2=issues/3
nb_case "an older report with no links fails" links p_link=''
nb_case "a current report (source is VERSION) that links a missing file fails" links p_ver=1.1.0 p_plug=1.1.0 p_link=blob/v1.1.0/plugin/skills/pocket/GONE.md
nb_case "a current report that links a line the file lacks fails" links p_ver=1.1.0 p_plug=1.1.0 p_link=blob/v1.1.0/plugin/skills/pocket/SKILL.md#L99
nb_case "a current report whose links are there passes" ok p_ver=1.1.0 p_plug=1.1.0
nb_case "a current report with no links fails" links p_ver=1.1.0 p_plug=1.1.0 p_link=''
q=$here/../.github/workflows/codeql.yml
check "codeql: its job runs only on the published repo" "$(grep -c -F "if: github.repository == 'jerrydboonstra/pocket'" "$q" 2>/dev/null)" 1
check "codeql: it scans the Actions workflows" "$(grep -E -c '^ *language: .*actions' "$q" 2>/dev/null)" 1

# the front page: under 9,500 characters, its eight parts in order, and CHANGELOG.md linked once, at the bottom
# Count Pocket pictures as local paths, with the theme ending once on the image.
# All other text, including the imagegen addresses, counts as written.
size=$(python3 -I - "$readme" <<'PY'
import re, sys

with open(sys.argv[1], encoding="utf-8") as f:
    text = f.read()
text = re.sub(r'<a href="([^"#]+)(#gh-(?:light|dark)-mode-only)"><img src="\1"([^>]*)></a>',
              r'<img src="\1\2"\3>', text)
text = re.sub(r'(<img\b[^>]*?\s+src="|<source\b[^>]*?\s+srcset=")'
              r'https://jerryboonstra\.com/readme/pocket/([^/"?#]+)-v[0-9]+(\.[a-zA-Z0-9]+)(?=["#])',
              r'\1assets/\2\3', text)
print(len(text))
PY
)
check "front page: under 9,500 characters ($size counted)" "$([ "$size" -lt 9500 ] && echo under)" under
check "front page: its parts in order" "$(grep -E '^##? ' "$readme" | tr '\n' '|')" \
  "# pocket|## See it work|## Built on Shortcuts|## Why it's safe|## Reaching your computer|## Install|## More|## The name|## License|"
# links are counted, not lines: two on one line count two
links_to() { grep -o -F "$1" | wc -l | tr -d ' '; }
check "front page: CHANGELOG.md is linked once" "$(links_to '](CHANGELOG.md)' <"$readme")" 1
check "front page: the CHANGELOG link is in License" "$(section '## License' | links_to '](CHANGELOG.md)')" 1
check "front page: CHANGELOG.md is not linked in the first 10 lines" "$(head -n 10 "$readme" | links_to '](CHANGELOG.md)')" 0
# the safety line: right under the intro, linking the Why it's safe section (the link check below checks the anchor)
intro_end=$(grep -n -F "A script or an agent queues a command with \`pocket ask\`." "$readme" | head -n 1 | cut -d: -f1)
check "front page: the safety line sits right under the intro" "$(sed -n "$((intro_end + 2))p" "$readme")" "**Your phone approves; it can never send a command. [Why it's safe ↓](#why-its-safe)**"
# the card shows what the ask does and why; the command itself is under Full command
check "front page: no line says the shortcut or card shows the command" "$(grep -c -i -E '(shows?|see)( you)? the (full )?command' "$readme")" 0
check "front page: it names Full command as where the command is read" "$(grep -c -F 'Read the command under Full command' "$readme")" 1
check "front page: its limits say to read Full command before Go" "$(grep -c -F -- '- **Read Full command before Go:**' "$readme")" 1
check "front page: the line between them is blank" "$(sed -n "$((intro_end + 1))p" "$readme")" ""
check "front page: the section it links is there" "$(grep -c -x -F "## Why it's safe" "$readme")" 1
check "front page: the intro links to Reaching your computer" "$(sed -n "${intro_end}p" "$readme" | grep -c -F '[away](#reaching-your-computer)')" 1
reaching=$(section '## Reaching your computer')
check "reaching your computer: links Tailscale" "$(grep -c -F '[Tailscale](https://tailscale.com)' <<<"$reaching")" 1
check "reaching your computer: never forward port 22" "$(grep -c -F "Never forward ssh's port 22 on your router." <<<"$reaching")" 1
check "reaching your computer: links the away setup" "$(grep -c -F '](docs/install.md#on-the-go)' <<<"$reaching")" 1
check "reaching your computer: links the Mac settings" "$(grep -c -F '](docs/install.md#set-up-your-mac)' <<<"$reaching")" 1
# who the tap guards against, and who it doesn't: two lines in Why it's safe
safe=$(section "## Why it's safe")
# shellcheck disable=SC2016 # the backticks are the README's own, not a command
check "why it's safe: who the tap guards against" "$(grep -c -F '**Who the tap guards against:** agents limited to exact `pocket ask` and `pocket result` calls. Only your tap runs queued commands.' <<<"$safe")" 1
check "why it's safe: who it doesn't" "$(grep -c -F "**Who it doesn't:** an agent with your shell, another ssh login as the same user, or agents started over ssh (such as \`claude -p\`). Local calls still trust their settings and \`HOME\`." <<<"$safe")" 1

# links: every relative link and image in README.md and docs/*.md names a file that exists, and an anchor its headings make
links=$(python3 -I - "$here/.." <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1]).resolve()
def slugs(path):
    out = set()
    text = re.sub(r"```.*?```", "", path.read_text(encoding="utf-8"), flags=re.S)   # a # in a code block is no heading
    for line in text.splitlines():
        m = re.match(r"#{1,6} (.*)", line)
        if m:
            s = re.sub(r"[^\w\- ]", "", m.group(1).strip().lower()).replace(" ", "-")
            out.add(s)
    return out
bad = []
pages = [root / "README.md"] + sorted((root / "docs").glob("*.md"))
for page in pages:
    text = page.read_text(encoding="utf-8")
    text = re.sub(r"```.*?```", "", text, flags=re.S)
    images = re.findall(r'src="([^"]+)"', text)
    targets = re.findall(r"\]\(([^)\s]+)\)", text) + images
    for t in targets:
        if re.match(r"[a-z]+:", t):
            continue
        path, _, anchor = t.partition("#")
        dest = (page.parent / path).resolve() if path else page
        dest = pathlib.Path(str(dest).split("#gh-")[0])
        if not dest.exists():
            bad.append(f"{page.relative_to(root)}: {t} (no file)")
        elif anchor and not (t in images and anchor.startswith("gh-")) and anchor not in slugs(dest):
            bad.append(f"{page.relative_to(root)}: {t} (no anchor)")
print("\n".join(bad) if bad else "none", end="")
PY
)
check "links: none points at a missing file or anchor" "$links" none
n=0; for f in install reference notifications phone roadmap; do [ -f "$here/../docs/$f.md" ] && n=$((n + 1)); done
check "links: the docs pages are there to check" "$n" 5

# clear text: each place that says what leaves the computer says pushes are not end-to-end encrypted today and links the roadmap
para() { awk -v m="$2" 'BEGIN { RS = "" } index($0, m) { print; exit }' "$1"; }
roadmap='roadmap.md#end-to-end-encryption'
for spot in "README.md|What leaves your computer" "docs/install.md|What leaves your computer" "docs/notifications.md|servers see the text" "docs/notifications.md|It never sends the command text"; do
  file=${spot%%|*}; mark=${spot#*|}; text=$(para "$here/../$file" "$mark")
  check "clear text in $file ($mark): says not end-to-end encrypted today" "$(grep -c -F 'not end-to-end encrypted today' <<<"$text")" 1
  # the README links the Roadmap page's top (no mid-page links from the README); the docs pages link its entry
  want=$roadmap; [ "$file" = README.md ] && want='](docs/roadmap.md)'
  check "clear text in $file ($mark): links the roadmap entry" "$(grep -c -F "$want" <<<"$text")" 1
done
# notifications page: the Pushover settings we recommend, five bold-lead bullets, each saying where it lives
settings=$(section '## Pushover settings we recommend' "$here/../docs/notifications.md")
check "pushover settings: the section is there" "$(grep -c -x -F '## Pushover settings we recommend' "$here/../docs/notifications.md" 2>/dev/null)" 1
check "pushover settings: five bold-lead bullets" "$(grep -c -E '^- \*\*[^*]+:\*\* ' <<<"$settings")" 5
for want in 'Notification dismissal sync' 'Auto-open URLs' 'Quiet hours' 'date and time' 'Critical alerts'; do
  line=$(grep -E '^- \*\*' <<<"$settings" | grep -F -e "$want")
  check "pushover settings: $want has a bullet" "$([ -n "$line" ] && echo there)" there
  check "pushover settings: $want says where it lives" "$(grep -c -E 'Pushover app|pushover\.net/settings' <<<"$line")" 1
done
# shellcheck disable=SC2016 # the backticks are the text searched for
check "pushover settings: quiet hours names the priority argument" "$(grep -F 'Quiet hours' <<<"$settings" | grep -c -E 'third argument.*`1`|`1`.*third argument')" 1
# each list item and each other paragraph on its own: a bullet starts a new one, a blank line ends one
check "pushover settings: no bullet or paragraph over 500 characters" "$(awk '
  function close_one() { if (len > 500) n++; len = 0 }
  /^- / { close_one(); len = length($0); next }
  /^$/ { close_one(); next }
  { len += length($0) + 1 }
  END { close_one(); print n + 0 }' <<<"$settings")" 0
# the Attach page: six parts, each terminal app's bundle id with its source or "unverified", linked from README and Notifications
attach=$here/../docs/attach.md
for h in '## What Attach does' '## Settings' '## Terminal apps' '## The first tap' '## The tap URL' '## Icons'; do
  check "attach page: $h" "$(grep -c -x -F "$h" "$attach" 2>/dev/null)" 1
done
apps=$(section '## Terminal apps' "$attach")
# shellcheck disable=SC2016 # the backticks are the text searched for
check "attach page: four terminal apps, each with a bundle id" "$(grep -c -E '^- \*\*[^*]+:\*\* `[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+`' <<<"$apps")" 4
check "attach page: every bundle id names its source or says unverified" "$(grep -E '^- \*\*' <<<"$apps" | grep -c -v -E 'https://itunes\.apple\.com/lookup\?id=[0-9]+|unverified')" 0
check "attach page: README's docs list links it" "$(grep -c -E '^- \[[^]]+\]\(docs/attach\.md\)' "$here/../README.md")" 1
check "attach page: the notifications page links it" "$([ "$(grep -c -F '](attach.md' "$here/../docs/notifications.md")" -ge 1 ] && echo yes)" yes
check "attach page: no bullet or paragraph over 500 characters" "$(awk '
  function close_one() { if (len > 500) n++; len = 0 }
  /^```/ { close_one(); code = !code; next }
  code { next }
  /^- / { close_one(); len = length($0); next }
  /^$/ { close_one(); next }
  { len += length($0) + 1 }
  END { close_one(); print n + 0 }' "$attach" 2>/dev/null)" 0
check "roadmap: the end-to-end encryption entry" "$(grep -c -x -F '## End-to-end encryption' "$here/../docs/roadmap.md" 2>/dev/null)" 1
# the device's key is added after the shortcut that shows it, and each page says how to see it and move it
for page in README.md docs/install.md docs/phone.md; do
  f=$here/../$page
  steps=$(cat "$f"); [ "$page" = README.md ] && steps=$(section '## Install')   # the front page says what the shortcut does above Install
  make_at=$(line_of 'pocket shortcut make' "$steps")
  key_at=$(line_of 'pocket key add' "$steps")
  key_label='Share Public Key'
  [ "$page" = README.md ] && key_label='Share/Copy Public Key'
  share_at=$(line_of "$key_label" "$steps")
  check "$page: the key is added after the shortcut is made" "$([ -n "$make_at" ] && [ -n "$key_at" ] && [ "$make_at" -lt "$key_at" ] && echo after)" after
  check "$page: where to see the key comes after the shortcut is made" "$([ -n "$make_at" ] && [ -n "$share_at" ] && [ "$make_at" -lt "$share_at" ] && echo after)" after
  check "$page: it says where the device shows its key, once" "$(grep -o -F "$key_label" "$f" | wc -l | tr -d ' ')" 1
  check "$page: it names Copy Public Key" "$(grep -c -F 'Copy Public Key' "$f")" 1
done
check "README.md: the key step sends the key to each computer" "$(section '## Install' | grep -F 'pocket key add' | grep -c -F 'send it to each computer')" 1
check "docs/phone.md: it says how to move the key to the computer" "$(grep -c -F 'pbpaste | ~/.local/bin/pocket key add -' "$phone")" 1

# The choice belongs before the build step, on the computer that makes the shortcut.
for page in docs/install.md docs/phone.md; do
  if [ "$page" = docs/install.md ]; then
    steps=$(section '## Install' "$here/../$page")
    # The prerequisites mention the command earlier. Check the build step itself.
    # shellcheck disable=SC2016 # literal Markdown backticks
    make_at=$(line_of 'Build and sign:** on a Mac, `pocket shortcut make`' "$steps")
  else
    steps=$(section '## 2. Make the shortcut' "$phone")
    make_at=$(line_of 'pocket shortcut make' "$steps")
  fi
  choice=$(line_of 'read_before_go=on' "$steps")
  check "$page: offers Full command first before make" "$([ -n "$choice" ] && [ -n "$make_at" ] && [ "$choice" -lt "$make_at" ] && echo before)" before
  check "$page: describes both first menus" "$(grep -F 'read_before_go=on' <<<"$steps" | grep -F 'Go, Skip, Full command' | grep -cF 'Full command, Skip')" 1
done
# shellcheck disable=SC2016 # literal Markdown backticks
check "upgrade: remake when changing read_before_go" "$(section '## Upgrade' "$here/../docs/install.md" | grep -cF 'or when you change `read_before_go`')" 1
check "phone: remake and import after a change" "$(section '## 2. Make the shortcut' "$phone" | grep -cF 'make and import the shortcut again')" 1
check "phone: the computer cannot tell if the text was read" "$(grep -cF 'The computer cannot tell whether you read the text' "$phone")" 1
check "phone: an older shortcut keeps its menu" "$(grep -cF 'an older shortcut keeps its old menu' "$phone")" 1
check "phone: the card can still mention Go" "$(grep -cF 'the card may still mention Go' "$phone")" 1
# shellcheck disable=SC2016 # literal Markdown backticks
check "phone: a handled ask explains both menus" "$(grep -cF 'With `read_before_go=on`, open Full command to reach Go' "$phone")" 1
check "phone: first run with a preview" "$(section '## 4. The first run' "$phone" | grep -cF 'open Full command first if Go is missing')" 1
check "phone: iPad test with a preview" "$(section '## iPad' "$phone" | grep -cF 'open Full command first if Go is missing')" 1
# shellcheck disable=SC2016 # literal Markdown backticks
check "phone: by hand, only Full command then Skip on the first menu" "$(section '## Building it by hand instead' "$phone" | grep -cF 'put only `Full command` and `Skip` on the first menu')" 1
# shellcheck disable=SC2016 # literal Markdown backticks
check "phone: by hand, Go only after Quick Look" "$(section '## Building it by hand instead' "$phone" | grep -cF 'Put `Go` only in the second menu, after Quick Look')" 1
# shellcheck disable=SC2016 # literal Markdown backticks
check "reference: default off, on and remake" "$(section '## Config' "$reference" | grep -F 'read_before_go' | grep -F 'default `off`' | grep -F '`on`' | grep -cF 'make and import the shortcut again')" 1
check "notifications: auto-open covers both menus" "$(grep -F 'Auto-open URLs' "$here/../docs/notifications.md" | grep -F 'Go, Skip and Full command' | grep -cF 'Full command and Skip')" 1

# Delivery is opt-in. A first install has no sender, and the icon still goes by AirDrop.
install_steps=$(section '## Install' "$here/../docs/install.md")
check "install: send_address before --send" "$(grep -F 'send_address' <<<"$install_steps" | grep -cF -- '--send')" 1
check "install: first link is only printed without notifications" "$(grep -cF 'Without notifications, the link is only printed' <<<"$install_steps")" 1
check "install: AirDrop remains an option" "$(grep -cF 'AirDrop' <<<"$install_steps")" 1
check "upgrade: send or AirDrop" "$(section '## Upgrade' "$here/../docs/install.md" | grep -F 'AirDrop' | grep -cF -- '--send')" 1
check "phone: use a terminal, never Go" "$(grep -F 'terminal' "$phone" | grep -F -- '--send' | grep -cF 'run_limit')" 1
check "phone: link, Files and Add Shortcut" "$(grep -F 'Open the link and tap Add Shortcut.' "$phone" | grep -F 'open it from Files' | grep -cF 'Scroll down to save it.')" 1
check "phone: a local name may resolve to link-local" "$(grep -F '.local' "$phone" | grep -cF 'link-local')" 1
check "phone: iPad delivery choices" "$(grep -F 'AirDrop' <<<"$ipad" | grep -cF -- '--send')" 1
# shellcheck disable=SC2016 # literal Markdown backticks
check "phone: the icon still goes by AirDrop" "$(grep -cF 'AirDrop `Pocket-icon.png`' <<<"$icon")" 1
check "reference: the address has no default" "$(section '## Config' "$reference" | grep -F 'send_address' | grep -cF 'no default')" 1
check "reference: send and reveal are alternatives" "$(grep -F 'shortcut make' <<<"$verbs" | grep -F -- '--send' | grep -cF -- '--reveal')" 1
check "notifications: Attach delivery" "$(grep -cF 'pocket shortcut make attach --send' "$here/../docs/notifications.md")" 1
for page in "$phone" "$here/../docs/notifications.md" "$here/../docs/where-this-holds.md"; do
  for phrase in 'plain HTTP' 'push service sees the link' 'host names and user names' 'attach_command' 'password'; do
    check "${page##*/}: delivery mentions $phrase" "$(grep -qF "$phrase" "$page" && echo yes)" yes
  done
done
for page in "$readme" "$here/../docs/install.md"; do
  check "${page##*/}: temporary server" "$(grep -F -- '--send' "$page" | grep -cF 'server')" 1
  check "${page##*/}: push sees links" "$(grep -F 'What leaves your computer' "$page" | grep -cF 'link')" 1
done
exit $fail
