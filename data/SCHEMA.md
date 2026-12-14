# data/ 数据约定（SCHEMA）

**所有者：g-1（策划）。** 本目录下除本文件外的文件都是从 `/workspace/escape-design/data/` 原样复制的，开发不改。数值只改 JSON，不改代码。
加载器：`scripts/autoload/data_db.gd`。文件缺失不会报错（记在 `DataDB.missing`）；缺键时代码用保守默认值。

## 通用约定
- 数组表每行必须有唯一 `id`（英文 snake_case），`name` 为中文显示名。
- 花费/产出/掉落一律是 `{资源id: 数量}` 字典，资源 id 见 resources.json。
- 所有“每 tick”数值按 `config.tick_seconds` 结算；其余时间单位是秒。
- 条件字典（buildings.unlock、generator.levels[].requires）支持的键：`generator_level`, `population`, `ever_had`, `event_seen`, `built`, `item`, `fortified`, `room`+`cleared`。多个键同时满足才算。

## 文件
| 文件 | 形状 | 关键字段 |
|---|---|---|
| config.json | 对象 | tick_seconds, debug_tick_seconds, offline_progress, combat_mode, on_team_wipe{lose_backpack, hero_hp, dead_members_permanent, save_continues, keep_key_items, surviving_members_return}, base_upkeep_per_survivor_per_tick{food,water}, starvation{leave_interval_seconds}, survivor_arrival{min_seconds,max_seconds,min_generator_state}, base_event_check_seconds{min,max,min_population}, team_out_of_ammo ("melee"/"stop"), actions.search_lobby{gain, cooldown}, generator_start_state（启动后的档位下标，1 = 微弱）, generator_unlock_searches（搜索几次后出现启动发电机按钮）, price_rounding ("ceil"/"floor"/"round"，建筑第 n 座价格 = 取整(首次花费 × growth^n)) |
| resources.json | 数组 | id, name, cap（普通资源）, start（开局数量，缺省 0；food/water = 40）；`key_item: true` 表示关键道具：不占上限、存在 GameState.key_items、不进探险背包、全灭不丢 |
| buildings.json | 数组 | id, name, unlock{条件}, cost{}, growth（第 n 座价格 = round(cost × growth^n)，缺省 1）, max, max_bonus_from{房间id: 加几座}, effect{pop_cap / all_caps（每座给全部资源上限加多少；cap_overrides{资源: 每座增加} 可对个别资源改这个数，储物柜 meds +5、battery +2） / enable_job / enable:"crafting" / raid_loss_reduction} |
| jobs.json | 数组 | id, name, default（拾荒者）, requires（建筑 id）/ requires_fortified（房间 id）, produce{}, consume{}（每人每 tick）, multiplier_from{房间id: 倍率}, modes[{id, produce, consume, requires_fortified}]（技工）, effect{raid_loss_reduction 每人} |
| generator.json | 对象 | states[5 档名], decay_seconds, refuel{cost, cooldown, raise}, mechanic_auto{keep_state, cost_per_60s}, levels[{level, cost, requires{条件}, unlocks[]}]（Lv1 = 启动） |
| events.json | 数组 | id, type(base/room), text, min_population, stage("P3"…), effect{}, choices[{text, cost, result, effect, chance{p,…}, random[{p,…}], risk{p, trigger}}], timeout + timeout_result。结果键：population, loot{}, lose_pct{}, death_chance, combat[敌人id], team_damage |
| lore.json | 对象 | intro, fragments[{id, text}]（15 条）, ending{text, teaser}，以及系统文案键：search_lobby, generator_unlock, generator_start, refuel, generator_decay（{state}）, generator_maintained, starve_leave, no_bed, survivor_dies, raid_loss（{loss}）, combat_stub, stage_P1..P3, arrival[6 句]。文案和数值分开 |
| crafting.json | 数组 | id, name, cost, once, gives{资源/关键道具}, gives_weapon, gives_armor, effect{backpack_slots, team_level}, requires_fortified, requires_cleared |
| fortify.json | 对象 | cost（设防花费）, effects{房间id: {unlock / unlock_job / raid_loss_reduction / caps{}}} |
| team.json | 对象 | hero_weapon_slots, meds_heal, meds_cooldown, levels[{level, weapon, hp, fallback_weapon}], max_members{f1,f2,b1}, backpack_slots, move_cost{small, large_team_size, large}, no_supply_damage_per_move, unlock{population, item} |
| weapons.json / armors.json / enemies.json | 数组 | 武器 damage, cooldown, stun, uses{}；护甲 max_hp；敌人 floor, hp, damage, interval, boss, on_death{} 等 |
| maps/f1.json, f2.json, b1.json | 对象 | id, name, grid[4,3], entry, rooms[{id, name, pos[x,y]（缺位置 = 墙）, enemies[], loot{}, lore, event, lock{item, generator_level}, exit_to, fortify, boss, safe_room, base, weapon, armor, repair, ending}] |

