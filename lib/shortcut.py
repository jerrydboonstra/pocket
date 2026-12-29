"""Writes pocket's approval, Attach or Lob Shortcut, unsigned, as a binary plist. `pocket shortcut make` runs it with python3 -I.

usage: shortcut.py --attach <out.plist> <command> <app-bundle-id>
       shortcut.py --lob <out.plist> <label> <host> <user> [...]
       shortcut.py <out.plist> [--handoff-app <app-bundle-id>] [--read-before-go on|off] <label> <host> <user> [...]

The Shortcut takes the entry id as its input and reads the card and the hash over ssh. The default first menu offers
Go / Skip / Full command. With --read-before-go on, it offers Full command / Skip and Go appears only after Quick Look.
The shortcut sends `run <id> <hash>` or `skip <id>`. A handoff (its hash reads "handoff") gets a Copy and open terminal /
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


def ssh(host, user, *script, name=None, stdin=None):
    """Run Script Over SSH: the action, and the variable holding what it printed. `stdin` is what the script reads."""
    ident = new_id()
    params = dict(UUID=ident, WFSSHHost=mixed(host), WFSSHPort="22", WFSSHUser=user,
                  WFSSHAuthenticationType="SSH Key", WFSSHScript=mixed(*script))
    if name:
        params["CustomOutputName"] = name
    if stdin:
        params["WFInput"] = variable(stdin)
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


def host_branch(host, user, app=HANDOFF_APP, read_before_go=False):
    text_id = new_id()
    at = output(text_id, "Text")
    read_card, card = ssh(at, user, "card ", INPUT, name="Card")
    read_hash, digest = ssh(at, user, "hash ", INPUT, name="Hash")  # never shown: only Go sends it

    def send(title, *script):
        run, result = ssh(at, user, *script)
        return title, [run, action("showresult", Text=mixed(result))]

    def go_and_skip():  # each menu gets its own copy of the actions
        return [send("Go", "run ", INPUT, " ", digest), send("Skip", "skip ", INPUT)]

    def ask_menu(read_first):
        read_full, full = ssh(at, user, "full ", INPUT)
        full_command = [
            read_full,
            action("previewdocument", WFInput=variable(full)),
            *menu(mixed(card), go_and_skip()),
        ]
        if read_first:
            return menu(mixed(card), [("Full command", full_command), send("Skip", "skip ", INPUT)])
        return menu(mixed(card), go_and_skip() + [("Full command", full_command)])

    # A handoff: Go never runs it. Copy reads the text over ssh (the push carried only the id), puts it on this device's
    # clipboard only, and opens the terminal app; you paste and run it there.
    read_copy, copied = ssh(at, user, "copy ", INPUT)
    handoff = menu(mixed(card), [
        ("Copy and open terminal", [read_copy, action("setclipboard", WFInput=variable(copied), WFLocalOnly=True),
                                    action("openapp", WFSelectedApp={"BundleIdentifier": app})]),
        send("Skip", "skip ", INPUT),
    ])
    # The two-line card is the prompt for both menus. Only Full command opens Quick Look.
    return [
        action("gettext", UUID=text_id, WFTextActionText=host),
        read_card,
        read_hash,
        *if_is(digest, "handoff", handoff, ask_menu(read_before_go)),
    ]


def workflow(hosts, app=HANDOFF_APP, read_before_go=False):
    """hosts: a list of (label, host, user), in the order the host menu shows them."""
    if len(hosts) == 1:
        actions = host_branch(*hosts[0][1:], app=app, read_before_go=read_before_go)
    else:
        actions = menu("Which computer?", [
            (label, host_branch(host, user, app, read_before_go)) for label, host, user in hosts
        ])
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


# Lob: the share sheet (or, with nothing shared, the clipboard) gives text or pictures; a picture's words are read on the
# device; each text goes to `lob txt` on its standard input, and the receipts go onto this device's clipboard.
# Sources: action ids and keys from electrikmilk/cherri (actions/*.cherri, parser.go). On a phone, 2026-12-24, a trial ran
# the loop, the Text test, Set Clipboard inside the loop and ssh input, for shared text; later that day Extract Text, two
# pictures in one share, the no-input key, wrapped Match Text and "has any value" worked. Not yet run on a device: Get
# Images from Input (detect.images, WFInput: cherri at 3c2294752c0a, actions/images.cherri) and the Match Text on \S,
# above all on an empty text.
# The no-input key's empty Parameters: cherri at 3c2294752c0a, parser.go collectNoInputDefinition (the GetClipboard case
# writes the Name alone) and .claude/skills/shortcut-format/SKILL.md, the WFWorkflowNoInputBehavior table.
HAS_VALUE = 100
RECEIPT = "^lob [0-9a-f]{8}$"
WORDS = r"\S"                       # anything but blank space: an empty result is never sent


def named(name):
    return {"Type": "Variable", "VariableName": name}


def text(*parts):
    """A Text action: the action and its output."""
    ident = new_id()
    value = "".join(parts) if all(isinstance(x, str) for x in parts) else mixed(*parts)
    return action("gettext", UUID=ident, WFTextActionText=value), output(ident, "Text")


def assign(name, *parts):
    made, out = text(*parts)
    return [made, action("setvariable", WFVariableName=name, WFInput=variable(out))]


def if_has_value(token, then, otherwise):
    group = new_id()
    return [action("conditional", GroupingIdentifier=group, WFControlFlowMode=0, UUID=new_id(), WFCondition=HAS_VALUE,
                   WFInput={"Type": "Variable", "Variable": variable(token)}),
            *then,
            action("conditional", GroupingIdentifier=group, WFControlFlowMode=1),
            *otherwise,
            action("conditional", GroupingIdentifier=group, WFControlFlowMode=2, UUID=new_id())]


def lob_branch(label, host, user):
    group, kind_id, images_id, words_id, has_id, match_id = [new_id() for _ in range(6)]
    item = named("Repeat Item")
    kind = output(kind_id, "Type")
    words = output(words_id, "Text from Image")
    send, reply = ssh(host, user, "lob txt", stdin=named("Item Text"))
    receipt = output(match_id, "Matches")
    keep = [*assign("Got receipt", "yes"),
            *assign("Receipts", named("Receipts"), receipt, "\n"),
            action("setclipboard", WFInput=variable(named("Receipts")), WFLocalOnly=True)]
    # debt: "Text", "Rich Text" and "URL" are taken to be the words Get Type gives on a phone set to English; neither
    # "Rich Text" nor "URL" has been seen on a phone. On a phone, 2026-12-24, words copied in Safari were sent empty; the
    # name it gave for them is not known, nor whether they were words or a link. So any other name is asked whether it
    # holds a picture, and without one is sent as text, which also covers another language. With one, only the words read
    # from it are sent (words copied along with it are lost), and the item is never turned into text there: that could
    # send a picture's file name.
    picture = [action("extracttextfromimage", UUID=words_id, WFImage=variable(item)),
               action("setvariable", WFVariableName="Item Text", WFInput=variable(words))]
    other = [action("detect.images", UUID=images_id, WFInput=variable(item)),
             *if_has_value(output(images_id, "Images"), picture, assign("Item Text", item))]
    upload = [send,
              action("text.match", UUID=match_id, WFMatchTextPattern=RECEIPT, WFMatchTextCaseSensitive=True,
                     text=mixed(reply)),
              *if_has_value(receipt, keep, [action("showresult", Text="No receipt came back from %s." % label)])]
    # "Item Text" is emptied first, so a step that gives nothing can't send the item before's text
    body = [*assign("Item Text"),
            action("getitemtype", UUID=kind_id, WFInput=variable(item)),
            *if_is(kind, "Text", assign("Item Text", item),
                   if_is(kind, "Rich Text", assign("Item Text", item),
                         if_is(kind, "URL", assign("Item Text", item), other))),
            action("text.match", UUID=has_id, WFMatchTextPattern=WORDS, text=mixed(named("Item Text"))),
            *if_has_value(output(has_id, "Matches"), upload,
                          [action("showresult", Text="No words found in what you shared.")])]
    # Got receipt, not "has any value" on Receipts: a phone may count an empty text as a value
    return [*assign("Receipts"),
            *assign("Got receipt", "no"),
            action("repeat.each", GroupingIdentifier=group, WFControlFlowMode=0, WFInput=variable(INPUT)),
            *body,
            action("repeat.each", GroupingIdentifier=group, WFControlFlowMode=2, UUID=new_id()),
            *if_is(named("Got receipt"), "yes", [action("showresult", Text=mixed(named("Receipts")))], [])]


def lob_workflow(hosts):
    """hosts as for workflow(). With several, the computer is asked once and its branch holds the whole loop."""
    if len(hosts) == 1:
        actions = lob_branch(*hosts[0])
    else:
        actions = menu("Which computer?", [(h[0], lob_branch(*h)) for h in hosts])
    made = workflow_actions(actions)
    made["WFWorkflowInputContentItemClasses"] = ["WFStringContentItem", "WFImageContentItem"]
    made["WFWorkflowTypes"] = ["ActionExtension"]      # the share sheet
    made["WFWorkflowNoInputBehavior"] = {"Name": "WFWorkflowNoInputBehaviorGetClipboard", "Parameters": {}}
    return made


def main(argv):
    if len(argv) == 4 and argv[0] == "--attach":
        with open(argv[1], "wb") as f:
            plistlib.dump(attach_workflow(argv[2], argv[3]), f, fmt=plistlib.FMT_BINARY)
        return
    if argv[:1] == ["--lob"]:
        out, rest = argv[1:2], argv[2:]
        if not out or len(rest) < 3 or len(rest) % 3:
            sys.exit("usage: shortcut.py --lob <out.plist> <label> <host> <user> [...]")
        with open(out[0], "wb") as f:
            plistlib.dump(lob_workflow([tuple(rest[i:i + 3]) for i in range(0, len(rest), 3)]), f, fmt=plistlib.FMT_BINARY)
        return
    out, rest, app = argv[:1], argv[1:], HANDOFF_APP
    if rest[:1] == ["--handoff-app"] and len(rest) >= 2:
        app, rest = rest[1], rest[2:]
    read_before_go = "off"
    if rest[:1] == ["--read-before-go"] and len(rest) >= 2:
        read_before_go, rest = rest[1], rest[2:]
    if read_before_go not in ("on", "off"):
        sys.exit("--read-before-go must be on or off")
    if not out or len(rest) < 3 or len(rest) % 3:
        sys.exit("usage: shortcut.py <out.plist> [--handoff-app <app>] [--read-before-go on|off] <label> <host> <user> [...]")
    hosts = [tuple(rest[i:i + 3]) for i in range(0, len(rest), 3)]
    with open(out[0], "wb") as f:
        plistlib.dump(workflow(hosts, app, read_before_go == "on"), f, fmt=plistlib.FMT_BINARY)


if __name__ == "__main__":
    main(sys.argv[1:])
