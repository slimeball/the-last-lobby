extends Node
## Expedition：探险队、楼层地图、房间、背包、战斗（阶段 2）。
## 状态全部放在 GameState.expedition（随存档保存），这里只有规则。数值只来自 team / weapons / armors / enemies / maps / fortify / events / lore。

signal combat_started
signal combat_ended(won: bool)
signal room_entered(room_id: String)

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const STAGE_FLOORS := ["f1", "f2", "b1"]   # 开放的楼层；楼梯 / 电梯（exit_to）把楼层连起来

var _grid: Dictionary = {}     # floor -> {Vector2i: room_id}


func _ready() -> void:
	for f in DataDB.MAP_IDS:
		var g := {}
		for r in DataDB.map(f).get("rooms", []):
			g[Vector2i(int(r["pos"][0]), int(r["pos"][1]))] = str(r["id"])
		_grid[f] = g
	_build_tiles()


func ex() -> Dictionary:
	return GameState.expedition


func team_cfg() -> Dictionary:
	var t = DataDB.table("team", {})
	return t if t is Dictionary else {}


func active() -> bool:
	return bool(ex().get("active", false))


func in_combat() -> bool:
	return bool(ex().get("combat", {}).get("active", false))


# ================= 地图 =================

func room(id: String) -> Dictionary:
	return DataDB.row("rooms", id)


func room_pos(id: String) -> Vector2i:
	var p: Array = room(id).get("pos", [0, 0])
	return Vector2i(int(p[0]), int(p[1]))


func room_state(id: String) -> Dictionary:
	if id == "":
		return {"visited": false, "cleared": false, "looted": false, "event_done": false, "pile": {}}
	var f := DataDB.room_floor(id)
	var maps: Dictionary = ex()["maps"]
	if not maps.has(f):
		maps[f] = {}
	if not maps[f].has(id):
		maps[f][id] = {"visited": false, "cleared": false, "looted": false, "event_done": false, "pile": {}}
	var st: Dictionary = maps[f][id]
	for k in ["visited", "cleared", "looted", "event_done"]:
		if not st.has(k):
			st[k] = false
	if not st.has("pile"):
		st["pile"] = {}
	return st


func neighbors(id: String) -> Array:
	var f := DataDB.room_floor(id)
	var g: Dictionary = _grid.get(f, {})
	var out := []
	for d in DIRS:
		var p: Vector2i = room_pos(id) + d
		if g.has(p):
			out.append(g[p])
	# 楼梯 / 电梯：exit_to 连到另一层的对应房间（该层已开放时）
	var r := room(id)
	if r.has("exit_to") and STAGE_FLOORS.has(DataDB.room_floor(str(r["exit_to"]))):
		out.append(str(r["exit_to"]))
	return out


func room_at(floor_id: String, x: int, y: int) -> String:
	return str(_grid.get(floor_id, {}).get(Vector2i(x, y), ""))


func is_open(id: String) -> bool:
	var r := room(id)
	return not r.has("lock") or GameState.cond_met(r["lock"])


func is_known(id: String) -> bool:
	if room_state(id)["visited"] or bool(room(id).get("base", false)):
		return true
	for n in neighbors(id):
		if room_state(n)["visited"] or bool(room(n).get("base", false)):
			return true
	return false


## 界面用的房间状态：base / fortified / safe_room / cleared / locked / boss / unknown
func visible_state(id: String) -> String:
	var r := room(id)
	var st := room_state(id)
	if bool(r.get("base", false)):
		return "base"
	if GameState.is_fortified(id):
		return "fortified"
	if st["visited"] and bool(r.get("safe_room", false)):
		return "safe_room"
	if st["cleared"]:
		return "cleared"
	if is_known(id):
		if r.has("lock") and not is_open(id):
			return "locked"
		if bool(r.get("boss", false)):
			return "boss"
	return "unknown"


# ================= 队伍与背包 =================

func max_members(floor_id: String = "f1") -> int:
	return int(team_cfg().get("max_members", {}).get(floor_id, 0))


## 在基地、可以被抽调的人（不含正在外面的队员）
func available_members() -> int:
	return GameState.population - GameState.away()


## 本次探险的目标楼层（决定队员上限）。缺省为已开放楼层里最深的一层。
func plan_floor() -> String:
	var f := str(plan().get("floor", ""))
	if f != "" and floor_reachable(f):
		return f
	return deepest_reachable_floor()


func set_plan_floor(f: String) -> void:
	if floor_reachable(f):
		plan()["floor"] = f
		set_plan_members(int(plan()["members"]))


## 某层能否走到：f1 永远可以；其他楼层要求通往它的 exit_to 房间已开锁
func floor_reachable(f: String) -> bool:
	if f == "f1":
		return true
	if not STAGE_FLOORS.has(f):
		return false
	for r in DataDB.map(f).get("rooms", []):
		if r.has("exit_to"):
			var other := str(r["exit_to"])
			var of := DataDB.room_floor(other)
			if STAGE_FLOORS.find(of) < STAGE_FLOORS.find(f) and is_open(other) and floor_reachable(of):
				return true
	return false


func deepest_reachable_floor() -> String:
	var best := "f1"
	for f in STAGE_FLOORS:
		if floor_reachable(f):
			best = f
	return best


func plan() -> Dictionary:
	if not ex().has("plan"):
		ex()["plan"] = {"members": 0, "supplies": {}, "start": "", "auto": true}
	return ex()["plan"]


## ---- 出发点（config.expedition_start）：大厅，或任何楼梯 / 电梯房间已清空的楼层入口 ----
func lobby_id() -> String:
	return str(DataDB.map("f1").get("entry", ""))


## 可选的出发房间：config.expedition_start.entries（写法见 resolve_points）。大厅永远可选。
func start_options() -> Array:
	var out := [lobby_id()]
	var es = DataDB.cfg("expedition_start", {"entries": []})
	if not (es is Dictionary):
		return out
	for id in resolve_points(es.get("entries", [])):
		if not out.has(id):
			out.append(id)
	return out


## 当前选择的出发点；选择不再有效（例如读到旧档）时退回大厅
func plan_start() -> String:
	var s := str(plan().get("start", ""))
	return s if s != "" and start_options().has(s) else lobby_id()


func set_plan_start(id: String) -> bool:
	if not start_options().has(id):
		return false
	plan()["start"] = id
	set_plan_members(int(plan()["members"]))
	return true


## 队员上限按目标楼层和出发楼层里较大的算
func plan_max_members() -> int:
	return maxi(max_members(plan_floor()), max_members(DataDB.room_floor(plan_start())))


func member_cap() -> int:
	return mini(plan_max_members(), available_members())


func set_plan_members(n: int) -> void:
	plan()["members"] = clampi(n, 0, member_cap())
	plan_apply_default()


## 玩家手动改了带的东西：之后不再自动套用默认带量，直到下一趟结束。
func set_plan_supply(res_id: String, n: int) -> void:
	plan()["auto"] = false
	_set_supply(res_id, n)


func _set_supply(res_id: String, n: int) -> void:
	var s: Dictionary = plan()["supplies"]
	var others := slots_of(s) - slots_of_amount(res_id, float(s.get(res_id, 0)))
	var room := (capacity() - others) * stack_size(res_id)
	n = clampi(n, 0, mini(int(floor(GameState.res(res_id))), room))
	if n <= 0:
		s.erase(res_id)
	else:
		s[res_id] = n


## ---- 出发前的默认带量（config.expedition_packing） ----
func packing_cfg() -> Dictionary:
	var c = DataDB.cfg("expedition_packing", {})
	return c if c is Dictionary else {}


## default_carry = "round_trip_x<倍数>"：往返格数 = 2 × 从出发点走到目标楼层最远房间中心的步数，按 tiles_per_supply_step 向上取整成"步"，
## 每步消耗 = 当前人数的 move_cost；结果 × 倍数向上取整。格式认不出来时返回 {}（不套默认）。
func _mult_of(spec: String, fallback: float) -> float:
	return float(spec.substr("round_trip_x".length())) if spec.begins_with("round_trip_x") else fallback


## 目标楼层最远房间的往返 × mult，按当前队伍人数的每步消耗算，向上取整。
func round_trip_carry(mult: float) -> Dictionary:
	var f := plan_floor()
	var start := plan_start()
	var dist := tile_distances(DataDB.room_floor(start), room_center(start))
	var far := 0
	for r in DataDB.map(f).get("rooms", []):
		far = maxi(far, int(dist.get(_key(f, room_center(str(r["id"]))), 0)))
	var steps := int(ceil(float(2 * far) / float(tiles_per_step())))
	var mc := move_cost_for(1 + int(plan()["members"]))
	var out := {}
	for k in mc:
		out[k] = int(ceil(float(mc[k]) * float(steps) * mult - 0.0001))
	return out


## design v0.3.1：默认带量 = min(库存, max(往返×floor, min(往返×default, 库存 − 储备)))。
## 倍数来自 default_floor / default_carry（"round_trip_x<倍数>"）；没开 cap_default_to_stock_minus_reserve 时就是往返×default。
func carry_default() -> Dictionary:
	var cfg := packing_cfg()
	var spec := str(cfg.get("default_carry", ""))
	if not spec.begins_with("round_trip_x"):
		return {}
	var want := round_trip_carry(_mult_of(spec, 1.0))
	if not bool(cfg.get("cap_default_to_stock_minus_reserve", false)):
		return want
	var fl := round_trip_carry(_mult_of(str(cfg.get("default_floor", spec)), 1.0))
	var res := base_reserve()
	var out := {}
	for k in want:
		var stock := int(floor(GameState.res(str(k))))
		var spare := stock - int(ceil(float(res.get(k, 0.0)) - 0.0001))
		var v := maxi(int(fl.get(k, 0)), mini(int(want[k]), spare))
		if bool(cfg.get("default_never_exceeds_stock", true)):
			v = mini(v, stock)
		out[k] = maxi(0, v)
	return out


