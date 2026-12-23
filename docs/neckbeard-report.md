# 🔍 pocket

`2026-12-23` · [jerrydboonstra/pocket](https://github.com/jerrydboonstra/pocket) @ `v1.1.0` · made by neckbeard 2.0.7

**Contents**

1. [How it affects you](#how-it-affects-you): cost, reach, state and live surface at a glance. Carries a judgement: the colours.
2. [What it adds](#what-it-adds): what the plugin loads, injects and may leave on disk, written by code. No judgement.
3. [Where it takes a position](#where-it-takes-a-position): every place it tells the model what to do, by topic, in its own words. No judgement.

---

**1 · Summary · carries a judgement**

## How it affects you

| | Row | In short |
|---|---|---|
| 🟨 | Cost | adds 338 characters to every session, ~85 tokens (338 characters of skill descriptions, 0 agent descriptions, 0 rule files, 0 hook text) (not read in full) |
| 🟨 | Reach | a hook in every main session (not read in full) |
| 🟩 | Leaves state | nothing found |
| 🟨 | Live surface | 1 hook command, local scripts only (not read in full) |
| 🟨 | Read completeness | partly read |

- **Read completeness**: not read in full: hooks (partial).

<details><summary><b>How the colours are set</b></summary>

The colours follow written rules. Each is checked top to bottom, and the first match wins. A row whose input was not read in full is never 🟩.

- Cost: 🟩 under 2,000; 🟨 2,000 to 7,999; 🟧 8,000 to 31,999; 🟥 32,000 and over. Size counts skill and agent descriptions in characters (a skill that sets disable-model-invocation loads only when called by name, so its description is left out), and rule files and hook-injected text in bytes (the dossier's own units), so a total that holds both says "characters and bytes"; text a hook builds at run time counts as at least its known size. Hook text counts twice when hooks reach subagents. An entry that was refused or has no usable size counts as 0.
- Reach: 🟥 a hook and hooks reach subagents; 🟨 a hook, a Claude Code mod or a rule file (every main session); 🟩 neither (on demand only).
- Leaves state: 🟧 one or more files in which the scan sees a write, with where each goes; 🟨 no write seen but a file mentions a home or config path, or nothing found and the scan was partial or failed; 🟩 nothing found by a full scan. device: a write to a device, such as the null device, not to a file. unknown: a write whose target this scan can't work out from the code's text.
- Live surface: 🟥 a hook or MCP command runs ssh, mosh, telnet, rsh, rlogin (each a remote shell); 🟧 any MCP server, any Claude Code mod, a hook running curl, wget, nc or holding an http:// or https:// URL, or a hook command too long to read; 🟨 any hook command; 🟩 none. A command word is the first word of each piece, cut at newlines and at | && || ; & outside quotes, after NAME=value words, by basename; an MCP server's command is compared by its first word and each of its args whole, by basename. The scan does not search inline code (bash -c, node -e), hook script bodies, or commands behind a wrapper (sudo, timeout, command, nohup, exec, xargs, ( ), { }, !, $( ) or backticks).
- Read completeness: 🟩 read in full; 🟨 partly read; 🟥 something unread.

</details>

---

**2 · Facts · written by code · no judgement**

## What it adds

🟢 read in full · 🟡 partly read · 🔴 something unread · the State card shows its summary row's colour

<details><summary>🟡 <b>Injects</b> · 1 skill · ~2840 tokens on demand · ~338 chars of skill descriptions every session · hook text partly read</summary>

- Skills:
  - pocket: description every session (338 chars); the file on demand (11363 bytes, ~2840 tokens)
- Rule files: none
- Hook-injected text: partly read
  - neckbeard did not read: hooks/hooks.json: unidentifiable hooks: UserPromptSubmit: hooks/where.sh; hooks/hooks.json: 1 hook(s) have unknown behaviour, which is not the same as none: 1 whose script could not even be identified from the command. Read them by hand.

</details>

<details><summary>🟡 <b>Hooks</b> · 1 hook · stay in the main session · partly read</summary>

- Hooks: partly read
  - UserPromptSubmit: hooks/where.sh
  - reaches subagents: false (no event known to fire in a subagent)
  - neckbeard did not read: hooks/hooks.json: unidentifiable hooks: UserPromptSubmit: hooks/where.sh; hooks/hooks.json: 1 hook(s) have unknown behaviour, which is not the same as none: 1 whose script could not even be identified from the command. Read them by hand.

</details>

<details><summary>🟢 <b>Subagents and commands</b> · no agents · 0 commands</summary>

- Agents: none
- Commands: none

</details>

<details><summary>🟩 <b>State it may leave</b> · nothing found</summary>

- Persistence scan: none

</details>

<details><summary>🟢 <b>Reaches outside the session</b> · no MCP servers</summary>

- MCP servers: none

</details>

<details><summary>🟢 <b>Source</b> · plugin · pocket 1.1.0 from plugin.json · commit v1.1.0</summary>

- Kind: plugin
- Name: pocket (from plugin.json)
- Version: 1.1.0 (from plugin.json)
- plugin.json:
  - name and version, shown above
- Marketplace:
  - pocket
- Commit: v1.1.0

</details>

Load timing is how Claude Code loads skills, not measured here. Tokens are estimated as bytes / 4; where the inventory fell back to a character count, "bytes" counts characters.

---

**3 · Positions · the plugin's own words · no judgement**

## Where it takes a position

> Read from the plugin's instruction files (skills, commands, agents, rule files) and from the template text of hooks that build their output at run time. Text a hook injects from elsewhere, or builds in code, is not quoted. Topics come from a fixed list, grouped by code, with no judgement.

<details><summary><b>Asking vs proceeding</b> · 4 · "Add `--when-done &lt;session&gt;` to `pocket ask` and, when the e…"</summary>

- "Add \`--when-done &lt;session>\` to \`pocket ask\` and, when the entry has finished, pocket tells that session once, so no one has to poll \`pocket result\`." [`skills/pocket/SKILL.md:49`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L49)
- "**After a restart:** if the computer restarted before the entry finished, pocket tells the session at your next \`pocket ask\` or \`pocket result\` after the entry finishes, if the entry was queued less …" [`skills/pocket/SKILL.md:62`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L62)
- "To replace it, add \`--replaces &lt;old id>\` to \`pocket ask\`." [`skills/pocket/SKILL.md:78`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L78)
- "**Command:** keep the command unchanged on standard input and add \`--handoff\` to the same \`pocket ask\`; do this only for a never-queue-list refusal, not a wrong option or a secret." [`skills/pocket/SKILL.md:89`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L89)

</details>

<details><summary><b>Scope and size of changes</b> · 2 · "The user may also run the command by hand, so a second run …"</summary>

- "The user may also run the command by hand, so a second run must change nothing and fail on nothing." [`skills/pocket/SKILL.md:68`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L68)
- "Before you queue, read it as if it had already run once." [`skills/pocket/SKILL.md:72`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L72)

</details>

<details><summary><b>Code style and comments</b> · 5 · "A command is ready, it needs the user, and they are on thei…"</summary>

- "A command is ready, it needs the user, and they are on their phone: \`pocket where\` prints a line starting \`phone\`." [`skills/pocket/SKILL.md:12`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L12)
- "\`--why\`: the action, in one line, 200 bytes at most (fewer characters if they are not plain ASCII). With no \`--does\` it is the notification's title, after any mark and label, cut there after 80 chara…" [`skills/pocket/SKILL.md:28`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L28)
- "\`running\`: it started and no end is recorded. Past its latest end the \`Do:\` line says it is not known whether the command finished: check its effects with the user before running it again." [`skills/pocket/SKILL.md:125`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L125)
- "\`handed\`: a handoff the user copied to their terminal (its \`What:\` line reads "handed off"); pocket did not run it." [`skills/pocket/SKILL.md:132`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L132)
- "Any other code with no status line: the call did not finish. Read \`pocket result &lt;id>\` once. That exits 0 whatever the status, so go by the status line: on \`pending\`, \`running\` or an empty status, wa…" [`skills/pocket/SKILL.md:151`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L151)

</details>

<details><summary><b>Commits and git</b> · 1 · "`--why`, `--does` and `--label` are refused, like the comma…"</summary>

- "\`--why\`, \`--does\` and \`--label\` are refused, like the command, when they look like they hold a secret (a bare 40-character commit hash counts: shorten it)." [`skills/pocket/SKILL.md:42`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L42)

</details>

<details><summary><b>Pushes and releases</b> · 2 · "Exit 2 means nothing was queued: the command is on the neve…"</summary>

- "Exit 2 means nothing was queued: the command is on the never-queue list (for example \`sudo\`, a forced push, a recursive delete outside the scratch folders you set), it looks like it holds a secret, o…" [`skills/pocket/SKILL.md:85`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L85)
- "The push service sees the text: send a summary, nothing private, and make it stand without the link." [`skills/pocket/SKILL.md:110`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L110)

</details>

<details><summary><b>Replies and reporting</b> · 17 · "`--label` (optional): the answer label you gave this questi…"</summary>

- "\`--label\` (optional): the answer label you gave this question, such as \`321a\`: 1 to 12 letters, digits or \`-\`." [`skills/pocket/SKILL.md:29`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L29)
- "**How it reaches the session is the user's setting** (\`tell_command\` in the pocket config). With none, pocket appends the message to \`tells.log\` in its state folder, and only whatever reads that file…" [`skills/pocket/SKILL.md:60`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L60)
- "Give the user the command in your reply instead, and say why it was not queued." [`skills/pocket/SKILL.md:85`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L85)
- "**Secrets:** a command that looks like it holds a secret is refused as a handoff too; give that one in your reply only." [`skills/pocket/SKILL.md:94`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L94)
- "To tell the user something, with nothing to run:" [`skills/pocket/SKILL.md:104`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L104)
- "Exit 1 means it was not sent (say so, with the line it printed)." [`skills/pocket/SKILL.md:110`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L110)
- "If \`ask\` warns that the notification was not sent, say so." [`skills/pocket/SKILL.md:114`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L114)
- "Your reply still shows the command, so the user can read it or run it by hand." [`skills/pocket/SKILL.md:114`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L114)
- "\`done\`: it ran and exited 0. Read the output, then go on." [`skills/pocket/SKILL.md:126`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L126)
- "\`failed\`: it ran and exited otherwise. Read the output and fix the cause before you queue anything new. When the \`Do:\` line says it was stopped at the run limit, it is not finished: give the user the…" [`skills/pocket/SKILL.md:127`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L127)
- "\`expired\`: 4 hours passed with no tap; nothing ran. Tell the user, and do not queue it again unasked." [`skills/pocket/SKILL.md:128`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L128)
- "After a run the status line is followed by the exit code and the output." [`skills/pocket/SKILL.md:135`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L135)
- "Do this even if you gave \`--when-done\`, unless the user has told you those messages reach you: with no \`tell_command\` set, pocket only writes the message to \`tells.log\`, and you never hear." [`skills/pocket/SKILL.md:141`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L141)
- "If a message comes for an ending you have already read, ignore it and carry on." [`skills/pocket/SKILL.md:141`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L141)
- "**2** with no status line: pocket refused (no such entry, a wrong argument or a setup problem; stderr says which). Do not just repeat it. Fix a wrong id or argument and wait again; tell the user abou…" [`skills/pocket/SKILL.md:150`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L150)
- "Any other code, or 124 with another status: it has ended. Act on the status as above. For \`done\` and \`failed\` the code is the command's own, so it can be 2, 124 or 125 too. A run stopped at the run l…" [`skills/pocket/SKILL.md:152`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L152)
- "If it still shows \`pending\` or \`running\` after about 5 hours (180 waits; note the time when you start), stop and tell the user." [`skills/pocket/SKILL.md:154`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L154)

</details>

<details><summary><b>State and files</b> · 2 · "**Shell syntax:** a command with a folder must be valid bas…"</summary>

- "**Shell syntax:** a command with a folder must be valid bash on its own; zsh-only syntax cannot carry a folder. Pocket checks the original command and its folder wrapper. Exit 64 means a syntax check…" [`skills/pocket/SKILL.md:91`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L91)
- "When it shows no run and the user has moved on, check the state the command would have changed before you ask again: they may have run it by hand." [`skills/pocket/SKILL.md:137`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L137)

</details>

<details><summary><b>Network</b> · 1 · "**Comments with `--cwd`:** A word-start `#` is refused, eve…"</summary>

- "**Comments with \`--cwd\`:** A word-start \`#\` is refused, even in quotes, because bash and interactive zsh read comments differently. Drop the comment or omit \`--cwd\`. A \`#\` inside a word, such as \`a#b…" [`skills/pocket/SKILL.md:92`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L92)

</details>

<details><summary><b>other</b> · 25 · "The user reads what it does and why on their phone (the com…"</summary>

- "The user reads what it does and why on their phone (the command is under Full command) and taps Go or Skip." [`skills/pocket/SKILL.md:8`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L8)
- "Do not queue work you may do yourself, or a command that is not ready to run now." [`skills/pocket/SKILL.md:14`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L14)
- "Put the command on standard input in a quoted heredoc, so your shell expands nothing in it:" [`skills/pocket/SKILL.md:18`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L18)
- "\`--who\`: your session's name: letters, digits and \`:._-\`, 64 at most." [`skills/pocket/SKILL.md:27`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L27)
- "Give your own name (your \`&lt;who>\`):" [`skills/pocket/SKILL.md:49`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L49)
- "**The value is a session name only:** letters, digits and \`. _ : @ -\`, at most 80, starting with a letter or digit. It is never a command." [`skills/pocket/SKILL.md:58`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L58)
- "Exit 2 means nothing was queued: the \`--when-done\` value is not a session name, or you gave it with \`--handoff\`." [`skills/pocket/SKILL.md:64`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L64)
- "Set a value; do not toggle or append." [`skills/pocket/SKILL.md:70`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L70)
- "Guard anything that creates, sends or moves: check first, then act." [`skills/pocket/SKILL.md:71`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L71)
- "When a command you queued must not run any more, end it; the old notification then runs nothing." [`skills/pocket/SKILL.md:76`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L76)
- "To only take it back: \`pocket withdraw &lt;id> --who &lt;who> "&lt;why>"\`." [`skills/pocket/SKILL.md:79`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L79)
- "Exit 1 means the old entry is no longer pending (or is not yours) and nothing changed or was queued: read \`pocket result &lt;old id>\` before you do anything else." [`skills/pocket/SKILL.md:81`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L81)
- "Use the \`--who\` that queued it." [`skills/pocket/SKILL.md:81`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L81)
- "Do not reword it to get past the list." [`skills/pocket/SKILL.md:85`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L85)
- "**For a never-queue-list refusal only, when the user is on the phone, also queue a handoff.**" [`skills/pocket/SKILL.md:87`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L87)
- "**Copy:** Go never runs a handoff, and nothing on the computer does; the phone only copies the command and opens the terminal, and the user decides whether to run it." [`skills/pocket/SKILL.md:93`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L93)
- "The notification, when one is set up, carries the link that opens the entry on the phone." [`skills/pocket/SKILL.md:114`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L114)
- "\`pending\`: no tap yet." [`skills/pocket/SKILL.md:124`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L124)
- "\`skipped\`: the user declined. Do not queue it again unasked." [`skills/pocket/SKILL.md:129`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L129)
- "\`refused\`: the stored text was on the never-queue list when the user tapped; nothing ran." [`skills/pocket/SKILL.md:130`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L130)
- "To wait for the tap and the run, instead of reading again and again." [`skills/pocket/SKILL.md:141`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L141)
- "So always give the number, and run each wait as its own call: no shell loop, and no pipe, which hides the exit code." [`skills/pocket/SKILL.md:147`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L147)
- "**124**, status \`pending\` or \`running\` (or empty: it was being rewritten): it has not ended yet. Run the same command again." [`skills/pocket/SKILL.md:149`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L149)
- "If you have other work, do it and read the result later instead." [`skills/pocket/SKILL.md:154`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L154)
- "The loop ends by itself: a pending entry expires after 4 hours, and a run ends by its run limit." [`skills/pocket/SKILL.md:154`](https://github.com/jerrydboonstra/pocket/blob/v1.1.0/plugin/skills/pocket/SKILL.md#L154)

</details>

No reader's rules were read: this report lists facts only and carries no verdict.
