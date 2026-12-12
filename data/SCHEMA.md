# data/ 数据约定（SCHEMA）

**所有者：g-1（策划）。** 除 `dev_fallback.json` 外，本目录文件都是从 `/workspace/escape-design/data/` 原样复制的，开发不改。数值只改 JSON，不改代码。
加载器：`scripts/autoload/data_db.gd`。文件缺失不会报错（记在 `DataDB.missing`）；缺键时代码用保守默认值。

## 通用约定
- 数组表每行必须有唯一 `id`（英文 snake_case），`name` 为中文显示名。
- 花费/产出/掉落一律是 `{资源id: 数量}` 字典，资源 id 见 resources.json。
- 所有“每 tick”数值按 `config.tick_seconds` 结算；其余时间单位是秒。
- 条件字典（buildings.unlock、generator.levels[].requires）支持的键：`generator_level`, `population`, `ever_had`, `event_seen`, `built`, `item`, `fortified`, `room`+`cleared`。多个键同时满足才算。

## 文件
| 文件 | 形状 | 关键字段 |
|---|---|---|
| config.json | 对象 | tick_seconds, debug_tick_seconds, offline_progress, combat_mode, on_team_wipe{lose_backpack, hero_hp, dead_members_permanent, save_continues}, base_upkeep_per_survivor_per_tick{food,water}, starvation{leave_interval_seconds}, survivor_arrival{min_seconds,max_seconds,min_generator_state}, base_event_check_seconds{min,max,min_population}, team_out_of_ammo ("melee"/"stop") |
| resources.json | 数组 | id, name, cap（普通资源）；`key_item: true` 表示关键道具：不占上限、存在 GameState.key_items、不进探险背包、全灭不丢 |
| buildings.json | 数组 | id, name, unlock{条件}, cost{}, growth（第 n 座价格 = round(cost × growth^n)，缺省 1）, max, max_bonus_from{房间id: 加几座}, effect{pop_cap / all_caps / enable_job / enable:"crafting" / raid_loss_reduction} |
| jobs.json | 数组 | id, name, default（拾荒者）, requires（建筑 id）/ requires_fortified（房间 id）, produce{}, consume{}（每人每 tick）, multiplier_from{房间id: 倍率}, modes[{id, produce, consume, requires_fortified}]（技工）, effect{raid_loss_reduction 每人} |
| generator.json | 对象 | states[5 档名], decay_seconds, refuel{cost, cooldown, raise}, mechanic_auto{keep_state, cost_per_60s}, levels[{level, cost, requires{条件}, unlocks[]}]（Lv1 = 启动） |
| events.json | 数组 | id, type(base/room), text, min_population, stage("P3"…), effect{}, choices[{text, cost, result, effect, chance{p,…}, random[{p,…}], risk{p, trigger}}], timeout + timeout_result。结果键：population, loot{}, lose_pct{}, death_chance, combat[敌人id], team_damage |
| lore.json | 对象 | intro, fragments[{id, text}]（15 条）, ending{text, teaser}。文案和数值分开 |
| crafting.json | 数组 | id, name, cost, once, gives{资源/关键道具}, gives_weapon, gives_armor, effect{backpack_slots, team_level}, requires_fortified, requires_cleared |
| fortify.json | 对象 | cost（设防花费）, effects{房间id: {bed_max / job_multiplier / unlock / unlock_job / raid_loss_reduction / caps{}}} |
| team.json | 对象 | hero_weapon_slots, meds_heal, meds_cooldown, levels[{level, weapon, hp, fallback_weapon}], max_members{f1,f2,b1}, backpack_slots, move_cost{small, large_team_size, large}, no_supply_damage_per_move, unlock{population, item} |
| weapons.json / armors.json / enemies.json | 数组 | 武器 damage, cooldown, stun, uses{}；护甲 max_hp；敌人 floor, hp, damage, interval, boss, on_death{} 等 |
| maps/f1.json, f2.json, b1.json | 对象 | id, name, grid[4,3], entry, rooms[{id, name, pos[x,y]（缺位置 = 墙）, enemies[], loot{}, lore, event, lock{item, generator_level}, exit_to, fortify, boss, safe_room, base, weapon, armor, repair, ending}] |

## dev_fallback.json（g-2 的临时占位，不是策划数据）
只有策划文件缺这些键时才会读：`config.actions.search_lobby{gain, cooldown}`（搜索大厅产量/冷却），`config.generator_start_state`（启动后的档位），以及 `text.*`（幸存者到来背景句、系统提示文案、阶段提示）。
读取顺序：`DataDB.cfg(key)` = config.json → dev_fallback.config；`DataDB.text(key)` = lore.json 顶层 → dev_fallback.text。g-1 把这些键补进 config.json / lore.json 后，整个文件可以删掉。