## 留守成员撑 reserve_seconds 秒所需的食物 / 净水（基地储备）；没写 reserve_seconds 时用 warn_if_base_below_upkeep_seconds。
func base_reserve() -> Dictionary:
	var out := {}
	var cfg := packing_cfg()
	var secs := float(cfg.get("reserve_seconds", cfg.get("warn_if_base_below_upkeep_seconds", 0)))
	var upkeep = DataDB.cfg("base_upkeep_per_survivor_per_tick", {})
	if secs <= 0.0 or not (upkeep is Dictionary):
		return out
	var eaters := GameState.at_base()
	if bool(cfg.get("reserve_counts_only_staying_members", true)):
		eaters -= int(plan()["members"])   # 队员随队出发；主角不计入 population
	eaters = maxi(0, eaters)
	for id in upkeep:
		out[str(id)] = float(upkeep[id]) * float(eaters) * secs / TickClock.tick_seconds
	return out


## 保底往返（default_floor）带走后，仓库剩下的不够储备：这时默认带量仍带保底往返，但要警告。
func floor_breaks_reserve() -> bool:
	var cfg := packing_cfg()
	if not bool(cfg.get("warn_when_floor_breaks_reserve", false)):
		return false
	var fl := round_trip_carry(_mult_of(str(cfg.get("default_floor", cfg.get("default_carry", ""))), 1.0))
	var res := base_reserve()
	for k in fl:
		var carried := mini(int(fl[k]), int(floor(GameState.res(str(k)))))
		if floorf(GameState.res(str(k))) - float(carried) + 0.0001 < float(res.get(k, 0.0)):
			return true
	return false


## 没手动改过时，把食物 / 净水设成默认带量（受仓库存量和背包格数限制）。
func plan_apply_default() -> void:
	if not bool(plan().get("auto", true)):
		return
	var d := carry_default()
	for k in d:
		_set_supply(str(k), int(d[k]))


## 出发后留在基地的人，仓库里剩的食物 / 净水撑不到 expedition_packing.warn_if_base_below_upkeep_seconds 时给出警告文字。
func packing_warnings() -> Array:
	var out := []
	# 默认带量：只有保底往返压过储备时才警告；手动改过：带走后动用储备就警告
	if bool(plan().get("auto", true)):
		if bool(packing_cfg().get("warn_when_floor_breaks_reserve", false)):
			if not floor_breaks_reserve():
				return out
		elif bool(packing_cfg().get("warn_only_when_manual_over_reserve", false)):
			return out
	var secs := float(packing_cfg().get("warn_if_base_below_upkeep_seconds", 0))
	var upkeep = DataDB.cfg("base_upkeep_per_survivor_per_tick", {})
	if secs <= 0.0 or not (upkeep is Dictionary):
		return out
	var eaters := maxi(0, GameState.at_base() - int(plan()["members"]))
	var ticks := secs / TickClock.tick_seconds
	for id in upkeep:
		var need := float(upkeep[id]) * float(eaters) * ticks
		var left := floorf(GameState.res(str(id))) - float(plan()["supplies"].get(id, 0))
		if left + 0.0001 < need:
			out.append("带走后仓库只剩%s %s，留守的 %d 人撑不到 %d 分钟（需要 %s）" % [DataDB.display_name(str(id)), GameState._fmt(maxf(0.0, left)), eaters, int(secs / 60.0), GameState._fmt(ceilf(need))])
	return out


func capacity() -> int:
	# 基础格数来自 team.backpack_slots；制作战术背包等加成已计入 expedition.backpack_slots
	return int(ex().get("backpack_slots", team_cfg().get("backpack_slots", 0)))


## team.stack_per_slot：每种资源一格能放多少；没写的资源按 1 个一格。
func stack_size(id: String) -> int:
	var st: Dictionary = team_cfg().get("stack_per_slot", {})
	return maxi(1, int(st.get(id, 1)))


func slots_of_amount(id: String, amount: float) -> int:
	return int(ceil(amount / float(stack_size(id)) - 0.0001))


func slots_of(bag: Dictionary) -> int:
	var n := 0
	for k in bag:
		n += slots_of_amount(str(k), float(bag[k]))
	return n


## 在当前背包状态下，res_id 还能再放多少个。
func bag_room_for(id: String) -> float:
	var st := stack_size(id)
	var partial := fmod(bag(id), float(st))
	var free_in_partial := (float(st) - partial) if partial > 0.0001 else 0.0
	return free_in_partial + float(maxi(0, free_slots())) * float(st)


func backpack() -> Dictionary:
	return ex()["backpack"]


func free_slots() -> int:
	return capacity() - slots_of(backpack())


func bag(id: String) -> float:
	return float(backpack().get(id, 0.0))


func bag_add(id: String, amount: float) -> void:
	var v := bag(id) + amount
	if v <= 0.0001:
		backpack().erase(id)
	else:
		backpack()[id] = v


func bag_can_afford(cost: Dictionary) -> bool:
	for k in cost:
		if bag(k) + 0.0001 < float(cost[k]):
			return false
	return true


func bag_spend(cost: Dictionary) -> bool:
	if not bag_can_afford(cost):
		return false
	for k in cost:
		bag_add(k, -float(cost[k]))
	return true


func can_depart() -> bool:
	var p := plan()
	return GameState.expedition_unlocked() and not active() and not in_combat() \
		and int(p["members"]) <= member_cap() \
		and GameState.can_afford(p["supplies"]) and slots_of(p["supplies"]) <= capacity() \
		and float(ex()["hero"]["hp"]) > 0.0


func member_hp_max() -> float:
	return float(GameState.team_level_row().get("hp", 8))


func depart(floor_id: String = "f1") -> bool:
	if not can_depart():
		return false
	var p := plan()
	GameState.spend(p["supplies"])
	ex()["backpack"] = {}
	for k in p["supplies"]:
		bag_add(k, float(p["supplies"][k]))
	var team := []
	ex()["team"] = team
	ex()["active"] = true
	var picks := pick_members(int(p["members"]))
	for m in picks:
		var job: String = GameState.free_one_worker()   # 记录原岗位，回来时恢复
		m["job"] = job
		# team.member_full_heal_on_depart = true：出发时满血；false：保留上次回来时的 HP（在基地每 tick 回复）
		if bool(team_cfg().get("member_full_heal_on_depart", true)):
			m["hp"] = member_hp_max()
		m["max_hp"] = member_hp_max()
		m["hp"] = minf(float(m["hp"]), member_hp_max())
		team.append(m)
	var entry := plan_start()   # floor_id 参数只为兼容旧调用；出发点以 plan.start 为准
	ex()["floor"] = DataDB.room_floor(entry)
	ex()["room"] = entry
	var st := room_state(entry)
	st["visited"] = true
	st["cleared"] = true
	ex()["pos"] = [room_center(entry).x, room_center(entry).y]
	ex()["tiles"] = 0
	ex()["walk"] = {}
	ex()["resume"] = {}
	ex()["trip_starved"] = false
	reveal(str(ex()["floor"]), pos())
	_stat("trips")
	if entry == lobby_id():
		GameState.add_log("你撕开封条，带着 %d 名队员走出大厅（目标：%s）。" % [team.size(), str(DataDB.map(plan_floor()).get("name", plan_floor()))])
	else:
		GameState.add_log("你们从%s出发，一共 %d 名队员。" % [str(room(entry).get("name", entry)), team.size()])
	AssetDB.play_music("explore")
	return true


## 持久队员名单（expedition.roster）：每个幸存者一个实体 {name, hp, max_hp}，存档保存。
## 名单长度始终等于人口；名单里不在当前队伍中的人就是在基地的人。
## 在外面的队员 id（按 id 判断，读档后对象不再是同一个引用）
func _away_ids() -> Array:
	var ids := []
	if active():
		for m in ex()["team"]:
			ids.append(int(m.get("id", -1)))
	return ids


func roster() -> Array:
	if not ex().has("roster") or not (ex()["roster"] is Array):
		ex()["roster"] = []
	return ex()["roster"]


func sync_roster() -> void:
	var r := roster()
	# 读档后队伍和名单是两份拷贝：把队伍里的最新状态写回名单
	if active():
		for tm in ex()["team"]:
			for i in r.size():
				if int(r[i].get("id", -1)) == int(tm.get("id", -2)) and not is_same(r[i], tm):
					r[i] = tm
	var away_ids := _away_ids()
	while r.size() < GameState.population:
		ex()["roster_seq"] = int(ex().get("roster_seq", 0)) + 1
		r.append({"id": int(ex()["roster_seq"]), "name": "队员 %d" % int(ex()["roster_seq"]), "hp": member_hp_max(), "max_hp": member_hp_max()})
	while r.size() > GameState.population:
		var idx := -1
		for i in range(r.size() - 1, -1, -1):
			if not away_ids.has(int(r[i].get("id", -1))):
				idx = i
				break
		if idx < 0:
			break
		r.remove_at(idx)
	for m in r:
		if not away_ids.has(int(m.get("id", -1))):
			m["max_hp"] = member_hp_max()
			m["hp"] = minf(float(m.get("hp", member_hp_max())), member_hp_max())


## 选出发队员：优先 HP 高的在基地成员
func pick_members(n: int) -> Array:
	sync_roster()
	var pool := roster().duplicate()
	pool.sort_custom(func(a, b): return float(a["hp"]) > float(b["hp"]))
	return pool.slice(0, n)


