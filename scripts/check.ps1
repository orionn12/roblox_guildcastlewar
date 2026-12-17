# 検査。テストの一覧は tests/checklist.txt、実行は scripts/run_checks.py（check.sh と同じ）。
#   全体検査：powershell -File scripts/check.ps1
#   簡易検査：powershell -File scripts/check.ps1 -Quick          （まだコミットしていない変更に関係する検査だけ）
#             powershell -File scripts/check.ps1 -Quick -Since <版>（その版からの変更に関係する検査だけ）
param([string]$Tools = $env:RBXTOOLS, [switch]$Quick, [string]$Since, [int]$Jobs = 0, [switch]$KeepGoing)
$ErrorActionPreference = 'Stop'
if (-not $env:GCW_DESIGN_DOCUMENT -or -not (Test-Path -LiteralPath $env:GCW_DESIGN_DOCUMENT -PathType Leaf)) {
    throw 'GCW_DESIGN_DOCUMENT must point to the current design document.'
}
if ($Tools) { $env:RBXTOOLS = $Tools }
Push-Location (Join-Path $PSScriptRoot '..')
try {
    & python tests/test_client_processes.py
    if ($LASTEXITCODE -ne 0) { throw 'Client process tests failed' }
    $Arguments = @('scripts/run_checks.py')
    if ($Quick) { $Arguments += '--quick' }
    if ($Since) { $Arguments += @('--since', $Since) }
    if ($Jobs -gt 0) { $Arguments += @('--jobs', "$Jobs") }
    if ($KeepGoing) { $Arguments += '--keep-going' }
    & python @Arguments
    if ($LASTEXITCODE -ne 0) { throw "checks failed (exit $LASTEXITCODE)" }
} finally {
    Pop-Location
}
