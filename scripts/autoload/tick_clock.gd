extends Node
## TickClock：驱动模拟时间。每 tick_seconds（config.json）结算一次产出/消耗；
## 实时部分（冷却、发电机衰减、幸存者到来、事件计时、探险移动、战斗）每帧推进。
## 暂停：paused 时不推进任何模拟时间。
## 倍速：speeds 来自 config.time_controls.speeds（缺省 1/2/5/10），整个模拟时间统一乘以当前倍速。

signal ticked(tick_count: int)
signal controls_changed

const MAX_STEP := 0.5
const DEFAULT_SPEEDS := [1, 2, 5, 10]

var tick_seconds: float = 10.0
var paused := false
var speed_index := 0
var speeds: Array = DEFAULT_SPEEDS.duplicate()
var pause_enabled := true
var remember_speed := true
var acc: float = 0.0
var tick_count: int = 0


func _ready() -> void:
	tick_seconds = maxf(0.1, float(DataDB.cfg("tick_seconds", 10)))
	var tc = DataDB.cfg("time_controls", {})
	if tc is Dictionary:
		pause_enabled = bool(tc.get("pause", true))
		remember_speed = bool(tc.get("remember_speed", true))
		var s: Array = tc.get("speeds", [])
		if not s.is_empty():
			speeds = []
			for v in s:
				speeds.append(int(v))
	speed_index = 0


func time_scale() -> float:
	return float(speeds[clampi(speed_index, 0, speeds.size() - 1)])


func speed() -> int:
	return int(time_scale())


## 切到下一档倍速：1 → 2 → 5 → 10 → 1
func cycle_speed() -> void:
	speed_index = (speed_index + 1) % speeds.size()
	controls_changed.emit()


func set_speed(v: int) -> void:
	var i := speeds.find(v)
	speed_index = i if i >= 0 else 0
	controls_changed.emit()


func set_paused(p: bool) -> void:
	if paused != p:
		paused = p
		controls_changed.emit()


func toggle_pause() -> void:
	set_paused(not paused)


func _process(delta: float) -> void:
	advance_real(delta)


## 真实经过 real_dt 秒：暂停时什么都不做，否则按当前倍速推进模拟时间
func advance_real(real_dt: float) -> void:
	var d := sim_delta(real_dt)
	if d > 0.0:
		step(d)


## 推进 dt 秒模拟时间（测试直接调用）。大步长会被切成 MAX_STEP 的小步，保证结果与帧率无关。
func step(dt: float) -> void:
	while dt > 0.0:
		var s: float = minf(dt, MAX_STEP)
		dt -= s
		GameState.advance(s)
		acc += s
		while acc >= tick_seconds:
			acc -= tick_seconds
			tick_count += 1
			GameState.do_tick()
			ticked.emit(tick_count)


## 真实经过 real_dt 秒时应当推进的模拟时间（暂停为 0）
func sim_delta(real_dt: float) -> float:
	return 0.0 if paused else real_dt * time_scale()


func to_dict() -> Dictionary:
	return {"acc": acc, "tick_count": tick_count, "paused": paused, "speed": speed()}


func from_dict(d: Dictionary) -> void:
	acc = float(d.get("acc", 0.0))
	tick_count = int(d.get("tick_count", 0))
	paused = bool(d.get("paused", false))
	set_speed(int(d.get("speed", 1)) if remember_speed else 1)
