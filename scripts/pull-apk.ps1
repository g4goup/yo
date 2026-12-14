# 一条命令：等最近一次 Build APK 跑完，把 APK 下载到本地并打印路径。
# 与 scripts/pull-apk.sh 等价，给 Windows PowerShell 用，不需要 chmod。
#
#   .\scripts\pull-apk.ps1                     当前仓库（在 clone 目录里跑）
#   .\scripts\pull-apk.ps1 -Repo you/yo        指定 fork
#   .\scripts\pull-apk.ps1 -Branch my-ui       只看某条分支
#   .\scripts\pull-apk.ps1 -Out D:\tmp\apk     指定下载目录（默认 .\apk）
#   .\scripts\pull-apk.ps1 -NoWait             不等待，直接取当前最新一次
#
# 前置：gh（GitHub CLI）已安装并登录 —— gh auth login
# 若 PowerShell 拦脚本执行，用：powershell -ExecutionPolicy Bypass -File .\scripts\pull-apk.ps1

param(
    [string]$Repo = "",
    [string]$Branch = "",
    [string]$Out = ".\apk",
    [switch]$NoWait
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Host "没找到 gh。先装：winget install --id GitHub.cli -e" -ForegroundColor Red
    Write-Host "然后登录（浏览器里完成）：gh auth login" -ForegroundColor Red
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Repo)) {
    $Repo = (gh repo view --json nameWithOwner -q ".nameWithOwner")
}
if ([string]::IsNullOrWhiteSpace($Repo)) {
    Write-Host "解析不出当前仓库。在 clone 目录里跑，或传 -Repo <owner>/<repo>。" -ForegroundColor Red
    exit 1
}

$wf = "build-apk.yml"

# fork 里的 workflow 默认是禁用的，不启用就不会被 push 触发。已启用时该调用也不报错。
try { gh workflow enable $wf --repo $Repo 2>&1 | Out-Null } catch { }

$listArgs = @("run", "list", "--repo", $Repo, "--workflow", $wf, "--limit", "1", "--json", "databaseId")
if (-not [string]::IsNullOrWhiteSpace($Branch)) { $listArgs += @("--branch", $Branch) }

$id = & gh @listArgs -q ".[0].databaseId" 2>$null
if ([string]::IsNullOrWhiteSpace($id) -or $id -eq "null") {
    Write-Host "这个仓库里还没有 Build APK 的运行记录。先 push 一个改动到 apps/android 或 core，或在网页上点 Run workflow。" -ForegroundColor Yellow
    exit 1
}

Write-Host "run: https://github.com/$Repo/actions/runs/$id"

if (-not $NoWait) {
    # 已完成时立即返回；进行中则等它结束。失败时 gh 返回非零，这里不抛错，后面统一看 conclusion。
    $ErrorActionPreference = "Continue"
    gh run watch $id --repo $Repo --interval 20 --exit-status 2>&1 | Out-Null
    $ErrorActionPreference = "Stop"
}

$conclusion = (gh run view $id --repo $Repo --json conclusion -q ".conclusion") 2>$null
if ($conclusion -ne "success") {
    Write-Host "这次运行没有成功（conclusion=$conclusion）。看失败日志：" -ForegroundColor Red
    Write-Host "  gh run view $id --repo $Repo --log-failed" -ForegroundColor Red
    exit 1
}

if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
New-Item -ItemType Directory -Path $Out | Out-Null
gh run download $id --repo $Repo -D $Out

$apk = Get-ChildItem -Path $Out -Recurse -Filter *.apk -File | Select-Object -First 1
if (-not $apk) {
    Write-Host "artifact 已下载到 $Out，但里面没有 .apk。看日志：gh run view $id --repo $Repo --log" -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "APK 已就绪：$($apk.FullName)" -ForegroundColor Green
"{0:N1} MB" -f ($apk.Length / 1MB)
Write-Host ""
Write-Host "装到手机：adb install -r `"$($apk.FullName)`""