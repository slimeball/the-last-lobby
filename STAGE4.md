# 第 4 阶段：改名 / 文字截断 / 暂停 / 倍速 / 当前目标

依据：design.md v0.2「v0.2 改动」第 1、2、3、5 条；config.json 的 time_controls、objectives。
config.world_map（§6.2 大地图）未实现，等用户确认；只保证新键不影响加载和测试。

## 改名
- project.godot config/name = "The Last Lobby"；标题 "The Last Lobby"。
- README.md 第一行改为「最后的大厅（The Last Lobby）」；仓库内 assets/CREDITS.md 第一行改为「最后的大厅 (The Last Lobby)」。
- g-3 目录 /workspace/escape-assets/assets/CREDITS.md 第一行仍是旧名，需要 g-3 改。

## 文字截断
- 大厅建造 / 制作等 CooldownButton：自动换行，换行后按钮高度跟着文字变高；tooltip 显示完整文字。
- 阶段标签下加一行「目标：…」，来自 config.objectives[当前阶段]，自动换行，tooltip 为完整目标。

## 暂停 / 倍速
- 顶栏「暂停 / 继续」按钮；快捷键空格（config.time_controls.pause_key）。
- 暂停时 TickClock 不推进任何模拟时间（产出、计时、探险移动、战斗冷却都停）；继续后原样接着走。
- 「速度 Nx」按钮循环 config.time_controls.speeds（1 → 2 → 5 → 10 → 1），整个模拟时间统一乘倍速。离线收益仍然关闭。
- 存档保存 paused 和 speed（remember_speed=true 时恢复倍速）；旧存档读成未暂停、1x。
- 图标：g-3 的 mapping.json 用 ui/pause_16、ui/play_16、ui/speed_Nx_16，已通过 mapping 使用。

## 探险提示
- 探险页签第一次出现时闪烁一次。原来的临时日志行已去掉，由目标行代替。

## 测试
- test_debug_scale：倍速档位来自 config，循环顺序。
- test_pause_and_speed：暂停期间状态不变（大厅和探险中）；1/2/5/10x 下 5 秒真实时间分别推进 5/10/25/50 秒；5x 下暂停也冻结；暂停 + 倍速存档往返；旧存档。
- tests/check_ui_text.gd（xvfb 窗口下运行，已加入 run_all.sh）：逐页遍历所有可见 Button / Label，文字放不下即失败。headless 下控件尺寸不更新，所以不能在 headless 里跑。
- tests/run_all.sh：RUN_ALL OK，4 个种子节奏与第 3 阶段相同。
