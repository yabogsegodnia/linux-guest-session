#!/bin/bash
# Installs or updates the guest session. Run: sudo ./install.sh   (safe to run again)
# Settings below can be overridden from the environment, e.g. sudo PAM_SERVICE=sddm ./install.sh
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }

GUEST=guest                                  # fixed: sbin/guest-reset and the polkit rule use this name
PAM_SERVICE=${PAM_SERVICE:-greetd}           # your display manager's PAM file: greetd, sddm, lightdm, gdm-password
HIDE_UUIDS=${HIDE_UUIDS:-}                   # space-separated filesystem UUIDs to hide from file managers
TPL=/usr/local/share/guest-session/home
PAM_FILE=/etc/pam.d/$PAM_SERVICE
[ -f "$PAM_FILE" ] || { echo "no $PAM_FILE: set PAM_SERVICE to your display manager" >&2; exit 1; }

if ! id "$GUEST" >/dev/null 2>&1; then
  read -r -p "Create user '$GUEST' with an EMPTY password (anyone at this computer can log in)? [y/N] " ok
  [ "$ok" = y ] || [ "$ok" = Y ] || { echo "aborted"; exit 1; }
  useradd -m -s /bin/bash "$GUEST"
  passwd -d "$GUEST"
fi

install -o root -g root -m 755 sbin/guest-reset /usr/local/sbin/
install -o root -g root -m 755 -d /usr/local/lib/guest-session/chat
install -o root -g root -m 644 chat/server.py chat/index.html chat/system-prompt.md /usr/local/lib/guest-session/chat/

# Home template: shell dotfiles from /etc/skel plus this repo's home/ (desktop settings, launchers).
rm -rf "$TPL" && mkdir -p "$TPL"
cp -a /etc/skel/. "$TPL/"
cp -a home/. "$TPL/"
chown -R root:root /usr/local/share/guest-session

# Restore the home folder at every guest login (pam_exec runs guest-reset before the session starts).
line='session    optional     pam_exec.so quiet /usr/local/sbin/guest-reset'
if ! grep -q guest-reset "$PAM_FILE"; then
  cp -n "$PAM_FILE" "$PAM_FILE.before-guest-session"
  sed -i "0,/^session/s||$line\n&|" "$PAM_FILE"
fi

# Kill everything the guest left running at logout.
mkdir -p /etc/systemd/logind.conf.d
printf '[Login]\nKillUserProcesses=yes\nKillOnlyUsers=%s\n' "$GUEST" > /etc/systemd/logind.conf.d/guest-session.conf

# ReGreet only: preselect Plasma for the guest.
state=/var/lib/regreet/state.toml
if [ -f "$state" ] && ! grep -q "^$GUEST = " "$state"; then
  sed -i "/^\[user_to_last_sess\]/a $GUEST = \"Plasma (Wayland)\"" "$state"
fi

# Internal disks: hidden from file managers, and no udisks action that would ask for an admin password.
rules=/etc/udev/rules.d/66-guest-session-hide.rules
: > "$rules"
for uuid in $HIDE_UUIDS; do
  printf 'SUBSYSTEM=="block", ENV{ID_FS_UUID}=="%s", ENV{UDISKS_IGNORE}="1"\n' "$uuid" >> "$rules"
done
[ -s "$rules" ] || rm -f "$rules"
udevadm control --reload
install -o root -g root -m 644 etc/49-guest-session.rules /etc/polkit-1/rules.d/

echo "installed. Next, as your own user (not root), start the help chat:"
echo "  cp systemd/guest-chat.service ~/.config/systemd/user/ && systemctl --user enable --now guest-chat"
