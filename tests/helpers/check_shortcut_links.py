"""Reads a Shortcut's plist and fails when an action reads something no earlier action made, or a text field holds a bare
variable. Test-only; run with python3 -I. usage: check_shortcut_links.py <plist>

A bare variable (WFTextTokenAttachment) in a text field reads as empty on the phone: Match Text asked "Which text would
you like to match?". So it is allowed only on the parameters listed here, and anything else fails."""
import plistlib
import sys

BARE = {("runsshscript", "WFInput"), ("setclipboard", "WFInput"), ("setvariable", "WFInput"), ("getitemtype", "WFInput"),
        ("repeat.each", "WFInput"), ("previewdocument", "WFInput"), ("extracttextfromimage", "WFImage"),
        ("detect.images", "WFInput")}
problems, made, named, repeats = [], set(), set(), []


def token(where, t):
    kind = t.get("Type")
    if kind == "ActionOutput" and t.get("OutputUUID") not in made:
        problems.append("%s reads an output no earlier action set" % where)
    elif kind == "Variable" and "VariableName" in t:
        name = t["VariableName"]
        if not (name in named or (repeats and name in ("Repeat Item", "Repeat Index"))):
            problems.append("%s reads the variable %r before it is set" % (where, name))
    elif kind == "Variable":   # the If's own form: {Type: Variable, Variable: <attachment>}
        value(where, t.get("Variable"), True)
    elif kind not in ("ActionOutput", "ExtensionInput"):
        problems.append("%s reads an unknown kind of value %r" % (where, kind))


def value(where, v, bare_ok):
    if isinstance(v, dict):
        kind = v.get("WFSerializationType")
        if kind == "WFTextTokenAttachment":
            if not bare_ok:
                problems.append("%s holds a bare variable" % where)
            token(where, v["Value"])
        elif kind == "WFTextTokenString":
            for t in v["Value"].get("attachmentsByRange", {}).values():
                token(where, t)
        else:
            for x in v.values():
                value(where, x, bare_ok)
    elif isinstance(v, list):
        for x in v:
            value(where, x, bare_ok)


with open(sys.argv[1], "rb") as f:
    actions = plistlib.load(f)["WFWorkflowActions"]
for n, a in enumerate(actions):
    name = a["WFWorkflowActionIdentifier"].replace("is.workflow.actions.", "", 1)
    p = a["WFWorkflowActionParameters"]
    for key, v in p.items():
        where = "action %d %s %r" % (n, name, key)
        if name == "conditional" and key == "WFInput":
            if v.get("Type") != "Variable":
                problems.append("%s is not the If's form" % where)
            token(where, v)
        else:
            value(where, v, (name, key) in BARE)
    if "UUID" in p:
        made.add(p["UUID"])
    if name in ("setvariable", "appendvariable"):
        named.add(p["WFVariableName"])
    if name == "repeat.each":
        repeats.append(1) if p["WFControlFlowMode"] == 0 else repeats.pop()
if problems:
    sys.exit("\n".join(problems))
print("ok")
