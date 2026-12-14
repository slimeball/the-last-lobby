extends Node
## GameState：游戏的权威状态 + 大厅（基地）规则。
## UI 只读这里的数据、只调用 action_* / build / assign_job / craft / choose_event。
## 所有数值来自 DataDB（策划 JSON），这里只写规则。

signal log_added(text: String)
signal event_started(event_id: String)
signal event_finished(event_id: String)
signal stage_unlocked(stage: String)
signal combat_requested(enemies: Array)

const STAGES := ["P0", "P1", "P2", "P3", "P4", "P5", "P6"]
const LOG_MAX := 60
const EPS := 0.0001
const DEFAULT_JOB := "scavenger"

var rng := RandomNumberGenerator.new()

var resources: Dictionary = {}       # 普通资源 id -> float（受上限约束）
var key_items: Dictionary = {}       # 关键道具 id -> int（不占上限，不进背包，全灭不丢）
var ever_had: Dictionary = {}        # 曾经拥有过的资源 id -> true（解锁条件 ever_had）
var buildings: Dictionary = {}       # 建筑 id -> 数量
var population: int = 0              # 幸存者人数（主角不计）
var jobs: Dictionary = {}            # 非默认职业 id -> 人数；拾荒者 = population - 其余之和
var job_modes: Dictionary = {}       # 职业 id -> mode id（技工：parts / ammo）
var generator: Dictionary = {}       # level, state, decay_t, auto_t, maintained
var flags: Dictionary = {}           # 任意布尔/数值标记；seen_<event>、unlock_<building> 等
var stages: Array = []               # 已解锁阶段（只增不减）
var timers: Dictionary = {}          # arrival / event / starve（秒，-1 = 未开始）
var cooldowns: Dictionary = {}       # 动作 id -> 剩余秒
var crafted: Dictionary = {}         # 合成配方 id -> 次数
var pending_event: Dictionary = {}   # {"id":String, "t_left":float}
var queued_events: Array = []
var log_lines: Array = []
var expedition: Dictionary = {}      # 地图状态 / 设防 / 队伍 / 背包 / 主角装备（阶段 2 起使用）
var lore_fragments: Array = []       # 已获得的剧情碎片编号
var play_seconds: float = 0.0
var outcome_context := ""          # "expedition"：事件结果作用在探险队（掉落进房间、战斗在房间里开打）

## 【临时默认值，策划数据里没有】主角在大厅（不在探险中）每 tick 回复的 HP。没有它的话，全灭后 HP=1 又没有药品时会卡死。


func _ready() -> void:
	new_game()


# ============ 开局 / 序列化 ============

func new_game(seed_value: int = -1) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	resources = {}
	ever_had = {}
	for id in DataDB.resource_ids():
		var start := float(DataDB.row("resources", id).get("start", 0))
		resources[id] = minf(start, cap_of(id))
		if start > 0.0:
			ever_had[id] = true
	key_items = {}
	buildings = {}
	population = 0
	jobs = {}
	job_modes = {}
	generator = {"level": 0, "state": 0, "decay_t": _decay_seconds(), "auto_t": 0.0, "maintained": false}
	flags = {}
	stages = ["P0"]
	timers = {"arrival": -1.0, "event": -1.0, "starve": _starve_interval()}
	cooldowns = {}
	crafted = {}
	pending_event = {}
	queued_events = []
	log_lines = []
	expedition = default_expedition()
	expedition["world_seed"] = str(rng.seed)
	lore_fragments = []
	play_seconds = 0.0
	add_log(DataDB.text("intro"))


func default_expedition() -> Dictionary:
	var maps := {}
	for m in DataDB.MAP_IDS:
		maps[m] = {}
	var team_t = DataDB.table("team", {})
	return {
		"active": false,
		"floor": "",
		"room": "",
		"maps": maps,          # floor -> { room_id -> {"visited":bool, "cleared":bool, "looted":bool} }
		"fortified": [],       # 已设防房间 id
		"team": [],            # 当前队员 [{"name":String, "hp":float}]
		"backpack": {},        # 探险背包：普通资源 id -> 数量（关键道具永远不进背包）
		"backpack_slots": int(team_t.get("backpack_slots", 0)) if team_t is Dictionary else 0,
		"team_level": 1,
		"combat": {},
		"pending_event": "",
		"plan": {"members": 0, "supplies": {}, "start": "", "auto": true},
		"pos": [], "fog": {}, "caches": {}, "remains": {}, "tiles": 0, "stats": {}, "walk": {}, "search": {}, "resume": {}, "trip_starved": false,
		"hero": {
			"hp": armor_max_hp("clothes"),
			"armor": "clothes",
			"owned_armors": ["clothes"],
			"weapons": ["fist"] if fist_uses_slot() else [],
			"owned_weapons": ["fist"],
		},
	}


func fist_uses_slot() -> bool:
	var t = DataDB.table("team", {})
	return bool(t.get("fist_uses_slot", true)) if t is Dictionary else true


func to_dict() -> Dictionary:
	return {
		"rng_state": str(rng.state),
		"resources": resources.duplicate(true),
		"key_items": key_items.duplicate(true),
		"ever_had": ever_had.duplicate(true),
		"buildings": buildings.duplicate(true),
		"population": population,
		"jobs": jobs.duplicate(true),
		"job_modes": job_modes.duplicate(true),
		"generator": generator.duplicate(true),
		"flags": flags.duplicate(true),
		"stages": stages.duplicate(),
		"timers": timers.duplicate(true),
		"cooldowns": cooldowns.duplicate(true),
		"crafted": crafted.duplicate(true),
		"pending_event": pending_event.duplicate(true),
		"queued_events": queued_events.duplicate(),
		"log": log_lines.duplicate(),
		"expedition": expedition.duplicate(true),
		"lore_fragments": lore_fragments.duplicate(),
		"play_seconds": play_seconds,
	}


