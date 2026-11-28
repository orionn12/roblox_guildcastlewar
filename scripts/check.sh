#!/usr/bin/env bash
# すべての検査：テスト → lint → 整形 → 型 → ビルド
set -euo pipefail
test -n "${GCW_DESIGN_DOCUMENT:-}" && test -f "$GCW_DESIGN_DOCUMENT" || {
    echo 'GCW_DESIGN_DOCUMENT must point to the current design document.' >&2
    exit 1
}
cd "$(dirname "$0")/.."
T="${RBXTOOLS:-$HOME/.local/rbxtools}"
python tests/test_client_processes.py

echo "== テスト (Lune)"
"$T/lune" run tests/run.luau
"$T/lune" run tests/sim_saved_language.luau
for EnglishDevice in pc phone pad; do
    "$T/lune" run tests/sim_english.luau "$EnglishDevice"
done
"$T/lune" run tests/sim_chat_bubble_visibility.luau
"$T/lune" run tests/sim_auto_match.luau
"$T/lune" run tests/sim_corps.luau fortress
"$T/lune" run tests/sim_corps.luau expedition
"$T/lune" run tests/sim_battle_start.luau
"$T/lune" run tests/sim_capture_eject.luau
"$T/lune" run tests/sim_nov28_values.luau
"$T/lune" run tests/sim_corps_crest.luau
"$T/lune" run tests/sim_soldier_tactics.luau
"$T/lune" run tests/sim_soldier_targets.luau
"$T/lune" run tests/sim_corps_load.luau
"$T/lune" run tests/sim_corps_owner.luau fortress
"$T/lune" run tests/sim_corps_owner.luau expedition
"$T/lune" run tests/sim_corps_spawn_race.luau
"$T/lune" run tests/sim_corps_spawn_race.luau end
"$T/lune" run tests/sim_corps_spawn_race.luau join
"$T/lune" run tests/sim_nov25_battle_ui.luau
"$T/lune" run tests/sim_cast_readability.luau
for armor_mode in success missing missingMesh loadFailure slow; do
  "$T/lune" run tests/sim_soldier_armor.luau "$armor_mode"
done
"$T/lune" run tests/sim_symbol_full_erosion.luau
"$T/lune" run tests/sim_auto_launch.luau
"$T/lune" run tests/sim_sortie_race.luau
"$T/lune" run tests/sim_merge_score.luau
"$T/lune" run tests/sim_initial_admission.luau
"$T/lune" run tests/sim_occupation.luau
"$T/lune" run tests/sim_recruiter.luau
"$T/lune" run tests/sim_flag_erasure_pages.luau
"$T/lune" run tests/sim_flag_erasure_pages.luau fallback
"$T/lune" run tests/sim_flag_update_conflicts.luau
"$T/lune" run tests/sim_castle_refresh.luau
"$T/lune" run tests/sim_room_chat_revision.luau
"$T/lune" run tests/sim_oct27_release_visuals.luau
"$T/lune" run tests/sim_result_arrival.luau
"$T/lune" run tests/sim_result_arrival.luau early
"$T/lune" run tests/sim_furniture_outcome.luau
"$T/lune" run tests/sim_match_outcome.luau
"$T/lune" run tests/sim_interior_finish.luau
"$T/lune" run tests/sim_roof_fountain_revision.luau
"$T/lune" run tests/sim_oct27_room_ui_followup.luau
"$T/lune" run tests/sim_oct28_core.luau
"$T/lune" run tests/sim_oct29_symbol.luau
"$T/lune" run tests/sim_oct29_symbol_target.luau
"$T/lune" run tests/sim_symbol_physical_query.luau
"$T/lune" run tests/sim_oct29_presentation.luau
"$T/lune" run tests/sim_oct29_defenders.luau
"$T/lune" run tests/sim_bot_navigation.luau
"$T/lune" run tests/sim_bot_continuous.luau
"$T/lune" run tests/sim_respawn_gamepad.luau
"$T/lune" run tests/sim_mobile_layout.luau
"$T/lune" run tests/sim_settings_parity.luau
"$T/lune" run tests/sim_poison_numbers.luau
"$T/lune" run tests/sim_chat_overlay.luau
"$T/lune" run tests/sim_notice_language.luau
"$T/lune" run tests/sim_controller_layout.luau
"$T/lune" run tests/sim_chat_overlay.luau restricted
"$T/lune" run tests/sim_fullscreen_actions.luau
"$T/lune" run tests/sim_bot_patrol.luau
"$T/lune" run tests/sim_oct29_defenders.luau manual
"$T/lune" run tests/sim_oct28_guard_rewards.luau
"$T/lune" run tests/sim_oct28_social_stats.luau
"$T/lune" run tests/sim_oct28_social_stats.luau referral
"$T/lune" run tests/sim_oct28_invite_prompt.luau
"$T/lune" run tests/sim_oct28_invite_prompt.luau unsupported
"$T/lune" run tests/sim_company_skills.luau
"$T/lune" run tests/sim_oct25_mct.luau
"$T/lune" run tests/sim_oct25_afternoon.luau
"$T/lune" run tests/sim_oct25_mercenary_bonus.luau
"$T/lune" run tests/sim_oct25_decoy_target.luau
for device in pc phone pad; do
    "$T/lune" run tests/sim_oct25_gauge.luau "$device"
