param([string]$Tools = $env:RBXTOOLS)
$ErrorActionPreference = 'Stop'
if (-not $Tools) { $Tools = Join-Path $env:USERPROFILE '.local/rbxtools' }
Push-Location (Join-Path $PSScriptRoot '..')
function Invoke-Check([string]$Name, [string[]]$Arguments) {
    & (Join-Path $Tools "$Name.exe") @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Name failed (exit $LASTEXITCODE)" }
}
try {
    Invoke-Check lune @('run', 'tests/sim_world_readability.luau')
    Invoke-Check lune @('run', 'tests/sim_lobby_layout.luau')
    Invoke-Check lune @('run', 'tests/sim_lobby_zones.luau')
    Invoke-Check lune @('run', 'tests/skill_looks.luau')
    Invoke-Check lune @('run', 'tests/sim_legacy_guild_capacity.luau')
    Invoke-Check lune @('run', 'tests/sim_castle_terrain.luau')
    Invoke-Check lune @('run', 'tests/sim_terrain_combat.luau')
    Invoke-Check lune @('run', 'tests/sim_melee_sweep.luau')
    Invoke-Check lune @('run', 'tests/sim_hit_feedback.luau')
    Invoke-Check lune @('run', 'tests/sim_debug_panel.luau')
    Invoke-Check lune @('run', 'tests/voice_policy.luau')
    Invoke-Check lune @('run', 'tests/sim_voice_routes.luau')
    Invoke-Check lune @('run', 'tests/sim_voice_ui.luau')
    Invoke-Check lune @('run', 'tests/sim_contribution_effects.luau')
    Invoke-Check lune @('run', 'tests/sim_guild_invite.luau')
    Invoke-Check lune @('run', 'tests/sim_guild_invite_ui.luau')
    Invoke-Check lune @('run', 'tests/sim_guard_log.luau')
    Invoke-Check lune @('run', 'tests/sim_guild_room_record.luau')
    Invoke-Check lune @('run', 'tests/sim_post_match_room.luau')
    Invoke-Check lune @('run', 'tests/sim_world_effects.luau')
    Invoke-Check lune @('run', 'tests/sim_world_effects.luau', 'phone')
    Invoke-Check lune @('run', 'tests/sim_ally_hud.luau', 'pc')
    Invoke-Check lune @('run', 'tests/sim_ally_hud.luau', 'phone')
    Invoke-Check lune @('run', 'tests/sim_recruitment.luau')
    Invoke-Check lune @('run', 'tests/sim_guild_chat.luau')
    Invoke-Check lune @('run', 'tests/sim_rooms.luau', 'lobby')
    Invoke-Check lune @('run', 'tests/sim_rooms.luau', 'private')
    Invoke-Check lune @('run', 'tests/sim_rooms.luau', 'lobby2')
    Invoke-Check lune @('run', 'tests/sim_rooms.luau', 'guild')
    Invoke-Check lune @('run', 'tests/sim_erase.luau')
    Invoke-Check lune @('run', 'tests/sim_shutdown.luau', 'reverse')
    foreach ($Test in @('sim_persistence', 'sim_combat_rules', 'sim_match_rules', 'sim_absence_rules', 'sim_respawn_job', 'sim_company_rules', 'sim_guild_write_budget', 'sim_guild_result_queue', 'sim_guild_overlimit', 'sim_guild_names', 'sim_datastore_budget', 'sim_remote_limits', 'sim_join_leave', 'sim_room_membership', 'sim_debug_gate', 'sim_all_weapons', 'sim_all_armors', 'sim_exchange', 'sim_draw', 'sim_collision_groups', 'sim_idle_disband', 'sim_alliance', 'sim_alliance_battle', 'sim_shutdown', 'sim_battle', 'sim_lobby', 'sim_client_battle', 'sim_client_lobby', 'sim_client_en')) {
        if ($Test -eq 'sim_battle') { Invoke-Check lune @('run', "tests/$Test.luau", '45') } else { Invoke-Check lune @('run', "tests/$Test.luau") }
    }
    Invoke-Check selene @('src', 'tests')
    Invoke-Check stylua @('--check', 'src', 'tests', 'scripts')
    Invoke-Check rojo @('sourcemap', 'battle.project.json', '-o', 'sourcemap.json')
    Invoke-Check rojo @('sourcemap', 'lobby.project.json', '-o', 'sourcemap.lobby.json')
    $Definitions = '--definitions=' + (Join-Path $Tools 'globalTypes.d.luau')
    Invoke-Check luau-lsp @('analyze', '--sourcemap=sourcemap.json', $Definitions, '--platform=roblox', 'src/shared', 'src/server/common', 'src/server/battle', 'src/client/battle', 'src/client/common', 'src/loading')
    Invoke-Check luau-lsp @('analyze', '--sourcemap=sourcemap.lobby.json', $Definitions, '--platform=roblox', 'src/server/lobby', 'src/client/lobby')
    foreach ($Seed in @('1', '42', '777', '2024', '99999')) {
        Invoke-Check lune @('run', 'scripts/build_castle_preview.luau', $Seed)
    }
    Invoke-Check lune @('run', 'scripts/build_lobby_preview.luau')
    Invoke-Check rojo @('build', 'lobby.project.json', '-o', 'build/Lobby.rbxl')
    Invoke-Check rojo @('build', 'battle.project.json', '-o', 'build/Battle.rbxl')
    Write-Output 'All checks passed.'
} finally {
    Pop-Location
}
