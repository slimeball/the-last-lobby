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
		ex()["plan"] = {"members": 0, "supplies": {}, "start": ""}
	return ex()["plan"]


## ---- 出发点（config.expedition_start）：大厅，或任何楼梯 / 电梯房间已清空的楼层入口 ----
func lobby_id() -> String:
	return str(DataDB.map("f1").get("entry", ""))


## 可选的出发房间：config.expedition_start.entries 里写房间 id 的直接算；
## "stair_or_elevator_room_cleared" = 所有已清空、带 exit_to 的房间。没有配置时只能从大厅出发。
func start_options() -> Array:
	var out := [lobby_id()]
	var es = DataDB.cfg("expedition_start", {"entries": []})
	if not (es is Dictionary):
		return out
	for e in es.get("entries", []):
		var token := str(e)
		if token == "stair_or_elevator_room_cleared":
			for f in STAGE_FLOORS:
				for r in DataDB.map(f).get("rooms", []):
					var id := str(r["id"])
					if r.has("exit_to") and not bool(r.get("base", false)) and room_state(id)["cleared"] and floor_reachable(f) and not out.has(id):
						out.append(id)
		elif not DataDB.room_floor(token) == "" and not out.has(token) and room_state(token)["cleared"]:
			out.append(token)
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


func set_plan_supply(res_id: String, n: int) -> void:
	var s: Dictionary = plan()["supplies"]
	var others := slots_of(s) - slots_of_amount(res_id, float(s.get(res_id, 0)))
	var room := (capacity() - others) * stack_size(res_id)
	n = clampi(n, 0, mini(int(floor(GameState.res(res_id))), room))
	if n <= 0:
		s.erase(res_id)
	else:
		s[res_id] = n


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
	ex()["backpack"] = {}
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
	if bool(w.get("lose_backpack", true)):
		ex()["backpack"] = {}
	ex()["hero"]["hp"] = float(w.get("hero_hp", 1))
	ex()["combat"] = {}
	for m in ex()["team"].duplicate():
		if float(m.get("hp", 0)) <= 0.0:
			_member_dies(m, false)
	ex()["team"] = []
	ex()["active"] = false
	ex()["floor"] = ""
	ex()["room"] = ""
	ex()["pending_event"] = ""
	GameState.add_log("你在大厅醒来，是幸存者们把你拖了回来。背包里的东西全丢了。")
	AssetDB.play_music("lobby")


func _member_dies(m: Dictionary, log_it: bool = true) -> void:
	ex()["team"].erase(m)
	var r := roster()
	for i in r.size():
		if int(r[i].get("id", -1)) == int(m.get("id", -2)):
			r.remove_at(i)
			break
	GameState.population = maxi(0, GameState.population - 1)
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
	return active() and not ex().get("walk", {}).is_empty()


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
	return active() and not in_combat() and not busy() and str(ex().get("pending_event", "")) == "" \
		and neighbors(str(ex()["room"])).has(to) and is_open(to)


func move(to: String) -> bool:
	if not can_move(to):
		return false
	var r := room(to)
	_pay_step()
	if not active():
		return true   # 断补给掉血导致全灭
	if move_seconds() > 0.0:
		ex()["walk"] = {"to": to, "t": 0.0, "dur": move_seconds()}
		return true
	_arrive(to)
	return true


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
		for k in cost:
			bag_add(k, -minf(bag(k), float(cost[k])))
		var dmg := float(team_cfg().get("no_supply_damage_per_move", 2))
		GameState.add_log("补给耗尽，大家又饿又渴（全员 -%s HP）。" % GameState._fmt(dmg))
		damage_all(dmg)


func _enter(id: String) -> void:
	var r := room(id)
	var st := room_state(id)
	var first := not bool(st["visited"])
	st["visited"] = true
	room_entered.emit(id)
	if bool(r.get("base", false)):
		go_home()
		return
	if first:
		GameState.add_log("你们进入了%s。" % str(r.get("name", id)))
	if not bool(st["cleared"]) and not r.get("enemies", []).is_empty():
		start_combat(r["enemies"], false)
		return
	if not bool(st["cleared"]) and r.has("exit_to") and r.get("loot", {}).is_empty() and not r.has("event"):
		st["cleared"] = true   # 楼梯 / 电梯：只是通道，不搜索
		st["looted"] = true
		return
	if not bool(st["cleared"]):
		_begin_clear(id)
	elif bool(r.get("safe_room", false)):
		heal_all()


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
	return room_state(str(ex()["room"]))["pile"] if active() else {}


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
	if n <= 0:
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
	if not in_safe_room():
		return false
	go_home("你们从安全屋的通道直接回到了大厅。")
	return true


## 原路返回：沿已探索的房间走最短路回入口，每步照常消耗补给。
func path_home() -> Array:
	var start := str(ex().get("room", ""))
	var goal := str(DataDB.map("f1").get("entry", ""))   # 大厅；跨楼层沿楼梯 / 电梯走回去
	var p := find_path(start, goal, true)
	return p if not p.is_empty() else find_path(start, goal, false)   # 从深层出发时没走过的楼层也能回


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


func retreat() -> bool:
	if not active() or in_combat() or str(ex().get("pending_event", "")) != "":
		return false
	if bool(room(str(ex()["room"])).get("base", false)):
		go_home()
		return true
	var path := path_home()
	if move_seconds() > 0.0:
		if busy():
			return false
		if not path.is_empty():
			move(path[0])   # 有行进时间时一次只走一步，由玩家 / 脚本继续
		return true
	for step in path:
		if not active():
			break
		move(step)
	return true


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
			var to := str(w["to"])
			ex()["walk"] = {}
			_arrive(to)
		return
	if is_searching():
		var sr: Dictionary = ex()["search"]
		sr["t"] = float(sr["t"]) + dt
		if float(sr["t"]) >= float(sr["dur"]):
			var rid := str(sr["room"])
			ex()["search"] = {}
			_on_cleared(rid)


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
		_begin_clear(str(ex()["room"]))
	return true
