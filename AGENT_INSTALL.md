# 给 AI 助手的安装说明（AGENT_INSTALL.md）

> 读者：被用户叫来帮忙安装「PCL2 时间统计主页」的 AI 助手。
> 原则：**由 Agent 自己动手配置，不运行安装器（`Install.ps1` / `安装.vbs`）。**
> 最后更新：2027-01-02。面向人的说明看 `README.md`、`使用说明.txt`。

## 0. 速查（TL;DR）

1. 确认 Java ≥ 17、找到 PCL 数据目录（含 `Setup.ini` 或 `config.v1.yml`）、找到游戏目录（含 `versions`）。
2. **让用户退出 PCL**（含托盘），确认进程不在。
3. 建数据目录（默认 `<PCL 目录的上一层>\MCPlaytimeTracker\data`），把 `refresh.jar`、`refresh.vbs`、`PCL主页.tpl.xaml`、`panel.tpl.html` **四个文件全部**复制进去。
4. 备份 PCL 目录里原有的 `Custom.xaml` / `Custom.axaml`（和 `Setup.ini` / `config.v1.yml`）到 `数据目录\备份\`。
5. 在数据目录写 `config.ini`（`java=`、`game=`、`pcl=`、`replaceHome=1`）。
6. 在数据目录用 `java.exe -Dfile.encoding=UTF-8 -jar refresh.jar` 跑一次，退出码要 0。
7. 确认每个 PCL 目录的 `Custom.xaml`（和已有的 `Custom.axaml`）都含统计卡片；把 `Setup.ini` / `config.v1.yml` 的 `UiCustomType` 改成 `1`。
8. 回读校验，告诉用户重新打开 PCL 即可。

## 1. 原理（先看懂再动手）

```
<PCL 数据目录>\（通常是 exe 同级的 PCL\ 文件夹，里面放 Setup.ini / config.v1.yml 和 Custom.xaml）
  Setup.ini  或 config.v1.yml     ← PCL 设置（UiCustomType 决定主页来源）
  Custom.xaml                     ← PCL 读的自定义主页（PCL CE 若存在 Custom.axaml 则优先读它）
数据目录\（默认 <PCL 数据目录的上一层>\MCPlaytimeTracker\data）
  refresh.jar / refresh.vbs / PCL主页.tpl.xaml / panel.tpl.html   ← 从发布包复制（四个都要）
  config.ini                      ← 你的配置
  PCL主页.xaml / panel.html / sessions.json                        ← Refresh 生成
  备份\                           ← 你放的原文件备份
```

- `refresh.jar` 以 jar 所在目录为程序目录（该目录里有 `panel.tpl.html` 时；否则退回当前工作目录）。把运行文件放进数据目录后从那里跑，它就读 `数据目录\config.ini`。
- `config.ini` 里给了 `pcl=` 且 `replaceHome` 不是 `0` 时，Refresh 会把生成的统计主页**直接写进每个 PCL 目录的 `Custom.xaml`**（目录里已有 `Custom.axaml` 则也写一份），同时留一份 `PCL主页.xaml` 在数据目录。
- **多个 PCL 时内容可能各不相同**：Refresh 按每个 PCL 自己的 `LaunchFolderSelect`（当前游戏目录）分别渲染「最近启动」的可点击性，所以各 PCL 的 `Custom.xaml` 不一定相同；数据目录的 `PCL主页.xaml` 用的是**第一个 PCL** 的版本，不能拿来和每个 PCL 比哈希。
- PCL 要看到新主页，**必须**把主页来源设为「读取本地文件」：`Setup.ini` 里 `UiCustomType:1`，`config.v1.yml` 里 `UiCustomType: 1`。
- PCL 运行时会把内存里的旧设置写回 `Setup.ini` / `config.v1.yml`，**所以改这些文件前 PCL 必须完全退出**。

## 2. 先确认环境（只读探测）

在 PowerShell 里逐个确认，不要猜：

```powershell
# Java：需要 17 或更高，javaw.exe / java.exe 都可；记下 bin 目录
& "<候选 javaw.exe 或 java.exe>" -version

