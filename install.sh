#!/bin/bash
# Install asb (agent-sandbox) for the current user; no sudo. Links the command into
# ~/.local/bin and its Tab completion where bash-completion finds it. Run it again after moving
# this folder. The images are built on first use (or now with: asb build).
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")

command -v podman >/dev/null || { echo "❌ asb needs Podman (Ubuntu/Debian: sudo apt install podman)"; exit 1; }
/usr/bin/python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))' 2>/dev/null \
    || { echo "❌ asb needs /usr/bin/python3, version 3.8 or newer"; exit 1; }
if ! grep -q "^$(id -un):" /etc/subuid 2>/dev/null; then
    echo "⚠️  No subordinate uids for $(id -un) in /etc/subuid; rootless Podman needs them" \
         "(sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 $(id -un))"
fi

mkdir -p ~/.local/bin ~/.local/share/bash-completion/completions
ln -sfn "$here/asb" ~/.local/bin/asb
ln -sfn "$here/completion/asb.bash" ~/.local/share/bash-completion/completions/asb
echo "✅ asb → ~/.local/bin/asb (Tab completion in new terminals)"
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) echo "⚠️  ~/.local/bin isn't on your PATH; add it in ~/.bashrc" ;;
esac
if [ "$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)" != yes ]; then
    echo "ℹ️  Sandboxes stop when you log out. To keep them running: loginctl enable-linger"
fi
echo "Next: asb new NAME --tools claude   (asb help lists everything)"
