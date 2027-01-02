# 给 AI 助手的安装说明（AGENT_INSTALL.md）

> 读者：被用户叫来帮忙安装「PCL2 时间统计主页」的 AI 助手。
> 原则：**由 Agent 自己动手配置，不运行安装器（`Install.ps1` / `安装.vbs`）。**
> 最后更新：2027-01-02。面向人的说明看 `README.md`、`使用说明.txt`。

## 0. 速查（TL;DR）

1. 确认 Java ≥ 17、找到 PCL 数据目录（含 `Setup.ini` 或 `config.v1.yml`）、找到游戏目录（含 `versions`）。
2. **让用户退出 PCL**（含托盘），确认进程不在。
3. 建数据目录（默认 `<PCL 目录的上一层>\MCPlaytimeTracker\data`），把 `refresh.jar`、`refresh.vbs`、`PCL主页.tpl.xaml`、`panel.tpl.html` 复制进去。
4. 备份 PCL 目录里原有的 `Custom.xaml` / `Custom.axaml`（和 `Setup.ini` / `config.v1.yml`）到 `数据目录\备份\`。
5. 在数据目录写 `config.ini`（`java=`、`game=`、`pcl=`、`replaceHome=1`）。
6. 在数据目录用 `java.exe -Dfile.encoding=UTF-8 -jar refresh.jar` 跑一次，退出码要 0。
7. 确认 `Custom.xaml`（和已有的 `Custom.axaml`）就是新生成的 `PCL主页.xaml`；把 `Setup.ini` / `config.v1.yml` 的 `UiCustomType` 改成 `1`。
8. 回读校验，告诉用户重新打开 PCL 即可。

## 1. 原理（先看懂再动手）

```
PCL 目录\
  Setup.ini  或 config.v1.yml     ← PCL 设置（UiCustomType 决定主页来源）
  Custom.xaml                     ← PCL 读的自定义主页（PCL CE 若存在 Custom.axaml 则优先读它）
数据目录\（默认 <PCL 上一级>\MCPlaytimeTracker\data）
  refresh.jar / refresh.vbs / PCL主页.tpl.xaml / panel.tpl.html   ← 从发布包复制
  config.ini                      ← 你的配置
  PCL主页.xaml / panel.html / sessions.json                        ← Refresh 生成
  备份\                           ← 你放的原文件备份
```

- `refresh.jar` 以 jar 所在目录为程序目录（该目录里有 `panel.tpl.html` 时；否则退回当前工作目录）。把运行文件放进数据目录后从那里跑，它就读 `数据目录\config.ini`。
- `config.ini` 里给了 `pcl=` 且 `replaceHome` 不是 `0` 时，Refresh 会把生成的统计主页**直接写进每个 PCL 目录的 `Custom.xaml`**（目录里已有 `Custom.axaml` 则也写一份），同时留一份 `PCL主页.xaml` 在数据目录。
- PCL 要看到新主页，**必须**把主页来源设为「读取本地文件」：`Setup.ini` 里 `UiCustomType:1`，`config.v1.yml` 里 `UiCustomType: 1`。
- PCL 运行时会把内存里的旧设置写回 `Setup.ini` / `config.v1.yml`，**所以改这些文件前 PCL 必须完全退出**。

## 2. 先确认环境（只读探测）

在 PowerShell 里逐个确认，不要猜：

```powershell
# Java：需要 17 或更高，javaw.exe / java.exe 都可；记下 bin 目录
& "<候选 javaw.exe 或 java.exe>" -version

# PCL 数据目录：这个目录里必须有 Setup.ini（PCL2）和/或 config.v1.yml（PCL CE）
Test-Path "<PCL目录>\Setup.ini"
Test-Path "<PCL目录>\config.v1.yml"

