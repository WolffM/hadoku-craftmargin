#!/usr/bin/env bash
# Copies Tradewinds into the WoW: Forever AddOns folder and fetches prices for it.
#   tools/install.sh            install or update the addon, refresh prices once
#   tools/install.sh --timer    also keep prices fresh with a systemd user timer
#   tools/install.sh --no-timer remove that timer
# The first time, say where the game is: TRADEWINDS_WOW_DIR=/path/to/_forever_ tools/install.sh
# It is remembered in ~/.config/tradewinds/wow_dir for this script, the updater and the tests.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
config_dir=${XDG_CONFIG_HOME:-$HOME/.config}/tradewinds
unit_dir=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
# Days of hourly publishes the updater keeps in its cache, for looking back at prices
# hour by hour: about 3 MB a day for two houses.
archive_days=${TRADEWINDS_ARCHIVE_DAYS:-90}

if [ "${1:-}" = "--no-timer" ]; then
	systemctl --user disable --now tradewinds-prices.timer
	rm -f "$unit_dir/tradewinds-prices.timer" "$unit_dir/tradewinds-prices.service"
	systemctl --user daemon-reload
	echo "Price timer removed."
	exit 0
fi

wow_dir=${TRADEWINDS_WOW_DIR:-$(cat "$config_dir/wow_dir" 2>/dev/null || true)}
if [ -z "$wow_dir" ]; then
	echo "Where is the game? Run once with TRADEWINDS_WOW_DIR set to your _forever_ folder." >&2
	exit 1
fi
addons="$wow_dir/Interface/AddOns"
if [ ! -d "$addons" ]; then
	echo "No AddOns folder at $addons (set TRADEWINDS_WOW_DIR to your _forever_ folder)" >&2
	exit 1
fi
mkdir -p "$config_dir"
printf '%s\n' "$wow_dir" > "$config_dir/wow_dir"

# Data/ belongs to the updater, so the copy leaves it alone.
mkdir -p "$addons/Tradewinds"
rsync -a --delete --exclude 'Data/' "$root/Tradewinds/" "$addons/Tradewinds/"
echo "Addon copied to $addons/Tradewinds"

TRADEWINDS_WOW_DIR="$wow_dir" python3 -B "$root/tools/update_prices.py" --archive-days "$archive_days"

if [ "${1:-}" = "--timer" ]; then
	mkdir -p "$unit_dir"
	cat > "$unit_dir/tradewinds-prices.service" <<EOF
[Unit]
Description=Tradewinds: fetch WoW Forever auction prices from Umbral Market

[Service]
Type=oneshot
Environment="TRADEWINDS_WOW_DIR=$wow_dir"
ExecStart=/usr/bin/python3 -B "$root/tools/update_prices.py" --archive-days $archive_days
EOF
	cat > "$unit_dir/tradewinds-prices.timer" <<EOF
[Unit]
Description=Tradewinds: check for new auction prices

[Timer]
OnCalendar=*:00/2
AccuracySec=30s

[Install]
WantedBy=timers.target
EOF
	systemctl --user daemon-reload
	systemctl --user enable --now tradewinds-prices.timer
	# A timer that was already running keeps its old schedule until it is restarted.
	systemctl --user restart tradewinds-prices.timer
	echo "Price timer enabled: checks every 2 minutes, and asks for a house once per hourly scan."
fi
