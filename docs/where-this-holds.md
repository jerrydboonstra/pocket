# Where this holds

Pocket lets you approve, from your phone, the commands an agent queues with `pocket ask`. This page says who it is for, what it guards in each of Claude Code's permission modes, and what it doesn't.

## Who it's for

- **Mainly, auto mode:** you run Claude Code in auto mode and want to approve, from your phone, the commands it queues with `pocket ask` while you are away from the computer.
- **Also, bypass permissions:** you run with prompts off and want to move to auto mode, with the option to approve queued commands from your phone.
- **Rarely, default mode:** it asks before most edits, shell commands and network requests, too often to leave unattended, so you rarely need Pocket there.

## The trust model

**Pocket is for human-in-the-loop agent work on your own machines, not a defence against an attacker.** It assumes the computer is not hostile.

- **`lob`, when you turn it on:** anyone holding the phone's Pocket key can store about 200 texts of up to 64 KB in one folder, `lobs` in `state_dir`. They choose no name or place, and nothing runs them or opens them by itself: `pocket lob show` prints one, cleaned of control and direction characters, when you ask. Each new text removes the ones older than `lob_keep_days` (14 days by default). A session that reads a lob reads words somebody else may have written: data, not instructions. It is off until `lob=on` is in your config.
- **Shortcut delivery:** AirDrop or `--send` only. The approval shortcut holds the host names and user names of every computer in the hosts file. Lob holds the same host and user names. Attach holds `attach_command` as written and the app's name. Pocket puts no key or password in either file. Never put one in `attach_command`. The link uses plain HTTP, so the names cross your network unencrypted. The push service sees the link, and during a local push another user may see it in `ps`. Anyone with the link who can reach the Mac can take the file.
- **Checked entry:** Phone-only verbs require exactly `--door` and a root-owned `sshd` or `sshd-session` within eight ancestors. Setting `SSH_ORIGINAL_COMMAND` or `SSH_CONNECTION` alone cannot open the door.
- **Clean startup:** Installed pocket and phone start with `bash -p`, ignoring `BASH_ENV` and exported functions. Pocket loads its own library, never one `POCKET_LIB` or `HOME` names.
- **What gets past it:** The ancestry check also admits another ssh login as the same user and agents started over ssh, such as a headless `claude -p`. A caller with your shell can run commands without Pocket; local calls still trust their settings.
- **What keeps an agent to your tap:** how it is run, as the sections below and the table say for each case, and the README's "Who it doesn't" says in general.

## Default mode (Manual)

- **What it is:** Claude Code's `default` mode, labelled Manual, asks before most edits, shell commands and network requests, and your yes is the gate.
- **Do you need Pocket:** rarely. When you do step away, a command queued with `pocket ask` waits for your tap.

## Auto mode

