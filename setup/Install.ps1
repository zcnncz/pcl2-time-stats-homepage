#requires -version 5
<#
  PCL2 时间统计主页 · 安装器
  ------------------------------------------------------------------
  第一次安装时跑一次，打开四步向导：找到 PCL2（必须）→ 选游戏目录 → 安装选项 → 自动安装，
  把配置写进 config.ini。之后 refresh.vbs 直接读配置，不再重复检测。

  命令行：
    powershell -ExecutionPolicy Bypass -File Install.ps1            图形界面
    powershell -ExecutionPolicy Bypass -File Install.ps1 -Check     只检测并打印（不写任何文件）
    powershell -ExecutionPolicy Bypass -File Install.ps1 -Apply ... 按参数静默安装（给自动化用）
#>
param(
    [string]$JavaPath = '',
    [object]$GameDir = @(),
    [object]$PclDir = @(),
    [string]$DataDir = '',
    [switch]$ReplaceHome,
    [switch]$RunOnce,
    [switch]$AutoSwitchHome,
    [switch]$Check,
    [switch]$Apply,
    [switch]$UiSmoke
)

$ErrorActionPreference = 'Continue'

# 程序目录（refresh.jar / config.ini / 统计产物 都放这儿）。两种布局都认：
#   新布局：根\ 安装.vbs + 根\Install.ps1，程序在 根\setup\  → Root = 根\setup
#   旧布局：根\setup\安装.vbs + 根\setup\Install.ps1，程序在 根\ → Root = 根
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'setup\refresh.jar')) {
    $script:Root = Join-Path $PSScriptRoot 'setup'
} elseif (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'refresh.jar')) {
    $script:Root = $PSScriptRoot
} else {
    $script:Root = Split-Path -Parent $PSScriptRoot
}
if (-not $script:Root) { $script:Root = (Get-Location).Path }
$script:SetupDir = $PSScriptRoot
$script:LogDir = $PSScriptRoot   # 安装确定目录后改到安装目录，解压目录删了日志也不丢
$script:LogBox = $null
$script:Smoke = [bool]$UiSmoke
$script:OptReplace = $false
$script:OptRun = $true
$script:OptAutoSwitch = $false

function Log([string]$msg) {
    $line = '[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $msg
    if ($script:LogBox) {
        $script:LogBox.AppendText($line + "`r`n")
        $script:LogBox.SelectionStart = $script:LogBox.TextLength
        $script:LogBox.ScrollToCaret()
        [System.Windows.Forms.Application]::DoEvents()
    } else {
        Write-Host $line
    }
    try {
        Add-Content -LiteralPath (Join-Path $script:LogDir 'install.log') -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch { }
}

# ---------------- Java ----------------

function Get-Major([string]$exe) {
    if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { return 0 }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $exe
        $psi.Arguments = '-version'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardOutput = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        $txt = $p.StandardError.ReadToEnd() + $p.StandardOutput.ReadToEnd()
        [void]$p.WaitForExit(5000)
        if ($txt -match 'version "(\d+)(?:\.(\d+))?') {
            $maj = [int]$Matches[1]
            if ($maj -eq 1 -and $Matches[2]) { $maj = [int]$Matches[2] }
            return $maj
        }
    } catch { }
    return 0
}

function Find-JavaCandidates {
    param([string[]]$GameDirs = @())

    $raw = New-Object System.Collections.ArrayList

    $local = Join-Path $script:Root 'javaw.exe'
    if (Test-Path -LiteralPath $local) { [void]$raw.Add(@($local, '程序目录')) }

    if ($env:JAVA_HOME) {
        $p = Join-Path $env:JAVA_HOME 'bin\javaw.exe'
        if (Test-Path -LiteralPath $p) { [void]$raw.Add(@($p, 'JAVA_HOME')) }
    }

    $cmd = Get-Command javaw.exe -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) { [void]$raw.Add(@($cmd.Source, '系统 PATH')) }

    # PCL / PCLCE 自己维护的 Java 清单：用户用启动器下载的 Java 一定在里面
    foreach ($cfg in @((Join-Path $env:APPDATA 'PCL\config.json'), (Join-Path $env:APPDATA 'PCLCE\config.v1.json'))) {
        if (-not (Test-Path -LiteralPath $cfg)) { continue }
        try {
            $txt = Get-Content -LiteralPath $cfg -Raw -Encoding UTF8 -ErrorAction Stop
        } catch { continue }
        if (-not $txt) { continue }
        foreach ($m in [regex]::Matches($txt, '"((?:[^"\\]|\\.)*?[jJ]avaw\.exe)"')) {
            $path = $m.Groups[1].Value -replace '\\\\', '\'
            if (Test-Path -LiteralPath $path) { [void]$raw.Add(@($path, '启动器的 Java 列表')) }
        }
        foreach ($m in [regex]::Matches($txt, '"Folder"\s*:\s*"((?:[^"\\]|\\.)*)"')) {
            $folder = ($m.Groups[1].Value -replace '\\\\', '\').TrimEnd('\')
            $path = Join-Path $folder 'javaw.exe'
            if (Test-Path -LiteralPath $path) { [void]$raw.Add(@($path, '启动器的 Java 列表')) }
        }
    }

    # 常见安装位置，只往名字沾边的目录里钻
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'), (Join-Path $env:USERPROFILE '.jdks'))
    foreach ($r in $roots) {
        if (-not $r -or -not (Test-Path -LiteralPath $r)) { continue }
        $first = @()
        try {
            $first = @(Get-ChildItem -LiteralPath $r -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '(?i)java|jdk|jre|microsoft|adoptium|temurin|zulu|corretto|semeru|graal|bellsoft|liberica' })
        } catch { }
        foreach ($d in $first) {
            $p1 = Join-Path $d.FullName 'bin\javaw.exe'
            if (Test-Path -LiteralPath $p1) { [void]$raw.Add(@($p1, '扫描 ' + $r)) }
            $second = @()
            try { $second = @(Get-ChildItem -LiteralPath $d.FullName -Directory -ErrorAction SilentlyContinue) } catch { }
            foreach ($d2 in $second) {
                $p2 = Join-Path $d2.FullName 'bin\javaw.exe'
                if (Test-Path -LiteralPath $p2) { [void]$raw.Add(@($p2, '扫描 ' + $r)) }
            }
        }
    }

    # 游戏目录里自带的 runtime（官方启动器 / PCL 下载的 Java 常在这里）
    foreach ($g in $GameDirs) {
        if (-not $g) { continue }
        $rt = Join-Path $g 'runtime'
        if (-not (Test-Path -LiteralPath $rt)) { continue }
        try {
            $hits = @(Get-ChildItem -LiteralPath $rt -Recurse -Filter 'javaw.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 8)
        } catch { $hits = @() }
        foreach ($h in $hits) { [void]$raw.Add(@($h.FullName, '游戏目录的 runtime')) }
    }

    $result = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($item in $raw) {
        $path = [string]$item[0]
        if (-not $path) { continue }
        $key = $path.ToLower()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = 1
        $javaExe = $path -replace '(?i)javaw\.exe$', 'java.exe'
        $maj = Get-Major $javaExe
        $obj = New-Object PSObject -Property @{ Path = $path; Major = $maj; Source = [string]$item[1] }
        [void]$result.Add($obj)
    }
    return @($result | Sort-Object -Property @{ Expression = { $_.Major }; Descending = $true })
}

# ---------------- PCL / PCL CE ----------------

# PCL2 原版数据目录里有 Setup.ini；PCL CE 数据目录里有 config.v1.yml（主页同名 Custom.xaml）。
function Test-PclDataDir([string]$dir) {
    if (-not $dir) { return $false }
    if (Test-Path -LiteralPath (Join-Path $dir 'Setup.ini')) { return $true }
    if (Test-Path -LiteralPath (Join-Path $dir 'config.v1.yml')) { return $true }
    return $false
}

# 这个 PCL 数据目录里装的是什么：PCL2（Setup.ini）/ PCL CE（config.v1.yml）/ 两个都有
function Get-PclKind([string]$dir) {
    if (-not $dir) { return '' }
    $pcl2 = Test-Path -LiteralPath (Join-Path $dir 'Setup.ini')
    $ce = Test-Path -LiteralPath (Join-Path $dir 'config.v1.yml')
    if ($pcl2 -and $ce) { return 'PCL2 + PCL CE' }
    if ($pcl2) { return 'PCL2' }
    if ($ce) { return 'PCL CE' }
    return ''
}

# 备份文件名里用来区分同名目录的短标签：完整路径（忽略大小写和末尾分隔符）的 SHA1 前 6 位
# 例：D:\mc\PCL 和 E:\mc\PCL 叶子名都叫 PCL，靠这个标签区分，避免第二个目录误用第一个的备份
function Get-BackupTag([string]$dir) {
    $p = ([string]$dir).Trim().TrimEnd('\', '/').Replace('/', '\').ToLowerInvariant()
    try {
        $sha = [System.Security.Cryptography.SHA1]::Create()
        $hash = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($p))
        $sha.Dispose()
        return ((($hash | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 6))
    } catch { return 'nohash' }
}

# 严格识别「PCL 安装目录」：目录里既有 PCL / PCL CE 的 exe，又有 PCL\ 数据文件夹（含 Setup.ini 或 config.v1.yml）
# 命中返回 @{ Dir = 数据目录; Exe = exe 路径 }，否则返回 $null
function Get-PclStrictFromRoot([string]$root) {
    if (-not $root) { return $null }
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return $null }
    $data = Join-Path $root 'PCL'
    if (-not (Test-PclDataDir $data)) { return $null }
    $exe = ''
    try {
        $cands = @(Get-ChildItem -LiteralPath $root -Filter '*.exe' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '(?i)^(plain craft launcher|pcl)' })
        if ($cands.Count -gt 0) { $exe = $cands[0].FullName }
    } catch { }
    if (-not $exe) { return $null }
    return (New-Object PSObject -Property @{ Dir = $data; Exe = $exe })
}

# PCL 列表里显示的一行：路径 +（类型[ · 运行中][ · 可能误判]）
function Get-PclDirLabel([string]$dir, [bool]$running = $false, [bool]$maybeWrong = $false) {
    $kind = Get-PclKind $dir
    $tags = @()
    if ($kind) { $tags += $kind }
    if ($running) { $tags += '运行中' }
    if ($maybeWrong) { $tags += '可能误判' }
    if ($tags.Count -gt 0) { return $dir + '  （' + ($tags -join ' · ') + '）' }
    return $dir
}

function Get-LnkFiles([string]$dir, [int]$depth) {
    $out = New-Object System.Collections.ArrayList
    if (-not $dir -or -not (Test-Path -LiteralPath $dir) -or $depth -lt 0) { return $out }
    try {
        Get-ChildItem -LiteralPath $dir -Filter *.lnk -File -ErrorAction SilentlyContinue |
            ForEach-Object { [void]$out.Add($_.FullName) }
    } catch { }
    if ($depth -gt 0) {
        try {
            Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                foreach ($f in (Get-LnkFiles $_.FullName ($depth - 1))) { [void]$out.Add($f) }
            }
        } catch { }
    }
    return $out
}

function Get-PclDirFromExe([string]$exe) {
    if (-not $exe) { return '' }
    $d = Split-Path -Parent $exe
    if (-not $d -or -not (Test-Path -LiteralPath $d)) { return '' }
    if (Test-PclDataDir $d) { return $d }
    if ($d.Length -gt 3) {
        try {
            foreach ($s in @(Get-ChildItem -LiteralPath $d -Directory -ErrorAction SilentlyContinue)) {
                if (Test-PclDataDir $s.FullName) { return $s.FullName }
            }
        } catch { }
    }
    $up = Split-Path -Parent $d
    if ($up -and (Test-PclDataDir $up)) { return $up }
    return ''
}

