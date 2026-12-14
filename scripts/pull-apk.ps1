# One command: wait for the latest Build APK run, download the APK, print its path.
#
#   .\scripts\pull-apk.ps1                          current repo (run inside the clone)
#   .\scripts\pull-apk.ps1 -Repo you/yo             explicit fork
#   .\scripts\pull-apk.ps1 -Branch my-ui            newest run on that branch only
#   .\scripts\pull-apk.ps1 -Out D:\tmp\apk          where to put it (default .\apk)
#   .\scripts\pull-apk.ps1 -NoWait                  do not block, take the latest run as is
#
# Requires gh (GitHub CLI), logged in: gh auth login
# If PowerShell blocks scripts: powershell -ExecutionPolicy Bypass -File .\scripts\pull-apk.ps1

param(
    [string]$Repo = "",
    [string]$Branch = "",
    [string]$Out = ".\apk",
    [switch]$NoWait
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Host "gh not found. Install: winget install --id GitHub.cli -e" -ForegroundColor Red
    Write-Host "Then log in: gh auth login" -ForegroundColor Red
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Repo)) {
    $Repo = gh repo view --json nameWithOwner -q ".nameWithOwner" 2>$null
}
if ([string]::IsNullOrWhiteSpace($Repo)) {
    Write-Host "Cannot resolve the repository. Run inside the clone, or pass -Repo <owner>/<repo>." -ForegroundColor Red
    Write-Host "On a fork, set it once: gh repo set-default <owner>/<repo>" -ForegroundColor Yellow
    exit 1
}

$wf = "build-apk.yml"

# A fork's workflows start out disabled; enabling is idempotent and harmless when already on.
try { gh workflow enable $wf --repo $Repo 2>&1 | Out-Null } catch { }

$listArgs = @("run", "list", "--repo", $Repo, "--workflow", $wf, "--limit", "1", "--json", "databaseId")
if (-not [string]::IsNullOrWhiteSpace($Branch)) { $listArgs += @("--branch", $Branch) }

$id = & gh @listArgs -q ".[0].databaseId" 2>$null
if ([string]::IsNullOrWhiteSpace($id) -or $id -eq "null") {
    Write-Host "No Build APK run yet. Push a change under apps/android or core, or start one from the Actions page." -ForegroundColor Yellow
    exit 1
}

Write-Host "run: https://github.com/$Repo/actions/runs/$id"

if (-not $NoWait) {
    # Returns at once for a finished run; blocks while it is still going.
    $ErrorActionPreference = "Continue"
    gh run watch $id --repo $Repo --interval 20 --exit-status 2>&1 | Out-Null
    $ErrorActionPreference = "Stop"
}

$conclusion = gh run view $id --repo $Repo --json conclusion -q ".conclusion" 2>$null
if ($conclusion -ne "success") {
    Write-Host "Run did not succeed (conclusion=$conclusion). Failed-step log:" -ForegroundColor Red
    Write-Host "  gh run view $id --repo $Repo --log-failed" -ForegroundColor Red
    exit 1
}

if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
New-Item -ItemType Directory -Path $Out | Out-Null
gh run download $id --repo $Repo -D $Out

$apk = Get-ChildItem -Path $Out -Recurse -Filter *.apk -File | Select-Object -First 1
if (-not $apk) {
    Write-Host "Artifact downloaded to $Out but contains no .apk. Log: gh run view $id --repo $Repo --log" -ForegroundColor Red
    exit 1
}

$size = "{0:N1} MB" -f ($apk.Length / 1MB)
Write-Host ""
Write-Host "APK: $($apk.FullName) ($size)" -ForegroundColor Green
Write-Host ('Install: adb install -r "' + $apk.FullName + '"')