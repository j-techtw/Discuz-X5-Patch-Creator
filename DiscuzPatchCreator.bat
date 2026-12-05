@echo off
chcp 65001 >nul
setlocal
set "SELF=%~f0"
set "PATCH_ARGS=%*"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$src=[System.IO.File]::ReadAllText($env:SELF,[System.Text.Encoding]::UTF8); $lines=$src.Split([Environment]::NewLine); $s=0; for($i=0;$i -lt $lines.Length;$i++){ if($lines[$i] -ceq '#<PS>'){ $s=$i+1; break } }; $ps=$lines[$s..($lines.Length-1)] -join [Environment]::NewLine; iex $ps"
goto :eof
#<PS>
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# ---------- 任意键暂停（仅在真实控制台、非重定向时等待，避免脚本结束时窗口直接关闭） ----------
function Wait-AnyKey {
    try {
        if ($Host.Name -ne 'ConsoleHost') { return }
        if ([System.Console]::IsInputRedirected) { return }
        Write-Host ''
        Write-Host '按任意键关闭窗口...' -ForegroundColor Gray
        $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
    } catch {
        try {
            if ($Host.Name -eq 'ConsoleHost' -and -not [System.Console]::IsInputRedirected) {
                Read-Host '按 Enter 键关闭窗口...' | Out-Null
            }
        } catch {}
    }
}

