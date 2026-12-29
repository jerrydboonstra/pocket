# Your phone

**This page gets a shortcut on your iPhone or iPad that approves what your computer queues.** `pocket` can write it for you. It reads an entry with `card`, `hash` and `full`, then sends `run <id> <hash>` or `skip <id>`; for a handoff it sends `copy <id>` or `skip <id>`.

**Set up:** [1. Name your computers](#1-name-your-computers) · [2. Make the shortcut](#2-make-the-shortcut) · [3. Let the device in](#3-let-the-device-in-on-each-computer) · [4. The first run](#4-the-first-run)<br>**Later:** [Can't connect](#if-the-phone-cant-connect) · [iPad](#ipad) · [A Home Screen icon](#a-home-screen-icon) · [Replacing a shortcut](#replacing-a-shortcut-you-already-have) · [Building it by hand](#building-it-by-hand-instead)

<a href="https://jerryboonstra.com/readme/pocket/shortcut-card-light-v1.png#gh-light-mode-only"><img src="https://jerryboonstra.com/readme/pocket/shortcut-card-light-v1.png" alt="The Pocket shortcut's tile, and its card: read the entry over SSH, choose Go, Skip or Full command, send it, show the result." width="360"></a><a href="https://jerryboonstra.com/readme/pocket/shortcut-card-dark-v1.png#gh-dark-mode-only"><img src="https://jerryboonstra.com/readme/pocket/shortcut-card-dark-v1.png" alt="The Pocket shortcut's tile, and its card: read the entry over SSH, choose Go, Skip or Full command, send it, show the result." width="360"></a>

<blockquote><sub>A drawing of a one-computer shortcut, not a capture. The wording on your device may differ.</sub></blockquote>

The card is two short lines: what the ask does (its `--does` line, or its `--why` when it has none), then its `--why` or, with no `--does`, what Go and Skip do. Each is cut at 60 characters, so the default menu fits under it on one screen, on an iPhone too at a large text size. Full command shows the whole ask, who asked, the command and the first lines of any output. With `read_before_go=on`, Go comes after Full command, though the card may still mention Go.

**Full command adds pocket's own lines around the command.** They state what pocket found and never call a command safe or risky.

- **Above the command,** right under the asker's words: its lines and bytes, such as `3 lines · 214 bytes`. Each newline ends a line, text after the last newline is one more, and blank lines at the end count.
- **Under it:** `end of command · fingerprint` and the first 12 characters of the hash `pocket show` prints, so you can match the phone with the Mac.
- **Then, only when there is something to say:** `network:` and the network commands the text names, from `curl`, `wget`, `ssh`, `scp`, `sftp`, `rsync`, `nc`, `ncat`, `socat`, `telnet` and `ftp` (a word matches when it is the name or ends in `/name`), and `pipes into sh` when a `|` or `|&` leads to `sh`, `bash` or `zsh`: also with a path, after `NAME=value` or a redirection, and after `sudo`, `env`, `command`, `exec` or `nohup` and their options. Only the command right after the `|` counts: once it ends at `;`, `&&`, `||`, `&`, `)` or a new line, a shell named later does not. A `|` or `||` inside a quoted value, as in `env A='x||y' sh`, doesn't end it.
- **Words are matched, not parsed.** For `network:`, a name inside quotes or after `=` counts too. Capitals count as the disk reads them: a Mac runs `CURL` as `curl`. A script, `bash -c`, `eval` or `bash <(curl …)` can hide what it runs, and the footer can't see into it. Nor does it see a shell started by another command, such as `xargs`, `time`, `nice`, `doas` or `sudo -s`, inside a group where the shell isn't the first word, such as `(cd /tmp && sh)`, or named by a variable or `$(…)`. A `|` inside quotes, in a comment, a heredoc or a `case` or `[[ ]]` pattern counts too; an escaped `\|` does not. An odd quote in a heredoc, in `$'…'` or in quotes nested inside a quoted `$(…)` can hide what follows it, or show it wrongly. A space in a value joined to its option, as in `sudo -p'go sh' cat` or `sudo --prompt='a b' bash`, can show a shell wrongly or hide one.
- **Text that imitates these lines** comes after the real counts line and before the real footer, and the counts cover it. If what you read doesn't add up to the count above the command, read it again. The count is of the text's lines, not the rows a long line wraps into on the phone.

**A handoff is yours to run, in a terminal app on the device that can already log in to the computer.** A command queued with `pocket ask --handoff` (one pocket would refuse to run, or one that asks for a password) shows the same two-line card with Copy and open terminal, and Skip. Copy fetches the command over ssh, puts it on this device's clipboard only and opens your terminal app (`handoff_app`, Termius by default): tap your computer there and paste. Nothing runs it for you, and the command never travels in the push, only the entry's id. **Termius tip:** press and hold in the terminal, then tap Paste. Termius's [mobile terminal page](https://docs.termius.com/terminal/mobile-terminal) covers the rest. `handoff_app` is written into the shortcut when it is made: after changing it, run `pocket shortcut make` again and import the new shortcut.

**After the first Copy, a handoff can be copied again until withdrawn, with no time limit.** Open the same notification and choose Copy and open terminal again. Its card and Full command say `Copied before at HH:MM`, the time of the first Copy. The first Copy must happen within 4 hours of queuing.

The session that queued it can take it back with `pocket withdraw <id> --who <who>`, even after Copy. Later copies refuse with the withdrawn message. Go never runs a handoff; Skip ends a pending handoff and reports a copied handoff's status.

**A handoff may carry its folder.** With `--cwd <absolute dir>`, the copied text puts the whole command inside the conditional below, after a safely quoted `builtin cd`; without it the text is unchanged.

The path belongs to the asker's computer: choose that host in your terminal app before pasting, since a path on another host may mean something else.

If the folder is missing, `cd` prints its error and none of the command runs, whether it has one line or many. The `if` statement itself can still exit 0.

**Shell syntax:** a command with a folder must be valid bash on its own; zsh-only syntax cannot carry a folder. Exit 64 means a syntax check or the comment rule below refused the command: nothing was queued, and stderr has one explanatory line. A handoff without a folder is unchanged.

**Comments with `--cwd`:** A word-start `#` is refused, even in quotes, because bash and interactive zsh read comments differently. Drop the comment or omit `--cwd`. A `#` inside a word, such as `a#b`, `$#`, `${#x}` or a URL fragment, is allowed.

```text
if builtin cd '<dir>'; then
<command>
fi
```

Open an entry that is running, has run, or was skipped or refused, and its card says so, for example `Already handled: done at 14:05, exit 0.` Full command shows the command and the first lines of any output.

With `read_before_go=on`, open Full command to reach Go. Tapping Go or Skip reports its status on stdout with exit 0 and runs nothing. If the entry is still `running` within the run's limit and grace period, the tap says `Still running: started at HH:MM; tap again later for its result.`

While a session is withdrawing or replacing an entry, a tap may say `This request is being withdrawn or replaced; tap again for its status.` It runs nothing; open the notification again to read the final status.

After a run's start plus its run limit and grace period has passed, an entry left at `running` reads `Stopped at an unknown point: started at HH:MM.` on the card, in Full command and when you tap Go or Skip. Whether the command finished is not known: check by hand; pocket does not run it again.

## 1. Name your computers

Make the folder first with `mkdir -p ~/.config/pocket`: install does not create it. `~/.config/pocket/hosts` holds one line per computer the shortcut can reach: a label, the host name, and your user name there. Three words, no spaces inside a word.

```
# label  host                 user
desk     desk.example.test    alice
server   server.example.test  deploy
```

Blank lines and lines starting with `#` are skipped. Like the config file, it must belong to you and must not be writable by group or others. The shortcut connects on port 22.

## 2. Make the shortcut

On a Mac with python3, pocket builds and signs the shortcut for you. A shortcut like this is normally built by hand, as [Building it by hand instead](#building-it-by-hand-instead) shows.

For every computer in the hosts file, the first menu is Go, Skip, Full command by default. Set `read_before_go=on` for Full command, Skip. Go appears after you open Full command. If you change the setting, make and import the shortcut again.

The setting changes only the menu. The computer cannot tell whether you read the text, and an older shortcut keeps its old menu.

```bash
~/.local/bin/pocket shortcut make
```

It writes three files to `shortcut/` inside your `state_dir` (by default `~/.local/state/pocket/shortcut/`): the unsigned `<shortcut_name>.plist`, the signed `<shortcut_name>.shortcut` and `Pocket-icon.png`. Signing needs the Mac's `shortcuts` command: elsewhere no signed file is written, and the command exits 3.

It also prints the folder as an `open in Finder: file://...` line, which macOS Terminal and iTerm2 open on a Command-click. `pocket shortcut make --reveal` also shows the signed file selected in Finder (macOS only; elsewhere it says so, and the files are written as usual).

**AirDrop or `--send`.** Use no other link. The approval shortcut holds the host names and user names of every computer in the hosts file. Attach holds `attach_command` as written and the app's name. Pocket puts no key or password in either file. Never put one in `attach_command`.

The link uses plain HTTP, so the names cross your network unencrypted. The push service sees the link. Anyone with the link who can reach the Mac can take the file.

For `--send`, set `send_address` in `~/.config/pocket/config` to this Mac's private address or a name that resolves only to its private addresses. A `.local` name often has a link-local address, which pocket refuses. Loopback works only on this computer.

Run `pocket shortcut make --send` in a terminal, including an SSH app on the phone. Never use Go for `--send`. A tap stops at `run_limit` and stores the output, including the link.

Pocket prints the link and tries to push it, then waits for one download or 15 minutes. Ctrl-C ends the wait and closes the link. The link works for one download. If it no longer opens, run the command again.

Open the link and tap Add Shortcut. If your phone downloads the file instead, open it from Files. Tap Add Shortcut there too. Scroll down to save it.

**By AirDrop:** On the device, open the file and tap Add Shortcut. AirDrop it to one device only: with iCloud Sync on (Settings, then Shortcuts), Shortcuts copies it to your other devices, so it never needs to sit in iCloud Drive. AirDrop `Pocket-icon.png` too if you want [a Home Screen icon](#a-home-screen-icon).

## 3. Let the device in on each computer

On **each** computer in the file, install pocket and run `pocket key add` with the device's public key (the SSH action in Shortcuts shows it). Each device has its own key: for a second one, see [iPad](#ipad).

- **See the key:** in the Shortcuts app, tap the ••• on the `Pocket` shortcut's tile to edit it, tap a "Run Script Over SSH" action, tap SSH Key under Authentication, then Share Public Key. Some iOS versions say Copy Public Key: tap that, then paste it where you need it. The same taps work on an iPhone and an iPad. The wording may differ by iOS version.
- **Move it to the computer:** copy it, or send it to yourself by AirDrop, Notes or Mail, and save it on the computer as a file such as `device.pub`, then run `pocket key add device.pub`. On a Mac that shares your clipboard (Handoff on), copy it on the device and run `pbpaste | ~/.local/bin/pocket key add -` on the Mac.

## 4. The first run

With one computer the shortcut goes straight to the entry. With several it first asks which one. The notification's link does not say which computer queued the entry, so pick that one; a wrong pick answers `Nothing to run`.

The first run against each computer asks once about an unknown host: one extra tap per computer.

On the first run of a new or replaced shortcut, iOS asks twice, showing your shortcut's name. Both are expected, and without Always Allow it asks every time:

- **Before it runs:** "Allow Pocket to run an SSH script on <host>?", with the computer's host: tap Always Allow.
- **After the first result:** "Allow Pocket to output 1 text item?": tap Always Allow.

A run starts from a notification's link, so set up [Notifications](notifications.md) first. Then queue something harmless, tap its notification and tap Go (open Full command first if Go is missing): `echo 'echo hello from the phone' | pocket ask --item phone-test --who me:laptop --why "Test the phone."`

## If the phone can't connect

If opening a notification shows "Run Script Over SSH could not connect to the SSH server." before the card appears, check these in order:

1. Check that Tailscale or your other VPN is on, on both the phone and the computer.
2. Check that the computer is awake and online.
3. Check that the computer's ssh server is on and reachable on port 22. On a Mac, see [Set up your Mac](install.md#set-up-your-mac). On Linux, make sure its ssh server is running and reachable on port 22.

**If this happens when you first open the notification, before the card appears, the entry has not run.** Once the connection is back, tap the same notification again within 4 hours of when the entry was queued, before it expires.

**If the connection drops after you tap Go, the command may have run.** Restore the connection, open the entry again and read its card to check its status.

## iPad

**The iPad is a second device: it runs the same `Pocket` shortcut, let in with its own key.**

- **Get the shortcut there:** turn on iCloud Sync (Settings, then Shortcuts) on the iPhone and the iPad, and Apple copies the shortcut across. Or AirDrop the `.shortcut` file that `pocket shortcut make` wrote to the iPad, or use `--send` for a link.
- **Let it in:** on the iPad, use the same taps as [See the key](#3-let-the-device-in-on-each-computer) to see the iPad's public key. On each computer in the hosts file, save that key to a file such as `ipad.pub` and run `pocket key add ipad.pub`. Letting the iPhone in does not let the iPad in.
- **Test tap:** queue something harmless, open its notification on the iPad, run the shortcut and tap Go (open Full command first if Go is missing): `echo 'echo hello from the iPad' | pocket ask --item ipad-test --who me:laptop --why "Test the iPad."`
- **Notifications:** pocket does not pick devices. They go wherever your `notify_command` or Pushover account sends them.

## A Home Screen icon

In the Shortcuts app a shortcut shows only a built-in colour and glyph: pocket asks for a dark blue tile with a check. On the Home Screen it can show pocket's mark:

The icon still goes by AirDrop.

1. AirDrop `Pocket-icon.png` to your device and save it to Photos.
2. In Shortcuts, open the shortcut's Details and choose Add to Home Screen.
3. Tap the icon there, then switch the control from icon to picture.
4. Tap Choose Photo and pick the image.

## Lob: send text to your computer

**Lob sends words from your iPhone or iPad to your computer.** It sends text only: from a picture, the device reads the words first, and no picture leaves it.

1. Turn it on there: set `lob=on` in `~/.config/pocket/config`.
2. On a Mac, run `pocket shortcut make lob`, then add it to the device with AirDrop or `--send`, as above. Let the device's key in as for the approval shortcut.
3. Share text or a screenshot to Lob; to share two at once, select both in Photos, then tap Share.
4. Or copy a short text, open the Lob shortcut by itself from the Shortcuts app without sharing anything, and it sends what is on the clipboard.
5. Paste the receipts into a chat: one line for each text, such as `lob 1a2b3c4d`. On the computer, `pocket lob show <id>` prints that text.

- **What you share:** Share a whole screenshot; there is no need to crop it. All the words on the screen come along, the clock included.
- **A picture with no words:** the device says "No words found in what you shared." and sends nothing for it. The rest of what you shared still goes.
- **A link:** Copy the link, then open Lob by itself.
- **A picture copied from a web page:** Lob may send the picture's web address, not its words. To send its words, share a screenshot.
- **Words copied together with a picture:** Lob may send only the words in the picture. Copy the words without the picture, or share a screenshot.
- **No receipt came back:** the message reads `No receipt came back from <computer>`. It can mean that the computer refused the text or didn't answer. One reason is a full folder (200 texts), which `pocket lob clear --all` there empties. That deletes every text there; `pocket lob list` there shows their ids, and `pocket lob show <id>` reads one first.
- **The first run:** it may ask up to three things, one after another: about an unknown host, to use the shared item in an SSH script, and to copy to the clipboard. Always Allow stops the last two.
- **Not in the share sheet:** open the shortcut's details, turn on Show in Share Sheet, then use Edit Actions.
- **Language:** Lob was tried with the phone set to English.
- **Names:** Lob holds the same host and user names as the approval shortcut, so take the same care with its file.

## Replacing a shortcut you already have

A shortcut made before handoffs can't take one: when you tap Go on a handoff, pocket answers that it needs the current Pocket Shortcut, and a handoff's push says the same. Replace it as below; nothing runs meanwhile.

1. Rename the old shortcut, for example to `Pocket old`.
2. Import the new one.
3. Check its name is exactly your `shortcut_name`, and rename it if not. iOS names an imported shortcut after its file, so a copy named `Pocket-2.shortcut` comes in as `Pocket-2`, and the notification's link runs only the shortcut with your `shortcut_name`. If a shortcut of that name was still there, iOS adds a number, such as `Pocket 1`: rename the old one first.
4. Approve one entry with it. After an import, each device asks the two first-run questions again (see [The first run](#4-the-first-run)).
5. Once it works, delete the old one and any earlier copies still there (test or numbered ones), so that neither the Home Screen nor Siri can reach an old one. If the new one fails, delete it and rename the old one back.

## Building it by hand instead

If you cannot sign on a Mac, or you would rather see every step, build the same shortcut in the Shortcuts app. Name it exactly your `shortcut_name` (default `Pocket`). It starts with the entry id as its input, here `[Shortcut Input]`. Square brackets mean a variable you pick, not text you type.

Every "Run Script Over SSH" action below has the same fields: Host and User from your computer's line in the hosts file, Port `22`, Authentication `SSH Key`, Password and Input empty. Install the key that action shows with `pocket key add` on that computer.

1. "Run Script Over SSH", script: `card ` (the word and a space) then `[Shortcut Input]`. Name its output `Card`.
2. "Run Script Over SSH", script: `hash ` then `[Shortcut Input]`. Name its output `Hash`. Nothing shows it: it is only passed to Go.
3. "Choose from Menu", prompt `[Card]`, three items: `Go`, `Skip` and `Full command`.
4. Under `Go`: "Run Script Over SSH", script: `run ` then `[Shortcut Input]`, a space, then `[Hash]`. Follow it with "Show Result" on its `[Shell Script Result]`.
5. Under `Skip`: "Run Script Over SSH", script: `skip ` then `[Shortcut Input]`. Follow it with "Show Result" on its `[Shell Script Result]`.
6. Under `Full command`:
   1. "Run Script Over SSH", script: `full ` then `[Shortcut Input]`. Then "Quick Look" on its `[Shell Script Result]`: the whole ask, who asked and the command, which you can scroll. Close it to go on.
   2. "Choose from Menu", prompt `[Card]`, two items, `Go` and `Skip`, with copies of the actions from steps 4 and 5.

For `read_before_go=on`, put only `Full command` and `Skip` on the first menu, in that order. Put `Go` only in the second menu, after Quick Look.

These steps take no handoffs: Go on a handoff is refused and says it needs the current Pocket Shortcut. For handoffs, use the shortcut `pocket shortcut make` builds.

With several computers, put a "Choose from Menu" of their labels first, and repeat steps 1 to 6 inside each branch with that computer's host and user.

After editing, tap Done and run the shortcut from the list: running it inside the editor can run the old script. Run from the list it has no entry id; a real run starts from the notification's link, which supplies it. To try it without a notification, add "Ask for Input" (Text, prompt `Entry id`) as the first action for the test and use its answer in place of `[Shortcut Input]`.
