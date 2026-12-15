#!/bin/bash
# Lets the current user turn Low Power Mode on and off without a password, and nothing else.
# Run once: scripts/install-sudoers.sh (asks for your password).
set -euo pipefail
USER_NAME="$(id -un)"
TMP="$(mktemp)"
cat > "$TMP" <<RULE
$USER_NAME ALL=(root) NOPASSWD: /usr/bin/pmset -a lowpowermode 0, /usr/bin/pmset -a lowpowermode 1
RULE
sudo visudo -cf "$TMP"
sudo install -m 0440 -o root -g wheel "$TMP" /etc/sudoers.d/mac-remote
rm -f "$TMP"
echo "Installed /etc/sudoers.d/mac-remote"
