# 大地图遭遇战复刻端实现审查

日期：2026-12-08

## 审查范围

依据 `world_map_encounter_audit_20261208.md` 的原版数据与函数实证，审查以下复刻链路：

- `MapScene._update_encounters`：遇敌区判定、概率、冷却。
- `MapScene._encounter_evasion_flags`：避敌装备。
- `BattleScene.open`、`BattleScene._create_units`：平均等级、敌人数、初始敌人生成。
- `BattleScene._add_reinforcement`：增援生成。
- `BattleRules.enemy_slot_limit`、`enemy_level_range`、`random_encounter_level`。
- `CombatStats.scaled_enemy_stats`：敌方等级成长、power、被动/抗性。

## 结论

主链路与原版方向一致：

- `encounter_background` 的非零值被用作 `d62` 平均等级标志，与原版 `4084E0 → 40EB10 → 436BD4 → 4307CC` 一致。
- `enemy_id + 35` 取 WarPC 模板，与原版 `4307CC` 一致。
- `enemy_level_range` 的 `lo == 0` fallback、动态平均展开、固定/随机等级分支，与原版 `430578` 一致。
- `enemy_slot_limit` 的 30%/70% 分支和 `1..1.5n` / `3..2n` 结果，与原版 `430C07` 一致。
- 遇敌概率的 100/140/200 掷骰范围、冷却重置和 `+30%/+50%` 冷却延长，与原版 `4084E0` 一致。
- `scaled_enemy_stats` 的逐级成长和 power 倍率，与原版 `4302D8` 的已核对公式一致。

但发现以下差异。

## 已确认差异

### R1 高：宠物被算进队伍平均等级和敌人数（按设计保留）

代码：

- `game/features/battle/BattleScene.gd:432-442` 把出战宠物追加进 `allies`。
- `game/features/battle/BattleScene.gd:450-470` 按参战队伍加宠物计算平均等级。
- `game/features/battle/BattleScene.gd:474-475` 用参战队伍加宠物的人数调 `enemy_slot_limit`。

原版：

- `4307CC` 只对 `DAT_009537da` 的参战队伍槽求和/计数；原版没有宠物系统。
- `430C07` 的敌槽前缀使用参战队伍人数，不使用额外召唤/宠物。

影响：

- 宠物存在且存活时，会改变动态区的敌方等级中心。
- 宠物会改变 `flags & 4` 战编的敌人数上限。
- `_encounter_level_basis` 还会被 `_add_reinforcement` 复用，因此宠物会继续影响增援等级。

示例：六名 20 级队员加一只 1 级宠物，原版平均为 20；复刻变成 `(120 + 1) / 7 = 17`，动态敌人会偏低约 3 级。宠物为 60 级时则会反向抬高。

处理：按用户确认，宠物继续计入平均等级和敌人数；本次不修改 R1 的宠物口径。R3 只修正“放置失败导致参战队员被排除”，不改变宠物参与规则。

### R2 高：增援没有应用低等级修正（已修复）

代码：

- 初始敌人在 `game/features/battle/BattleScene.gd:463-464` 调用了 `BattleRules.random_encounter_level`。
- 增援原实现（修复前 `game/features/battle/BattleScene.gd:5271-5277`）只做 `enemy_level_range` 和随机等级，没有调用 `random_encounter_level`。

原版：

- `444FD4` 生成增援后调用 `430578 → 4302D8`。
- `4302D8` 在随机遭遇标志 `9DF894` 置位、首位队员等级 < 6 时仍会下调等级。

影响：

- 主角低等级（<6）时，初始敌人会被下调，但同一场战斗的增援不会，形成同场等级不一致。
- 主角 ≥6 时差异不出现；因此现有高等级测试容易漏掉。

建议：

- 在 `_add_reinforcement` 随机出 `level` 后，补与初始敌人相同的 `_random_encounter` 修正。

已修复：`BattleScene.gd:5295-5300` 现在对增援应用 `random_encounter_level`，使用首位参战队员等级与 `_encounter_leader_level`。

### R3 中：平均等级按“已放置的 allies”计算，而不是参战名单（已修复）

代码：

- `game/features/battle/BattleScene.gd:403-417` 逐个放置队员；无法放置时直接 `continue`。
- 平均等级原实现（修复前）随后只遍历已加入 `allies` 的成员（`:441-445`）。

原版：

- `4307CC` 先把参战队伍复制并计算平均等级。
- `431428` 之后才做坐标放置；平均等级不因某个队员暂时放不下而剔除。

影响：

- 极端拥挤/非法坐标下，复刻会把无法放置的队员从平均值和敌人数中排除，原版仍计入。
- 与 R1 同一处修复最合适：先由参战名单计算，再处理放置。

已修复：`BattleScene.gd:403-470` 先由 `party_slots` 生成 `party_levels`，平均等级和敌人数使用该名单；出战宠物按 R1 的设计继续计入。`_encounter_leader_level` 保存首位参战队员等级，供初始敌人和增援共用。

## 待核差异

