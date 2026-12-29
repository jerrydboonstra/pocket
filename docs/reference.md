# Reference

**On this page:** [Verbs](#verbs) · [Config](#config) · [The never-queue list](#the-never-queue-list)

## Verbs

- **From a shell:** `on`, `off`, `state`, `ask`, `withdraw`, `show`, `result` (with `--wait`), `log`, `key`, `shortcut`, `where`, `push`, `lob`, `version` (or `--version`).
- **From the device, over ssh:** `on`, `off`, `state`, `show`, `card`, `full`, `hash`, `text`, `run`, `skip`, `copy`, `lob`.

Both lists are closed: anything else exits 2 and prints the list. A shell cannot run or skip its own entry. That stops accidents; it is no wall against a hostile program on the same computer, which could run the command itself.

**What each verb does.** `ask`, `withdraw`, `result`, `log`, `where` and `push` have their own sections below and in [Notifications](notifications.md).

- **`on`, `off`:** set the flag that says you are away from the computer (`on`) or back (`off`); `where` reads it. Each prints the flag and its age, such as `on 0s`.
- **`version`, `--version`:** prints `pocket <version>`, the installed copy's or the checkout's. The device can't ask for it.
- **`state`:** prints the flag and how long ago it was set, such as `on 95s`, or `none`.
- **`show <id>`:** prints the id and its text's hash, the entry's lead lines, who asked on what item, then the command.
- **`card`, `full`, `hash`, `text` `<id>`:** what the shortcut reads: the two-line card, the Full command view, the hash Go sends back, and the bare command text (`text` is only for shortcuts made before `full` existed; the built shortcut doesn't use it).
- **`run <id> <hash>`, `skip <id>`, `copy <id>`:** Go, Skip, and a handoff's Copy.
- **`lob txt`:** the text on standard input is stored in the `lobs` folder of `state_dir` as `<id>.txt`, and the answer is `lob <id>`. It is off until `lob=on`; while it is off the answer names the key and exits 2. It stores up to 65,536 bytes of valid UTF-8 with no NUL, and refuses new texts once about 200 are there (clear some on this computer with `pocket lob clear`; texts arriving together may pass 200 by a few, since nothing locks). Before it counts, each arriving text removes the lobs older than `lob_keep_days` and the `.new-` files left behind more than an hour ago, and nothing else; a cleanup that fails stops nothing. It takes exactly the word `txt`, and nothing runs a lob or opens one by itself. The text must all arrive within 30 seconds; if the connection drops part way the end looks like an ordinary end, so a shorter text may be stored, and the phone gets no receipt for it.
- **`lob show <id>`, `lob list`, `lob clear <id>`, `lob clear --all`:** from a shell on this computer, with the `lob` key on or off. `show` prints the lob's path, its size, its time (UTC) and an empty line, then its text with every control character but tab and newline taken out, and every mark that changes the reading direction, so nothing in it can steer your terminal; the file keeps its exact bytes. `list` prints one line each, newest first: id, time, size, or `no lobs`. `clear` removes the one lob, or with `--all` every lob, and nothing else; a lob that has gone is reported as not there. An id is 8 lowercase hex characters. They never make the `lobs` folder, write no line in the tap log, and refuse a folder that is a link, not a folder or not yours. Over the door they are refused, as is `lob txt` from a shell.
- **`key add <file | ->`:** lets a device's public key run only pocket ([Install](install.md)).
- **`shortcut make [attach|lob] [--reveal|--send]`:** builds and signs the approval shortcut, the Attach shortcut or the Lob shortcut, on a Mac ([Your phone](phone.md)). Use `--send` for a link to one download, for at most 15 minutes. It prints the link even if the push fails.

```bash
printf 'say "Pocket here. Your build passed."\n' | pocket ask --item release-check --who mac:build-bot \
  --why "Build is green." --does "Say so out loud on the Mac."
```

`say` is the Mac's spoken-text command. On Linux, queue this instead:

```bash
printf 'date\n' | pocket ask --item release-check --who linux:build-bot \
  --why "Build is green." --does "Print the date."
```

`ask` prints an id. An entry waits 4 hours for your tap, runs at most once, and runs only if it is still the text that was queued: `ask` stores a fingerprint of it (a SHA-256, first line of its `.meta` file), and every read of a waiting entry (`card`, `full`, `hash`, `text`, `show`, `copy`, `run`) refuses a text that no longer matches, or an entry queued by an older pocket that has none, with a sentence that says so and exit 2. The hash the device sends back to `run` is a second check, of the text the shortcut read when it opened: Go sends it whether or not you opened Full command, so read the command there before Go. `pocket result <id>` shows What, Why and Do lines, then the status, exit code and output; the device sees the same after Go or Skip.

**`ask` needs three options and the command on standard input.**

- **`--item`:** a short id for the work: lower case letters, digits and hyphens, 81 at most.
- **`--who`:** who is asking, such as your session's name: letters, digits and `:._-`, 64 at most.
- **`--why`:** the action, in one line, 200 bytes at most.
- **The command:** 2000 bytes at most. `ask` prints the entry's 8-character id.
- **Exit codes:** 0 queued; 1 a `--replaces` entry is no longer pending, and nothing changed; 2 nothing queued: the command is on the never-queue list, looks like it holds a secret, or an option is wrong.
- **`pocket result <id>` statuses:** `pending` (no tap yet), `running`, `done` (exit 0), `failed` (another exit, or stopped at the run limit), `expired` (4 hours, no tap), `skipped`, `refused` (on the never-queue list at the tap), `withdrawn`, `superseded` and `handed` (copied to the clipboard, still copyable until withdrawn; its `What:` line reads "handed off"). After a run the status is followed by the exit code and the output.

If pocket was cut short and the run's start plus its run limit and grace period has passed, `result` says "pocket was stopped before this run ended; whether the command finished is not known: check by hand". The status stays `running`; pocket changes no output or exit code and runs nothing again.

**Waiting for a result.** `pocket result <id> --wait [seconds]` checks about once a second until the entry has finished, then prints what `result` prints and exits with a code a script can use. With a number, it gives up after that many seconds; without one, it waits until the entry finishes. The number comes after the id, because an id can be all digits. It is a whole number above zero with no leading zero, 999999999 at most; anything else exits 2.

| The entry | Exit code |
|---|---|
| `done` or `failed` | the command's own |
| `skipped`, `expired`, `refused`, `withdrawn` or `superseded` | 125 |
| `handed` (a copied handoff) | 125: pocket never learns how it went |
| still `running`, but cut short | 125 |
| not finished when the wait gives up | 124 |
| a status pocket doesn't know, or a status file the wait sees empty for more than 5 seconds | 125 |
| gone during the wait, or no such entry | 2, with the sentence a tap would show |

- **What ends a wait with no number:** a pending entry expires 4 hours after it was queued, and a run finishes, or counts as cut short, once its start plus the run limit and grace period has passed. So a wait with no number ends too, unless the entry's record was edited by hand into something pocket can't read: a `created` time or a `.started` line that isn't pocket's own. Then `result` can't tell either, and the wait goes on until it is stopped; give it a number if that matters.
- **A run cut short:** once that time has passed, the wait gives the run 3 more seconds in case it is writing its result, looks once more, then prints the message above and exits 125. It changes no status and runs nothing again. Those 3 seconds can take a wait up to 3 seconds past its number.
- **An empty status:** pocket rewrites a status file by emptying it first, so a wait that sees it empty looks again. One the wait has seen empty at every look for more than 5 seconds is damaged, and ends the wait with 125. If the status is empty just as a wait with a number gives up, it looks once more a second later, so the wait can end a second past its number.
- **One reading:** the printed `status` line and the exit code come from the same reading of the status, so a run that finishes as the wait looks is never printed with one status and the exit code of another.
- **The codes can overlap:** a command can exit 2, 124 or 125 itself, and a run stopped at the run limit is recorded as 124. A refusal (2) prints no `status` line. Read the `status` line, and for a run the `Do:` line, to tell them apart.
- **It changes nothing else:** a wait writes to the entry nothing but what every read does: a pending entry past its 4 hours is marked `expired`. It can tell a `--when-done` session that was left waiting (below).
- **From an agent:** Claude Code's Bash tool gives a call 2 minutes by default, then moves it to the background or stops it. So the plugin's skill runs `pocket result <id> --wait 100` as its own call, again and again while it exits 124 with status `pending` or `running`. It does so even with `--when-done` (below), unless you have told the agent those messages reach it.

**Being told the result.** `pocket ask --when-done <session>` tells a session, once, when the entry has finished, so the session that asked needn't poll. The value is a session name (letters, digits and `. _ : @ -`, at most 80, starting with a letter or digit), such as `mac:planner-n12`. Pocket writes the message itself, from the entry's own record: `pocket <id> (<item>): <ending>, exit <code>`. `<ending>` is `done`, `failed`, `skipped`, `withdrawn`, `superseded`, `refused`, `expired` or `cut-short`; `unknown` for a status pocket doesn't know. Nothing the asker writes reaches the message but the session name and the item, which `ask` has checked. Give the full name your tell program takes, such as `<host>:<session>` for Cat Herder: `tell_names` (below) makes `ask` refuse a name your program can't use.

- **How it is delivered is your setting, not the asker's.** With `tell_command` set in your account's `~/.config/pocket/config` (an absolute path, below), pocket runs it as `<tell_command> <session> <message>` with no input, in your account's home, with `HOME` set to it and your account's `PATH` (the usual run path, with that home's `.local/bin` last). Pocket passes only `HOME`, `PATH` and the variables below. A tell program that needs another variable, such as `SSH_AUTH_SOCK`, must set it itself.

| Variable | What it holds |
|---|---|
| `USER`, `LOGNAME` | the account's own name from the user database |
| `LC_ALL` | the locale from the shell that ran `pocket ask` (or the later `ask` or `result` for a catch-up), when set |
| `TMPDIR` | the temporary folder from that same shell, when set |
| `POCKET_ID` | the entry's id |
| `POCKET_EXIT` | the exit code `result --wait` would end with |
| `POCKET_ENDING` | the ending word above |
| `POCKET_ITEM` | the item the entry was asked for |
| `POCKET_SESSION` | the session name |

If pocket cannot find the account's home, it leaves the tell for a later catch-up. See [Example tell programs](#example-tell-programs).

- **With no `tell_command`** (the default), pocket appends `<UTC time> <session> <message>` to `tells.log` in `state_dir`, readable only by you, and runs nothing. Whatever reads the file takes it from there.
- **Nothing the asker supplies runs.** The flag takes a name, never a command. No tap is needed to tell a session: the message is fixed, and what delivers it is yours.
- **What `ask` refuses:** a value that is not a session name (empty, a space, a quote, `;`, `$`, a newline or any control or hidden character, over 80 characters), and `--handoff` (pocket never learns how a handoff went). Each exits 2 and queues nothing. With `tell_names` set, a name that doesn't match it in full is refused the same way, and so is a `tell_names` that is not a valid pattern, in one line that names the key. The door has no `ask`. The name is checked again when the entry ends; one that fails the check, or a record left by an older pocket, is not told: `result` says `when-done: gave up: <reason>`. `tell_names` is checked only by `ask`, so changing it never stops a tell that is already queued.
- **Limits:** a `tell_command` is stopped after 60 seconds, and its redacted output is kept in `<id>.whendone.log` in the run folder. Past 64 KB the log is cut and ends with `[output cut at 64 KB]`.
- **With `--replaces`:** the new entry carries only its own `--when-done`. The replaced entry's session is told `superseded`.
- **In `result`:** an entry with the flag gets one more line: `when-done: not run yet`, `running`, `ran, exit N` or `stopped after N s` (a `tell_command`), `written to tells.log` or `could not write tells.log` (no `tell_command`), `gave up: <reason>` (a bad record), `gave up` (the waiter reached its deadline or an older claim has no reason) or `no result recorded`. A failing `tell_command` changes nothing else about the entry. When it exits with anything but 0, `ran, exit N` is followed by the last line of its output, as in `ran, exit 1: no such session`. The phone's reports don't show the line.
- **After a reboot:** the process waiting for the end is gone. The next `pocket ask` or `pocket result` (with or without `--wait`) from a shell tells the session if the entry has finished and was queued less than 4 hours, the run limit and a day ago (about 28 hours by default). A `pocket result <id> --wait` running when the entry finishes also starts the tell and returns without waiting for it. If you never run `pocket` again, it never does.
- **Gave up:** if the entry never reads as finished, pocket stops waiting 4 hours, the run limit and a minute after it was queued, and nothing tells the session later.
- **A known race:** a tap that starts the run just as the entry expires can tell the session `expired` while the run goes on.

**The tap log.** Each tap from the device that can change something (`run`, `skip`, `copy`, `lob`, `on` and `off`) adds one line to `taps.log` in `state_dir`, so you can look back at what was approved, when and from where. `pocket log [n]` prints the last `n` lines, 20 by default, newest last; with none yet it says `no taps logged yet` and exits 0. `n` is a whole number above zero, or the exit code is 2. The device can't call `log`, and `on` and `off` typed in a shell write nothing, nor do the verbs that only read.

```
2026-12-15T16:52:54Z run 1a2b3c4d 9f86d081884c started 203.0.113.9
```

- **The fields:** the time (UTC), the verb, the entry id, the first 12 characters of the entry's stored hash (as `show` prints it, not the hash the device sent), the outcome and the client address (the first field of `SSH_CLIENT`). A field that doesn't apply, or an id that isn't valid, is `-`. The command's text and output are never logged.
- **The outcome**, one word: `on`, `off`, `started`, `not-started` (Go was accepted but pocket couldn't start the command), `skipped`, `copied`, `stored` (a `lob` was kept), `copied-again` (a handoff copied before), `failed` (Skip or Copy could not be saved: the entry is still waiting and can be tapped again), `refused`, `already-<status>` (such as `already-done`), `busy` (another tap or a withdrawal holds the entry and hasn't finished), `expired`, `withdrawn`, `superseded`, `changed` (failed the fingerprint check), `hash-mismatch`, `no-entry` or `bad-request` (not an id or hash, or the wrong number of words).
- **A run is logged just before its command starts,** with `started`, so a run that is cut short is still in the log; `pocket result` says how it ended. Every other tap is logged just before its answer is sent, so a phone that has hung up by then still leaves one line.
- **Past 256 KB** the log is renamed `taps-rolled-<UTC time>.log`, such as `taps-rolled-2026-12-15T165254Z.log`, and a new `taps.log` starts. One rolled file is kept, and `pocket log` reads it, then `taps.log`; if the log rolls while it reads, it reads both again. Pocket makes `taps.log` readable only by you before it writes to it or rolls it, so the rolled file is too. A roll picks the rolled files it removes before it renames the log, so a tap stopped in the middle of its roll never removes a newer one another tap rolled meanwhile. A tap stopped for a minute or more can leave two until the next roll, and `pocket log` then reads the one with the later name. If `date` fails, there's no roll. Only that exact name counts: a file of yours such as `taps-rolled-mine.log` is never read or removed.
- **A tap never waits or fails because of the log.** If another tap is rolling it, the line goes on the end of `taps.log` and a later tap rolls it. The roll lock's name holds the minute (`taps.roll.<minutes since 1970>.lock`), so a lock left by a tap that died is out of the way within two minutes, without any tap removing another's lock to get past it. Rolls tidy away pocket's own lock and temp files once they are two or more minutes old: only empty regular files named exactly `taps.roll.<minute>.lock` or `taps.roll.<minute>.tmp.XXXXXX`. A file of yours that isn't empty, a symbolic link, or any other name, such as `taps.roll.20261217.backup`, is left alone. Before a line goes in, and before a roll, pocket checks that `taps.log` gives the group and others no permissions. If it does, pocket takes them off and checks again, so a file system that ignores permissions gets no line. A missing `taps.log` is made empty and checked the same way first, so there it stays empty. It looks only at the permission bits, not an access control list you added. If the log can't be written, isn't yours, can't be made private, or its path is not a regular file (a directory, a symbolic link, a FIFO), the line is skipped and the tap does exactly what it would have done, with the same exit code.
- **It is a record, not proof.** Any program running as you can edit or delete it.

**Say what you are approving.** Three optional `ask` options shape the notification and the card:

- **`--label`:** a short answer label such as `321a`: 1 to 12 letters, digits or `-`. It starts the title, before an arrow and `--does`, or `--why` when there is none.
- **`--does`:** one line of what the command does. It is the notification's title and the card's first line, with `--why` under it in bold, so two asks on one item never read alike. At most 200 bytes, like `--why`. Without it the title and card lead with `--why`, and `ask` says so on stderr.
- **`--mark`:** `release` (🚀, for a command that releases, deploys or pushes to a released `main`) or `spend` (💸, for one that spends money).

**A queued command starts in your home folder, not in the folder you queued it from.** Start a project's command with `cd`, as the example below does.

**The phone's card shows 60 characters of each line.** The card is two lines, `--does` then `--why` (or `--why` then what Go and Skip do), each cut at 60 characters, so the default menu fits on one iPhone screen. Over that, `ask` still queues and says on stderr which line the card cuts. Full command and `pocket show` have both whole.

**Full command (`full <id>`) adds pocket's own lines around the command; `pocket show` and the card don't.** They state what pocket found and never call a command safe or risky.

- **Above the command,** right under the asker's words: its lines and bytes, such as `3 lines · 214 bytes`. Each newline ends a line, text after the last newline is one more, and blank lines at the end count.
- **Under it:** `end of command · fingerprint` and the first 12 characters of the hash `pocket show` prints, so you can match the phone with the Mac.
- **Then, only when there is something to say:** `network:` and the network commands the text names, from `curl`, `wget`, `ssh`, `scp`, `sftp`, `rsync`, `nc`, `ncat`, `socat`, `telnet` and `ftp` (a word matches when it is the name or ends in `/name`), and `pipes into sh` when a `|` or `|&` leads to `sh`, `bash` or `zsh`: also with a path, after `NAME=value` or a redirection, and after `sudo`, `env`, `command`, `exec` or `nohup` and their options. Only the command right after the `|` counts: once it ends at `;`, `&&`, `||`, `&`, `)` or a new line, a shell named later does not. A `|` or `||` inside a quoted value, as in `env A='x||y' sh`, doesn't end it.
- **Words are matched, not parsed.** For `network:`, a name inside quotes or after `=` counts too. Capitals count as the disk reads them: a Mac runs `CURL` as `curl`. A script, `bash -c`, `eval` or `bash <(curl …)` can hide what it runs, and the footer can't see into it. Nor does it see a shell started by another command, such as `xargs`, `time`, `nice`, `doas` or `sudo -s`, inside a group where the shell isn't the first word, such as `(cd /tmp && sh)`, or named by a variable or `$(…)`. A `|` inside quotes, in a comment, a heredoc or a `case` or `[[ ]]` pattern counts too; an escaped `\|` does not. An odd quote in a heredoc, in `$'…'` or in quotes nested inside a quoted `$(…)` can hide what follows it, or show it wrongly. A space in a value joined to its option, as in `sudo -p'go sh' cat` or `sudo --prompt='a b' bash`, can show a shell wrongly or hide one.
- **Text that imitates these lines** comes after the real counts line and before the real footer, and the counts cover it. If what you read doesn't add up to the count above the command, read it again. The count is of the text's lines, not the rows a long line wraps into on the phone.

```bash
pocket ask --item release-tackroom --who mac:build-bot --label 321a \
  --why "release tackroom 0.1.0" --does "Tags v0.1.0 (private)." --mark release <<'CMD'
cd ~/proj/tackroom && make release
CMD
```

The title reads `🚀 321a → Tags v0.1.0 (private).`, and the first line under it `release tackroom 0.1.0`. A `--does` or `--why` over 80 characters is cut in the title at a word boundary; Full command and `pocket show` have it whole.

**A handoff hands you a command to run yourself.** `pocket ask --handoff`, with the other `ask` options, queues a command that Go never runs: use it for one the never-queue list refuses, or one that asks for a password.

- **On the phone:** its card offers Copy and open terminal, and Skip. Copy reads the command over ssh (`copy <id>`), puts it on the device's clipboard and opens the terminal app (`handoff_app`, Termius by default); you paste and run it there. The copied text ends without a newline or blank last lines, so its last line waits for your Return.
- **Folder:** add `--cwd <absolute dir>` to a handoff to store the conditional form below, with spaces and single quotes in the folder quoted safely; without it the text is unchanged. The folder is on the asker's computer: select that computer in your terminal app before pasting. The option needs `--handoff` and a nonempty absolute path without control or hidden characters; the wrapper and command together must fit the 2000-byte limit.
- **Shell syntax:** a command that carries a folder must be valid bash on its own; zsh-only syntax cannot carry a folder. Pocket checks the original command and its folder wrapper with `bash -n`. Exit 64 means a syntax check or the comment rule below refused the command: nothing was queued, and stderr has one explanatory line. Without a folder, these syntax checks do not apply.
- **Comments with `--cwd`:** A word-start `#` is refused, even in quotes, because bash and interactive zsh read comments differently. Drop the comment or omit `--cwd`. A `#` inside a word, such as `a#b`, `$#`, `${#x}` or a URL fragment, is allowed.
- **The push carries no command:** only the id and the card's lines, as for any ask. The command comes over ssh when you tap Copy.
- **Checks:** every `ask` check but the never-queue list still applies: a control character, an invisible or direction-changing Unicode character, a gap wider than 40 columns in a line, or text that looks like a secret is refused, not handed off.
- **Copy again:** the first Copy must be within 4 hours. After that, a handoff can be copied again until withdrawn, with no time limit. Its card and Full command say `Copied before at HH:MM`, using the first copy's time. Repeat Copy prints that line on stderr and only the command text on stdout. Go never runs it; Skip ends a pending handoff and reports a copied handoff's status.

```text
if builtin cd '<dir>'; then
<command>
fi
```

**A queued command can be taken back or replaced while it still waits.** A tap on the old notification then runs nothing and says which happened.

- **Withdraw:** `pocket withdraw <id> --who <who> [<why>]`, with the `--who` that queued it; another `--who` exits 1. A handoff can also be withdrawn after Copy; later copies refuse with the withdrawn message.
- **Replace:** `pocket ask --replaces <id>`, with the other `ask` options, queues the new command and ends the old one. The `--who` must match here too: a mismatch exits 1 and nothing changes.
- **Too late:** if the old entry already ran, was skipped, expired, or was withdrawn or replaced, both print one line and exit 1, and nothing is queued or changed. Replace also refuses a handoff that has been copied.
- **Never implied:** an `ask` without `--replaces` leaves earlier entries waiting.

A run limits its time (`run_limit`, 120 seconds by default) and its output, and nothing else: raw output is cut at 8 MB and the kept output at 64 KB. Files the command writes are not limited. A process that outlives the run must send its output somewhere else, since pocket stops reading about a second after the command ends.

**A run stopped at the limit is not finished.** The report on the device and `pocket result` both say so, and with `notify` set a notification does too. Run it from a terminal. For commands that need longer, raise `run_limit` in the config (`POCKET_RUN_LIMIT` sets it too; `PHONE_RUN_LIMIT` is the old name and still works).

`pocket where` says whether you are likely at the computer or on the phone: one line, `phone`, `here` or `unknown`, then why. It reads the `on` flag (counted for 4 hours) and, on a Mac, how long the keyboard and mouse have been idle. With the flag on, input in the last 60 seconds still means `here`; with no flag, 5 minutes idle means `phone`.

### Example tell programs

To use the desktop notification example, save it as a Bash script starting with `#!/usr/bin/env bash`, make it executable, and set `tell_command` to its absolute path.

Show a desktop notification on a Mac.

```bash
# Example: pocket does not install or run this by default
/usr/bin/osascript - "$1" "$2" <<'APPLESCRIPT'
on run argv
  display notification (item 2 of argv) with title (item 1 of argv)
end run
APPLESCRIPT
```

Send a status message to a Cat Herder session with [tell-meow](../examples/tell-meow). The installer copies it to `~/.local/share/pocket/tell-meow`, ready to enable with `./install.sh --tell-meow <queue folder>`. To turn it off, delete the `tell_command` line in `~/.config/pocket/config`. Delete the `tell_names` line too, or `ask` goes on refusing names it doesn't match. Follow the [setup instructions](../examples/README.md).

## Config

**`~/.config/pocket/config` holds `key=value` lines.**
- **Never run:** It is read line by line and never run as a script.
- **Format:** Lines starting with `#` and blank lines are skipped, spaces around `=` are trimmed, and there is no quoting: the value runs to the end of the line, trailing spaces included.
- **Defaults:** A missing file means every default.
- **Unknown keys:** A key this pocket doesn't know, such as a newer pocket's setting, is skipped with a warning on stderr naming its line, each time the file is read, and the rest still loads; a misspelt key is skipped the same way, so read that warning.

- `state_dir` (default `~/.local/state/pocket`): where the flag, the queue and the tap log live. A leading `~/` is your home folder; nothing else is expanded
- `run_limit` (default `120`): seconds a command may run
- `kill_grace` (default `5`): seconds between asking it to stop and killing it
- `notify` (default `none`): `none`, or `command` or `pushover` to be told about a new entry
- `notify_host` (default empty): the ssh host that sends the notification. `command` needs one; `pushover` sends from this computer without one
- `notify_command` (default empty): absolute path, on that host, of a program that takes six arguments: title, message, priority, url, url title and `html`
- `scratch_prefixes` (default `/private/tmp/claude-<uid>/ /tmp/claude-<uid>/`): temp folders where a queued recursive `rm` is allowed, separated by spaces; left empty, no folder counts as scratch, so every queued recursive `rm` is refused
- `shortcut_name` (default `Pocket`): the name of your shortcut: letters, digits, space, `_` and `-`
- `attach_command` (default `tmux attach -t`): command prefix the Attach shortcut copies before its session input; use your own attach wrapper if needed
- `attach_app` (default `com.apple.Terminal`): bundle identifier for the terminal app that Attach opens; the default is the Mac's own Terminal, which suits Attach opened on a Mac; set this to your iPhone or iPad terminal's bundle identifier before building for that device
- `handoff_app` (default `com.crystalnix.ServerAuditor`, Termius): bundle identifier for the terminal app a handoff's Copy opens on the phone: Termius, unlike Attach's default, because a handoff is run on the phone
- `push_backend` (default `pushover`): `pushover`, or `none` to make `pocket push` send nothing
- `push_user_key_command` (default empty): a command that prints your Pushover user key: an absolute path, then its arguments
- `push_app_token_command` (default empty): the same, for your Pushover application token
- `tell_command` (default empty): absolute path of a program that takes a session name and a message, to deliver what `--when-done` tells. With none, pocket appends the message to `tells.log` in `state_dir`. Only that file sets it: the environment (`POCKET_TELL_COMMAND`), a file `POCKET_CONFIG` names and the folder `HOME` names do not, so whoever runs `pocket ask` can't pick the program.
- `tell_names` (default empty): an extended regular expression that a `--when-done` name must match in full, such as `[A-Za-z0-9._-]+:[A-Za-z0-9._-]+|planner`; empty means no check. `ask` refuses a name that doesn't match, or a pattern that isn't valid, with exit 2 before anything is queued, and never runs the tell program to find out. `./install.sh --tell-meow` writes a pattern for Cat Herder's names and leaves one you wrote alone.
- `read_before_go` (default `off`): the first menu offers Go, Skip, Full command. With `on`, it offers Full command, Skip and shows Go only after Full command. After a change, make and import the shortcut again.
- `send_address` (no default): the private address or name of this computer for `shortcut make --send`. Every address the name resolves to must be private and belong to this computer. Link-local addresses and wildcards are refused.
- `lob` (default `off`): `on` lets the device store text with `lob txt`; anything but `on` or `off` is a bad config
- `lob_keep_days` (default `14`): a whole number from 1 to 365; each arriving `lob txt` removes the lobs older than this many days; anything else is a bad config

Each key can also be set by an environment variable: `POCKET_` and the key in capitals, such as `POCKET_STATE_DIR`. The environment beats the file. `POCKET_CONFIG` names another file.

The config file, the deny file and the hosts file must belong to you and must not be writable by group or others. A bad config refuses every verb with exit 2 and says why, except `where`, which answers `unknown bad config`.

Every verb that reads or writes queue entries, plus `on`, `off`, `log`, `lob` and `shortcut`, checks `state_dir` and its `run` directory before use. A symbolic link, another owner, or a non-directory path causes exit 2 with one reason line. Parent directories are not checked.

## The never-queue list

pocket refuses some commands even if you would approve them, both when they are queued and again before they run:

- a forced `git push`, or a push that deletes `main` or `master` (a `--prune` push counts when it names no branch or has `--all`);
- a git alias, a remote's push refspec or its mirror mode set by `git -c`, `--config-env`, `git config` or `GIT_CONFIG_*`, whatever the value (reading such a key and any `GIT_CONFIG_PARAMETERS` are refused too), since any of them can turn a command into a forced push; `git send-pack` counts as a push;
- a push with a `{a,b}` word over 300 characters, which is too long to check;
- a recursive `rm` outside the scratch folders (a path with `*`, `?` or `[` counts as outside, and so does one that leads outside through a link, or one pocket cannot resolve);
- `sudo`;
- a command that stops for a typed password: `security unlock-keychain` (even with `-p`, which would store the password), `passwd`, `su`, and `ssh-add` loading keys with no key file. `ssh-add -d`, `-l`, `-L` and `-D` are queued, and so is a named key file, even one with a passphrase; lock and unlock flags (`-x` and `-X`, including clusters such as `-dx`) are refused, with or without a key file;
- anything naming `~/.claude` (Claude Code's own settings folder), including `.claude`, `../.claude`, `~+/.claude` or `~<user>/.claude`: a run starts in your home folder, so a project's `.claude` named that way is refused too, though `docs/.claude` is queued;
- anything naming another file in your home folder that decides what later commands may do, spelled any of the same ways: `.claude.json` and its backups, `.config/pocket`, SSH's `authorized_keys`, `authorized_keys2`, `rc`, `environment` and `config` in `.ssh`, and your shell's startup files (`.zshrc`, `.bashrc`, `.profile` and the like). A run starts in your home folder, so a project file of the same name written that way is refused too. A config or deny file you moved elsewhere has no such protection;
- `op` (the 1Password CLI), which asks for approval at the computer;
- `rm -rf /` or your home folder, `mkfs`, `diskutil` erase commands, `dd if=`, and `chmod -R 777 /`.

A command continued over several lines is read both joined and line by line, and is refused if either reading is.

Add your own in `~/.config/pocket/deny`, one entry a line. An entry with no wildcard must match a command exactly. A trailing `*` matches any command whose text starts with what comes before it, and `:*` is the same written as Claude Code writes it: `curl:*` and `curl*` both refuse `curl` and `curlie`, while `curl *` refuses `curl` with arguments only. Command names are compared in lower case, yours included, since a Mac's disk finds `/bin/rm` for `RM`.

The list is a backstop. It reads only the queued text, not settings from files or a command's input. A script, a Makefile target or `bash -c "..."` gets past any text filter, so **read the whole command before you tap Go**. pocket also refuses text that looks like it holds a secret (in the command, `--why`, `--does` or `--label`; a bare 40-character commit hash counts, so shorten it), control characters, invisible or direction-changing characters, long runs of blank lines, and a gap wider than 40 columns in a line (a tab counts as 8), in the command, `--why` or `--does`. The secrets it looks for include Slack, 1Password, GitHub, GitLab and AWS tokens, and private key blocks.

It also does not work out what the shell fills in as the command runs. pocket does not see a branch or `git` held in a variable or `$(...)`, though it refuses a `--prune` push whose branches are all variables. Nor does it see inside a `{a,b}` word over 300 characters outside a push, or one with a quoted space in it.