func from_dict(d: Dictionary) -> void:
	new_game()
	log_lines = []
	if d.has("rng_state"):
		rng.state = int(str(d["rng_state"]))
	for id in d.get("resources", {}):
		resources[str(id)] = float(d["resources"][id])
	for id in d.get("key_items", {}):
		key_items[str(id)] = int(d["key_items"][id])
	ever_had = d.get("ever_had", {}).duplicate(true)
	for id in d.get("buildings", {}):
		buildings[str(id)] = int(d["buildings"][id])
	population = int(d.get("population", 0))
	for id in d.get("jobs", {}):
		jobs[str(id)] = int(d["jobs"][id])
	job_modes = d.get("job_modes", {}).duplicate(true)
	var g: Dictionary = d.get("generator", {})
	for k in g:
		generator[k] = g[k]
	generator["level"] = int(generator["level"])
	generator["state"] = int(generator["state"])
	flags = d.get("flags", {}).duplicate(true)
	stages = []
	for s in d.get("stages", ["P0"]):
		stages.append(str(s))
	for k in d.get("timers", {}):
		timers[k] = float(d["timers"][k])
	for k in d.get("cooldowns", {}):
		cooldowns[k] = float(d["cooldowns"][k])
	for k in d.get("crafted", {}):
		crafted[str(k)] = int(d["crafted"][k])
	pending_event = d.get("pending_event", {}).duplicate(true)
	queued_events = d.get("queued_events", []).duplicate()
	log_lines = d.get("log", []).duplicate()
	var ex: Dictionary = d.get("expedition", {})
	for k in ex:
		expedition[k] = ex[k]
	if not expedition["plan"].has("start"):
		expedition["plan"]["start"] = ""   # 旧存档
	_migrate_flags()
	expedition["backpack_slots"] = int(expedition["backpack_slots"])
	expedition["team_level"] = int(expedition["team_level"])
	if expedition.get("roster", []) is Array and expedition.get("team", []) is Array:
		var ros: Array = expedition.get("roster", [])
		for tm in expedition["team"]:
			for i in ros.size():
				if int(ros[i].get("id", -1)) == int(tm.get("id", -2)):
					ros[i] = tm
	if not fist_uses_slot():
		expedition["hero"]["weapons"].erase("fist")
	for k in ["combat", "plan"]:
		if not (expedition.get(k) is Dictionary):
			expedition[k] = default_expedition()[k]
	expedition["pending_event"] = str(expedition.get("pending_event", ""))
	var pl: Dictionary = expedition["plan"]
	pl["members"] = int(pl.get("members", 0))
	for k in pl.get("supplies", {}):
		pl["supplies"][k] = int(pl["supplies"][k])
	var cb: Dictionary = expedition["combat"]
	if cb.has("target"):
		cb["target"] = int(cb["target"])
	for l in d.get("lore_fragments", []):
		lore_fragments.append(int(l))
	play_seconds = float(d.get("play_seconds", 0.0))
	Expedition.migrate_world(not ex.has("fog"))


# ============ 日志 ============

func add_log(text: String) -> void:
	if text == "":
		return
	log_lines.push_front(text)
	while log_lines.size() > LOG_MAX:
		log_lines.pop_back()
	log_added.emit(text)


# ============ 资源 ============

func res(id: String) -> float:
	return float(resources.get(id, 0.0))


func cap_of(id: String) -> float:
	var r := DataDB.row("resources", id)
	if r.is_empty() or bool(r.get("key_item", false)) or not r.has("cap"):
		return INF
	var c: float = float(r["cap"])
	for b in DataDB.rows("buildings"):
		var eff: Dictionary = b.get("effect", {})
		if eff.has("all_caps"):
			var ov: Dictionary = eff.get("cap_overrides", {})
			var per := float(ov[id]) if ov.has(id) else float(eff["all_caps"])
			c += per * building_count(str(b["id"]))
	var fe := DataDB.fortify_effects()
	for room in expedition.get("fortified", []):
		var e: Dictionary = fe.get(room, {})
		if e.has("caps"):
			c += float(e["caps"].get(id, 0))
	return c


## 加资源，返回实际加了多少（超出上限的部分丢弃）。关键道具进 key_items。
func add_resource(id: String, amount: float) -> float:
	if DataDB.is_key_item(id):
		if amount > 0:
			key_items[id] = int(key_items.get(id, 0)) + int(round(amount))
			ever_had[id] = true
		return amount
	var before := res(id)
	var after: float = clampf(before + amount, 0.0, maxf(cap_of(id), before))
	if amount > 0:
		after = minf(after, maxf(cap_of(id), before))
	resources[id] = after
	if after > before:
		ever_had[id] = true
	return after - before


func has_item(id: String) -> bool:
	return int(key_items.get(id, 0)) > 0


func can_afford(cost: Dictionary) -> bool:
	for id in cost:
		var need := float(cost[id])
		if DataDB.is_key_item(id):
			if int(key_items.get(id, 0)) < int(need):
				return false
		elif res(id) + EPS < need:
			return false
	return true