### R4 中：`moving` 条件比原版 `busy` 位更宽

代码：

- `game/features/world/map/MapScene.gd:2672-2673` 使用：
  `record.busy or manual_moving or move_target_active or walk_in_progress() or _player_moved_this_tick`。

原版：

- `4084E0` 冷却递减只检查 `DAT_008242e0 + 8` 的 `0x10` 位，即实体 busy 位。

影响：

- 如果 `move_target_active` / `walk_in_progress` / `_player_moved_this_tick` 在 busy 位为 0 时仍为真，复刻会比原版多消耗遇敌冷却。
- 目前没有运行时对照确认这些标志是否总与 busy 同步，先列为待核。

### R5 低：避敌装备扫描了全部装备槽

代码：

- `game/features/world/map/MapScene.gd:2731-2738` 遍历角色的全部 `equipment`。

原版：

- `41F784` 只读取每个队员的两个饰品槽（`00757f96/00757f98`），OR 到 `755C80`。

影响：

- 当前数据中 `extra_flags` 只出现在 540/541/542/543/548/549 等戒指，且都是饰品，所以现有行为没有差异。
- 若未来武器/防具也写入 `extra_flags`，复刻会把非饰品效果误算入遇敌标志。

建议：

- 与 `BattleRewards._party_accessory_flags` 一致，只扫描装备数组的饰品槽（2、3）。

### R6 中：飘浮 `334` 的 10% 闪避进入了面板，原版 `422794/422BBC` 未证明

代码：

- `game/core/data/GameSkillCatalog.gd` 把 334 映射为 `float_move` + `eva_pct: 10`（来自 TKT 文本）。
- `game/core/data/CombatStats.gd:84-91` 将该 `eva_pct` 加到敌方面板闪避。

原版：

- `422794` 对 `passive2` 的 type 3 只增加移动值和 `+0x4c/0x4e/0x50` 标志，没有 `+0x24` 闪避字段。
- `422BBC` 的 type 3 同样不写 `+0x24`。

影响：

- 僵尸/僵尸兵等 `passive2=334` 的模板会在复刻面板上多 10% 闪避；如果原版是在命中/伤害阶段用飘浮标志另行处理，则复刻可能重复或位置错误。
- TKT 文本写“闪避值增加 10%”，但静态函数证据不足以确认它应写入 WarPC 面板；列为待核，不直接改动。

## 已对齐项

- `BattleScene.gd:227-231`：`encounter_background != 0` 作为平均等级标志。
- `BattleRules.gd:50-69`：`must_chars` 的有符号字节匹配。
- `BattleRules.gd:72-76`：敌槽前缀公式。
- `BattleRules.gd:79-104`：等级范围与低等级修正。
- `MapScene.gd:2663-2713`：避敌 4/2/1 分支、100/140/200 掷骰、冷却重置。
- `BattleScene.gd:699-702`：`enemy_id + 35` 与 `scaled_enemy_stats`。
- `CombatStats.gd:5-110`：等级成长、power、敌槽 2/3 的技能加成与抗性。

## 建议修复顺序

R1 已按宠物系统设计保留；R2、R3 已修复。

后续可选：

1. R5：避敌扫描限制到饰品槽（当前数据无行为差异）。
2. R4/R6：先用原版实机或更完整的动态调用证据复核，再改。

本次已修改 `BattleScene.gd`；本机没有 `godot` 可执行文件，未运行现有探针。

## 2026-12-11 遇敌区启停复核

大地图 170 个 `type=16` 遇敌区并不是同时启用；`409618` 只对 `flags & 1`
的实体调用 `4084E0`，其余由世界图脚本实体按等级段启用/停用：

| 主角等级段 | 活动区数 | 代表变化 |
| --- | ---: | --- |
| 1 | 51 | 基础区 1660–1746 等；象区 `1733` 活动 |
| 11 | 49 | 1660–1735 停用，1889/1891 等活动 |
| 21 | 51 | 1891 停用，1890/1892/1903/1904 等活动 |
| 36 | 51 | 1846/1865/1867 等高级区活动 |

象兵并非固定只在一个区域出现，而是随等级段换区：

| 战编 | 遇敌区 | 概率 | 等级段 |
| ---: | ---: | ---: | --- |
| 195 | 1733 | 10% | 主角 1–10 级 |
| 196 | 1891 | 25% | 主角 11–20 级 |
| 197 | 1892 | 25% | 主角 21 级以上，固定 Lv21–25 |

`1900` 与 `1912` 的概率为 0，实际关闭。`1762`、`1878` 在所有 DEFINE 中
都没有 `Enable` 引用，属于原版数据里的永久停用区，不应为了“看起来有敌人”
强行打开。对应回归：

- `game/tests/map_encounter_zone_activation_probe.gd`：三等级段、象区启停与关闭区。
- `game/tests/map_encounter_groups_probe.gd`：1733/1891/1892 的象兵概率与战编选择。

以上探针已在 2026-12-11 用 `/Applications/Godot.app/Contents/MacOS/Godot --headless`
运行通过。