done
"$T/lune" run tests/sim_oct23_target_rules.luau
"$T/lune" run tests/sim_company_effects.luau
for device in pad phone; do
  "$T/lune" run tests/sim_defeat_details.luau "$device"
  "$T/lune" run tests/sim_defeat_details.luau "$device" en
done
"$T/lune" run tests/sim_company_magic.luau
"$T/lune" run tests/sim_basic_company.luau
"$T/lune" run tests/sim_basic_effects.luau
"$T/lune" run tests/system_equipment.luau
"$T/lune" run tests/sim_profile_version.luau
"$T/lune" run tests/sim_profile_message.luau
"$T/lune" run tests/sim_guild_public_reads.luau
"$T/lune" run tests/sim_profile_message_ui.luau phone
"$T/lune" run tests/sim_profile_message_ui.luau pad
"$T/lune" run tests/sim_migration_backup.luau
"$T/lune" run tests/sim_profile_issues.luau
"$T/lune" run tests/sim_data_recovery.luau
"$T/lune" run tests/sim_erasure_retry.luau
"$T/lune" run tests/sim_erasure_hourly.luau
"$T/lune" run tests/sim_erasure_fencing.luau
"$T/lune" run tests/sim_recovery_batch.luau
"$T/lune" run tests/sim_world_recovery.luau
"$T/lune" run tests/sim_rebuild_safety.luau
"$T/lune" run tests/sim_statistics_board.luau
"$T/lune" run tests/sim_fountain_floor.luau
"$T/lune" run tests/sim_test_account.luau
"$T/lune" run tests/sim_test_account_ui.luau
"$T/lune" run tests/sim_seat_controls.luau
"$T/lune" run tests/sim_console_sortie_live.luau
"$T/lune" run tests/sim_account_reset_screen.luau
"$T/lune" run tests/sim_admin_room.luau
"$T/lune" run tests/sim_practice_button_order.luau
"$T/lune" run tests/sim_operations.luau
"$T/lune" run tests/sim_messages_ui.luau
"$T/lune" run tests/sim_showcase.luau
"$T/lune" run tests/sim_oct21_menus.luau pad
"$T/lune" run tests/sim_oct21_menus.luau phone
"$T/lune" run tests/sim_content_release.luau
"$T/lune" run tests/sim_alliance_failure.luau
"$T/lune" run tests/sim_oct19_visuals.luau
"$T/lune" run tests/sim_system_combat.luau
"$T/lune" run tests/sim_system_visuals.luau
"$T/lune" run tests/sim_test_portal_roundtrip.luau
for system_device in pc phone portrait pad; do
    "$T/lune" run tests/sim_system_loadout.luau "$system_device"
    "$T/lune" run tests/sim_system_loadout.luau "$system_device" en