func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for id in cost:
		if DataDB.is_key_item(id):
			key_items[id] = int(key_items.get(id, 0)) - int(cost[id])
		else:
			resources[id] = maxf(0.0, res(id) - float(cost[id]))
	return true


func is_full(id: String) -> bool:
	return res(id) >= cap_of(id) - EPS


func format_cost(cost: Dictionary) -> String:
	var parts := []
	for id in cost:
		parts.append("%s %s" % [_fmt(float(cost[id])), DataDB.display_name(id)])
	return "、".join(parts)


func _fmt(v: float) -> String:
	return str(int(v)) if absf(v - roundf(v)) < 0.01 else "%.1f" % v


# ============ 条件 ============

func cond_met(c) -> bool:
	if not (c is Dictionary):
		return true
	for k in c:
		var v = c[k]
		match str(k):
			"generator_level":
				if int(generator["level"]) < int(v):
					return false
			"population":
				if population < int(v):
					return false
			"ever_had":
				if not ever_had.has(str(v)):
					return false
			"event_seen":
				if not flags.has("seen_" + str(v)):
					return false
			"built":
				if building_count(str(v)) <= 0:
					return false
			"item":
				if not has_item(str(v)):
					return false
			"fortified":
				if not is_fortified(str(v)):
					return false
			"room":
				if bool(c.get("cleared", false)) and not room_cleared(str(v)):
					return false
			"cleared":
				pass
			"text":
				pass   # 锁门提示文字，不是条件
			"crafted_any":
				var any := false
				for cid in v:
					if int(crafted.get(str(cid), 0)) > 0:
						any = true
				if not any:
					return false
			"crafted_all":
				for cid in v:
					if int(crafted.get(str(cid), 0)) <= 0:
						return false
			_:
				push_warning("GameState: 未知条件 %s" % k)
				return false
	return true


func is_fortified(room_id: String) -> bool:
	return expedition.get("fortified", []).has(room_id)


func room_cleared(room_id: String) -> bool:
	var f := DataDB.room_floor(room_id)
	var st = expedition.get("maps", {}).get(f, {}).get(room_id, {})
	return st is Dictionary and bool(st.get("cleared", false))


# ============ 建筑 ============

func building_count(id: String) -> int:
	return int(buildings.get(id, 0))


func building_max(id: String) -> int:
	var b := DataDB.row("buildings", id)
	var m := int(b.get("max", 1))
	var bonus: Dictionary = b.get("max_bonus_from", {})
	for room in bonus:
		if is_fortified(room):
			m += int(bonus[room])
	return m


## 第 n 座（从 0 起）的价格：首次花费 × growth^n，四舍五入到整数。
func building_price_at(id: String, n: int) -> Dictionary:
	var b := DataDB.row("buildings", id)
	var growth := float(b.get("growth", 1.0))
	var out := {}
	var cost: Dictionary = b.get("cost", {})
	for r in cost:
		var v := float(cost[r]) * pow(growth, n)
		match str(DataDB.cfg("price_rounding", "round")):
			"ceil":
				out[r] = int(ceilf(v - EPS))
			"floor":
				out[r] = int(floorf(v + EPS))
			_:
				out[r] = int(roundf(v))
	return out


func building_price(id: String) -> Dictionary:
	return building_price_at(id, building_count(id))


## 解锁是粘性的：一旦满足就不再回锁（人口掉了也不会让按钮消失）。
func building_unlocked(id: String) -> bool:
	if flags.has("unlock_" + id):
		return true
	var b := DataDB.row("buildings", id)
	if b.is_empty():
		return false
	if cond_met(b.get("unlock", {})):
		flags["unlock_" + id] = true
		return true
	return false


func can_build(id: String) -> bool:
	return building_unlocked(id) and building_count(id) < building_max(id) and can_afford(building_price(id))


func build(id: String) -> bool:
	if not can_build(id):
		return false
	spend(building_price(id))
	buildings[id] = building_count(id) + 1
	add_log("建好了：%s（%d）" % [DataDB.display_name(id), building_count(id)])
	AssetDB.play_sfx("build")
	return true


func pop_cap() -> int:
	var c := 0
	for b in DataDB.rows("buildings"):
		var eff: Dictionary = b.get("effect", {})
		if eff.has("pop_cap"):
			c += int(eff["pop_cap"]) * building_count(str(b["id"]))
	return c


func raid_reduction() -> float:
	var red := 0.0
	for b in DataDB.rows("buildings"):
		var eff: Dictionary = b.get("effect", {})
		if eff.has("raid_loss_reduction"):
			red += float(eff["raid_loss_reduction"]) * building_count(str(b["id"]))
	for j in DataDB.rows("jobs"):
		var eff: Dictionary = j.get("effect", {})
		if eff.has("raid_loss_reduction"):
			red += float(eff["raid_loss_reduction"]) * workers(str(j["id"]))
	var fe := DataDB.fortify_effects()
	for room in expedition.get("fortified", []):
		red += float(fe.get(room, {}).get("raid_loss_reduction", 0.0))
	return clampf(red, 0.0, 1.0)


# ============ 职业 ============

func workers(job_id: String) -> int:
	if job_id == DEFAULT_JOB:
		return scavengers()
	return int(jobs.get(job_id, 0))


func scavengers() -> int:
	var assigned := 0
	for k in jobs:
		assigned += int(jobs[k])
	return maxi(0, population - assigned - away())


