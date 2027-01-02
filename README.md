# PCL2 时间统计主页 · PCL2 Time Stats Homepage

把「总游玩时间 / 每个实例 / 每个存档 / 每天」统计出来，写进 PCL 的自定义主页。

纯静态分析：点一下按钮，扫一遍本地日志，**1 秒内跑完自己退出**。没有常驻进程、不开端口、不联网、不写注册表。

**[⬇ 下载最新安装包](https://github.com/zcnncz/pcl2-time-stats-homepage/releases/latest)** · 解压后双击 `安装.vbs`

---

## 特点

- **零常驻**：只有一个短命进程，算完就走，完成后台干净
- **只用系统 Java**：要求 Java 17 或更高，不需要 Node、Python 或任何额外运行时
- **数据全在本地**：读的是 `versions/<实例>/logs/*.log.gz` 和 `saves/<存档>/stats/*.json`（网易版目录读根目录共享的 `logs` / `saves`）
- **删掉的实例仍留史**：会话索引留了底，实例删了榜单上还在，并标注「（已移除）」
- **支持多个游戏目录**：正式服 `.minecraft`、测试服、移动硬盘上的整合包……勾几个就统计几个，数字合并成一份
- **支持网易版（中国版）**：自动检测盘根目录下的 `netease_minecraft_neoforge` 和 `MCLDownload\Game\.minecraft`；里面的每个版本在榜单统一显示为「（中国版）版本名」，认不出版本就显示「（中国版）未知」；最近启动不含中国版
- **最近启动跨目录混合显示**：把所有普通目录（`.minecraft`、测试目录等）最近玩过的 4 个实例按时间混在一起；按每个 PCL 自己配置里的当前游戏目录（`Setup.ini` / `config.v1.yml` 的 `LaunchFolderSelect`）判断哪些条目能点一下启动，多个 PCL 各按自己的启动目录分别生成；其他目录的实例照常显示并标「来自 目录名」，在 PCL 切到对应游戏目录后重新更新主页即可启动；读不到 PCL 配置时全部只显示不标可点击
- **支持未开启 / 部分开启版本隔离**：日志和存档既可能在 `versions/<实例>/` 里（隔离），也可能在根目录 `logs` / `saves`（不隔离）；未隔离的日志按内容里的版本信息归属版本，根目录共享存档挂到最近玩过的版本。安装器列表会把目录标成「未隔离」或「部分隔离」
- **支持多个 PCL / 原版与社区版**：原版 PCL2 和 PCL 社区版（PCL CE）都支持；装了不止一份（或同一目录同时用了原版和 CE）也没关系，每个 PCL 的主页都会写一张卡片
- **顺手快捷启动**：主页列出最近玩过的实例，点一下直接启动，不用回版本列表
- **换电脑能跑**：路径全部自动识别，不写死盘符和用户名

## 会显示什么

PCL 主页上的统计卡片：

| 卡片 | 内容 |
|---|---|
| 总游戏时长 | 总时长、启动次数、折合游戏日，今天 / 昨天 / 近 7 天 / 近 30 天 |
| 最近启动 | 所有普通目录最近玩过的 4 个实例混合显示；属于 PCL 当前游戏目录的可以点一下启动，其他目录的标「来自 目录名」只显示 |
| 整合包时长排名 | 每个实例的时长排行与最近游玩日期（已删除的标注「已移除」，历史照算） |
| 存档时长排名 | 每个存档的累计时长及所属实例 |

另外生成一个自包含的 `panel.html`（双击即可打开，不联网、不需要服务）：统计卡（连续游玩天数、今天 / 近 7 天环比、最猛的一天、入坑天数、最长单次会话、平均每次时长、最晚玩到、深夜时段占比）、月历式游玩日历（可翻月，点日期看当天明细，圆点表示当天启动次数）、每周回顾（按月翻看，一周一行，只显示玩过的周；跨月的周只统计本月内的天数）、近 90 天周合计趋势折线、整合包时长排名与存档时长排名（各显示前 5 名，其余可展开）。

## 环境要求

- Windows
- **Java 17 或更高**（玩 MC 的电脑基本都有；`javaw` 在 PATH 里就行）
- **PCL2 或 PCL 社区版（PCL CE）（必须）**：需要支持 XAML 自定义主页的版本。安装器第一步要求先选定 PCL：点「选择 PCL 程序…」选它的 exe 或 `.lnk` 快捷方式，或点「自动识别（不完善）」帮忙找，**没有选择不允许继续安装**

## 安装

> **小提示**
> - 想让 AI 助手帮你装：看 [AGENT_INSTALL.md](AGENT_INSTALL.md)（Agent 自己动手配置的步骤、不跑安装器，含验证清单与常见报错处理）。
> - 自动识别按钮还不完善（界面里标着「自动识别（不完善）」）：优先按「目录里同时有 PCL 的 exe 和 `PCL\` 数据文件夹」来认（最准）；老的识别方式（运行中的 PCL、桌面/开始菜单快捷方式、常见位置猜测）保留作兜底，这些命中的条目会标「可能误判」且默认不勾选，确认无误后再手动勾选。也可以直接点「选择 PCL 程序…」选 PCL 的 exe（如 `Plain Craft Launcher 2.exe` / PCL CE 的 exe）或它的快捷方式（`.lnk`，会自动解析到目标程序），数据目录会从程序位置自动识别。
> - 安装器默认会勾选「把 PCL 主页来源自动切到『读取本地文件』」，自动改 `Setup.ini`（原版 PCL2）或 `config.v1.yml`（PCL CE）里的 `UiCustomType`（原文件备份到安装目录的 `备份` 里）；不想让它动 PCL 设置就取消勾选，装完在 PCL「设置 → 个性化 → 主页」里手动选「读取本地文件」。

1. 下载 zip 解压到任意位置（别在压缩包里直接双击，会缺文件）
2. 双击 **`安装.vbs`**（就在解压出来的第一层），打开向导后跟着点「下一步」就行：
   - **① 选择 PCL（必须）**：列表一开始是空的，**不再自动识别**；点「选择 PCL 程序…」直接选 PCL 的 exe（如 `Plain Craft Launcher 2.exe` 或 PCL CE 的 exe）或它的快捷方式（`.lnk`，自动解析目标），程序会从 exe 位置自动找到数据目录（原版 PCL2 认 `Setup.ini`，PCL CE 认 `config.v1.yml`）；或者点「自动识别（不完善）」让程序帮忙找（找到的会追加进列表并勾上，不会清掉手动选的）；每行会标出它是 PCL2、PCL CE 还是两者都有（`PCL2 + PCL CE`），正在运行的会标「· 运行中」，不是按「exe + PCL 文件夹」认出来的老规则命中会标「· 可能误判」；点安装时如果检测到目标 PCL 还开着，会弹窗问是否先关掉它（PCL 开着时会缓存旧设置、可能把安装的修改写回去），关掉后才继续安装；**没有勾选不会让你继续**
   - **② 选游戏目录**：自动列出 `.minecraft` 和网易版目录（`<盘>:\netease_minecraft_neoforge`、`<盘>:\MCLDownload\Game\.minecraft`）并勾上；列表里会标出「网易版」「未隔离」「部分隔离」，手动添加的目录也一样；多个目录都会合并统计，不想统计的取消勾选，也可以「添加 .minecraft…」手动加、「移除选中」删掉
   - **③ 安装选项**：Java 运行时（17+，没找到可以点「下载 Java 21」）、三个勾选项（默认全勾）、安装位置。安装位置默认是**第一个 PCL 目录上一层**的 `MCPlaytimeTracker\data`（PCL 在 `D:\yx\mc\PCL` 就落在 `D:\yx\mc\MCPlaytimeTracker\data`）；运行文件（jar / vbs / 模板）、配置、统计产物、原主页备份和安装日志都装到这里，装完这一个目录就是完整的一套，可以单独拷走；解压出来的临时目录装完就能删。想放别处改一下就行，原来的 `sessions.json` 会自动复制过去
   - **④ 开始安装**：自动统计一次并写入 PCL 主页，完成后点「完成」即可
3. 三个勾选项（默认全勾）：
   - **把统计卡片写进 PCL 主页**：写 `Custom.xaml`；PCL CE 目录里已经有 `Custom.axaml` 时两个都写（CE 有 axaml 就只读它），原文件先备份
   - **装完立刻统计一次**：不必再手动点【更新统计】
   - **把 PCL 主页来源自动切到「读取本地文件」**：改每个 PCL 的 `Setup.ini`（`UiCustomType:1`）或 PCL CE 的 `config.v1.yml`（`UiCustomType: 1`），原文件备份到安装目录：`备份\Setup_<PCL目录名>_<时间>.ini` / `备份\Config_<PCL目录名>_<时间>.yml`；改完会回读确认 `UiCustomType` 真的是 1，读不回来或任何一步失败都会如实报「安装失败」

安装器做六件事：把运行文件装进安装目录、写 `config.ini`、备份原来的 `Custom.xaml`（及已有的 `Custom.axaml`）、跑一次统计、校验生成结果并接进 PCL、按勾选切换 PCL 主页来源；任何一步失败都返回「安装失败」并显示原因，不会把没做成当成功。
环境只在安装时检测一次，之后 `refresh.vbs` 直接读配置，不再重复扫描。

## 日常使用

- **更新统计**：PCL 主页点【更新统计】→ 等 1~2 秒 → 点【刷新主页】
- **打开完整面板**：主页点【完整面板】，或双击安装目录里的 `panel.html`
- **改路径**：直接编辑安装目录里的 `config.ini`（UTF-8），或重新跑一次安装器
- **换安装目录**：重跑安装器改「安装目录」即可（程序文件、模板和 `sessions.json` 都会跟着过去）

> 为什么要两步：PCL 的「打开文件」事件不等程序跑完，所以「算完」和「让 PCL 重读」只能分开点。

## 多个游戏目录 / 多个 PCL

检测到几个就默认用几个，也可以随时改。配置里同一个键写多行就是多个目录：

```ini
game=D:\yx\mc\.minecraft
game=E:\测试服\.minecraft
pcl=D:\yx\mc\PCL
pcl=E:\PCL2
```

几条规则：

- **合并统计**：所有游戏目录的会话和存档算一份总时长，卡片底部会注明「N 个目录」
- **同名实例自动区分**：两个目录里都有 `1.20.1-forge` 时，列表里显示成 `mc · 1.20.1-forge` / `测试服 · 1.20.1-forge`（目录短名取 `.minecraft` 上一层文件夹的名字；重名会加序号）
- **每个 PCL 都写一份**：勾了几个 PCL，就把同一份统计卡片写进每个 PCL 的 `Custom.xaml`（PCL CE 已有 `Custom.axaml` 的话同步写它），原文件都会先备份
- **会话索引按目录记账**：`sessions.json` 里每条会话都记了属于哪个目录，同一份日志不会被算两遍（旧版索引会自动归到第一个目录）
- **删目录不丢历史**：某个目录被删掉后，只要之前统计过，历史会话仍在，只是不再有新数据

## 文件说明

发布包根目录：

| 文件 | 作用 |
|---|---|
| `安装.vbs` | 双击开始安装（隐藏控制台，调起安装界面） |
| `Install.ps1` | 安装器本体：四步向导界面（找到 PCL2 / PCL CE → 选游戏目录 → 安装选项 → 安装）、检测环境、写配置 |
| `使用说明.txt` | 给第一次用的人看的几句话 |
| `README.md` / `LICENSE` | 说明与许可证 |
| `setup\` | 安装源：`refresh.jar`、`refresh.vbs`、`PCL主页.tpl.xaml`、`panel.tpl.html` |

装完之后，下面这些全在**安装目录**（默认 `MCPlaytimeTracker\data`）：

| 文件 | 作用 |
|---|---|
| `refresh.vbs` | 静默启动器（UTF-16LE 编码，别用 UTF-8 另存） |
| `refresh.jar` | 分析程序，扫日志 → 算数字 → 写主页和面板 |
| `config.ini` | 安装器生成的配置：Java、游戏目录（可多行）、PCL 目录（可多行）、选项 |
| `PCL主页.tpl.xaml` | 主页模板（不会被修改；首次运行会据此生成 `PCL主页.xaml`） |
| `panel.tpl.html` | 面板模板 |
| `PCL主页.xaml` | 生成物，每次更新都会重写（已在 `.gitignore` 里） |
| `panel.html` | 生成物，完整面板 |
| `sessions.json` | 会话索引，约 25KB，记录每次游戏的起止；删了会重新扫日志（每次更新前会自动留一份上一版 `sessions.json.bak`） |
| `备份\` | 原 `Custom.xaml` / `Custom.axaml` 的备份（内容相同的不会重复存） |
| `install.log` | 安装日志 |

`Refresh.java` 源码只在仓库里，发布包不带。

## 它是怎么找到 Minecraft 的

安装时检测一次，结果写进 `config.ini`，之后直接读（目前识别还不完善，有待改进）：

1. **Java**：本目录 `javaw.exe` → `JAVA_HOME` → 系统 PATH → PCL 自己的 Java 清单（`%APPDATA%\PCL\config.json`）→ 扫常见安装位置 → 游戏目录的 `runtime`
2. **PCL 数据目录**：读桌面 / 公共桌面 / 开始菜单 / 任务栏的快捷方式，取 `.lnk` 的目标 exe，再按「exe 同目录有配置文件（`Setup.ini` 或 `config.v1.yml`）→ 下级子目录有 → 上一级有」推出；PCL CE 的数据目录就是 exe 同级的 `PCL` 文件夹
3. **游戏目录**：从 PCL 的 `Setup.ini`（或 PCL CE 的 `config.v1.yml`）读 `LaunchFolderSelect`（支持 `$.minecraft\` 这种相对写法），也找 `.minecraft` 常见位置，以及每个盘的网易版目录（`<盘>:\netease_minecraft_neoforge`、`<盘>:\MCLDownload\Game\.minecraft`）。**不依赖 PCL**，手动指到任意 `.minecraft` 都能用

配置里的路径失效时（JDK 升级、目录被挪走），`refresh.vbs` 会自动回退到现场检测，不用重装。

检测出来的游戏目录和 PCL 目录都可能是**多个**：安装器会全部列出来让你勾选，`config.ini` 里也就写成多行。

## 数字是怎么算的

| 指标 | 来源 | 说明 |
|---|---|---|
| 每天 / 每实例 | `logs/*.log.gz`，一个文件一次游戏，取首尾时间戳相减 | 含加载和挂机时间，比「真在玩」略高 |
| 每存档 | `stats/<uuid>.json` 里的 `play_time` | 游戏自己记的，精确；但只有累计，没有「哪天玩了多久」 |

日志里没有存档标识，所以**存档级的每日分布拿不到**，这是数据源的硬限制。

主页和面板都是「上次点更新时的快照」，不会自动跳数字。XAML 是静态文本，PCL 只负责渲染，
不会自己读日志算时间。

## 回退 / 卸载

- **恢复原来的主页**：安装时会把原 `Custom.xaml`（及已有的 `Custom.axaml`）备份到安装目录下的 `备份\Custom_*.xaml` / `备份\CustomAxaml_*.axaml`，覆盖回 PCL 目录即可；内容相同的备份不会重复存
- **恢复原来的 PCL 设置**：如果勾了自动切换，原 `Setup.ini` 备份在 `备份\Setup_<PCL目录名>_<时间>.ini`、PCL CE 的原 `config.v1.yml` 备份在 `备份\Config_<PCL目录名>_<时间>.yml`，覆盖回去即可；也可以直接改 `Setup.ini` 的 `UiCustomType` 或 `config.v1.yml` 的 `UiCustomType`
- **彻底卸载**：删掉 `MCPlaytimeTracker` 整个文件夹（不改注册表、不装服务、不留其他东西）

## 已知限制

- **需要 Java 17+**。只有 Java 8 跑不起来（class 版本不兼容），Java 8 兼容版后续单独提供
- **PCL 社区版（PCL CE）**：主页位置和原版一样（数据目录里的 `Custom.xaml`），区别只是主页来源开关写在数据目录的 `config.v1.yml` 里（`UiCustomType: 1`），安装器会自动处理
- 只支持 Windows
- **没有 PCL 装不了**：安装器必须先找到 PCL 数据目录（原版 PCL2 或 PCL CE，并勾选）才能进入下一步

## 重新编译

```bat
javac -encoding UTF-8 --release 17 -d . Refresh.java
jar --create --file refresh.jar --main-class Refresh Refresh.class "Refresh$InstRow.class" "Refresh$InstStat.class" "Refresh$Json.class" "Refresh$Recent.class" "Refresh$Save.class" "Refresh$SaveRow.class" "Refresh$Sess.class" "Refresh$Stat.class"
del *.class
```

带 `$` 的类名必须加引号，否则命令行会把它当变量。

## 许可

[MIT](LICENSE)。

随便用：改、删、闭源、商用、打包进自己的东西里都行，唯一的要求是保留版权声明和许可声明。不提供任何担保。
