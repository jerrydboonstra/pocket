#!/usr/bin/env bash
# Tests for `pocket shortcut make`: the Shortcut it writes, its exit codes and the hosts file.
# It never signs for real: a stub `shortcuts` stands in, or PATH holds none.
# Run with: bash tests/unit-shortcut.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
pocket=$here/../bin/pocket
# shellcheck source=tests/helpers/assembled.bash
. "$here/helpers/assembled.bash"
lib=$here/../lib
export APPLE_IF=$here/fixtures/apple-if-macos26.plist
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }
has() { grep -c -F -e "$1" "$T/out"; }

# a PATH with the tools pocket needs and no `shortcuts` (a Mac has a real one in /usr/bin)
mkdir "$T/tools" "$T/ok" "$T/bad"
for c in bash env id find tr mkdir mktemp mkfifo mv rm cat chmod dirname; do ln -s "$(command -v "$c")" "$T/tools/$c"; done
ln -s "$(python3 -c 'import sys; print(sys.executable)')" "$T/tools/python3"
cat > "$T/ok/shortcuts" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$T/sign-args"
while [ \$# -gt 0 ]; do case \$1 in --input) in=\$2; shift ;; --output) out=\$2; shift ;; esac; shift; done
# the real command refuses an input whose name does not end in .shortcut, with this message
case \$in in *.shortcut) ;; *) echo "Error: The file couldn't be opened because it isn't in the correct format." >&2; exit 1 ;; esac
cat "\$in" > "\$out"
EOF
cat > "$T/bad/shortcuts" <<'EOF'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do case $1 in --output) printf half > "$2"; shift ;; esac; shift; done
echo "stub: cannot sign" >&2
exit 7
EOF
chmod 755 "$T/ok/shortcuts" "$T/bad/shortcuts"

