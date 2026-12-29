# Changelog

## 1.2.0 (2026-12-29)

**Your shortcuts:** nothing to do.

### Installing and upgrading

- Installs and upgrades now come from a `stable` branch, which moves only when a release is made. The commands are shorter, and the Claude Code plugin installs with one.
- If you installed the plugin before 1.2.0, it follows `main`. To move it to releases, remove the marketplace and install again: [Upgrade](docs/install.md#upgrade) has the two commands.

### Setting up the phone

- `pocket shortcut make --send` gives you a link that downloads the shortcut straight to your phone, so you don't need AirDrop. Pocket prints the link, and pushes it to your phone if notifications are set up. It works for Attach and Lob too. The link works for one download, for up to 15 minutes, inside your own network. First set `send_address` in `~/.config/pocket/config`.

### Sending text to your computer

- Lob, a new shortcut, sends text or a screenshot's words from your phone to your computer and gives back a short receipt, such as `lob 1a2b3c4d`, to paste into a chat. `pocket lob show <id>` prints the text. It is off until you set `lob=on`; then make the shortcut with `pocket shortcut make lob`.
- Each new text removes the ones older than 14 days, or the number of days you set in `lob_keep_days`. With no new text, old ones stay: `pocket lob clear --all` removes them all.
- The Pocket skill tells an agent how to read a receipt, and to treat the text as data, not instructions.

### Approving from the phone

- Set `read_before_go=on` and the phone shows the full command before it offers Go. Off by default. After you change it, make and import the Pocket shortcut again. It changes the menu only: the computer can't tell whether you read the text.
- A Go tap checks the request's text with fewer steps, so the phone waits a little less.

### Queueing from a session

- `pocket ask --when-done` can refuse a session name your tell program can't use: set `tell_names` to the pattern a name must match. `./install.sh --tell-meow <queue folder>` writes one for Cat Herder's names if you have none.
- When a tell program fails, `pocket result` shows the last line it printed.

## 1.1.0 (2026-12-23)

**Your shortcuts:** nothing to do.

### Queueing from a session

- `./install.sh --tell-meow <queue folder>` sets up delivery of `--when-done` messages to Cat Herder sessions. Every install now copies the `tell-meow` program to `~/.local/share/pocket`, and it does nothing until you turn it on.
- A tell program now gets a clean environment: `HOME`, `PATH` and the variables the reference lists, nothing else from the shell that asked. One that needs more, such as `SSH_AUTH_SOCK`, must set it itself.
- When pocket gives up on telling a session because its record is bad, `pocket result` says why.
- The Pocket skill tells an agent to wait for a result with `pocket result <id> --wait 100`, repeated until the entry ends.
- On macOS's built-in bash, `pocket ask` no longer prints a stray `setpgid` line before the id.

## 1.0.4 (2026-12-22)

**Your shortcuts:** nothing to do.

### Approving from the phone

- The tap log keeps its line when the phone hangs up before the answer arrives.
- If pocket can't save a Skip or Copy, the tap log says `failed` and the entry is still waiting, so you can tap again.
- Full command's `pipes into sh` line now sees a shell that follows a quoted value holding `|` or `||`, as in `env A='x||y' sh`, reads a quoted redirect target whole, and no longer counts a shell that follows `>file||`.

### Queueing from a session

- A `--when-done` tell program now runs in your account's home, with `HOME` and `PATH` taken from it, whatever `HOME` the session that asked had.
- `pocket result <id> --wait` now also sends a `--when-done` message that was missed, once the entry finishes.
- An optional example, `examples/tell-meow`, delivers `--when-done` messages to Cat Herder sessions. Pocket doesn't install or run it by default.

## 1.0.3 (2026-12-19)

**Your shortcuts:** nothing to do.

### Approving from the phone

- Full command shows pocket's counts right above the command, and under it a footer: the network commands it names, a pipe into a shell, and the start of the hash `pocket show` prints. These lines state what pocket found and never call a command safe or risky.
- A recursive `rm` in a scratch folder is judged by where its path leads: one that reaches outside the scratch folders through a link is refused, at ask and again at Go.
- An empty `scratch_prefixes` in your config file now means no folder counts as scratch, so a recursive `rm` is refused, not let through as scratch.
- Each tap that can change something (Go, Skip, Copy, on and off) adds a line to `taps.log`, and `pocket log [n]` prints the last ones.

### Queueing from a session

- `pocket result <id> --wait [seconds]` waits until the entry has finished, then prints the result and exits with a code a script can use.
- `pocket ask --when-done <session>` tells that session when the entry has finished, so it needn't poll. Pocket delivers the message with the `tell_command` program set in your own config file, or adds a line to `tells.log` when none is set. The Pocket skill shows it.

### Docs

- Reference says what the never-queue list can't see: it reads only the queued text, not settings from files or a command's input.

### Contributing

- CONTRIBUTING gives the merge order: ready pull requests merge before a release, pull requests that change the same files stack, and a branch rebases when `main` moves.

## 1.0.2 (2026-12-18)

**Your shortcuts:** nothing to do.

### Approving from the phone

- pocket refuses a command, `--why` or `--does` with a gap wider than 40 columns, so the end of a line can't be pushed out of view.
- The files a queued command may not change now also include Claude Code's settings file, pocket's own settings, SSH keys and their settings, and shell startup files. pocket refuses them at ask and again at Go.
- A run's kept output, the push record and notification errors drop characters that move the cursor or reorder text.

### Setup

- The install and upgrade steps take the latest release, not the newest code on `main`.

## 1.0.1 (2026-12-15)

**Your shortcuts:** nothing to do.

### Approving from the phone

- pocket refuses more commands that could read differently from what they do: more kinds of blank or invisible characters, and refused commands split over several lines or typed in capitals.
- The list of commands pocket never runs now also covers git settings that can turn a command into a forced push, `git send-pack`, and more ways to name Claude Code's settings folder. A project's own `.claude` named from your home folder is refused too.
- A recursive `rm` in a scratch folder is refused when its path has a `*`, `?` or `[`. Name the folder instead.
- An approved command runs with your usual file permissions and language settings, not pocket's own stricter ones.
- A command that finishes just as it reaches the run limit keeps its own exit code, instead of being reported as stopped.
- `pocket result`, and the result after Go, drop control characters from a command's output, as Full command already did.
- When a tap is refused, the phone shows one plain sentence, without a list of pocket's verbs.

### Hand-offs

- A copied hand-off no longer ends with a newline or blank lines, so pasting it into a terminal waits for your Return.

### Setup

- `pocket key add` refuses to install a key when pocket's own path holds a space or another character the login shell could misread. Before, it wrote a key line that could not work.

### Docs

- docs/reference.md says what the hash sent with Go checks: the text the shortcut read when it opened. Read the command in Full command before you tap Go.
- CONTRIBUTING.md says how to pick up an issue, suggest another way, and keep a branch up to date.

## 1.0.0 (2026-12-14)

**Your shortcuts:** nothing to do.

### Approving from the phone

- pocket refuses a queued command whose text changed after it was sent, and the docs say exactly what is checked.
- On a stock Mac, `pocket ask` piped to a reader that stops early no longer puts stray text into the notification or into `pocket result`.

### Upgrading

- `pocket version` says which pocket is installed, and docs/install.md says how to upgrade and when to remake a shortcut.
- Commands still waiting when you upgrade, and hand-offs already copied, are refused as queued by an older pocket: ask the session to send them again.

### Docs

- The README shows pocket working first, then how to install it: the pocket command, then the Claude Code plugin.
- The README's pictures show today's card, with a new one of the Full command view.
- The README's picture steps sit in two equal columns.
- The README credits the logo with imagegen's tile.

## 0.2.5 (2026-12-13)

**Your shortcuts:** nothing to do.

### Approving from the phone

- A second Go or Skip tap on a request reports its status with exit 0, instead of making a run that finished cleanly look failed.
- A tap that arrives while a session is replacing or withdrawing a request no longer says "Already handled" when nothing ran. It says the request is being withdrawn or replaced, and to tap again for its status.
- `ssh-add -d` with no key file can be queued. Commands that lock or unlock the agent (`-x`, `-X`, also inside combined flags) are refused.

### Hand-offs

- A hand-off can carry its folder with `--cwd <absolute dir>`: the copied command runs only if `cd` into that folder succeeds. With `--cwd`, a command holding a `#` comment is refused (exit 64), because bash and an interactive zsh read comments differently.
- After its first Copy, a hand-off can be copied again until it's withdrawn, and the asking session can withdraw it after a copy.

### Docs

- New: what to check when the phone can't connect (network, wake and ssh), when to retry, and checking the request's status if the connection drops after Go.

## 0.2.4 (2026-12-13)

**Your shortcuts:** nothing to do.

### Approving from the phone

- On macOS, phone approvals work again. 0.2.3's door check read `sshd-session`'s rewritten process title, so it never recognised sshd on a Mac and refused every approval; it now reads the process name, which the title rewrite doesn't change.

## 0.2.3 (2026-12-13)

**Your shortcuts:** nothing to do.

### Approving from the phone

- The phone's ssh entry point is checked: phone-only commands run only when called with `--door` and with a root-owned `sshd` above them, and installed entry points ignore Bash startup overrides. After upgrading, run `pocket key add` again for each device on each computer: it updates the device's older key line to `pocket --door`, keeping its options, and saves a backup of `authorized_keys` first.
- pocket refuses a state folder that is a link or belongs to another user.

### Runs

- A run left at `running` after pocket was stopped now says its outcome is unknown once its start plus its run limit and grace period has passed. It still reads `running` on disk, and pocket never reruns it.

## 0.2.2 (2026-12-11)

**Your shortcuts:** nothing to do.

### Safety of an approval

- `pocket ask` refuses `--why` and `--does` text holding an invisible or direction-changing character, so a card can't read differently from what was written. `pocket withdraw` refuses it in its reason too. An entry queued before this shows "(hidden characters removed)" instead. The same check on the command now also catches soft hyphens, Hangul fillers and tag characters.
- `pocket push` with `html` accepts only `http://` and `https://` links in the message, and refuses the text `shortcuts:` anywhere in it. Give a `shortcuts://` link as the URL, where its session name is checked. In the push for an ask, `shortcuts:` in the asker's name or the why is broken up, so it can't become a link.
- `pocket key add` changes nothing when `authorized_keys` already holds the key on a line that may let it do more than approve, and names the line to remove. It does the same when the key is on a line it can't read. When that file doesn't end in a newline, the new key goes on its own line instead of being joined to the last one.
- A run that is interrupted no longer leaves its raw output, from before secrets are blanked, on disk. If pocket can't prepare a run, it doesn't start the command and says so.
- Fixed: an ask whose output was cut short (`2>&1 | head -1`) could be queued without its notification being sent.

### Docs

- The setup steps now tell you to make the config folder before the hosts file. Uninstall also covers the shortcut, the plugin and the key backups.
- The docs say that the card's lines are the asker's own words, not checked against the command, and that pocket never runs a handoff: you copy it and run it in a terminal.
- Reference lists the `handed` status.
- The plugin's skill offers a handoff only when the never-queue list refuses a command, not for a wrong option or a secret.

### Contributing

- Each commit in a pull request needs a sign-off (DCO). CONTRIBUTING.md says how, and a check on each pull request looks for it.

## 0.2.1 (2026-12-04)

**Your shortcuts:** make Pocket again ([how](docs/install.md#upgrade)).

- New: `pocket ask --handoff` queues a command Go never runs, for one the never-queue list refuses or one that asks for a password. Its card offers Copy and open terminal: the phone copies the command over ssh and opens your terminal app (`handoff_app`, Termius by default). A Shortcut from before handoffs that taps Go on one now hears that it needs the current Shortcut, and a handoff's push says so too.
- New: `pocket shortcut make attach` builds and signs an Attach Shortcut that copies your attach command and a session name to the clipboard and opens your terminal app. It keeps only letters, digits and `. _ : -` of a session name, and `pocket push` refuses an Attach link holding anything else.
- The phone now shows one popup with a two-line card, what the ask does and why, and Go, Skip and Full command, on iPhone and iPad alike; Full command shows the command. Pass `--does` so two asks never read alike, and make the shortcut again to get it.
- Fixed: the built Shortcut's handoff step opened in the Shortcuts editor as "[no value]" and stopped every ask. It now reads the answer as Text, as the Shortcuts app writes such a step.
- A config key this pocket doesn't know, such as a newer pocket's setting, now prints one warning and is skipped, so the rest of the config loads.
- The README is now a short front page with captures of a notification, and the full steps moved to pages under docs/: Install, Your phone, Notifications, Reference, Attach to a session, Where this holds and a roadmap.
- Setup now makes the shortcut before adding the device's key, says where the device shows its key and how to move it to the computer, lists what pocket needs, starts from a clone, ends with notifications and a test ask, and says how to shut out a lost device or uninstall pocket.
- The docs now say the card shows what the ask does and why, with the command under Full command, and give one notification title rule everywhere, the plugin's skill included.
- Reference explains every verb, `ask`'s options, limits, exit codes and result statuses, and the deny file's wildcards. Notifications links Pushover's app, dashboard and app registration, shows a key setup that needs no extra tool, and recommends five Pushover settings.
- "Where this holds" says what Pocket guards, and what it doesn't, under Claude Code's permission modes, Codex, a plain script and cron.
- The README links a neckbeard report on Pocket's Claude Code plugin, with its badge last in the badge row.

## 0.2.0 (2026-11-30)

**Your shortcuts:** nothing to do.

- pocket now refuses a command that would stop for a typed password: `security unlock-keychain`, `passwd`, `su`, and `ssh-add` loading keys with no key file. `ssh-add -d`, `-l`, `-L` and `-D` are queued; lock and unlock flags (`-x` and `-X`, including clusters) are refused even with a key file.
- pocket now also refuses a queued command holding a GitHub `gho_`, `ghu_`, `ghs_`, `ghr_` or `github_pat_` token, a GitLab `glpat-` token or an AWS `AKIA` key id, and hides these in the output it keeps.
- The never-queue list now reads a command continued over several lines with a trailing backslash as one command, so a split delete of main is refused.
- The never-queue list now refuses a prune push that names no branch and a push with a brace word over 300 characters. A push option written as `-odeploy` is no longer refused.
- `pocket ask` and `pocket push` now accept many long file paths they once refused as secrets. A long run of letters, digits and slashes passes only when it starts with `/` (or `NAME=/`), no part reaches 40 characters, and it holds no `+` or other `=`.
- A queued command stopped at the run limit now says it is not finished: `pocket result` and the report on the device tell you to run it from a terminal, and with `notify` set a notification does too.
- Opening an entry that already ran or was skipped now says when and how it ended, with the first lines of output, instead of showing the same card as a waiting one.
- `pocket show` and `pocket result` stay quiet when what reads them stops early, such as `head -1`.
- The README says how to set up an iPad: its own key, getting the shortcut there, a test tap and where notifications go. It also shows CI, license, release and CodeQL badges.
- The repo now says how to contribute and how to report a security problem, has issue forms, and runs its tests on pull requests.
- `make help` lists the targets. For development only: `make check` and `make release` move to dev.mk, which the published copy leaves out.

## 0.1.8 (2026-11-29)

**Your shortcuts:** nothing to do.

- New: `pocket push` sends a Pushover notification. It reads your Pushover keys from commands you set in the config (a password manager's lookup, for example), never from the config file, and never prints them.
- With `notify=pushover`, `pocket ask` sends its approval notification the same way, so the notify host needs no script of its own.

## 0.1.7 (2026-11-29)

**Your shortcuts:** nothing to do.

- A session can now withdraw a command it queued for your phone, or replace it with a newer one. Tapping the old notification then runs nothing and says it was withdrawn or replaced.
- The approval notification now leads with the command's reason, with an optional answer label and a 🚀 or 💸 mark, then an optional bold line saying what the command does. pocket now refuses a `--why` that looks like it holds a secret, and a full 40-character commit hash counts as one, so give the 12-character form.
- When a push fails, pocket now hides secret-like text in the error it shows and records, as it already did for the rest of its output.
- For development only: `make check` also runs gitleaks, actionlint, zizmor, Bandit and pip-audit, each pinned and checked before use, and CI runs them. They change nothing installed.

## 0.1.6 (2026-11-29)

**Your shortcuts:** nothing to do.

- A tap on an old, expired or missing request shows one sentence, without the list of verbs under it.
- `pocket shortcut make` ends with an `open in Finder: file://` line for its output folder, and `--reveal` shows the signed file in Finder on macOS.
- The README's phone steps say to tap Always Allow when iOS asks "Allow Pocket to output 1 text item?", and to delete earlier copies of the shortcut after importing the new one.
- The README's Home Screen icon steps say to switch the control from icon to picture before choosing the image.
- For development only: `make check` runs ShellCheck against a recorded baseline, and CI runs it before the tests. Nothing installed changes.

## 0.1.5 (2026-11-29)

**Your shortcuts:** nothing to do.

- Install Pocket with `make install` (`make install FORCE=1` replaces a phone that is not Pocket's wrapper). Without make, `./install.sh` still does the same.

## 0.1.4 (2026-11-29)

**Your shortcuts:** nothing to do.

- `pocket shortcut make` gives the shortcut a dark blue tile with a check and writes Pocket-icon.png for a Home Screen icon.

## 0.1.3 (2026-11-29)

**Your shortcuts:** nothing to do.

- The push card is three plain lines: the action in bold, who and item, and the reason in grey, with no italics or colour on the action.

## 0.1.2 (2026-11-29)

**Your shortcuts:** nothing to do.

- A tap that finds nothing to run, an expired request or an already handled one now says so in a plain sentence. The expired notice from `card`, `hash`, `text` and `show` moved from stdout to stderr.

## 0.1.0 (2026-11-29)

**Your shortcuts:** nothing to do.

- First release: `pocket`, the run queue you approve from your phone and the one door the device's ssh key opens, with a config file, a deny file, `pocket key add` and an installer.
- An existing ssh key line that names `phone` keeps working, and the `PHONE_*` variables are still read during 0.1.x.
- `pocket where` says whether you are likely on your phone, and an optional Claude Code plugin adds a skill and a hint from it.
- The queued-command push is now an HTML card whose first line reads "▶ Tap Go to run it, or Skip.". `notify_command` now gets six arguments, the sixth `html`; nothing breaks today.