# PCL 数据目录：这个目录里必须有 Setup.ini（PCL2）和/或 config.v1.yml（PCL CE）
Test-Path "<PCL数据目录>\Setup.ini"
Test-Path "<PCL数据目录>\config.v1.yml"

# 游戏目录：必须有 versions 文件夹（.minecraft 那一层，或网易版目录）
Test-Path "<游戏目录>\versions"
```

### 找 PCL 数据目录

**数据目录不是 PCL 的 exe 所在目录**。按这个顺序找（和安装器 `Get-PclDirFromExe` 一致）：

1. **exe 所在目录**本身（含 `Setup.ini` 或 `config.v1.yml`）；
2. exe 所在目录的**一级子目录**（通常是 `PCL\`）；
3. exe 所在目录的**上一级目录**；
4. PCL CE 再兜底：`%USERPROFILE%\PCLCE`（系统安装或 exe 目录不可写时 CE 会退到这里）。

- PCL2 的常见布局：`Plain Craft Launcher 2.exe`、`PCL\` 文件夹、`.minecraft\` 文件夹**都在同一层**（例如 `D:\yx\mc\Plain Craft Launcher 2.exe`、`D:\yx\mc\PCL\`、`D:\yx\mc\.minecraft\`）。数据目录是 exe 同级的 `PCL\`（里面有 `Setup.ini`），**不是** exe 所在目录本身，也**不是** `.minecraft\`；`.minecraft\` 是游戏目录（含 `versions`）。
- PCL CE：数据目录通常是 exe 所在目录下的 `PCL\`（里面有 `config.v1.yml`）；系统安装或 exe 目录不可写时才在 `%USERPROFILE%\PCLCE`。
- **不要把 `%APPDATA%\PCLCE`、`%LOCALAPPDATA%\PCLCE` 当作数据目录候选**：CE 里这两个是共享数据/缓存目录，不放 `config.v1.yml` 和主页文件。
- 用户给的是 exe 或 `.lnk` 快捷方式时：`.lnk` 用 PowerShell 取目标 exe：`(New-Object -ComObject WScript.Shell).CreateShortcut('<lnk 的完整路径>').TargetPath`（VBScript 风格的 `WScript.Shell.CreateShortcut(...)` 在 PowerShell 里不能直接跑），拿到 exe 后再按上面 1→2→3 找。
- 判断标准只有一个：该目录里**有 `Setup.ini` 或 `config.v1.yml`**。找不到就凭这四条问用户，不要乱猜。
- 少见布局提醒：exe 直接放在 `PCL\` 文件夹**里面**这种结构不符合「exe 与 `PCL\` 同级」的严格规则，安装器的自动识别会把它落到兜底规则并标「可能误判」；但手动选 exe 不受影响（上面 1→2→3 的第 1 条就能命中）。

### 找游戏目录

游戏目录可能有多个（含网易版：`<盘>:\netease_minecraft_neoforge`、`<盘>:\MCLDownload\Game\.minecraft`），问清或检查，全都写进 `config.ini`。每个都必须含 `versions` 文件夹。

### 找 Java（**不要扫盘**）

按下面顺序收集候选；**必须是 17 或更高的 Java**——命中 17+ 才停，低于 17 的先记下来、继续往下找，全部找完都没有 17+ 才报错并询问用户（安装器 `Find-JavaCandidates` 也是收集全部候选后按主版本号从高到低取最高的，不要拿第一个候选凑数）：

1. `$env:JAVA_HOME\bin\javaw.exe`；
2. `Get-Command java, javaw -ErrorAction SilentlyContinue`（或 `where.exe java` / `where.exe javaw`——**不要写 `where java`**，PowerShell 里 `where` 是 `Where-Object` 的别名，会报错）；
3. **PCL / PCL CE 自己记录的 Java**：`%APPDATA%\PCL\config.json`、`%APPDATA%\PCLCE\config.v1.json` 里搜 `"...javaw.exe"` 路径和 `"Folder"` 字段（用户用启动器下载的 Java 基本都在这儿）；
4. **游戏目录自带的 runtime**：`<游戏目录>\runtime\**\javaw.exe`（官方启动器 / PCL 下载的 Java 常在这里，限定在 `runtime` 目录内搜索，属于允许的有限查找）；
5. 常见安装位置，只钻进名字沾边的目录（`java|jdk|jre|microsoft|adoptium|temurin|zulu|corretto|semeru|graal|bellsoft|liberica`），最多 1–2 层：`%ProgramFiles%`、`%ProgramFiles(x86)%`、`%LOCALAPPDATA%\Programs`、`%USERPROFILE%\.jdks`；
6. 注册表 `HKLM:\SOFTWARE\JavaSoft\*`、`HKLM:\SOFTWARE\Eclipse Adoptium\*`、`HKLM:\SOFTWARE\Microsoft\JDK*` 等；
7. 都没有就问用户 Java 装在哪。

- **禁止全盘 / 按盘符递归搜索 `java.exe` / `javaw.exe`**（如 `Get-ChildItem C:\ -Recurse -Filter java.exe` 或遍历所有盘符）——又慢又可能撞无权限目录。只允许上面这些明确位置，以及 `<游戏目录>\runtime` 这种范围明确的目录。
- `javaw.exe` 可用（执行 Refresh 时用同目录的 `java.exe` 方便抓输出）。版本必须是 17 或更高（用 `-version` 确认）。

## 3. 准备数据目录

默认数据目录：`<第一个 PCL 数据目录的上一层>\MCPlaytimeTracker\data`（用户有指定就按用户的）。

把发布包（或仓库）里的这 **4 个文件全部**复制进去：

```
refresh.jar   refresh.vbs   PCL主页.tpl.xaml   panel.tpl.html
```

- 仓库里在根目录；发布包里在 `setup/` 子目录。
- 若用户以前装过：旧数据目录里的 `sessions.json` 复制到新数据目录（保住历史记录）。
- `refresh.vbs` **不是可选项**：主页上的【更新统计】按钮写死了 `wscript.exe|"<数据目录>\refresh.vbs"`，只复制 jar 和模板的话按钮会点了没反应。四个文件缺一不可。

## 4. 备份原文件（动 PCL 目录之前必须做）

在 `数据目录\备份\` 下保存（时间取 `yyyyMMdd_HHmmss`；`<标签>` 见下）：

| 原文件（在 PCL 目录里） | 备份成（`数据目录\备份\` 里） |
| --- | --- |
| `Custom.xaml`（存在才备） | `Custom_<PCL目录名>_<标签>_<时间>.xaml` |
| `Custom.axaml`（存在才备） | `CustomAxaml_<PCL目录名>_<标签>_<时间>.axaml` |
| `Setup.ini`（存在才备） | `Setup_<PCL目录名>_<标签>_<时间>.ini` |
| `config.v1.yml`（存在才备） | `Config_<PCL目录名>_<标签>_<时间>.yml` |

- `<PCL目录名>`：PCL 数据目录的叶子名（如 `PCL`）。
- `<标签>`：PCL 数据目录**完整路径**（统一 `/` 为 `\`、去掉末尾 `\`、转小写）的 UTF-8 字节做 SHA1，取前 6 位十六进制。用途是区分同名目录——`D:\mc\PCL` 和 `E:\mc\PCL` 叶子名都是 `PCL`，没有标签时第二个目录会误以为已经有备份而跳过，回滚也会恢复成另一个目录的文件。PowerShell 里算：
  ```powershell
  $sha = [System.Security.Cryptography.SHA1]::Create()
  $p = ((Resolve-Path -LiteralPath $pcl).Path).TrimEnd('\').ToLowerInvariant()
  $tag = ((($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($p)) | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0,6))
  ```
- 有多个 PCL 目录就各备各的。备份失败要停下来报错，不要继续覆盖。

**重装 / 重跑时不要重复备份同一类文件**：`数据目录\备份\` 里只要已经有该 PCL 的同前缀备份（例如已有 `Custom_<目录名>_<标签>_*.xaml`），就跳过，保住**第一次**装之前保存的原文件——装过一次之后 PCL 里的 `Custom.xaml` / `Setup.ini` 已经是生成的主页、`UiCustomType:1`，再备份只会把「改造后的版本」存进去，回滚就恢复错东西了。

## 5. 写 `数据目录\config.ini`

UTF-8（带不带 BOM 都行：Refresh 会剥 BOM，`refresh.vbs` 用 ADODB 也认 BOM），推荐 CRLF；同一键写多行表示多个目录。示例：

```ini
# PCL2 时间统计主页 · 配置
java=C:\Program Files\Microsoft\jdk-25.0.2.10-hotspot\bin\javaw.exe
game=D:\yx\mc\.minecraft
pcl=D:\yx\mc\PCL
replaceHome=1
```

- `java=`：`refresh.vbs` 用；`java.exe` / `javaw.exe` 完整路径均可（Agent 直接跑 java 时用 `java.exe`）。
- `game=`：每个游戏根目录一行（可多行）。
- `pcl=`：每个 PCL 数据目录一行（可多行）。
- `replaceHome=1`：允许 Refresh 把主页写进 PCL 目录。写 `0` 它就只生成面板、不碰 PCL 主页（本流程要写主页，所以写 `1`）。
- 不需要写 `data=`：`refresh.jar` 在数据目录里，产物默认就写这里；写了反而要保证路径对。
- `installedAt=`、`installer=` 是安装器留下的信息，手动配置可以不写。

## 6. 跑 Refresh

确认 PCL 已退出（进程里没有 `Plain Craft Launcher*.exe` / `PCL*.exe`），然后：

```powershell
Set-Location "<数据目录>"
& "<Java bin>\java.exe" -Dfile.encoding=UTF-8 -jar "<数据目录>\refresh.jar"
"ExitCode=$LASTEXITCODE"
```

- 必须用 `java.exe`（`javaw.exe` 没控制台看不到输出）；`ExitCode` 必须是 0。
- 想临时覆盖配置可加 `--mc "<游戏目录>"`、`--pcl "<PCL目录>"`（均可重复）；平时靠 `config.ini` 即可。
- 输出里如果出现 `✗` 或退出码非 0，看输出末尾原因，别当成成功。
- 跑完后数据目录应出现：`PCL主页.xaml`、`panel.html`、`sessions.json`。

## 7. 校验产物与写入

```powershell
# 1) 生成的主页里有统计卡片
Select-String -Path "<数据目录>\PCL主页.xaml" -Pattern '统计卡片 开始','Title="总游戏时长"' -Encoding UTF8

# 2) 每个 PCL 目录的 Custom.xaml / Custom.axaml 都要有统计卡片（逐目录查）
Select-String -Path "<PCL目录A>\Custom.xaml","<PCL目录B>\Custom.xaml" -Pattern '统计卡片 开始','Title="总游戏时长"' -Encoding UTF8
# PCL CE 目录里已有 Custom.axaml 的，也查它：
Select-String -Path "<PCL目录>\Custom.axaml" -Pattern '统计卡片 开始','Title="总游戏时长"' -Encoding UTF8

# 3) 面板已生成
Test-Path "<数据目录>\panel.html"
```

**哈希比对只在单 PCL 时有效**：只有一个 PCL 目录时，`Custom.xaml`（以及已有的 `Custom.axaml`）应与 `<数据目录>\PCL主页.xaml` 逐字节相同，可以比 `Get-FileHash`。**多个 PCL 时不要比哈希**：每个 PCL 的 `Custom.xaml` 是按它自己的 `LaunchFolderSelect` 分别渲染的，内容彼此可能不同、也未必等于 `PCL主页.xaml`（那是第一个 PCL 的版本），哈希不同不是失败；以「文件里有统计卡片标记」和「修改时间在本次 Refresh 之后」为准。

如果某个 PCL 的 `Custom.xaml` / `Custom.axaml` 里没有统计卡片标记：说明 `config.ini` 的 `pcl=` 少写了这个目录、`replaceHome=1` 没生效，或写入失败（看 Refresh 输出里的 `✗`）。修正配置再跑一次；不要自己拿旧文件凑数，也不要在多 PCL 哈希不一致上反复重试。

## 8. 切「主页来源」到读取本地文件

对每个 PCL 数据目录分别处理（有哪个文件改哪个；两个都在就都改）：

- **PCL2：`Setup.ini`** → 目标行 `<原缩进>UiCustomType:1`（冒号后无空格）。
- **PCL CE：`config.v1.yml`** → 目标行 `<原缩进>UiCustomType: 1`（冒号后一个空格）。
- 没有该行就在文件末尾追加（先补好末尾换行，别粘到上一行）。

**不要用 `Set-Content -Encoding UTF8` 或整文件重写**：PowerShell 5.1 会擅自加 BOM、可能改换行，末尾没换行时追加还会粘行。用下面这段按字节读写、只替换 `UiCustomType` 行、保留原缩进/编码/BOM/换行符的函数（逻辑与安装器 `Set-PclLocalHomepage` 一致；先做好第 4 节的备份）：

```powershell
function Set-UiCustomType([string]$file, [string]$newLine) {
    $path = (Resolve-Path -LiteralPath $file).Path
    $bytes = [System.IO.File]::ReadAllBytes($path)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $off = 0
    if ($hasBom) { $off = 3 }
    $text = [System.Text.Encoding]::UTF8.GetString($bytes, $off, $bytes.Length - $off)
    $nl = "`n"
    if ($text.Contains("`r`n")) { $nl = "`r`n" }
    $text = $text -replace "[\r\n]+$", ''
    $lines = @($text -split "`r?`n")
    $found = $false
    $changed = $false
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($ln in $lines) {
        if ($ln -match '^(\s*)UiCustomType\s*:') {
            $found = $true
            $target = $Matches[1] + $newLine
            if ($ln -ne $target) { $changed = $true }
            $out.Add($target)
        } else {
            $out.Add($ln)
        }
    }
    if (-not $found) { $out.Add($newLine); $changed = $true }
    if (-not $changed) { return 'UNCHANGED' }
    $enc = New-Object System.Text.UTF8Encoding($hasBom)
    [System.IO.File]::WriteAllText($path, (($out.ToArray()) -join $nl) + $nl, $enc)
    return 'CHANGED'
}

# PCL2：Set-UiCustomType '<PCL数据目录>\Setup.ini' 'UiCustomType:1'
# PCL CE：Set-UiCustomType '<PCL数据目录>\config.v1.yml' 'UiCustomType: 1'
```

写不进去（只读/被占用）或返回值不是 `UNCHANGED`/`CHANGED` 就报错。写完立刻回读确认：

```powershell
Select-String -Path "<PCL数据目录>\Setup.ini" -Pattern '^\s*UiCustomType\s*:\s*1\s*$'
Select-String -Path "<PCL数据目录>\config.v1.yml" -Pattern '^\s*UiCustomType\s*:\s*1\s*$'
```

回读不到 `1` 就是没成功（只读 / 被占用 / 被 PCL 覆盖），要排查后重来。**这一步同样要求 PCL 已关闭。**

## 9. 收尾与回话

- 告诉用户：重新打开 PCL 就能在主页看到统计卡片；主页左上卡片上的按钮（更新统计 / 刷新主页 / 完整面板）可日常使用（能点【更新统计】的前提是数据目录里有 `refresh.vbs`，见第 3 节）；`数据目录\panel.html` 也能直接双击看面板。
- 如果用户正在玩 PCL、不肯关：先别改任何 PCL 目录里的文件，说明必须退出后才能安装。

## 10. 回滚

- 恢复主页：把 `数据目录\备份\Custom_<PCL目录名>_<标签>_*.xaml`（`<标签>` 按第 4 节由该 PCL 数据目录完整路径算出；没有标签段的老备份 `Custom_<目录名>_*.xaml` 也可作兜底）**时间最早的一份**（文件名时间戳最小，即首次安装前的原件）复制回 `<PCL数据目录>\Custom.xaml`（CE 的看 `CustomAxaml_*.axaml` 复制回 `Custom.axaml`）。
- 恢复设置：把 `备份\Setup_<PCL目录名>_<标签>_*.ini` **时间最早的一份**复制回 `Setup.ini`（`Config_*.yml` 复制回 `config.v1.yml`）。
- 彻底卸载：恢复上面两项后删掉数据目录（默认 `MCPlaytimeTracker\data`）即可，不写注册表。

## 11. 常见问题

| 现象 | 原因与处理 |
| --- | --- |
| Refresh 退出码 1 / 输出有 `✗` | 看输出末尾：路径写错、目录无权限、Java 版本过低、找不到游戏目录都可能导致；修正后重跑 |
| 输出「没找到 PCL 的主页文件，本次只生成面板，不动主页」 | `config.ini` 的 `pcl=` 没写/写错，或 `replaceHome=0` |
| 跑完 PCL 主页没变 | ① 没把 `UiCustomType` 改成 `1`；② 改完没重启 PCL；③ PCL CE 目录里有 `Custom.axaml`，它只读那个——两个都要是新内容；④ PCL 当时开着，旧设置写回来把 `UiCustomType` 冲掉了 |
| 多个 PCL 的 `Custom.xaml` 哈希互不相同 | 正常：各 PCL 按自己的 `LaunchFolderSelect` 分别渲染；只要每个文件里有统计卡片标记即可，别反复重跑 |
| 改完 Setup.ini 又被改回旧值 | PCL 还在运行，退出（含托盘）后重做第 8 步；改完立刻回读确认 |
| 找不到 PCL 数据目录 | 按第 2 节顺序试：exe 所在目录 → 一级子目录（通常是 `PCL\`）→ 上一级；CE 再看 `%USERPROFILE%\PCLCE`；目录里必须有 `Setup.ini` 或 `config.v1.yml`；问用户或让用户选，别猜 |
| 找不到游戏目录 / 统计为 0 | 游戏目录必须是含 `versions` 的 `.minecraft` 那一层；多个目录写多行 `game=` |
| 主页【更新统计】点了没反应 | 数据目录里缺 `refresh.vbs`（四个运行文件都要复制），或 `config.ini` 里 `java=` 无效 |
| 用户不想改 PCL 设置（只要面板） | `config.ini` 写 `replaceHome=0`，并跳过第 8 步；只生成 `panel.html` 和数据目录的 `PCL主页.xaml`，不碰 PCL 目录 |
| 以后的重装 / 重跑 | 重复第 3–8 步即可（幂等）：Refresh 会重新生成主页并覆盖；同类备份已存在就跳过，别覆盖最早的原件 |
| 找到的 Java 低于 17 | 别停在第一个候选：低于 17 的记下来继续按第 2 节顺序找 17+（PCL/CE 配置、游戏 `runtime`、常见目录、注册表），都没有再让用户装 Java |

## 12. 安全约定

- 只在被授权的目录里新建/修改文件：数据目录、PCL 数据目录里的 `Custom.xaml` / `Custom.axaml` / `Setup.ini` / `config.v1.yml`。**不要**改 `versions`、存档、PCL 的 exe 或其他设置。
- 编辑 `Setup.ini` / `config.v1.yml` 前一定先备份，只改 `UiCustomType` 一行（用第 8 节的函数，别用 `Set-Content` 整文件重写）。
- 不要重新编译或替换 `refresh.jar`；不要用 `Install.ps1` / `安装.vbs` 代劳（本流程不需要安装器）。
- 不要安装/下载任何东西（除非用户明确要求装 Java 17+）；全过程离线。
- **不要扫盘**：找 Java / 游戏目录 / PCL 时不准做整盘或按盘符递归枚举（`Get-ChildItem <盘>:\ -Recurse` 之类）；只查明确路径、注册表、`Get-Command` / `where.exe`、范围明确的子目录（如 `<游戏目录>\runtime`、常见 Java 安装根目录的 1–2 层），或者问用户。
- 不确定路径就问用户或让用户选，不要猜一个写进去。