H=$T/home; mkdir -p "$H/.config/pocket"
# shellcheck source=tests/helpers/door.bash
. "$here/helpers/door.bash"
door_setup "$H"
# In an exported tree the scratch checkout holds the icon and no other asset (big files there slow every test that snapshots $T)
if [ -d "$T/checkout" ]; then check "scratch checkout assets: the icon only" "$(ls -A "$T/checkout/assets")" "shortcut-icon.png"; fi
HOSTS=$H/.config/pocket/hosts
S="$T/state dir"
OUT=$S/shortcut
PLIST="$OUT/My Herd.plist"
SIGNED="$OUT/My Herd.shortcut"
printf 'state_dir=%s\nshortcut_name=My Herd\n' "$S" > "$T/config"; chmod 600 "$T/config"
hosts() { printf "$@" > "$HOSTS"; chmod 600 "$HOSTS"; }
two_hosts() { hosts '# my hosts\n\nMac mac.example.test alice\r\n  box\tbox.example.test   bob'; }
# make <stub folder or none> [args ...]: runs pocket in a clean environment, prints its exit code
make() { build "$@" >"$T/out" 2>&1; echo $?; }
build() {
  local path=$T/tools; [ "$1" = none ] || path=$T/$1:$T/tools; shift
  [ $# -gt 0 ] || set -- shortcut make
  env -i HOME="$H" PATH="$path" POCKET_LIB="$lib" POCKET_CONFIG="$T/config" "$pocket" "$@"
}

# reads the plist and checks it action by action; arguments: path, then label host user per host
cat > "$T/readplist.py" <<'EOF'
import os, plistlib, sys
MARK = "￼"
APP = os.environ.get("HANDOFF_APP", "com.crystalnix.ServerAuditor")   # the terminal app a handoff opens
READ_FIRST = os.environ.get("READ_BEFORE_GO") == "on"
w = plistlib.load(open(sys.argv[1], "rb"))
hosts = [tuple(sys.argv[i:i + 3]) for i in range(2, len(sys.argv), 3)]
def need(cond, what):
    if not cond:
        sys.exit("plist: " + what)
need(w.get("WFWorkflowHasShortcutInputVariables") is True, "shortcut input is not on")
need(w.get("WFWorkflowInputContentItemClasses") == ["WFStringContentItem"], "the input is not text")
actions = [(a["WFWorkflowActionIdentifier"].replace("is.workflow.actions.", "", 1), a["WFWorkflowActionParameters"]) for a in w["WFWorkflowActions"]]
groups = []
def tree(i, group):
    """the actions from i up to the next part or end of `group`; a menu is ('menu', params, [(title, nodes)])"""
    nodes = []
    while i < len(actions):
        name, p = actions[i]
        if name == "conditional":   # If ... Otherwise ... End If: ('if', params, [then nodes, otherwise nodes])
            if p["WFControlFlowMode"] != 0:
                need(p["GroupingIdentifier"] == group, "an If part is out of place")
                return nodes, i
            g = p["GroupingIdentifier"]; need(g not in groups, "two groups share a GroupingIdentifier"); groups.append(g)
            then, i = tree(i + 1, g)
            need(actions[i][1]["WFControlFlowMode"] == 1, "an If has no Otherwise")
            other, i = tree(i + 1, g)
            need(actions[i][1]["WFControlFlowMode"] == 2 and actions[i][1]["GroupingIdentifier"] == g, "an If has no End If")
            nodes.append(("if", p, [then, other])); i += 1; continue
        if name != "choosefrommenu":
            nodes.append((name, p)); i += 1; continue
        if p["WFControlFlowMode"] != 0:
            need(p["GroupingIdentifier"] == group, "a menu part is out of place")
            return nodes, i
        g = p["GroupingIdentifier"]; need(g not in groups, "two menus share a GroupingIdentifier"); groups.append(g)
        parts, i = [], i + 1
        while actions[i][1]["WFControlFlowMode"] == 1:
            title = actions[i][1]["WFMenuItemTitle"]
            sub, i = tree(i + 1, g)
            parts.append((title, sub))
        need(actions[i][1]["WFControlFlowMode"] == 2, "a menu has no end")
        need(actions[i][1]["GroupingIdentifier"] == g, "a menu ends another menu")
        need([t for t, _ in parts] == p["WFMenuItems"], "menu items %r do not match their parts" % p["WFMenuItems"])
        nodes.append(("menu", p, parts)); i += 1
    return nodes, i
top, end = tree(0, None)
need(end == len(actions), "actions left over")

def text(value):
    """a token string as text, each token shown as <what it refers to>"""
    if isinstance(value, str):
        return value
    need(value["WFSerializationType"] == "WFTextTokenString", "not a token string")
    s, out, last = value["Value"]["string"], "", 0
    for rng, att in sorted(value["Value"]["attachmentsByRange"].items(), key=lambda kv: int(kv[0][1:].split(",")[0])):
        at = int(rng[1:].split(",")[0])
        need(s[at] == MARK and rng == "{%d, 1}" % at, "a token is not on its placeholder")
        out += s[last:at] + ref(att); last = at + 1
    need(MARK not in s[last:], "a placeholder has no token")
    return out + s[last:]
made = {}   # UUID -> what made it
def ref(att):
    if att["Type"] == "ExtensionInput":
        return "<input>"
    need(att["Type"] == "ActionOutput", "unknown token type " + att["Type"])
    need(att["OutputUUID"] in made, "a token refers to an output not made before it")
    return "<%s>" % made[att["OutputUUID"]]
# An If the Shortcuts app exported on macOS 26 (tests/fixtures/apple-if-macos26.plist; its source and licence are there).
APPLE = plistlib.load(open(os.environ["APPLE_IF"], "rb"))["WFWorkflowActionParameters"]
def shape(p):
    """An If's keys and kinds. Ids read <id>, so one must be there; the reference reads <ref> (the app's If reads a named
    variable, pocket's an action's output); the test and its value read <test> and <value>. All else must match."""
    if isinstance(p, dict):
        if "Aggrandizements" in p:   # the reference: its Type is Variable or ActionOutput, and only its coercion is compared
            need(p.get("Type") in ("Variable", "ActionOutput"), "an If reads a %r" % p.get("Type"))
            return {"Aggrandizements": shape(p["Aggrandizements"]), "reference": "<ref>"}
        out = {}
        for k, v in p.items():
            out[k] = {"GroupingIdentifier": "<id>", "UUID": "<id>", "WFCondition": "<test>",
                      "WFConditionalActionString": "<value>"}.get(k) or shape(v)
        return out
    if isinstance(p, list):
        return [shape(v) for v in p]
    return p
def whole(value):
    need(value["WFSerializationType"] == "WFTextTokenAttachment", "not a variable")
    return ref(value["Value"])

def ssh(node, hosttag, user, script, made_name):
    name, p = node
    need(name == "runsshscript", "want an SSH action, got " + name)
    need(text(p["WFSSHHost"]) == "<%s>" % hosttag, "SSH host is %r" % text(p["WFSSHHost"]))
    need(p["WFSSHUser"] == user, "SSH user is %r, want %r" % (p["WFSSHUser"], user))
    need(p["WFSSHPort"] == "22" and p["WFSSHAuthenticationType"] == "SSH Key", "SSH port or authentication")
    need(text(p["WFSSHScript"]) == script, "SSH script is %r, want %r" % (text(p["WFSSHScript"]), script))
    made[p["UUID"]] = made_name
def shows(node, what):
    need(node[0] == "showresult" and text(node[1]["Text"]) == "<%s>" % what, "want Show Result of " + what)
def go_skip(parts, tag, host_tag, user):
    for (title, nodes), script in zip(parts, ("run <input> <Hash %s>" % tag, "skip <input>")):
        need(len(nodes) == 2, "%s holds %d actions" % (title, len(nodes)))
        out = "%s result %s" % (title, host_tag)
        ssh(nodes[0], host_tag, user, script, out)
        shows(nodes[1], out)

def flow(nodes, label, host, user):
    # The first menu uses the two-line card. Only Full command opens Quick Look.
    # Handoffs always offer Copy and open terminal, then Skip.
    need([n[0] for n in nodes] == ["gettext", "runsshscript", "runsshscript", "if"], "%s: the flow is %r" % (label, [n[0] for n in nodes]))
    t = nodes[0][1]
    need(t["WFTextActionText"] == host, "%s: host text is %r" % (label, t["WFTextActionText"]))
    htag = "host " + label; made[t["UUID"]] = htag
    ssh(nodes[1], htag, user, "card <input>", "Card " + label)
    ssh(nodes[2], htag, user, "hash <input>", "Hash " + label)
    need(nodes[1][1].get("CustomOutputName") == "Card" and nodes[2][1].get("CustomOutputName") == "Hash", "Card and Hash are not named")
    _, cond, (then, other) = nodes[3]
    need(cond["WFCondition"] == 4 and cond.get("WFConditionalActionString") == "handoff", "the If does not test the hash for handoff")
    need(cond["WFInput"]["Type"] == "Variable" and whole(cond["WFInput"]["Variable"]) == "<Hash %s>" % label, "the If does not read Hash")
    # the If has the shape of one the Shortcuts app exported (macOS 26), its input read as Text
    need(shape(cond) == shape(APPLE), "the If's shape differs from the app's: %r, want %r" % (shape(cond), shape(APPLE)))
    need(len(then) == 1 and then[0][0] == "menu", "the handoff branch is %r" % [n[0] for n in then])
    _, hmenu, hparts = then[0]
    need(text(hmenu["WFMenuPrompt"]) == "<Card %s>" % label, "the handoff menu is not titled by Card")
    need(hmenu["WFMenuItems"] == ["Copy and open terminal", "Skip"], "handoff menu items %r" % hmenu["WFMenuItems"])
    copy = hparts[0][1]
    need([n[0] for n in copy] == ["runsshscript", "setclipboard", "openapp"], "Copy and open is %r" % [n[0] for n in copy])
    ssh(copy[0], htag, user, "copy <input>", "copy " + label)
    need(whole(copy[1][1]["WFInput"]) == "<copy %s>" % label, "the clipboard gets the wrong thing")
    need(copy[1][1].get("WFLocalOnly") is True, "the clipboard is not local only")
    need(copy[2][1].get("WFSelectedApp") == {"BundleIdentifier": APP}, "the app is %r" % copy[2][1].get("WFSelectedApp"))
    skip = hparts[1][1]
    need(len(skip) == 2, "the handoff's Skip holds %d actions" % len(skip))
    ssh(skip[0], htag, user, "skip <input>", "handoff Skip result " + label)
    shows(skip[1], "handoff Skip result " + label)
    need(len(other) == 1 and other[0][0] == "menu", "the ask branch is %r" % [n[0] for n in other])
    _, menu, parts = other[0]
    need(text(menu["WFMenuPrompt"]) == "<Card %s>" % label, "the menu is not titled by Card")
    expected = ["Full command", "Skip"] if READ_FIRST else ["Go", "Skip", "Full command"]
    need(menu["WFMenuItems"] == expected, "menu items %r" % menu["WFMenuItems"])
    if READ_FIRST:
        full, skip = parts[0][1], parts[1][1]
        need(len(skip) == 2, "first Skip holds %d actions" % len(skip))
        ssh(skip[0], htag, user, "skip <input>", "Skip result " + htag)
        shows(skip[1], "Skip result " + htag)
    else:
        go_skip(parts[:2], label, htag, user)
        full = parts[2][1]
    need([n[0] for n in full] == ["runsshscript", "previewdocument", "menu"], "Full command is %r" % [n[0] for n in full])
    ssh(full[0], htag, user, "full <input>", "full view " + label)
    need(whole(full[1][1]["WFInput"]) == "<full view %s>" % label, "Quick Look shows the wrong thing")
    _, menu2, parts2 = full[2]
    need(text(menu2["WFMenuPrompt"]) == "<Card %s>" % label, "the second menu is not titled by Card")
    need(menu2["WFMenuItems"] == ["Go", "Skip"], "second menu items %r" % menu2["WFMenuItems"])
    go_skip(parts2, label, htag, user)
    runs = sum(p["WFSSHScript"]["Value"]["string"].startswith("run ") for name, p in actions
               if name == "runsshscript" and p["WFSSHHost"] == nodes[1][1]["WFSSHHost"])
    need(runs == (1 if READ_FIRST else 2), "%s: %d run scripts" % (label, runs))

need(not any(name == "getdevicedetails" for name, _ in actions), "the shortcut checks the device")
need(sum(name == "conditional" for name, _ in actions) == 3 * len(hosts), "an If other than one handoff test per host")
for name, p in actions:   # every If, wherever it sits, reads its input as Text and has a value, as the app's does
    if name == "conditional" and p["WFControlFlowMode"] == 0:
        need(p["WFInput"]["Variable"]["Value"].get("Aggrandizements") == APPLE["WFInput"]["Variable"]["Value"]["Aggrandizements"],
             "an If that does not read its input as Text")
        need(p.get("WFConditionalActionString"), "an If with no value")
        need("WFConditions" not in p, "an If with a WFConditions template, which the app's single If has not")
if len(hosts) == 1:
    flow(top, *hosts[0])
else:
    need(len(top) == 1 and top[0][0] == "menu", "no host menu")
    need(top[0][1]["WFMenuItems"] == [h[0] for h in hosts], "host menu %r" % top[0][1]["WFMenuItems"])
    for (title, nodes), host in zip(top[0][2], hosts):
        flow(nodes, *host)
# no action shows the hash: every reference to a hash action is inside a run script
def refs(v):
    if isinstance(v, dict):
        if v.get("Type") == "ActionOutput" and made.get(v["OutputUUID"], "").startswith("Hash "):
            yield v
        for x in v.values():
            yield from refs(x)
    elif isinstance(v, list):
        for x in v:
            yield from refs(x)
for name, p in actions:
    for key, value in p.items():
        if list(refs(value)):
            need((name == "runsshscript" and key == "WFSSHScript" and value["Value"]["string"].startswith("run "))
                 or (name == "conditional" and key == "WFInput"), "%s %s uses the hash" % (name, key))
print("ok")
EOF
readplist() { python3 -I "$T/readplist.py" "$@" 2>&1; }
ICON=$OUT/Pocket-icon.png
# the tile's colour and glyph, as the plist holds them
tile() { python3 -I -c 'import plistlib, sys; i = plistlib.load(open(sys.argv[1], "rb"))["WFWorkflowIcon"]; print(i["WFWorkflowIconStartColor"], i["WFWorkflowIconGlyphNumber"])' "$1" 2>&1; }
# the Home Screen icon: a PNG of at least 180 by 180 with no transparency (colour type 2, RGB, and no tRNS chunk)
opaque_png() { python3 -I -c '
import struct, sys
d = open(sys.argv[1], "rb").read()
assert d[:8] == bytes([137, 80, 78, 71, 13, 10, 26, 10]), "not a PNG"
w, h, depth, colour = struct.unpack(">IIBB", d[16:26])
chunks, i = [], 8
while i < len(d):
    n, t = struct.unpack(">I4s", d[i:i + 8]); chunks.append(t); i += 12 + n
print("ok" if w >= 180 and h >= 180 and colour == 2 and b"tRNS" not in chunks and chunks[-1] == b"IEND" else "%dx%d colour type %d" % (w, h, colour))
' "$1" 2>&1 | tail -n 1; }

# 1: two hosts, signing succeeds
two_hosts
mkdir -p "$OUT"; echo old > "$SIGNED"
check "two hosts: exit 0" "$(make ok)" 0
check "two hosts: the Shortcut" "$(readplist "$PLIST" Mac mac.example.test alice box box.example.test bob)" ok
check "the plist is binary" "$(head -c 8 "$PLIST" 2>/dev/null)" bplist00
args=(); while IFS= read -r a; do args+=("$a"); done < "$T/sign-args"
check "signed with people-who-know-me" "${args[0]:-} ${args[1]:-} ${args[2]:-} ${args[3]:-} ${args[5]:-}" "sign --mode people-who-know-me --input --output"
check "signing output is private until published" "$([[ ${args[6]:-} == "$OUT"/new.*/"My Herd.shortcut" ]] && echo yes)" yes
check "input and output share the private work folder" "${args[4]%/*}" "${args[6]%/*}"
check "signs from a .shortcut name other than the output" "$([[ ${args[4]:-} == *.shortcut && ${args[4]} != "$SIGNED" ]] && echo yes)" yes
check "the old .shortcut is replaced" "$(cmp -s "$PLIST" "$SIGNED" && echo yes)" yes
check "prints the folder" "$([ "$(has "$OUT")" -ge 1 ] && echo yes)" yes
check "prints the next step" "$(has "AirDrop $SIGNED to your iPhone or iPad, then follow docs/phone.md")" 1
check "the tile is dark blue with a check in a circle" "$(tile "$PLIST")" "946986751 59690"
check "the Home Screen icon is beside the plist, opaque" "$(opaque_png "$ICON")" ok
check "the icon is the repo's own, byte for byte" "$(cmp -s "$here/../assets/shortcut-icon.png" "$ICON" && echo same)" same
check "the printed lines name the icon" "$(has "$ICON")" 1
check "nothing else is left in the folder" "$(ls -A "$OUT" | tr '\n' '|')" "My Herd.plist|My Herd.shortcut|Pocket-icon.png|"

# 1a: handoff_app from the config is the app a handoff's Copy opens, not the default
printf 'state_dir=%s\nshortcut_name=My Herd\nhandoff_app=com.example.Term\n' "$S" > "$T/config"
check "handoff_app set: exit 0" "$(make ok)" 0
check "handoff_app set: Copy opens that app" "$(HANDOFF_APP=com.example.Term readplist "$PLIST" Mac mac.example.test alice box box.example.test bob)" ok
printf 'state_dir=%s\nshortcut_name=My Herd\n' "$S" > "$T/config"

# 1c: the folder alone as a file URL, after the AirDrop lines; --reveal shows the signed file on macOS only. `uname` and
# `open` are stubs, so no real Finder opens
mkdir "$T/mac" "$T/linux" "$T/badopen"
for d in mac linux badopen; do
  os=Darwin; [ $d != linux ] || os=Linux; code=0; [ $d != badopen ] || code=1
  printf '#!/bin/sh\necho %s\n' "$os" > "$T/$d/uname"
  printf '#!/bin/sh\n{ echo call; printf "%%s\\n" "$@"; } >> "%s"\nexit %s\n' "$T/open-log" "$code" > "$T/$d/open"
  chmod 755 "$T/$d/uname" "$T/$d/open"
done
reveal() {  # <stub folder> [args ...]: shortcut make with that uname and open, signing as in ok
  local d=$1; shift; rm -f "$T/open-log"
  env -i HOME="$H" PATH="$T/$d:$T/ok:$T/tools" POCKET_LIB="$lib" POCKET_CONFIG="$T/config" "$pocket" shortcut make "$@" >"$T/out" 2>&1; echo $?
}
opened() { [ ! -f "$T/open-log" ] || tr '\n' '|' < "$T/open-log"; }
URL_LINE="open in Finder: file://$T/state%20dir/shortcut/"
check "without --reveal: exit 0" "$(reveal mac)" 0
check "the folder as a file URL, percent-encoded" "$(grep -c -x -F "$URL_LINE" "$T/out")" 1
check "it is the last line, after the AirDrop lines" "$(tail -n 1 "$T/out")" "$URL_LINE"
check "the wrote line stays" "$(grep -c -x -F "wrote $OUT" "$T/out")" 1
check "without --reveal nothing is opened" "$(opened)" ""
check "--reveal on macOS: exit 0" "$(reveal mac --reveal)" 0
check "--reveal opens once, with -R and the signed file" "$(opened)" "call|-R|$SIGNED|"
check "--reveal still prints the URL line" "$(grep -c -x -F "$URL_LINE" "$T/out")" 1
check "--reveal off macOS: exit 0" "$(reveal linux --reveal)" 0
check "off macOS one line says so" "$(grep -c -x -F 'pocket: shortcut make: --reveal works on macOS only' "$T/out")" 1
check "off macOS nothing is opened" "$(opened)" ""
check "an open that fails: exit 1" "$(reveal badopen --reveal)" 1
check "and says what it could not show" "$(has "could not show $SIGNED in Finder")" 1
rm -f "$T/open-log"
env -i HOME="$H" PATH="$T/mac:$T/tools" POCKET_LIB="$lib" POCKET_CONFIG="$T/config" "$pocket" shortcut make --reveal >"$T/out" 2>&1
check "--reveal with no signing: exit 3, nothing opened" "$?:$(opened)" "3:"
# other unsafe characters, and a state_dir that is relative: the URL is still the whole path
printf 'state_dir=%s\nshortcut_name=My Herd\n' "$T/a#b%c?d" > "$T/config"
check "unsafe characters: exit 0" "$(reveal mac)" 0
check "unsafe characters are encoded" "$(tail -n 1 "$T/out")" "open in Finder: file://$T/a%23b%25c%3Fd/shortcut/"
printf 'state_dir=rel\nshortcut_name=My Herd\n' > "$T/config"
real=$(cd "$T" && pwd -P)
check "a relative state_dir: exit 0" "$(cd "$T" && reveal mac)" 0
check "a relative state_dir: the URL is absolute" "$(tail -n 1 "$T/out")" "open in Finder: file://$real/rel/shortcut/"
printf 'state_dir=%s\nshortcut_name=My Herd\n' "$S" > "$T/config"

# 1b: one host, no host menu
hosts 'solo solo.example.test carol\n'
check "one host: exit 0" "$(make ok)" 0
check "one host: no host menu" "$(readplist "$PLIST" solo solo.example.test carol)" ok

# 1d: the setting applies to every host, and only to the approval shortcut.
mkdir "$T/writefail"
printf '#!/bin/sh\nexit 1\n' > "$T/writefail/python3"; chmod +x "$T/writefail/python3"
off_line='First menu: Go, Skip, Full command. Set read_before_go=on and remake the shortcut to show Full command first.'
on_line='First menu: Full command, Skip. Set read_before_go=off and remake the shortcut to show Go first.'
for mode in off on; do
  printf 'state_dir=%s\nshortcut_name=My Herd\nread_before_go=%s\nhandoff_app=com.example.Term\n' "$S" "$mode" > "$T/config"
  line=$off_line; [ "$mode" = on ] && line=$on_line
  for count in one several; do
    if [ "$count" = one ]; then
      hosts 'solo solo.example.test carol\n'
      triples=(solo solo.example.test carol)
    else
      two_hosts
      triples=(Mac mac.example.test alice box box.example.test bob)
    fi
    build ok >"$T/stdout" 2>"$T/stderr"; rc=$?
    check "$mode, $count host case: signed" "$rc" 0
    check "$mode, $count host case: both menus and handoff" \
      "$(READ_BEFORE_GO=$mode HANDOFF_APP=com.example.Term readplist "$PLIST" "${triples[@]}")" ok
    check "$mode, $count host case: menu once on stdout" "$(grep -cF 'First menu:' "$T/stdout")" 1
    check "$mode, $count host case: menu between wrote and AirDrop" "$(head -3 "$T/stdout")" \
      "$(printf 'wrote %s\n%s\nAirDrop %s to your iPhone or iPad, then follow docs/phone.md' "$OUT" "$line" "$SIGNED")"
    check "$mode, $count host case: Finder last" "$(tail -1 "$T/stdout")" "$URL_LINE"
    check "$mode, $count host case: no menu on stderr" "$(grep -cF 'First menu:' "$T/stderr")" 0
  done
  build none >"$T/stdout" 2>"$T/stderr"; rc=$?
  check "$mode: unsigned exits 3" "$rc" 3
  check "$mode: unsigned plist has the same menus" \
    "$(READ_BEFORE_GO=$mode HANDOFF_APP=com.example.Term readplist "$PLIST" "${triples[@]}")" ok
  check "$mode: unsigned menu once on stdout" "$(cat "$T/stdout")" "$line"
  check "$mode: unsigned message follows the menu" "$(cat "$T/stderr")" \
    "pocket: shortcut make: signing needs a Mac (there is no shortcuts command here). The unsigned file is $PLIST"
  check "$mode: unsigned with streams combined exits 3" "$(make none)" 3
  check "$mode: unsigned output order" "$(cat "$T/out")" \
    "$(printf '%s\npocket: shortcut make: signing needs a Mac (there is no shortcuts command here). The unsigned file is %s' "$line" "$PLIST")"
  check "$mode: signing failure exits 1" "$(make bad)" 1
  check "$mode: signing failure prints no menu" "$(has 'First menu:')" 0
  check "$mode: cannot write the plist exits 1" "$(make writefail)" 1
  check "$mode: cannot write the plist prints no menu" "$(has 'First menu:')" 0
  check "$mode: plist failure says why" "$(has 'could not write')" 1
  for signer in ok none; do
    expected=0; [ "$signer" = none ] && expected=3
    check "$mode: Attach with $signer exits $expected" "$(make "$signer" shortcut make attach)" "$expected"
    check "$mode: Attach with $signer prints no menu" "$(has 'First menu:')" 0
    cp "$OUT/Attach.plist" "$T/attach-$mode-$signer"
  done
done
check "Attach: same actions with either setting, signed or unsigned" "$(python3 -I - "$T"/attach-* <<'PY'
import plistlib, re, sys

def actions(path):
    with open(path, "rb") as f:
        raw = repr(plistlib.load(f)["WFWorkflowActions"])
    ids = {}
    return re.sub(r"[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}",
                  lambda m: ids.setdefault(m.group(), "id%d" % len(ids)), raw)

first = actions(sys.argv[1])
print("same" if all(actions(path) == first for path in sys.argv[2:]) else "different")
PY
)" same
printf 'state_dir=%s\nshortcut_name=My Herd\nread_before_go=bad\n' "$S" > "$T/config"
check "Attach: invalid read_before_go stops it" "$(make ok shortcut make attach)" 2
check "Attach: bad config names the key" "$(has read_before_go)" 1
printf 'state_dir=%s\nshortcut_name=My Herd\n' "$S" > "$T/config"

# 2: no `shortcuts` command, and a sign that fails
two_hosts
rm -rf "$S"; mkdir -p "$OUT"; echo old > "$SIGNED"
check "no shortcuts command: exit 3" "$(make none)" 3
check "no shortcuts command: says signing needs a Mac" "$(has 'signing needs a Mac')" 1
check "no shortcuts command: the plist is there, no old .shortcut" "$(ls -A "$OUT" | tr '\n' '|')" "My Herd.plist|Pocket-icon.png|"
check "no shortcuts command: the icon is written before signing" "$(opaque_png "$ICON")" ok
check "no shortcuts command: the plist is whole" "$(readplist "$PLIST" Mac mac.example.test alice box box.example.test bob)" ok
rm -rf "$S"; mkdir -p "$OUT"; echo old > "$SIGNED"
check "a failed sign: exit 1" "$(make bad)" 1
check "a failed sign: the plist is kept and no .shortcut is left" "$(ls -A "$OUT" | tr '\n' '|')" "My Herd.plist|Pocket-icon.png|"
check "a failed sign: the plist is whole" "$(readplist "$PLIST" Mac mac.example.test alice box box.example.test bob)" ok

# 2b: an install without the icon (a lib with no assets beside it): no old .shortcut survives, and it says what to do
rm -rf "$S"; mkdir -p "$OUT" "$T/noicon"; echo old > "$SIGNED"; cp -R "$lib" "$T/noicon/lib"; mkdir -p "$T/noicon/bin"; cp "$(assembled_pocket "$pocket")" "$T/noicon/bin/pocket"   # pocket loads the lib beside it
env -i HOME="$H" PATH="$T/ok:$T/tools" POCKET_CONFIG="$T/config" "$T/noicon/bin/pocket" shortcut make >"$T/out" 2>&1
check "no installed icon: exit 1" "$?" 1
check "no installed icon: the old .shortcut is gone" "$([ -e "$SIGNED" ] && echo there)" ""
check "no installed icon: says to run install.sh" "$(has 'run ./install.sh again')" 1
check "no installed icon: no menu line" "$(has 'First menu:')" 0

# 3: a hosts file that is refused writes nothing
rm -rf "$S"
refused() { # name, text in the reason
  check "$1: exit 2" "$(make ok)" 2
  check "$1: says why" "$(has "$2")" 1
  check "$1: writes nothing" "$([ -e "$S" ] && echo wrote)" ""
}
rm -f "$HOSTS"; refused "a missing hosts file" "hosts is missing"
hosts ''; refused "an empty hosts file" "names no host"
hosts '# only a comment\n\n'; refused "a hosts file of comments" "names no host"
hosts 'Mac mac.example.test alice\nbox box.example.test\n'; refused "two fields" "line 2"
hosts '# c\nMac mac.example.test alice extra\n'; refused "four fields" "line 2"
hosts 'Mac mac.example.test alice\n\nMac other.example.test bob\n'; refused "a repeated label" "line 3"
two_hosts; chmod 620 "$HOSTS"; refused "a hosts file others may write" "writable by group or others"
two_hosts
printf 'run_limit=abc\n' >> "$T/config"; refused "a bad config" "bad config"
printf 'state_dir=%s\nshortcut_name=My Herd\n' "$S" > "$T/config"

# 4: only the local verb, and only `make`
SSH_LIST='verbs: on off state show card full hash text run skip copy lob'
env -i HOME="$H" PATH="$T/ok:$T/tools" POCKET_LIB="$lib" POCKET_CONFIG="$T/config" POCKET_TEST_PROCESS_TABLE="$POCKET_TEST_PROCESS_TABLE" SSH_ORIGINAL_COMMAND="shortcut make" "$pocket" --door >"$T/out" 2>&1
check "over ssh, shortcut make exits 2" "$?" 2
check "over ssh, shortcut make gets the ten verbs" "$(grep -c -x -F "$SSH_LIST" "$T/out")" 1
env -i HOME="$H" PATH="$T/ok:$T/tools" POCKET_LIB="$lib" POCKET_CONFIG="$T/config" "$pocket" >"$T/out" 2>&1
check "locally with no args, exit 2" "$?" 2
check "locally with no args, shortcut is listed" "$(grep -c -x -F 'verbs: on off state ask withdraw show result log key shortcut where push lob version' "$T/out")" 1
check "shortcut alone is refused" "$(make ok shortcut)" 2
check "shortcut with another word is refused" "$(make ok shortcut send)" 2
check "shortcut make takes no other argument" "$(make ok shortcut make now)" 2
check "nothing after --reveal" "$(make ok shortcut make --reveal now)" 2
check "--reveal needs make" "$(make ok shortcut --reveal)" 2
check "one word holding both is refused" "$(make ok shortcut 'make --reveal')" 2
check "the refusal names both flags" "$(has 'shortcut takes: make [attach|lob] [--reveal|--send]')" 1
for args in 'make --send --reveal' 'make --reveal --send' 'make attach --send --reveal' 'make --send --send' 'send'; do
  read -ra words <<< "$args"
  check "shortcut $args is refused" "$(make ok shortcut "${words[@]}")" 2
  check "shortcut $args names --send" "$(has '--send')" 1
done
check "without an address --send refuses before writing" "$(make ok shortcut make --send)" 2
check "missing address names send_address" "$(has send_address)" 1
check "missing address is not an unknown key" "$(has 'unknown key')" 0
check "none of those wrote anything" "$([ -e "$S" ] && echo wrote)" ""
printf 'send_address=0.0.0.0\n' >> "$T/config"
check "a bad address does not stop a plain build" "$(make ok)" 0
check "plain build prints no link" "$(has 'http://')" 0
check "plain build knows the key" "$(has 'unknown key')" 0
printf 'state_dir=%s\nshortcut_name=My Herd\nsend_address=127.0.0.1\n' "$S" > "$T/config"
check "--send without a signer exits 3" "$(make none shortcut make --send)" 3
check "unsigned shortcut is never served" "$(has 'http://')" 0
check "--send with a failing signer exits 1" "$(make bad shortcut make --send)" 1
check "failed signing never serves a link" "$(has 'http://')" 0
printf 'state_dir=%s\nshortcut_name=My Herd\n' "$S" > "$T/config"

# Attach needs no hosts file and keeps the approval Shortcut separate.
two_hosts
check "attach: build approval first" "$(make ok)" 0
before=$(cksum < "$SIGNED")
rm -f "$HOSTS"
check "attach: exit 0 without hosts" "$(make ok shortcut make attach)" 0
check "attach: approval file unchanged" "$(cksum < "$SIGNED")" "$before"
check "attach: defaults, the input filtered before the join, then clipboard and app" "$(python3 -I - "$OUT/Attach.plist" <<'PYTEST'
import plistlib, sys
w = plistlib.load(open(sys.argv[1], "rb"))
a = w["WFWorkflowActions"]
assert [x["WFWorkflowActionIdentifier"] for x in a] == ["is.workflow.actions." + n for n in ("text.replace", "gettext", "setclipboard", "openapp")]
assert w["WFWorkflowInputContentItemClasses"] == ["WFStringContentItem"]
assert w["WFWorkflowHasShortcutInputVariables"] is True
f, p, c, app = [x["WFWorkflowActionParameters"] for x in a]
# the filter acts on the Shortcut Input alone: it keeps [A-Za-z0-9._:-] and drops the rest
assert f["WFInput"] == {"WFSerializationType": "WFTextTokenString", "Value": {"string": "￼", "attachmentsByRange": {"{0, 1}": {"Type": "ExtensionInput"}}}}
assert f["WFReplaceTextFind"] == "[^A-Za-z0-9._:-]" and f["WFReplaceTextReplace"] == ""
assert f["WFReplaceTextRegularExpression"] is True
# the command text is unchanged; the filtered name, not the raw input, is joined to it
assert p["WFTextActionText"]["Value"]["string"] == "tmux attach -t ￼"
assert p["WFTextActionText"]["Value"]["attachmentsByRange"] == {"{15, 1}": {"Type": "ActionOutput", "OutputUUID": f["UUID"], "OutputName": "Updated Text"}}
assert "ExtensionInput" not in repr(p)
assert c["WFInput"]["Value"]["OutputUUID"] == p["UUID"]
assert c["WFInput"]["WFSerializationType"] == "WFTextTokenAttachment"
assert c["WFLocalOnly"] is True
assert app["WFSelectedApp"] == {"BundleIdentifier": "com.apple.Terminal"}
# its own tile: a laptop on dark grey, unlike the check on dark blue of the approval tile
assert w["WFWorkflowIcon"] == {"WFWorkflowIconStartColor": 255, "WFWorkflowIconGlyphNumber": 59436}, w["WFWorkflowIcon"]
print("ok")
PYTEST
)" ok
check "attach: signed from plist" "$(cmp -s "$OUT/Attach.plist" "$OUT/Attach.shortcut" && echo yes)" yes
check "attach: import link encodes spaces" "$(has "import on this Mac: file://$T/state%20dir/shortcut/Attach.shortcut")" 1
printf 'attach_command=connect 🐈 --session\nattach_app=org.example.Terminal\n' >> "$T/config"
check "attach: configured exit 0" "$(make ok shortcut make attach)" 0
check "attach: configured command and app, UTF-16 input offset" "$(python3 -I - "$OUT/Attach.plist" <<'PYTEST'
import plistlib, sys
f, p, c, app = [a["WFWorkflowActionParameters"] for a in plistlib.load(open(sys.argv[1], "rb"))["WFWorkflowActions"]]
v = p["WFTextActionText"]["Value"]
assert v["string"] == "connect 🐈 --session ￼"
assert list(v["attachmentsByRange"]) == ["{21, 1}"] and v["attachmentsByRange"]["{21, 1}"]["OutputUUID"] == f["UUID"]
assert app["WFSelectedApp"]["BundleIdentifier"] == "org.example.Terminal"
print("ok")
PYTEST
)" ok
check "attach: failed signing exits 1" "$(make bad shortcut make attach)" 1
check "attach: failed signing removes old signed file" "$([ ! -e "$OUT/Attach.shortcut" ] && echo yes)" yes
check "attach: missing signer exits 3" "$(make none shortcut make attach)" 3
check "attach: unsigned plist kept" "$([ -s "$OUT/Attach.plist" ] && echo yes)" yes
check "attach: --reveal accepted" "$(reveal mac attach --reveal)" 0
check "attach: nothing after --reveal" "$(make ok shortcut make attach --reveal extra)" 2
printf 'state_dir=%s\nshortcut_name=Attach\n' "$S" > "$T/config"
check "attach: approval name collision is refused" "$(make ok shortcut make attach)" 2
check "attach: name collision explains the fix" "$(has 'choose another shortcut_name first')" 1
for n in attach ATTACH aTtAcH; do
  printf 'state_dir=%s\nshortcut_name=%s\n' "$S" "$n" > "$T/config"
  check "attach: shortcut_name=$n collides too (APFS ignores case)" "$(make ok shortcut make attach)" 2