# 游戏目录：必须有 versions 文件夹（.minecraft 那一层，或网易版目录）
Test-Path "<游戏目录>\versions"
```

- PCL 数据目录通常就是 PCL 的 exe 所在目录；PCL CE 也可能在 `%APPDATA%\PCLCE`、`%LOCALAPPDATA%\PCLCE`、`%USERPROFILE%\PCLCE`。用户给的是 exe / `.lnk` 快捷方式时，用 `WScript.Shell.CreateShortcut(...).TargetPath` 解析目标，再从 exe 所在目录找。
- 游戏目录可能有多个（含网易版：`<盘>:\netease_minecraft_neoforge`、`<盘>:\MCLDownload\Game\.minecraft`），问清或检查，全都写进 `config.ini`。
- 找 Java 的正确方式（**不要扫盘**）：先 `where java` / `where javaw`；再查注册表 `HKLM:\SOFTWARE\JavaSoft\*`、`HKLM:\SOFTWARE\Eclipse Adoptium\*`、`HKLM:\SOFTWARE\Microsoft\JDK*` 等；再看常见安装根目录的固定子目录（如 `C:\Program Files\Java\*`、`C:\Program Files\Microsoft\jdk-*`、`C:\Program Files\Eclipse Adoptium\*`、`C:\Program Files\Zulu\*`）；都没有就问用户 Java 装在哪。
- **禁止全盘/按盘符递归搜索 `java.exe` / `javaw.exe`**（如 `Get-ChildItem C:\ -Recurse -Filter java.exe` 或遍历所有盘符）——又慢又可能触发无权限目录，属于无效做法；只在上面这些明确位置或用户指定的目录里找。
- `javaw.exe` 可用（执行 Refresh 时用同目录的 `java.exe` 方便抓输出）。版本必须是 17 或更高（用 `-version` 确认）。

## 3. 准备数据目录

默认数据目录：`<第一个 PCL 目录的上一层>\MCPlaytimeTracker\data`（用户有指定就按用户的）。

把发布包（或仓库）里的这 4 个文件复制进去：

```
refresh.jar   refresh.vbs   PCL主页.tpl.xaml   panel.tpl.html
```

- 仓库里在根目录；发布包里在 `setup/` 子目录。
- 若用户以前装过：旧数据目录里的 `sessions.json` 复制到新数据目录（保住历史记录）。
- `refresh.vbs` 是可选项，给用户在别处双击刷新用；核心只需要 `refresh.jar` + 两个模板。

## 4. 备份原文件（动 PCL 目录之前必须做）

在 `数据目录\备份\` 下保存（时间取 `yyyyMMdd_HHmmss`；内容相同的已有备份可跳过）：

| 原文件（在 PCL 目录里） | 备份成（`数据目录\备份\` 里） |
| --- | --- |
| `Custom.xaml`（存在才备） | `Custom_<PCL目录名>_<时间>.xaml` |
| `Custom.axaml`（存在才备） | `CustomAxaml_<PCL目录名>_<时间>.axaml` |
| `Setup.ini`（存在才备） | `Setup_<PCL目录名>_<时间>.ini` |
| `config.v1.yml`（存在才备） | `Config_<PCL目录名>_<时间>.yml` |

有多个 PCL 目录就各备各的（文件名里的 `<PCL目录名>` 取目录叶子名）。备份失败要停下来报错，不要继续覆盖。

## 5. 写 `数据目录\config.ini`

UTF-8（无 BOM），CRLF；同一键写多行表示多个目录。示例：

```ini
# PCL2 时间统计主页 · 配置
java=C:\Program Files\Microsoft\jdk-25.0.2.10-hotspot\bin\javaw.exe
game=D:\yx\mc\.minecraft
pcl=D:\yx\mc\PCL
replaceHome=1
```

- `java=`：Refresh 的 `refresh.vbs` 用；`java.exe` / `javaw.exe` 完整路径均可（Agent 直接跑 java 时用 `java.exe`）。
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

# 2) PCL 目录的 Custom.xaml 与 PCL主页.xaml 内容一致
#    （比较文件哈希；PCL CE 目录里已有 Custom.axaml 的，也要与 PCL主页.xaml 一致）
(Get-FileHash "<数据目录>\PCL主页.xaml").Hash
(Get-FileHash "<PCL目录>\Custom.xaml").Hash
(Get-FileHash "<PCL目录>\Custom.axaml" -ErrorAction SilentlyContinue).Hash

# 3) 面板已生成
Test-Path "<数据目录>\panel.html"
```

如果 `Custom.xaml` 没被 Refresh 写进去（哈希不一致或文件不存在），说明 `config.ini` 的 `pcl=` 或 `replaceHome=1` 没生效——修正配置再跑一次；不要自己拿旧文件凑数。

## 8. 切「主页来源」到读取本地文件

对每个 PCL 目录分别处理（有哪个文件改哪个；两个都在就都改）：

- **PCL2：`Setup.ini`**
  - 已有 `UiCustomType` 行 → 改成 `UiCustomType:1`（**保留行首缩进**，冒号后无空格）。
  - 没有该行 → 在文件末尾追加 `UiCustomType:1`。
