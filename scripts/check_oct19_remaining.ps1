param([string]$Tools = $env:RBXTOOLS)
$ErrorActionPreference = 'Stop'
if (-not $Tools) { $Tools = Join-Path $env:USERPROFILE '.local/rbxtools' }
Push-Location (Join-Path $PSScriptRoot '..')
function Invoke-Check([string]$Name, [string[]]$Arguments) {
    & (Join-Path $Tools "$Name.exe") @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Name failed (exit $LASTEXITCODE)" }
}
try {
    foreach ($Test in @('sim_client_battle', 'sim_client_lobby', 'sim_client_en', 'sim_company_skills', 'sim_company_magic', 'sim_basic_company', 'sim_admin_room', 'sim_account_reset_screen', 'sim_oct19_visuals', 'sim_lobby_layout', 'sim_lobby_zones')) {
        Invoke-Check lune @('run', "tests/$Test.luau")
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