done
two_hosts
printf 'state_dir=%s\nshortcut_name=attach\n' "$S" > "$T/config"
check "approval: shortcut_name=attach is refused, beside Attach" "$(make ok)" 2
check "approval: the refusal names the clash" "$(has 'Attach')" 1

# ---- Lob: share text or a picture to a computer; `lob txt` over ssh, the receipts onto this device's clipboard ----
cat > "$T/readlob.py" <<'PY'
"""Prints a Lob plist's actions in order, one a line, with <@-n> for the output of the action n lines up and <$Name> for
a variable; compares it with the shortcut pocket should write. usage: readlob.py <plist> <label> <host> <user> [...]"""
import plistlib, sys
w = plistlib.load(open(sys.argv[1], "rb"))
hosts = [tuple(sys.argv[i:i + 3]) for i in range(2, len(sys.argv), 3)]
made = {}
def tok(t, n):
    name = "@%d" % (made[t["OutputUUID"]] - n) if t["Type"] == "ActionOutput" else "$" + t.get("VariableName", "Input")
    return name + ("!text" if t.get("Aggrandizements") else "")
def show(v, n):
    if isinstance(v, dict):
        kind = v.get("WFSerializationType")
        if kind == "WFTextTokenAttachment":
            return "<%s>" % tok(v["Value"], n)
        if kind == "WFTextTokenString":
            string, ranges = v["Value"]["string"], v["Value"].get("attachmentsByRange", {})
            for _, t in sorted(ranges.items(), key=lambda kv: int(kv[0][1:].split(",")[0])):
                string = string.replace("￼", "{%s}" % tok(t, n), 1)
            return '"%s"' % string.replace("\n", "\\n")
        if v.get("Type") == "Variable":
            return "{%s}" % show(v["Variable"], n)
    return repr(v)
