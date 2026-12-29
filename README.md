<a href="https://jerryboonstra.com/readme/pocket/logo-light-v1.png#gh-light-mode-only"><img src="https://jerryboonstra.com/readme/pocket/logo-light-v1.png" alt="A phone showing an orange check, standing in a blue pocket." width="104"></a><a href="https://jerryboonstra.com/readme/pocket/logo-dark-v1.png#gh-dark-mode-only"><img src="https://jerryboonstra.com/readme/pocket/logo-dark-v1.png" alt="A phone showing an orange check, standing in a blue pocket." width="104"></a>

# pocket

[![release](https://img.shields.io/github/v/release/jerrydboonstra/pocket)](https://github.com/jerrydboonstra/pocket/releases) [![license: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](https://github.com/jerrydboonstra/pocket/blob/main/LICENSE) [![CI](https://github.com/jerrydboonstra/pocket/actions/workflows/tests.yml/badge.svg)](https://github.com/jerrydboonstra/pocket/actions/workflows/tests.yml) [![CodeQL](https://github.com/jerrydboonstra/pocket/actions/workflows/codeql.yml/badge.svg)](https://github.com/jerrydboonstra/pocket/actions/workflows/codeql.yml) [![neckbeard report](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fjerrydboonstra%2Fpocket%2FHEAD%2Fdocs%2Fneckbeard-badge.json)](docs/neckbeard-report.md)

Run a terminal command on your own computer by approving it from your iPhone or iPad.

A script or an agent queues a command with `pocket ask`. You read the ask on the device and tap Go or Skip, and the session can wait for the result. The device reaches the computer over ssh, at home or [away](#reaching-your-computer), with a key that can only run pocket's own verbs.

**Your phone approves; it can never send a command. [Why it's safe ↓](#why-its-safe)**

**Works with** Apple's Shortcuts app and <a href="https://pushover.net"><img src="https://jerryboonstra.com/readme/pocket/pushover-logo-v1.png" alt="" width="20"> Pushover</a>. Pushover's link opens the shortcut at the waiting command. $4.99 once per platform after a 30-day free trial, no subscription ([pricing](https://pushover.net/pricing)). Approvals need it or a notify program.

## See it work

After [Install](#install), on a Mac:

```bash
printf 'say "Pocket here. Your build passed."\n' | pocket ask --item release-check --who mac:build-bot \
  --why "Build is green." --does "Say so out loud on the Mac."
```

On Linux, queue `date` instead.

### What it looks like

The shortcut first, then an ask from notification to result, on an iPhone.

<a href="https://jerryboonstra.com/readme/pocket/shortcut-card-light-v1.png#gh-light-mode-only"><img src="https://jerryboonstra.com/readme/pocket/shortcut-card-light-v1.png" alt="The Pocket shortcut's tile, and its card: read the entry over SSH, choose Go, Skip or Full command, send it, show the result." width="360"></a><a href="https://jerryboonstra.com/readme/pocket/shortcut-card-dark-v1.png#gh-dark-mode-only"><img src="https://jerryboonstra.com/readme/pocket/shortcut-card-dark-v1.png" alt="The Pocket shortcut's tile, and its card: read the entry over SSH, choose Go, Skip or Full command, send it, show the result." width="360"></a>

<blockquote><sub>A drawing of a one-computer shortcut, not a capture. The wording on your device may differ.</sub></blockquote>

<table>
<tr>
<td width="50%" valign="middle"><b>1. The notification arrives.</b><br><img src="https://jerryboonstra.com/readme/pocket/push-banner-v1.png" alt="Notification banner: migrate a shop database, and why." width="323"><blockquote><sub>Banner only. →</sub></blockquote></td>
<td width="50%" valign="middle"><b>2. Opened, it has a link to the shortcut.</b><br><img src="https://jerryboonstra.com/readme/pocket/push-opened-v1.png" alt="The opened message, with an Open in Pocket link." width="325"><blockquote><sub>Message only.<br><b>Skip this screen:</b> turn on Auto-open URLs in the Pushover app (Settings → Advanced settings → URL Settings). A tap on the notification then runs the shortcut. ↙︎</sub></blockquote></td>
</tr>
<tr>
<td valign="middle"><b>3. What and why. Read the command under Full command.</b><br><img src="https://jerryboonstra.com/readme/pocket/push-menu-v1.png" alt="The card, with Go, Skip and Full command." width="326"><blockquote><sub>Go, Skip or Full command. →</sub></blockquote></td>
<td valign="middle"><b>4. Full command shows it whole.</b><br><img src="https://jerryboonstra.com/readme/pocket/push-full-v1.png" alt="Full command view: who asked, and every line." width="340"><blockquote><sub>Every line, and what uses the network. ↙︎</sub></blockquote></td>
</tr>
<tr>
<td valign="middle"><b>5. After Go: exit 0, with the output.</b><br><img src="https://jerryboonstra.com/readme/pocket/push-result-v1.png" alt="Result: ran (exit 0), and the order counts." width="326"><blockquote><sub>The result.</sub></blockquote></td>
</tr>
</table>

## Built on Shortcuts

The approval shortcut uses Shortcuts' SSH action and sends only `card`, `hash`, `full`, `run`, `skip` or `copy` with an id.

### Lob: send text to your computer

**Lob, a second shortcut, sends text or a screenshot's words from your phone to your computer.**

- **Share to Lob:** text, or a screenshot of an error, say. Only the words go, with `lob txt`.
- **Paste its receipt into a chat:** an agent on that computer reads `lob 1a2b3c4d` with `pocket lob show`.
- **Off by default:** [turn it on](docs/phone.md#lob-send-text-to-your-computer).

## Why it's safe

**The device's key opens only pocket, and pocket runs only what was queued on the computer.**

- **One program:** the device's key is added with `restrict` and a forced command, so it opens `pocket` and no shell.
- **A closed list:** door verbs need `--door` and a root-owned sshd ancestor. The device cannot queue.
- **Your tap:** a command runs at most once, and only if it is still the text that was queued. It expires after 4 hours and stops after 120 s (`run_limit`), unless it detaches itself.
- **A never-queue list:** some commands are refused even if you would approve them.
- **Handoffs:** pocket never runs a `pocket ask --handoff` command; the device's Copy sends `copy`, and you paste it in a terminal.
- **Ports:** taps use ssh. Only `--send` starts a server, for up to 15 minutes.
- **What leaves your computer:** `pocket push` and `notify=pushover` send text and links to Pushover. Pocket adds no command text. Pushes are not end-to-end encrypted today: the push service can read them. Encryption is on the [roadmap](docs/roadmap.md).

**Who the tap guards against:** agents limited to exact `pocket ask` and `pocket result` calls. Only your tap runs queued commands.

**Who it doesn't:** an agent with your shell, another ssh login as the same user, or agents started over ssh (such as `claude -p`). Local calls still trust their settings and `HOME`.

**Know the limits.**

- **Read Full command before Go:** the card is the asker's own words, unchecked; the never-queue list is a backstop a script or `bash -c` gets past. To get Go only after it, set `read_before_go=on` and remake the shortcut.
- **Guard the device:** whoever holds it and its key can approve what is waiting.
- **Not a wall on the computer:** a hostile program running as you could run commands without pocket.

Full list: [Where this holds](docs/where-this-holds.md).

## Reaching your computer

**It gets really useful away from home.** Put your computer and phone on [Tailscale](https://tailscale.com), or any private network, and approve from anywhere: [how to set it up](docs/install.md#on-the-go). Never forward ssh's port 22 on your router. [Mac settings](docs/install.md#set-up-your-mac).

## Install

**You need macOS or Linux, bash 3.2+, ssh and an ssh server the device can reach; the shortcut needs a Mac with python3.**

**The plugin, for your Claude Code agent.** It teaches your agent when and how to queue commands, and hints when you're likely on your phone.

```bash
claude plugin install pocket --marketplace 'jerrydboonstra/pocket#stable'
```

In a session: `/plugin install pocket --marketplace jerrydboonstra/pocket#stable`. An older Claude Code takes [two commands](docs/install.md).

**The `pocket` command, on each computer you want to reach.** The plugin needs it too.

```bash
git clone -b stable https://github.com/jerrydboonstra/pocket &&
cd pocket &&
make install
```

`stable` is always the latest release. Without make, use `./install.sh` in its place. `make install FORCE=1` replaces a foreign `phone`. Add `~/.local/bin` to `PATH` before running `pocket`. No Claude Code? Skip the plugin ([more](docs/install.md)).

**Then set up your phone.**

1. **Make the shortcut:** `mkdir -p ~/.config/pocket`, list computers in `~/.config/pocket/hosts`. On a Mac, run `pocket shortcut make` and AirDrop it, or set `send_address` and add `--send`.
2. **Add the key:** Share/Copy Public Key in its SSH action, send it to each computer, `pocket key add` it.
3. **Notifications:** set `notify=pushover` and the two commands that print your Pushover keys.

## More

- [Install](docs/install.md): setup, networking, [upgrading](docs/install.md#upgrade), safety.
- [Reference](docs/reference.md): verbs, config, never-queue list.
- [Notifications](docs/notifications.md): `pocket push`, keys.
- [Attach](docs/attach.md): open a terminal from a notification.
- [Phone](docs/phone.md): shortcuts, second device.
- [Roadmap](docs/roadmap.md): plans, end-to-end encryption first.

## The name

You approve commands with the phone in your pocket.

## License

Apache-2.0. See [LICENSE](LICENSE).

What changed: [CHANGELOG.md](CHANGELOG.md), newest first.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://jerryboonstra.com/readme/pocket/built-with-cat-herder-dark-v1.svg">
  <img src="https://jerryboonstra.com/readme/pocket/built-with-cat-herder-light-v1.svg" alt="Built with Cat Herder" width="148" height="48">
</picture>
<a href="https://github.com/jerrydboonstra/imagegen">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://jerryboonstra.com/readme/imagegen/built-with-imagegen-dark-v1.svg">
    <img src="https://jerryboonstra.com/readme/imagegen/built-with-imagegen-light-v1.svg" alt="Logo made with imagegen" width="148" height="48">
  </picture>
</a>
</p>
