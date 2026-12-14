"""Writes pocket's approval or Attach Shortcut, unsigned, as a binary plist. `pocket shortcut make` runs it with python3 -I.

usage: shortcut.py --attach <out.plist> <command> <app-bundle-id>
       shortcut.py <out.plist> [--handoff-app <app-bundle-id>] <label> <host> <user> [<label> <host> <user> ...]

The Shortcut takes the entry id as its input, reads the card and the hash over ssh, shows a Go / Skip / Full command
menu, and sends `run <id> <hash>` or `skip <id>`. A handoff (its hash reads "handoff") gets a Copy and open terminal /
Skip menu instead: Copy reads the command with `copy <id>`, puts it on this device's clipboard and opens the terminal
app; nothing runs it. With several hosts it first asks which one, and each branch holds the whole flow with that host
and user written into it.

Source: make-spike-shortcut.py, the script behind pocket's first test on a device; its host_branch form (a Text action
whose output fills the SSH Host, the user typed in) is the one that ran there. The action ids and parameter names it
did not use (Quick Look, Split Text, Get Item from List, Shortcut Input, a menu prompt from a variable, text input)
come from electrikmilk/cherri: actions/basic.cherri, actions/text.cherri, shortcutgen.go and variables.go. The If's
shape, its input read as Text, matches an If the Shortcuts app exported (tests/fixtures/apple-if-macos26.plist).
"""
import plistlib
import sys
import uuid

PREFIX = "is.workflow.actions."
PLACEHOLDER = "￼"              # where a variable sits in a string
INPUT = {"Type": "ExtensionInput"}  # Shortcut Input
# The tile. A user's shortcut can show only a built-in colour and glyph. The numbers are from community tables, not Apple's:
# colours https://github.com/sebj/iOS-Shortcuts-Reference, glyphs https://github.com/electrikmilk/cherri (glyphs.go).
ICON_COLOUR = 946986751             # dark blue (#3871DE), the table's nearest to the logo's pocket
ICON_GLYPH = 59690                  # a check in a circle
# The Attach tile, from the same two tables: the glyph table has no terminal, so a laptop (59436), on Dark Gray (255).
ATTACH_ICON_COLOUR = 255            # Dark Gray (#000000)
ATTACH_ICON_GLYPH = 59436           # laptop
HANDOFF_APP = "com.crystalnix.ServerAuditor"   # Termius on iPhone and iPad; config's handoff_app replaces it
# If takes WFCondition 4 ("is") and WFConditionalActionString for a text match, with WFInput a Variable; its three parts
# share a GroupingIdentifier with WFControlFlowMode 0, 1 and 2 (Cherri shortcutgen.go makeConditionalAction and
# singleConditionParam; shortcut.go's conditions table). The input is read as Text, with the Aggrandizement the Shortcuts
# app writes when "Get: Text" is chosen on the variable (an If it exported on macOS 26: tests/fixtures/apple-if-macos26.plist,
# from lumpinif/Homebot). Run Script Over SSH gives a File. Without the coercion the iPhone showed "If Hash is [no value]"
# and stopped every ask; reading the input as Text fixes that (0.2.2), the stop Homebot saw for an
# If on a variable not read as Text.
IS = 4
AS_TEXT = [{"Type": "WFCoercionVariableAggrandizement", "CoercionItemClass": "WFStringContentItem"}]
# What a tap link's session name may keep: tmux, screen and ssh-style names. Anything else (a newline, ;, a space) is
# dropped before the name is joined to the command, so the clipboard never holds a second line or a chained command.
NAME_DROP = "[^A-Za-z0-9._:-]"


def new_id():
    return str(uuid.uuid4()).upper()


def action(name, **params):
    return {"WFWorkflowActionIdentifier": PREFIX + name, "WFWorkflowActionParameters": params}


def output(ident, name):
    return {"Type": "ActionOutput", "OutputUUID": ident, "OutputName": name}