# ---------------- 运行中的 PCL ----------------
# 返回当前正在运行的 PCL 进程（name / id / exe / 数据目录）。按进程名匹配，和 Find-PclDirs 的口径一致。
function Get-RunningPcl {
    $list = New-Object System.Collections.ArrayList
    $seen = @{}
    try {
        foreach ($pr in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)) {
            if (-not $pr.Name -or $pr.Name -notmatch '(?i)(plain craft launcher|^pcl)') { continue }
            $id = [int]$pr.ProcessId
            if ($seen.ContainsKey($id)) { continue }
            $seen[$id] = 1
            $exe = ''
            try { if ($pr.ExecutablePath) { $exe = [string]$pr.ExecutablePath } } catch { }
            $dir = ''
            if ($exe) { $dir = Get-PclDirFromExe $exe }
            [void]$list.Add((New-Object PSObject -Property @{ Id = $id; Name = [string]$pr.Name; Exe = $exe; Dir = $dir }))
        }
    } catch { }
    if ($list.Count -eq 0) {
        try {
            foreach ($gp in @(Get-Process -ErrorAction SilentlyContinue)) {
                if ($gp.ProcessName -notmatch '(?i)(plain craft launcher|^pcl)') { continue }
                $id = [int]$gp.Id
                if ($seen.ContainsKey($id)) { continue }
                $seen[$id] = 1
                $exe = ''
                try { $exe = [string]$gp.MainModule.FileName } catch { }
                $dir = ''
                if ($exe) { $dir = Get-PclDirFromExe $exe }
                [void]$list.Add((New-Object PSObject -Property @{ Id = $id; Name = [string]$gp.ProcessName; Exe = $exe; Dir = $dir }))
            }
        } catch { }
    }
    return $list
}

