# Notifications

**On this page:** [Sending a message](#sending-a-message) · [Open a session from a notification](#open-a-session-from-a-notification) · [Keys](#keys) · [If you already have a push script](#if-you-already-have-a-push-script) · [The notification](#the-notification) · [Pushover settings we recommend](#pushover-settings-we-recommend)

## Sending a message

`pocket push` sends one [Pushover](https://pushover.net) message from the computer you run it on.

```bash
pocket push "Build" "The tests passed on main." 0 https://example.org/run/12 "Open the run"
```

The arguments, in order: `TITLE MESSAGE [PRIORITY] [URL] [URL_TITLE] [html]`.

- **Title and message:** both are needed.
- **Priority:** `-1`, `0` (the default, also when empty) or `1`.
- **Link:** `URL` starts with `http://`, `https://` or `shortcuts://`. `URL_TITLE` needs a `URL`. An Attach link's `text` may hold only letters, digits and `. _ : -`, after percent-decoding; push refuses any other.
- **HTML:** the sixth argument is `html` or empty. With `html`, the message may use `<b>`, `<i>`, `<u>`, `<font color="...">` and `<a href="...">`. With no link, pass `"" ""` before it. A link in the message must be written `href="http://..."` or `href="https://..."` (single quotes work too), and the text `shortcuts:` is refused anywhere in it. Give a `shortcuts://` link as the `URL`.

It exits 0 when Pushover answers 200 (or `push_backend=none`, which sends nothing), 1 when the send or a key command fails, and 2 for an argument it refuses, a text that looks like a secret among them.

**Pushover's servers see the text.**
- **Not end-to-end encrypted:** pushes are not end-to-end encrypted today: Pushover, the tested channel, and any other push service can read them. End-to-end encryption is on the [roadmap](roadmap.md#end-to-end-encryption).
- **What to send:** summaries, nothing private. The link is a convenience: the text must make sense without it.
- **What is checked:** a title, message or link title that looks like it holds a secret is refused. Links in the message, and the `URL`, are not checked for secrets, so keep secrets out of them yourself.

### Open a session from a notification

**Build the Attach shortcut on a Mac with `pocket shortcut make attach`.** It uses the same signing step as the approval shortcut and writes `Attach.plist` and `Attach.shortcut` under `state_dir/shortcut/`.

- **Settings:** set `attach_command` and `attach_app` in your config first. The defaults are `tmux attach -t` and `com.apple.Terminal` (Mac only). For a phone or tablet, use the bundle identifier of its installed terminal app. Rebuild and import again after changing either setting.
- **Import:** the command prints a local `file://` import link for the signed file on the Mac. Open it to add Attach in Shortcuts, then use iCloud Sync or AirDrop the signed file to your phone. For a link, use `pocket shortcut make attach --send`. Use no other link. Keep its name `Attach`; the approval shortcut must not be named Attach, so give it a different `shortcut_name`. The approval shortcut holds the host names and user names of every computer in the hosts file. Attach holds `attach_command` as written and the app's name. Pocket puts no key or password in either file. Never put one in `attach_command`.
- **Delivery:** The link uses plain HTTP, so the names cross your network unencrypted. The push service sees the link. Anyone with the link who can reach the Mac can take the file.
- **Actions:** Text combines the command prefix, one space and Shortcut Input. Copy to Clipboard copies that text on the device. Open App brings your terminal forward. Connect to your computer there, then paste and review the command before running it.
- **First tap:** allow the clipboard and app permissions if asked. Confirm that the terminal opens and pasting yields the expected command and session. Opening the app does not open an SSH connection.

Use this tap URL, with the session name percent-encoded, as the fourth argument to `pocket push`:

```text
shortcuts://run-shortcut?name=Attach&input=text&text=<session>
```

For example, session `demo` copies `tmux attach -t demo` with the defaults. The session name keeps only letters, digits and `. _ : -`: Attach drops any other character before copying, so a link cannot add a second line or another command. The shortcut uses Open App rather than an `ssh://` link.

The run URL follows [Apple's Shortcuts URL scheme](https://support.apple.com/guide/shortcuts/run-a-shortcut-from-a-url-apd624386f42/ios).

More on Attach, with bundle identifiers for iOS terminal apps: [Attach to a session](attach.md).

### Keys

You need a Pushover account and its app on the iPhone or iPad ([Pushover's apps](https://pushover.net/clients)). You need two keys from it: your user key, shown on your [Pushover dashboard](https://pushover.net/dashboard), and the token of an application you [register there](https://pushover.net/apps/build). Pocket stores neither. It runs two commands you name, each time it sends, and each prints one key. Any command that prints the key works. On a Mac, the Keychain's `security` command needs nothing extra. In `~/.config/pocket/config`:

```
notify=pushover
push_user_key_command=/usr/bin/security find-generic-password -s pocket-pushover-user -w
push_app_token_command=/usr/bin/security find-generic-password -s pocket-pushover-app -w
```

Store each key once with `security add-generic-password -a "$USER" -s pocket-pushover-user -w`, which asks for it (and the same with `pocket-pushover-app`). Elsewhere, name a small script of your own that prints the key from wherever you keep it.

[tackroom](https://github.com/jerrydboonstra/tackroom) is a separate tool that keeps the Pushover keys and prints them to the command; it works here too:

```
push_user_key_command=/path/to/tackroom get <your-user-key-scope>
push_app_token_command=/path/to/tackroom get <your-app-token-scope>
```

The scope names are yours.

- **No shell:** the line is split on blanks and run as it is: no quoting, `~`, `$VAR` or pipes. For anything more, point it at a script of your own.
- **One line:** the command prints the key on one line and exits 0. Its error output is not shown.
- **Where the key goes:** to `curl` on its standard input, never as an argument, and Pocket writes it to no file.

### If you already have a push script

A script that takes the same six arguments becomes one line:

```bash
#!/usr/bin/env bash
exec pocket push "$@"
```

Put `pocket` on the `PATH` of whatever calls it, or write its full path. `notify=command` can keep naming that script.

## The notification

The five pictures of a notification, from banner to result, are in the README's [See it work](../README.md#see-it-work).

Without Pushover, `notify=command` sends the same title, message and link through a program of your own on an SSH-reachable `notify_host`: you provide and test delivery, and Pushover is the channel pocket is tested with. The default, `notify=none`, sends no alert, so there is no link to tap.


**With `notify=pushover`, `ask` sends the notification through `pocket push`.**

- **With a `notify_host`:** `ask` runs `~/.local/bin/pocket push` there over ssh. Install pocket on that host and set the two key commands in its config. Its login shell must be bash or zsh, as for `notify=command`.
- **Keys:** they are read and used on that host and never cross the link.
- **With no `notify_host`:** the same happens on this computer.
- **Content:** the same title, message and link as for `notify=command`, described below.

**With `notify=command`, `ask` opens an ssh connection to `notify_host` and runs `notify_command` there.**
- **What it sends:** why, the `--does` line, who asked, for what item and when, plus a link that opens your shortcut at that entry. It never sends the command text. Pushes are not end-to-end encrypted today: whatever service your program uses can read them. End-to-end encryption is on the [roadmap](roadmap.md#end-to-end-encryption).
- **If the send fails:** the entry stays queued and `ask` warns you.
- **Shell:** the login shell on `notify_host` must be bash or zsh.

**The notification has a title and a message.**

- **Title:** plain text: the mark, the label and `--does`, or `--why` when there is no `--does`; that text is cut at 80 characters.
- **Message:** a few lines of HTML: with a `--does` title, the `--why` line in bold first, then `Go runs it · Skip drops it`, then who asked, on what item, and the time. A handoff's push has `Copy puts it on your clipboard · Skip drops it` there, then `Needs the current Pocket Shortcut`. `&`, `<` and `>` are escaped.
- **HTML:** the sixth argument, `html`, tells your program, or `pocket push`, to send the message as HTML.

## Pushover settings we recommend

**We recommend these settings for Pocket's notifications; the first needs nothing turned on.** Most are in the Pushover app's settings on your phone or tablet; quiet hours are set on Pushover's website. Menu names can differ between app versions.

- **Notification dismissal sync:** built into the Pushover app on iPhone and iPad, with nothing to turn on: dismissing a notification on one device clears it on your others, though iOS may [clear the others late](https://support.pushover.net/i159-clearing-deleting-notifications-across-devices).
- **Auto-open URLs:** on, in the Pushover app under Settings → Advanced settings → URL Settings, so tapping a notification opens its link: for an `ask`, the approval card with Go, Skip and Full command by default, or Full command and Skip with `read_before_go=on`.
- **Quiet hours:** on, with your night's hours, on Pushover's [Quiet Hours page](https://pushover.net/settings/quiet_hours). `ask` sends its notifications at priority `0`, so during quiet hours they [arrive silently](https://pushover.net/api#priority); a push you send yourself with `1` as its third argument (the **Priority** argument, [above](#sending-a-message)) still sounds.
- **Show the message date and time:** on, in the Pushover app's settings, so you can see how old an approval is before you tap Go.
- **Critical alerts:** off: the Pushover app's "[Critical Alerts for high-priority](https://support.pushover.net/i234-override-silent-on-iphone)" setting. With it on, a push you send at priority `1` sounds even with the silent switch on or a Focus set. Pocket's own `ask` notifications go at priority `0`, so they never need it.