## 基地每个 tick：在基地的队员按 team.member_base_regen_per_tick 回血（没写则不回）。
func base_regen_tick() -> void:
	sync_roster()
	var regen := float(team_cfg().get("member_base_regen_per_tick", 0))
	if regen <= 0.0:
		return
	var away_ids := _away_ids()
	for m in roster():
		if not away_ids.has(int(m.get("id", -1))):
			m["hp"] = minf(member_hp_max(), float(m["hp"]) + regen)


## 回到大厅：背包卸到基地（超出上限的部分丢掉），活着的队员回到基地并恢复出发前的岗位。
func go_home(reason: String = "") -> void:
	_restore_team_jobs()
	var lost := []
	for k in backpack().keys():
		var amt := bag(k)
		var got := GameState.add_resource(k, amt)
		if amt - got > 0.05:
			lost.append("%s %s" % [DataDB.display_name(k), GameState._fmt(amt - got)])
	# g-4：到家时背包里剩的补给（卸货之前记）
	for k in ["food", "water"]:
		ex()["home_" + k] = int(floor(bag(k) + 0.001))
	ex()["backpack"] = {}
	_end_trip("returned")
	ex()["team"] = []
	ex()["active"] = false
	ex()["floor"] = ""
	ex()["room"] = ""
	ex()["pending_event"] = ""
	GameState.add_log(reason if reason != "" else "你们回到了大厅，把背包里的东西放进仓库。")
	if not lost.is_empty():
		GameState.add_log("仓库放不下，丢掉了：" + "，".join(lost))
	AssetDB.play_music("lobby")


## 全灭（已确认规则）：背包清空、主角 HP = on_team_wipe.hero_hp、关键道具不受影响、活着的队员回到大厅、阵亡的已在阵亡时移除。
## 活着回来的队员回到原岗位；阵亡的队员出发时已从原岗位扣掉，不再恢复（等于该岗位 -1）。
func _restore_team_jobs() -> void:
	for m in ex()["team"]:
		var job := str(m.get("job", GameState.DEFAULT_JOB))
		if job != GameState.DEFAULT_JOB and float(m.get("hp", 0)) > 0.0:
			GameState.jobs[job] = int(GameState.jobs.get(job, 0)) + 1


func wipe() -> void:
	_restore_team_jobs()
	var w = DataDB.cfg("on_team_wipe", {})
	if not (w is Dictionary):
		w = {}
	var left := false
	if bool(w.get("lose_backpack", true)):
		left = _leave_remains(backpack().duplicate())
		ex()["backpack"] = {}
	ex()["hero"]["hp"] = float(w.get("hero_hp", 1))
	ex()["combat"] = {}
	for m in ex()["team"].duplicate():
		if float(m.get("hp", 0)) <= 0.0:
			_member_dies(m, false)
	_end_trip("wiped")
	ex()["team"] = []
	ex()["active"] = false
	ex()["floor"] = ""
	ex()["room"] = ""
	ex()["pending_event"] = ""
	GameState.add_log("你在大厅醒来，是幸存者们把你拖了回来。" + ("背包留在了倒下的地方（遗骸），可以回去取。" if left else "背包里的东西全丢了。"))
	AssetDB.play_music("lobby")


func _member_dies(m: Dictionary, log_it: bool = true) -> void:
	ex()["team"].erase(m)
	var r := roster()
	for i in r.size():
		if int(r[i].get("id", -1)) == int(m.get("id", -2)):
			r.remove_at(i)
			break
	GameState.population = maxi(0, GameState.population - 1)
	_stat("member_deaths")
	if log_it:
		GameState.add_log("%s 倒下了，再也没有起来。" % str(m.get("name", "队员")))


func team_size() -> int:
	return 1 + ex()["team"].size()


func move_cost() -> Dictionary:
	return move_cost_for(team_size())


## 每走一步的补给消耗；队伍人数（含主角）达到 large_team_size 时用 large
func move_cost_for(size: int) -> Dictionary:
	var mc: Dictionary = team_cfg().get("move_cost", {})
	# size 为含主角的人数；team.move_cost.counts_hero = false 时不算主角
	if not bool(mc.get("counts_hero", true)):
		size -= 1
	if size >= int(mc.get("large_team_size", 3)):
		return mc.get("large", {})
	return mc.get("small", {})


## team.move_seconds：每走一步的实时耗时（秒）；没写或 0 时移动瞬间完成。
func move_seconds() -> float:
	return maxf(0.0, float(team_cfg().get("move_seconds", 0)))


## team.room_search_seconds：进入未清空、没有敌人的房间后搜索的耗时（秒）；没写或 0 时立即完成。
func search_seconds() -> float:
	return maxf(0.0, float(team_cfg().get("room_search_seconds", 0)))


func is_walking() -> bool:
	return active() and not walk_path().is_empty()


func is_searching() -> bool:
	return active() and not ex().get("search", {}).is_empty()


func busy() -> bool:
	return is_walking() or is_searching()


## 行进 / 搜索进度 0..1（界面进度条用）；不忙时为 0。
func busy_progress() -> float:
	var a: Dictionary = ex().get("walk", {}) if is_walking() else (ex().get("search", {}) if is_searching() else {})
	if a.is_empty():
		return 0.0
	return clampf(float(a.get("t", 0)) / maxf(0.001, float(a.get("dur", 1))), 0.0, 1.0)


func can_move(to: String) -> bool:
	if not can_walk() or not is_open(to):
		return false
	var cur := str(ex()["room"])
	if cur == "":   # 站在走廊上：只能去走廊两头的房间
		return corridor_between(str(ex()["floor"]), pos()).has(to)
	return neighbors(cur).has(to)


## 房间级移动（脚本玩家 / 旧接口）：沿格子走到相邻房间的中心格，到了自动搜索
func move(to: String) -> bool:
	if not can_move(to):
		return false
	var p := tile_path(str(ex()["floor"]), pos(), {_key(DataDB.room_floor(to), room_center(to)): true}, false)
	return _start_walk(p, "search", false)


func _arrive(to: String) -> void:
	var prev_floor := str(ex().get("floor", ""))
	ex()["room"] = to
	ex()["floor"] = DataDB.room_floor(to)
	if prev_floor != "" and prev_floor != str(ex()["floor"]):
		GameState.add_log("你们来到了%s。" % str(DataDB.map(str(ex()["floor"])).get("name", ex()["floor"])))
	_enter(to)


func _pay_step() -> void:
	var cost := move_cost()
	if not bag_spend(cost):
		ex()["trip_starved"] = true
		for k in cost:
			bag_add(k, -minf(bag(k), float(cost[k])))
		var dmg := float(wm_cfg().get("no_supply_damage_per_supply_step", team_cfg().get("no_supply_damage_per_move", 2)))
		GameState.add_log("补给耗尽，大家又饿又渴（全员 -%s HP）。" % GameState._fmt(dmg))
		_starving = true
		damage_all(dmg)
		_starving = false


## 走进房间的任意一格：没打过的敌人立刻开战（走路暂停，打完接着走）。返回 true 表示行进被打断。
func _enter(id: String) -> bool:
	var r := room(id)
	var st := room_state(id)
	var first := not bool(st["visited"])
	st["visited"] = true
	room_entered.emit(id)
	if first:
		GameState.add_log("你们进入了%s。" % str(r.get("name", id)))
	if not bool(st["cleared"]) and not bool(st.get("defeated", false)) and not r.get("enemies", []).is_empty():
		ex()["resume"] = ex().get("walk", {}).duplicate(true)
		ex()["walk"] = {}
		start_combat(r["enemies"], false)
		return true
	if not bool(st["cleared"]) and r.has("exit_to") and r.get("loot", {}).is_empty() and not r.has("event"):
		st["cleared"] = true   # 楼梯 / 电梯：只是通道，不搜索
		st["looted"] = true
	elif bool(st["cleared"]) and bool(r.get("safe_room", false)):
		heal_all()
	return false


## 房间搜索时长 = team.room_search_seconds + team.search_seconds_per_loot_slot × 房间 loot 占用的格数（按 stack_per_slot）。
## 只在房间第一次被搜索时计算；之后回来捡剩下的物资是即时的。
func room_search_duration(id: String) -> float:
	var per := float(team_cfg().get("search_seconds_per_loot_slot", 0))
	var loot: Dictionary = room(id).get("loot", {})
	var slots := 0
	for k in loot:
		slots += slots_of_amount(str(k), float(loot[k]))
	return search_seconds() + per * float(slots)


## 清空房间：有 room_search_seconds 时先搜索一段时间，结束后才 _on_cleared。
func _begin_clear(id: String) -> void:
	var dur := room_search_duration(id)
	if dur > 0.0 and active():
		ex()["search"] = {"room": id, "t": 0.0, "dur": dur}
		GameState.add_log("你们开始搜索%s。" % str(room(id).get("name", id)))
		return
	_on_cleared(id)


func heal_all() -> void:
	ex()["hero"]["hp"] = hero_max_hp()
	for m in ex()["team"]:
		m["hp"] = float(m.get("max_hp", member_hp_max()))
	GameState.add_log("安全屋里能喘口气，大家的伤都处理好了。")


## 房间清空后：剧情碎片、武器护甲、关键道具直接拿；普通物资进房间“地上”，玩家选择带走；再触发房间事件。
func _on_cleared(id: String) -> void:
	var r := room(id)
	var st := room_state(id)
	st["cleared"] = true
	if bool(r.get("boss", false)):
		for e in r.get("enemies", []):
			GameState.set_boss_dead(str(e))
	if not bool(st["looted"]):
		st["looted"] = true
		if r.has("lore"):
			pick_lore(int(r["lore"]))
		if r.has("weapon"):
			GameState.gain_weapon(str(r["weapon"]))
		if r.has("armor"):
			GameState.gain_armor(str(r["armor"]))
		var loot: Dictionary = r.get("loot", {})
		for k in loot:
			if DataDB.is_key_item(k):
				GameState.add_resource(k, float(loot[k]))
				GameState.add_log("拿到了关键道具：%s。" % DataDB.display_name(k))
				AssetDB.play_sfx("keycard_swipe")
			else:
				st["pile"][k] = float(st["pile"].get(k, 0)) + float(loot[k])
		if not st["pile"].is_empty():
			GameState.add_log("地上能找到：%s。" % GameState.format_cost(st["pile"]))
	if bool(r.get("safe_room", false)):
		heal_all()
	if r.has("event") and not bool(st["event_done"]):
		start_room_event(str(r["event"]))


