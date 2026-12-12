# 阶段 3：2 楼 / 地下室 / 结局（含策划回复后的修订）

作者：g-2（Godot）。数值全部来自 data/（策划 JSON 原样拷贝，未改）。素材来自 escape-assets（本次同步前后都无变化）。

## 做了什么
- **跨楼层移动**：房间的 exit_to 是一条真连接（Expedition.neighbors 会加上它）。f1_stairs（要蓝卡）↔ f2_stairs，f2_elevator（要红卡 + 发电机 Lv2）↔ b1_elevator。走到别的楼层时 expedition.floor 跟着变。回家（path_home / 原路撤回）跨楼层一路走回 1 楼大厅，每步照常耗补给；沿途没走过的房间（从深层出发时）也能走。已清空的安全屋可直接传回大厅。
- **楼梯 / 电梯房间（策划已确认）**：进门即清空，不计搜索时间。
- **2F / B1 内容**：全部由数据驱动（房间、敌人召唤 / 二阶段 / 回血 / on_hit 冷却、事件、设防效果、首领、发电机 Lv3）。b1_generator 的 "repair": "generator_lv3" **只是描述（策划已确认）**，真正的门槛是 generator.json 里 Lv3 的 requires.room。
- **无线电修理（读 generator.json → radio_repair）**：花费 10 零件 + 1 无线电零件，门槛发电机 Lv3，consumes = true（两样都扣掉）。临时默认已删除。修好后 flags.radio_repaired = true。大厅按钮显示数据里的花费。
- **结局（读 config.ending.requires = [boss_subject_zero_dead, radio_repaired]，策划已统一名字）**：两个标记都为真就到 P6，先后顺序不限。ending_room_cleared 这个绕路标记已删除。
  - **首领死亡标记**：只按敌人 id 精确设置 boss_<敌人 id>_dead（零号 = boss_subject_zero_dead）。之前按后缀做的模糊匹配和重复的 boss_zero_dead 已删除（g-4 要求）。
  - **旧存档**：radio_fixed → radio_repaired；旧的 boss_zero_dead 或阶段 3 初版的 ending_room_cleared → boss_subject_zero_dead，旧名字删掉。plan.start 缺省为大厅。
- **出发点（读 config.expedition_start）**：可以从大厅，或任何楼梯 / 电梯房间已清空的楼层出发（entries 里的房间 id 直接算；"stair_or_elevator_room_cleared" = 所有已清空且带 exit_to 的房间，包括 f1_stairs、f2_stairs、f2_elevator、b1_elevator）。补给花费与从大厅出发相同。队员上限按出发楼层和目标楼层里较大的算。准备界面有“出发点”按钮（显示“楼层·房间”）。选择失效（没清空）会退回大厅。存档字段 expedition.plan.start。
- **电池（数据，策划在本轮中途又改了一次）**：2F 行政办公室 5、2F 监控室 3、B1 焚化间 2，另外 1F 有一个房间多了 4 个（f1.json），一共 14。weapons.json 里电击棍不再耗电池（uses 已删除）。
- **回血、药品、6 化学品**：全部从数据读（hero 3/tick、队员 2/tick、2F 温室药品 3、霰弹枪 / 队员 Lv3 各 6 化学品），测试里逐项对照数据。
- **结局界面 / 档案页 / 目标楼层 / 无线电按钮**：见上一版（结局文本 + 预告 + 署名 + 继续 / 新游戏；15 个碎片档案页）。

## 脚本玩家（bot）
- 电池：基地 + 背包的电池减去发电机 Lv3 的花费（读数据）才算“多余”，多余才做电击棍、才选“用电池停掉它”。电击棍现在不耗电池，所以只要造得起就带上。
- 出发点：从可选出发点里挑离最近目标最近的。
- 装备没到位（队员 Lv3、霰弹枪等）而背包里带着战利品时，先回基地卸货做装备，再去打首领（原来会带着化学品去送死，全灭后丢背包）。
- 修无线电：攒够 radio_repair 的零件才做别的配方。
- **修了一个测试 bug**：之前的“全灭”计数用 lambda 按值捕获局部变量，永远是 0。现在是真实计数。**之前报告里的“全灭 0”不可信**（阶段 2、3 都一样）；这次 4 个种子的真实值都是 0。

