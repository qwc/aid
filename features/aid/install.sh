#!/bin/bash
# Dev Container Feature install script; also used by the Dockerfile.
# Options arrive as upper-case env vars without separators (CLAUDEVERSION, ...).
set -e
here=$(cd "$(dirname "$0")" && pwd)
CLAUDEVERSION=${CLAUDEVERSION:-latest}
NPMREGISTRY=${NPMREGISTRY:-https://registry.npmjs.org/}
PLAYWRIGHT=${PLAYWRIGHT:-true}
REFLECTOR=${REFLECTOR:-true}

pacman-key --init
pacman-key --populate archlinux
pacman --noconfirm -Sy archlinux-keyring

if [ "$REFLECTOR" = true ]; then
  pacman --noconfirm -S --needed reflector
  reflector -l 5 -p https --save /etc/pacman.d/mirrorlist \
    || echo "reflector failed, keeping the default mirrorlist"
fi

mapfile -t pkgs < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$here/packages.txt" | grep -v '^$')
pacman --noconfirm -Syu --needed "${pkgs[@]}"
rm -rf /var/cache/pacman/pkg/*

# Optional corporate root CAs shipped next to this script
if ls "$here"/certs/*.crt >/dev/null 2>&1; then
  cp "$here"/certs/*.crt /etc/ca-certificates/trust-source/anchors/
  update-ca-trust
fi
export NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt

npm config set --global registry "$NPMREGISTRY"
npm install -g --include=optional "@anthropic-ai/claude-code@$CLAUDEVERSION"
# The package's postinstall puts the platform-native binary in place. Newer npm
# versions may skip install scripts, so run it explicitly and fail the build
# here rather than at the first "claude" call.
node "$(npm root -g)/@anthropic-ai/claude-code/install.cjs"
claude --version

if [ "$PLAYWRIGHT" = true ]; then
  # Browsers go to a shared path so the (runtime-created) host user can use them
  export PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1
  npm install -g @executeautomation/playwright-mcp-server
  # Use the playwright version the MCP server depends on
  (cd "$(npm root -g)/@executeautomation/playwright-mcp-server" && \
    env -u PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD npx --no-install playwright install chromium)
  chmod -R a+rX /opt/ms-playwright
fi
npm cache clean --force

# Login shells (devcontainer exec, ssh) get the same env as the image ENV
cat > /etc/profile.d/aid.sh <<'P'
export NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt
export PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright
export DISABLE_AUTOUPDATER=1
P

# Option names are upper-cased by the dev container tooling (HOSTUSER, ...);
# no sudo rights are granted to this user.
if [ -n "${HOSTUSER:-}" ]; then
  uid=${HOSTUID:-1000}; gid=${HOSTGID:-1000}
  home=${HOSTHOME:-/home/$HOSTUSER}; shell=${HOSTSHELL:-/bin/bash}
  [ -x "$shell" ] || shell=/bin/bash
  getent group "$gid" >/dev/null || groupadd -g "$gid" "$HOSTUSER" 2>/dev/null || groupadd -g "$gid" "aid$gid"
  old=$(getent passwd "$uid" | cut -d: -f1 || true)
  if [ -n "$old" ] && [ "$old" != "$HOSTUSER" ]; then userdel "$old" || true; fi
  id "$HOSTUSER" >/dev/null 2>&1 || useradd -M -d "$home" -u "$uid" -g "$gid" -s "$shell" "$HOSTUSER"
  mkdir -p "$home" && chown "$uid:$gid" "$home"
fi