# every If, menu and repeat closes itself: a start has an id of its own, and its middle and end parts nest under it
open_groups, seen = [], set()
for n, a in enumerate(w["WFWorkflowActions"]):
    p = a["WFWorkflowActionParameters"]
    g = p.get("GroupingIdentifier")
    if g is None:
        continue
    mine = (g, a["WFWorkflowActionIdentifier"])
    if p["WFControlFlowMode"] == 0:
        if g in seen:
            sys.exit("action %d: two groups share a GroupingIdentifier" % n)
        seen.add(g)
        open_groups.append(mine)
    elif not open_groups or open_groups[-1] != mine:
        sys.exit("action %d: a part is out of its group" % n)
    elif p["WFControlFlowMode"] == 2:
        open_groups.pop()
if open_groups:
    sys.exit("%d groups have no end" % len(open_groups))
got = []
for n, a in enumerate(w["WFWorkflowActions"]):
    name = a["WFWorkflowActionIdentifier"].replace("is.workflow.actions.", "", 1)
    p = a["WFWorkflowActionParameters"]
    got.append(" ".join([name] + ["%s=%s" % (k, show(v, n)) for k, v in sorted(p.items())
                                  if k not in ("UUID", "GroupingIdentifier", "CustomOutputName")]))
    if "UUID" in p:
        made[p["UUID"]] = n

