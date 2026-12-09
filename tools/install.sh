#!/usr/bin/env bash
# Copies CraftMargin into the WoW: Forever AddOns folder and fetches prices for it.
#   tools/install.sh            install or update the addon, refresh prices once
#   tools/install.sh --timer    also keep prices fresh with a systemd user timer
#   tools/install.sh --no-timer remove that timer
# The first time, say where the game is: CRAFTMARGIN_WOW_DIR=/path/to/_forever_ tools/install.sh
# It is remembered in ~/.config/craftmargin/wow_dir for this script, the updater and the tests.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
config_dir=${XDG_CONFIG_HOME:-$HOME/.config}/craftmargin
unit_dir=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user

if [ "${1:-}" = "--no-timer" ]; then
	systemctl --user disable --now craftmargin-prices.timer
	rm -f "$unit_dir/craftmargin-prices.timer" "$unit_dir/craftmargin-prices.service"
	systemctl --user daemon-reload
	echo "Price timer removed."
	exit 0
fi

wow_dir=${CRAFTMARGIN_WOW_DIR:-$(cat "$config_dir/wow_dir" 2>/dev/null || true)}
if [ -z "$wow_dir" ]; then
	echo "Where is the game? Run once with CRAFTMARGIN_WOW_DIR set to your _forever_ folder." >&2
	exit 1
fi
addons="$wow_dir/Interface/AddOns"
if [ ! -d "$addons" ]; then
	echo "No AddOns folder at $addons (set CRAFTMARGIN_WOW_DIR to your _forever_ folder)" >&2
	exit 1
fi
mkdir -p "$config_dir"
printf '%s\n' "$wow_dir" > "$config_dir/wow_dir"

# Data/ belongs to the updater, so the copy leaves it alone.
mkdir -p "$addons/CraftMargin"
rsync -a --delete --exclude 'Data/' "$root/CraftMargin/" "$addons/CraftMargin/"
echo "Addon copied to $addons/CraftMargin"

CRAFTMARGIN_WOW_DIR="$wow_dir" python3 -B "$root/tools/update_prices.py"

if [ "${1:-}" = "--timer" ]; then
	mkdir -p "$unit_dir"
	cat > "$unit_dir/craftmargin-prices.service" <<EOF
[Unit]
Description=CraftMargin: fetch WoW Forever auction prices from Umbral Market

[Service]
Type=oneshot
Environment="CRAFTMARGIN_WOW_DIR=$wow_dir"
ExecStart=/usr/bin/python3 -B "$root/tools/update_prices.py"
EOF
	cat > "$unit_dir/craftmargin-prices.timer" <<EOF
[Unit]
Description=CraftMargin: check for new auction prices

[Timer]
OnCalendar=*:05/10
AccuracySec=30s

[Install]
WantedBy=timers.target
EOF
	systemctl --user daemon-reload
	systemctl --user enable --now craftmargin-prices.timer
	# A timer that was already running keeps its old schedule until it is restarted.
	systemctl --user restart craftmargin-prices.timer
	echo "Price timer enabled: checks every 10 minutes, and asks for a house once per hourly scan."
fi