func pick_lore(n: int) -> void:
	if GameState.lore_fragments.has(n):
		return
	GameState.lore_fragments.append(n)
	GameState.add_log("【碎片 #%d】%s" % [n, DataDB.lore_fragment(n)])


func pile() -> Dictionary:
	if not active():
		return {}
	var rm := current_remains()
	if not rm.is_empty() and bool(rm["opened"]) and not (rm["pile"] as Dictionary).is_empty():
		return rm["pile"]
	var c := current_cache()
	if not c.is_empty():
		return c["pile"]
	return room_state(str(ex()["room"]))["pile"] if str(ex()["room"]) != "" else {}


## 从地上拿到背包，受背包格数限制。amount < 0 表示能拿多少拿多少。返回实际拿了多少。
func take(res_id: String, amount: float = -1.0) -> float:
	if not active() or in_combat():
		return 0.0
	var p := pile()
	var have := float(p.get(res_id, 0))
	var n := have if amount < 0 else minf(amount, have)
	n = minf(n, bag_room_for(res_id))
	n = floorf(n + 0.0001)
	if n <= 0:
		return 0.0
	bag_add(res_id, n)
	if have - n <= 0.0001:
		p.erase(res_id)
	else:
		p[res_id] = have - n
	return n


func take_all() -> void:
	for k in pile().keys():
		take(k)


## 放下背包里的东西到当前房间地上（腾格子）
func drop(res_id: String, amount: float = 1.0) -> void:
	if not active() or in_combat():
		return
	var n := minf(amount, bag(res_id))
	if n <= 0 or (current_cache().is_empty() and str(ex()["room"]) == ""):
		return
	bag_add(res_id, -n)
	var p := pile()
	p[res_id] = float(p.get(res_id, 0)) + n


func can_fortify() -> bool:
	if not active() or in_combat():
		return false
	var id := str(ex()["room"])
	var f = DataDB.table("fortify", {})
	return bool(room(id).get("fortify", false)) and room_state(id)["cleared"] and not GameState.is_fortified(id) \
		and f is Dictionary and _fortify_can_afford(f.get("cost", {})) \
		and GameState.cond_met(f.get("requires", {})) and _gate_met(f.get("requires_resources", {})) \
		and GameState.cond_met(room(id).get("fortify_requires", {})) and _gate_met(room(id).get("fortify_requires_resources", {}))


## 可选的资源门槛：{"scrap": 10} 表示基地仓库至少有这么多（不消耗）。没写则不限制。
func _gate_met(gate) -> bool:
	if not (gate is Dictionary):
		return true
	for k in gate:
		if GameState.res(str(k)) + 0.0001 < float(gate[k]):
			return false
	return true


## fortify.cost_source："base"（已确认）从基地仓库扣，"backpack" 从背包扣。
func _fortify_from_base() -> bool:
	return str(DataDB.table("fortify", {}).get("cost_source", "base")) == "base"


func _fortify_can_afford(cost: Dictionary) -> bool:
	return GameState.can_afford(cost) if _fortify_from_base() else bag_can_afford(cost)


## 设防：花费从基地仓库扣（fortify.cost）。效果由 GameState 的查询函数按 fortified 列表自动生效。
func fortify() -> bool:
	if not can_fortify():
		return false
	var id := str(ex()["room"])
	var cost: Dictionary = DataDB.table("fortify", {}).get("cost", {})
	if _fortify_from_base():
		GameState.spend(cost)
	else:
		bag_spend(cost)
	ex()["fortified"].append(id)
	GameState.add_log("%s 设防完成，成了据点的一部分。" % str(room(id).get("name", id)))
	return true


func in_safe_room() -> bool:
	return active() and not in_combat() and bool(room(str(ex()["room"])).get("safe_room", false)) and room_state(str(ex()["room"]))["cleared"]


func return_from_safe_room() -> bool:
	if not in_safe_room() or not bool(wm_cfg().get("safe_room_teleport", true)):
		return false
	go_home("你们从安全屋的通道直接回到了大厅。")
	return true


## 房间级回程（脚本玩家规划用）：走到最近的结算房间（大厅或可作出发点的已清空楼梯 / 电梯）
func path_home() -> Array:
	var start := str(ex().get("room", ""))
	var best := []
	var found := false
	# 回家点按 world_map.home_points（bank_rooms），不按出发点
	for id in bank_rooms():
		if str(id) == start:
			return []
		var p := find_path(start, str(id), true)
		if p.is_empty():
			p = find_path(start, str(id), false)
		if not p.is_empty() and (not found or p.size() < best.size()):
			best = p
			found = true
	return best


func find_path(start: String, goal: String, visited_only: bool) -> Array:
	if start == "" or goal == "":
		return []
	var prev := {start: ""}
	var q := [start]
	while not q.is_empty():
		var cur: String = q.pop_front()
		if cur == goal:
			break
		for n in neighbors(cur):
			if prev.has(n) or not is_open(n):
				continue
			if visited_only and not room_state(n)["visited"] and n != goal:
				continue
			prev[n] = cur
			q.append(n)
	if not prev.has(goal):
		return []
	var path := []
	var c := goal
	while c != start:
		path.push_front(c)
		c = prev[c]
	return path


## “返回”：沿最短路走回结算点（没有一键回城），到了自动结算
func retreat() -> bool:
	if not can_walk():
		return false
	if at_bank_point():
		if bool(room(str(ex()["room"])).get("base", false)):
			go_home()
			return true
		return bank()
	return _start_walk(return_route(), "", true)


# ================= 房间事件 =================

func start_room_event(eid: String) -> void:
	var e := DataDB.row("events", eid)
	var st := room_state(str(ex()["room"]))
	if e.is_empty():
		st["event_done"] = true
		return
	var ch = e.get("chance", null)
	if (ch is float or ch is int) and GameState.rng.randf() >= float(ch):
		st["event_done"] = true
		return
	GameState.add_log(str(e.get("text", "")))
	if e.get("choices", []).is_empty():
		st["event_done"] = true
		_apply(e.get("effect", {}), false)
	else:
		ex()["pending_event"] = eid


func room_event_choices() -> Array:
	var eid := str(ex().get("pending_event", ""))
	return DataDB.row("events", eid).get("choices", []) if eid != "" else []


func can_choose_room(i: int) -> bool:
	var ch := room_event_choices()
	return i >= 0 and i < ch.size() and bag_can_afford(ch[i].get("cost", {}))


func choose_room_event(i: int) -> bool:
	if not can_choose_room(i):
		return false
	var c: Dictionary = room_event_choices()[i]
	bag_spend(c.get("cost", {}))
	ex()["pending_event"] = ""
	room_state(str(ex()["room"]))["event_done"] = true
	_apply(c, true)
	return true


## 探险中的事件结果：掉落进当前房间地上，战斗在当前房间开打，team_damage 扣全队。
func _apply(o: Dictionary, is_choice: bool) -> void:
	GameState.outcome_context = "expedition"
	GameState._apply_outcome(o, is_choice)
	GameState.outcome_context = ""


func add_event_loot(loot: Dictionary) -> void:
	var p := pile()
	for k in loot:
		if DataDB.is_key_item(k):
			GameState.add_resource(k, float(loot[k]))
		else:
			p[k] = float(p.get(k, 0)) + float(loot[k])
	GameState.add_log("找到了：%s。" % GameState.format_cost(loot))


# ================= 战斗 =================

func hero_max_hp() -> float:
	return GameState.armor_max_hp(str(ex()["hero"]["armor"]))


func combat() -> Dictionary:
	if not ex().has("combat") or not (ex()["combat"] is Dictionary):
		ex()["combat"] = {}
	return ex()["combat"]


func _new_enemy(eid: String) -> Dictionary:
	var e := DataDB.row("enemies", eid)
	return {"id": eid, "hp": float(e.get("hp", 1)), "max_hp": float(e.get("hp", 1)), "t": float(e.get("interval", 2.0)), "regen_t": 0.0}


func start_combat(enemy_ids: Array, at_base: bool) -> void:
	var enemies := []
	for eid in enemy_ids:
		enemies.append(_new_enemy(str(eid)))
	var members_t := []
	for m in ex()["team"]:
		members_t.append(0.5)
	ex()["combat"] = {"active": true, "at_base": at_base, "enemies": enemies, "hero_cd": {}, "meds_cd": 0.0,
		"members_t": members_t, "elapsed": 0.0, "target": 0, "summoned": false}
	var names := []
	for e in enemies:
		names.append(DataDB.display_name(str(e["id"])))
	GameState.add_log("遭遇：" + "、".join(names) + "！")
	var boss := false
	for e in enemies:
		boss = boss or bool(DataDB.row("enemies", str(e["id"])).get("boss", false))
	AssetDB.play_music("boss" if boss else "explore")
	combat_started.emit()


## 主角可用的武器按钮：已装备的 + 拳头（fist_uses_slot = false 时拳头永远在，不占格）
func hero_weapons() -> Array:
	var out: Array = ex()["hero"]["weapons"].duplicate()
	if not bool(team_cfg().get("fist_uses_slot", true)) and not out.has("fist"):
		out.append("fist")
	return out


func _wallet_can(cost: Dictionary) -> bool:
	return GameState.can_afford(cost) if bool(combat().get("at_base", false)) else bag_can_afford(cost)