done
"$T/lune" run tests/quests.luau
"$T/lune" run tests/sim_quests.luau
"$T/lune" run tests/sim_quest_view.luau
"$T/lune" run tests/sim_art_assets.luau
"$T/lune" run tests/sim_studio_storage.luau
"$T/lune" run tests/sim_studio_storage.luau transient
"$T/lune" run tests/sim_music.luau
"$T/lune" run tests/sim_spell_obstacles.luau
"$T/lune" run tests/sim_lobby_battle_revision.luau
"$T/lune" run tests/sim_castle_lobby_return.luau
"$T/lune" run tests/sim_reserved_lobby_failure.luau
"$T/lune" run tests/sim_private_debug.luau lobby
"$T/lune" run tests/sim_private_debug.luau battle
"$T/lune" run tests/sim_entity_lifecycle.luau
"$T/lune" run tests/sim_meteor.luau
"$T/lune" run tests/sim_studio_departure.luau
"$T/lune" run tests/sim_guild_results.luau
"$T/lune" run tests/sim_guild_memberships.luau
"$T/lune" run tests/sim_activity_rewards.luau
"$T/lune" run tests/sim_camera.luau
"$T/lune" run tests/sim_controls.luau
"$T/lune" run tests/sim_controls.luau phone
for pad in pc xbox ps phone; do
  "$T/lune" run tests/sim_gamepad.luau "$pad"
done
"$T/lune" run tests/sim_gamepad_lobby.luau
"$T/lune" run tests/sim_world_readability.luau
"$T/lune" run tests/sim_lobby_layout.luau
"$T/lune" run tests/sim_lobby_zones.luau
"$T/lune" run tests/skill_looks.luau
"$T/lune" run tests/sim_legacy_guild_capacity.luau
"$T/lune" run tests/sim_castle_terrain.luau
"$T/lune" run tests/sim_terrain_combat.luau
"$T/lune" run tests/sim_melee_sweep.luau
"$T/lune" run tests/sim_post_match_room.luau
"$T/lune" run tests/sim_hit_feedback.luau
"$T/lune" run tests/sim_debug_panel.luau
"$T/lune" run tests/sim_guard_log.luau
"$T/lune" run tests/sim_guild_room_record.luau
"$T/lune" run tests/sim_world_effects.luau
"$T/lune" run tests/sim_world_effects.luau phone
"$T/lune" run tests/sim_ally_hud.luau pc
"$T/lune" run tests/sim_ally_hud.luau phone
"$T/lune" run tests/sim_recruitment.luau
"$T/lune" run tests/sim_guild_chat.luau
"$T/lune" run tests/sim_rooms.luau lobby
"$T/lune" run tests/sim_rooms.luau private
"$T/lune" run tests/sim_rooms.luau lobby2
"$T/lune" run tests/sim_rooms.luau guild
"$T/lune" run tests/sim_room_guild_cache.luau lobby
"$T/lune" run tests/sim_room_guild_cache.luau stale
"$T/lune" run tests/sim_room_guild_cache.luau outage
"$T/lune" run tests/sim_erase.luau
"$T/lune" run tests/sim_persistence.luau
"$T/lune" run tests/sim_combat_rules.luau
"$T/lune" run tests/sim_match_rules.luau
"$T/lune" run tests/sim_absence_rules.luau
"$T/lune" run tests/sim_respawn_job.luau
"$T/lune" run tests/sim_company_rules.luau
"$T/lune" run tests/sim_guild_write_budget.luau
"$T/lune" run tests/sim_guild_result_queue.luau
"$T/lune" run tests/sim_guild_overlimit.luau
"$T/lune" run tests/sim_guild_names.luau
"$T/lune" run tests/sim_datastore_budget.luau
"$T/lune" run tests/sim_remote_limits.luau
"$T/lune" run tests/sim_join_leave.luau
"$T/lune" run tests/sim_room_membership.luau
"$T/lune" run tests/sim_debug_gate.luau
"$T/lune" run tests/voice_policy.luau
"$T/lune" run tests/sim_voice_routes.luau
"$T/lune" run tests/sim_lobby_voice.luau
"$T/lune" run tests/sim_chat_places.luau
"$T/lune" run tests/sim_chat_places.luau lobby
"$T/lune" run tests/sim_voice_ui.luau
"$T/lune" run tests/sim_contribution_effects.luau
"$T/lune" run tests/sim_guild_invite.luau
"$T/lune" run tests/sim_guild_invite_ui.luau
"$T/lune" run tests/sim_all_weapons.luau
"$T/lune" run tests/sim_all_armors.luau
"$T/lune" run tests/sim_exchange.luau
"$T/lune" run tests/sim_draw.luau
"$T/lune" run tests/sim_collision_groups.luau
"$T/lune" run tests/sim_idle_disband.luau
"$T/lune" run tests/sim_alliance.luau
"$T/lune" run tests/sim_alliance_battle.luau
"$T/lune" run tests/sim_shutdown.luau
"$T/lune" run tests/sim_shutdown.luau reverse
"$T/lune" run tests/sim_fuzz.luau lobby | tail -1
"$T/lune" run tests/sim_fuzz.luau battle | tail -1