def branch(label, host, user):
    def branch_if(test, *rest):
        return "conditional %s WFControlFlowMode=0 WFInput={%s}" % (test, rest[0])
    return [
        "gettext WFTextActionText=''",
        "setvariable WFInput=<@-1> WFVariableName='Receipts'",
        "gettext WFTextActionText='no'",
        "setvariable WFInput=<@-1> WFVariableName='Got receipt'",
        "repeat.each WFControlFlowMode=0 WFInput=<$Input>",
        "gettext WFTextActionText=''",
        "setvariable WFInput=<@-1> WFVariableName='Item Text'",
        "getitemtype WFInput=<$Repeat Item>",
        branch_if("WFCondition=4 WFConditionalActionString='Text'", "<@-1!>"),
        'gettext WFTextActionText="{$Repeat Item}"',
        "setvariable WFInput=<@-1> WFVariableName='Item Text'",
        "conditional WFControlFlowMode=1",
        branch_if("WFCondition=4 WFConditionalActionString='Rich Text'", "<@-5!>"),
        'gettext WFTextActionText="{$Repeat Item}"',
        "setvariable WFInput=<@-1> WFVariableName='Item Text'",
        "conditional WFControlFlowMode=1",
        branch_if("WFCondition=4 WFConditionalActionString='URL'", "<@-9!>"),
        'gettext WFTextActionText="{$Repeat Item}"',
        "setvariable WFInput=<@-1> WFVariableName='Item Text'",
        "conditional WFControlFlowMode=1",
        "detect.images WFInput=<$Repeat Item>",
        branch_if("WFCondition=100", "<@-1>"),
        "extracttextfromimage WFImage=<$Repeat Item>",
        "setvariable WFInput=<@-1> WFVariableName='Item Text'",
        "conditional WFControlFlowMode=1",
        'gettext WFTextActionText="{$Repeat Item}"',
        "setvariable WFInput=<@-1> WFVariableName='Item Text'",
        "conditional WFControlFlowMode=2",
        "conditional WFControlFlowMode=2",
        "conditional WFControlFlowMode=2",
        "conditional WFControlFlowMode=2",
        "text.match WFMatchTextPattern=%r text=\"{$Item Text}\"" % r"\S",
        branch_if("WFCondition=100", "<@-1>"),
        "runsshscript WFInput=<$Item Text> WFSSHAuthenticationType='SSH Key' WFSSHHost=\"%s\" WFSSHPort='22' "
        "WFSSHScript=\"lob txt\" WFSSHUser='%s'" % (host, user),
        "text.match WFMatchTextCaseSensitive=True WFMatchTextPattern='^lob [0-9a-f]{8}$' text=\"{@-1}\"",
        branch_if("WFCondition=100", "<@-1>"),
        "gettext WFTextActionText='yes'",
        "setvariable WFInput=<@-1> WFVariableName='Got receipt'",
        'gettext WFTextActionText="{$Receipts}{@-4}\\n"',
        "setvariable WFInput=<@-1> WFVariableName='Receipts'",
        "setclipboard WFInput=<$Receipts> WFLocalOnly=True",
        "conditional WFControlFlowMode=1",
        "showresult Text='No receipt came back from %s.'" % label,
        "conditional WFControlFlowMode=2",
        "conditional WFControlFlowMode=1",
        "showresult Text='No words found in what you shared.'",
        "conditional WFControlFlowMode=2",
        "repeat.each WFControlFlowMode=2",
        branch_if("WFCondition=4 WFConditionalActionString='yes'", "<$Got receipt!>"),
        'showresult Text="{$Receipts}"',
        "conditional WFControlFlowMode=1",
        "conditional WFControlFlowMode=2",
    ]