func _wallet_spend(cost: Dictionary) -> bool:
	return GameState.spend(cost) if bool(combat().get("at_base", false)) else bag_spend(cost)


func weapon_cd(w: String) -> float:
	return float(combat().get("hero_cd", {}).get(w, 0.0))


func can_attack(w: String) -> bool:
	if not in_combat() or not hero_weapons().has(w) or weapon_cd(w) > 0.0:
		return false
	return _wallet_can(DataDB.row("weapons", w).get("uses", {}))


func alive_enemies() -> Array:
	var out := []
	for e in combat().get("enemies", []):
		if float(e["hp"]) > 0.0:
			out.append(e)
	return out


func _target() -> Dictionary:
	var al := alive_enemies()
	if al.is_empty():
		return {}
	var i := clampi(int(combat().get("target", 0)), 0, combat()["enemies"].size() - 1)
	var t: Dictionary = combat()["enemies"][i]
	return t if float(t["hp"]) > 0.0 else al[0]


func set_target(i: int) -> void:
	combat()["target"] = i


func attack(w: String) -> bool:
	if not can_attack(w):
		return false
	var wr := DataDB.row("weapons", w)
	_wallet_spend(wr.get("uses", {}))
	combat()["hero_cd"][w] = float(wr.get("cooldown", 2.0))
	var t := _target()
	_hit_enemy(t, float(wr.get("damage", 1)), float(wr.get("stun", 0.0)))
	AssetDB.play_sfx("weapon_" + w)
	_finish_hits()
	return true


func _hit_enemy(e: Dictionary, dmg: float, stun: float) -> void:
	if e.is_empty() or float(e["hp"]) <= 0.0:
		return
	e["hp"] = maxf(0.0, float(e["hp"]) - dmg)
	if stun > 0.0:
		e["t"] = float(e["t"]) + stun
	if float(e["hp"]) <= 0.0:
		var er := DataDB.row("enemies", str(e["id"]))
		GameState.add_log("%s 倒下了。" % str(er.get("name", e["id"])))
		AssetDB.play_sfx("enemy_death")
		var od: Dictionary = er.get("on_death", {})
		if od.has("team_damage") and in_combat():
			# 先不结算：等胜利判定之后再爆，避免爆炸把胜利变成全灭
			var pend: Array = combat().get("pending_explosions", [])
			pend.append({"damage": float(od["team_damage"]), "non_lethal": bool(od.get("non_lethal", false))})
			combat()["pending_explosions"] = pend


## 队员武器：team_level 对应武器；需要弹药且背包里没有时按 config.team_out_of_ammo 处理（melee→fallback_weapon，stop→不攻击）
func member_weapon() -> String:
	var row := GameState.team_level_row()
	var w := str(row.get("weapon", "fist"))
	var uses: Dictionary = DataDB.row("weapons", w).get("uses", {})
	if uses.is_empty() or _wallet_can(uses):
		return w
	if str(DataDB.cfg("team_out_of_ammo", "melee")) == "melee":
		return str(row.get("fallback_weapon", "fist"))
	return ""


func use_meds() -> bool:
	var hero: Dictionary = ex()["hero"]
	var cost := {"meds": 1}
	if in_combat():
		if float(combat().get("meds_cd", 0)) > 0.0 or not _wallet_can(cost):
			return false
		_wallet_spend(cost)
		combat()["meds_cd"] = float(team_cfg().get("meds_cooldown", 5))
	elif active():
		if not bag_spend(cost):
			return false
	elif not GameState.spend(cost):
		return false
	hero["hp"] = minf(hero_max_hp(), float(hero["hp"]) + float(team_cfg().get("meds_heal", 10)))
	return true


func damage_all(d: float, non_lethal: bool = false) -> void:
	var team: Array = ex()["team"]
	for i in range(team.size() - 1, -1, -1):
		var m: Dictionary = team[i]
		m["hp"] = float(m["hp"]) - d
		if non_lethal:
			m["hp"] = maxf(1.0, float(m["hp"]))
		elif float(m["hp"]) <= 0.0:
			_member_dies(m)
			_remove_member_timer(i)
	_damage_hero(d, non_lethal)


## 队员阵亡后，同步删掉它在战斗里的攻击计时，后面队员的计时才不会错位。
func _remove_member_timer(i: int) -> void:
	if not in_combat():
		return
	var mt: Array = combat().get("members_t", [])
	if i >= 0 and i < mt.size():
		mt.remove_at(i)


var _pending_explosions: Array = []


## 把攒下的死亡爆炸结算掉。战斗已胜利结束时一律不致死（最低 1 HP，不会全灭）。
func _resolve_explosions(after_victory: bool) -> void:
	var pend: Array = _pending_explosions
	_pending_explosions = []
	for x in pend:
		var nl := bool(x["non_lethal"]) or after_victory
		GameState.add_log("它爆开了，全队 -%s HP。" % GameState._fmt(float(x["damage"])))
		damage_all(float(x["damage"]), nl)


## 攻击结算：先判胜利（清空房间、给战利品/关键道具），再结算死亡爆炸。
func _finish_hits() -> bool:
	if in_combat():
		_pending_explosions = combat().get("pending_explosions", [])
		combat()["pending_explosions"] = []
	var won := _check_win()
	if not _pending_explosions.is_empty():
		_resolve_explosions(won)
	return won


func _damage_hero(d: float, non_lethal: bool = false) -> void:
	var hero: Dictionary = ex()["hero"]
	hero["hp"] = float(hero["hp"]) - d
	if non_lethal:
		hero["hp"] = maxf(1.0, float(hero["hp"]))
	elif float(hero["hp"]) <= 0.0:
		if _starving and not in_combat():
			starve_wipe()
			return
		var at_base := bool(combat().get("at_base", false))
		combat()["active"] = false
		combat_ended.emit(false)
		if at_base:
			hero["hp"] = float(DataDB.cfg("on_team_wipe", {}).get("hero_hp", 1))
			ex()["combat"] = {}
			GameState.add_log("你被扑倒在地，幸存者们把它赶了出去。")
		else:
			wipe()


func _advance_timed(dt: float) -> void:
	if not active():
		ex()["walk"] = {}
		ex()["search"] = {}
		return
	if is_walking():
		var w: Dictionary = ex()["walk"]
		w["t"] = float(w["t"]) + dt
		if float(w["t"]) >= float(w["dur"]):
			w["t"] = float(w["t"]) - float(w["dur"])
			var step: Array = (w["path"] as Array).pop_front()
			_arrive_tile(step)
		return
	if is_searching():
		var sr: Dictionary = ex()["search"]
		sr["t"] = float(sr["t"]) + dt
		if float(sr["t"]) >= float(sr["dur"]):
			_finish_search()


func advance(dt: float) -> void:
	_advance_timed(dt)
	if not in_combat():
		return
	var c := combat()
	c["elapsed"] = float(c["elapsed"]) + dt
	for w in c["hero_cd"].keys():
		c["hero_cd"][w] = maxf(0.0, float(c["hero_cd"][w]) - dt)
	c["meds_cd"] = maxf(0.0, float(c.get("meds_cd", 0)) - dt)
	# 队员自动攻击
	var team: Array = ex()["team"]
	while c["members_t"].size() < team.size():
		c["members_t"].append(0.5)
	for i in team.size():
		c["members_t"][i] = float(c["members_t"][i]) - dt
		if float(c["members_t"][i]) <= 0.0:
			var w := member_weapon()
			if w == "":
				c["members_t"][i] = 1.0
				continue
			var wr := DataDB.row("weapons", w)
			_wallet_spend(wr.get("uses", {}))
			c["members_t"][i] = float(c["members_t"][i]) + float(wr.get("cooldown", 2.0))
			_hit_enemy(_target(), float(wr.get("damage", 1)), 0.0)
			if not in_combat():
				break
	if _finish_hits():
		return
	# 敌人
	for e in c["enemies"].duplicate():
		if float(e["hp"]) <= 0.0 or not in_combat():
			continue
		var er := DataDB.row("enemies", str(e["id"]))
		var interval := float(er.get("interval", 2.0))
		var ph: Dictionary = er.get("phase2", {})
		var in_ph2 := not ph.is_empty() and float(e["hp"]) < float(e["max_hp"]) * float(ph.get("hp_below", 0))
		if in_ph2 and ph.has("interval"):
			interval = float(ph["interval"])
		if in_ph2 and ph.has("regen"):
			e["regen_t"] = float(e["regen_t"]) + dt
			var every := float(ph["regen"].get("every", 10))
			if float(e["regen_t"]) >= every:
				e["regen_t"] = float(e["regen_t"]) - every
				e["hp"] = minf(float(e["max_hp"]), float(e["hp"]) + float(ph["regen"].get("amount", 0)))
		var sm: Dictionary = er.get("summon", {})
		if not sm.is_empty() and not bool(e.get("summoned", false)) and float(c["elapsed"]) >= float(sm.get("after", 0)):
			e["summoned"] = true
			c["enemies"].append(_new_enemy(str(sm.get("enemy", ""))))
			GameState.add_log("%s 的嚎叫引来了%s。" % [str(er.get("name", "")), DataDB.display_name(str(sm.get("enemy", "")))])
		e["t"] = float(e["t"]) - dt
		if float(e["t"]) <= 0.0:
			e["t"] = float(e["t"]) + interval
			_enemy_attack(e, er)


