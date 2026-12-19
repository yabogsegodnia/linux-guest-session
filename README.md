<p align="center"><img src="docs/icon.svg" width="112" alt="linux-guest-session icon"></p>

<h1 align="center">linux-guest-session</h1>

<p align="center">A passwordless guest account for a Linux desktop that comes back clean at every login, with a local help chat for visitors.</p>

<p align="center">
  <img src="https://img.shields.io/badge/license-MIT-2b2b2b" alt="MIT">
  <img src="https://img.shields.io/badge/shell-bash-2b2b2b" alt="bash">
  <img src="https://img.shields.io/badge/desktop-KDE%20Plasma-2b2b2b" alt="KDE Plasma">
</p>

Windows and macOS used to ship a guest account; most Linux desktops don't. When a friend or a relative needs the computer for an hour, you either hand over your own session or create a user that slowly fills with their logins and downloads. This repo sets up a `guest` user that anyone can pick at the login screen without a password. Every login restores its home folder from a template, every logout kills whatever the guest left running, and internal disks stay out of reach.

<p align="center"><img src="docs/flow.svg" width="720" alt="Login, reset, session, logout"></p>

## Features

- Guest login without a password from the normal login screen.
- Clean start every time: a `pam_exec` hook kills leftover guest processes and `rsync`s the home folder back to a template before the session opens.
- Logout really ends the session: `logind` is told to kill every guest process (and only the guest's).
- No admin password prompts: a polkit rule denies the guest every udisks action except mounting, unlocking and ejecting removable drives, so USB sticks work and internal disks don't. Optional udev rules hide chosen partitions from file managers altogether.
- Taskbar pins set up at login (KDE Plasma) and KWallet turned off, so the guest never sees a "create wallet" dialog.
- A help chat for visitors: a small local web page backed by [Claude Code](https://docs.anthropic.com/en/docs/claude-code) in print mode, with no tools, no MCP servers and none of your settings or memory. It runs as your user on 127.0.0.1 and can read nothing on the machine.

<p align="center"><img src="docs/chat.png" width="560" alt="Help chat"></p>

## Requirements

- Linux with systemd, PAM, polkit and `rsync`
- A display manager that uses PAM. Tested with greetd + ReGreet; SDDM, LightDM and GDM should work with `PAM_SERVICE` set (see below), but I have not tried them
- KDE Plasma for the taskbar pins and the KWallet setting; the rest works with any desktop
- For the help chat: Python 3, the `claude` CLI logged in on your account, and Chromium (the launcher opens the chat as an app window; change `Exec=` in `home/.local/share/applications/guest-help.desktop` for another browser)

## Install

```sh
git clone https://github.com/yabogsegodnia/linux-guest-session
cd linux-guest-session
sudo PAM_SERVICE=greetd ./install.sh      # sddm, lightdm or gdm-password for other display managers
```

The script asks before creating the `guest` user with an empty password. It backs up your PAM file to `/etc/pam.d/<service>.before-guest-session` before adding one line to it, and it is safe to run again after you change something.

To hide internal partitions from the guest's file manager, pass their filesystem UUIDs (`lsblk -f` shows them):

```sh
sudo HIDE_UUIDS="1234abcd-... 5678ef01-..." ./install.sh
```

Then, as your normal user, start the help chat:

```sh
cp systemd/guest-chat.service ~/.config/systemd/user/
systemctl --user enable --now guest-chat
```

To keep your own Claude account details out of the chat's context entirely, create a separate token with `claude setup-token` and save it to `~/.config/guest-chat/oauth-token`. The server then runs Claude with its own config directory.

## Customizing

- What the guest starts with is `home/` in this repo plus `/etc/skel`. Put desktop settings, bookmarks or launchers there and run `install.sh` again. Changes made inside the guest session are lost at the next login by design.
- Pinned taskbar apps: edit `LAUNCHERS` in `home/.local/bin/guest-panel`.
- The chat's instructions are in `chat/system-prompt.md`. Tell it what apps the guest has; it answers in the guest's language. `GUEST_CHAT_MODEL` (default `haiku`) and `GUEST_CHAT_CLAUDE` override the model and the CLI path in the service.

## Uninstall

```sh
sudo PAM_SERVICE=greetd ./uninstall.sh                 # keeps the guest user
sudo PAM_SERVICE=greetd ./uninstall.sh --remove-user   # also deletes it and its home
systemctl --user disable --now guest-chat
```

## Security notes

This is a convenience account for people you let sit at your computer, not a sandbox against an attacker.

- The guest is a normal local user. It can read every world-readable file on the system. Check your home directory permissions (`chmod 700 ~`) and look for world-writable directories that other users run code from: `find / -xdev -type d -perm -0002 ! -perm -1000 2>/dev/null`.
- Anything plugged in (USB sticks) is available to the guest, as intended.
- The help chat accepts requests only with a `127.0.0.1:8765` Host header and a JSON content type, so web pages open in the guest's browser cannot post to it. It does not log questions.
- A guest can still reboot or shut down the machine from the menu, like any local user.

## License

MIT