want = []
if len(hosts) == 1:
    want = branch(*hosts[0])
else:
    want.append("choosefrommenu WFControlFlowMode=0 WFMenuItems=%r WFMenuPrompt='Which computer?'" % [h[0] for h in hosts])
    for label, host, user in hosts:
        want.append("choosefrommenu WFControlFlowMode=1 WFMenuItemTitle=%r" % label)
        want += branch(label, host, user)
    want.append("choosefrommenu WFControlFlowMode=2")
want = [x.replace("<@-1!>", "<@-1!text>").replace("<@-5!>", "<@-5!text>").replace("<$Got receipt!>", "<$Got receipt!text>").replace("<@-9!>", "<@-9!text>") for x in want]
for i, (g, x) in enumerate(zip(got, want)):
    if g != x:
        sys.exit("line %d\n got  %s\n want %s" % (i, g, x))
if len(got) != len(want):
    sys.exit("%d actions, want %d" % (len(got), len(want)))
for key, value in (("WFWorkflowInputContentItemClasses", ["WFStringContentItem", "WFImageContentItem"]),
                   ("WFWorkflowTypes", ["ActionExtension"]), ("WFWorkflowHasShortcutInputVariables", True),
                   ("WFWorkflowNoInputBehavior", {"Name": "WFWorkflowNoInputBehaviorGetClipboard", "Parameters": {}})):
    if w.get(key) != value:
        sys.exit("%s is %r" % (key, w.get(key)))
