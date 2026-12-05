#!/usr/bin/env bash
# Remove ddc-volume. Your output's volume stays where it is, but PipeWire will
# attenuate audio again on the next volume change (normal Linux behaviour), and
# the monitor keeps whatever speaker volume it was last set to.
set -uo pipefail

WP_SCRIPTS="${XDG_DATA_HOME:-$HOME/.local/share}/wireplumber/scripts"
WP_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/wireplumber/wireplumber.conf.d"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"

systemctl --user disable --now ddc-volume.service 2>/dev/null
rm -f "$UNITS/ddc-volume.service"
# Remove our symlinks and restore anything install.sh backed up in their place.
for path in "$HOME/.local/bin/ddc-volume" "$WP_SCRIPTS/ddc-volume" "$WP_CONF/60-ddc-volume.conf"; do
    [[ -L "$path" ]] && rm -f "$path"
    if [[ -e "$path.bak" && ! -e "$path" && ! -L "$path" ]]; then
        mv "$path.bak" "$path"; echo "restored $path from $path.bak"
    fi
done
systemctl --user daemon-reload
systemctl --user restart wireplumber
rm -rf "${XDG_RUNTIME_DIR:-/tmp}/ddc-volume"
echo "ddc-volume removed. Tip: set your monitor's speaker volume to 100 and use the system volume as before."
