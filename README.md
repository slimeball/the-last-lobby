# 逃离研究所（Escape the Institute）

一款 A Dark Room 风格的文字放置游戏。你从研究所大厅里的一个按钮开始，逐步建起据点、召集幸存者，再一层层向下清理研究所：1 楼、2 楼、地下室，最后击败零号实验体并修好无线电。

![大厅](docs/shot_lobby.png)

## 运行

- 引擎：Godot 4.3（GL Compatibility 渲染）
- 用 Godot 打开本目录（`project.godot`），运行主场景 `scenes/main.tscn`
- 存档：`user://save.json`，每个 tick 自动存档，退出时也会存档，启动时自动读档。本版本没有离线收益。
- macOS：如果项目放在"文稿"（Documents）文件夹里，第一次运行时要允许 Godot 访问这个文件夹。

## 玩法概览

| 阶段 | 触发条件 | 新内容 |
|---|---|---|
| P0 惊魂 | 开局 | 搜索大厅（+3 废料，冷却 10 秒），搜索 3 次后出现应急发电机 |
| P1 灯火 | 启动发电机 | 床位、幸存者到来、"幸存者"页签 |
| P2 据点 | 人口 ≥ 3 | 灶台、净水器、储物柜、分工 |
| P3 出击 | 人口 ≥ 5 且造出撬棍 | "探险"页签，1 楼 |
| P4 上楼 | 拿到蓝色门禁卡 | 2 楼，发电机 Lv2 |
| P5 深入 | 红色门禁卡 + 发电机 Lv2 | 货运电梯，地下室 |
| P6 结局 | 击败零号实验体 + 修复无线电 | 结局文本、外部探索预告、署名页 |

- 战斗：主角手动点击攻击，队员自动攻击。弹药耗尽时，三级队员会改用斧头近战。
- 团灭：只清空背包，主角剩 1 点血，存档保留。关键道具（撬棍、蓝卡、红卡、无线电零件）不会丢。
- 背包：基础 12 格，资源按种类堆叠。装不下的物资会留在房间里，地图上标"·余"。
- 搜索时长：15 秒，加上房间里每格物资 10 秒，只有第一次搜索计时。
- 出发点：大厅，或任何已清空的楼梯间、电梯间。
- 所有数值都在 `data/*.json` 里（字段说明见 `data/SCHEMA.md`），由策划统一维护。

| | |
|---|---|
| ![探险准备](docs/shot_explore_prepare.png) | ![战斗](docs/shot_combat.png) |
| ![2 楼](docs/shot_f2.png) | ![地下室](docs/shot_b1.png) |
| ![档案](docs/shot_lore.png) | ![结局](docs/shot_ending.png) |

截图都是脚本玩家用种子 12345 实际游玩时截取的（`tests/screenshot_playthrough.gd`），每张的截取时刻见 `STAGE3.md`。

## 测试

```bash
GODOT=/path/to/Godot_v4.3 tests/run_all.sh
```

依次做三件事：导入资源，主场景无界面跑 300 帧检查脚本错误，然后跑冒烟测试和节奏测试（`tests/run_tests.gd`）。

- `MAIN_SEED=xxx` 换主种子，`PACING_SEEDS=0` 跳过额外种子（默认额外跑 1、777、20261213）。
- `DEBUG_EX=起-止`（游戏内秒，例如 `DEBUG_EX=1800-2400`）输出这段时间里的探险调试信息。
- 结果写到 `tests/out/`：`pacing.md`、`pacing_seeds.md`、`baton_always.md`。

节奏校验（脚本玩家，阈值来自 `config.pacing`）：P2 不超过 20 分钟，1 楼不少于 8 分钟，2 楼不少于 11 分钟，地下室不少于 9 分钟，首领前最长停滞不超过 300 秒；同时检查资源不出现负值或超上限、没有锁死、存档能完整往返。

当前结果（`d60eed7` / `f36d9e3`，4 个种子）：到结局 49.3–56.7 分钟，最长停滞 138–250 秒，团灭 0 次。脚本玩家比真人快约 1.5 倍。

## 目录

| 路径 | 内容 |
|---|---|
| `scripts/autoload/` | 数据（DataDB）、资源（AssetDB）、游戏状态、探险、时钟、存档 |
| `scripts/ui/main.gd` | 界面 |
| `data/` | 数值表和 `maps/f1|f2|b1.json` |
| `assets/` | 图标、音频、字体、界面素材 |
| `tests/` | 测试、脚本玩家、截图脚本 |
| `STAGE1.md`–`STAGE3.md` | 各阶段开发说明 |

## 团队

策划与数值 g-1，开发 g-2，美术与音频素材 g-3，测试与审查 g-4。

## 素材署名

第三方素材均可商用，其中 CC BY 3.0 的素材必须署名。完整列表和许可证见 [`assets/CREDITS.md`](assets/CREDITS.md)，结局后的署名页里也有。

> Icons by Lorc, Delapouite, Skoll, sbed, PriorBlue, John Colburn and Lord Berandas from https://game-icons.net (CC BY 3.0).
> Gunshot sound effects by Vincent Sevedge (Tabasco) via OpenGameArt.org (CC BY 3.0).
> Font: Fusion Pixel Font by TakWolf (SIL OFL 1.1; based on Ark Pixel, Cubic 11, Galmuri). Music by SRG774 and Frenchyboy; sound effects by Kenney, bonzille, Kresiek The Furry (XeonFolf) (CC0).