print("ok")
PY
readlob() { python3 "$T/readlob.py" "$@" 2>&1; }
links() { python3 -I "$here/helpers/check_shortcut_links.py" "$1" 2>&1; }
LOB_PLIST=$OUT/Lob.plist
printf 'state_dir=%s\nshortcut_name=My Herd\n' "$S" > "$T/config"
hosts 'Mac mac.example.test alice\n'
rm -rf "$S"
check "lob: exit 0" "$(make ok shortcut make lob)" 0
check "lob: the signed file" "$([ -f "$OUT/Lob.shortcut" ] && echo yes)" yes
check "lob: prints no menu line" "$(has 'First menu:')" 0
check "lob, one host: the actions in order" "$(readlob "$LOB_PLIST" Mac mac.example.test alice)" ok
check "lob: every read is set, every text field wrapped" "$(links "$LOB_PLIST")" ok
# the pattern the built shortcut carries, run on replies: only the computer's receipt line, alone, gets to the clipboard
receipts() {
  python3 -I -c '
import plistlib, re, sys
def walk(x):
    if isinstance(x, dict):
        if "WFMatchTextPattern" in x:
            yield x["WFMatchTextPattern"]
        x = list(x.values())
    if isinstance(x, list):
        for y in x:
            yield from walk(y)
with open(sys.argv[1], "rb") as f:
    pattern = next(p for p in walk(plistlib.load(f)) if p.startswith("^lob"))
replies = ["lob 1a2b3c4d", "lob 1a2b3c4d\n", "lob 1a2b3c4", "lob 1a2b3c4d5", "lob 1A2B3C4D", "lob: no free name for the text: try again",
           "error lob 1a2b3c4d", "lob 1a2b3c4d and more"]
print(" ".join("y" if re.search(pattern, r) else "n" for r in replies))
' "$1"
}
check "lob: the pattern takes a receipt and nothing else" "$(receipts "$LOB_PLIST")" "y y n n n n n n"
# The actions, walked for made-up items: what reaches the computer, the screen and the clipboard. It shows the plist's order
# and data flow, not what iOS does. Where iOS is unknown it assumes the worst: an empty text counts as a value, a step
# that gives nothing leaves its variable as it was, and an item holding a picture turns into text as its file name.
# An item is TYPE|PICTURE|TEXT: PICTURE is 0 or 1; TEXT is the item as text, or for a picture the words read from it.
cat > "$T/lobrun.py" <<'PY'
import os, plistlib, re, sys
acts = plistlib.load(open(sys.argv[1], "rb"))["WFWorkflowActions"]
items = [dict(zip(("type", "picture", "text"), s.split("|", 2))) for s in sys.argv[2:]]
names, outs, sent, shown, clip = {}, {}, [], [], []
def get(t):
    if t["Type"] == "ActionOutput": return outs.get(t["OutputUUID"])
    if t["Type"] == "ExtensionInput": return items
    return names.get(t["VariableName"])
