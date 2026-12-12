#!/usr/bin/env bash
# Runs every Tradewinds test: Lua syntax, the addon against a hand-made fixture, the
# updater and its Windows launcher, and the addon against the data files of the installed copy.
#   tests/run_tests.sh                 all of it; fails when the addon is not installed
#   tests/run_tests.sh --fixture-only  without the installed copy, as CI runs it
#   tests/run_tests.sh <data dir>      against the data files in another folder
# Needs Lua 5.1 (the version the game runs); builds it under ~/.cache on first use.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
fixture_only=false
if [ "${1:-}" = "--fixture-only" ]; then
	fixture_only=true
	shift
fi
wow_dir=${TRADEWINDS_WOW_DIR:-$(cat "${XDG_CONFIG_HOME:-$HOME/.config}/tradewinds/wow_dir" 2>/dev/null || true)}
data_dir=${1:-"$wow_dir/Interface/AddOns/Tradewinds/Data"}

lua_home=${XDG_CACHE_HOME:-$HOME/.cache}/tradewinds/lua-5.1.5
if [ ! -x "$lua_home/src/lua" ]; then
	echo "Building Lua 5.1.5 into $lua_home"
	mkdir -p "$(dirname "$lua_home")"
	archive=$(mktemp)
	curl -fsS -o "$archive" https://www.lua.org/ftp/lua-5.1.5.tar.gz
	echo "2640fc56a795f29d28ef15e13c34a47e223960b0240e8cb0a82d9b0738695333  $archive" | sha256sum -c --quiet
	tar xzf "$archive" -C "$(dirname "$lua_home")"
	rm -f "$archive"
	make -s -C "$lua_home" posix >/dev/null
fi
lua=$lua_home/src/lua
luac=$lua_home/src/luac

echo "== Lua syntax"
"$luac" -p "$root"/Tradewinds/*.lua "$root"/tests/*.lua "$root"/tests/fixture/*.lua "$root"/tools/*.lua
echo "ok"

echo "== Addon against the fixture"
"$lua" "$root/tests/test_addon.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_transfer.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_holdings.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_history.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_trades.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_tooltip.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_scan.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_speculation.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_writs.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_crates.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_disenchant.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_disenchanted.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_stocked.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_vendored.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_twink.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_auction.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_minimap.lua" "$root/Tradewinds" "$root/tests/fixture"
"$lua" "$root/tests/test_advance.lua" "$root/Tradewinds" "$root/tests/fixture"

echo "== Updater"
python3 -B "$root/tests/test_updater.py"
python3 -B "$root/tests/test_windows_updater.py"
python3 -B "$root/tests/test_install.py"

echo "== Recipe sources"
python3 -B "$root/tests/test_sources.py"

if $fixture_only; then
	exit 0
fi

echo "== Addon against the installed data"
if [ -f "$data_dir/Prices.lua" ] && [ -f "$data_dir/Recipes.lua" ] && [ -f "$data_dir/Sources.lua" ]; then
	"$luac" -p "$data_dir/Prices.lua" "$data_dir/Recipes.lua" "$data_dir/Sources.lua"
	"$lua" "$root/tests/test_real_data.lua" "$root/Tradewinds" "$data_dir"
else
	echo "FAIL no data files in $data_dir: run tools/install.sh first" >&2
	exit 1
fi
