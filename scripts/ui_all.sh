#!/usr/bin/env bash
# すべての画面を模擬環境で組み立て、PC とスマホ（横持ち）の画像にする：build/ui/*.png
# 重なり・はみ出しの確認用（見た目の細部は Studio で確認する）
set -euo pipefail
cd "$(dirname "$0")/.."
T="${RBXTOOLS:-$HOME/.local/rbxtools}"
for scene in battle battle_allies battle_dead battle_result battle_result_closed lobby_starter lobby_tutorial lobby_board lobby_loadout lobby_gacha lobby_guild lobby_guild_board lobby_exchange lobby_profile lobby_settings; do
  for device in pc phone; do
    "$T/lune" run scripts/ui_snapshot.luau "$scene" "$device" >/dev/null
    "$T/lune" run scripts/ui_snapshot.luau "$scene" "$device" en >/dev/null
  done
done
PYTHONIOENCODING=utf-8 python scripts/render_ui.py all