func _enemy_attack(e: Dictionary, er: Dictionary) -> void:
	var team: Array = ex()["team"]
	var pick := GameState.rng.randi_range(0, team.size())   # 0 = 主角
	var dmg := float(er.get("damage", 1))
	AssetDB.play_sfx("hit_taken")
	if pick == 0 or team.is_empty():
		_damage_hero(dmg)
		var oh: Dictionary = er.get("on_hit", {})
		if oh.has("hero_cooldown_add") and in_combat():
			for w in hero_weapons():
				combat()["hero_cd"][w] = weapon_cd(w) + float(oh["hero_cooldown_add"])
	else:
		var m: Dictionary = team[pick - 1]
		m["hp"] = float(m["hp"]) - dmg
		if float(m["hp"]) <= 0.0:
			_member_dies(m)
			_remove_member_timer(pick - 1)


func _check_win() -> bool:
	if not in_combat() or not alive_enemies().is_empty():
		return false
	var at_base := bool(combat().get("at_base", false))
	ex()["combat"] = {}
	AssetDB.play_sfx("victory_jingle")
	combat_ended.emit(true)
	if at_base:
		GameState.add_log("门口安静下来了。")
		AssetDB.play_music("lobby")
	elif active():
		AssetDB.play_music("explore")
		var rid := str(ex()["room"])
		var st := room_state(rid)
		st["defeated"] = true
		if bool(room(rid).get("boss", false)):
			for e in room(rid).get("enemies", []):
				GameState.set_boss_dead(str(e))
		var rs: Dictionary = ex().get("resume", {})
		ex()["resume"] = {}
		if not rs.get("path", []).is_empty():
			ex()["walk"] = rs
		elif str(rs.get("then", "")) == "search" or pos() == room_center(rid):
			search_room()
	return true


# ================= 大地图（design §6.2 / config.world_map） =================
# 每个房间放大成 room_block×room_block 的一块，相邻房间之间是 corridor_width 宽的走廊；房间中心格 = 原来的房间节点。
# 位置 ex.pos=[x,y]（ex.floor 为楼层）；迷雾 ex.fog[floor] = "0/1" 字符串（W×H）；散点 ex.caches[floor]；
# 行进 ex.walk = {path:[[floor,x,y]...], t, dur, then, home}；走过格数 ex.tiles（每 tiles_per_supply_step 格扣一次补给）。

var _tiles: Dictionary = {}      # floor -> {Vector2i: {"kind": "room"/"corridor", "room": id}}
var _starving := false


func wm_cfg() -> Dictionary:
	var w = DataDB.cfg("world_map", {})
	return w if w is Dictionary else {}


func map_size() -> Vector2i:
	var s = wm_cfg().get("size", [15, 11])
	return Vector2i(int(s[0]), int(s[1]))


func room_block() -> int:
	return maxi(1, int(wm_cfg().get("room_block", 3)))


func pitch() -> int:
	return room_block() + maxi(1, int(wm_cfg().get("corridor_width", 1)))


func tile_seconds() -> float:
	return maxf(0.0, float(wm_cfg().get("tile_seconds", 3)))


func tiles_per_step() -> int:
	return maxi(1, int(wm_cfg().get("tiles_per_supply_step", 3)))


func _build_tiles() -> void:
	var b := room_block()
	var cw := pitch() - b
	for f in DataDB.MAP_IDS:
		var t := {}
		for r in DataDB.map(f).get("rooms", []):
			var p := Vector2i(int(r["pos"][0]), int(r["pos"][1]))
			for dy in b:
				for dx in b:
					t[Vector2i(p.x * pitch() + dx, p.y * pitch() + dy)] = {"kind": "room", "room": str(r["id"])}
		var g: Dictionary = _grid.get(f, {})
		for p in g:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				if not g.has(p + d):
					continue
				for i in cw:
					var v: Vector2i
					if d.x == 1:
						v = Vector2i(p.x * pitch() + b + i, p.y * pitch() + b / 2)
					else:
						v = Vector2i(p.x * pitch() + b / 2, p.y * pitch() + b + i)
					t[v] = {"kind": "corridor", "room": "", "between": [g[p], g[p + d]]}
		_tiles[f] = t


func room_center(id: String) -> Vector2i:
	var p := room_pos(id)
	return Vector2i(p.x * pitch() + room_block() / 2, p.y * pitch() + room_block() / 2)


func tile_kind(f: String, v: Vector2i) -> String:
	return str(_tiles.get(f, {}).get(v, {}).get("kind", ""))


func tile_room(f: String, v: Vector2i) -> String:
	return str(_tiles.get(f, {}).get(v, {}).get("room", ""))


func corridor_between(f: String, v: Vector2i) -> Array:
	return _tiles.get(f, {}).get(v, {}).get("between", [])


func passable(f: String, v: Vector2i) -> bool:
	var k := tile_kind(f, v)
	if k == "corridor":
		return true
	return k == "room" and is_open(tile_room(f, v))


## 布局签名（测试用：同样的数据必须生成同样的地图）
func layout_signature(f: String) -> String:
	var s := map_size()
	var out := ""
	for y in s.y:
		for x in s.x:
			var k := tile_kind(f, Vector2i(x, y))
			out += "#" if k == "" else ("." if k == "corridor" else "r")
		out += "\n"
	return out


func pos() -> Vector2i:
	var p = ex().get("pos", [])
	return Vector2i(int(p[0]), int(p[1])) if p is Array and p.size() == 2 else Vector2i(-1, -1)


func _key(f: String, v: Vector2i) -> String:
	return "%s:%d:%d" % [f, v.x, v.y]


## 可走的相邻格；楼梯 / 电梯房间中心格和另一层的对应房间中心格相连（另一层开放、两边都开锁时）
func tile_neighbors(f: String, v: Vector2i) -> Array:
	var out := []
	for d in DIRS:
		if passable(f, v + d):
			out.append([f, v + d])
	var rid := tile_room(f, v)
	if rid != "" and v == room_center(rid) and room(rid).has("exit_to"):
		var other := str(room(rid)["exit_to"])
		var of := DataDB.room_floor(other)
		if STAGE_FLOORS.has(of) and is_open(other) and is_open(rid):
			out.append([of, room_center(other)])
	return out


## 广度优先寻路。goals: key -> true。revealed_only：只走已点亮的格子（目标格除外）。返回 [[floor, x, y], ...]（不含起点）
func tile_path(f: String, v: Vector2i, goals: Dictionary, revealed_only: bool) -> Array:
	var start := _key(f, v)
	if goals.has(start):
		return []
	var prev := {start: null}
	var q := [[f, v]]
	var found := ""
	while not q.is_empty():
		var c: Array = q.pop_front()
		for n in tile_neighbors(str(c[0]), c[1]):
			var k := _key(str(n[0]), n[1])
			if prev.has(k):
				continue
			if revealed_only and not goals.has(k) and not is_revealed(str(n[0]), n[1]):
				continue
			prev[k] = [_key(str(c[0]), c[1]), n]
			if goals.has(k):
				found = k
				q.clear()
				break
			q.append(n)
	if found == "":
		return []
	var path := []
	var cur := found
	while cur != start:
		var e: Array = prev[cur]
		path.push_front([str(e[1][0]), int(e[1][1].x), int(e[1][1].y)])
		cur = str(e[0])
	return path


## 从一格出发到所有可走格的最短步数（广度优先，一次算完；key 同 _key）。
func tile_distances(f: String, v: Vector2i) -> Dictionary:
	var dist := {_key(f, v): 0}
	var q := [[f, v]]
	var i := 0
	while i < q.size():
		var c: Array = q[i]
		i += 1
		var d: int = dist[_key(str(c[0]), c[1])]
		for n in tile_neighbors(str(c[0]), c[1]):
			var k := _key(str(n[0]), n[1])
			if not dist.has(k):
				dist[k] = d + 1
				q.append(n)
	return dist


# ---- 迷雾 ----
func _fog_str(f: String) -> String:
	if not (ex().get("fog") is Dictionary):
		ex()["fog"] = {}
	var s := map_size()
	var fs := str(ex()["fog"].get(f, ""))
	if fs.length() != s.x * s.y:
		fs = "0".repeat(s.x * s.y)
		ex()["fog"][f] = fs
	return fs


func is_revealed(f: String, v: Vector2i) -> bool:
	var s := map_size()
	if v.x < 0 or v.y < 0 or v.x >= s.x or v.y >= s.y:
		return false
	return _fog_str(f)[v.y * s.x + v.x] == "1"


## 点亮 v 周围 reveal_radius（切比雪夫距离）的格子，返回新点亮的格数
func reveal(f: String, v: Vector2i) -> int:
	var s := map_size()
	var r := int(wm_cfg().get("reveal_radius", 2))
	var fs := _fog_str(f)
	var n := 0
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var x := v.x + dx
			var y := v.y + dy
			if x < 0 or y < 0 or x >= s.x or y >= s.y:
				continue
			var i := y * s.x + x
			if fs[i] != "1":
				fs[i] = "1"
				n += 1
	ex()["fog"][f] = fs
	return n


func revealed_count(f: String) -> int:
	return _fog_str(f).count("1")


# ---- 走廊散点（config.world_map.caches，种子固定，存档保存） ----
const CACHE_KINDS := ["box", "body", "cabinet"]


func caches(f: String) -> Array:
	if not (ex().get("caches") is Dictionary):
		ex()["caches"] = {}
	if ex()["caches"].has(f):
		return ex()["caches"][f]
	var cc: Dictionary = wm_cfg().get("caches", {})
	var spots := []
	for v in _tiles.get(f, {}):
		if tile_kind(f, v) == "corridor":
			spots.append(v)
	spots.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and a.x < b.x))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(ex().get("world_seed", "0")) + ":" + f)
	var table: Array = cc.get("loot_table", [])
	var out := []
	# config.world_map.caches.per_floor_override：按楼层覆盖数量，没列出的楼层用 per_floor
	var per_floor := int(cc.get("per_floor", 0))
	var ov = cc.get("per_floor_override", {})
	if ov is Dictionary and ov.has(f):
		per_floor = int(ov[f])
	for i in mini(per_floor, spots.size()):
		var j := rng.randi_range(i, spots.size() - 1)
		var tmp = spots[i]
		spots[i] = spots[j]
		spots[j] = tmp
		var v: Vector2i = spots[i]
		var loot: Dictionary = {}
		if not table.is_empty():
			loot = (table[rng.randi_range(0, table.size() - 1)] as Dictionary).duplicate()
		out.append({"x": v.x, "y": v.y, "kind": CACHE_KINDS[rng.randi_range(0, CACHE_KINDS.size() - 1)], "loot": loot, "opened": false, "pile": {}})
	ex()["caches"][f] = out
	return out