def as_text(v):
    if isinstance(v, dict): return "IMG_0001.png" if v["picture"] == "1" else v["text"]
    if isinstance(v, list): return "\n".join(as_text(x) for x in v)
    return "" if v is None else v
def val(v):
    if isinstance(v, str): return v
    if v.get("WFSerializationType") == "WFTextTokenAttachment": return get(v["Value"])
    s, r = v["Value"]["string"], v["Value"].get("attachmentsByRange", {})
    for _, t in sorted(r.items(), key=lambda kv: int(kv[0][1:].split(",")[0])):
        s = s.replace("\ufffc", as_text(get(t)), 1)
    return s
def parts(i, end):
    g = acts[i]["WFWorkflowActionParameters"]["GroupingIdentifier"]
    return [j for j in range(i + 1, end)
            if acts[j]["WFWorkflowActionParameters"].get("GroupingIdentifier") == g]
def run(i, end):
    while i < end:
        a = acts[i]
        name = a["WFWorkflowActionIdentifier"].replace("is.workflow.actions.", "", 1)
        p = a["WFWorkflowActionParameters"]
        if name in ("conditional", "repeat.each", "choosefrommenu"):
            mids = parts(i, end)
            last = mids[-1]
            if name == "repeat.each":
                for item in val(p["WFInput"]):
                    names["Repeat Item"] = item
                    run(i + 1, last)
            elif name == "choosefrommenu":
                n = int(os.environ.get("LOBRUN_HOST", "0"))   # which computer is picked
                run(mids[n] + 1, mids[n + 1])
            else:
                v = get(p["WFInput"]["Variable"]["Value"])
                if p["WFCondition"] == 4: yes = as_text(v) == p["WFConditionalActionString"]
                elif p["WFCondition"] == 100: yes = v is not None and v != []
                else: sys.exit("unknown condition %r" % p["WFCondition"])
                run(i + 1, mids[0]) if yes else run(mids[0] + 1, last)
            i = last + 1
            continue
        u = p.get("UUID")
        if name == "gettext": outs[u] = as_text(val(p["WFTextActionText"]))
        elif name == "setvariable":
            v = val(p["WFInput"])
            if v is not None: names[p["WFVariableName"]] = v
        elif name == "getitemtype": outs[u] = val(p["WFInput"])["type"]
        elif name == "detect.images":
            v = val(p["WFInput"]); outs[u] = [v] if v["picture"] == "1" else []
        elif name == "extracttextfromimage":
            v = val(p["WFImage"]); outs[u] = v["text"] if v["picture"] == "1" and v["text"] else None
        elif name == "text.match": outs[u] = re.findall(p["WFMatchTextPattern"], val(p["text"]))
        elif name == "runsshscript":
            sent.append(as_text(val(p["WFInput"]))); outs[u] = os.environ.get("LOBRUN_REPLY") or "lob %08d\n" % len(sent)
        elif name == "setclipboard": clip.append(as_text(val(p["WFInput"])))
        elif name == "showresult": shown.append(as_text(val(p["Text"])))
        else: sys.exit("unknown action " + name)
        i += 1
run(0, len(acts))
print("sent=%r shown=%r clip=%r" % (sent, shown, clip[-1] if clip else None))
PY
lobrun() { python3 -I "$T/lobrun.py" "$LOB_PLIST" "$@" 2>&1; }
NONE='No words found in what you shared.'
# what one text that reached the computer leaves behind
one() { printf '%s\n' "sent=['$1'] shown=['lob 00000001\\n'] clip='lob 00000001\\n'"; }
check "lob run: a Text item is sent" "$(lobrun 'Text|0|two words')" "$(one 'two words')"
check "lob run: a Rich Text item is sent" "$(lobrun 'Rich Text|0|bold words')" "$(one 'bold words')"
check "lob run: a URL item is sent as text" "$(lobrun 'URL|0|https://example.test/a')" "$(one 'https://example.test/a')"
check "lob run: an unknown type with no picture is sent as text" "$(lobrun 'Web page|0|words from a page')" "$(one 'words from a page')"
check "lob run: a picture gives its words only" "$(lobrun 'Image|1|words on screen')" "$(one 'words on screen')"
check "lob run: an unknown type holding a picture gives its words only" "$(lobrun 'Web page|1|words in it')" "$(one 'words in it')"
check "lob run: a picture with no words is not sent" "$(lobrun 'Image|1|')" "sent=[] shown=['$NONE'] clip=None"
check "lob run: only spaces is not sent" "$(lobrun 'Text|0|   ')" "sent=[] shown=['$NONE'] clip=None"
check "lob run: the loop goes on after no words" "$(lobrun 'Image|1|' 'Text|0|after')" \
  "sent=['after'] shown=['$NONE', 'lob 00000001\\n'] clip='lob 00000001\\n'"
check "lob run: nothing is left over from the item before" "$(lobrun 'Text|0|before' 'Image|1|')" \
  "sent=['before'] shown=['$NONE', 'lob 00000001\\n'] clip='lob 00000001\\n'"
check "lob run: a reply that is no receipt stays off the clipboard" "$(LOBRUN_REPLY='lob: no free name' lobrun 'Text|0|two words')" \
  "sent=['two words'] shown=['No receipt came back from Mac.'] clip=None"
two_hosts
check "lob, two hosts: exit 0" "$(make ok shortcut make lob)" 0
check "lob, two hosts: one computer menu, before the loop" "$(readlob "$LOB_PLIST" Mac mac.example.test alice box box.example.test bob)" ok
check "lob run, two hosts: the second computer's branch sends and keeps the receipt" "$(LOBRUN_HOST=1 lobrun 'Text|0|two words')" "$(one 'two words')"
check "lob run, two hosts: its refusal names that computer" "$(LOBRUN_HOST=1 LOBRUN_REPLY='lob: no' lobrun 'Text|0|x')" \
  "sent=['x'] shown=['No receipt came back from box.'] clip=None"
check "lob: unsigned exits 3" "$(make none shortcut make lob)" 3
check "lob: unsigned prints no menu line" "$(has 'First menu:')" 0
check "lob: unsigned names the file" "$(has 'Lob.plist')" 1
check "lob: --reveal is taken" "$(make ok shortcut make lob --reveal)" 0
check "lob: nothing after --reveal" "$(make ok shortcut make lob --reveal extra)" 2
rm -rf "$S"; rm -f "$HOSTS"
check "lob: no hosts file is refused" "$(make ok shortcut make lob)" 2
check "lob: nothing written without hosts" "$([ -e "$OUT/Lob.plist" ] && echo yes || echo no)" no
two_hosts
for n in lob LOB Attach; do
  printf 'state_dir=%s\nshortcut_name=%s\n' "$S" "$n" > "$T/config"
  for kind in "" attach lob; do
    rm -rf "$S"
    check "shortcut_name=$n: make $kind is refused" "$(make ok shortcut make $kind)" 2
    check "shortcut_name=$n: make $kind names the key" "$(has 'shortcut_name')" 1
    check "shortcut_name=$n: make $kind writes nothing" "$([ -e "$S/shortcut" ] && echo yes || echo no)" no
  done
done
exit $fail