# 只挑出「数据目录在目标 PCL 列表里」的运行中进程；别的目录里开的 PCL 不影响这次安装。
function Get-RunningPclFor([string[]]$pcls) {
    $res = @()
    $targets = @()
    foreach ($t in @($pcls)) {
        if ($t) { $targets += ([string]$t).TrimEnd('\').ToLower() }
    }
    if ($targets.Count -eq 0) { return $res }
    foreach ($pr in @(Get-RunningPcl)) {
        if (-not $pr.Dir) { continue }
        if ($targets -contains ([string]$pr.Dir).TrimEnd('\').ToLower()) { $res += $pr }
    }
    return $res
}

# 关闭给定的 PCL 进程：先试着正常关窗，等 3 秒还没退再强制结束，最后确认进程真的没了。
function Close-RunningPcl([object[]]$procs, [int]$WaitSec = 8) {
    if (-not $procs -or $procs.Count -eq 0) { return '' }
    foreach ($pr in $procs) {
        try {
            $gp = Get-Process -Id $pr.Id -ErrorAction SilentlyContinue
            if ($gp) { [void]$gp.CloseMainWindow() }
        } catch { }
    }
    $deadline = (Get-Date).AddSeconds(3)
    while ((Get-Date) -lt $deadline) {
        $left = @($procs | Where-Object { Get-Process -Id $_.Id -ErrorAction SilentlyContinue })
        if ($left.Count -eq 0) { return '' }
        Start-Sleep -Milliseconds 200
    }
    foreach ($pr in $procs) {
        try { Stop-Process -Id $pr.Id -Force -ErrorAction Stop } catch { }
    }
    $deadline = (Get-Date).AddSeconds($WaitSec)
    while ((Get-Date) -lt $deadline) {
        $left = @($procs | Where-Object { Get-Process -Id $_.Id -ErrorAction SilentlyContinue })
        if ($left.Count -eq 0) { return '' }
        Start-Sleep -Milliseconds 200
    }
    $leftNames = @($procs | Where-Object { Get-Process -Id $_.Id -ErrorAction SilentlyContinue } | ForEach-Object { $_.Name } | Select-Object -Unique) -join '、'
    return ('关不掉 PCL：' + $leftNames + ' 还在运行，请手动退出（包括右下角托盘）后再试')
}

function Find-PclDirs {
    $found = New-Object System.Collections.ArrayList
    $seen = @{}

    # 正在运行的 PCL：按进程 exe 路径反推数据目录，最准（多 PCL 时知道用户现在开的是哪一个）
    $runExes = New-Object System.Collections.ArrayList
    try {
        foreach ($pr in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)) {
            if (-not $pr.Name -or $pr.Name -notmatch '(?i)(plain craft launcher|^pcl)') { continue }
            if ($pr.ExecutablePath) { [void]$runExes.Add([string]$pr.ExecutablePath) }
        }
    } catch { }
    if ($runExes.Count -eq 0) {
        try {
            foreach ($gp in @(Get-Process -ErrorAction SilentlyContinue)) {
                if ($gp.ProcessName -notmatch '(?i)(plain craft launcher|^pcl)') { continue }
                try {
                    $ep = $gp.MainModule.FileName
                    if ($ep) { [void]$runExes.Add([string]$ep) }
                } catch { }
            }
        } catch { }
    }

    # 快捷方式的目标 exe（先只收集，后面统一判定）
    $lnkTargets = New-Object System.Collections.ArrayList
    try {
        $shell = New-Object -ComObject WScript.Shell
        $roots = @()
        foreach ($n in @('Desktop', 'AllUsersDesktop', 'Programs', 'AllUsersPrograms')) {
            try {
                $v = $shell.SpecialFolders($n)
                if ($v) { $roots += $v }
            } catch { }
        }
        $tb = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
        if (Test-Path -LiteralPath $tb) { $roots += $tb }
        foreach ($r in $roots) {
            foreach ($f in (Get-LnkFiles $r 2)) {
                $target = ''
                try { $target = $shell.CreateShortcut($f).TargetPath } catch { }
                if (-not $target) { continue }
                if ($target -notmatch '(?i)pcl|plain craft') { continue }
                if (-not (Test-Path -LiteralPath $target)) { continue }
                if (-not $lnkTargets.Contains($target)) { [void]$lnkTargets.Add($target) }
            }
        }
    } catch { }

    # 常见位置 + 安装器自己所在目录往上找（老规则的猜测列表，保留作兜底）
    $guess = @(
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'PCL'),
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'PCL2'),
        (Join-Path $env:APPDATA 'PCL'),
        # 不再猜 %APPDATA%\PCLCE / %LOCALAPPDATA%\PCLCE：按 PCL CE 源码那两个是共享数据/缓存目录，不是数据目录
        (Join-Path $env:USERPROFILE 'PCLCE')
    )
    $up = $script:Root
    for ($i = 0; $i -lt 3; $i++) {
        $up = Split-Path -Parent $up
        if (-not $up) { break }
        $guess += $up
        try {
            foreach ($s in @(Get-ChildItem -LiteralPath $up -Directory -ErrorAction SilentlyContinue)) { $guess += $s.FullName }
        } catch { }
    }

    # ---- 第一轮（优先）：严格规则——目录里既有 PCL / PCL CE 的 exe，又有 PCL\ 数据文件夹（含 Setup.ini / config.v1.yml） ----
    $strictRoots = @()
    foreach ($exe in $runExes) { $d = Split-Path -Parent ([string]$exe); if ($d) { $strictRoots += $d } }
    foreach ($t in $lnkTargets) { $d = Split-Path -Parent ([string]$t); if ($d) { $strictRoots += $d } }
    $desk = [Environment]::GetFolderPath('Desktop')
    if ($desk) { $strictRoots += $desk }
    foreach ($g in $guess) { if ($g) { $strictRoots += $g } }
    foreach ($root in $strictRoots) {
        if (-not $root) { continue }
        $rk = 'root:' + $root.TrimEnd('\').ToLower()
        if ($seen.ContainsKey($rk)) { continue }
        $seen[$rk] = 1
        $st = Get-PclStrictFromRoot $root
        if (-not $st) { continue }
        $key = $st.Dir.ToLower()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = 1
        $isRun = $false
        foreach ($exe in $runExes) {
            if ($exe -and ((Split-Path -Parent ([string]$exe)).TrimEnd('\') -ieq $root.TrimEnd('\'))) { $isRun = $true }
        }
        [void]$found.Add((New-Object PSObject -Property @{ Dir = $st.Dir; Exe = $st.Exe; Source = '自动识别（exe + PCL 文件夹）'; Running = $isRun; Strict = $true }))
    }

    # ---- 第二轮：老规则全部保留，命中的条目 Strict=$false（界面标「可能误判」） ----
    foreach ($exe in $runExes) {
        if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { continue }
        $dir = Get-PclDirFromExe $exe
        if (-not $dir) { continue }
        $key = $dir.ToLower()
        if ($seen.ContainsKey($key)) {
            foreach ($f in $found) { if ($f.Dir.ToLower() -eq $key) { $f.Running = $true } }
            continue
        }
        $seen[$key] = 1
        [void]$found.Add((New-Object PSObject -Property @{ Dir = $dir; Exe = $exe; Source = '运行中的 PCL'; Running = $true; Strict = $false }))
    }

    foreach ($target in $lnkTargets) {
        $dir = Get-PclDirFromExe $target
        if (-not $dir) { continue }
        $key = $dir.ToLower()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = 1
        [void]$found.Add((New-Object PSObject -Property @{ Dir = $dir; Exe = [string]$target; Source = '快捷方式'; Running = $false; Strict = $false }))
    }

    foreach ($g in $guess) {
        if (-not $g) { continue }
        if (-not (Test-PclDataDir $g)) { continue }
        $key = $g.ToLower()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = 1
        $exe = ''
        try {
            $e = @(Get-ChildItem -LiteralPath $g -Filter 'Plain Craft Launcher*.exe' -File -ErrorAction SilentlyContinue)
            if ($e.Count -gt 0) { $exe = $e[0].FullName }
        } catch { }
        [void]$found.Add((New-Object PSObject -Property @{ Dir = $g; Exe = $exe; Source = '常见位置'; Running = $false; Strict = $false }))
    }
    return $found
}

function Get-GameFromPcl([string]$pcl) {
    if (-not $pcl) { return '' }
    foreach ($name in @('Setup.ini', 'config.v1.yml')) {
        $ini = Join-Path $pcl $name
        if (-not (Test-Path -LiteralPath $ini)) { continue }
        $line = ''
        try {
            $line = @(Get-Content -LiteralPath $ini -Encoding UTF8 -ErrorAction Stop | Where-Object { $_ -match '^\s*LaunchFolderSelect\s*[:=]' }) | Select-Object -First 1
        } catch {
            try { $line = @(Get-Content -LiteralPath $ini -ErrorAction Stop | Where-Object { $_ -match '^\s*LaunchFolderSelect\s*[:=]' }) | Select-Object -First 1 } catch { }
        }
        if (-not $line) { continue }
        $v = ($line -replace '^\s*LaunchFolderSelect\s*[:=]\s*', '').Trim().Trim('"').TrimEnd('\')
        if (-not $v) { continue }
        if ($v.StartsWith('$')) {
            $rest = $v.Substring(1).TrimStart('\', '/')
            $base = Split-Path -Parent $pcl
            if (-not $base) { continue }
            $v = Join-Path $base $rest
        }
        if (Test-Path -LiteralPath $v) { return $v }
    }
    return ''
}

# 网易版常见目录：<盘>:\netease_minecraft_neoforge、<盘>:\MCLDownload\Game\.minecraft
function Test-NeteaseDir([string]$game) {
    if (-not $game) { return $false }
    try {
        $p = ([System.IO.Path]::GetFullPath($game)).TrimEnd('\').Replace('/', '\').ToLowerInvariant()
    } catch { return $false }
    if ($p -match '\\netease_minecraft_neoforge$') { return $true }
    if ($p -match '\\mcldownload\\game\\\.minecraft$') { return $true }
    return $false
}

# 版本隔离情况：未隔离（日志/存档在根目录共享）/ 部分隔离 / 全部隔离（不标，返回空）
function Get-IsolationTag([string]$game) {
    if (-not $game) { return '' }
    $v = Join-Path $game 'versions'
    if (-not (Test-Path -LiteralPath $v)) { return '' }
    $list = @()
    try { $list = @(Get-ChildItem -LiteralPath $v -Directory -ErrorAction SilentlyContinue) } catch { return '' }
    if ($list.Count -eq 0) { return '' }
    $iso = 0
    foreach ($d in $list) {
        if ((Test-Path -LiteralPath (Join-Path $d.FullName 'logs')) -or (Test-Path -LiteralPath (Join-Path $d.FullName 'saves'))) { $iso++ }
    }
    if ($iso -eq 0) { return '未隔离' }
    if ($iso -lt $list.Count) { return '部分隔离' }
    return ''
}

# 游戏目录列表里的后缀标签：网易版 / 未隔离 / 部分隔离
function Get-GameSuffix([string]$game) {
    $tags = @()
    if (Test-NeteaseDir $game) { $tags += '网易版' }
    $iso = Get-IsolationTag $game
    if ($iso) { $tags += $iso }
    if ($tags.Count -gt 0) { return (' · ' + ($tags -join ' · ')) }
    return ''
}

function Find-GameDirs {
    param([string[]]$PclDirs = @())

    $found = New-Object System.Collections.ArrayList
    $seen = @{}
    $cand = @()
    foreach ($p in $PclDirs) {
        if (-not $p) { continue }
        $g = Get-GameFromPcl $p
        if ($g) { $cand += $g }
        $g2 = Join-Path (Split-Path -Parent $p) '.minecraft'
        if (Test-Path -LiteralPath $g2) { $cand += $g2 }
    }
    $cand += (Join-Path $env:APPDATA '.minecraft')
    $cand += (Join-Path ([Environment]::GetFolderPath('Desktop')) '.minecraft')
    $cand += (Join-Path $script:Root '..\.minecraft')

    # 网易版：每个盘根目录下的两种常见位置（有 versions 才会被收进来）
    try {
        foreach ($drv in [System.IO.DriveInfo]::GetDrives()) {
            if ($drv.DriveType -ne 'Fixed' -and $drv.DriveType -ne 'Removable') { continue }
            if (-not $drv.IsReady) { continue }
            $r = $drv.RootDirectory.FullName
            $cand += (Join-Path $r 'netease_minecraft_neoforge')
            $cand += (Join-Path $r 'MCLDownload\Game\.minecraft')
        }
    } catch { }

    foreach ($g in $cand) {
        if (-not $g) { continue }
        if (-not (Test-Path -LiteralPath $g)) { continue }
        if (-not (Test-Path -LiteralPath (Join-Path $g 'versions'))) { continue }
        $full = ''
        try { $full = (Resolve-Path -LiteralPath $g).Path } catch { $full = $g }
        $key = $full.ToLower()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = 1
        [void]$found.Add($full)
    }
    return $found
}

function Get-InstCount([string]$game) {
    if (-not $game) { return 0 }
    $v = Join-Path $game 'versions'
    if (-not (Test-Path -LiteralPath $v)) { return 0 }
    try { return @(Get-ChildItem -LiteralPath $v -Directory -ErrorAction SilentlyContinue).Count } catch { return 0 }
}

# ---------------- 配置 / 安装 ----------------

function Read-ExistingConfig {
    $cfg = Join-Path $script:Root 'config.ini'
    $map = @{}
    if (-not (Test-Path -LiteralPath $cfg)) { return $map }
    try {
        foreach ($line in (Get-Content -LiteralPath $cfg -Encoding UTF8 -ErrorAction Stop)) {
            if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
            $i = $line.IndexOf('=')
            if ($i -le 0) { continue }
            $map[$line.Substring(0, $i).Trim().ToLower()] = $line.Substring($i + 1).Trim()
        }
    } catch { }
    return $map
}

function Write-Config([string]$java, [string[]]$games, [string[]]$pcls, [string]$data, [string]$cfgDir = '') {
    if (-not $cfgDir) { $cfgDir = $script:Root }
    $lines = New-Object System.Collections.ArrayList
    [void]$lines.Add('# PCL2 时间统计主页 · 由安装器生成（UTF-8）。想改路径直接改这里，refresh.vbs 会照着跑。')
    [void]$lines.Add('# game= 和 pcl= 都可以写多行，一行一个目录，所有目录会一起统计。')
    [void]$lines.Add('java=' + $java)
    if ($data -and ($data.TrimEnd('\') -ne $cfgDir.TrimEnd('\'))) {
        [void]$lines.Add('# 统计产物（sessions.json、面板、主页快照）写到这个目录；删掉这行就回到程序目录')
        [void]$lines.Add('data=' + $data)
    }
    foreach ($g in @($games)) {
        if ($g) { [void]$lines.Add('game=' + $g) }
    }
    foreach ($p in @($pcls)) {
        if ($p) { [void]$lines.Add('pcl=' + $p) }
    }
    [void]$lines.Add('replaceHome=' + [int]$script:OptReplace)
    [void]$lines.Add('installedAt=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    [void]$lines.Add('installer=1')
    $path = Join-Path $cfgDir 'config.ini'
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($path, ($lines -join "`r`n") + "`r`n", $enc)
    Log ('配置已写入 config.ini（' + @($games).Count + ' 个游戏目录，' + @($pcls).Count + ' 个 PCL）')
}

# 把运行文件装进数据目录：装完之后 data 目录自成一套（jar/vbs/模板/配置/产物都在里面）
function Install-AppFiles([string]$appDir) {
    if (-not $appDir) { return '没指定安装目录' }
    if ($appDir.TrimEnd('\') -eq $script:Root.TrimEnd('\')) { return '' }
    $files = @('refresh.jar', 'refresh.vbs', 'PCL主页.tpl.xaml', 'panel.tpl.html')
    foreach ($f in $files) {
        $src = Join-Path $script:Root $f
        if (-not (Test-Path -LiteralPath $src)) {
            if ($f -eq 'refresh.jar') { return '安装源里找不到 refresh.jar' }
            continue
        }
        try {
            Copy-Item -LiteralPath $src -Destination (Join-Path $appDir $f) -Force
        } catch {
            return ('复制 ' + $f + ' 失败：' + $_.Exception.Message)
        }
    }
    Log ('运行文件已装到：' + $appDir)
    return ''
}

function Test-GeneratedHomepage([string]$path) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return ('找不到生成的 PCL主页.xaml：' + $path) }
    $txt = ''
    try { $txt = [System.IO.File]::ReadAllText($path) } catch { return ('读不了 PCL主页.xaml：' + $_.Exception.Message) }
    $i0 = $txt.IndexOf('统计卡片 开始')
    $i1 = $txt.IndexOf('统计卡片 结束')
    if ($i0 -lt 0 -or $i1 -le $i0) { return 'PCL主页.xaml 里没有统计卡片区块（刷新可能没成功）' }
    $block = $txt.Substring($i0, $i1 - $i0)
    if ($block -notmatch 'Title="总游戏时长"') { return 'PCL主页.xaml 的统计卡片是空的（刷新没有写入数据）' }
    return ''
}

function Invoke-Refresh([string]$java, [string[]]$games, [string[]]$pcls, [string]$appDir = '') {
    if (-not $appDir) { $appDir = $script:Root }
    $jar = Join-Path $appDir 'refresh.jar'
    if (-not (Test-Path -LiteralPath $jar)) { return @{ Code = -1; Text = '找不到 refresh.jar' } }
    $exe = $java -replace '(?i)javaw\.exe$', 'java.exe'
    if (-not (Test-Path -LiteralPath $exe)) { $exe = $java }
    $argLine = '-Dfile.encoding=UTF-8 -jar "' + $jar + '"'
    foreach ($g in @($games)) { if ($g) { $argLine += ' --mc "' + $g + '"' } }
    foreach ($p in @($pcls)) { if ($p) { $argLine += ' --pcl "' + $p + '"' } }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $exe
        $psi.Arguments = $argLine
        $psi.WorkingDirectory = $appDir
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        $o = $p.StandardOutput.ReadToEnd()
        $e = $p.StandardError.ReadToEnd()
        if (-not $p.WaitForExit(120000)) {
            try { $p.Kill() } catch { }
            return @{ Code = -1; Text = ($o + $e + "`r`n统计超时（超过 120 秒）") }
        }
        return @{ Code = [int]$p.ExitCode; Text = ($o + $e) }
    } catch {
        return @{ Code = -1; Text = ('启动统计失败：' + $_.Exception.Message) }
    }
}

function Get-DefaultDataDir([string[]]$pcls) {
    # 默认把统计产物放在「第一个 PCL 目录的上一层 \ MCPlaytimeTracker \ data」，
    # 它跟着 PCL 走，不占用解压目录；一个 PCL 都没有就退回程序目录。
    $first = ''
    foreach ($p in @($pcls)) { if ($p) { $first = [string]$p; break } }
    if ($first) {
        $parent = Split-Path -Parent $first
        if ($parent) { return (Join-Path (Join-Path $parent 'MCPlaytimeTracker') 'data') }
    }
    return $script:Root
}

function Set-PclLocalHomepage([string]$pcl, [string]$backupDir) {
    # 把主页来源改成「读取本地文件」（UiCustomType 1），其余行原样保留：
    #   PCL2 原版用 Setup.ini（UiCustomType:1）；PCL CE 用数据目录里的 config.v1.yml（YAML：UiCustomType: 1）
    # 同一目录里两个文件都在（同时装了原版和 CE）就都改。
    $targets = @()
    foreach ($name in @('Setup.ini', 'config.v1.yml')) {
        $f = Join-Path $pcl $name
        if (Test-Path -LiteralPath $f) { $targets += $f }
    }
    if ($targets.Count -eq 0) { return '找不到 Setup.ini（PCL2）或 config.v1.yml（PCL CE）：' + $pcl }

    $changed = 0
    $errMsg = ''
    foreach ($ini in $targets) {
        $leafName = Split-Path -Leaf $ini
        $isYml = ($leafName -like '*.yml')
        if ($isYml) { $newLine = 'UiCustomType: 1' } else { $newLine = 'UiCustomType:1' }
        try {
            $bytes = [System.IO.File]::ReadAllBytes($ini)
        } catch {
            $errMsg = ('读取 ' + $leafName + ' 失败：' + $_.Exception.Message)
            Log ('⚠ ' + $errMsg)
            continue
        }
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        $off = 0
        if ($hasBom) { $off = 3 }
        $text = [System.Text.Encoding]::UTF8.GetString($bytes, $off, $bytes.Length - $off)
        $nl = "`n"
        if ($text.Contains("`r`n")) { $nl = "`r`n" }
        $text = $text -replace "[\r\n]+$", ''
        $lines = @($text -split "`r?`n")

        $found = $false
        $fileChanged = $false
        $out = New-Object System.Collections.ArrayList
        foreach ($ln in $lines) {
            if ($ln -match '^(\s*)UiCustomType\s*:') {
                $indent = $Matches[1]
                $found = $true
                if ($ln -notmatch '^\s*UiCustomType\s*:\s*1\s*$') { $fileChanged = $true }
                [void]$out.Add($indent + $newLine)
            } else {
                [void]$out.Add($ln)
            }
        }
        if (-not $found) { [void]$out.Add($newLine); $fileChanged = $true }
        if (-not $fileChanged) {
            Log ('PCL 主页来源已经是「读取本地文件」，无需修改：' + $ini)
            continue
        }

        if ($backupDir) {
            try {
                if (-not (Test-Path -LiteralPath $backupDir)) { [void](New-Item -ItemType Directory -Path $backupDir -Force) }
                $leaf = Split-Path -Leaf $pcl
                if (-not $leaf) { $leaf = 'PCL' }
                if ($isYml) { $bPrefix = 'Config'; $bExt = '.yml' } else { $bPrefix = 'Setup'; $bExt = '.ini' }
                # 文件名里带路径短标签，区分同名目录（D:\mc\PCL 和 E:\mc\PCL 各有各的备份）
                $stem = $bPrefix + '_' + $leaf + '_' + (Get-BackupTag $pcl)
                # 这个目录以前备份过就不再存（保住第一次装之前的原件，反复重装不累积）
                $old = Get-ChildItem -LiteralPath $backupDir -Filter ($stem + '_*' + $bExt) -ErrorAction SilentlyContinue |
                    Sort-Object Name | Select-Object -First 1
                if ($old) {
                    Log ('已有 ' + $leafName + ' 备份，跳过 → 备份\' + $old.Name)
                } else {
                    $bak = Join-Path $backupDir ($stem + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + $bExt)
                    Copy-Item -LiteralPath $ini -Destination $bak -Force
                    Log ('已备份 ' + $leafName + ' → ' + $bak)
                }
            } catch { Log ('⚠ 备份 ' + $leafName + ' 失败：' + $_.Exception.Message) }
        }
        try {
            $enc = New-Object System.Text.UTF8Encoding($hasBom)
            [System.IO.File]::WriteAllText($ini, (([string[]]$out.ToArray()) -join $nl) + $nl, $enc)
        } catch {
            $errMsg = ('写入 ' + $leafName + ' 失败：' + $_.Exception.Message)
            Log ('⚠ ' + $errMsg)
            continue
        }
        # 写完立刻回读，确认 UiCustomType 真的变成了 1（只读/被占用/被别的程序改回去都算失败）
        $backOk = $false
        try {
            $after = [System.IO.File]::ReadAllText($ini)
            if ($after -match '(?m)^\s*UiCustomType\s*:\s*1\s*$') { $backOk = $true }
        } catch { }
        if (-not $backOk) {
            $errMsg = ('回读 ' + $leafName + ' 失败：UiCustomType 没有变成 1（文件可能只读或被占用）')
            Log ('⚠ ' + $errMsg)
            continue
        }
        Log ('已把 PCL 主页来源切到「读取本地文件」（' + $newLine + '）：' + $ini)
        $changed++
    }
    if ($errMsg) { return $errMsg }
    if ($changed -eq 0) { return 'UNCHANGED' }
    return ''
}

function Invoke-Install([string]$java, [string[]]$games, [string[]]$pcls, [string]$data) {
    $result = New-Object System.Collections.ArrayList

    if (-not $java -or -not (Test-Path -LiteralPath $java)) {
        return '安装失败：Java 路径无效：' + $java
    }
    $maj = Get-Major ($java -replace '(?i)javaw\.exe$', 'java.exe')
    if ($maj -gt 0 -and $maj -lt 17) {
        return ('安装失败：这个 Java 是 ' + $maj + '，太旧了。统计程序要求 Java 17 或更高。' + "`r`n" +
                'PCL 里「设置 → Java」可以下载一个 17/21，再来装一次。')
    }

    $games = @($games | Where-Object { $_ })
    $pcls = @($pcls | Where-Object { $_ })
    if ($pcls.Count -eq 0) { return '安装失败：没有指定 PCL 目录：本工具必须配合 PCL2 使用，请先找到 PCL 文件夹' }
    if ($games.Count -eq 0) { return '安装失败：没有指定游戏目录' }

    foreach ($game in $games) {
        if (-not (Test-Path -LiteralPath $game)) { return '安装失败：游戏目录无效：' + $game }
        if (-not (Test-Path -LiteralPath (Join-Path $game 'versions'))) {
            return '安装失败：游戏目录里没有 versions 文件夹，请确认选的是 .minecraft 那一层：' + $game
        }
    }
    foreach ($pcl in $pcls) {
        if (-not (Test-PclDataDir $pcl)) { return '安装失败：PCL 数据目录里没有 Setup.ini（PCL2）或 config.v1.yml（PCL CE）：' + $pcl }
    }

    # PCL 开着时会把内存里的旧设置写回 Setup.ini / config.v1.yml，把安装器的修改冲掉，
    # 所以真正写入前再确认一次目标 PCL 没在运行（UI 和 -Apply 会先把 PCL 关掉）
    $runPclCheck = @(Get-RunningPclFor $pcls)
    if ($runPclCheck.Count -gt 0) {
        $rn = (@($runPclCheck | ForEach-Object { $_.Name } | Select-Object -Unique) -join '、')
        return ('安装失败：PCL 正在运行（' + $rn + '）。请先退出 PCL（包括右下角托盘）再安装，否则它会把旧设置写回去。')
    }

    foreach ($game in $games) {
        Log ('游戏目录：' + $game + '（' + (Get-InstCount $game) + ' 个实例' + (Get-GameSuffix $game) + '）')
    }

    # 数据目录：没指定就用默认值（第一个 PCL 的上一层 \ MCPlaytimeTracker \ data，
    # 一个 PCL 都没有才退回程序目录）。换目录时把旧的会话索引带过去，历史不丢。
    $dataDir = Get-DefaultDataDir $pcls
    if ($data -and $data.Trim()) { $dataDir = $data.Trim().TrimEnd('\') }
    if (-not (Test-Path -LiteralPath $dataDir)) {
        try { [void](New-Item -ItemType Directory -Path $dataDir -Force) }
        catch { return '安装失败：数据目录建不出来：' + $dataDir }
    }
    if (-not (Test-Path -LiteralPath $dataDir -PathType Container)) {
        return '安装失败：数据目录不是一个文件夹：' + $dataDir
    }
    $appDir = $dataDir

    # 绿色安装：解压目录（Install.ps1 所在处）迟早会被删，日志和备份从这之后都写进安装目录
    if ($appDir -and ($script:LogDir.TrimEnd('\') -ne $appDir.TrimEnd('\'))) {
        try { $script:LogDir = $appDir } catch { }
    }

    if ($appDir.TrimEnd('\') -ne $script:Root.TrimEnd('\')) {
        Log ('数据目录：' + $dataDir + '（运行文件也装到这里）')
        $newIdx = Join-Path $dataDir 'sessions.json'
        if (-not (Test-Path -LiteralPath $newIdx)) {
            # 旧索引可能在安装源目录，也可能在上一次安装目录（旧 config.ini 的 data= 指向那边）
            $cands = @((Join-Path $script:Root 'sessions.json'))
            try {
                $oldCfg = Join-Path $script:Root 'config.ini'
                if (Test-Path -LiteralPath $oldCfg) {
                    foreach ($ln in (Get-Content -LiteralPath $oldCfg -Encoding UTF8 -ErrorAction SilentlyContinue)) {
                        if ($ln -match '^\s*data\s*=\s*(.+?)\s*$') { $cands += (Join-Path $Matches[1].Trim() 'sessions.json') }
                    }
                }
            } catch { }
            foreach ($cand in $cands) {
                if (-not (Test-Path -LiteralPath $cand)) { continue }
                if ([IO.Path]::GetFullPath($cand) -eq [IO.Path]::GetFullPath($newIdx)) { continue }
                try {
                    Copy-Item -LiteralPath $cand -Destination $newIdx -Force
                    Log '已把原来的会话索引复制过去（历史记录不会丢）'
                    [void]$result.Add('旧会话索引已复制到新数据目录')
                    break
                } catch { Log ('⚠ 复制旧索引失败：' + $_.Exception.Message) }
            }
        }
    } else {
        Log ('数据目录：' + $dataDir + '（跟程序放一起）')
    }
    # 运行文件（refresh.jar / refresh.vbs / 模板）一起装进数据目录，装完 data 目录自成一套
    $copyErr = Install-AppFiles $appDir
    if ($copyErr) { return ('安装失败：' + $copyErr) }

    $backupDir = Join-Path $appDir '备份'
    if ($script:OptReplace -and $pcls.Count -gt 0) {
        foreach ($pcl in $pcls) {
            $leaf = Split-Path -Leaf $pcl
            if (-not $leaf) { $leaf = 'PCL' }
            foreach ($customName in @('Custom.xaml', 'Custom.axaml')) {
                $custom = Join-Path $pcl $customName
                if (-not (Test-Path -LiteralPath $custom)) { continue }
                $prefix = if ($customName -eq 'Custom.axaml') { 'CustomAxaml' } else { 'Custom' }
                $ext = [System.IO.Path]::GetExtension($customName)
                if (-not (Test-Path -LiteralPath $backupDir)) {
                    try { [void](New-Item -ItemType Directory -Path $backupDir -Force -ErrorAction Stop) }
                    catch { return ('安装失败：备份目录建不出来：' + $_.Exception.Message) }
                }
                # 文件名里带路径短标签，区分同名目录（D:\mc\PCL 和 E:\mc\PCL 各有各的备份）
                $stem = $prefix + '_' + $leaf + '_' + (Get-BackupTag $pcl)
                # 该 PCL 的这一类文件只要以前备份过就不再存（与 AGENT_INSTALL.md 一致）：
                # 保住第一次装之前的原件；反复重装不会累积「改造后的版本」垃圾
                $old = Get-ChildItem -LiteralPath $backupDir -Filter ($stem + '_*' + $ext) -ErrorAction SilentlyContinue |
                    Sort-Object Name | Select-Object -First 1
                if ($old) {
                    Log ('已有原主页备份，跳过 → 备份\' + $old.Name)
                    continue
                }
                $bak = Join-Path $backupDir ($stem + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + $ext)
                try {
                    Copy-Item -LiteralPath $custom -Destination $bak -Force -ErrorAction Stop
                } catch {
                    return ('安装失败：备份原主页失败（' + $custom + '）：' + $_.Exception.Message)
                }
                Log ('已备份原主页 → ' + $bak)
                [void]$result.Add('原主页已备份（' + $leaf + ' / ' + $customName + '）')
            }
        }
    }

    Write-Config $java $games $pcls $dataDir $appDir

    if ($script:OptRun -or $script:OptReplace) {
        Log '正在统计（第一次要解析全部日志，稍等几秒）…'
        # 没勾「把统计写进 PCL 主页」时不把 PCL 目录交给统计程序，
        # 免得它直接覆盖原主页（config.ini 里 replaceHome=0 也会让 Refresh 跳过同步）
        $refreshPcls = @()
        if ($script:OptReplace) { $refreshPcls = $pcls }
        $rr = Invoke-Refresh $java $games $refreshPcls $appDir
        $refreshCode = [int]$rr.Code
        $refreshText = [string]$rr.Text
        foreach ($l in ($refreshText -split "`r?`n")) { if ($l.Trim()) { Log ('  ' + $l.Trim()) } }
        if ($refreshCode -ne 0) {
            $tail = @($refreshText -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 3) -join '；'
            if (-not $tail) { $tail = '没有输出' }
            return ('安装失败：统计程序出错（退出码 ' + $refreshCode + '）：' + $tail)
        }
    }

    if ($script:OptReplace) {
        if ($pcls.Count -eq 0) {
            return '安装失败：没有 PCL 目录，无法写入主页'
        }
        $src = Join-Path $dataDir 'PCL主页.xaml'
        $bad = Test-GeneratedHomepage $src
        if ($bad) { return ('安装失败：' + $bad) }
        $srcText = ''
        try { $srcText = [System.IO.File]::ReadAllText($src) } catch { return ('安装失败：读不了生成的主页：' + $_.Exception.Message) }
        $written = 0
        foreach ($pcl in $pcls) {
            # PCL CE 目录里已有 Custom.axaml 时，CE 只读 axaml，所以两个都写
            $targets = @((Join-Path $pcl 'Custom.xaml'))
            $axaml = Join-Path $pcl 'Custom.axaml'
            if (Test-Path -LiteralPath $axaml) { $targets += $axaml }
            foreach ($dst in $targets) {
                try {
                    Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop
                    $now = [System.IO.File]::ReadAllText($dst)
                    if ($now -ne $srcText) { throw '写入后内容和生成的不一致' }
                } catch {
                    return ('安装失败：主页写入失败（' + $dst + '）：' + $_.Exception.Message)
                }
                $written++
                Log ('主页已写入 ' + $dst)
            }
        }
        [void]$result.Add(('' + $pcls.Count + ' 个 PCL 的主页已替换（' + $written + ' 个文件）'))
    }

    if ($script:OptAutoSwitch) {
        if ($pcls.Count -eq 0) {
            return '安装失败：没有 PCL 目录，无法切换主页来源'
        } else {
            $switched = 0
            $switchErrs = @()
            foreach ($pcl in $pcls) {
                $err = Set-PclLocalHomepage $pcl $backupDir
                if ($err -eq 'UNCHANGED') { continue }
                if ($err) {
                    Log ('⚠ ' + $err)
                    $switchErrs += ((Split-Path -Leaf $pcl) + '：' + $err)
                } else { $switched++ }
            }
            if ($switchErrs.Count -gt 0) {
                return ('安装失败：自动切换主页来源失败（' + ($switchErrs -join '；') + '）')
            }
            if ($switched -gt 0) {
                Log 'PCL 已关闭的前提下，重新打开 PCL 就会生效'
                [void]$result.Add(('' + $switched + ' 个 PCL 的主页来源已切到本地文件'))
            }
        }
    }

    Log '安装完成'
    return ($result -join '；')
}

# ---------------- 检测汇总 ----------------

function Show-Check {
    Write-Host '=== Java ==='
    $pclDirs = @(Find-PclDirs)
    $pclList = @()
    foreach ($p in $pclDirs) { $pclList += $p.Dir }
    $gameDirs = @(Find-GameDirs -PclDirs $pclList)
    $javaList = @(Find-JavaCandidates -GameDirs $gameDirs)
    if ($javaList.Count -eq 0) { Write-Host '  （没找到）' }
    foreach ($j in $javaList) { Write-Host ('  v' + $j.Major + '  ' + $j.Path + '   [' + $j.Source + ']') }

    Write-Host '=== PCL ==='
    if ($pclDirs.Count -eq 0) { Write-Host '  （没找到：本工具必须配合 PCL2 使用）' }
    foreach ($p in $pclDirs) {
        $tags = @()
        $kind = Get-PclKind $p.Dir
        if ($kind) { $tags += $kind }
        if ($p.Running) { $tags += '运行中' }
        if (-not $p.Strict) { $tags += '可能误判' }
        Write-Host ('  ' + $p.Dir + '   [' + ($tags -join ' · ') + ']   exe=' + $p.Exe + '   [' + $p.Source + ']')
    }

    Write-Host '=== 游戏目录 ==='
    if ($gameDirs.Count -eq 0) { Write-Host '  （没找到）' }
    foreach ($g in $gameDirs) {
        $tags = @()
        if (Test-NeteaseDir $g) { $tags += '网易版' }
        $iso = Get-IsolationTag $g
        if ($iso) { $tags += $iso }
        $tg = ''
        if ($tags.Count -gt 0) { $tg = ' [' + ($tags -join ',') + ']' }
        Write-Host ('  ' + $g + '   ' + (Get-InstCount $g) + ' 个实例' + $tg)
    }
}

# ---------------- 图形界面（向导） ----------------

function Show-Ui {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $C = @{
        Primary     = [System.Drawing.Color]::FromArgb(37, 99, 235)
        PrimaryDark = [System.Drawing.Color]::FromArgb(29, 78, 216)
        Text        = [System.Drawing.Color]::FromArgb(17, 24, 39)
        Sub         = [System.Drawing.Color]::FromArgb(75, 85, 99)
        Muted       = [System.Drawing.Color]::FromArgb(107, 114, 128)
        Line        = [System.Drawing.Color]::FromArgb(229, 231, 235)
        Ok          = [System.Drawing.Color]::FromArgb(5, 150, 105)
        Err         = [System.Drawing.Color]::FromArgb(220, 38, 38)
        Chip        = [System.Drawing.Color]::FromArgb(243, 244, 246)
        ChipHover   = [System.Drawing.Color]::FromArgb(229, 231, 235)
    }
    $fontName = 'Microsoft YaHei UI'
    $f9 = New-Object System.Drawing.Font($fontName, 9)
    $f10 = New-Object System.Drawing.Font($fontName, 10)
    $f11b = New-Object System.Drawing.Font($fontName, 11, [System.Drawing.FontStyle]::Bold)
    $f16b = New-Object System.Drawing.Font($fontName, 16, [System.Drawing.FontStyle]::Bold)

    function New-Lbl([string]$text, [int]$x, [int]$y, [int]$w, [int]$h, $font, $color) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $text
        $l.Location = New-Object System.Drawing.Point($x, $y)
        $l.Size = New-Object System.Drawing.Size($w, $h)
        $l.Font = $font
        $l.ForeColor = $color
        $l.BackColor = [System.Drawing.Color]::Transparent
        return $l
    }

    function New-Btn([string]$text, [int]$w, [int]$h, [string]$kind) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $text
        $b.Size = New-Object System.Drawing.Size($w, $h)
        $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $b.FlatAppearance.BorderSize = 0
        $b.Font = $f10
        $b.Cursor = [System.Windows.Forms.Cursors]::Hand
        $b.UseVisualStyleBackColor = $false
        if ($kind -eq 'primary') {
            $b.BackColor = $C.Primary
            $b.ForeColor = [System.Drawing.Color]::White
            $b.FlatAppearance.MouseOverBackColor = $C.PrimaryDark
            $b.FlatAppearance.MouseDownBackColor = $C.PrimaryDark
        } elseif ($kind -eq 'ghost') {
            $b.BackColor = [System.Drawing.Color]::White
            $b.ForeColor = $C.Sub
            $b.FlatAppearance.BorderSize = 1
            $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(203, 213, 225)
            $b.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
        } else {
            $b.BackColor = $C.Chip
            $b.ForeColor = $C.Sub
            $b.FlatAppearance.MouseOverBackColor = $C.ChipHover
        }
        return $b
    }

    # ---------- 窗口 ----------
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'PCL2 时间统计主页 · 安装向导'
    $form.ClientSize = New-Object System.Drawing.Size(760, 540)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedSingle'
    $form.MaximizeBox = $false
    $form.BackColor = [System.Drawing.Color]::White
    $form.Font = $f10

    $header = New-Object System.Windows.Forms.Panel
    $header.Location = New-Object System.Drawing.Point(0, 0)
    $header.Size = New-Object System.Drawing.Size(760, 76)
    $header.BackColor = [System.Drawing.Color]::FromArgb(15, 23, 42)
    $form.Controls.Add($header)

    $lblHead = New-Lbl 'PCL2 时间统计主页' 28 10 500 36 $f16b ([System.Drawing.Color]::White)
    $header.Controls.Add($lblHead)
    $lblHeadSub = New-Lbl '安装向导 · 把 Minecraft 的游玩时长统计写进 PCL 的首页' 28 46 700 22 $f9 ([System.Drawing.Color]::FromArgb(148, 163, 184))
    $header.Controls.Add($lblHeadSub)

    # 步骤条
    $stepNames = @('① 找到 PCL2', '② 选游戏目录', '③ 安装选项', '④ 开始安装')
    $stepX = @(32, 212, 392, 572)
    $stepLabels = @()
    for ($i = 0; $i -lt 4; $i++) {
        $sl = New-Lbl $stepNames[$i] $stepX[$i] 88 170 26 $f10 $C.Muted
        $form.Controls.Add($sl)
        $stepLabels += $sl
    }
    $line1 = New-Object System.Windows.Forms.Panel
    $line1.Location = New-Object System.Drawing.Point(0, 126)
    $line1.Size = New-Object System.Drawing.Size(760, 1)
    $line1.BackColor = $C.Line
    $form.Controls.Add($line1)

    # 内容区：4 页
    $contentY = 128
    $contentH = 348
    $p1 = New-Object System.Windows.Forms.Panel
    $p1.Location = New-Object System.Drawing.Point(0, $contentY)
    $p1.Size = New-Object System.Drawing.Size(760, $contentH)
    $p1.BackColor = [System.Drawing.Color]::White
    $form.Controls.Add($p1)
    $p2 = New-Object System.Windows.Forms.Panel
    $p2.Location = New-Object System.Drawing.Point(0, $contentY)
    $p2.Size = New-Object System.Drawing.Size(760, $contentH)
    $p2.BackColor = [System.Drawing.Color]::White
    $form.Controls.Add($p2)
    $p3 = New-Object System.Windows.Forms.Panel
    $p3.Location = New-Object System.Drawing.Point(0, $contentY)
    $p3.Size = New-Object System.Drawing.Size(760, $contentH)
    $p3.BackColor = [System.Drawing.Color]::White
    $form.Controls.Add($p3)
    $p4 = New-Object System.Windows.Forms.Panel
    $p4.Location = New-Object System.Drawing.Point(0, $contentY)
    $p4.Size = New-Object System.Drawing.Size(760, $contentH)
    $p4.BackColor = [System.Drawing.Color]::White
    $form.Controls.Add($p4)
    $p2.Visible = $false
    $p3.Visible = $false
    $p4.Visible = $false

    # ---------- 第 1 页：找到 PCL2 ----------
    $p1.Controls.Add((New-Lbl '先确认你的 PCL' 32 10 696 32 $f16b $C.Text))
    $p1.Controls.Add((New-Lbl '点「选择 PCL 程序…」选 PCL 的 exe 或快捷方式，或点「自动识别（不完善）」；PCL2 / PCL CE 都支持。' 32 44 708 22 $f10 $C.Sub))

    $lblPclState = New-Lbl '' 32 74 700 24 $f10 $C.Text
    $p1.Controls.Add($lblPclState)

    $lstPcl = New-Object System.Windows.Forms.CheckedListBox
    # 第 1 页布局：说明 + 状态 → 整行大按钮「选择 PCL 程序…」→ 列表框 → 框下面一行小按钮（自动识别 / 移除选中）→ 底部说明
    $lstPcl.Location = New-Object System.Drawing.Point(32, 166)
    $lstPcl.Size = New-Object System.Drawing.Size(696, 100)
    $lstPcl.Font = $f10
    $lstPcl.CheckOnClick = $true
    $lstPcl.IntegralHeight = $false
    $lstPcl.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $lstPcl.HorizontalScrollbar = $true
    $p1.Controls.Add($lstPcl)

    $btnPclAdd = New-Btn '选择 PCL 程序…' 696 56 'primary'
    $btnPclAdd.Font = $f16b
    $btnPclAdd.Location = New-Object System.Drawing.Point(32, 102)
    $p1.Controls.Add($btnPclAdd)
    $btnPclAuto = New-Btn '自动识别（不完善）' 180 32 'ghost'
    $btnPclAuto.Font = $f9
    $btnPclAuto.Location = New-Object System.Drawing.Point(32, 272)
    $p1.Controls.Add($btnPclAuto)
    $btnPclDel = New-Btn '移除选中' 100 32 'ghost'
    $btnPclDel.Font = $f9
    $btnPclDel.Location = New-Object System.Drawing.Point(224, 272)
    $p1.Controls.Add($btnPclDel)

    $p1.Controls.Add((New-Lbl "不知道 exe 在哪？直接选桌面上的 PCL 快捷方式，或右键它 →「打开文件所在的位置」选里面的 PCL 程序。`r`n也可先打开一次 PCL 再点框下面的「自动识别（不完善）」；手动选好的不会被自动识别清掉。" 32 310 708 38 $f9 $C.Muted))

    # ---------- 第 2 页：选游戏目录 ----------
    $p2.Controls.Add((New-Lbl '选择 Minecraft 游戏目录' 32 10 696 32 $f16b $C.Text))
    $p2.Controls.Add((New-Lbl '选 .minecraft 或网易版目录（里面要有 versions）；没开版本隔离 / 部分隔离的也能统计，自动找到的已勾上。' 32 44 700 22 $f10 $C.Sub))

    $lblGameState = New-Lbl '' 32 74 700 24 $f10 $C.Text
    $p2.Controls.Add($lblGameState)

    $lstGame = New-Object System.Windows.Forms.CheckedListBox
    $lstGame.Location = New-Object System.Drawing.Point(32, 104)
    $lstGame.Size = New-Object System.Drawing.Size(560, 164)
    $lstGame.Font = $f10
    $lstGame.CheckOnClick = $true
    $lstGame.IntegralHeight = $false
    $lstGame.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $lstGame.HorizontalScrollbar = $true
    $p2.Controls.Add($lstGame)

    $btnGameAdd = New-Btn '添加 .minecraft…' 136 34 'ghost'
    $btnGameAdd.Location = New-Object System.Drawing.Point(604, 104)
    $p2.Controls.Add($btnGameAdd)
    $btnGameDel = New-Btn '移除选中' 136 34 'ghost'
    $btnGameDel.Location = New-Object System.Drawing.Point(604, 146)
    $p2.Controls.Add($btnGameDel)

    $p2.Controls.Add((New-Lbl '找不到？点「添加 .minecraft…」，选中里面带 versions 文件夹的那一层。' 32 284 708 22 $f9 $C.Muted))

    # ---------- 第 3 页：安装选项 ----------
    $p3.Controls.Add((New-Lbl '安装选项' 32 8 696 32 $f16b $C.Text))
    $p3.Controls.Add((New-Lbl '默认设置就适合大多数人，不用改也能直接用。' 32 40 700 20 $f10 $C.Sub))
    $p3.Controls.Add((New-Lbl 'Java 运行时（统计程序靠它运行，需要 17 或更高）' 32 68 700 20 $f10 $C.Text))

    $cbJava = New-Object System.Windows.Forms.ComboBox
    $cbJava.Location = New-Object System.Drawing.Point(32, 90)
    $cbJava.Size = New-Object System.Drawing.Size(470, 26)
    $cbJava.Font = $f10
    $cbJava.DropDownStyle = 'DropDown'
    $p3.Controls.Add($cbJava)

    $btnJava = New-Btn '浏览…' 76 28 'ghost'
    $btnJava.Location = New-Object System.Drawing.Point(510, 88)
    $p3.Controls.Add($btnJava)
    $btnJavaDl = New-Btn '下载 Java 21' 108 28 'ghost'
    $btnJavaDl.Location = New-Object System.Drawing.Point(594, 88)
    $p3.Controls.Add($btnJavaDl)

    $lblJava = New-Lbl '' 32 122 708 22 $f9 $C.Muted
    $p3.Controls.Add($lblJava)

    $p3.Controls.Add((New-Lbl '勾选项' 32 152 700 20 $f10 $C.Text))
    $cbReplace = New-Object System.Windows.Forms.CheckBox
    $cbReplace.Text = '把统计写进 PCL 主页（原来的主页会自动备份，不用担心被覆盖）'
    $cbReplace.Location = New-Object System.Drawing.Point(32, 176)
    $cbReplace.Size = New-Object System.Drawing.Size(708, 22)
    $cbReplace.Font = $f10
    $cbReplace.Checked = $true
    $p3.Controls.Add($cbReplace)
    $cbRun = New-Object System.Windows.Forms.CheckBox
    $cbRun.Text = '装完立刻统计一次（要等几秒，打开 PCL 就能看到数字）'
    $cbRun.Location = New-Object System.Drawing.Point(32, 202)
    $cbRun.Size = New-Object System.Drawing.Size(708, 22)
    $cbRun.Font = $f10
    $cbRun.Checked = $true
    $p3.Controls.Add($cbRun)
    $cbAuto = New-Object System.Windows.Forms.CheckBox
    $cbAuto.Text = '顺便把 PCL 的主页来源切到「读取本地文件」（PCL 开着的话，装完重开一次生效）'
    $cbAuto.Location = New-Object System.Drawing.Point(32, 228)
    $cbAuto.Size = New-Object System.Drawing.Size(708, 22)
    $cbAuto.Font = $f10
    $cbAuto.Checked = $true
    $p3.Controls.Add($cbAuto)

    $p3.Controls.Add((New-Lbl '安装位置（不用改；装完这个文件夹可以单独拷走或直接删除）' 32 262 708 20 $f10 $C.Text))

    $tbData = New-Object System.Windows.Forms.TextBox
    $tbData.Location = New-Object System.Drawing.Point(32, 286)
    $tbData.Size = New-Object System.Drawing.Size(600, 26)
    $tbData.Font = $f10
    $tbData.Text = $script:Root
    $script:LastDefaultData = $script:Root
    $p3.Controls.Add($tbData)

    $btnData = New-Btn '浏览…' 84 28 'ghost'
    $btnData.Location = New-Object System.Drawing.Point(642, 284)
    $p3.Controls.Add($btnData)

    $lblData = New-Lbl '默认放在 PCL 旁边；运行文件、统计结果和备份都会装到这里。' 32 318 708 20 $f9 $C.Muted
    $p3.Controls.Add($lblData)

    # ---------- 第 4 页：安装 ----------
    $lblInstallTitle = New-Lbl '正在安装…' 32 10 696 32 $f16b $C.Text
    $p4.Controls.Add($lblInstallTitle)
    $lblInstallSub = New-Lbl '' 32 44 700 42 $f10 $C.Sub
    $p4.Controls.Add($lblInstallSub)

    $logBox = New-Object System.Windows.Forms.TextBox
    $logBox.Location = New-Object System.Drawing.Point(32, 92)
    $logBox.Size = New-Object System.Drawing.Size(696, 196)
    $logBox.Multiline = $true
    $logBox.ReadOnly = $true
    $logBox.ScrollBars = 'Vertical'
    $logBox.BackColor = [System.Drawing.Color]::FromArgb(15, 23, 42)
    $logBox.ForeColor = [System.Drawing.Color]::FromArgb(226, 232, 240)
    $logBox.Font = $f9
    $p4.Controls.Add($logBox)
    $script:LogBox = $logBox

    $btnOpenDir = New-Btn '打开安装目录' 128 34 'ghost'
    $btnOpenDir.Location = New-Object System.Drawing.Point(32, 300)
    $btnOpenDir.Visible = $false
    $p4.Controls.Add($btnOpenDir)

    # ---------- 底栏 ----------
    $footLine = New-Object System.Windows.Forms.Panel
    $footLine.Location = New-Object System.Drawing.Point(0, 476)
    $footLine.Size = New-Object System.Drawing.Size(760, 1)
    $footLine.BackColor = $C.Line
    $form.Controls.Add($footLine)

    $lblFoot = New-Lbl '' 28 498 460 24 $f9 $C.Muted
    $form.Controls.Add($lblFoot)

    $btnBack = New-Btn '上一步' 100 36 'ghost'
    $btnBack.Location = New-Object System.Drawing.Point(500, 490)
    $form.Controls.Add($btnBack)
    $btnNext = New-Btn '下一步  →' 124 36 'primary'
    $btnNext.Location = New-Object System.Drawing.Point(612, 490)
    $form.Controls.Add($btnNext)

    $script:WizStep = 0
    $script:WizInstalled = $false
    $script:WizInstallFailed = $false
    $script:WizInstalling = $false
    $script:WizInstallDir = ''
    $script:GameTextToPath = @{}
    $script:LastPclSig = ''

    $goStep = {
        param([int]$n)
        $script:WizStep = $n
        $p1.Visible = ($n -eq 0)
        $p2.Visible = ($n -eq 1)
        $p3.Visible = ($n -eq 2)
        $p4.Visible = ($n -eq 3)
        for ($i = 0; $i -lt 4; $i++) {
            if ($i -lt $n) { $stepLabels[$i].ForeColor = $C.Ok }
            elseif ($i -eq $n) { $stepLabels[$i].ForeColor = $C.Primary }
            else { $stepLabels[$i].ForeColor = $C.Muted }
        }
        if ($n -eq 1 -or $n -eq 2) { $btnBack.Visible = $true } else { $btnBack.Visible = $false }
        $btnNext.Visible = $true
        $btnNext.Enabled = $true
        if ($n -eq 3) { $btnNext.Text = '完成' } else { $btnNext.Text = '下一步  →' }
        $lblFoot.Text = ''
        $lblFoot.ForeColor = $C.Muted
    }

    $detectCore = {
        param([switch]$WithPcl)
        if (-not $script:PclTextToPath) { $script:PclTextToPath = @{} }
        # 记下用户已经选好的 Java（下拉选的 / 手动「浏览…」选的 / 刚下载的），重算时尽量保留
        $prevJava = ''
        if ($cbJava) { $prevJava = ([string]$cbJava.Text).Trim() }

        # 默认不自动识别 PCL：只有点「自动识别（不完善）」按钮（-WithPcl）才去找，找到的追加进列表并勾上
        if ($WithPcl) {
            $foundPcl = @(Find-PclDirs)
            $added = 0
            $runCount = 0
            $maybeCount = 0
            foreach ($p in $foundPcl) {
                if ($p.Running) { $runCount++ }
                $isMaybe = -not [bool]$p.Strict
                if ($isMaybe) { $maybeCount++ }
                $already = $false
                foreach ($t in $script:PclTextToPath.Keys) {
                    if ($script:PclTextToPath[$t] -eq $p.Dir) { $already = $true; break }
                }
                if ($already) { continue }
                $text = Get-PclDirLabel $p.Dir ([bool]$p.Running) $isMaybe
                $script:PclTextToPath[$text] = $p.Dir
                # 严格命中的直接勾上；标了「可能误判」的兜底条目默认不勾，让用户自己确认后勾选
                [void]$lstPcl.Items.Add($text, (-not $isMaybe))
                $added++
            }
            if ($foundPcl.Count -gt 0) {
                if ($added -gt 0) {
                    $extra = ''
                    if ($runCount -gt 0) { $extra = '（其中 ' + $runCount + ' 个正在运行）' }
                    if ($maybeCount -gt 0) {
                        $lblPclState.Text = '✓ 自动识别到 ' + $foundPcl.Count + ' 个 PCL 数据目录' + $extra + '：严格命中的已勾选；' + $maybeCount + ' 个「可能误判」的未勾选，请确认。'
                    } else {
                        $lblPclState.Text = '✓ 自动识别到 ' + $foundPcl.Count + ' 个 PCL 数据目录' + $extra + '，已勾选。'
                    }
                } else {
                    $lblPclState.Text = '✓ 自动识别完成：找到的 PCL 都已经在列表里了。'
                }
                $lblPclState.ForeColor = $C.Ok
            } else {
                $lblPclState.Text = '没有自动识别到 PCL（PCL2 / PCL CE）。请点「选择 PCL 程序…」手动选它的 exe，或先打开一次 PCL 再点「自动识别（不完善）」。'
                $lblPclState.ForeColor = $C.Err
            }
        } elseif ($lstPcl.Items.Count -eq 0) {
            $lblPclState.Text = '还没有选择 PCL：请点「选择 PCL 程序…」选 PCL 的 exe，或点「自动识别（不完善）」让程序帮你找。'
            $lblPclState.ForeColor = $C.Sub
        }

        # 只认列表里**勾上**的 PCL（用来就近找游戏目录、算默认安装位置）；
        # 没勾的（含默认不勾的「可能误判」条目）不参与推断
        $selPclPaths = @()
        foreach ($t in $lstPcl.CheckedItems) {
            if ($script:PclTextToPath.ContainsKey([string]$t)) { $selPclPaths += [string]$script:PclTextToPath[[string]$t] }
        }

        if ($selPclPaths.Count -gt 0) { $gameDirs = @(Find-GameDirs -PclDirs $selPclPaths) }
        else { $gameDirs = @(Find-GameDirs) }
        $javaList = @(Find-JavaCandidates -GameDirs $gameDirs)

        $script:GameTextToPath = @{}
        $lstGame.Items.Clear()
        foreach ($g in $gameDirs) {
            $text = $g + '  （' + (Get-InstCount $g) + ' 个实例' + (Get-GameSuffix $g) + '）'
            $script:GameTextToPath[$text] = $g
            [void]$lstGame.Items.Add($text, $true)
        }
        if ($gameDirs.Count -gt 0) {
            $lblGameState.Text = '✓ 已找到 ' + $gameDirs.Count + ' 个游戏目录，默认都勾上了。'
            $lblGameState.ForeColor = $C.Ok
        } else {
            $lblGameState.Text = '没有自动找到游戏目录，请点右边的「添加 .minecraft…」手动选择。'
            $lblGameState.ForeColor = $C.Err
        }

        $cbJava.Items.Clear()
        foreach ($j in $javaList) { [void]$cbJava.Items.Add($j.Path) }
        if ($javaList.Count -gt 0) {
            $cbJava.Text = $javaList[0].Path
            if ($javaList[0].Major -ge 17) {
                $lblJava.Text = '✓ 已找到 Java ' + $javaList[0].Major + '，可以直接用；也可以下拉换别的版本。'
                $lblJava.ForeColor = $C.Ok
            } else {
                $lblJava.Text = '找到的 Java 是 ' + $javaList[0].Major + '，太旧了（需要 17+）。点「下载 Java 21」装一个，或点「浏览…」手动选。'
                $lblJava.ForeColor = $C.Err
            }
        } else {
            $cbJava.Text = ''
            $lblJava.Text = '没有找到 Java 17 或更高版本。点「下载 Java 21」装一个，或者点「浏览…」手动选 javaw.exe。'
            $lblJava.ForeColor = $C.Err
        }

        # 保留用户已经选好的 Java，不让重算把它换回候选列表第一项（没改过、等于新默认值就什么都不做）
        $autoJava = ''
        if ($javaList.Count -gt 0) { $autoJava = [string]$javaList[0].Path }
        if ($prevJava -and ($prevJava -ne $autoJava) -and (Test-Path -LiteralPath $prevJava)) {
            $hit = @($javaList | Where-Object { $_.Path -eq $prevJava }) | Select-Object -First 1
            if ($hit) {
                $cbJava.Text = $hit.Path
                if ($hit.Major -ge 17) {
                    $lblJava.Text = '✓ 使用已选的 Java ' + $hit.Major + '；也可以下拉换别的版本。'
                    $lblJava.ForeColor = $C.Ok
                } else {
                    $lblJava.Text = '选中的 Java 是 ' + $hit.Major + '，太旧了（需要 17+）。点「下载 Java 21」装一个，或点「浏览…」手动选。'
                    $lblJava.ForeColor = $C.Err
                }
            } else {
                $cbJava.Text = $prevJava
                $lblJava.Text = '✓ 保留已选的 Java：' + $prevJava + '（点下拉可换回自动找到的版本）。'
                $lblJava.ForeColor = $C.Ok
            }
        }

        # 记下这次推断用的「已勾选 PCL」签名；点下一步时只有签名变了才重新推断，避免清掉用户在第 2/3 步改过的选择
        $sigParts = @()
        foreach ($sp in $selPclPaths) { $sigParts += ([string]$sp).TrimEnd('\', '/').ToLowerInvariant() }
        $script:LastPclSig = (($sigParts | Sort-Object) -join '|')

        $newDefault = Get-DefaultDataDir $selPclPaths
        $cur = $tbData.Text.Trim()
        if (-not $cur -or $cur -eq $script:LastDefaultData) { $tbData.Text = $newDefault }
        $script:LastDefaultData = $newDefault
    }

    # ---------- 事件 ----------
    $btnNext.Add_Click({
        $n = $script:WizStep
        if ($n -eq 0) {
            if ($lstPcl.CheckedItems.Count -eq 0) {
                if ($lstPcl.Items.Count -gt 0) {
                    # 列表里已经有（自动识别出来的）条目：让用户去勾，而不是再点一次自动识别（那样不会有新结果）
                    $lblPclState.Text = '✗ 请先勾选列表中已识别的 PCL（标了「可能误判」的确认是 PCL 后再勾选）；都不是就点「选择 PCL 程序…」手动选它的 exe。'
                } else {
                    $lblPclState.Text = '✗ 必须先选择并勾选一个 PCL（PCL2 或 PCL CE）才能继续。请点「选择 PCL 程序…」选它的 exe，或点「自动识别（不完善）」。'
                }
                $lblPclState.ForeColor = $C.Err
                return
            }
            # 通过校验后把之前可能残留的红色错误提示换回正常状态
            $lblPclState.Text = '✓ 已勾选 ' + $lstPcl.CheckedItems.Count + ' 个 PCL。'
            $lblPclState.ForeColor = $C.Ok
            # 只有「已勾选 PCL」的集合跟上次推断时不一样（用户刚勾上/取消勾了某个条目）才重新推断；
            # 否则保留第 2 步改过的游戏目录勾选、第 3 步手动选的 Java 和安装位置
            $sigParts = @()
            foreach ($t in $lstPcl.CheckedItems) {
                if ($script:PclTextToPath.ContainsKey([string]$t)) { $sigParts += ([string]$script:PclTextToPath[[string]$t]).TrimEnd('\', '/').ToLowerInvariant() }
            }
            $sig = (($sigParts | Sort-Object) -join '|')
            if ($sig -ne [string]$script:LastPclSig) { & $detectCore }
            & $goStep 1
        } elseif ($n -eq 1) {
            if ($lstGame.CheckedItems.Count -eq 0) {
                $lblGameState.Text = '✗ 请至少勾选一个游戏目录。找不到就点「添加 .minecraft…」。'
                $lblGameState.ForeColor = $C.Err
                return
            }
            & $goStep 2
        } elseif ($n -eq 2) {
            $java = $cbJava.Text.Trim()
            if (-not $java) {
                $lblJava.Text = '✗ 还没有指定 Java。点「下载 Java 21」装一个，或点「浏览…」选 javaw.exe。'
                $lblJava.ForeColor = $C.Err
                return
            }
            $javaExe = $java -replace '(?i)javaw\.exe$', 'java.exe'
            if (-not (Test-Path -LiteralPath $java) -and -not (Test-Path -LiteralPath $javaExe)) {
                $lblJava.Text = '✗ 找不到这个 Java 文件，请点「浏览…」重新选择 javaw.exe。'
                $lblJava.ForeColor = $C.Err
                return
            }
            $maj = Get-Major $javaExe
            if ($maj -gt 0 -and $maj -lt 17) {
                $lblJava.Text = '✗ 这个 Java 是 ' + $maj + '，太旧了，需要 17 或更高。点「下载 Java 21」。'
                $lblJava.ForeColor = $C.Err
                return
            }
            if (-not $tbData.Text.Trim()) {
                $lblData.Text = '✗ 请填写安装位置，或点「浏览…」选一个文件夹。'
                $lblData.ForeColor = $C.Err
                return
            }
            & $startInstall
        } elseif ($n -eq 3) {
            if ($script:WizInstalled) { $form.Close(); return }
            if ($script:WizInstallFailed) { $script:WizInstallFailed = $false; & $goStep 2; return }
        }
    })

    $btnBack.Add_Click({
        if ($script:WizStep -eq 2) { & $goStep 1 }
        elseif ($script:WizStep -eq 1) { & $goStep 0 }
    })

    $form.Add_FormClosing({
        param($sender, $e)
        if ($script:WizInstalling) { $e.Cancel = $true }
    })

    $btnPclAdd.Add_Click({
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = '选择 PCL 程序或快捷方式（如 Plain Craft Launcher 2.exe）'
        $dlg.Filter = 'PCL 程序或快捷方式 (*.exe;*.lnk)|*.exe;*.lnk|PCL 程序 (*.exe)|*.exe|快捷方式 (*.lnk)|*.lnk|所有文件 (*.*)|*.*'
        if ($dlg.ShowDialog() -ne 'OK') { return }
        $pick = $dlg.FileName
        $linkName = Split-Path -Leaf $pick
        $fromLink = $false
        if ($pick -match '(?i)\.lnk$') {
            $fromLink = $true
            $target = ''
            try {
                $ws = New-Object -ComObject WScript.Shell
                $target = [string]$ws.CreateShortcut($pick).TargetPath
            } catch { $target = '' }
            if (-not $target) {
                $lblPclState.Text = '✗ 读不出这个快捷方式指向的程序，请右键快捷方式 →「打开文件所在的位置」，选里面的 PCL 程序。'
                $lblPclState.ForeColor = $C.Err
                return
            }
            if (-not (Test-Path -LiteralPath $target)) {
                $lblPclState.Text = '✗ 快捷方式指向的程序不存在（可能已被移动或删除）：' + $target
                $lblPclState.ForeColor = $C.Err
                return
            }
            $pick = $target
        }
        $exe = $pick
        if (-not $exe -or -not (Test-Path -LiteralPath $exe)) {
            $lblPclState.Text = '✗ 找不到这个程序，请重新选择 PCL 的 exe 或它的快捷方式。'
            $lblPclState.ForeColor = $C.Err
            return
        }
        # 从 exe 位置反推 PCL 数据目录（同目录、子目录或上一层里的 Setup.ini / config.v1.yml）
        $p = Get-PclDirFromExe $exe
        if (-not $p) {
            # PCL CE 以系统方式安装（或 exe 目录不可写）时，数据目录退到 %USERPROFILE%\PCLCE；仅在它有效时兜底
            $leafExe = Split-Path -Leaf $exe
            if ($leafExe -match '(?i)pcl|plain craft') {
                $c = Join-Path $env:USERPROFILE 'PCLCE'
                if ($c -and (Test-PclDataDir $c)) { $p = $c }
            }
        }
        if (-not $p) {
            $lblPclState.Text = '✗ 在这个程序附近找不到 PCL 数据目录（Setup.ini 或 config.v1.yml）。请确认选的是 PCL 程序本体（如 Plain Craft Launcher 2.exe），或改用「自动识别（不完善）」。'
            $lblPclState.ForeColor = $C.Err
            return
        }
        $kind = Get-PclKind $p
        $dup = $false
        foreach ($t in $script:PclTextToPath.Keys) {
            if ($script:PclTextToPath[$t] -eq $p) { $dup = $true; break }
        }
        if (-not $dup) {
            $text = Get-PclDirLabel $p
            $script:PclTextToPath[$text] = $p
            [void]$lstPcl.Items.Add($text, $true)
        }
        $exeLeaf = Split-Path -Leaf $exe
        $src = $exeLeaf
        if ($fromLink) { $src = '快捷方式「' + $linkName + '」→ ' + $exeLeaf }
        $lblPclState.Text = '✓ 已从 ' + $src + ' 加入：' + $p + '（' + $kind + '，勾选 ' + $lstPcl.CheckedItems.Count + ' 个）'
        $lblPclState.ForeColor = $C.Ok
        $pclPaths = @()
        foreach ($t in $lstPcl.CheckedItems) {
            if ($script:PclTextToPath.ContainsKey([string]$t)) { $pclPaths += $script:PclTextToPath[[string]$t] }
        }
        $newDefault = Get-DefaultDataDir $pclPaths
        $cur = $tbData.Text.Trim()
        if (-not $cur -or $cur -eq $script:LastDefaultData) { $tbData.Text = $newDefault }
        $script:LastDefaultData = $newDefault
        & $detectCore   # 重新按选中的 PCL 就近找游戏目录
    })

    $btnPclDel.Add_Click({
        $i = $lstPcl.SelectedIndex
        if ($i -lt 0) {
            $lblPclState.Text = '先在列表里点一行选中，再点「移除选中」。'
            $lblPclState.ForeColor = $C.Err
            return
        }
        $item = [string]$lstPcl.Items[$i]
        $lstPcl.Items.RemoveAt($i)
        if ($script:PclTextToPath.ContainsKey($item)) { $script:PclTextToPath.Remove($item) }
        if ($lstPcl.CheckedItems.Count -gt 0) {
            $lblPclState.Text = '✓ 已移除一个，还剩 ' + $lstPcl.CheckedItems.Count + ' 个 PCL。'
            $lblPclState.ForeColor = $C.Ok
        } else {
            $lblPclState.Text = '✗ 还没有可用的 PCL，必须选择并勾选 PCL 才能继续。'
            $lblPclState.ForeColor = $C.Err
        }
    })

    $btnPclAuto.Add_Click({ & $detectCore -WithPcl })

    $btnGameAdd.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = '选择 .minecraft 文件夹（里面要有 versions）'
        if ($dlg.ShowDialog() -ne 'OK') { return }
        $p = $dlg.SelectedPath.TrimEnd('\')
        $n = Get-InstCount $p
        if ($n -le 0) {
            $lblGameState.Text = '✗ 这个文件夹里没有 versions 文件夹，可能选错了一层。请选 .minecraft 那一层。'
            $lblGameState.ForeColor = $C.Err
            return
        }
        $dup = $false
        foreach ($t in $script:GameTextToPath.Keys) {
            if ($script:GameTextToPath[$t] -eq $p) { $dup = $true; break }
        }
        if (-not $dup) {
            $text = $p + '  （' + $n + ' 个实例' + (Get-GameSuffix $p) + '）'
            $script:GameTextToPath[$text] = $p
            [void]$lstGame.Items.Add($text, $true)
        }
        $lblGameState.Text = '✓ 已加入：' + $p + '（现在勾选了 ' + $lstGame.CheckedItems.Count + ' 个目录）'
        $lblGameState.ForeColor = $C.Ok
    })

    $btnGameDel.Add_Click({
        $i = $lstGame.SelectedIndex
        if ($i -lt 0) {
            $lblGameState.Text = '先在列表里点一行选中，再点「移除选中」。'
            $lblGameState.ForeColor = $C.Err
            return
        }
        $item = [string]$lstGame.Items[$i]
        $lstGame.Items.RemoveAt($i)
        if ($script:GameTextToPath.ContainsKey($item)) { $script:GameTextToPath.Remove($item) }
        if ($lstGame.CheckedItems.Count -gt 0) {
            $lblGameState.Text = '✓ 已移除一个，还剩 ' + $lstGame.CheckedItems.Count + ' 个被勾选。'
            $lblGameState.ForeColor = $C.Ok
        } else {
            $lblGameState.Text = '✗ 请至少勾选一个游戏目录，点「添加 .minecraft…」可以添加。'
            $lblGameState.ForeColor = $C.Err
        }
    })

    $btnJava.Add_Click({
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = '选择 javaw.exe'
        $dlg.Filter = 'javaw.exe|javaw.exe|java.exe|java.exe|所有程序|*.exe'
        if ($dlg.ShowDialog() -ne 'OK') { return }
        $cbJava.Text = $dlg.FileName
        $maj = Get-Major ($dlg.FileName -replace '(?i)javaw\.exe$', 'java.exe')
        if ($maj -ge 17) {
            $lblJava.Text = '✓ 已手动选择：Java ' + $maj + '，可以用。'
            $lblJava.ForeColor = $C.Ok
        } elseif ($maj -gt 0) {
            $lblJava.Text = '✗ 这个是 Java ' + $maj + '，太旧了（需要 17 或更高）。'
            $lblJava.ForeColor = $C.Err
        } else {
            $lblJava.Text = '选中的路径读不到版本号，请确认选的是 javaw.exe。'
            $lblJava.ForeColor = $C.Err
        }
    })

    $btnJavaDl.Add_Click({
        try {
            Start-Process 'https://adoptium.net/temurin/releases/?version=21&os=windows&arch=x64&package=jdk'
            $lblJava.Text = '已打开下载页。装完（.msi 一路下一步）回来后点「浏览…」选 javaw.exe，或者重新打开安装器。'
            $lblJava.ForeColor = $C.Sub
        } catch {
            $lblJava.Text = '打不开浏览器，请手动访问：https://adoptium.net/temurin/releases/?version=21'
            $lblJava.ForeColor = $C.Err
        }
    })

    $cbJava.Add_SelectedIndexChanged({
        $j = $cbJava.Text.Trim()
        if (-not $j) { return }
        $maj = Get-Major ($j -replace '(?i)javaw\.exe$', 'java.exe')
        if ($maj -ge 17) {
            $lblJava.Text = '✓ 已选择 Java ' + $maj + '，可以用。'
            $lblJava.ForeColor = $C.Ok
        } elseif ($maj -gt 0) {
            $lblJava.Text = '✗ 这个是 Java ' + $maj + '，太旧了（需要 17 或更高）。'
            $lblJava.ForeColor = $C.Err
        } else {
            $lblJava.Text = '这个路径读不到版本号，请确认选的是 javaw.exe。'
            $lblJava.ForeColor = $C.Err
        }
    })

    $btnData.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = '选一个文件夹作为安装位置（程序、统计结果和备份都会装到这里）'
        if ($dlg.ShowDialog() -ne 'OK') { return }
        $tbData.Text = $dlg.SelectedPath
        $lblData.Text = '已改到新位置。原来位置里的历史记录（sessions.json）会自动复制过去，历史不会丢。'
        $lblData.ForeColor = $C.Ok
    })

    $btnOpenDir.Add_Click({
        try { Start-Process 'explorer.exe' -ArgumentList ('"' + $script:WizInstallDir + '"') } catch { }
    })

    $startInstall = {
        $java = $cbJava.Text.Trim()
        $games = @()
        foreach ($t in $lstGame.CheckedItems) {
            if ($script:GameTextToPath.ContainsKey([string]$t)) { $games += $script:GameTextToPath[[string]$t] }
        }
        $pcls = @()
        foreach ($t in $lstPcl.CheckedItems) {
            if ($script:PclTextToPath.ContainsKey([string]$t)) { $pcls += $script:PclTextToPath[[string]$t] }
        }
        $data = $tbData.Text.Trim()

        # 检测目标 PCL 是否正开着：开着时 PCL 会把旧设置写回去，装完会看不到变化
        $runPcl = @(Get-RunningPclFor $pcls)
        if ($runPcl.Count -gt 0) {
            $rn = (@($runPcl | ForEach-Object { $_.Name } | Select-Object -Unique) -join '、')
            $ans = [System.Windows.Forms.MessageBox]::Show(
                ('检测到 PCL 正在运行（' + $rn + '）。' + "`r`n`r`n" +
                 'PCL 开着时会缓存旧设置，安装器改的主页来源可能被它写回去，装完就看不到变化。' + "`r`n`r`n" +
                 '点「是」：现在关闭 PCL 并继续安装（正在下载或没保存的设置可能中断）' + "`r`n" +
                 '点「否」：先不装，我自己退出 PCL（包括右下角托盘）再来'),
                'PCL 正在运行', 'YesNo', 'Warning')
            if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
            $closeErr = Close-RunningPcl $runPcl
            $form.Cursor = [System.Windows.Forms.Cursors]::Default
            if ($closeErr) {
                [void][System.Windows.Forms.MessageBox]::Show($closeErr, '关不掉 PCL', 'OK', 'Warning')
                return
            }
        }

        $script:OptReplace = $cbReplace.Checked
        $script:OptRun = $cbRun.Checked
        $script:OptAutoSwitch = $cbAuto.Checked
        $script:WizInstalled = $false
        $script:WizInstallFailed = $false

        $script:WizInstalling = $true
        & $goStep 3
        $btnBack.Visible = $false
        $btnNext.Enabled = $false
        $btnNext.Text = '正在安装…'
        $btnOpenDir.Visible = $false
        $lblFoot.Text = ''
        $lblInstallTitle.Text = '正在安装…'
        $lblInstallTitle.ForeColor = $C.Text
        $lblInstallSub.Text = '正在把运行文件和统计结果装到电脑上，稍等几秒。'
        $lblInstallSub.ForeColor = $C.Sub
        $logBox.Clear()
        $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $msg = ''
        try {
            $msg = Invoke-Install $java $games $pcls $data
        } catch {
            $msg = '安装失败：出错了：' + $_.Exception.Message
        }
        $form.Cursor = [System.Windows.Forms.Cursors]::Default
        $script:WizInstalling = $false

        $ok = ($msg -notlike '安装失败：*')
        if ($ok) {
            $script:WizInstalled = $true
            if ($data) { $script:WizInstallDir = $data } else { $script:WizInstallDir = Get-DefaultDataDir $pcls }
            if ($msg) { $logBox.AppendText("`r`n" + $msg + "`r`n") }
            $lblInstallTitle.Text = '安装完成！'
            $lblInstallTitle.ForeColor = $C.Ok
            $lblInstallSub.Text = '现在打开 PCL，主页上就能看到统计卡片了。'
            $lblInstallSub.ForeColor = $C.Sub
            $btnOpenDir.Visible = $true
            $btnNext.Enabled = $true
            $btnNext.Text = '完成'
            for ($i = 0; $i -lt 4; $i++) { $stepLabels[$i].ForeColor = $C.Ok }
            $lblFoot.Text = '安装好了，点「完成」关闭窗口。'
            $lblFoot.ForeColor = $C.Ok
        } else {
            $script:WizInstallFailed = $true
            $lblInstallTitle.Text = '安装没有完成'
            $lblInstallTitle.ForeColor = $C.Err
            $lblInstallSub.Text = $msg
            $lblInstallSub.ForeColor = $C.Err
            $btnNext.Enabled = $true
            $btnNext.Text = '返回修改'
            $lblFoot.Text = '看看上面的原因，点「返回修改」可以改选项再装一次。'
            $lblFoot.ForeColor = $C.Err
        }
    }

    if ($script:Smoke) {
        $form.Show()
        [System.Windows.Forms.Application]::DoEvents()
        & $detectCore
        [System.Windows.Forms.Application]::DoEvents()
        Write-Host ('SMOKE 初始 PCL=' + $lstPcl.Items.Count + '/' + $lstPcl.CheckedItems.Count + ' 状态=' + $lblPclState.Text)
        & $detectCore -WithPcl
        [System.Windows.Forms.Application]::DoEvents()
        Write-Host ('SMOKE 自动识别后 PCL=' + $lstPcl.Items.Count + '/' + $lstPcl.CheckedItems.Count + ' [' + (($lstPcl.CheckedItems | ForEach-Object { $_ }) -join ' | ') + '] 状态=' + $lblPclState.Text)
        if ($lstPcl.CheckedItems.Count -gt 0) {
            $btnNext.PerformClick()
            [System.Windows.Forms.Application]::DoEvents()
            Write-Host ('SMOKE 步骤=' + $script:WizStep + ' 游戏=' + $lstGame.Items.Count + '/' + $lstGame.CheckedItems.Count + ' 状态=' + $lblGameState.Text)
            if ($lstGame.CheckedItems.Count -gt 0) {
                $btnNext.PerformClick()
                [System.Windows.Forms.Application]::DoEvents()
                Write-Host ('SMOKE 步骤=' + $script:WizStep + ' Java=[' + $cbJava.Text + '] 提示=' + $lblJava.Text)
                Write-Host ('SMOKE 安装位置=[' + $tbData.Text + '] 提示=' + $lblData.Text + ' 选项=' + $cbReplace.Checked + '/' + $cbRun.Checked + '/' + $cbAuto.Checked)
                $btnBack.PerformClick()
                [System.Windows.Forms.Application]::DoEvents()
                Write-Host ('SMOKE 上一步后步骤=' + $script:WizStep)
            }
        }
        Write-Host ('SMOKE 界面=' + $form.ClientSize.Width + 'x' + $form.ClientSize.Height + '；工作区高=' + [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height)
        $form.Close()
        return
    }

    $form.Add_Shown({ & $detectCore })
    [void]$form.ShowDialog()
}

# ---------------- 入口 ----------------

if ($Check) {
    Show-Check
    exit 0
}

if ($Apply) {
    $script:OptReplace = [bool]$ReplaceHome
    $script:OptRun = [bool]$RunOnce
    $script:OptAutoSwitch = [bool]$AutoSwitchHome

    $j = $JavaPath
    # -GameDir / -PclDir 都支持用分号写多个，也支持数组
    $games = @()
    foreach ($g in @($GameDir)) {
        foreach ($x in ([string]$g -split ';')) {
            if ($x.Trim()) { $games += $x.Trim().TrimEnd('\') }
        }
    }
    $pcls = @()
    foreach ($p in @($PclDir)) {
        foreach ($x in ([string]$p -split ';')) {
            if ($x.Trim()) { $pcls += $x.Trim().TrimEnd('\') }
        }
    }

    if (-not $j -or $games.Count -eq 0) {
        $pclDirs = @(Find-PclDirs)
        $gameDirs = @(Find-GameDirs -PclDirs @($pclDirs | ForEach-Object { $_.Dir }))
        $javaList = @(Find-JavaCandidates -GameDirs $gameDirs)
        if (-not $j -and $javaList.Count -gt 0) { $j = $javaList[0].Path }
        if ($games.Count -eq 0) { $games = @($gameDirs) }
        if (@($PclDir).Count -eq 0 -and $pcls.Count -eq 0) {
            $pcls = @($pclDirs | ForEach-Object { $_.Dir })
        }
    }

    if ($pcls.Count -eq 0) {
        Write-Host '没有找到 PCL 目录：本工具必须配合 PCL2 使用。请用图形界面安装，或用 -PclDir 指定 PCL 文件夹。'
        exit 1
    }

    $runPcl = @(Get-RunningPclFor $pcls)
    if ($runPcl.Count -gt 0) {
        $rn = (@($runPcl | ForEach-Object { $_.Name } | Select-Object -Unique) -join '、')
        Write-Host ('检测到 PCL 正在运行（' + $rn + '），正在关闭…')
        $closeErr = Close-RunningPcl $runPcl
        if ($closeErr) {
            Write-Host ('安装失败：' + $closeErr)
            exit 1
        }
    }

    $msg = Invoke-Install $j $games $pcls $DataDir
    Write-Host $msg
    if ($msg -like '安装失败：*') { exit 1 }
    exit 0
}

Show-Ui
