<img src="assets/logo-light.png#gh-light-mode-only" alt="A phone showing an orange check, standing in a blue pocket." width="104"><img src="assets/logo-dark.png#gh-dark-mode-only" alt="A phone showing an orange check, standing in a blue pocket." width="104">

# pocket

[![release](https://img.shields.io/github/v/release/jerrydboonstra/pocket)](https://github.com/jerrydboonstra/pocket/releases) [![license: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](https://github.com/jerrydboonstra/pocket/blob/main/LICENSE) [![CI](https://github.com/jerrydboonstra/pocket/actions/workflows/tests.yml/badge.svg)](https://github.com/jerrydboonstra/pocket/actions/workflows/tests.yml) [![CodeQL](https://github.com/jerrydboonstra/pocket/actions/workflows/codeql.yml/badge.svg)](https://github.com/jerrydboonstra/pocket/actions/workflows/codeql.yml) [![neckbeard report](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fjerrydboonstra%2Fpocket%2FHEAD%2Fdocs%2Fneckbeard-badge.json)](docs/neckbeard-report.md)

Run a terminal command on your own computer by approving it from your iPhone or iPad.

A script or an agent queues a command with `pocket ask`. You read the ask on the device and tap Go or Skip, and the session can wait for the result. The device reaches the computer over ssh, with a key that can only run pocket's own verbs.

**Your phone approves; it can never send a command. [Why it's safe ↓](#why-its-safe)**

**Works with** Apple's Shortcuts app and <a href="https://pushover.net"><img src="assets/pushover-logo.png" alt="" width="20"> Pushover</a>. Pushover's link opens the shortcut at the waiting command. $4.99 once per platform after a 30-day free trial, no subscription ([pricing](https://pushover.net/pricing)). Approvals need it or a notify program.

## See it work

After [Install](#install), on a Mac:

```bash
printf 'say "Pocket here. Your build passed."\n' | pocket ask --item release-check --who mac:build-bot \
  --why "Build is green." --does "Say so out loud on the Mac."
```

On Linux, queue `date` instead: `printf 'date\n' | pocket ask --item check --who linux:bot --why "Build is green." --does "Print the date."`

### What it looks like

The shortcut first, then an ask from notification to result, on an iPhone.

<img src="assets/shortcut-card-light.png#gh-light-mode-only" alt="The Pocket shortcut's tile, and its card: read the entry over SSH, choose Go, Skip or Full command, send it, show the result." width="360"><img src="assets/shortcut-card-dark.png#gh-dark-mode-only" alt="The Pocket shortcut's tile, and its card: read the entry over SSH, choose Go, Skip or Full command, send it, show the result." width="360">

<blockquote><sub>A drawing of a one-computer shortcut, not a capture. The wording on your device may differ.</sub></blockquote>

**From notification to result**

<table>
<tr>
<td width="50%" valign="middle"><b>1. The notification arrives.</b><br><img src="assets/push-banner.png" alt="Notification banner: prints today's date, and why." width="340"><blockquote><sub>Banner only. →</sub></blockquote></td>
<td width="50%" valign="middle"><b>2. Opened, it has a link to the shortcut.</b><br><img src="assets/push-opened.png" alt="The opened message, with an Open in Pocket link." width="340"><blockquote><sub>Message only.<br><b>Skip this screen:</b> turn on Auto-open URLs in the Pushover app (Settings → Advanced settings → URL Settings). A tap on the notification then runs the shortcut. ↙︎</sub></blockquote></td>
</tr>
<tr>
<td valign="middle"><b>3. What and why. Read the command under Full command.</b><br><img src="assets/push-menu.png" alt="The card, with Go, Skip and Full command." width="340"><blockquote><sub>Go, Skip or Full command. →</sub></blockquote></td>
<td valign="middle"><b>4. Full command shows it whole.</b><br><img src="assets/push-full.png" alt="Full command view: who asked, and date." width="340"><blockquote><sub>Here the command is <code>date</code>. ↙︎</sub></blockquote></td>
</tr>
<tr>
<td colspan="2" align="center" valign="middle"><b>5. After Go: exit 0, with the output.</b><br><img src="assets/push-result.png" alt="Result: ran (exit 0), and the date." width="340"><blockquote><sub>The result.</sub></blockquote></td>
</tr>
</table>

## Built on Shortcuts

**Shortcuts talks to your computer.**

- **No copy and paste:** Run Script Over SSH.
- **Fixed commands:** it sends only `card`, `hash`, `full`, `run`, `skip` or `copy`, with the entry id.

## Why it's safe

**The device's key opens only pocket, and pocket runs only what was queued on the computer.**

- **One program:** the device's key is added with `restrict` and a forced command, so it opens `pocket` and no shell.
- **A closed list:** door verbs need `--door` and a root-owned sshd ancestor. The device cannot queue; installed entry points use `bash -p`.
- **Your tap:** a command runs at most once, and only if it is still the text that was queued. It expires after 4 hours and stops after 120 s (`run_limit`), unless it detaches itself.
- **A never-queue list:** some commands are refused even if you would approve them (listed in Reference).
- **Handoffs:** pocket never runs a `pocket ask --handoff` command; the device's Copy sends `copy`, and you paste it in a terminal.
- **No new port:** pocket starts no server; the device uses your ssh server.
- **What leaves your computer:** `pocket push` and `notify=pushover` send the message text to Pushover's servers; pocket adds no command text. Pushes are not end-to-end encrypted today: the push service can read them. Encryption is on the [roadmap](docs/roadmap.md).

**Who the tap guards against:** agents limited to exact `pocket ask` and `pocket result` calls. Only your tap runs queued commands.

**Who it doesn't:** an agent with your shell, another ssh login as the same user, or agents started over ssh (such as `claude -p`). Local calls still trust their settings and `HOME`.

**Know the limits.**

- **Read Full command before Go:** the card is the asker's own words, unchecked; the never-queue list is a backstop a script or `bash -c` gets past.
- **Guard the device:** whoever holds it and its key can approve what is waiting.
- **Not a wall on the computer:** a hostile program running as you could run commands without pocket.

Full list, by permission mode: [Where this holds](docs/where-this-holds.md).

## Reaching your computer

**The device reaches the computer's ssh server on port 22.** Never forward that port on your router: connect [away from home](docs/install.md#on-the-go) over a private network, and see [the Mac's settings](docs/install.md#set-up-your-mac).

## Install

**You need macOS or Linux, bash 3.2+, ssh and an ssh server the device can reach; the shortcut needs a Mac with python3.**

Install the highest-numbered stable release on each target computer.

```bash
git clone --no-checkout https://github.com/jerrydboonstra/pocket &&
cd pocket &&
git fetch --tags origin &&
tags=$(git ls-remote --tags --refs --sort=-v:refname origin) &&
release=$(awk '$2 ~ /^refs\/tags\/v[0-9]+\.[0-9]+\.[0-9]+$/ { print $1; exit }' <<< "$tags") &&
test -n "$release" &&
git checkout --detach "$release" &&
make install
```

Without make, use `./install.sh` in its place. `make install FORCE=1` replaces a foreign `phone`. Add `~/.local/bin` to `PATH` before running `pocket`.

1. **Make the shortcut:** `mkdir -p ~/.config/pocket`, list computers in `~/.config/pocket/hosts`. On a Mac, run `pocket shortcut make`, then AirDrop it.
2. **Add the key:** Share Public Key in its SSH action, send it to each computer, `pocket key add` it.
3. **Notifications:** set `notify=pushover` and the two commands that print your Pushover keys.

**The optional [plugin](docs/install.md), for your Claude Code agent.** It teaches your agent when and how to queue commands, and hints when you're likely on your phone. It needs `pocket` on your `PATH` (run `make install` first).

```bash
claude plugin marketplace add jerrydboonstra/pocket
claude plugin install pocket@pocket
```

In a session: `/plugin marketplace add jerrydboonstra/pocket`, then `/plugin install pocket@pocket`.

## More

- [Install](docs/install.md): setup, networking, [upgrading](docs/install.md#upgrade), safety.
- [Reference](docs/reference.md): verbs, config, never-queue list.
- [Notifications](docs/notifications.md): `pocket push`, keys, notifications.
- [Attach](docs/attach.md): open a terminal from a notification.
- [Phone](docs/phone.md): shortcut, second device, Home Screen icon.
- [Roadmap](docs/roadmap.md): plans, end-to-end encryption first.

## The name

pocket is for commands you approve with the phone in your pocket. The logo is a phone in a pocket.

## License

Apache-2.0. See [LICENSE](LICENSE).

What changed: [CHANGELOG.md](CHANGELOG.md), newest first.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/built-with-cat-herder-dark.svg">
  <img src="assets/built-with-cat-herder-light.svg" alt="Built with Cat Herder" width="148" height="48">
</picture>
<a href="https://github.com/jerrydboonstra/imagegen">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/jerrydboonstra/imagegen/imagegen-v0.3.0/docs/assets/built-with-imagegen-dark.svg">
    <img src="https://raw.githubusercontent.com/jerrydboonstra/imagegen/imagegen-v0.3.0/docs/assets/built-with-imagegen-light.svg" alt="Logo made with imagegen" width="148" height="48">
  </picture>
</a>
</p>