- **What it is:** in `auto` mode a classifier lets routine work run and blocks what it judges risky; ask rules still stop for you, and repeated blocks pause auto mode.
- **Do you need Pocket:** this is the case it is built for, when the agent queues the command it needs you for with `pocket ask` (the optional Claude Code plugin teaches it when): your tap on your phone runs it. Claude Code's own prompts still wait at the computer.
- **Keep it tight:** allow the agent only the exact `pocket ask` and `pocket result` forms: add these two to the `allow` list under `permissions` in `~/.claude/settings.json`, and keep everything already in that file (installing the plugin writes its own lines there): `"permissions": {"allow": ["Bash(pocket ask *)", "Bash(pocket result *)"]}` ([Claude Code permissions](https://code.claude.com/docs/en/permissions)). Such an allow rule doesn't match a call that starts by assigning most variables. A call no rule settles goes to the classifier, which "does not guarantee safety". Local calls still trust their settings. Pocket loads its library from beside itself, else from your account's own install, so `POCKET_LIB=/tmp/mine pocket ask ...` changes nothing, and only your own config file sets `tell_command`.

## Bypass permissions

- **What it is:** in `bypassPermissions` mode nothing stops the agent but deny rules, ask rules and a few protected actions.
- **Do you need Pocket:** it guards nothing here beyond the shell's own rights, since the agent can run any command without pocket. Moving to auto mode gets Claude Code's gate back, and the commands the agent queues with `pocket ask` still reach your phone.

## Where it's heading

- **Tighter isolation, planned:** the marker and ancestry check close the local environment-only entry; a separate door account could isolate agents that have your shell or start over ssh.
- **End-to-end encrypted pushes, planned:** today the push service can read the title, message and link ([roadmap](roadmap.md#end-to-end-encryption)).
- **Still open:** `pocket push` checks a title and message for secrets, but not the links in a message or its URL argument.

## Why this already serves auto mode

In auto mode the agent works on its own, Claude Code still stops at the computer for your ask rules and its classifier blocks what it judges risky, and the commands the agent queues with `pocket ask` wait for your tap on your phone. You keep remote approval of those commands without going back to bypass permissions.

## Every way it's run

The pocket command works the same under any agent, so this table also covers Codex's sandbox modes, a plain script and cron.

Pocket runs a queued entry only when it is still the text that was queued (`ask` records its SHA-256 as the first line of the entry's `.meta` file, and every read of a waiting entry checks it) and a `run` sends back the hash of that text, within 4 hours and at most once for that entry (asking again makes a new entry, and nothing undoes a run's effects), and the device's key, added by `pocket key add`, opens only pocket's twelve ssh verbs (`on`, `off`, `state`, `show`, `card`, `full`, `hash`, `text`, `run`, `skip`, `copy` and `lob`).

The device enters through the marker and ancestry check above. Old key lines without the marker refuse and name `pocket key add` on this computer.

A caller that can change local settings or code, or run its own shell commands, can work around your tap: as the README's "Who it doesn't" says, what keeps an agent to your tap is how it is run, and this table says what Pocket adds in each case.

Common to every row:

- **What leaves the computer:** the push recipient (the push service, or `notify_host` with `notify=command`) gets the title (`--does`, or `--why`, cut at 80 characters), the whole `--why` under a `--does` line, the label, who, item, time and link. Pocket adds no command text; `--why` and `--does` carry what the caller wrote. The device can read each queued command and its run's kept output, and whoever holds the device's key can run what waits.
- **A run:** it starts in your home folder with no input. It is stopped at `run_limit` (120 seconds by default) and killed 5 seconds later (`kill_grace`); a process that leaves its group outlives the limit. At most 64 KB of output is kept, with known token shapes blanked. Whoever sets pocket's variables picks these limits and the deny file.
- **Who calls:** pocket checks the marker and root sshd ancestry, not the identity of the ssh key. The ancestry check also admits another ssh login as the same user and agents started over ssh, such as a headless `claude -p`.
- **What the fingerprint catches:** a command changed after `ask` is refused by every verb that shows or runs it, and an entry with no fingerprint (queued by an older pocket) is refused too. A program running as you can change the text and the fingerprint together, so this catches a changed command, not someone who already has your account.
- **The state folder:** `~/.local/state/pocket` by default, so a workspace at your home folder holds it. pocket refuses it when it is a link or belongs to another user.
- **Safety nets, not walls:** a script or `bash -c` gets past the never-queue list, and blanking tokens is no promise nothing leaks. An interrupted run leaves no raw output behind. Push links are in Where it's heading.

| How it's run | What Pocket guards | What it doesn't |
| --- | --- | --- |
| Claude Code, default mode | The checks above; the device cannot queue | Your yes is the gate, not Pocket |
| Claude Code, auto mode | The same | Local library overrides can run caller code |
| Claude Code, bypass permissions | The same; deny rules are Claude Code's own | Any command, or a queued one with no tap |
| Codex, read-only | The same; the sandbox stops `pocket ask` writing its entry | Approved local library overrides can run caller code |
| Codex, workspace-write | The same; the sandbox guards an outside state folder | Writable code or state is outside the tap boundary |
| Codex, full access | The same | Nothing beyond the shell's own rights |
| A plain script | The same, with a run's limits above | Nothing beyond the shell's own rights |
| cron or launchd | The same; an entry waits up to 4 hours for a tap | Nothing beyond the shell's own rights |

## How we checked

We read each claim against `bin/pocket`, its parts in `bin/pocket.d/`, and `lib/config.sh`, and each mode against Claude Code's [modes](https://code.claude.com/docs/en/permission-modes#available-modes), [auto mode](https://code.claude.com/docs/en/permission-modes#eliminate-prompts-with-auto-mode) and [bypass](https://code.claude.com/docs/en/permission-modes#skip-all-checks-with-bypasspermissions-mode) and Codex's [sandbox](https://learn.chatgpt.com/docs/sandboxing#configure-defaults) and [approvals](https://learn.chatgpt.com/docs/agent-approvals-security#common-sandbox-and-approval-combinations) pages (the Codex rows rest on its docs); [the page's test](../tests/unit-where-this-holds.sh) keeps its shape.
