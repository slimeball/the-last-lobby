# 阶段 2：探险 / 战斗 / 1F

## 范围
- 组队（team.json）：队员人数上限 `max_members.f1`，补给按格计入背包（`backpack_slots`，制作 backpack 后扩容），出发即离岗，仍计人口、占床，不吃基地口粮。
- 1F 地图（data/maps/f1.json，4×3，缺格 = 墙）：房间状态 unknown / cleared / fortified / locked / boss / safe_room；地图按钮显示状态图标。
- 移动消耗（move_cost small/large，large 以含主角人数 ≥ large_team_size 判定），无补给时全员 -no_supply_damage。
- 房间事件、战利品堆（拿取/全拿/丢弃，key 物品进 key_items）、剧情碎片拾取、武器/护甲拾取。
- 加固（fortify.json，费用从基地扣）、安全屋回血、原路撤回。§4.3 扩建与发电机 Lv2/Lv3 按 requires 显示升级按钮。
- 实时战斗：主角点武器攻击（冷却条），队员自动攻击；Lv3 手枪消耗共享弹药，弹药耗尽按 config.team_out_of_ammo / team.json fallback_weapon 处理。
- 敌人特性：on_death team_damage、on_hit hero_cooldown_add、summon、phase2（间隔/回血）。
- 1F Boss（§8）：击杀置 flag `boss_<id>_dead`。
- 团灭：背包清空、主角 HP = config 值、key_items 保留、存活队员返回、HP≤0 队员死亡（人口立即减少）。
- 拳头是否占格读 team.json `fist_uses_slot`；装备/卸下/护甲切换 UI。
- 存档：expedition 整体（地图状态、加固房间、队伍、背包、剧情、战斗、计划）往返。

## 运行
- 全部测试：`tests/run_all.sh`（导入 → 主场景 300 帧无脚本错误 → tests/run_tests.gd）。
- 节奏：tests/out/pacing.md / pacing.json（seed 12345，官方数据）。超过 20 分钟到 P2 或 1F Boss 卡关 > 5 分钟即 FAIL。
- 截图：`xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tests/screenshot.gd`，输出 docs/shot_*.png（含 explore_prepare / combat / explore_room）。

## 当前节奏（seed 12345）
P1 1.5 min / 人口 0；P2 8.2 / 3；P3 14.5 / 5；F1 Boss 14.8 / 5；F1 全清 19.1 / 6（11/12 房间，楼梯除外），6 趟、0 团灭，最长停滞 9 s。

## 缺口 / 标注默认值（待设计确认）
- 基地主角回血 1 HP/tick（DEFAULT_BASE_HERO_REGEN_PER_TICK，代码默认值）。
- 加固费用从基地扣；探险中弹药/电池/药品从背包扣，每单位占 1 格。
- large 移动消耗人数含主角；队员 HP 每次出发重置；队员名称为通用“队员 N”。
- 战斗无逃跑；敌人目标均匀随机（含主角）；基地敲门事件战斗仅主角参与。
- 膨胀者死亡爆炸可导致团灭。
- 2F 楼梯（需 card_blue）在阶段 3 前封锁。

## 评审修复（g-4）与设计数据更新
- 首领死亡爆炸改为先判胜利（清空房间、拿关键道具），再结算爆炸；胜利后的爆炸和非致死爆炸（`on_death.non_lethal`）不会把任何人打到 1 HP 以下。
- 队员出发时记录原岗位，回来时恢复；阵亡队员不恢复。
- `damage_all` 与 `_enemy_attack` 共用 `_remove_member_timer`。
- 背包按 `team.stack_per_slot` 堆叠计格。
- 基地主角回血读 `team.hero_base_regen_per_tick`；移动消耗人数是否含主角读 `move_cost.counts_hero`；设防扣费来源读 `fortify.cost_source`。
- `member_full_heal_on_depart`：队员只在出发时新建，本来就是满血，所以 false 的含义（保留上次探险结束时的 HP？）需要设计确认。
- 回归测试：tests/run_tests.gd 的 test_review_fixes、test_designer_stack_rules。
- 最新节奏（seed 12345）：P1 1.5 / P2 8.2 / P3 14.5 / 1F 首领 15.2 / 1F 全清 15.2 分钟（首领战中阵亡 1 名队员，人口 4）。
