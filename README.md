# 三国群侠传 · 重制版

一个基于 Godot 4.7 的《三国群侠传》（2002）重制项目。项目以原版游戏的数据结构、地图、角色、动画、战斗记录和脚本语义为依据，在现代 Godot 运行时中重建地图探索、角色交互、战斗、菜单、存档和剧情流程。

> 当前项目定位是可运行的单机重制工程。原版资源、逆向数据和复刻代码分别保存在 `extracted/` 与 `game/` 中。

## 社区进展 · 2026 年 12 月 6 日

探索、剧情、回合制战斗、角色成长、菜单、商店、小游戏与存读档均已接入。宠物玩法现覆盖九个物种、捕获、培养、装备、地图跟随、手动出战与宠物技能，14 组技能和捕获特效图集已接入战斗表现。宠物本体继续播放原版 JVG 帧。统一手柄输入覆盖地图、对话、菜单、商店、存档、战斗、小游戏和结局页；结局页支持手柄 A 逐句推进与触屏点按。当前开发重点为原版技能与武器特效对照、长流程回归以及 Android / iOS / 手柄真机验收。

| 可量化指标 | 当前结果 | 口径 |
| --- | --- | --- |
| 有效地图场景 | **206 / 206 · 100%** | 对照 manifest 中的有效图像条目 |
| 高清地图文件 | **206 / 206 · 100%** | 每个有效地图均有对应高清背景 |
| 剧情指令词映射 | **58 / 58 · 100%** | 当前语料使用的调用名称均进入 VM 指令长度表 |
| 小游戏场景接入 | **7 / 7 · 100%** | 七种小游戏均有入口与场景映射 |
| 宠物系统范围 | **9 个物种 · 13 项技能 · 14 组表现图集** | 包含捕获表现、培养、装备、地图跟随与战斗 |
| 宠物回归探针 | **342 / 342 项** | 捕获、菜单、阵容、运行时和技能行为五组探针 |
| 手柄输入覆盖 | **8 / 8 模块** | 地图、对话、菜单、商店、存档、战斗、小游戏、结局页 |
| 历史剧情任务覆盖 | **58 / 58 项** | 2026-11-24 留存清单 T01–T58 的通过记录 |
| 历史结局覆盖 | **3 / 3 种** | TheEnd(0)、TheEnd(1)、TheEnd(2) 的历史验收 |

工程包含 **2,477 条实体与交互记录、1,539 段 DEFINE 脚本、600 条物品、350 条技能、143 条 WarPC 模板和 219 条战斗数据**。数据数量按当前文件统计，技能效果与战斗变体的逐项验收持续进行。

地图指标以 206 个有效图像条目为分母，另有 8 个占位条目。指令映射属于静态接入指标。历史剧情验收使用过倍速和奖励倍率辅助，当前版本完整路线与默认倍率体验继续回归。

完整图文说明、宠物玩法进度、代表性修复、平台状态及量化验证见 [社区进度 · 2026 年 12 月 6 日](sources/progress-2026-12-06/README.md)。[2026 年 12 月 1 日分享长图](sources/progress-2026-12-01/progress-long.png) 与当日[验证摘要](sources/progress-2026-12-01/verification.json)保留为历史快照。

![桃源乡同站位实机对比，左为原版底图的 Godot 画面，右为高清重制底图](sources/progress-2026-12-01/comparison-peach.png)

对比图于 2026-12-01 从当前 Godot 工程采集，切换底图时保持人物、对白、镜头与逻辑坐标一致。

## 项目背景

《三国群侠传》是一款以三国时代为背景的角色扮演游戏。复刻项目保留原作的地图探索、角色对话、传送门、随机遇敌、回合制战斗、技能成长、装备、物品、小游戏和剧情脚本结构，并将原版运行逻辑转译为 Godot 场景、节点和 GDScript。

项目重点包括以下内容。

- 使用原版 TKMat、TKD、TKT、TKS、JVG、GXP 和 GRP 数据进行运行时重建。
- 保持原版地图实体、碰撞盒、传送门、角色造型块、Ani 动画块和脚本 DEFINE 的数据关联。
- 通过 Godot 场景和自动化探针验证地图、动画、战斗、存档、输入和 UI 几何。
- 对地图背景进行高清化处理，同时继续保留原始尺寸地图作为数据和视觉对照。

## 技术栈

- Godot 4.7.x
- GDScript
- 2D CanvasItem、AnimatedSprite2D、CanvasLayer、Control 和 Camera2D
- Godot Compatibility 渲染器
- Godot 原生场景 `.tscn` 和资源系统
- JSON、二进制资源和原版数据解析
- Godot headless 测试场景
- Python、Pillow 和 FFmpeg 用于说明用截图与 GIF 的离线制作

项目配置的逻辑视口为 `640×480`，窗口默认按 4:3 比例放大显示。

## 运行项目

在仓库根目录执行：

```bash
godot --path game
```

