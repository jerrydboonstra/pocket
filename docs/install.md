# Install pocket

**On this page:** [Install](#install) · [Upgrade](#upgrade) · [On the go](#on-the-go) · [Set up your Mac](#set-up-your-mac) · [Built on Shortcuts](#built-on-shortcuts) · [Why it's safe](#why-its-safe) · [Remove pocket](#remove-pocket)

## Install

**You need bash and ssh, and an ssh server the device can reach.**

- **Systems:** macOS or Linux, with bash 3.2 or later.
- **Making the shortcut:** `pocket shortcut make` needs a Mac, for its `shortcuts` command, and python3. Without a Mac, build the shortcut by hand ([Your phone](phone.md#building-it-by-hand-instead)); the hand-built steps take no handoffs, so handoffs need the shortcut `pocket shortcut make` builds, on a Mac with python3.
- **On a Mac:** see [Set up your Mac](#set-up-your-mac).
- **A notify host:** if a notification is sent from another computer (`notify_host`, see [Notifications](notifications.md)), this computer needs ssh to it with no password prompt.
- **Sending with Pushover:** the computer that sends needs curl, pocket and your two key commands.

These commands install the latest release.

```bash
git clone -b stable https://github.com/jerrydboonstra/pocket &&
cd pocket &&
make install
```

The `stable` branch moves only when a release is made. `main` can hold work that isn't released yet.

Without make, replace `make install` with `./install.sh` in the block.

Put `~/.local/bin` on your `PATH` before the first plain `pocket` command: run `export PATH="$HOME/.local/bin:$PATH"`, and add that line to `~/.bashrc` or `~/.zshrc` to keep it.

**The installer keeps its files in your home folder.**

- **Files:** It puts `pocket` in `~/.local/bin` and its library in `~/.local/share/pocket`. It also copies `tell-meow` there for optional [delivery to Cat Herder sessions](../examples/README.md).
- **Older name:** It also writes `~/.local/bin/phone`, a two-line wrapper that runs `pocket`, so calls to the older command name still reach `pocket`. Older ssh key lines must be updated with `pocket key add` before phone approvals work.
- **Replacement:** It will not replace a `phone` it did not write unless you run `make install FORCE=1` (or `./install.sh --force`). Running it again is safe.

**Then name your computers.** Make the folder first with `mkdir -p ~/.config/pocket` if it is missing. A plain install does not create it. The `--tell-meow` option is the only installer option that writes to `~/.config/pocket`. List each computer the device will reach in `~/.config/pocket/hosts`, one line each ([Your phone](phone.md#1-name-your-computers) has the format).

**Then make the shortcut. Pocket builds it for you.** A shortcut like this is normally built by hand in the Shortcuts app, one action at a time.

- **First menu:** by default it shows Go, Skip, Full command. Set `read_before_go=on` in `~/.config/pocket/config` for Full command, Skip. Go appears after you open Full command.
- **Build and sign:** on a Mac, `pocket shortcut make` builds the shortcut for the computers in `~/.config/pocket/hosts` and signs it.
- **Link:** set `send_address` in your config to this Mac's private address and run `pocket shortcut make --send`. Without notifications, the link is only printed. See [Your phone](phone.md#2-make-the-shortcut) before sending.
- **AirDrop:** send the `.shortcut` file to the iPhone or iPad by AirDrop. Send `Pocket-icon.png` too if you want a Home Screen icon.
- **Every step:** [Your phone](phone.md) has the hosts file, the command and the first run.

Then let the device's key in. In the shortcut, tap a "Run Script Over SSH" action, SSH Key under Authentication, then Share Public Key (some iOS versions say Copy Public Key), and copy or send it to this computer ([Your phone](phone.md#3-let-the-device-in-on-each-computer) has every tap). Pass the **public** key the device shows you:

```bash
~/.local/bin/pocket key add device.pub
```

`-` reads the key from standard input. The line it adds to `~/.ssh/authorized_keys` lets that key run only `pocket`. If a line pocket did not write already holds the key and may let it do more, `key add` changes nothing and names the line to remove.

To get the public key again, repeat the device-key step above ([See the key](phone.md#3-let-the-device-in-on-each-computer)).

**Then turn on notifications.** An approval opens from a notification's link, so without one the device has nothing to open: [Notifications](notifications.md) sets up Pushover or a program of your own.

**Claude Code plugin:** Before each prompt, a hook runs `pocket where` and, only when it says `phone`, adds a one-line device hint to the session. Install it with the one command on the [front page](../README.md#install); it needs Claude Code 2.1.292 or later (2.1.275 inside a session). An older version takes two:

```bash
claude plugin marketplace add 'jerrydboonstra/pocket#stable'
claude plugin install pocket@pocket
```

## Upgrade

**Upgrade to the latest release.** Run these commands in a clean `pocket` checkout, however you made it.

```bash
test -z "$(git status --porcelain)" &&
git fetch origin &&
git checkout stable &&
git pull --ff-only &&
make install &&
~/.local/bin/pocket version
```

The last command prints the version now installed, such as `pocket 1.0.0`. Without make, replace `make install` with `./install.sh` in the block.

- **What stays:** your device keys in `~/.ssh/authorized_keys` and your queue in `~/.local/state/pocket` stay as they are. A plain install also leaves your settings in `~/.config/pocket` alone. The `--tell-meow` option is the only installer option that writes there.
- **Each computer:** do the same on every computer in your hosts file, and on your notify host if you have one.
- **Key lines:** After upgrading pocket, run `key add` again for each device on each computer to update its older key line to `pocket --door`, keeping options such as `from=` and `expiry-time=`. A line written by 0.2.2 or older is refused until you do: the device says the key line needs updating.
- **Waiting commands:** 1.0.0 checks each waiting command against a fingerprint that earlier versions never wrote, so any command still waiting when you upgrade, or a hand-off already copied, is refused as queued by an older pocket. Ask the session to send it again.
- **The Claude Code plugin:** if you installed it, run `claude plugin marketplace update pocket`, then `claude plugin update pocket@pocket`. Then run `/reload-plugins` in an open session, or start a new one.
- **A plugin installed before 1.2.0:** it follows `main`, not the latest release, and the new install line stops with "Cannot add marketplace". Run `claude plugin marketplace remove pocket`, which also uninstalls the plugin, then the install command on the [front page](../README.md#install). Your device keys, queue and settings are not part of the plugin, so they stay.

**Remake a shortcut when a release says to or when you change `read_before_go`.** Each release in the [CHANGELOG](../CHANGELOG.md) opens with a "Your shortcuts" line. If you skipped releases, read the line of each one after your old version.

1. Build the new one with `~/.local/bin/pocket shortcut make` (for Attach, `~/.local/bin/pocket shortcut make attach`) and AirDrop it, or add `--send` for a link. For Lob, which sends text from the device to this computer ([Your phone](phone.md#lob-send-text-to-your-computer)), run `~/.local/bin/pocket shortcut make lob`.
2. Follow [Replacing a shortcut you already have](phone.md#replacing-a-shortcut-you-already-have): rename the old one, import the new one, try it, then delete the old one.

## On the go

**Put the computer and the device on one private network, and approvals work from anywhere.**

- **Tailscale:** with both on your Tailscale network, use the computer's name on that network as the host name in the hosts file that [Your phone](phone.md#1-name-your-computers) sets up.
- **Any VPN:** another VPN into your network works the same way. Use the name or address the computer has inside it.
- **No port forward for ssh:** port 22 stays inside the private network. Tailscale needs no router change. A VPN you host yourself may need its own port open to the internet.

If the phone cannot reach the computer, follow [If the phone can't connect](phone.md#if-the-phone-cant-connect).

## Set up your Mac

**The device must be able to reach the Mac's ssh server on port 22.**

- **Turn it on:** System Settings, General, Sharing, then Remote Login.
- **Only you:** in the Remote Login details, allow access for your own user only.
- **Firewall:** if the macOS firewall is on, do not set it to block all incoming connections, which also blocks ssh.
- **Check the port:** from another computer on the same network or VPN, run `nc -vz <your-mac> 22` and look for `succeeded`.
- **Never forward port 22** on your router.

## Built on Shortcuts

**Pocket uses Apple's own Shortcuts app, so approving a command needs no copy and paste into a terminal.**

- **The usual way:** copy a command into an ssh app on your phone (a terminal app such as Termius, for example).
- **The pocket way:** a shortcut uses the Run Script Over SSH action to talk to your computer.
- **Fixed commands:** it sends only `card`, `hash`, `full`, `run`, `skip` or `copy`, with the entry id (and the hash for `run`). You type no command on the device. The Lob shortcut sends only `lob txt`.
- **Nothing extra for the shortcut:** Shortcuts comes with iPhone and iPad, so there is no ssh app to get from the App Store.
- **See it first:** [the shortcut's card](../README.md#see-it-work) shows what it will do.

## Why it's safe

**The device's key opens only pocket, and pocket runs only what was queued on the computer.**

- **One program:** `pocket key add` writes the device's key into `authorized_keys` with `restrict` and a forced command, so that key opens `pocket` and no shell.
- **A closed list:** over ssh pocket takes only `on`, `off`, `state`, `show`, `card`, `full`, `hash`, `text`, `run`, `skip`, `copy` and `lob`. The device cannot queue a command.
- **Your tap:** a queued command waits until the device sends `run` with a fingerprint of the command it was shown. It runs at most once, and only if it is still the text that was queued: `ask` records the text's fingerprint, and a text changed since then is refused.
- **Checked entry:** Phone-only verbs require exactly `--door` and a root-owned `sshd` or `sshd-session` within eight ancestors. A call with `SSH_ORIGINAL_COMMAND` but no marker refuses with a line naming `pocket key add` on this computer.
- **Clean startup:** Installed pocket and phone start with `bash -p`, ignoring `BASH_ENV` and exported functions; pocket never loads a library `POCKET_LIB` names.
- **A short life:** an entry nobody has tapped expires after 4 hours.
- **A never-queue list:** some commands are refused even if you would approve them ([details](reference.md#the-never-queue-list)).
- **Handoffs:** pocket never runs a command queued with `pocket ask --handoff`; the device's Copy button sends `copy`, and you paste the command in a terminal.
- **Server:** pocket starts one only while `--send` waits, for at most 15 minutes. The device comes in through the ssh server you already run.
- **What leaves your computer:** `pocket push` and `notify=pushover` send the message text and links to Pushover's servers, and run your two key commands each time. Pushes are not end-to-end encrypted today: Pushover, the tested channel, and any other push service can read them. End-to-end encryption is on the [roadmap](roadmap.md#end-to-end-encryption).
- **No command text in the notification:** it carries why (with its label and mark), the `--does` line, who asked, the item, the time and a link.

**Know the limits.**

- **Read Full command before Go:** the card's lines are the asker's own words, not checked against the command, and the never-queue list is a backstop that a script or `bash -c` gets past.
- **Guard the device:** whoever holds it and its key can approve what is waiting. A lost device is shut out as [Remove pocket](#remove-pocket) says.
- **Not a wall on the computer:** a hostile program running as you could run commands without pocket.
- **Other ssh sessions:** The ancestry check also admits another ssh login as the same user and agents started over ssh, such as a headless `claude -p`.

## Remove pocket

**A device's key and pocket itself come off by hand.**

- **Shut out one device:** on each computer, delete that device's line in `~/.ssh/authorized_keys`. It starts `restrict,command="` with the path to `pocket` and `--door` (or the older path to `pocket` or `phone`, before updating the key line) and ends with the device's public key.
- **Uninstall:** delete `~/.local/bin/pocket`, `~/.local/bin/phone` if pocket wrote it (it was pocket's name before the rename), the folder `~/.local/share/pocket`, and every device's line in `~/.ssh/authorized_keys`.
- **The shortcut:** on each device, delete the `Pocket` shortcut in the Shortcuts app, and `Attach` if you made it. Delete `Lob` too if you made it.
- **The Claude Code plugin:** if you installed it, run `claude plugin uninstall pocket@pocket`, and `claude plugin marketplace remove pocket` if you added the marketplace.
- **Key backups:** each `pocket key add` that adds a new key or updates an older line leaves `~/.ssh/authorized_keys.bak-pocket-<date>-<time>.<suffix>`, a copy of the file as it was. They hold the keys it had, so delete them once you no longer want those.
- **Your settings and entries:** `~/.config/pocket` holds the config, hosts, deny and `tell-queues` files and any `config.bak.XXXXXX` backups, and `~/.local/state/pocket` (your `state_dir`) holds the queue, the tap log and the shortcut it made. Delete them too if you want nothing left.