## 测试
- test_battery_data：电池总量 ≥ 发电机 Lv3 + 电击棍配方 + 消毒间电池选项 + 电击棍每击消耗（读 weapons.json）。当前 14 ≥ 5 + 2 + 2 = 9，剩 5。
- test_baton_always（g-4 要求）：永远优先电击棍、不给 Lv3 留电池、每次带 4 个电池的玩家。**数据更新前**（电击棍每击 0.2、电池共 10 个）这个测试失败：发电机停在 Lv2，基地电池 2.8，因为 10 个电池里电击棍配方 2、消毒间 2、16 击 3.2，剩 2.8 < 5。**数据更新后**（电击棍不耗电池、电池 14 个）通过，发电机 Lv3 在 52.5 分钟造出，到达结局。输出见 tests/out/baton_always.md。如果以后又给电击棍加耗电，这个测试会再次检查。
- test_stage3_rules：无线电（门槛 / 花费 / 消耗 / 不可重复）、结局两种顺序、旧存档迁移（radio_fixed / boss_zero_dead / ending_room_cleared）、别的 _zero 敌人不能满足结局、出发点选项与补给花费一致、从 2 楼出发的存档往返、新增战利品和回血读数据、6 化学品。
- 存档往返：探险途中、战斗中、每层第一次到达、结局之后、从 2 楼出发后。

## 节奏（脚本玩家，正式数据，累计分钟；自身 = 该层自己的时长）
完整表见 tests/out/pacing_seeds.md、tests/out/pacing.md。卡关指标没有改（P3 之后到结局之前两次“进展”之间的最长间隔，上限 300 秒）。四个种子的卡关都在 300 秒内，1F / 2F 下限也都满足；（上一版，已由策划把下限改为 9 解决）B1 自身时长下限 11 分钟有两个种子没达到（12345：9.8，20261213：10.6）。原因：可以从 b1_elevator 直接出发（item 4）、回血更快（item 5），脚本玩家在 B1 里不用再从大厅走过来，所以 B1 比下限短。这属于数值问题，我没有动数据，也没有把脚本玩家故意放慢。

## 截图
docs/shot_f2.png、shot_b1.png、shot_lore.png、shot_ending.png（tests/screenshot3.gd）、shot_start.png（出发点选择，tests/screenshot4.gd）。都是手工搭的状态，不是真实通关。

## 规则确认 / 待确认
已确认（策划回复）：无线电修理花费与门槛；电池 10 个；结局条件；从任何已清空的楼梯 / 电梯出发；楼梯 / 电梯进门即清空；"repair" 只是描述；卡关指标不变。

本次修订：config.pacing.b1_min_minutes 改为 9（从数据读，没有写死）；config.ending.requires 改为 boss_subject_zero_dead。之前的两个待确认问题都已解决，没有新的待确认项。

## 截图改为真实通关截图
docs/ 里的截图全部改为脚本玩家在种子 12345 上真实游玩时截取（tests/screenshot_playthrough.gd，继承 tests/run_tests.gd 复用同一个脚本玩家，用真实界面渲染，不改玩法和数据）。之前的截图来自手工搭的状态（tests/screenshot.gd / screenshot3.gd / screenshot4.gd），已替换。

| 文件 | 截取时刻（游戏内秒） |
|---|---|
| shot_lobby.png、shot_survivors.png | P2 到达后，在基地（492 s） |
| shot_explore_prepare.png | P3 到达后、第一次出发前（872 s） |
| shot_combat.png | 第一次战斗（880.5 s） |
| shot_explore_room.png | 第一次战斗结束后的房间（905.5 s） |
| shot_f2.png | 第一次进入 2 楼，楼梯间（1570.5 s） |
| shot_start.png | 楼梯间已清空后回到基地的准备页，出发点可选大厅 / 一楼楼梯间 / 二楼楼梯间（1699.5 s） |
| shot_b1.png | 第一次进入地下室，货运电梯（2410 s） |
| shot_lore.png | 后期档案页，地下室清空、碎片 15/15（2951 s） |
| shot_ending.png | 结局面板（3060.5 s） |

重新生成：xvfb-run -a 运行 godot --path . --rendering-driver opengl3 -s res://tests/screenshot_playthrough.gd，然后把 user://shot_*.png 复制到 docs/。
