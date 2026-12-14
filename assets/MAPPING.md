# MAPPING — design-doc item → asset

Machine-friendly table: every row is | key | category | name_zh | path | note |. key is the category-prefixed id (resource/<id>, building/<id>, job/<id>, weapon/<id>, armor/<id>, enemy/<id>, item/<id>, map/<state>, sfx/<id>, music/<id>, ui/<id>, font/main) and matches the keys of mapping.json, which is the authoritative machine-readable copy.

All game-data ids are taken from /workspace/escape-design/data/*.json (resources, buildings, jobs, weapons, armors, enemies). Weapon attack SFX follow sfx/weapon_<weapon_id> -> res://assets/audio/sfx/weapon_<weapon_id>.ogg. Key items (crowbar, card_blue, card_red, radio_part) are listed in resources.json with key_item: true; their icons live in icons/items/ and are keyed item/<id>.

Note: purifier exists both as a building (净水器) and a job (净水员); the prefix disambiguates: building/purifier vs job/purifier.

## Resources (资源)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| resource/scrap | resource | 废料 | res://assets/icons/resources/scrap.png |  |
| resource/food | resource | 食物 | res://assets/icons/resources/food.png |  |
| resource/water | resource | 净水 | res://assets/icons/resources/water.png |  |
| resource/parts | resource | 零件 | res://assets/icons/resources/parts.png |  |
| resource/chem | resource | 化学试剂 | res://assets/icons/resources/chem.png |  |
| resource/meds | resource | 药品 | res://assets/icons/resources/meds.png |  |
| resource/ammo | resource | 弹药 | res://assets/icons/resources/ammo.png |  |
| resource/battery | resource | 电池 | res://assets/icons/resources/battery.png |  |
| resource/key_items | resource | 关键道具 | res://assets/icons/resources/key_items.png | generic 关键道具 icon; no data id |

## Buildings (建筑)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| building/bed | building | 床位 | res://assets/icons/buildings/bed.png |  |
| building/locker | building | 储物柜 | res://assets/icons/buildings/locker.png |  |
| building/stove | building | 简易灶台 | res://assets/icons/buildings/stove.png |  |
| building/purifier | building | 净水器 | res://assets/icons/buildings/purifier.png |  |
| building/workbench | building | 工作台 | res://assets/icons/buildings/workbench.png |  |
| building/clinic | building | 医务角 | res://assets/icons/buildings/clinic.png |  |
| building/barricade | building | 路障 | res://assets/icons/buildings/barricade.png |  |
| building/weapon_rack | building | 武器架 | res://assets/icons/buildings/weapon_rack.png |  |
| building/generator | building | 应急发电机 | res://assets/icons/buildings/generator.png | no data id (generator.json has no id field); kept as generator |

## Jobs (职业)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| job/scavenger | job | 拾荒者 | res://assets/icons/jobs/scavenger.png |  |
| job/cook | job | 厨师 | res://assets/icons/jobs/cook.png |  |
| job/purifier | job | 净水员 | res://assets/icons/jobs/purifier.png |  |
| job/mechanic | job | 技工 | res://assets/icons/jobs/mechanic.png |  |
| job/medic | job | 医护 | res://assets/icons/jobs/medic.png |  |
| job/guard | job | 守卫 | res://assets/icons/jobs/guard.png |  |
| job/gardener | job | 园丁 | res://assets/icons/jobs/gardener.png |  |
| job/researcher | job | 研究员 | res://assets/icons/jobs/researcher.png |  |

## Weapons (武器)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| weapon/fist | weapon | 拳头 | res://assets/icons/weapons/fist.png |  |
| weapon/pipe | weapon | 钢管 | res://assets/icons/weapons/pipe.png |  |
| weapon/axe | weapon | 消防斧 | res://assets/icons/weapons/axe.png |  |
| weapon/baton | weapon | 电击棍 | res://assets/icons/weapons/baton.png |  |
| weapon/pistol | weapon | 手枪 | res://assets/icons/weapons/pistol.png |  |
| weapon/shotgun | weapon | 霰弹枪 | res://assets/icons/weapons/shotgun.png |  |

## Armors (护甲)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| armor/clothes | armor | 便服 | res://assets/icons/armors/clothes.png |  |
| armor/labcoat | armor | 实验服 | res://assets/icons/armors/labcoat.png |  |
| armor/riot_vest | armor | 防暴背心 | res://assets/icons/armors/riot_vest.png |  |
| armor/hazmat | armor | 生化防护服 | res://assets/icons/armors/hazmat.png |  |

## Enemies (敌人)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| enemy/wanderer | enemy | 游荡者 | res://assets/icons/enemies/wanderer.png |  |
| enemy/rats | enemy | 变异鼠群 | res://assets/icons/enemies/rats.png |  |
| enemy/crawler | enemy | 爬行者 | res://assets/icons/enemies/crawler.png |  |
| enemy/bloater | enemy | 臃肿者 | res://assets/icons/enemies/bloater.png |  |
| enemy/researcher_z | enemy | 研究员丧尸 | res://assets/icons/enemies/researcher_z.png |  |
| enemy/howler | enemy | 嚎叫者 | res://assets/icons/enemies/howler.png |  |
| enemy/spitter | enemy | 酸液喷吐者 | res://assets/icons/enemies/spitter.png |  |
| enemy/director | enemy | 德克主任 | res://assets/icons/enemies/director.png |  |
| enemy/heavy_guard | enemy | 重装保安 | res://assets/icons/enemies/heavy_guard.png |  |
| enemy/licker | enemy | 舔食者 | res://assets/icons/enemies/licker.png |  |
| enemy/freezer | enemy | 冷库怪 | res://assets/icons/enemies/freezer.png |  |
| enemy/subject_zero | enemy | 零号实验体 | res://assets/icons/enemies/subject_zero.png |  |

## Items (关键道具 / keycards / radio)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| item/crowbar | item | 撬棍 | res://assets/icons/items/crowbar.png | also a resource id in resources.json (key_item) |
| item/card_blue | item | 蓝色门禁卡 | res://assets/icons/items/card_blue.png | also a resource id in resources.json (key_item) |
| item/card_red | item | 红色门禁卡 | res://assets/icons/items/card_red.png | also a resource id in resources.json (key_item) |
| item/radio_part | item | 无线电零件 | res://assets/icons/items/radio_part.png | also a resource id in resources.json (key_item) |
| item/radio | item | 无线电 | res://assets/icons/items/radio.png | no table id; appears only as the "radio" string in generator.json levels[2].unlocks |

## Crafting (合成: 背包 / 队员武装)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| craft/backpack | craft | 战术背包 | res://assets/icons/craft/backpack.png |  |
| craft/team_lv2 | craft | 队员武装 Lv2 | res://assets/icons/craft/team_lv2.png |  |
| craft/team_lv3 | craft | 队员武装 Lv3 | res://assets/icons/craft/team_lv3.png |  |

## Map room states (地图节点状态)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| map/unknown | map | 未知房间 | res://assets/icons/map/unknown.png |  |
| map/cleared | map | 已清空 | res://assets/icons/map/cleared.png |  |
| map/fortified | map | 已设防 | res://assets/icons/map/fortified.png |  |
| map/locked | map | 上锁 | res://assets/icons/map/locked.png |  |
| map/boss | map | 首领 | res://assets/icons/map/boss.png |  |
| map/safe_room | map | 安全屋 | res://assets/icons/map/safe_room.png |  |
| map/base | map | 基地（大厅） | res://assets/icons/map/base.png |  |

## Music

| key | category | name_zh | path | note |
|---|---|---|---|---|
| music/boss_battle | music | 首领战 | res://assets/audio/music/boss_battle.ogg |  |
| music/ending_hopeful | music | 结局 | res://assets/audio/music/ending_hopeful.ogg |  |
| music/exploration | music | 探险 | res://assets/audio/music/exploration.ogg |  |
| music/lobby_ambient | music | 大厅环境 | res://assets/audio/music/lobby_ambient.ogg |  |
| music/boss_battle_alt | music | 首领战（备用） | res://assets/audio/music/alt/boss_battle_urgent_srg774.ogg | previous boss track (Urgent, SRG774), kept as alternate |

## SFX

| key | category | name_zh | path | note |
|---|---|---|---|---|
| sfx/ui_click | sfx | 按钮点击 | res://assets/audio/sfx/ui_click.ogg |  |
| sfx/ui_error | sfx | 操作失败/不可用 (extra) | res://assets/audio/sfx/ui_error.ogg |  |
| sfx/generator_start | sfx | 发电机启动 | res://assets/audio/sfx/generator_start.ogg |  |
| sfx/generator_stop | sfx | 发电机熄灭 | res://assets/audio/sfx/generator_stop.ogg |  |
| sfx/refuel | sfx | 补充燃料 | res://assets/audio/sfx/refuel.ogg |  |
| sfx/survivor_arrive | sfx | 幸存者到来 | res://assets/audio/sfx/survivor_arrive.ogg |  |
| sfx/hit_taken | sfx | 受击 | res://assets/audio/sfx/hit_taken.ogg |  |
| sfx/weapon_fist | sfx | 拳头攻击 | res://assets/audio/sfx/weapon_fist.ogg |  |
| sfx/weapon_pipe | sfx | 钢管攻击 | res://assets/audio/sfx/weapon_pipe.ogg |  |
| sfx/weapon_axe | sfx | 消防斧攻击 | res://assets/audio/sfx/weapon_axe.ogg |  |
| sfx/weapon_baton | sfx | 电击棍攻击 | res://assets/audio/sfx/weapon_baton.ogg |  |
| sfx/weapon_pistol | sfx | 手枪攻击 | res://assets/audio/sfx/weapon_pistol.ogg |  |
| sfx/weapon_shotgun | sfx | 霰弹枪攻击 | res://assets/audio/sfx/weapon_shotgun.ogg |  |
| sfx/enemy_death | sfx | 敌人死亡 | res://assets/audio/sfx/enemy_death.ogg |  |
| sfx/keycard_swipe | sfx | 门禁刷卡 | res://assets/audio/sfx/keycard_swipe.ogg |  |
| sfx/alarm | sfx | 警报 | res://assets/audio/sfx/alarm.ogg |  |
| sfx/radio_static | sfx | 无线电杂音 | res://assets/audio/sfx/radio_static.ogg |  |
| sfx/victory_jingle | sfx | 胜利/首领击败 (extra) | res://assets/audio/sfx/victory_jingle.ogg |  |
| sfx/footstep | sfx | 脚步（每格） | res://assets/audio/sfx/footstep.ogg | synthesized original |
| sfx/fog_reveal | sfx | 迷雾揭示 | res://assets/audio/sfx/fog_reveal.ogg | synthesized original |
| sfx/cache_open | sfx | 打开散点/搜索 | res://assets/audio/sfx/cache_open.ogg | synthesized original |

## UI (9-slice, margin 6px, bars 4px)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| ui/bar_bg | ui | bar_bg | res://assets/ui/bar_bg.png |  |
| ui/bar_fill_cyan | ui | bar_fill_cyan | res://assets/ui/bar_fill_cyan.png |  |
| ui/bar_fill_green | ui | bar_fill_green | res://assets/ui/bar_fill_green.png |  |
| ui/bar_fill_red | ui | bar_fill_red | res://assets/ui/bar_fill_red.png |  |
| ui/button_danger | ui | button_danger | res://assets/ui/button_danger.png |  |
| ui/button_disabled | ui | button_disabled | res://assets/ui/button_disabled.png |  |
| ui/button_hover | ui | button_hover | res://assets/ui/button_hover.png |  |
| ui/button_normal | ui | button_normal | res://assets/ui/button_normal.png |  |
| ui/button_pressed | ui | button_pressed | res://assets/ui/button_pressed.png |  |
| ui/divider | ui | divider | res://assets/ui/divider.png |  |
| ui/input | ui | input | res://assets/ui/input.png |  |
| ui/panel | ui | panel | res://assets/ui/panel.png |  |
| ui/panel_double | ui | panel_double | res://assets/ui/panel_double.png |  |
| ui/pip_off | ui | pip_off | res://assets/ui/pip_off.png |  |
| ui/pip_on | ui | pip_on | res://assets/ui/pip_on.png |  |

| ui/pause | ui | 暂停 | res://assets/icons/ui_controls/pause.png | 32x32 |
| ui/pause_16 | ui | 暂停 (16x16) | res://assets/icons/ui_controls/pause_16.png | 16x16, drawn natively |
| ui/play | ui | 继续/播放 | res://assets/icons/ui_controls/play.png | 32x32 |
| ui/play_16 | ui | 继续/播放 (16x16) | res://assets/icons/ui_controls/play_16.png | 16x16, drawn natively |
| ui/speed_1x | ui | 速度 1x | res://assets/icons/ui_controls/speed_1x.png | 32x32 |
| ui/speed_1x_16 | ui | 速度 1x (16x16) | res://assets/icons/ui_controls/speed_1x_16.png | 16x16, drawn natively |
| ui/speed_2x | ui | 速度 2x | res://assets/icons/ui_controls/speed_2x.png | 32x32 |
| ui/speed_2x_16 | ui | 速度 2x (16x16) | res://assets/icons/ui_controls/speed_2x_16.png | 16x16, drawn natively |
| ui/speed_5x | ui | 速度 5x | res://assets/icons/ui_controls/speed_5x.png | 32x32 |
| ui/speed_5x_16 | ui | 速度 5x (16x16) | res://assets/icons/ui_controls/speed_5x_16.png | 16x16, drawn natively |
| ui/speed_10x | ui | 速度 10x | res://assets/icons/ui_controls/speed_10x.png | 32x32 |
| ui/speed_10x_16 | ui | 速度 10x (16x16) | res://assets/icons/ui_controls/speed_10x_16.png | 16x16, drawn natively |

## Tiles (大地图 tiles/map, 16x16)

| key | category | name_zh | path | note |
|---|---|---|---|---|
| tile/floor_a | tile | 房间地面 A | res://assets/tiles/map/floor_a.png | atlas index 0 |
| tile/floor_b | tile | 房间地面 B | res://assets/tiles/map/floor_b.png | atlas index 1 |
| tile/floor_c | tile | 房间地面 C（裂纹） | res://assets/tiles/map/floor_c.png | atlas index 2 |
| tile/wall | tile | 墙 | res://assets/tiles/map/wall.png | atlas index 3 |
| tile/door_open | tile | 门（开） | res://assets/tiles/map/door_open.png | atlas index 4 |
| tile/door_locked_blue | tile | 上锁门（蓝卡） | res://assets/tiles/map/door_locked_blue.png | atlas index 5 |
| tile/door_locked_red | tile | 上锁门（红卡） | res://assets/tiles/map/door_locked_red.png | atlas index 6 |
| tile/stairs_up | tile | 楼梯（上） | res://assets/tiles/map/stairs_up.png | atlas index 7 |
| tile/stairs_down | tile | 楼梯（下） | res://assets/tiles/map/stairs_down.png | atlas index 8 |
| tile/elevator | tile | 电梯 | res://assets/tiles/map/elevator.png | atlas index 9 |
| tile/lobby | tile | 大厅（基地） | res://assets/tiles/map/lobby.png | atlas index 10 |
| tile/safe_room | tile | 安全屋 | res://assets/tiles/map/safe_room.png | atlas index 11 |
| tile/rubble | tile | 碎石 | res://assets/tiles/map/rubble.png | atlas index 12 |
| tile/blocked | tile | 阻塞通道 | res://assets/tiles/map/blocked.png | atlas index 13 |
| tile/biohazard_seal | tile | 生化封条 | res://assets/tiles/map/biohazard_seal.png | atlas index 14 |
| tile/loot | tile | 可搜索物 | res://assets/tiles/map/loot.png | atlas index 15 |
| tile/loot_searched | tile | 已搜索 | res://assets/tiles/map/loot_searched.png | atlas index 16 |
| tile/enemy_marker | tile | 敌人标记 | res://assets/tiles/map/enemy_marker.png | atlas index 17 |
| tile/boss_marker | tile | 首领标记 | res://assets/tiles/map/boss_marker.png | atlas index 18 |
| tile/event_marker | tile | 事件标记（?） | res://assets/tiles/map/event_marker.png | atlas index 19 |
| tile/fog | tile | 迷雾（完全隐藏） | res://assets/tiles/map/fog.png | atlas index 20 |
| tile/fog_edge | tile | 迷雾边缘（抖动） | res://assets/tiles/map/fog_edge.png | atlas index 21 |
| tile/fog_edge_n | tile | 迷雾边缘 北 | res://assets/tiles/map/fog_edge_n.png | atlas index 22 |
| tile/fog_edge_s | tile | 迷雾边缘 南 | res://assets/tiles/map/fog_edge_s.png | atlas index 23 |
| tile/fog_edge_w | tile | 迷雾边缘 西 | res://assets/tiles/map/fog_edge_w.png | atlas index 24 |
| tile/fog_edge_e | tile | 迷雾边缘 东 | res://assets/tiles/map/fog_edge_e.png | atlas index 25 |
| tile/explored_dim | tile | 已探索变暗叠加 | res://assets/tiles/map/explored_dim.png | atlas index 26 |
| tile/team_marker | tile | 队伍标记 | res://assets/tiles/map/team_marker.png | atlas index 27 |
| tile/team_marker_blink | tile | 队伍标记（闪烁帧） | res://assets/tiles/map/team_marker_blink.png | atlas index 28 |
| tile/path_dot | tile | 路径点 | res://assets/tiles/map/path_dot.png | atlas index 29 |
| tile/corridor | tile | 走廊 | res://assets/tiles/map/corridor.png | atlas index 30 |
| tile/room_floor | tile | 房间地面 | res://assets/tiles/map/room_floor.png | atlas index 31 |
| tile/room_floor_b | tile | 房间地面 B | res://assets/tiles/map/room_floor_b.png | atlas index 32 |
| tile/room_floor_c | tile | 房间地面 C | res://assets/tiles/map/room_floor_c.png | atlas index 33 |
| tile/room_unknown | tile | 未知房间（?） | res://assets/tiles/map/room_unknown.png | atlas index 34 |
| tile/cache_box | tile | 散点：箱子 | res://assets/tiles/map/cache_box.png | atlas index 35 |
| tile/cache_box_opened | tile | 散点：箱子（已搜索） | res://assets/tiles/map/cache_box_opened.png | atlas index 36 |
| tile/cache_body | tile | 散点：尸体 | res://assets/tiles/map/cache_body.png | atlas index 37 |
| tile/cache_body_opened | tile | 散点：尸体（已搜索） | res://assets/tiles/map/cache_body_opened.png | atlas index 38 |
| tile/cache_cabinet | tile | 散点：柜子 | res://assets/tiles/map/cache_cabinet.png | atlas index 39 |
| tile/cache_cabinet_opened | tile | 散点：柜子（已搜索） | res://assets/tiles/map/cache_cabinet_opened.png | atlas index 40 |
| tile/exit_stairs | tile | 出口：楼梯 | res://assets/tiles/map/exit_stairs.png | atlas index 41 |
| tile/exit_elevator | tile | 出口：电梯 | res://assets/tiles/map/exit_elevator.png | atlas index 42 |
| tile/exit_lobby | tile | 出口：大厅 | res://assets/tiles/map/exit_lobby.png | atlas index 43 |
| tile/map_tileset | tile | 地图图块图集 | res://assets/tiles/map/map_tileset.png | 8 columns, see tiles/map/TILESET.md |

## Font

| key | category | name_zh | path | note |
|---|---|---|---|---|
| font/main | font | 标题+正文像素字体 (Fusion Pixel 12px, 简体) | res://assets/fonts/fusion-pixel-12px-proportional-zh_hans.ttf |  |

Music files are not loop-trimmed: enable Loop on import for lobby_ambient / exploration / boss_battle (ending_hopeful plays once).
Font: use at 12 / 24 / 36 px with antialiasing off (Godot: FontFile -> Antialiasing None, Subpixel positioning Disabled, Hinting None).
Palette: bg #0c1416, panel #101b1d, border #3f7f78, accent/text #a8f0e0, danger #b02a2a, ok #6fd38a.

| tile | tile/team_remains | 探险队遗骸 | res://assets/tiles/map/team_remains.png |
| tile | tile/team_remains_looted | 探险队遗骸（已取回） | res://assets/tiles/map/team_remains_looted.png |