$failed = $false
try {
# 解析命令行参数（来自 bat 传入的环境变量 PATCH_ARGS）
$raw = $env:PATCH_ARGS
$OldUrl = ''
$NewUrl = ''
$KeepWork = $false
if ($raw) {
    if ($raw -match '(?i)-OldUrl\S*\s+"([^"]+)"') { $OldUrl = $matches[1] }
    elseif ($raw -match '(?i)-OldUrl\S*\s+(\S+)') { $OldUrl = $matches[1] }
    if ($raw -match '(?i)-NewUrl\S*\s+"([^"]+)"') { $NewUrl = $matches[1] }
    elseif ($raw -match '(?i)-NewUrl\S*\s+(\S+)') { $NewUrl = $matches[1] }
    if ($raw -match '(?i)-KeepWork') { $KeepWork = $true }
}

Write-Host 'Discuz! X 补丁生成工具 V1.0' -ForegroundColor Blue
Write-Host '-------------------------------------------------------------------'
Write-Host ''
Write-Host '请用浏览器打开 https://gitee.com/Discuz/DiscuzX/attach_files 复制相关版本的下载网址'
Write-Host ''

$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $env:SELF
$CacheDir  = Join-Path $ScriptDir '_cache'
$WorkDir   = Join-Path $ScriptDir '_work'
$PatchDir  = Join-Path $ScriptDir '_patch'
$ua        = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36'

# ---------- 交互输入网址 ----------
if (-not $OldUrl) { $OldUrl = Read-Host '请输入【旧版本】的 zip 下载网址' }
if (-not $NewUrl) { $NewUrl = Read-Host '请输入【新版本】的 zip 下载网址' }
while (-not $OldUrl) { $OldUrl = Read-Host '网址不能为空，请重新输入【旧版本】下载网址' }
while (-not $NewUrl) { $NewUrl = Read-Host '网址不能为空，请重新输入【新版本】下载网址' }

Write-Host ''
Write-Host '下载来源:' -ForegroundColor Cyan
Write-Host "  旧版本(起始): $OldUrl"
Write-Host "  新版本(结束): $NewUrl"
Write-Host ''

New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null

# ---------- 从最终网址解析文件名 ----------
function Get-FinalFileName {
    param([string]$finalUri, [string]$fallback)
    try {
        if ($finalUri -match '[?&]attname=([^&]+)') {
            $n = [uri]::UnescapeDataString($matches[1])
            if ($n) { return [System.IO.Path]::GetFileName($n) }
        }
        $u = [uri]$finalUri
        $seg = $u.Segments | Select-Object -Last 1
        if ($seg -and $seg -ne '/') {
            $seg = ($seg.TrimStart('/') -split '\?')[0]
            if ($seg -match '\.zip$') { return $seg }
        }
    } catch {}
    return $fallback
}

# ---------- 下载单个网址（免登录，跟随重定向；一次 GET 同时完成下载与文件名解析） ----------
function Invoke-DownloadFile {
    param([string]$url, [string]$label)
    Write-Host "下载[$label]: $url"
    # Gitee 下载直链会 302 跳转到带 ?attname= 签名的 foruda 直链。
    # 用 HttpWebRequest GET 跟随重定向，ResponseUri 即最终直链（含文件名/attname），
    # 据此解析真实文件名，同时将响应流落盘。不使用 Invoke-WebRequest（会弹交互安全警告），也不使用 HEAD（Gitee 对 HEAD 返回不稳定）。
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method = 'GET'
    $req.AllowAutoRedirect = $true
    $req.UserAgent = $ua
    $req.Timeout = 600000
    $req.MaximumAutomaticRedirections = 10
    try {
        $resp = $req.GetResponse()
        $finalUri = $resp.ResponseUri.AbsoluteUri
        $name = Get-FinalFileName $finalUri 'download.zip'
        $name = ($name -replace '[<>:"/\\|?*]', '_')
        if (-not ($name -match '\.zip$')) { $name = $name + '.zip' }
        $dest = Join-Path $CacheDir $name
        if (Test-Path $dest) {
            Write-Host "已存在: $name ，跳过下载" -ForegroundColor DarkGray
            $resp.Close()
        } else {
            $stream = $resp.GetResponseStream()
            $fs = [System.IO.File]::Create($dest)
            $buf = New-Object byte[] 65536
            while (($read = $stream.Read($buf, 0, $buf.Length)) -gt 0) { $fs.Write($buf, 0, $read) }
            $fs.Close(); $stream.Close(); $resp.Close()
            Write-Host ('  已保存: ' + $name + '  (' + [math]::Round((Get-Item $dest).Length/1MB, 2) + ' MB)') -ForegroundColor Green
        }
        return @{ Path = $dest; Name = $name; FinalUri = $finalUri }
    } catch {
        throw "下载失败: $url`n  $_"
    }
}

$oldInfo = Invoke-DownloadFile $OldUrl '旧版本'
$newInfo = Invoke-DownloadFile $NewUrl '新版本'

$OldZip  = $oldInfo.Path
$NewZip  = $newInfo.Path
$OldName = $oldInfo.Name
$NewName = $newInfo.Name

# ---------- 解压 ----------
function Expand-To {
    param([string]$zip, [string]$dest)
    if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    Write-Host "解压: $zip -> $dest"
    Expand-Archive -Path $zip -DestinationPath $dest -Force
}

$OldWork = Join-Path $WorkDir 'old'
$NewWork = Join-Path $WorkDir 'new'
Expand-To $OldZip $OldWork
Expand-To $NewZip $NewWork

function Get-ContentRoot {
    param([string]$dir)
    $items = Get-ChildItem $dir
    if ($items.Count -eq 1 -and $items[0].PSIsContainer) { return $items[0].FullName }
    return $dir
}
$OldRoot = Get-ContentRoot $OldWork
$NewRoot = Get-ContentRoot $NewWork

# ---------- 建立文件映射 (相对路径 -> MD5) ----------
function Get-FileMap {
    param([string]$root)
    $map = @{}
    Get-ChildItem $root -Recurse -File | ForEach-Object {
        $rel = ($_.FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/')
        $map[$rel] = (Get-FileHash -Algorithm MD5 -Path $_.FullName).Hash
    }
    return $map
}
Write-Host '计算文件哈希...' -ForegroundColor Cyan
$oldMap = Get-FileMap $OldRoot
$newMap = Get-FileMap $NewRoot
Write-Host "  旧版本文件数: $($oldMap.Count)   新版本文件数: $($newMap.Count)"

# ---------- 对比 ----------
if (Test-Path $PatchDir) { Remove-Item $PatchDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $PatchDir | Out-Null

$added = New-Object System.Collections.ArrayList
$changed = New-Object System.Collections.ArrayList
$deleted = New-Object System.Collections.ArrayList
foreach ($k in $newMap.Keys) {
    if (-not $oldMap.ContainsKey($k)) { [void]$added.Add($k) }
    elseif ($oldMap[$k] -ne $newMap[$k]) { [void]$changed.Add($k) }
}
foreach ($k in $oldMap.Keys) {
    if (-not $newMap.ContainsKey($k)) { [void]$deleted.Add($k) }
}

Write-Host ('  新增: ' + $added.Count + '   变更: ' + $changed.Count + '   删除: ' + $deleted.Count) -ForegroundColor Yellow

$include = $added + $changed
foreach ($rel in $include) {
    $src = Join-Path $NewRoot ($rel -replace '/', '\')
    $dst = Join-Path $PatchDir $rel
    $dstDir = Split-Path $dst
    if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
    Copy-Item -Path $src -Destination $dst -Force
}

if ($deleted.Count -gt 0) {
    $deleted | Sort-Object | Set-Content -Path (Join-Path $PatchDir 'deleted_files.txt') -Encoding UTF8
}

$info = @"
DiscuzX 补丁包
生成时间     : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
旧版本文件   : $OldName
新版本文件   : $NewName
旧版本网址   : $OldUrl
新版本网址   : $NewUrl
新增文件     : $($added.Count)
变更文件     : $($changed.Count)
删除文件     : $($deleted.Count)

应用方法:
  1. 将本补丁内除 deleted_files.txt / patch_info.txt 外的所有文件，按相同目录结构覆盖到 Discuz 站点根目录。
  2. 若存在 deleted_files.txt，按其中的相对路径（UTF-8）删除对应文件。
  3. 操作前务必备份站点文件与数据库。
"@
$info | Set-Content -Path (Join-Path $PatchDir 'patch_info.txt') -Encoding UTF8

# ---------- 打包 ----------
$oldLabel = [System.IO.Path]::GetFileNameWithoutExtension($OldName)
$newLabel = [System.IO.Path]::GetFileNameWithoutExtension($NewName)
$outZip = Join-Path $ScriptDir ("patch_{0}_to_{1}.zip" -f $oldLabel, $newLabel)
if (Test-Path $outZip) { Remove-Item $outZip -Force }
Write-Host "生成补丁包: $outZip" -ForegroundColor Cyan
Compress-Archive -Path (Join-Path $PatchDir '*') -DestinationPath $outZip -Force

# ---------- 清理 ----------
if (-not $KeepWork) {
    Remove-Item $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host '[OK] 完成！补丁包已生成:' -ForegroundColor Green
Write-Host "   $outZip" -ForegroundColor White
Write-Host ('   大小: ' + [math]::Round((Get-Item $outZip).Length/1MB, 2) + ' MB')
Write-Host "   新增 $($added.Count) / 变更 $($changed.Count) / 删除 $($deleted.Count) 个文件"
} catch {
    $failed = $true
    Write-Host ''
    Write-Host ('[错误] 处理失败：' + $_.Exception.Message) -ForegroundColor Red
    Write-Host '请根据上述提示检查后重新运行。' -ForegroundColor Red
} finally {
    Wait-AnyKey
    if ($failed) { exit 1 }
}