## 正在探险的队员：仍算人口、占着床位，但不干活、不吃基地的食物和水。
func away() -> int:
	return expedition.get("team", []).size() if bool(expedition.get("active", false)) else 0


## 在基地的人数
func at_base() -> int:
	return maxi(0, population - away())


## 让一个人离开岗位（被抽去探险）：优先拾荒者，否则从人数最多的职业里抽。返回他原来的岗位 id。
func free_one_worker() -> String:
	if scavengers() > 0:
		return DEFAULT_JOB
	var best := ""
	var best_n := 0
	for k in jobs:
		if int(jobs[k]) > best_n:
			best = k
			best_n = int(jobs[k])
	if best != "":
		jobs[best] = best_n - 1
		return best
	return DEFAULT_JOB


func job_available(job_id: String) -> bool:
	var j := DataDB.row("jobs", job_id)
	if j.is_empty():
		return false
	if bool(j.get("default", false)):
		return true
	if j.has("requires") and building_count(str(j["requires"])) <= 0:
		return false
	if j.has("requires_fortified") and not is_fortified(str(j["requires_fortified"])):
		return false
	return true


func job_mode_options(job_id: String) -> Array:
	var out := []
	for m in DataDB.row("jobs", job_id).get("modes", []):
		if not m.has("requires_fortified") or is_fortified(str(m["requires_fortified"])):
			out.append(m)
	return out


## 当前生效的 produce/consume（考虑技工模式）。
func job_spec(job_id: String) -> Dictionary:
	var j := DataDB.row("jobs", job_id)
	var modes: Array = j.get("modes", [])
	if modes.is_empty():
		return {"produce": j.get("produce", {}), "consume": j.get("consume", {})}
	var want := str(job_modes.get(job_id, modes[0].get("id", "")))
	for m in job_mode_options(job_id):
		if str(m.get("id", "")) == want:
			return m
	return modes[0]


func job_multiplier(job_id: String) -> float:
	var mult := 1.0
	var mf: Dictionary = DataDB.row("jobs", job_id).get("multiplier_from", {})
	for room in mf:
		if is_fortified(room):
			mult *= float(mf[room])
	return mult


func assign_job(job_id: String, delta: int) -> bool:
	if job_id == DEFAULT_JOB or not job_available(job_id):
		return false
	if delta > 0 and scavengers() < delta:
		return false
	var n := int(jobs.get(job_id, 0)) + delta
	if n < 0:
		return false
	jobs[job_id] = n
	return true


func set_job_mode(job_id: String, mode_id: String) -> void:
	for m in job_mode_options(job_id):
		if str(m.get("id", "")) == mode_id:
			job_modes[job_id] = mode_id


func add_survivor(text: String = "") -> bool:
	if population >= pop_cap():
		add_log(DataDB.text("no_bed"))
		return false
	population += 1
	if text != "":
		add_log(text)
	AssetDB.play_sfx("survivor_arrive")
	return true


## 少一个人：优先从拾荒者里扣，否则从人数最多的职业扣。
func remove_survivor(text: String = "") -> void:
	if at_base() <= 0:
		return
	if scavengers() <= 0:
		var best := ""
		var best_n := 0
		for k in jobs:
			if int(jobs[k]) > best_n:
				best = k
				best_n = int(jobs[k])
		if best != "":
			jobs[best] = best_n - 1
	population -= 1
	if text != "":
		add_log(text)


# ============ 发电机 ============

func _decay_seconds() -> float:
	return float(DataDB.generator_table().get("decay_seconds", 60))


func _starve_interval() -> float:
	var s = DataDB.cfg("starvation", {})
	return float(s.get("leave_interval_seconds", 60)) if s is Dictionary else 60.0


func generator_max_state() -> int:
	return maxi(0, DataDB.generator_table().get("states", []).size() - 1)


func generator_level_row(level: int) -> Dictionary:
	for l in DataDB.generator_table().get("levels", []):
		if int(l.get("level", 0)) == level:
			return l
	return {}


func generator_name() -> String:
	return DataDB.generator_state_name(int(generator["state"]))


func can_upgrade_generator() -> bool:
	var nxt := generator_level_row(int(generator["level"]) + 1)
	if nxt.is_empty():
		return false
	return cond_met(nxt.get("requires", {})) and can_afford(nxt.get("cost", {}))


## Lv0→Lv1 = 启动；之后的升级同一个入口（Lv2 需要储藏室设防，Lv3 在地下室修复，阶段 2 接入）。
func upgrade_generator() -> bool:
	if not can_upgrade_generator():
		return false
	var nxt := generator_level_row(int(generator["level"]) + 1)
	spend(nxt.get("cost", {}))
	generator["level"] = int(nxt["level"])
	if int(generator["level"]) == 1:
		generator["state"] = clampi(int(DataDB.cfg("generator_start_state", 1)), 0, generator_max_state())
		generator["decay_t"] = _decay_seconds()
		add_log(DataDB.text("generator_start"))
		AssetDB.play_sfx("generator_start")
	else:
		add_log("发电机升级到 Lv%d。" % int(generator["level"]))
	for u in nxt.get("unlocks", []):
		flags["unlock_" + str(u)] = true
	return true


func generator_refuel_cfg() -> Dictionary:
	return DataDB.generator_table().get("refuel", {"cost": {"scrap": 1}, "cooldown": 5, "raise": 1})


