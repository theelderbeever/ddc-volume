#!/usr/bin/env bash
# Install ddc-volume for the current user by symlinking this repo's files into
# place (so the repo stays the source of truth), then enable the service.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin"
WP_SCRIPTS="${XDG_DATA_HOME:-$HOME/.local/share}/wireplumber/scripts"
WP_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/wireplumber/wireplumber.conf.d"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"

for cmd in ddcutil pactl wpctl wireplumber; do
    command -v "$cmd" >/dev/null || { echo "missing dependency: $cmd" >&2; exit 1; }
done
ddcutil detect --terse 2>/dev/null | grep -q 'I2C bus' \
    || echo "warning: ddcutil found no DDC/CI display (check i2c-dev module / i2c group)" >&2

link() {  # link <target-in-repo> <path>
    mkdir -p "$(dirname "$2")"
    if [[ -e "$2" && ! -L "$2" ]]; then mv "$2" "$2.bak"; echo "backed up $2 -> $2.bak"; fi
    ln -sfn "$1" "$2"
    echo "linked $2"
}

link "$REPO/bin/ddc-volume"                                     "$BIN/ddc-volume"
link "$REPO/wireplumber/scripts/ddc-volume"                     "$WP_SCRIPTS/ddc-volume"
link "$REPO/wireplumber/wireplumber.conf.d/60-ddc-volume.conf"  "$WP_CONF/60-ddc-volume.conf"
# systemd unit is copied, not linked: linked units outside the search path are fragile
install -Dm644 "$REPO/systemd/ddc-volume.service" "$UNITS/ddc-volume.service"
echo "installed $UNITS/ddc-volume.service"

systemctl --user daemon-reload
# Start the daemon first and wait until it has pushed the output volume to the
# monitor, so that loading the hook (which stops PipeWire attenuating) never
# plays audio at the monitor's old, possibly full, volume.
RUN="${XDG_RUNTIME_DIR:-/tmp}/ddc-volume"
systemctl --user stop ddc-volume.service 2>/dev/null || true
rm -f "$RUN/written"
systemctl --user enable --now ddc-volume.service
echo "waiting for ddc-volume to set the monitor volume..."
for _ in $(seq 90); do
    [[ -s "$RUN/written" && "$(cat "$RUN/written")" == "$(cat "$RUN/state" 2>/dev/null)" ]] && break
    sleep 1
done
[[ -s "$RUN/written" ]] \
    || echo "warning: monitor volume not set yet; check: journalctl --user -u ddc-volume" >&2
# Restart only WirePlumber (not PipeWire) to load the hook: restarting PipeWire
# itself can leave Plasma's volume keys disconnected until kded6 is restarted.
systemctl --user restart wireplumber

echo
echo "Done. Check with: ddc-volume status"