func cache_at(f: String, v: Vector2i) -> int:
	var cs := caches(f)
	for i in cs.size():
		if int(cs[i]["x"]) == v.x and int(cs[i]["y"]) == v.y:
			return i
	return -1


func current_cache() -> Dictionary:
	if not active():
		return {}
	var i := cache_at(str(ex()["floor"]), pos())
	return caches(str(ex()["floor"]))[i] if i >= 0 else {}


func can_search_cache() -> bool:
	var c := current_cache()
	return not c.is_empty() and not bool(c["opened"]) and not busy() and not in_combat() and str(ex().get("pending_event", "")) == ""


func search_cache() -> bool:
	if not can_search_cache():
		return false
	ex()["search"] = {"cache": cache_at(str(ex()["floor"]), pos()), "floor": str(ex()["floor"]), "t": 0.0,
		"dur": float(wm_cfg().get("caches", {}).get("search_seconds", 0))}
	if float(ex()["search"]["dur"]) <= 0.0:
		_finish_search()
	return true


# ---- 队伍遗骸（config.world_map.remains）：任何一次全灭，整个背包留在倒下的那一格 ----
func remains_cfg() -> Dictionary:
	var r = wm_cfg().get("remains", {})
	return r if r is Dictionary else {}


## expedition.remains[floor] = {x, y, pile, opened}；每层只保留一份。
func remains_map() -> Dictionary:
	if not (ex().get("remains") is Dictionary):
		ex()["remains"] = {}
	return ex()["remains"]


func remains_on(f: String) -> Dictionary:
	var r = remains_map().get(f, {})
	return r if r is Dictionary else {}


func remains_at(f: String, v: Vector2i) -> Dictionary:
	var r := remains_on(f)
	if not r.is_empty() and int(r["x"]) == v.x and int(r["y"]) == v.y:
		return r
	return {}


func current_remains() -> Dictionary:
	if not active():
		return {}
	return remains_at(str(ex()["floor"]), pos())


## 取回过、而且已经拿空 → 显示 team_remains_looted
func remains_looted(r: Dictionary) -> bool:
	return bool(r.get("opened", false)) and (r["pile"] as Dictionary).is_empty()


## 全灭时调用（背包清空之前）。remains.replace_older = true：本层旧遗骸直接被新的取代；false：新的物资并入旧遗骸那一格。
## 背包是空的不留遗骸（也不会顶掉旧的）。返回是否留下了遗骸。
func _leave_remains(items: Dictionary) -> bool:
	var rc := remains_cfg()
	if not bool(rc.get("on_any_wipe", false)) or items.is_empty():
		return false
	var f := str(ex().get("floor", ""))
	if f == "" or not (ex().get("pos") is Array) or (ex()["pos"] as Array).size() != 2:
		return false
	var old := remains_on(f)
	if not old.is_empty() and not bool(rc.get("replace_older", true)):
		for k in items:
			old["pile"][k] = float(old["pile"].get(k, 0)) + float(items[k])
		old["opened"] = false
		return true
	var v := pos()
	remains_map()[f] = {"x": v.x, "y": v.y, "pile": items, "opened": false}
	return true


func can_search_remains() -> bool:
	var r := current_remains()
	return not r.is_empty() and not bool(r["opened"]) and not busy() and not in_combat() and str(ex().get("pending_event", "")) == ""


## 取回遗骸：config.world_map.remains.pickup_seconds 秒后，物资按"地上物资"的规则进背包，放不下的留在原地。
func search_remains() -> bool:
	if not can_search_remains():
		return false
	ex()["search"] = {"remains": true, "floor": str(ex()["floor"]), "t": 0.0, "dur": maxf(0.0, float(remains_cfg().get("pickup_seconds", 0)))}
	if float(ex()["search"]["dur"]) <= 0.0:
		_finish_search()
	return true


# ---- 移动 ----
func _start_walk(path: Array, then_do: String, home: bool) -> bool:
	if path.is_empty():
		return false
	ex()["walk"] = {"path": path, "t": 0.0, "dur": tile_seconds(), "then": then_do, "home": home}
	ex()["resume"] = {}
	return true


func walk_path() -> Array:
	return ex().get("walk", {}).get("path", [])


func can_walk() -> bool:
	return active() and not in_combat() and not busy() and str(ex().get("pending_event", "")) == ""


## 点击地图：沿已点亮的格子寻路过去
func path_to_tile(f: String, v: Vector2i) -> Array:
	if not active() or not passable(f, v) or not is_revealed(f, v):
		return []
	return tile_path(str(ex()["floor"]), pos(), {_key(f, v): true}, true)


func walk_to(f: String, v: Vector2i) -> bool:
	if can_redirect() and _path_cancel("click_other_tile"):
		return _redirect_to(f, v)
	if not can_walk():
		return false
	return _start_walk(path_to_tile(f, v), "", false)


## 方向键 / WASD：走一格；正在走路径时（config.world_map.path_cancel 含 any_wasd_or_arrow）先取消当前路径再走这一格
func step_dir(d: Vector2i) -> bool:
	if can_redirect() and _path_cancel("any_wasd_or_arrow"):
		var wp := walk_path()
		var tf := str(wp[0][0])
		var t := Vector2i(int(wp[0][1]), int(wp[0][2]))
		if not passable(tf, t + d):
			cancel_walk()
			return false
		return _replace_path([wp[0], [tf, t.x + d.x, t.y + d.y]])
	if not can_walk():
		return false
	var f := str(ex()["floor"])
	if not passable(f, pos() + d):
		return false
	return _start_walk([[f, pos().x + d.x, pos().y + d.y]], "", false)


## config.world_map.path_cancel：哪些操作能取消正在走的路径（click_other_tile / any_wasd_or_arrow）。
func _path_cancel(what: String) -> bool:
	var pc = wm_cfg().get("path_cancel", [])
	return pc is Array and (pc as Array).has(what)


func can_redirect() -> bool:
	return is_walking() and not in_combat() and str(ex().get("pending_event", "")) == ""


## 走路时点了别的格子：先走完脚下这一格（保留进度），再从那里走新路径；点的就是当前终点则不动。
func _redirect_to(f: String, v: Vector2i) -> bool:
	var wp := walk_path()
	var last: Array = wp[wp.size() - 1]
	if str(last[0]) == f and int(last[1]) == v.x and int(last[2]) == v.y and str(ex()["walk"].get("then", "")) == "":
		return false
	if not passable(f, v) or not is_revealed(f, v):
		return false
	var tf := str(wp[0][0])
	var t := Vector2i(int(wp[0][1]), int(wp[0][2]))
	var rest := [] if (tf == f and t == v) else tile_path(tf, t, {_key(f, v): true}, true)
	if rest.is_empty() and not (tf == f and t == v):
		return false
	return _replace_path([wp[0]] + rest)


func _replace_path(path: Array) -> bool:
	var w: Dictionary = ex()["walk"]
	w["path"] = path
	w["then"] = ""
	w["home"] = false
	ex()["resume"] = {}
	return true


## 取消：走完当前这一格就停下
func cancel_walk() -> void:
	var p := walk_path()
	if p.size() > 1:
		ex()["walk"]["path"] = [p[0]]
	ex()["walk"]["then"] = ""
	ex()["walk"]["home"] = false


## 某条路走完要扣的补给（按累计格数，每 tiles_per_supply_step 格一次）
func cost_for_tiles(n: int) -> Dictionary:
	var steps := int((int(ex().get("tiles", 0)) % tiles_per_step() + n) / tiles_per_step())
	var mc := move_cost()
	var out := {}
	for k in mc:
		out[k] = float(mc[k]) * steps
	return out


## 结算点（回家点）房间：只读 config.world_map.home_points（design §6.2 补充）。
## 改规则只改数据，例如只算大厅：["f1_lobby"]。可用的写法同 expedition_start.entries：
##   房间 id；"cleared_elevator" = 已清空的电梯；"stair_or_elevator_room_cleared" / "cleared_stairs_or_elevator" = 已清空的楼梯和电梯。
## 没写 home_points 时只有大厅算。
func bank_rooms() -> Array:
	var hp = wm_cfg().get("home_points", [lobby_id()])
	if not (hp is Array):
		hp = [lobby_id()]
	return resolve_points(hp)


## 把 expedition_start.entries / world_map.home_points 的写法换成房间 id 列表（大厅永远可用作出发点，回家点必须写上）
func resolve_points(tokens: Array) -> Array:
	var out := []
	for e in tokens:
		var token := str(e)
		var stairs_too := token == "stair_or_elevator_room_cleared" or token == "cleared_stairs_or_elevator"
		if token == "cleared_elevator" or stairs_too:
			for f in STAGE_FLOORS:
				for r in DataDB.map(f).get("rooms", []):
					var id := str(r["id"])
					if not r.has("exit_to") or bool(r.get("base", false)) or out.has(id):
						continue
					if not stairs_too and not ("elevator" in id):
						continue
					if room_state(id)["cleared"] and floor_reachable(f):
						out.append(id)
		elif DataDB.room_floor(token) != "" and not out.has(token):
			if token == lobby_id() or bool(room(token).get("base", false)) or room_state(token)["cleared"]:
				out.append(token)
	return out