如果本机 Godot 不在 `PATH`，使用实际可执行文件路径：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path game
```

游戏主场景为 `game/app/main/Main.tscn`。正常启动后进入标题界面，选择“新的旅程”即可进入初始地图开始游玩。

## 输入与操作

游戏同时支持键盘鼠标、手柄和触屏。三套输入最终汇入同一套 InputMap 动作与界面事件，切换输入设备不会改变游戏逻辑。

### 键鼠操作

| 操作 | 键鼠方式 |
| --- | --- |
| 地图行走 | `W` `A` `S` `D` 或方向键 |
| 点击行走、交互、确认 | 鼠标左键 |
| 打开地图菜单、取消层级、隐藏战斗界面 | 鼠标右键 |
| 查看物品或装备说明 | 在列表行上按住鼠标右键并移动指针 |
| 对话、气泡继续和确认 | `Enter` / `Space` |
| 取消、返回、跳过剧情 | `Esc` |
| 打开或关闭地图菜单 | `Tab` |
| 菜单、商店和结算翻页 | `PageUp` / `PageDown`、鼠标滚轮 |

地图、菜单、战斗和小游戏使用原版 `Cur.JVG` 自制指针；标题界面交还系统指针。

### 手柄操作

手柄通过 `game/features/input/GamepadControls.gd` 统一映射到现有键鼠输入，Xbox、PlayStation 和 Switch Pro 等常见布局按物理按键位置识别：下方按键为 A、右侧为 B、左侧为 X、上方为 Y。

| 手柄输入 | 游戏内行为 |
| --- | --- |
| 左摇杆、十字键 | 地图行走；菜单/对话选项逐项移动；战斗选格时光标移动 |
| A | 确认；对话、气泡和结局页继续；地图上面朝目标交互；战斗中选择/打开指令 |
| B | 取消、返回；剧情播放中跳过演出；战斗中取消菜单、选格或撤回移动 |
| X | 卸下当前技能/装备；物品页切换分类；队伍页切换日志页；商店撤销订单 |
| Y | 战斗隐藏/恢复界面；商店切换买/卖；菜单物品页切换说明 |
| Start | 打开或关闭地图菜单 |
| Back | 取消（等价 Esc） |
| LB / RB | 菜单页切换；商店与战斗结算翻页 |
| LT / RT / R3（商店） | 购买或出售数量 +1 / +5 / +99 |
| 左/右摇杆（小游戏） | 虚拟指针；A 左键、B 右键、LB/RB 滚轮 |

- 地图移动：左摇杆和十字键直接写入 `move_*` InputMap 动作，推杆可以连续行走。
- 菜单导航：摇杆和十字键转成方向键事件，复用各页面现有的键盘导航逻辑。
- 战斗操作：A 确认、B 取消，方向键驱动棋盘光标，Y 隐藏或恢复战斗界面。
- 小游戏：只有检测到手柄输入时才接管虚拟指针，移动鼠标会立即交还鼠标控制。
- 结局页：A 逐句推进；键盘 Enter 保持原有不翻页语义，触屏点按等价鼠标左键。

摇杆方向键带按住重复，手柄支持运行中热插拔。回归探针覆盖 InputMap 手柄绑定、地图移动向量、菜单/商店/对话选项导航、商店数量快捷键、存档与系统页导航、战斗指令焦点、棋盘光标、小游戏虚拟指针和结局页输入。

```bash
SANGUO_SAVE_ROOT=/tmp/sanguo_gamepad_probe \
  godot --headless --path game tests/gamepad_input_probe.tscn
```

通过输出为：

```text
GAMEPAD_INPUT PASS checks=53 errors=0
```

## 移动端

Android 和 iOS 共用 `TouchControls.tscn`。移动端固定横屏运行，保持 `640×480` 的 4:3 逻辑画面，宽屏手机两侧留黑，工具条按显示安全区域定位。

截至 2026 年 12 月 2 日的平台状态如下。

| 平台 | 当前状态 |
| --- | --- |
| Android | arm64 调试 APK 已导出并安装到 Android 16 手机模拟器，真机验收待完成 |
| iOS | Xcode 工程导出、arm64 设备构建及模拟器测试已通过；iPad Pro 10.5（iPadOS 17.7.10）真机冒烟通过标题、地图、菜单、存档读档、前后台恢复与单/双指触摸，音频可听；量化性能与完整剧情待验收 |

Android 16 手机模拟器使用 `2400×1080` 横屏，已验证系统双指触摸事件、菜单开关、物品说明按住显示与松手关闭、存档读档及前后台恢复。

iOS 26.5 模拟器已验证 iPhone 16 和 iPad（A16）的横屏，应用窗口分别为 `852×393` 点与 `1180×820` 点。两种设备各通过 3 项 XCUITest，覆盖标题显示、菜单头像区域点击、双指返回、菜单重开、前后台恢复及应用沙盒内的存档读档。追加的存档内容检查确认，两种设备读档后均恢复了存档中的金额和场景。

2026 年 12 月 2 日追加 iPad Pro 10.5（`iPad7,3`，iPadOS 17.7.10）真机冒烟验收。Debug arm64 包使用 Personal Team 自动签名安装；标题页、场景 82、菜单状态页、存档槽 8 读档（启动覆盖金币 99，读档后恢复 12345）、按 Home 切后台再回前台、单指点“菜单”和双指返回均通过。启动日志无崩溃，OpenGL ES 3.0 上下文正常，背景音乐可听。该轮发现首页“继续游戏”只检测槽 1–4，导致保存在槽 8 时按钮被禁用；现已改为检测全部 9 个存档槽，并补充槽 8 回归。战斗场景 1 可加载并显示指令菜单；同时发现左上角移动端“返回”按钮与战斗 HUD 重叠，现已改为战斗中隐藏触屏工具条，使用双指右击完成取消/返回。本次未覆盖量化帧率、长时间运行和完整剧情；免费 Personal Team 描述文件 7 天有效，到期需重新签名安装。截图与记录位于本地 `game/docs/runs/ios_device_20261202/`。

当前 Xcode 27.2 的真机调试最低系统为 iOS 17；部署目标虽仍为 iOS 15.0，但本次真机只覆盖 iPadOS 17.7.10。iOS 15 设备需要旧版 Xcode，未纳入本次验收。

### 触屏操作

| 操作 | 触屏方式 |
| --- | --- |
| 行走、交互、对白、选项和普通按钮 | 单指点按 |
| 对白、气泡或结局页继续 | 单点屏幕任意位置 |
| 右击、物品说明、装备说明、卸下技能及旋转拼图 | 第一指定位，第二指按下触发右键，任一手指抬起时松开右键 |
| 持续查看物品或装备说明 | 保持双指按住，移动第一指可切换条目 |
| 菜单、商店及战斗弹出列表翻动 | 上下滑动 |
| 战场视角平移 | 在战场主区域拖动 |
| 打开地图菜单或返回 | 左上角工具条（战斗界面除外），文字随当前界面变化 |
| 战斗取消、返回或隐藏界面 | 双指右击 |
| 菜单页返回 | 双指右击或 Android 系统返回手势、返回键 |

对白或气泡等待确认时隐藏左上角工具条，直接点按屏幕继续，避免出现与全屏点击重复的“继续”按钮。菜单各页和战斗界面也隐藏整个触屏工具条；战斗中改用双指右击完成取消/返回，避免返回按钮遮挡头像、HP 和 MP。双指手势结束前会拦截剩余触点，避免松手时误触。

Android 返回手势接入当前界面的返回操作。切到后台时暂停游戏并释放触摸状态，回到前台时恢复进入后台前的暂停状态。存档使用应用的 `user://saves` 目录。