# check.ps1 と同じテストを流す（2026-10-23 Claude：ps1 にだけあった9件を追加）
"$T/lune" run tests/mercenary_chat.luau
"$T/lune" run tests/sim_admin_room_arrival.luau
"$T/lune" run tests/sim_barrage_aim.luau
"$T/lune" run tests/sim_decoy_isolation.luau
"$T/lune" run tests/sim_gift_rewards.luau
"$T/lune" run tests/sim_guild_revision.luau
"$T/lune" run tests/sim_three_accounts.luau
"$T/lune" run tests/sim_hall_voice_range.luau
"$T/lune" run tests/sim_guild_revision_ui.luau
"$T/lune" run tests/sim_lobby_request_revision.luau
"$T/lune" run tests/sim_plus_offer.luau
"$T/lune" run tests/sim_oct26_console_hud.luau
"$T/lune" run tests/sim_oct26_console_hud.luau pc
"$T/lune" run tests/sim_next_match.luau

echo "== 統合テスト（模擬環境でサーバーを動かす）"
"$T/lune" run tests/sim_battle.luau | tail -1
"$T/lune" run tests/sim_lobby.luau | tail -1
"$T/lune" run tests/sim_client_battle.luau | tail -1
"$T/lune" run tests/sim_client_lobby.luau | tail -1
"$T/lune" run tests/sim_client_en.luau | tail -1
"$T/lune" run tests/sim_client_monkey.luau lobby | grep -E -A3 "INTERNAL|ERROR|✓|✗" | tail -12
"$T/lune" run tests/sim_client_monkey.luau battle | grep -E -A3 "INTERNAL|ERROR|✓|✗" | tail -12
"$T/lune" run tests/sim_client_monkey.luau lobby 101 pc ja 2000 | grep -E -A3 "INTERNAL|ERROR|✓|✗" | tail -12
"$T/lune" run tests/sim_live.luau lobby | tail -1
"$T/lune" run tests/sim_live.luau battle | tail -1
"$T/lune" run tests/sim_live.luau return | tail -1
"$T/lune" run tests/sim_many_guilds.luau lobby | tail -1
"$T/lune" run tests/sim_many_guilds.luau battle | tail -1
"$T/lune" run tests/sim_sortie.luau lobby | tail -1
"$T/lune" run tests/sim_sortie.luau battle | tail -1

echo "== lint (selene)"
"$T/selene" src tests

echo "== 整形 (StyLua)"
"$T/stylua" --check src tests scripts

echo "== 型 (luau-lsp)"
"$T/rojo" sourcemap battle.project.json -o sourcemap.json >/dev/null
"$T/rojo" sourcemap lobby.project.json -o sourcemap.lobby.json >/dev/null
"$T/luau-lsp" analyze --sourcemap=sourcemap.json --definitions="$T/globalTypes.d.luau" --platform=roblox src/shared src/server/common src/server/battle src/client/battle src/client/common src/loading
"$T/luau-lsp" analyze --sourcemap=sourcemap.lobby.json --definitions="$T/globalTypes.d.luau" --platform=roblox src/server/lobby src/client/lobby
echo "型エラーなし"

echo "== 組み立ての実行確認 (Lune 上で MapBuilder / LobbyWorld)"
for seed in 1 42 777 2024 99999; do
  "$T/lune" run scripts/build_castle_preview.luau "$seed" | tail -2 | head -1
done
"$T/lune" run scripts/build_lobby_preview.luau

echo "== ビルド (Rojo)"
mkdir -p build
"$T/rojo" build lobby.project.json -o build/Lobby.rbxl
"$T/rojo" build battle.project.json -o build/Battle.rbxl
echo "すべて OK"