func can_refuel() -> bool:
	return int(generator["level"]) >= 1 and cooldown_left("refuel") <= 0.0 \
		and int(generator["state"]) < generator_max_state() and can_afford(generator_refuel_cfg().get("cost", {}))


func action_refuel() -> bool:
	if not can_refuel():
		return false
	var rf := generator_refuel_cfg()
	spend(rf.get("cost", {}))
	generator["state"] = mini(generator_max_state(), int(generator["state"]) + int(rf.get("raise", 1)))
	generator["decay_t"] = _decay_seconds()
	cooldowns["refuel"] = float(rf.get("cooldown", 5))
	add_log(DataDB.text("refuel") + "（" + generator_name() + "）")
	AssetDB.play_sfx("refuel")
	return true


func _advance_generator(dt: float) -> void:
	if int(generator["level"]) < 1:
		return
	var gt := DataDB.generator_table()
	var auto: Dictionary = gt.get("mechanic_auto", {})
	var keep := int(auto.get("keep_state", generator_max_state()))
	var mech := workers("mechanic") if job_available("mechanic") else 0
	if mech > 0 and not auto.is_empty():
		generator["auto_t"] = float(generator["auto_t"]) - dt
		if float(generator["auto_t"]) <= 0.0:
			generator["auto_t"] = float(generator["auto_t"]) + 60.0
			if spend(auto.get("cost_per_60s", {})):
				if not bool(generator["maintained"]):
					add_log(DataDB.text("generator_maintained"))
				generator["maintained"] = true
				generator["state"] = maxi(int(generator["state"]), keep)
			else:
				generator["maintained"] = false
	else:
		generator["maintained"] = false
		generator["auto_t"] = 0.0
	if bool(generator["maintained"]) and int(generator["state"]) <= keep:
		generator["decay_t"] = _decay_seconds()
		return
	generator["decay_t"] = float(generator["decay_t"]) - dt
	if float(generator["decay_t"]) <= 0.0:
		generator["decay_t"] = float(generator["decay_t"]) + _decay_seconds()
		if int(generator["state"]) > 0:
			generator["state"] = int(generator["state"]) - 1
			add_log(DataDB.text("generator_decay").replace("{state}", generator_name()))
			if int(generator["state"]) == 0:
				AssetDB.play_sfx("generator_off")


# ============ 手动动作 ============

func cooldown_left(action: String) -> float:
	return float(cooldowns.get(action, 0.0))


func search_cfg() -> Dictionary:
	var a = DataDB.cfg("actions", {})
	var s = a.get("search_lobby", {}) if a is Dictionary else {}
	return s if s is Dictionary else {}


## 搜索 config.generator_unlock_searches 次后才出现“启动应急发电机”
func generator_revealed() -> bool:
	return int(generator["level"]) >= 1 or int(flags.get("search_count", 0)) >= int(DataDB.cfg("generator_unlock_searches", 1))


func can_search() -> bool:
	return cooldown_left("search") <= 0.0


func action_search() -> bool:
	if not can_search():
		return false
	var cfgd := search_cfg()
	var gain: Dictionary = cfgd.get("gain", {"scrap": 1})
	var got := []
	for id in gain:
		var n := add_resource(id, float(gain[id]))
		got.append("%s +%s" % [DataDB.display_name(id), _fmt(n)])
	cooldowns["search"] = float(cfgd.get("cooldown", 10))
	flags["search_count"] = int(flags.get("search_count", 0)) + 1
	add_log(DataDB.text("search_lobby") + "（" + "，".join(got) + "）")
	if int(flags["search_count"]) == int(DataDB.cfg("generator_unlock_searches", 1)):
		add_log(DataDB.text("generator_unlock"))
	AssetDB.play_sfx("click")
	return true


# ============ 合成（工作台） ============

func crafting_unlocked() -> bool:
	for b in DataDB.rows("buildings"):
		if str(b.get("effect", {}).get("enable", "")) == "crafting" and building_count(str(b["id"])) > 0:
			return true
	return false


func recipe_visible(id: String) -> bool:
	var r := DataDB.row("crafting", id)
	if r.is_empty() or not crafting_unlocked():
		return false
	if bool(r.get("once", false)) and int(crafted.get(id, 0)) > 0:
		return false
	if r.has("requires_fortified") and not is_fortified(str(r["requires_fortified"])):
		return false
	if r.has("requires_cleared") and not room_cleared(str(r["requires_cleared"])):
		return false
	return true


func can_craft(id: String) -> bool:
	return recipe_visible(id) and can_afford(DataDB.row("crafting", id).get("cost", {}))


func craft(id: String) -> bool:
	if not can_craft(id):
		return false
	var r := DataDB.row("crafting", id)
	spend(r.get("cost", {}))
	crafted[id] = int(crafted.get(id, 0)) + 1
	var gives: Dictionary = r.get("gives", {})
	for item in gives:
		add_resource(item, float(gives[item]))
	if r.has("gives_weapon"):
		gain_weapon(str(r["gives_weapon"]))
	if r.has("gives_armor"):
		gain_armor(str(r["gives_armor"]))
	var eff: Dictionary = r.get("effect", {})
	if eff.has("backpack_slots"):
		expedition["backpack_slots"] = int(expedition["backpack_slots"]) + int(eff["backpack_slots"])
	if eff.has("team_level"):
		expedition["team_level"] = maxi(int(expedition["team_level"]), int(eff["team_level"]))
	add_log("做好了：%s。" % str(r.get("name", id)))
	return true