原始素材通过 `export/raw_assets` 编辑器插件打进安装包。导出时需要保持该插件启用。标题图、高清地图和字体图集通过 Godot 资源加载器读取，原始 PNG、WAV、MP3、JSON 和片尾 OGV 从 `res://assets` 读取。移动端切换地图时释放上一张地图的视觉素材缓存。

iOS 导出时，该插件还会将系统字体资源替换为包内的 Noto Sans SC，默认界面字体也使用同一字体。字体及其 SIL Open Font License 位于 `game/art/font/`。

### Android 导出

`game/export_presets.cfg` 提供 Android arm64 调试预设，包标识暂定为 `com.sanguo.remake`。先在 Godot 编辑器设置中配置 Java SDK、Android SDK 和调试密钥，并安装与编辑器版本一致的 Android 导出模板。

```bash
mkdir -p build/android
godot --headless --path game --export-debug Android "$PWD/build/android/sanguo.apk"
```

输出文件为 `build/android/sanguo.apk`。当前已验证调试包的版本为 `0.1.0`，架构为 `arm64-v8a`，最低 SDK 为 `24`，目标 SDK 为 `36`。包内包含完整游戏素材，体积约 1.3 GiB。

### iOS 导出

iOS 预设使用同一包标识，当前配置为导出 Xcode 工程。开发机需要匹配版本的 Godot iOS 导出模板和完整 Xcode，实机运行还需要配置 Apple Team、签名和设备。

导出前需在 iOS 预设的 `application/app_store_team_id` 填入 Apple 开发团队 ID，Godot 在仅导出工程时也会检查该值。当前工程部署目标为 iOS 15.0，目标设备包含 iPhone 和 iPad，导出图标暂用现有标题背景。

```bash
mkdir -p build/ios
godot --headless --path game --export-debug iOS "$PWD/build/ios/sanguo.zip"
```

该命令生成 `build/ios/sanguo.xcodeproj`、`sanguo.pck` 和配套目录。2026 年 11 月 30 日已完成工程生成，工程配置、资源包及 1024×1024 应用图标检查共 14 项通过，导出的资源包完成标题和地图的桌面 headless 启动检查。两项启动检查退出时分别报告 2 个和 5 个对象泄漏警告，源工程同配置检查也有相同警告。

本次工程生成临时使用占位团队 ID `LOCALTEST0`，导出后已清空仓库预设中的该值。生成的 Xcode 工程仍使用占位值，签名时需替换为真实团队。

Xcode 27.2 已完成 arm64 设备构建和 x86_64 模拟器构建，两者均关闭代码签名。当前 Godot 4.7.2 模板的模拟器库实际只包含 `x86_64`，在 Apple Silicon 上构建模拟器应用时需显式指定架构。

```bash
xcodebuild -project build/ios/sanguo.xcodeproj -scheme sanguo \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/ios/DerivedDataX86 \
  ARCHS=x86_64 ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM= build
```

iPhone 和 iPad 的模拟器界面测试均已通过。模拟器运行时使用 arm64 系统，应用以 `x86_64` 架构运行。2026 年 12 月 2 日已在 iPad Pro 10.5 真机完成签名、启动、触摸、存档读档、前后台恢复和音频冒烟；量化性能与完整剧情仍待验收。

当前模板启动时会记录一次 `Mouse is not supported by this display server`，该信息已在最小工程复现。原生构建还会提示模板中的相机、麦克风和相册用途描述为空。

### 触屏回归

```bash
SANGUO_SAVE_ROOT=/tmp/sanguo_mobile_probe \
  godot --headless --path game res://tests/mobile_input_probe.tscn
```

探针覆盖点按、双指右击、按住双指查看说明、列表滑动、战场拖动、气泡确认、返回、触摸取消、多指干扰、后台恢复、资源加载和存档读写。菜单回归覆盖六个页面的工具条隐藏、原工具条覆盖区域点击、双指返回及地图工具条恢复；战斗回归覆盖工具条隐藏及双指右击恢复隐藏界面。

2026 年 12 月 3 日的触屏、标题存档检测和场景结构检查结果如下。

```text
MOBILE_INPUT PASS checks=68 errors=0
TITLE_LOAD_INPUT PASS checks=35 errors=0
MENU_SCROLL_INPUT PASS checks=27 errors=0
SCENE_ARCH PASS
```

iOS 模拟器界面测试另有 6 项通过，字体导出检查通过。

桌面预览触屏工具条可使用 `SANGUO_TOUCH=1 godot --path game`。

## 已实现功能

### 探索与地图

- 地图场景加载、背景图、L1/L2 遮挡层和地图深度排序。
- 角色移动、点击寻路、方向朝向和行走动画。
- 地图实体、交互盒、阻挡盒、事件区、遭遇区和传送门。
- 传送门目标场景、落点方向、场景名提示和提示框边界钳制。
- 场景切换淡入淡出、地图 BGM 和玩家状态保存。
- 原版地图背景与高清化地图背景并存。

### 天气与战斗环境

- `WeatherClock` 管理当前时辰和天气时间轴，地图左下角只显示当前天气图标与当前时辰。
- 地图户外场景与战场共用 `WeatherStage`，支持烈阳、暴雨、风云、天阴、皓月和雷霆六种天气。
- 天气范围由 `scene_weather_scope.json` 明确控制，室内场景和无天气过场不会挂载天气舞台。
- 战斗通过全局天气读取元素伤害、命中、治疗和移动范围修正，地图天气与战斗天气保持同步。
- 暴雨和雷霆使用独立的 GPU 雨粒子层，远景雨幕、天气图标和时辰显示均纳入图形验收。

