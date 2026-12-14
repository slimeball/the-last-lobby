# 电击棍测试（永远用电击棍、不给 Lv3 留电池）

种子 12345，生成：tests/run_tests.gd test_baton_always

- 发电机最终等级：2（Lv3 时间：— 分钟）
- 是否到达结局：否
- 结束时基地电池 10，背包电池 0
- 做过的配方：["axe", "crowbar", "pipe", "team_lv2", "backpack", "baton", "riot_vest", "hazmat"]
- weapons.json 里电击棍每击耗电池：0
- 结论：**Lv3 造不出来**：电池被电击棍耗光（数据没定义电池用完怎么办，也没有补电池的办法）