## ---- 主角装备 ----
func weapon_slots() -> int:
	return int(DataDB.table("team", {}).get("hero_weapon_slots", 3))


func gain_weapon(w: String) -> void:
	var hero: Dictionary = expedition["hero"]
	if not hero["owned_weapons"].has(w):
		hero["owned_weapons"].append(w)
		add_log("得到武器：%s。" % DataDB.display_name(w))
	equip_weapon(w)


func can_equip_weapon(w: String) -> bool:
	var hero: Dictionary = expedition["hero"]
	if not hero["owned_weapons"].has(w) or hero["weapons"].has(w) or Expedition.in_combat():
		return false
	if w == "fist" and not fist_uses_slot():
		return false
	return hero["weapons"].size() < weapon_slots()


func equip_weapon(w: String) -> bool:
	if not can_equip_weapon(w):
		return false
	expedition["hero"]["weapons"].append(w)
	return true


func unequip_weapon(w: String) -> bool:
	if Expedition.in_combat():
		return false
	if not expedition["hero"]["weapons"].has(w):
		return false
	expedition["hero"]["weapons"].erase(w)
	return true


func gain_armor(a: String) -> void:
	var hero: Dictionary = expedition["hero"]
	if not hero["owned_armors"].has(a):
		hero["owned_armors"].append(a)
		add_log("得到护甲：%s。" % DataDB.display_name(a))
	if armor_max_hp(a) > armor_max_hp(str(hero["armor"])):
		equip_armor(a)


## 换护甲：最大 HP 变化时当前 HP 按差值增减（至少 1）
func equip_armor(a: String) -> bool:
	var hero: Dictionary = expedition["hero"]
	if not hero["owned_armors"].has(a) or Expedition.in_combat():
		return false
	var diff := armor_max_hp(a) - armor_max_hp(str(hero["armor"]))
	hero["armor"] = a
	hero["hp"] = clampf(float(hero["hp"]) + diff, 1.0, armor_max_hp(a))
	return true


func armor_max_hp(armor_id: String) -> float:
	return float(DataDB.row("armors", armor_id).get("max_hp", 10))


# ============ 探险队（阶段 2 实现，这里先放规则入口） ============

## 队员武装：当前等级的武器。武器有 uses（如手枪耗弹药，取基地共享弹药）且不够时：
## config.team_out_of_ammo = "melee" → 换 levels[].fallback_weapon；"stop" → 返回 ""（停止攻击）。战斗在阶段 2 接入。
func team_level_row(level: int = -1) -> Dictionary:
	var lv := int(expedition.get("team_level", 1)) if level < 0 else level
	var t = DataDB.table("team", {})
	for row in (t.get("levels", []) if t is Dictionary else []):
		if int(row.get("level", 0)) == lv:
			return row
	return {}


func team_weapon(level: int = -1) -> String:
	var row := team_level_row(level)
	var w := str(row.get("weapon", "fist"))
	var uses: Dictionary = DataDB.row("weapons", w).get("uses", {})
	if uses.is_empty() or can_afford(uses):
		return w
	if str(DataDB.cfg("team_out_of_ammo", "melee")) == "melee":
		return str(row.get("fallback_weapon", "fist"))
	return ""


func expedition_unlocked() -> bool:
	return stages.has("P3")


## 已确认规则：全灭只清空背包、主角 HP=1、阵亡队员永久死亡、活着的队员回到大厅；关键道具不受影响。
func team_wipe() -> void:
	Expedition.wipe()


# ============ 基地事件 ============

func _event_cfg() -> Dictionary:
	var c = DataDB.cfg("base_event_check_seconds", {})
	return c if c is Dictionary else {}


func base_event_candidates() -> Array:
	var out := []
	for e in DataDB.rows("events"):
		if str(e.get("type", "")) != "base":
			continue
		if population < int(e.get("min_population", 0)):
			continue
		if e.has("stage") and not stages.has(str(e["stage"])):
			continue
		out.append(str(e["id"]))
	return out


func start_event(id: String) -> void:
	var e := DataDB.row("events", id)
	if e.is_empty():
		return
	if not pending_event.is_empty():
		queued_events.append(id)
		return
	flags["seen_" + id] = true
	add_log(str(e.get("text", "")))
	AssetDB.play_sfx("alarm" if id == "night_raid" else "event")
	var choices: Array = e.get("choices", [])
	if choices.is_empty():
		_apply_outcome(e.get("effect", {}), false)
		_finish_event(id)
		return
	pending_event = {"id": id, "t_left": float(e.get("timeout", -1))}
	event_started.emit(id)


func event_choices() -> Array:
	if pending_event.is_empty():
		return []
	return DataDB.row("events", str(pending_event["id"])).get("choices", [])


func can_choose(i: int) -> bool:
	var ch := event_choices()
	return i >= 0 and i < ch.size() and can_afford(ch[i].get("cost", {}))


func choose_event(i: int) -> bool:
	if not can_choose(i):
		return false
	var id := str(pending_event["id"])
	var c: Dictionary = event_choices()[i]
	spend(c.get("cost", {}))
	pending_event = {}
	_apply_outcome(c, true)
	_finish_event(id)
	return true


func _finish_event(id: String) -> void:
	event_finished.emit(id)
	if pending_event.is_empty() and not queued_events.is_empty():
		start_event(str(queued_events.pop_front()))


