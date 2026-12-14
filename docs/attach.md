# Attach to a session

**Attach takes you from a notification to a terminal session. It is optional: it needs a terminal app, and by default tmux on the computer.** A push carries a link that runs the Attach shortcut with a session name. Attach copies the attach command and the name, then opens your terminal app; you connect and paste. How to build it and send the link: [Open a session from a notification](notifications.md#open-a-session-from-a-notification).

## What Attach does

- **The link:** a push's link runs the Attach shortcut with a session name as its input.
- **The copy:** Attach keeps only letters, digits and `. _ : -` of the name, puts `attach_command` and one space before it, and copies the result.
- **The app:** Attach then opens the terminal app named by `attach_app`. It opens the app only: it does not connect for you.
- **You:** connect to your computer in the terminal app, paste, read the command and run it.

## Settings

Two config keys shape Attach. Set them in `~/.config/pocket/config` (the full list is in [Reference](reference.md#config)), then run `pocket shortcut make attach` again and import the new shortcut: the settings are built into it.

- **`attach_command`:** the command put before the session name. The default is `tmux attach -t`.
- **`attach_app`:** the bundle identifier of the terminal app Attach opens, a dotted name such as `com.crystalnix.ServerAuditor`. **On a phone or tablet you must set this**: the default, `com.apple.Terminal`, is the Mac's Terminal, so set it to the terminal app you use there.

## Terminal apps

Bundle identifiers for four iOS terminal apps, each from Apple's App Store lookup. Use the one for the app you have.

- **Termius:** `com.crystalnix.ServerAuditor`, from [Apple's lookup](https://itunes.apple.com/lookup?id=549039908); tested with Attach.
- **Blink Shell:** `sh.blink.blinkshell`, from [Apple's lookup](https://itunes.apple.com/lookup?id=1594898306); not yet tested with Attach.
- **Secure ShellFish:** `com.appliedphasor.secure-shellfish`, from [Apple's lookup](https://itunes.apple.com/lookup?id=1336634154); not yet tested with Attach.
- **a-Shell:** `AsheKube.app.a-Shell`, from [Apple's lookup](https://itunes.apple.com/lookup?id=1473805438); not yet tested with Attach.

## The first tap

- **Shortcuts asks first:** the first time Attach copies or opens an app, Shortcuts asks for permission. Tap Allow, and Allow Always if it offers it, so later taps run straight through.
- **Several saved hosts:** a terminal app with more than one saved host may ask which one to open. Pick the computer that runs the session.
- **Check the paste:** the first time, check that the pasted text is the command and session you expected before you run it.

## The tap URL

Put this link, with the session name in place of `<session>`, in a push's link. A name of letters, digits and `. _ : -` needs no encoding:

```text
shortcuts://run-shortcut?name=Attach&input=text&text=<session>
```

For example, `pocket push "Build" "Session demo is waiting." 0 "shortcuts://run-shortcut?name=Attach&input=text&text=demo" "Attach"` copies `tmux attach -t demo` with the defaults. `pocket push` refuses an Attach link whose name holds any other character.

## Icons

- **In the Shortcuts app:** a shortcut shows a built-in colour and glyph, or an app's icon you pick in the shortcut's icon settings. Apple's guide, [Modify shortcut icons](https://support.apple.com/guide/shortcuts/apd5ad5a2128/ios), covers the colour and glyph; it doesn't name the app-icon choice, but picking Termius's icon for Attach that way has been tested and shows.
- **On the Home Screen:** a picture of your own, such as Pocket's mark, shows only on a Home Screen bookmark: see [A Home Screen icon](phone.md#a-home-screen-icon).
