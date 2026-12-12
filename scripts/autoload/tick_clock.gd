extends Node
## TickClock：驱动模拟时间。每 tick_seconds（config.json）结算一次产出/消耗；
## 实时部分（冷却、发电机衰减、幸存者到来、事件计时）每帧推进。
## 调试加速：把整个模拟时间按 tick_seconds / debug_tick_seconds 放大（默认 10s → 1s，所有计时同比加速）。

signal ticked(tick_count: int)

const MAX_STEP := 0.5

var tick_seconds: float = 10.0
var debug_tick_seconds: float = 1.0
var debug_fast := false
var paused := false
var acc: float = 0.0
var tick_count: int = 0


func _ready() -> void:
	tick_seconds = maxf(0.1, float(DataDB.cfg("tick_seconds", 10)))
	debug_tick_seconds = maxf(0.1, float(DataDB.cfg("debug_tick_seconds", 1)))


func time_scale() -> float:
	return tick_seconds / debug_tick_seconds if debug_fast else 1.0


func _process(delta: float) -> void:
	if not paused:
		step(delta * time_scale())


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


func to_dict() -> Dictionary:
	return {"acc": acc, "tick_count": tick_count}


func from_dict(d: Dictionary) -> void:
	acc = float(d.get("acc", 0.0))
	tick_count = int(d.get("tick_count", 0))