- **PCL CE：`config.v1.yml`**
  - 已有 `UiCustomType` 行 → 改成 `<原缩进>UiCustomType: 1`（冒号后一个空格）。
  - 没有该行 → 末尾追加 `UiCustomType: 1`。

编辑要求：只动 `UiCustomType` 这一行，其余内容原样保留；保持原文件的编码与 BOM（原文件带 UTF-8 BOM 就保留 BOM）和原换行符（CRLF/LF 与原文件一致）。写完立刻回读：

```powershell
Select-String -Path "<PCL目录>\Setup.ini" -Pattern '^\s*UiCustomType\s*:\s*1\s*$'
Select-String -Path "<PCL目录>\config.v1.yml" -Pattern '^\s*UiCustomType\s*:\s*1\s*$'
```

回读不到 `1` 就是没写成功（只读 / 被占用 / 被 PCL 覆盖），要排查后重来。**这一步同样要求 PCL 已关闭。**

## 9. 收尾与回话

- 告诉用户：重新打开 PCL 就能在主页看到统计卡片；主页左上卡片上的按钮（更新统计 / 刷新主页 / 完整面板）可日常使用；`数据目录\panel.html` 也能直接双击看面板。
- 如果用户正在玩 PCL、不肯关：先别改任何 PCL 目录里的文件，说明必须退出后才能安装。

## 10. 回滚

- 恢复主页：把 `数据目录\备份\Custom_<PCL目录名>_*.xaml` 最新一份复制回 `<PCL目录>\Custom.xaml`（CE 的看 `CustomAxaml_*.axaml` 复制回 `Custom.axaml`）。
- 恢复设置：把 `备份\Setup_<PCL目录名>_*.ini` 复制回 `Setup.ini`（`Config_*.yml` 复制回 `config.v1.yml`）。
- 彻底卸载：恢复上面两项后删掉数据目录（默认 `MCPlaytimeTracker\data`）即可，不写注册表。

## 11. 常见问题

| 现象 | 原因与处理 |
| --- | --- |
| Refresh 退出码 1 / 输出有 `✗` | 看输出末尾：路径写错、目录无权限、Java 版本过低、找不到游戏目录都可能导致；修正后重跑 |
| 输出「没找到 PCL 的主页文件，本次只生成面板，不动主页」 | `config.ini` 的 `pcl=` 没写/写错，或 `replaceHome=0` |
| 跑完 PCL 主页没变 | ① 没把 `UiCustomType` 改成 `1`；② 改完 Flash PCL 没重启；③ PCL CE 目录里有 `Custom.axaml`，它只读那个——两个都要是新内容；④ PCL 当时开着，旧设置写回来把 `UiCustomType` 冲掉了 |
| 改完 Setup.ini 又被改回旧值 | PCL 还在运行，退出（含托盘）后重做第 8 步；必要时先改后立刻回读确认 |
| 找不到 PCL 数据目录 | 让用户从 PCL exe / 桌面快捷方式找；候选常见位置见第 2 节；目录里必须有 `Setup.ini` 或 `config.v1.yml` |
| 找不到游戏目录 / 统计为 0 | 游戏目录必须是含 `versions` 的 `.minecraft` 那一层；多个目录写多行 `game=` |
| 用户不想改 PCL 设置（只要面板） | `config.ini` 写 `replaceHome=0`，并跳过第 8 步；只生成 `panel.html` 和数据目录的 `PCL主页.xaml`，不碰 PCL 目录 |
| 以后的重装 / 重跑 | 重复第 3–8 步即可（幂等）：Refresh 会重新生成主页并覆盖；备份已存在同内容不必重复存 |

## 12. 安全约定

- 只在被授权的目录里新建/修改文件：数据目录、PCL 数据目录里的 `Custom.xaml` / `Custom.axaml` / `Setup.ini` / `config.v1.yml`。**不要**改 `versions`、存档、PCL 的 exe 或其他设置。
- 编辑 `Setup.ini` / `config.v1.yml` 前一定先备份，只改 `UiCustomType` 一行。
- 不要重新编译或替换 `refresh.jar`；不要用 `Install.ps1` / `安装.vbs` 代劳（本流程不需要安装器）。
- 不要安装/下载任何东西（除非用户明确要求装 Java 17+）；全过程离线。
- **不要扫盘**：找 Java / 游戏目录 / PCL 时不准做整盘递归枚举（`Get-ChildItem <盘>:\ -Recurse` 之类），只查明确路径、注册表、`where` 或问用户。
- 不确定路径就问用户或让用户选，不要猜一个写进去。