def mixed(*parts):
    """A string of literal text and variables, with Shortcuts' UTF-16 offsets."""
    string, ranges = "", {}
    for part in parts:
        if isinstance(part, str):
            string += part
        else:
            ranges["{%d, 1}" % (len(string.encode("utf-16-le")) // 2)] = part
            string += PLACEHOLDER
    return {"WFSerializationType": "WFTextTokenString", "Value": {"string": string, "attachmentsByRange": ranges}}


def variable(token):
    return {"WFSerializationType": "WFTextTokenAttachment", "Value": token}


def ssh(host, user, *script, name=None):
    """Run Script Over SSH: the action, and the variable holding what it printed."""
    ident = new_id()
    params = dict(UUID=ident, WFSSHHost=mixed(host), WFSSHPort="22", WFSSHUser=user,
                  WFSSHAuthenticationType="SSH Key", WFSSHScript=mixed(*script))
    if name:
        params["CustomOutputName"] = name
    return action("runsshscript", **params), output(ident, name or "Shell Script Result")


def menu(prompt, branches):
    """Choose from Menu: branches is a list of (title, actions). Every menu, a nested one too, has its own group."""
    group = new_id()
    actions = [action("choosefrommenu", GroupingIdentifier=group, WFControlFlowMode=0, WFMenuPrompt=prompt,
                      WFMenuItems=[title for title, _ in branches])]
    for title, body in branches:
        actions.append(action("choosefrommenu", GroupingIdentifier=group, WFControlFlowMode=1, WFMenuItemTitle=title))
        actions += body
    actions.append(action("choosefrommenu", GroupingIdentifier=group, WFControlFlowMode=2, UUID=new_id()))
    return actions


def if_is(token, value, then, otherwise):
    """If <token> is <value> ... Otherwise ... End If."""
    group = new_id()
    as_text = variable(dict(token, Aggrandizements=[dict(a) for a in AS_TEXT]))   # copies: the token elsewhere stays as it is
    return [action("conditional", GroupingIdentifier=group, WFControlFlowMode=0, UUID=new_id(), WFCondition=IS,
                   WFInput={"Type": "Variable", "Variable": as_text}, WFConditionalActionString=value),
            *then,
            action("conditional", GroupingIdentifier=group, WFControlFlowMode=1),
            *otherwise,
            action("conditional", GroupingIdentifier=group, WFControlFlowMode=2, UUID=new_id())]


def host_branch(host, user, app=HANDOFF_APP):
    text_id = new_id()
    at = output(text_id, "Text")
    read_card, card = ssh(at, user, "card ", INPUT, name="Card")
    read_hash, digest = ssh(at, user, "hash ", INPUT, name="Hash")  # never shown: only Go sends it

    def send(title, *script):
        run, result = ssh(at, user, *script)
        return title, [run, action("showresult", Text=mixed(result))]

    def go_and_skip():  # called twice: each menu gets its own copy of the actions
        return [send("Go", "run ", INPUT, " ", digest), send("Skip", "skip ", INPUT)]

    read_full, full = ssh(at, user, "full ", INPUT)
    full_command = [
        read_full,
        action("previewdocument", WFInput=variable(full)),
        *menu(mixed(card), go_and_skip()),
    ]
    # A handoff: Go never runs it. Copy reads the text over ssh (the push carried only the id), puts it on this device's
    # clipboard only, and opens the terminal app; you paste and run it there.
    read_copy, copied = ssh(at, user, "copy ", INPUT)
    handoff = menu(mixed(card), [
        ("Copy and open terminal", [read_copy, action("setclipboard", WFInput=variable(copied), WFLocalOnly=True),
                                    action("openapp", WFSelectedApp={"BundleIdentifier": app})]),
        send("Skip", "skip ", INPUT),
    ])
    # One popup on every device: the card is two short lines, so Go, Skip and Full command fit under it on an iPhone's
    # sheet at a large text size; Full command shows the whole ask and the command.
    return [
        action("gettext", UUID=text_id, WFTextActionText=host),
        read_card,
        read_hash,
        *if_is(digest, "handoff", handoff, menu(mixed(card), go_and_skip() + [("Full command", full_command)])),
    ]


def workflow(hosts, app=HANDOFF_APP):
    """hosts: a list of (label, host, user), in the order the host menu shows them."""
    if len(hosts) == 1:
        actions = host_branch(*hosts[0][1:], app=app)
    else:
        actions = menu("Which computer?", [(label, host_branch(host, user, app)) for label, host, user in hosts])
    return workflow_actions(actions)


def workflow_actions(actions, icon=(ICON_COLOUR, ICON_GLYPH)):
    return {
        "WFWorkflowActions": actions,
        "WFWorkflowClientVersion": "2302.0.4",
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowIcon": {"WFWorkflowIconStartColor": icon[0], "WFWorkflowIconGlyphNumber": icon[1]},
        "WFWorkflowImportQuestions": [],
        "WFWorkflowInputContentItemClasses": ["WFStringContentItem"],  # entry id or session name, as text
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowTypes": [],
        "WFWorkflowHasShortcutInputVariables": True,
    }


# Open App uses WFSelectedApp.BundleIdentifier (Cherri actions_std.go, openApp); Replace Text is text.replace with
# WFReplaceTextFind, WFReplaceTextReplace and WFReplaceTextRegularExpression (Cherri actions/text.cherri, replaceText).
# Its output name "Updated Text" is not in Cherri's tables (unverified);
# the OutputUUID is what binds the variable. The existing Text and token helpers supply the clipboard input.
# No external code is vendored.
def attach_workflow(command, app):
    """Replace Text (the input only) -> Text -> Copy to Clipboard -> Open App. Never run or auto-paste the command."""
    name, ident = new_id(), new_id()
    return workflow_actions([
        action("text.replace", UUID=name, WFInput=mixed(INPUT), WFReplaceTextFind=NAME_DROP,
               WFReplaceTextReplace="", WFReplaceTextRegularExpression=True),
        action("gettext", UUID=ident, WFTextActionText=mixed(command, " ", output(name, "Updated Text"))),
        action("setclipboard", WFInput=variable(output(ident, "Text")), WFLocalOnly=True),
        action("openapp", WFSelectedApp={"BundleIdentifier": app}),
    ], icon=(ATTACH_ICON_COLOUR, ATTACH_ICON_GLYPH))


def main(argv):
    if len(argv) == 4 and argv[0] == "--attach":
        with open(argv[1], "wb") as f:
            plistlib.dump(attach_workflow(argv[2], argv[3]), f, fmt=plistlib.FMT_BINARY)
        return
    out, rest, app = argv[:1], argv[1:], HANDOFF_APP
    if rest[:1] == ["--handoff-app"] and len(rest) >= 2:
        app, rest = rest[1], rest[2:]
    if not out or len(rest) < 3 or len(rest) % 3:
        sys.exit("usage: shortcut.py <out.plist> [--handoff-app <app>] <label> <host> <user> [...]")
    hosts = [tuple(rest[i:i + 3]) for i in range(0, len(rest), 3)]
    with open(out[0], "wb") as f:
        plistlib.dump(workflow(hosts, app), f, fmt=plistlib.FMT_BINARY)


if __name__ == "__main__":
    main(sys.argv[1:])