### 角色、动画与隐藏物品

- Cha.JVG 多方向角色动画。
- Ani.JVG 特效动画和逐帧偏移。
- 角色阴影、前景/背景层和 L1 遮挡。
- 为原版 `type=110` 拾取物新增高光提示。
- 左慈住所、于吉住所等场景中由脚本 DEFINE 产生的隐藏物品高光。
- 拾取后实体和高光同步关闭。
- 地图悬停时的门光标和场景名提示。

### 剧情、交互与存档

- NPC 对话、黑屏对白、选择框和对白气泡。
- DEFINE 脚本驱动的移动、等待、对话、启用/禁用实体、物品奖励、旗标和场景跳转。
- 新游戏、读档、保存、菜单返回和场景状态恢复。
- 存档以 JSON 为唯一写入格式；读取旧版 `.sav` 槽位时会导入运行态并立即迁移为 JSON。
- 剧情试运行、请求/响应驱动的 StoryPilot 和运行时截图探针。

### 战斗与成长

- 回合制战斗场景、棋盘地格、角色站位和行动顺序。
- 战斗指令菜单、技能、物品、装备和防御操作。
- 技能消耗、伤害、治疗、状态、反射、连击和范围判定。
- 任意战斗会在可通行且未占用的地格中独立随机生成陷阱格和宝物格，两类格子的随机密度分别为 `1%–10%`，并且不会占用同一格。
- 战场不再绘制调试用陷阱/宝物圆点；陷阱与宝物位置继续由战斗数据和技能揭示逻辑管理。
- 陷阱格支持伤害、诅咒、燃烧和中毒效果，宝物格支持物品奖励或集中、刚体、云身等增益；同一格只结算一种效果。
- 同一个单位在单场战斗中最多触发 3 次陷阱和 3 次宝物，两类触发次数独立计算；固定战场陷阱继续按原版数据加载。
- 宝物格需要移动类技能 336「搜寻宝物」才能拾取，环境探索技能 321–323 继续独立提供经验和技能点。
- 可移动格按原版 WarWay 约束在 `1–5` 有效战场区域，`0/255` 视为阻挡；临时障碍消退后恢复原地形。
- 行动镜头逐格跟随行动者，移动和撤回移动时保持角色在视野内；另有浮字、战斗标题和结算页。
- 角色属性、经验、等级、JP、技能栏、装备和物品数据。

### 宠物玩法

- 九个物种、最多三只宠物、等级与技能成长、宠物装备（饰品铺购买）和 JSON 存档。
- 《万兽亲和》捕获流程含命中、失败、逃跑、奖励与满员处理。
- 单只出战宠物由玩家控制，可在地图跟随、战斗攻击、受击、阵亡和复活。
- 四个通用技能、九个物种专属技能及对应特效图集已接入。
- 战后资源写回由 `GameState` 统一处理，阵容变化会发出变更信号。

### UI、小游戏和素材

- 标题界面、主菜单、状态页、技能页、装备页、物品页、商店和小游戏界面。
- 菜单位图字体、战斗字体、光标、悬停态和选中态资源。
- 键鼠、触屏和手柄输入；手柄覆盖地图、对话、菜单、商店、存档、战斗、小游戏和结局页，包含战斗棋盘光标与商店数量快捷。
- 原版地图场景的高清化背景。
- 角色头像 4× 高清化：对话、战斗行动头像、战斗队列、结算、菜单、商店和存档页统一接入。
- 装备栏四格图标重绘：武器、防具与两格饰品使用高分辨率文字和透明母版。
- 技能槽四类图标重绘：银、蓝、金、绿四套技能类型图标，状态页与技能页统一使用 16× 母版。
- 队伍子页签与「解散」按钮文字 8× 重建：保留原版行楷轮廓，不再随移动端放大会出现锯齿。

## 高清化对比

项目对原版地图和角色头像进行了高清化处理，同时保留原始尺寸素材作为数据来源和回退。地图对比中左侧为原版，右侧为重制版高清背景。

### 大地图

![大地图高清化对比](sources/map_comparison_world.jpg)

### 桃源乡

![桃源乡高清化对比](sources/map_comparison_peach.jpg)

### 角色头像

原版头像为 70×70 和 35×35；本次对 90 张 `Fa` 大头像、90 张 `Fa` 小头像和
31 张 `Mu` 菜单头像做 4× 保真超分，并用独立加载入口保留原图回退。

![角色头像 4× 实际尺寸对比](game/docs/runs/portrait_hd_20261203/actual_size_compare.jpg)

### 装备栏图标

状态页和装备页的四个槽位图标已重绘为 8× 透明母版，文字清晰度不再依赖
原版 27px 像素字。

![装备栏图标原版/重绘对比](game/docs/runs/equipment_icons_hd_20261203/equipment_icons_compare.jpg)

### 技能栏图标

状态页和技能页的六个技能槽使用四类原版技能图标，本次按原图形状重绘为
平滑矢量轮廓的 16× 透明母版，并将图形缩到槽位的 85%；前两格、中间两格
继续按原版共用同一图标。

![技能栏图标原版/重绘对比](game/docs/runs/skill_icons_hd_20261203/skill_icons_compare.jpg)

### 队伍菜单文字

队伍页的「团队 / 记事 / 功绩 / 历史」和五行「解散」已按原图轮廓重建为
8× 透明字模，运行时仍保持原版 1× 版面尺寸。

![队伍菜单文字原版/高清对比](game/docs/evidence/menu_text_hd/menu_text_compare.png)

## 实机演示

以下 GIF 为游戏实机录制画面，来自当前 Godot 工程的实际运行画面，包含桃源乡的剧情对白与回合制战斗。

![游戏实机演示](sources/gameplay_demo.gif)

实机录制静帧：

- [桃源乡剧情画面](sources/screenshot_story.png)
- [战斗画面](sources/screenshot_battle.png)

