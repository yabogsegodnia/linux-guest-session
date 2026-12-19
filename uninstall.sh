#!/bin/bash
# Removes what install.sh added. The guest user and its home stay unless you pass --remove-user.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
PAM_SERVICE=${PAM_SERVICE:-greetd}
PAM_FILE=/etc/pam.d/$PAM_SERVICE
if [ -f "$PAM_FILE.before-guest-session" ]; then
  mv "$PAM_FILE.before-guest-session" "$PAM_FILE"
elif [ -f "$PAM_FILE" ]; then
  sed -i '/guest-reset/d' "$PAM_FILE"
fi
rm -f /usr/local/sbin/guest-reset /etc/systemd/logind.conf.d/guest-session.conf \
      /etc/polkit-1/rules.d/49-guest-session.rules /etc/udev/rules.d/66-guest-session-hide.rules
rm -rf /usr/local/lib/guest-session /usr/local/share/guest-session
udevadm control --reload
if [ "${1:-}" = --remove-user ]; then userdel -r guest; fi
echo "removed. As your own user: systemctl --user disable --now guest-chat"
