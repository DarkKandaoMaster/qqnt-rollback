<#
.SYNOPSIS
  查看 / 拦截 / 解除 QQNT（Windows 新版 QQ）的热更新。

.DESCRIPTION
  -Check   显示安装目录、登记版本、versions\config.json、versions 目录内容、拦截状态、updater.log 最近记录、QQ 进程。只读。
  -Block   给 versions 目录加一条 Everyone 拒绝"新建文件/新建文件夹"（WD,AD）的权限，只作用于该目录本身。
           QQ 因此无法下载更新包、解压新版本目录；已有的 config.json / setting.json 仍可修改，QQ 正常启动。
  -Unblock 去掉上面那条拒绝权限（想升级或重装前用）。
  -QQDir   QQ 安装目录；不填则读注册表 HKLM\SOFTWARE\WOW6432Node\Tencent\QQNT 的 Install 值。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File qqnt-hotupdate.ps1 -Check
#>
param(
    [switch]$Check,
    [switch]$Block,
    [switch]$Unblock,
    [string]$QQDir
)

$ErrorActionPreference = 'Stop'

if (-not $QQDir) {
    try {
        $QQDir = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Tencent\QQNT' -Name Install).Install
    } catch {
        Write-Host "注册表里找不到 QQNT 安装路径，请用 -QQDir 指定。" -ForegroundColor Red
        exit 1
    }
}
$versions = Join-Path $QQDir 'versions'
if (-not (Test-Path -LiteralPath $versions)) {
    Write-Host "找不到 $versions ，这不是 QQNT 安装目录？" -ForegroundColor Red
    exit 1
}

function Get-DenyRule {
    (Get-Acl -LiteralPath $versions).Access | Where-Object {
        $_.AccessControlType -eq 'Deny' -and $_.IdentityReference.Value -match 'Everyone|S-1-1-0|所有人'
    }
}

if ($Block) {
    if (Get-DenyRule) { Write-Host "已经拦截过了，不重复添加。" -ForegroundColor Yellow }
    else {
        & icacls $versions /deny '*S-1-1-0:(WD,AD)' | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Host "icacls 失败（退出码 $LASTEXITCODE），可能需要管理员权限。" -ForegroundColor Red; exit 1 }
        Write-Host "已拦截热更新：$versions 禁止新建文件/文件夹。" -ForegroundColor Green
    }
    $Check = $true
}

if ($Unblock) {
    if (-not (Get-DenyRule)) { Write-Host "当前没有拦截规则。" -ForegroundColor Yellow }
    else {
        & icacls $versions /remove:d '*S-1-1-0' | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Host "icacls 失败（退出码 $LASTEXITCODE），可能需要管理员权限。" -ForegroundColor Red; exit 1 }
        Write-Host "已解除拦截，QQ 下次启动会恢复自动更新。" -ForegroundColor Green
    }
    $Check = $true
}

if (-not ($Check -or $Block -or $Unblock)) { $Check = $true }

if ($Check) {
    Write-Host "== 安装目录: $QQDir"
    try {
        $u = Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\QQ'
        Write-Host "== 卸载项登记版本: $($u.DisplayVersion)（热更新不会改这个值，以 config.json 为准）"
    } catch { Write-Host "== 卸载项: 未找到" }

    Write-Host "== versions\config.json"
    Get-Content -LiteralPath (Join-Path $versions 'config.json') -Encoding UTF8 | ForEach-Object { "   $_" }

    Write-Host "== versions 目录内容"
    Get-ChildItem -LiteralPath $versions | ForEach-Object { "   {0,-22} {1:yyyy-MM-dd HH:mm}" -f $_.Name, $_.LastWriteTime }

    if (Get-DenyRule) { Write-Host "== 热更新拦截: 已开启 (Everyone DENY WD,AD)" -ForegroundColor Green }
    else { Write-Host "== 热更新拦截: 未开启" -ForegroundColor Yellow }

    $log = Join-Path $env:APPDATA 'QQ\log\updater.log'
    if (Test-Path -LiteralPath $log) {
        Write-Host "== updater.log 最近的版本相关记录"
        Get-Content -LiteralPath $log -Encoding UTF8 -Tail 400 |
            Select-String 'curVersion|readyVersion|startAutoUpdate|onStatusChanged|error|fail' |
            Select-Object -Last 12 | ForEach-Object { "   $($_.Line.Trim())" }
    }

    $procs = Get-Process QQ -ErrorAction SilentlyContinue
    if ($procs) { Write-Host "== QQ 正在运行（$($procs.Count) 个进程）: $(($procs | Select-Object -First 1).Path)" }
    else { Write-Host "== QQ 未运行" }
}
