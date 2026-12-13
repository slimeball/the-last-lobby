# Map tileset — tiles/map/map_tileset.png

Atlas: 8 columns × 6 rows of 16×16 tiles, no padding/margin. index = row*8 + column (0-based, left→right, top→bottom). Individual tiles are also saved as tiles/map/<tile_id>.png.

Overlays (draw on top of floor): fog, fog_edge*, explored_dim, team_marker*, path_dot, enemy_marker, boss_marker, event_marker.

| index | tile id | col | row | note |
|---|---|---|---|---|
| 0 | floor_a | 0 | 0 |  |
| 1 | floor_b | 1 | 0 |  |
| 2 | floor_c | 2 | 0 |  |
| 3 | wall | 3 | 0 |  |
| 4 | door_open | 4 | 0 |  |
| 5 | door_locked_blue | 5 | 0 |  |
| 6 | door_locked_red | 6 | 0 |  |
| 7 | stairs_up | 7 | 0 |  |
| 8 | stairs_down | 0 | 1 |  |
| 9 | elevator | 1 | 1 |  |
| 10 | lobby | 2 | 1 |  |
| 11 | safe_room | 3 | 1 |  |
| 12 | rubble | 4 | 1 |  |
| 13 | blocked | 5 | 1 | copy of rubble (blocked passage) |
| 14 | biohazard_seal | 6 | 1 |  |
| 15 | loot | 7 | 1 |  |
| 16 | loot_searched | 0 | 2 |  |
| 17 | enemy_marker | 1 | 2 |  |
| 18 | boss_marker | 2 | 2 |  |
| 19 | event_marker | 3 | 2 |  |
| 20 | fog | 4 | 2 |  |
| 21 | fog_edge | 5 | 2 | 50% dither fog, blendable |
| 22 | fog_edge_n | 6 | 2 | fog on the north side: opaque at top, clear at bottom |
| 23 | fog_edge_s | 7 | 2 | fog on the south side: opaque at bottom |
| 24 | fog_edge_w | 0 | 3 | fog on the west side: opaque at left |
| 25 | fog_edge_e | 1 | 3 | fog on the east side: opaque at right |
| 26 | explored_dim | 2 | 3 | semi-transparent dark overlay for seen-but-not-visible tiles |
| 27 | team_marker | 3 | 3 | bright frame |
| 28 | team_marker_blink | 4 | 3 | dimmer frame for 2-frame blink |
| 29 | path_dot | 5 | 3 |  |
| 30 | corridor | 6 | 3 | darker, plainer floor for 1-wide corridors |
| 31 | room_floor | 7 | 3 | same art as floor_a |
| 32 | room_floor_b | 0 | 4 | same art as floor_b |
| 33 | room_floor_c | 1 | 4 | same art as floor_c (cracked) |
| 34 | room_unknown | 2 | 4 | "?" room: room whose centre tile has not been seen yet |
| 35 | cache_box | 3 | 4 |  |
| 36 | cache_box_opened | 4 | 4 |  |
| 37 | cache_body | 5 | 4 |  |
| 38 | cache_body_opened | 6 | 4 |  |
| 39 | cache_cabinet | 7 | 4 |  |
| 40 | cache_cabinet_opened | 0 | 5 |  |
| 41 | exit_stairs | 1 | 5 | same art as stairs_down |
| 42 | exit_elevator | 2 | 5 | same art as elevator |
| 43 | exit_lobby | 3 | 5 | same art as lobby |
