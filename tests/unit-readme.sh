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
# every source link in the report opens a file this repo has, at a line that file has (the report links the published repo by its release tag)
check "neckbeard: every source link in the report names a file and line this repo has" "$(python3 -I - "$here/.." "$nb_report" <<'PY'
import pathlib, re, sys
root, report = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
links = re.findall(r"\(https://github\.com/jerrydboonstra/pocket/blob/[^/)]+/([^)#]+)(?:#L(\d+))?\)", report.read_text(encoding="utf-8")) if report.exists() else []
bad = [f"{path}:{line}" for path, line in links if not (root / path).is_file() or (line and int(line) > len((root / path).read_text(encoding="utf-8").splitlines()))]
print(f"{len(links)} links, missing: {' '.join(sorted(set(bad)))}" if bad or not links else "all there")
PY
)" "all there"
# the report's source version is the one VERSION and plugin.json carry; its header's release tag is that version, or the next one while the
# report is made ahead of the version bump (the release's freeze regenerates it after the bump, and then the two agree)
nb_src=$(sed -n 's/^- Version: \([0-9][0-9.]*\) (from plugin\.json)$/\1/p' "$nb_report" 2>/dev/null)
# shellcheck disable=SC2016 # the backticks are the text searched for
nb_tag=$(sed -n '3s/.* @ `v\([0-9][0-9.]*\)` · made by neckbeard .*/\1/p' "$nb_report" 2>/dev/null)
nb_ver=$(tr -d '[:space:]' <"$here/../VERSION")
nb_plugin=$(sed -n 's/^ *"version": "\([^"]*\)".*/\1/p' "$here/../plugin/.claude-plugin/plugin.json")
check "neckbeard: the report's source version equals VERSION and plugin.json" "$nb_src $nb_src" "$nb_ver $nb_plugin"
if [ "$nb_tag" = "$nb_ver" ]; then
  check "neckbeard: the report's release tag is VERSION" "$nb_tag" "$nb_ver"
else
  check "neckbeard: the report's release tag v$nb_tag is ahead of VERSION $nb_ver, as expected only before the version bump" "$(python3 -I -c 'import sys; t, v = (tuple(map(int, a.split("."))) for a in sys.argv[1:]); print("next" if t in ((v[0], v[1], v[2] + 1), (v[0], v[1] + 1, 0), (v[0] + 1, 0, 0)) else "not next")' "$nb_tag" "$nb_ver" 2>/dev/null)" next
fi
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
  share_at=$(line_of 'Share Public Key' "$steps")
  check "$page: the key is added after the shortcut is made" "$([ -n "$make_at" ] && [ -n "$key_at" ] && [ "$make_at" -lt "$key_at" ] && echo after)" after
  check "$page: where to see the key comes after the shortcut is made" "$([ -n "$make_at" ] && [ -n "$share_at" ] && [ "$make_at" -lt "$share_at" ] && echo after)" after
  check "$page: it says where the device shows its key, once" "$(grep -o -F 'Share Public Key' "$f" | wc -l | tr -d ' ')" 1
done
check "README.md: the key step sends the key to each computer" "$(section '## Install' | grep -F 'pocket key add' | grep -c -F 'send it to each computer')" 1
check "docs/phone.md: it says how to move the key to the computer" "$(grep -c -F 'pbpaste | ~/.local/bin/pocket key add -' "$phone")" 1
exit $fail