## 通用结果处理。键：result/text、effect、population、loot、lose_pct、death_chance、chance、random、combat、risk、team_damage。
func _apply_outcome(o: Dictionary, is_choice: bool) -> void:
	if o.has("result"):
		add_log(str(o["result"]))
	if not is_choice and o.has("text"):
		add_log(str(o["text"]))
	if o.has("effect") and o["effect"] is Dictionary:
		_apply_outcome(o["effect"], true)
	if o.has("lose_pct"):
		var red := raid_reduction()
		var lost := []
		for id in o["lose_pct"]:
			var amt := res(id) * float(o["lose_pct"][id]) * (1.0 - red)
			if amt > 0.0:
				resources[id] = maxf(0.0, res(id) - amt)
				lost.append("%s -%s" % [DataDB.display_name(id), _fmt(amt)])
		if not lost.is_empty():
			add_log(DataDB.text("raid_loss").replace("{loss}", "，".join(lost)))
	if o.has("death_chance"):
		if rng.randf() < float(o["death_chance"]) * (1.0 - raid_reduction()):
			remove_survivor(DataDB.text("survivor_dies"))
	if o.has("population"):
		var n := int(o["population"])
		for i in absi(n):
			if n > 0:
				add_survivor()
			else:
				remove_survivor()
	if o.has("loot"):
		if outcome_context == "expedition":
			Expedition.add_event_loot(o["loot"])
		else:
			for id in o["loot"]:
				add_resource(id, float(o["loot"][id]))
	if o.has("chance") and o["chance"] is Dictionary:
		if rng.randf() < float(o["chance"].get("p", 0)):
			_apply_outcome(o["chance"], false)
	if o.has("random") and o["random"] is Array and not o["random"].is_empty():
		var roll := rng.randf()
		var acc := 0.0
		var picked: Dictionary = o["random"][o["random"].size() - 1]
		for opt in o["random"]:
			acc += float(opt.get("p", 0))
			if roll < acc:
				picked = opt
				break
		_apply_outcome(picked, false)
	if o.has("combat"):
		combat_requested.emit(o["combat"])
		if outcome_context == "expedition":
			Expedition.start_combat(o["combat"], false)
		elif not Expedition.active() and not Expedition.in_combat():
			Expedition.start_combat(o["combat"], true)   # 基地里的小战斗：只有主角
		else:
			add_log(DataDB.text("combat_stub"))   # 主角在外面，留守的人顶住了门
	if o.has("risk") and o["risk"] is Dictionary:
		if rng.randf() < float(o["risk"].get("p", 0)):
			queued_events.append(str(o["risk"].get("trigger", "")))
	if o.has("team_damage") and bool(expedition.get("active", false)):
		Expedition.damage_all(float(o["team_damage"]))


func _timeout_event(id: String) -> void:
	var e := DataDB.row("events", id)
	pending_event = {}
	var tr = e.get("timeout_result", {})
	if tr is Dictionary:
		_apply_outcome(tr, false)
	_finish_event(id)


# ============ 时间推进 ============

## 实时推进（秒）。由 TickClock.step 调用。
func advance(dt: float) -> void:
	play_seconds += dt
	for k in cooldowns.keys():
		cooldowns[k] = maxf(0.0, float(cooldowns[k]) - dt)
	_advance_generator(dt)
	_advance_arrivals(dt)
	_advance_starvation(dt)
	_advance_events(dt)
	Expedition.advance(dt)
	check_stages()


func _advance_arrivals(dt: float) -> void:
	var arr = DataDB.cfg("survivor_arrival", {})
	if not (arr is Dictionary):
		arr = {}
	var ok: bool = int(generator["level"]) >= 1 and int(generator["state"]) >= int(arr.get("min_generator_state", 2)) and population < pop_cap()
	if not ok:
		return  # 条件不满足时计时暂停
	if float(timers["arrival"]) < 0.0:
		timers["arrival"] = rng.randf_range(float(arr.get("min_seconds", 40)), float(arr.get("max_seconds", 70)))
	timers["arrival"] = float(timers["arrival"]) - dt
	if float(timers["arrival"]) <= 0.0:
		timers["arrival"] = -1.0
		var texts := DataDB.text_list("arrival")
		add_survivor(str(texts[rng.randi_range(0, texts.size() - 1)]) if not texts.is_empty() else "有人来了。")


func _advance_starvation(dt: float) -> void:
	if bool(flags.get("starving", false)) and at_base() > 0:
		timers["starve"] = float(timers["starve"]) - dt
		if float(timers["starve"]) <= 0.0:
			timers["starve"] = _starve_interval()
			remove_survivor(DataDB.text("starve_leave"))
	else:
		timers["starve"] = _starve_interval()


func _advance_events(dt: float) -> void:
	if not pending_event.is_empty():
		if float(pending_event.get("t_left", -1)) > 0.0:
			pending_event["t_left"] = float(pending_event["t_left"]) - dt
			if float(pending_event["t_left"]) <= 0.0:
				_timeout_event(str(pending_event["id"]))
		return
	if not queued_events.is_empty():
		start_event(str(queued_events.pop_front()))
		return
	var ec := _event_cfg()
	if population < int(ec.get("min_population", 3)):
		timers["event"] = -1.0
		return
	if float(timers["event"]) < 0.0:
		timers["event"] = rng.randf_range(float(ec.get("min", 180)), float(ec.get("max", 300)))
	timers["event"] = float(timers["event"]) - dt
	if float(timers["event"]) <= 0.0:
		timers["event"] = -1.0
		var cands := base_event_candidates()
		if not cands.is_empty():
			start_event(str(cands[rng.randi_range(0, cands.size() - 1)]))