## 已修复 BUG

- 地图遮挡 shader 重复相乘纹理，导致人物颜色发黑。现在保留 CanvasItem 已采样的颜色与透明度。
- 剧情实体行走时钟丢失造成 `WaitWalk` 持续等待，渐变覆盖后未结束等待造成切图或存档锁住。现在正确推进实体走位并释放渐变等待。
- 读档后的技能 ID 类型不一致导致已学技能无法重新装备，六戒兑换未计入队员装备。现在在恢复入口统一 ID 类型，持有量与兑换扣除同步覆盖队伍装备。
- 普通攻击与 AI 使用固定近战射程。现在从角色及攻击数据读取武器范围与攻击数量。
- 左慈住所、于吉住所的隐藏脚本物品没有高光。现在根据原始 DEFINE 的拾取逻辑识别隐藏物品，并保持高光常亮与拾取后关闭。
- 传送门悬停时门图标和场景名提示框重叠。现在根据 Cur.JVG 门光标块 3 的实际帧尺寸和偏移计算提示位置，提示框与门光标不相交。
- 门光标、场景名提示和普通地图实体的悬停提示状态没有同步清除。现在移出实体后提示会隐藏。
- 地图实体逐帧动画的帧偏移不一致。现在使用 Ani/Cha manifest 中的逐帧 `x_off/y_off`。
- 隐藏物品高光受玩家距离影响而熄灭。现在高光按实体状态显示，不再用玩家距离关闭。
- 战斗地格选中框和鼠标反解位置偏移。
- 战斗标题、结算页和部分 UI 位图字体的尺寸、颜色、阴影和布局问题。
- 菜单技能栏、装备命中、物品描述和技能描述的多项数据绑定问题。
- 战斗右键优先级：选项动作期间右键取消当前动作（退出攻击/施法目标选择、撤回移动），只有没有任何操作时才隐藏界面。
- 移动后的指令菜单保留「移動」并置灰（43961C 的 `44B028(0x01)`），不再删除整行；右键可撤回移动。
- 普通攻击特效按原版 `sub_4434BC` 分锚点：type2 剑弧跟随施术者、type3 受击段锚目标格；`start_delay` 期间整层跳过，不再提前画首帧，挥剑段与受击段按各自延迟起播（如 TKAct6 为 4/5 tick）；同时把动作首帧恢复到 60ms 的独立动作时钟。
- 击败表现改为原版 `43C340` 的 18 帧闪动消失，移除原版没有的「击破」文字。
- 被动/状态图标使用与伤害数字同一张 18 帧 Y 曲线（`sub_433690`）跃动，不再原地静止。
- 伤害分段按 `sub_4400DC` 同批入队，队列序号参与 X 偏移，多段数字横向递进而不是叠在同一点。
- 物品/装备页右键说明改回原版长按语义：按住右键 hover 到哪一行显示哪一行，松手或移出列表立即消失。
- 记事/功绩/历史页保留原版 `sub_417F0C` 左右箭头的点击翻页；鼠标滚轮现在也能翻页，历史页滚轮滚动正文。
- 菜单滚轮改由顶层输入统一处理，技能、物品、装备列表和记事/功绩/历史页不再被页面控件吞掉滚动事件；同时支持 macOS 触控板双指滚动。
- 战斗左上角行动头像接入 4× 高清资源后未限制 TextureRect 尺寸，导致头像按 280×280 撑满屏幕；现在按原版 70×70 逻辑方框等比显示。
- 天气预报列表收敛为当前天气，图标下显示当前时辰，并统一地图与战场的天气舞台、粒子和层级。
- 战斗天气改为读取全局 `WeatherClock`，天气增益与减益覆盖战斗中的伤害、命中、治疗和移动范围。
- 移动端菜单返回按钮遮挡头像和界面内容。现在菜单各页隐藏触屏工具条，使用双指右击或 Android 系统返回。
- 移动端战斗返回按钮遮挡左上角头像、HP 和 MP。现在战斗中隐藏触屏工具条，使用双指右击取消操作、恢复或隐藏界面。
- 首页“开始游戏”因初始焦点一直显示为选中态。现在菜单笔锋只在鼠标悬停时点亮，键盘/手柄焦点仍保留用于确认。
- 首页只检测存档槽 1–4，槽 5–9 有存档时“继续游戏”会被误禁用。现在检测全部 9 个槽。
- 触屏对白/气泡等待确认时仍显示“继续”工具条，与全屏点击重复。现在确认阶段收起工具条。
- 战场曾用粉色系圆点提示陷阱和宝物位置。现在移除圆点，并将两类随机格密度收敛到 `1%–10%`。
- 战斗寻路曾把 WarWay 的 `0` 当作平地，导致可移动区域越出原版战场。现在仅 `1–5` 区域可走，障碍消退恢复原格值。
- 长距离移动可能把行动者带出 `640×480` 视野。现在逐格跟随行动者，撤回移动时也会重新聚焦。
- AI 施法分支在技能结算和外层各完成一次回合，导致回合信号重复。现在由技能结算统一完成。
- iOS 系统字体加载失败并持续输出 FreeType 错误。现在导出时使用包内 Noto Sans SC，已通过 iPhone、iPad 模拟器复测。

## 未修复与待确认 BUG

以下项目仍属于待实现、待适配或需要继续对照原版验证的范围。

- 非宠物的原版技能与武器攻击特效仍需逐项核对 JVG 帧、播放区间、颜色、层级和命中表现。宠物的 13 项技能与《万兽亲和》捕获特效已接入。
- 历史记录中的战斗角色间歇发暗仍需异常现场，地图遮挡已有单独修复与验证。
- iOS 已通过 Xcode 工程导出、arm64 设备构建、x86_64 模拟器构建及 iPhone、iPad 模拟器测试；iPad Pro 10.5 真机冒烟已通过签名、启动、标题/地图/菜单、存档读档、前后台恢复和单/双指触摸，音频可听。量化性能、长时间运行和完整剧情仍需验收。
- 当前 iOS 模板保留启动时的鼠标接口错误日志及原生构建时的空用途描述警告。
- Android arm64 调试包已在手机模拟器验证双指输入、菜单、存档读档和后台恢复，不同真机的安全区域、性能及音频仍需验收。
- 个别长流程剧情和原版硬件相关表现仍需要在完整流程中继续验收。