func bank_goals() -> Dictionary:
	var g := {}
	for id in bank_rooms():
		var f := DataDB.room_floor(str(id))
		if bool(room(str(id)).get("base", false)):
			for v in _tiles.get(f, {}):
				if tile_room(f, v) == str(id):
					g[_key(f, v)] = true
		else:
			g[_key(f, room_center(str(id)))] = true
	return g


func return_route() -> Array:
	if not active():
		return []
	var p := tile_path(str(ex()["floor"]), pos(), bank_goals(), true)
	if p.is_empty() and not at_bank_point():
		p = tile_path(str(ex()["floor"]), pos(), bank_goals(), false)
	return p


func at_bank_point() -> bool:
	return active() and bank_goals().has(_key(str(ex()["floor"]), pos()))


## 回程预计消耗：{"tiles": n, "cost": {...}, "ok": 背包够不够}
func return_cost() -> Dictionary:
	var n := return_route().size()
	var c := cost_for_tiles(n)
	return {"tiles": n, "cost": c, "ok": bag_can_afford(c)}


func can_bank() -> bool:
	return can_walk() and at_bank_point()


## 在楼梯 / 电梯结算点结算（大厅在走进去时自动结算）
func bank() -> bool:
	if not can_bank():
		return false
	go_home("你们从%s沿着清理好的路线回到大厅，把背包里的东西放进仓库。" % str(room(str(ex()["room"])).get("name", "")))
	return true


func _arrive_tile(step: Array) -> void:
	var f := str(step[0])
	var v := Vector2i(int(step[1]), int(step[2]))
	var prev_room := str(ex().get("room", ""))
	var prev_floor := str(ex().get("floor", ""))
	ex()["pos"] = [v.x, v.y]
	ex()["floor"] = f
	if prev_floor != "" and prev_floor != f:
		GameState.add_log("你们来到了%s。" % str(DataDB.map(f).get("name", f)))
	AssetDB.play_sfx("footstep")
	if reveal(f, v) > 0:
		AssetDB.play_sfx("fog_reveal")
	ex()["tiles"] = int(ex().get("tiles", 0)) + 1
	if int(ex()["tiles"]) % tiles_per_step() == 0:
		_pay_step()
		if not active():
			return
	var rid := tile_room(f, v)
	ex()["room"] = rid
	if rid != "" and rid != prev_room:
		if bool(room(rid).get("base", false)):
			go_home()
			return
		if _enter(rid):
			return
	if walk_path().is_empty():
		var w: Dictionary = ex().get("walk", {})
		ex()["walk"] = {}
		if str(w.get("then", "")) == "search":
			search_room()
		elif bool(w.get("home", false)) and at_bank_point():
			bank()


## 搜索当前房间：要先打完敌人；不在中心格时先走到中心格再搜
func room_needs_search(id: String) -> bool:
	if id == "" or bool(room(id).get("base", false)):
		return false
	var st := room_state(id)
	return not bool(st["cleared"]) and (bool(st.get("defeated", false)) or room(id).get("enemies", []).is_empty())


func search_room() -> bool:
	var id := str(ex().get("room", ""))
	if not can_walk() or not room_needs_search(id):
		return false
	if pos() != room_center(id):
		return _start_walk(tile_path(str(ex()["floor"]), pos(), {_key(str(ex()["floor"]), room_center(id)): true}, false), "search", false)
	_begin_clear(id)
	return true


func _finish_search() -> void:
	var sr: Dictionary = ex()["search"]
	ex()["search"] = {}
	if sr.has("remains"):
		var rm := remains_on(str(sr["floor"]))
		if rm.is_empty():
			return
		rm["opened"] = true
		AssetDB.play_sfx("cache_open")
		var before: Dictionary = (rm["pile"] as Dictionary).duplicate()
		take_all()
		var got := {}
		for k in before:
			var n := float(before[k]) - float(rm["pile"].get(k, 0))
			if n > 0.0:
				got[k] = n
		GameState.add_log("取回了遗骸里的东西：%s。%s" % [GameState.format_cost(got) if not got.is_empty() else "什么也没拿到",
			"（背包放不下的留在原地）" if not (rm["pile"] as Dictionary).is_empty() else ""])
	elif sr.has("cache"):
		var c: Dictionary = caches(str(sr["floor"]))[int(sr["cache"])]
		c["opened"] = true
		c["pile"] = (c["loot"] as Dictionary).duplicate()
		AssetDB.play_sfx("cache_open")
		var found: Dictionary = (c["pile"] as Dictionary).duplicate()
		# config.world_map.caches.pickup = "auto_overflow_on_ground"：直接进背包，放不下的留在地上
		if str(wm_cfg().get("caches", {}).get("pickup", "")) == "auto_overflow_on_ground":
			for k in found:
				var got := take(str(k))
				if got > 0.0:
					found[k] = float(found[k])
		GameState.add_log("翻了翻，找到：%s。%s" % [GameState.format_cost(found) if not found.is_empty() else "什么也没有",
			"（放不下的留在地上）" if not (c["pile"] as Dictionary).is_empty() else ""])
	else:
		_on_cleared(str(sr["room"]))


func stats() -> Dictionary:
	if not (ex().get("stats") is Dictionary):
		ex()["stats"] = {}
	return ex()["stats"]


func _stat(k: String, n: int = 1) -> void:
	stats()[k] = int(stats().get(k, 0)) + n


func _end_trip(kind: String) -> void:
	_stat("trips_" + kind)
	if kind == "returned":   # g-4：到家时背包里剩的补给
		for k in ["food", "water"]:
			var v := int(ex().get("home_" + k, floor(bag(k) + 0.001)))
			_stat("home_" + k + "_sum", v)
			var mk: String = "home_" + k + "_min"
			stats()[mk] = v if not stats().has(mk) else mini(int(stats()[mk]), v)
	if bool(ex().get("trip_starved", false)):
		_stat("trips_out_of_supply")
	ex()["trip_starved"] = false
	ex()["walk"] = {}
	ex()["resume"] = {}
	ex()["search"] = {}
	ex()["pos"] = []
	plan()["auto"] = true   # 下一趟重新按默认带量


## 死在外面（补给耗尽，config.world_map.on_starve_wipe）：带出去的队员全部永久死亡、背包清空、主角 hero_hp 回到大厅
func starve_wipe() -> void:
	var w: Dictionary = wm_cfg().get("on_starve_wipe", {})
	for m in ex()["team"].duplicate():
		if bool(w.get("all_members_die", true)):
			m["hp"] = 0.0
			_member_dies(m, false)
	if not bool(w.get("all_members_die", true)):
		_restore_team_jobs()
	var left := false
	if bool(w.get("lose_backpack", true)):
		left = _leave_remains(backpack().duplicate())
		ex()["backpack"] = {}
	ex()["hero"]["hp"] = float(w.get("hero_hp", 1))
	ex()["combat"] = {}
	_end_trip("starved")
	ex()["team"] = []
	ex()["active"] = false
	ex()["floor"] = ""
	ex()["room"] = ""
	ex()["pending_event"] = ""
	GameState.add_log("补给耗尽，你倒在了回来的路上。醒来时已经在大厅，跟你出去的人一个也没有回来。" + ("背包留在了倒下的地方（遗骸）。" if left else ""))
	AssetDB.play_music("lobby")


## 旧存档 / 缺字段补齐：旧的按房间进度映射到格子地图（走过的房间点亮、清空状态不变）
func migrate_world(old_save: bool = false) -> void:
	var e := ex()
	if not e.has("world_seed"):
		e["world_seed"] = str(hash(JSON.stringify(e.get("maps", {}))))
	e["world_seed"] = str(e["world_seed"])
	var fresh_fog: bool = old_save or not (e.get("fog") is Dictionary)
	for k in ["fog", "caches", "stats", "walk", "search", "resume", "remains"]:
		if not (e.get(k) is Dictionary):
			e[k] = {}
	e["tiles"] = int(e.get("tiles", 0))
	if fresh_fog:
		for f in DataDB.MAP_IDS:
			for id in e.get("maps", {}).get(f, {}):
				if bool(e["maps"][f][id].get("visited", false)) and DataDB.room_floor(str(id)) == f:
					reveal(f, room_center(str(id)))
		reveal("f1", room_center(lobby_id()))
	for f in e["caches"]:
		for c in e["caches"][f]:
			c["x"] = int(c["x"])
			c["y"] = int(c["y"])
	for f in e["remains"]:
		var rm: Dictionary = e["remains"][f]
		if rm.is_empty():
			continue
		rm["x"] = int(rm["x"])
		rm["y"] = int(rm["y"])
		rm["opened"] = bool(rm.get("opened", false))
		if not (rm.get("pile") is Dictionary):
			rm["pile"] = {}
	if active():
		if not (e.get("pos") is Array) or (e["pos"] as Array).size() != 2:
			e["pos"] = [room_center(str(e["room"])).x, room_center(str(e["room"])).y]
		e["pos"] = [int(e["pos"][0]), int(e["pos"][1])]
		var w: Dictionary = e["walk"]
		if w.has("to"):   # 旧格式：{to: 房间, t, dur} → 走到那个房间中心
			var to := str(w["to"])
			e["walk"] = {}
			var p := tile_path(str(e["floor"]), pos(), {_key(DataDB.room_floor(to), room_center(to)): true}, false)
			_start_walk(p, "search", false)
		for k in ["walk", "resume"]:
			var ww: Dictionary = e[k]
			if ww.has("path"):
				var np := []
				for s in ww["path"]:
					np.append([str(s[0]), int(s[1]), int(s[2])])
				ww["path"] = np
		if e["search"].has("cache"):
			e["search"]["cache"] = int(e["search"]["cache"])
		if fresh_fog:
			reveal(str(e["floor"]), pos())