## 缺键处理
`DataDB.cfg(key)` 只读 config.json，`DataDB.text(key)` 只读 lore.json。缺键时用保守默认值（文案直接显示键名），并记入 `DataDB.missing_keys`；测试会在这个列表非空时报失败。


## 阶段 2 使用的字段
- team.json：levels[]（hp、weapon、fallback_weapon）、max_members{f1}、backpack_slots、move_cost{small,large}、large_team_size、no_supply_damage、unlock{population, key}、ammo_shared、fist_uses_slot。
- enemies.json：hp、damage、interval、on_death{team_damage}、on_hit{hero_cooldown_add}、summon、phase2{hp_below, interval, regen}。
- maps/*.json：rooms[]（id、x、y、type: base/safe_room/boss、enemies、loot、key loot、lore、weapon/armor、events、lock 条件、exit_to）。
- fortify.json：cost、effects。
- config.json：team_out_of_ammo、wipe{lose_backpack, hero_hp}、surviving_members_return、price_rounding、cap_overrides、generator_unlock_searches、arrival 区间。
- 存档 expedition：active、floor、room、maps{floor:{room:{visited,cleared,looted,event_done,pile}}}、fortified、team[{name,hp,max_hp}]、backpack、backpack_slots、team_level、combat、pending_event、plan{members,supplies}、hero{hp,armor,owned_armors,weapons,owned_weapons}。

## 评审修复与新数据（阶段 2 后续）
- team.json：`stack_per_slot`（每种资源一格容量，未列出的按 1）、`member_full_heal_on_depart`、`hero_base_regen_per_tick`、`move_cost.counts_hero`。
- enemies.json：`on_death.non_lethal`（爆炸最低把人打到 1 HP）；死亡爆炸在胜利判定之后结算，胜利后的爆炸一律不致死。
- fortify.json：`cost_source`（base / backpack）。
- config.json：`combat.allow_flee`、`combat.enemy_targeting`、`combat.base_event_combat`。
- 存档：队员增加 `job`（出发前的岗位，回来时恢复）。

## 计时、队员持久化与可选门槛
- team.json：`move_seconds`（每步实时行进秒数，带进度条；缺省 0 = 瞬间）、`room_search_seconds`（进入未清空且无敌人的房间、或战斗胜利后，搜索多少秒才清空并发放物品；缺省 0）、`member_full_heal_on_depart`（false 时队员保留上次的 HP）、`member_base_regen_per_tick`（在基地的队员每个 tick 回血；缺省 0）。
- 存档：`expedition.roster`（每个幸存者一个实体 {id, name, hp, max_hp}）、`roster_seq`、`walk`、`search`。
- 房间锁门：lock 是条件字典（如 generator_level: 2），提示文字在房间的 lock_text。旧写法把 text 放在 lock 里，仍然忽略，只作兼容。
- 可选门槛（当前数据没有，没写就不限制）：`fortify.requires` / 房间 `fortify_requires`（与其他条件同格式）、`fortify.requires_resources` / 房间 `fortify_requires_resources`（基地至少要有这么多，不消耗）。首领房门用房间 `lock`。
- 可选节奏：`config.pacing.p3_to_f1_clear_min_minutes`（P3 → 1 楼清空的下限分钟数；没有时测试默认 10）。

## 设计数据更新（2026-12-13）
- generator.json：Lv2 费用 30 废料 + 10 零件，仍需储藏室设防。
- maps/f1.json：保安室 lock 为 generator_level 2，提示文字 lock_text。
- team.move_seconds、team.room_search_seconds（有敌人的房间战斗胜利后同样搜索）、team.member_full_heal_on_depart、team.member_base_regen_per_tick。

## 门锁 crafted 条件与节奏阈值（可选）
- 房间 lock 可选条件：crafted_any: [配方 id]（任一做过即满足）、crafted_all: [配方 id]（全部做过才满足）。与 lock 里其他条件按 AND 组合。提示文字仍是房间的 lock_text。当前 f1 保安室：crafted_any [team_lv2]。
- config.pacing 可选：f1_min_minutes（P3 → 1 楼清空下限，测试默认 7；当前数据为 8）、p2_max_minutes（默认 20）、boss_stall_max_seconds 或 max_stall_seconds（默认 300；当前数据为 max_stall_seconds 300）。

## 搜索时长
- team.search_seconds_per_loot_slot（当前 10）：房间搜索时长 = team.room_search_seconds + search_seconds_per_loot_slot × 房间 loot 占用格数（按 team.stack_per_slot 计算，含关键道具所占格）。
- 解释（待策划确认）：搜索时长只在房间第一次被搜索（清空）时计算并等待；之后回到该房间捡地上剩下的物资是即时的，不会再次搜索。


## 阶段 3 新增 / 解释
- rooms[].exit_to：跨楼层连接（双向，两端各写一次）。目标楼层必须在 Expedition.STAGE_FLOORS（f1/f2/b1）里。
- rooms[].ending: true：这个房间清空时设置 flags.ending_room_cleared。P6 = ending_room_cleared 且 radio_fixed。
- generator.levels[].unlocks: ["radio"] 会设置 flags.unlock_radio，打开“修理无线电”（需要关键道具 radio_part；数据里没有花费）。
- team.max_members[floor]：按 expedition.plan.floor（目标楼层，缺省为能到达的最深层）取值。
- expedition.floor：当前所在楼层，跨楼层时更新。expedition.plan.floor：目标楼层。都会存档。
- flags.ending_dismissed：结局面板上点了“继续”。
- lore.ending.text / lore.ending.teaser：结局面板文本。
- config.pacing.f2_min_minutes / b1_min_minutes：2F 自身（1F 清空 → 2F 清空）、B1 自身（2F 清空 → B1 清空）的下限，单位分钟。max_stall_seconds：P3 之后到结局之前，两次“进展”（清空新房间、击败首领、发电机升级、修好无线电）之间的最长间隔。



## 阶段 3 修订（策划回复后）
- generator.json radio_repair: {cost, requires, consumes}：修无线电的花费 / 门槛 / 是否消耗。cost 里的 radio_part 是关键道具（key_items）。修好设 flags.radio_repaired。
- config.ending.requires: [flag...]：这些 flag 全为真即 P6。首领死亡设 boss_<敌人id>_dead，另外 requires 里的 boss_X_dead 若 X 是敌人 id 的结尾（_X）也一并设上。
- config.expedition_start: {from, entries, supply_cost}：entries 里的房间 id = 固定出发点；"stair_or_elevator_room_cleared" = 所有已清空、带 exit_to 的房间。supply_cost "normal" = 与从大厅出发相同。
- expedition.plan.start：选择的出发房间（空 = 大厅）；无效时按大厅处理。旧存档没有这个字段。
- 已删除：flags.radio_fixed（迁移为 radio_repaired）、flags.ending_room_cleared、rooms[].ending（现在不读，保留在数据里无影响）。
- 已确认：楼梯 / 电梯（带 exit_to、没有 loot / event 的房间）进门即清空；rooms[].repair 只是描述。
- loot 里的 battery / meds / radio_part 和 team.*_base_regen_per_tick、crafting 的 chem 都是普通数据字段，代码不写死。


## 阶段 3 再修订（策划第二次回复）
- config.ending.requires = ["boss_subject_zero_dead", "radio_repaired"]。首领死亡只设 boss_<敌人 id>_dead（精确匹配，不做后缀匹配）。
- 旧存档迁移：radio_fixed → radio_repaired；boss_zero_dead → boss_subject_zero_dead；ending_room_cleared → boss_subject_zero_dead。
- config.pacing.b1_min_minutes = 9（测试从数据读取）。


## 阶段 5：大地图（design §6.2，config.world_map）
- `world_map.size` [W,H]、`room_block`、`corridor_width`：地图由 maps/*.json 的 rooms[].pos 自动生成。房间 (cx,cy) 占 x = cx×(block+corridor) … +block-1（y 同理），中心格 = 房间节点；网格上相邻的房间之间是一格宽的走廊（在两块之间的中线上）。没有新的地图数据文件。
- `reveal_radius`：队伍周围切比雪夫半径内的格子永久点亮（存档 expedition.fog[floor]，W×H 的 "0/1" 字符串）。
- `tile_seconds`：每走一格的模拟时间（替代 team.move_seconds；受暂停 / 倍速影响）。策划补充后为 2。
- `tiles_per_supply_step`：每走这么多格扣一次 team.move_cost（按队伍人数取 small / large）。
- `no_supply_damage_per_supply_step`：补给不够时那一次全员扣的 HP（替代 team.no_supply_damage_per_move）。
- `show_return_cost`：界面一直显示回程格数和消耗（不够时红字）。
- `safe_room_teleport`：false = 安全屋只回血，不能传送回大厅。
- `caches` {per_floor, search_seconds, loot_table[]}：每层在走廊格上放 per_floor 个散点（种类 box / body / cabinet），位置、种类、物资由 expedition.world_seed + 楼层 id 决定，生成后存进 expedition.caches[floor]（含 opened、pile）。`caches.pickup` = "auto_overflow_on_ground"：搜完直接进背包，放不下的留在散点的 pile 里，之后可以捡。
- `on_starve_wipe` {lose_backpack, all_members_die, hero_hp, keep_key_items}：补给耗尽、在走路扣血时主角倒下才用这条；战斗里倒下仍用 on_team_wipe。
- 结算点：大厅（走进大厅那块的任意一格自动结算）+ bank_rooms() 里的已清空电梯中心格（站在上面点“在这里结算”，或“返回”走到时自动结算）。
- `home_points` ["f1_lobby", "cleared_elevator"]：结算点（回家点），bank_rooms() 总是读它。写法同 expedition_start.entries：房间 id、"cleared_elevator"、"stair_or_elevator_room_cleared" / "cleared_stairs_or_elevator"。只算大厅就写 ["f1_lobby"]；没写时只有大厅算。楼梯现在不算结算点。
- `floor_change_tiles` 1：上下楼是一步相邻，算 1 格。`start_reveal_radius` 2：出发点周围一开始点亮的半径（出发时按 reveal_radius 点亮，数值相同）。
- `expedition_start.entries` 里的 "cleared_elevator"：已清空、带 exit_to、id 含 elevator 的房间可以作出发点。
- 存档新增 expedition 字段：pos [x,y]、fog、caches、tiles（本趟走过的格数）、walk {path:[[floor,x,y]...], t, dur, then, home}、resume（被战斗打断的行进）、world_seed、stats（trips / trips_returned / trips_wiped / trips_starved / trips_out_of_supply / member_deaths / home_food_sum / home_food_min / home_water_sum / home_water_min）、trip_starved；房间状态新增 defeated（敌人已打完、还没搜索）。
- 旧存档（没有 fog 字段）：走过的房间中心周围点亮，当前队伍放在当前房间中心格，旧的 walk {to} 转成走向该房间中心的格子路径，散点按种子补生成。
- `config.objectives`、`time_controls` 见阶段 4。

## 阶段 6：玩家试玩反馈（2026-12-14）
- 计时键（策划改值，代码只读）：`world_map.tile_seconds` 0.5（原 2）、`world_map.caches.search_seconds` 1（原 5）、`team.move_seconds` 0.5（原 8）、`team.room_search_seconds` 1（原 15）、`team.search_seconds_per_loot_slot` 0.5（原 10）。
- `world_map.path_cancel` ["click_other_tile", "any_wasd_or_arrow"]：行进中点别的格子，从当前这一步走完后改道；包含 any_wasd_or_arrow 时，方向键 / WASD 取消剩余路径并只走一格。缺省按两项都开。
- `world_map.remains`：团灭 / 饿死时在倒下的格子留下"遗骸"（地图标记 team_remains / team_remains_looted，音效 cache_open）。
  - `on_any_wipe` true：任何团灭都留；背包是空的不留（代码假设）。`drops` "whole_backpack"、`at` "wipe_tile"、`marker` "remains" 目前只有这一种写法。
  - `pickup_seconds`：站在遗骸格上点“取回遗骸”的读条秒数；一次取走背包装得下的全部，装不下的留在遗骸里（可再取）。
  - `per_floor_max`：每层最多几处；`replace_older` true 时新的顶掉旧的，false 时新的并入旧的那一处（代码假设）。
  - `members_revive` false：队员死了就是死了，取回遗骸只拿东西。
- `expedition_packing.default_carry` "round_trip_x<倍数>"：出发准备的默认携带量 = 目标楼层最远房间中心往返的步数 × 每步消耗（按队伍人数）× 倍数，向上取整。手动改过某项补给后，该趟不再自动覆盖（plan.auto=false；回家后恢复 true）。
- `expedition_packing.warn_if_base_below_upkeep_seconds` 300：带走后仓库剩的食物 / 净水，不够留守的人撑这么多秒时在出发按钮上方警告。
- 存档新增：`expedition.remains` {楼层: {x, y, pile, opened}}、`expedition.plan.auto`（bool）。旧存档缺键时自动补。
- 岗位 tooltip：数据里没有的信息一律从 jobs.json 现算（每人每 `tick_seconds` 秒的产出 / 消耗、multiplier_from、解锁条件）。可选键 `effect_text` {效果键: 文字}：给非产出类效果（如守卫的 raid_loss_reduction）写一句人话；缺了就不显示那一行。**目前 guard 缺 effect_text**。

## g-4 复查后的修订（2026-12-14）
- expedition_packing.cap_default_to_stock_minus_reserve true：默认带量 = min(往返 ×1.5, 仓库存量 − 基地储备)，不低于 0。基地储备 = 每名留守者每 tick 消耗 × 留守人数 × warn_if_base_below_upkeep_seconds / tick_seconds。
- expedition_packing.warn_only_when_manual_over_reserve true：红色警告只在玩家手动改过带量（plan.auto=false）且带走后仓库剩的不够储备时出现；默认带量不会触发。
- 岗位 effect_text 也可以是一整句字符串（如守卫：“每名守卫让基地遭袭时的物资损失减少 10%”），这时原样显示。
- 探险中的地图按 2 倍绘制（map_view.gd 的 view_scale，代码常量，不是数据键），视口跟着队伍居中，贴边时停在地图边缘。

## v0.3.1 默认带量（2026-12-14）
- expedition_packing.default_carry "round_trip_x1.5"、default_floor "round_trip_x1.0"：倍数从字符串里读。
- cap_default_to_stock_minus_reserve true 时，每项默认带量 = min(库存, max(往返×default_floor, min(往返×default_carry, 库存 − 储备)))；否则就是往返×default_carry。
- default_never_exceeds_stock true：默认带量不超过库存。
- reserve_seconds 300：储备 = 留守成员 × 每人每 tick 消耗 × reserve_seconds / tick_seconds；reserve_counts_only_staying_members true 时只算留下的成员（在基地人数 − 计划带的队员；主角不计入人口）。没人留守时储备为 0。
- warn_when_floor_breaks_reserve true：默认带量（没手动改过）时，如果带上保底往返后仓库剩下的不够储备，仍按保底往返带，并显示红色警告；否则默认带量不警告。手动改过之后，带走后剩下的不够储备就警告（warn_only_when_manual_over_reserve）。

## v0.3.2（2026-12-14）
- jobs.json 技工 parts 模式：2 废料 → 1 零件（原 0.5）。
- config.pacing 楼层下限：f1_min_minutes 3.5、f2_min_minutes 2.0、b1_min_minutes 12；max_stall_seconds 仍为 300。