## 测试脚本使用说明

测试脚本都位于 `game/tests/`，大多数测试是 Godot 场景，文件名成对出现：

```text
some_probe.gd
some_probe.tscn
```

### 运行单个 headless 测试

在仓库根目录执行：

```bash
godot --headless --path game tests/scene_architecture_check.tscn
godot --headless --path game tests/map_glint_probe.tscn
godot --headless --path game tests/map_portal_hint_probe.tscn
```

典型通过输出如下：

```text
SCENE_ARCH PASS
MAP_GLINT PASS checks=81 errors=0
MAP_PORTAL_HINT PASS checks=29 errors=0
```

### 输入测试

```bash
SANGUO_SAVE_ROOT=/tmp/sanguo_gamepad_probe \
  godot --headless --path game tests/gamepad_input_probe.tscn
SANGUO_SAVE_ROOT=/tmp/sanguo_mobile_probe \
  godot --headless --path game tests/mobile_input_probe.tscn
SANGUO_SAVE_ROOT=/tmp/sanguo_ending_probe \
  godot --headless --path game tests/ending_input_probe.tscn
SANGUO_SAVE_ROOT=/tmp/sanguo_title_probe \
  godot --headless --path game tests/title_load_input_probe.tscn
SANGUO_SAVE_ROOT=/tmp/sanguo_camera_probe \
  godot --headless --path game tests/battle_turn_camera_probe.tscn
```

`gamepad_input_probe` 覆盖手柄映射、地图移动向量、菜单/商店/对话导航、战斗光标和小游戏指针；`mobile_input_probe` 覆盖单指、双指、滑动、拖动、返回和前后台恢复；`ending_input_probe` 覆盖结局页手柄 A、触屏点按、键盘兼容和视频等待；`title_load_input_probe` 覆盖九个存档槽检测与标题读档输入；`battle_turn_camera_probe` 覆盖行动镜头与移动跟随。典型输出：

```text
GAMEPAD_INPUT PASS checks=53 errors=0
MOBILE_INPUT PASS checks=68 errors=0
ENDING_INPUT PASS checks=8 errors=0
TITLE_LOAD_INPUT PASS checks=35 errors=0
BATTLE_TURN_CAMERA PASS checks=18 errors=0
```

### 场景结构检查

```bash
godot --headless --path game tests/scene_architecture_check.tscn
```

该测试会编译 `game/app`、`game/core`、`game/features` 下的脚本，加载场景并检查节点脚本、场景实例和 Main UI 组合结构。

### 地图与隐藏物品高光

```bash
godot --headless --path game tests/map_glint_probe.tscn
```

覆盖原版拾取物和隐藏脚本物品，并检查左慈住所、于吉住所、高光显隐和拾取后状态。

### 传送门提示

```bash
godot --headless --path game tests/map_portal_hint_probe.tscn
```

覆盖传送门场景名、悬停文本、提示清除、视口钳制和门光标与提示框的非重叠断言。

### 地图行为与碰撞

```bash
godot --headless --path game tests/map_behavior_probe.tscn
godot --headless --path game tests/map_collision_probe.tscn
godot --headless --path game tests/map_portal_landing_probe.tscn
godot --headless --path game tests/map_portal_edge_probe.tscn
```

### 动画与遮挡

```bash
godot --headless --path game tests/entity_animation_probe.tscn
godot --headless --path game tests/entity_tick_probe.tscn
godot --headless --path game tests/runtime_occlusion_visual_probe.tscn
```

需要窗口截图的视觉测试不能使用 `--headless`。例如：

```bash
SANGUO_ANIMATION_SHOTS=/tmp/sanguo_animation_shots \
godot --path game tests/runtime_animation_visual_probe.tscn
```

### 天气截图验收

`weather_acceptance_probe` 会检查世界地图、户外城镇、街道、室内场景和战斗场景的六种天气，并验证天气层级、天气 HUD、对白层级、战斗命令菜单层级和 GPU 雨粒子。该探针需要实际图形驱动，headless dummy 驱动不会提供可读取的 `SubViewport` 纹理。

macOS 示例：

```bash
SANGUO_WEATHER_ACCEPTANCE_DIR=/tmp/sanguo_weather_acceptance \
GODOT_BRIDGE_PORT=19100 \
godot --path game \
  --scene res://tests/weather_acceptance_probe.tscn \
  --display-driver macos \
  --rendering-method gl_compatibility \
  --resolution 640x480 \
  --disable-vsync
```

验收通过时输出如下：

```text
WEATHER_SHOTS PASS shots=30 failures=0
```

### 战斗与 UI 测试

```bash
godot --headless --path game tests/battle_behavior_probe.tscn
godot --headless --path game tests/battle_result_visual_probe.tscn
godot --headless --path game tests/menu_scene_probe.tscn
godot --headless --path game tests/portrait_hd_probe.tscn
godot --headless --path game tests/tkact_action_probe.tscn
godot --headless --path game tests/battle_fidelity_round2_probe.tscn
godot --headless --path game tests/menu_journal_probe.tscn
godot --headless --path game tests/menu_detail_drag_probe.tscn
godot --headless --path game tests/menu_spacing_probe.tscn
godot --headless --path game tests/menu_open_guard_probe.tscn
```

战斗格子和技能结算可以使用以下探针：

```bash
godot --headless --path game tests/original_logic_probe.tscn
godot --headless --path game tests/weather_trap_damage_probe.tscn
godot --headless --path game tests/weather_state_probe.tscn
godot --headless --path game tests/review_reaction_groups_probe.tscn
godot --headless --path game tests/review_passives_probe.tscn
```