## 每个结算周期（tick）：先扣人口消耗，再算职业产出/消耗。
func do_tick() -> void:
	var upkeep = DataDB.cfg("base_upkeep_per_survivor_per_tick", {})
	var short := false
	var eaters := at_base()
	if upkeep is Dictionary and eaters > 0:
		for id in upkeep:
			var need := float(upkeep[id]) * eaters
			if res(id) + EPS < need:
				short = true
			resources[id] = maxf(0.0, res(id) - need)
	flags["starving"] = short
	Expedition.base_regen_tick()
	if not bool(expedition.get("active", false)):
		var hero: Dictionary = expedition["hero"]
		hero["hp"] = minf(armor_max_hp(str(hero["armor"])), float(hero["hp"]) + float(DataDB.table("team", {}).get("hero_base_regen_per_tick", 0)))
	for j in DataDB.rows("jobs"):
		var jid := str(j["id"])
		var cnt := workers(jid)
		if cnt <= 0 or not job_available(jid):
			continue
		var spec := job_spec(jid)
		var produce: Dictionary = spec.get("produce", {})
		var consume: Dictionary = spec.get("consume", {})
		var mult := job_multiplier(jid)
		var ratio := 1.0
		for id in consume:
			var need := float(consume[id]) * cnt
			if need > 0.0:
				ratio = minf(ratio, res(id) / need)
		if not produce.is_empty():
			var room := 0.0
			for id in produce:
				var amt := float(produce[id]) * cnt * mult
				if amt > 0.0:
					room = maxf(room, (cap_of(id) - res(id)) / amt)
			ratio = minf(ratio, room)  # 产出已满就不再白白消耗原料
		ratio = clampf(ratio, 0.0, 1.0)
		for id in consume:
			resources[id] = maxf(0.0, res(id) - float(consume[id]) * cnt * ratio)
		for id in produce:
			add_resource(id, float(produce[id]) * cnt * mult * ratio)


# ============ 阶段 ============

func check_stages() -> void:
	var team_t = DataDB.table("team", {})
	var tu: Dictionary = team_t.get("unlock", {}) if team_t is Dictionary else {}
	_try_stage("P1", int(generator["level"]) >= 1)
	_try_stage("P2", population >= 3)
	_try_stage("P3", population >= int(tu.get("population", 5)) and has_item(str(tu.get("item", "crowbar"))))
	_try_stage("P4", has_item("card_blue"))
	_try_stage("P5", has_item("card_red") and int(generator["level"]) >= 2)
	_try_stage("P6", ending_met())


## 结局条件：config.ending.requires 里列出的 flag 都为真（缺省值只在配置缺失时用）
func ending_requires() -> Array:
	var e = DataDB.cfg("ending", {"requires": []})
	return e.get("requires", []) if e is Dictionary else []


func ending_met() -> bool:
	var req := ending_requires()
	if req.is_empty():
		return false
	for f in req:
		if not bool(flags.get(str(f), false)):
			return false
	return true


## 首领死亡标记：boss_<敌人 id>_dead（零号实验体 = boss_subject_zero_dead，与 config.ending.requires 一致）
func set_boss_dead(enemy_id: String) -> void:
	flags["boss_" + enemy_id + "_dead"] = true


## 旧存档：radio_fixed → radio_repaired；旧的重复标记 boss_zero_dead → boss_subject_zero_dead；
## 阶段 3 初版的 ending_room_cleared（零号收容室已清空）→ boss_subject_zero_dead
func _migrate_flags() -> void:
	if bool(flags.get("radio_fixed", false)):
		flags["radio_repaired"] = true
	flags.erase("radio_fixed")
	if bool(flags.get("boss_zero_dead", false)) or bool(flags.get("ending_room_cleared", false)):
		flags["boss_subject_zero_dead"] = true
	flags.erase("boss_zero_dead")
	flags.erase("ending_room_cleared")


## 无线电修理：花费和门槛来自 generator.json 的 radio_repair（cost / requires / consumes）
func radio_repair_cfg() -> Dictionary:
	var r = DataDB.generator_table().get("radio_repair", {})
	return r if r is Dictionary else {}


func can_fix_radio() -> bool:
	var rr := radio_repair_cfg()
	if rr.is_empty() or bool(flags.get("radio_repaired", false)):
		return false
	return cond_met(rr.get("requires", {})) and can_afford(rr.get("cost", {}))


func fix_radio() -> bool:
	if not can_fix_radio():
		return false
	var rr := radio_repair_cfg()
	if bool(rr.get("consumes", true)):
		spend(rr.get("cost", {}))
	flags["radio_repaired"] = true
	add_log("你把无线电零件装了回去，喇叭里传出沙沙的杂音。")
	AssetDB.play_sfx("radio_static")
	check_stages()
	return true


func ending_reached() -> bool:
	return stages.has("P6")


func _try_stage(s: String, ok: bool) -> void:
	if not ok or stages.has(s):
		return
	var i := STAGES.find(s)
	if i > 0 and not stages.has(STAGES[i - 1]):
		return
	stages.append(s)
	if DataDB.has_text("stage_" + s):
		add_log(DataDB.text("stage_" + s))
	stage_unlocked.emit(s)