这些探针覆盖随机陷阱与宝物的密度、候选地格、固定陷阱、伤害与状态效果、单格效果互斥、单位触发上限，以及指令技能、反应组和被动技能的结算。

### 宠物系统测试

```bash
godot --headless --path game --scene res://tests/pet_runtime_probe.tscn
godot --headless --path game --scene res://tests/pet_behavior_probe.tscn
SANGUO_SAVE_ROOT=/tmp/sanguo_pet_capture \
  godot --headless --path game --scene res://tests/pet_capture_battle_probe.tscn
SANGUO_SAVE_ROOT=/tmp/sanguo_pet_menu \
  godot --headless --path game --scene res://tests/pet_menu_probe.tscn
SANGUO_SAVE_ROOT=/tmp/sanguo_pet_roster \
  godot --headless --path game --scene res://tests/pet_roster_probe.tscn
```

当前结果依次为 `PET_RUNTIME 129/129`、`PET_BEHAVIOR 38/38`、`PET_CAPTURE_BATTLE 47/47`、`PET_MENU 51/51` 和 `PET_ROSTER 104/104`。

### 隔离存档目录

需要真实 Main、剧情、商店、菜单或战斗状态的测试应使用隔离存档目录：

```bash
SANGUO_SAVE_ROOT=/tmp/sanguo_test_save \
godot --headless --path game tests/story_pilot_probe.tscn
```

常见运行参数如下。

| 变量 | 用途 |
| --- | --- |
| `SANGUO_SAVE_ROOT` | 隔离测试存档和 StoryPilot 输出目录 |
| `SANGUO_SCENE` | 启动时指定场景号 |
| `SANGUO_X`、`SANGUO_Y` | 指定玩家地图坐标 |
| `SANGUO_NO_ENCOUNTER=1` | 禁用随机遇敌，便于视觉和路线测试 |
| `SANGUO_SHOW_HERO=1` | 直接显示主角，跳过召唤前隐藏状态 |
| `SANGUO_BATTLE` | 启动指定战斗调试入口 |
| `SANGUO_MENU` | 启动后打开菜单 |
| `SANGUO_SHOP` | 启动后打开商店 |
| `SANGUO_SHOT` | 保存运行窗口截图 |
| `SANGUO_SHOT_DELAY` | 延迟截图时间 |
| `SANGUO_PLAY` | 使用 PlayScript 按玩家操作计划推进 |
| `SANGUO_KEYS` | 自动按键计划 |
| `SANGUO_INTERACT` | 自动交互实体计划 |
| `SANGUO_CURSOR_AT` | 自动移动地图光标并检查光标块 |
| `SANGUO_TRACE=1` | 打印诊断运行轨迹 |

例如从指定地图位置启动并保存截图：

```bash
SANGUO_SCENE=5 \
SANGUO_X=300 \
SANGUO_Y=300 \
SANGUO_NO_ENCOUNTER=1 \
SANGUO_SHOT=/tmp/yj_room.png \
godot --path game
```

## 版本库与镜像

- **完整历史**：本地 `main`；需要时可同步至 gitee（`https://gitee.com/giteeguguji/tks_re.git`）。
- **GitHub 镜像**：`github`，`git@github.com:xiaojigugu/tks_re.git`。同步采用**只追加、不强推**的提交链；每次同步都会保留远端现有提交。

旧历史里的超大文件使用 Git LFS 保存，提交记录继续留在 Git 历史中。克隆后先运行 `git lfs install`，再运行 `git lfs pull` 获取大文件。
同步脚本会先上传本次提交可达的 LFS 对象，再执行普通快进推送；不使用强推，也不会用树快照替代可恢复的提交历史。

同步 GitHub 用脚本：

```bash
tools/sync_github.sh                    # 安全同步当前已提交树
tools/sync_github.sh "自定义说明"       # 指定同步或快照提交说明
DRY_RUN=1 tools/sync_github.sh          # 预检，不创建提交或推送
tools/tests/sync_github_test.sh         # 验证历史追加、恢复和分叉保护
```

脚本会拒绝脏工作区、检查将要推送的对象体积，并在单次推送超过 GitHub 限制时停止，要求迁移大文件或拆分提交；不会用强推或快照跳过提交记录。
它会将已同步的 tip 记录在本地 `refs/github-snapshot`。恢复旧历史前，需先把超出 GitHub 普通 Git 单文件限制的对象迁移到 LFS，再将本地历史与远端当前 tip 合并，之后即可通过普通快进推送继续同步。

> GitHub 仓库目前是**公开**的，约 1.3GB 游戏素材已在公网。若不宜公开，需在仓库
> Settings 里改成 Private（不影响本地与 gitee）。

## 目录结构

```text
sanguo/
├── README.md                 项目说明
├── sources/                  说明文档使用的截图与演示素材
├── extracted/                本地提取源（不入库）
├── tools/                    开发工具脚本（含 sync_github.sh 镜像同步）
└── game/                     Godot 工程
```

> `extracted/` 是本地提取源，整个目录不入库（原版媒体与数据合计 1.0GB）。
> 游戏运行时读取的是 `game/assets/` 下的副本，克隆后缺少 `extracted/` 不影响运行；
> 需要原始文件时，可用提取脚本从原版安装目录重新生成。

### game 目录

```text
game/
├── project.godot             Godot 4.7 项目配置：autoload、640×480 逻辑视口、GL Compatibility
├── export_presets.cfg        Android arm64 与 iOS Xcode 工程导出预设
├── export/raw_assets/        原始素材打包插件，并在 iOS 导出时替换系统字体资源
│
├── app/                      应用层：组合根与调试入口
│   ├── main/                 Main.tscn / Main.gd —— 唯一组合根，负责挂载地图、UI 与场景切换
│   └── diagnostics/          MainDiagnostics（调试环境变量）、PlayScript（脚本化操作）、
│                             StoryPilot（剧情请求/响应探针）、MainDataChecks（数据自检）
│
├── core/                     核心服务层，多为 autoload 或纯逻辑，不含场景表现
│   ├── assets/               Assets.gd：定位 extracted/ 或 assets/ 下的原始资源，缓存图片、音频、JSON
│   ├── audio/                Audio.tscn：BGM、SFX、语音三路播放
│   ├── data/                 GameData（地图/实体/物品/技能等原版表）、
│   │                         GameSkillCatalog（技能目录）、GameTextParser（文本与颜色标记）
│   ├── save/                 TKSSaveCodec：旧版 sav 只读导入（JSON 为唯一运行存档）
│   └── state/                GameState（运行时状态与存档接口）、CharacterStats / CharacterSkills
│                             （角色属性与技能）、GameSaveRepository（存档读写）、TksRandom（原版随机）
│
├── features/                 玩法与界面，一个子目录一类场景
│   ├── world/map/            地图运行时
│   │   ├── MapScene.tscn    地图基场景：FrameSequence、ClickWalk、背景、实体层、相机、
│   │   │                    气泡、环境特效、天气层与悬停提示
│   │   ├── *.gd / *.tscn    帧序列、点击寻路、气泡、悬停提示、环境粒子、天气叠加、遮挡 shader
│   │   ├── entity/          EntityRoot（实体编排）、EntityRecord（原版记录）、
│   │   │                    EntityAnimator（Cha/Ani 帧动画）、MapEntity.tscn
│   │   └── scenes/          map_000.tscn … map_213.tscn，共 206 张地图场景；
│   │                        每张地图继承基场景，声明自身实体并预关联对应高清背景
│   │
│   ├── battle/               回合制战斗
│   │   ├── BattleScene.tscn 战斗根场景：战场、单位、HUD、指令菜单、结算与开场标题
│   │   ├── *.gd             BattleRules（规则）、BattleAI（敌方决策）、BattleRewards（结算奖励）、
│   │   │                    BattleNavigation、BattleBoardOverlay（棋盘与地格反解）、
│   │   │                    BattleHud、BattleCommandMenu、BattleResultPanel、BattleDamageText（飘字）
│   │   └── components/      单位、HUD、指令按钮、浮字、情报面板、选择弹窗等可复用组件场景
│   │
│   ├── input/                GamepadControls.gd：手柄按键桥、摇杆导航、小游戏虚拟指针
│   │
│   ├── story/script_runtime/ ScriptVM.tscn：原版脚本指令解释器，驱动剧情、传送、奖励与旗标
│   │
│   └── ui/                   界面层
│       ├── *.tscn / *.gd    标题、对话框、主菜单、商店、小游戏、结尾、淡入淡出、指针、浮字
│       ├── TouchControls.tscn / .gd  移动端双指输入、列表滑动、安全区域与前后台状态管理
│       ├── menu/            菜单各页面场景：状态、技能、物品、装备、队伍、存档、系统
│       ├── shop/            商店行与分类按钮
│       ├── minigames/       各小游戏棋盘场景（Type1–Type7、EmptyBoard）
│       └── components/      对话框选项按钮、小游戏棋子与骰子、存档行等基础组件
│
├── art/                      重制版美术
│   ├── hd/                   高清地图背景 000.webp … 213.webp，共 206 张
│   ├── ui/                   标题用水墨图与菜单按钮的常态/悬停态
│   ├── font/                 位图字体（PNG + JSON 度量）、iOS Noto Sans SC 与字体许可
│   └── title_bg.png          标题背景
│
├── assets/                   原版游戏资源（运行时按需读取，均为已解析格式）
│   ├── jvg/                  动画帧：Cha（角色）、Ani（特效）、Aa/Af/Awk/Awt（技能与场景）、
│   │                         wm（界面与标题字形）、Fa（头像）、Mu/Mu2（图标与状态）、MG_*（小游戏）
│   ├── hd/portraits/         4× 头像 WebP：Fa 大/小头像与 Mu 菜单头像
│   ├── hd/equipment/         8× 装备栏图标：武器、防具、饰品
│   ├── hd/skills/            16× 技能槽图标：银、蓝、金、绿四类
│   ├── grp/                  地图底图与 L1 遮挡 / L2 行走层：sc/（场景）、wsc/（世界地图）
│   ├── gxp/                  界面底图（结算页 lm.png、菜单、存档页等）
│   ├── audio/                bgm/、wav/、voice/ 三类音频
│   ├── text/                 原版文本表与 DEFINE 脚本数据
│   ├── data/                 解析后的数据表与 raw/ 原始数据
│   ├── ui/                   图标等界面用图
│   └── video/                片尾视频
│
├── autoload/                 mcp_interaction_server.gd：运行时交互服务，供调试工具驱动游戏
│
├── reference/                参考数据，不参与游戏运行
│   └── data/                 原版 .dat 原始字节副本，供测试与字段核对使用
│
└── tests/                    回归测试
    ├── *.gd / *.tscn         238 个探针脚本、236 个测试场景，覆盖地图、实体、战斗、存档、UI 与输入
    ├── fixtures/             基准数据（UI 快照哈希、字体度量等）
    └── baseline/             基线输出
```

阅读顺序建议：先看 `app/main/Main.gd` 了解组合根如何挂载场景，再看
`features/world/map/MapScene.gd` 与 `features/battle/BattleScene.gd` 两条主玩法线，
数据来源统一在 `core/data/GameData.gd` 与 `core/state/GameState.gd`。输入桥接分别看
`features/input/GamepadControls.gd`（手柄）与 `features/ui/TouchControls.gd`（触屏）。

## 开发优先级

1. 继续对照原版非宠物技能与武器攻击特效的 JVG 帧和战斗表现。
2. iOS 真机冒烟已通过（iPad Pro 10.5 / iPadOS 17.7.10）；继续完成量化性能、长时间运行和完整剧情验收。
3. 在 Android 真机验收性能、音频、安全区域和完整剧情流程。
4. 完成 Xbox / PlayStation / Switch Pro 手柄真机验收，确认摇杆死区、扳机和小游戏指针手感。
5. 持续运行完整剧情路线，补齐剩余原版行为差异。
