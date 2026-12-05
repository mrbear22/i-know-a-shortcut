extends RefCounted
## Client snapshot history and timing for one world session.

const SNAPSHOT_DELAY: float = 0.11
const MAX_SNAPSHOT_DELAY: float = 0.25
const MAX_EXTRAPOLATION: float = 0.12
var _net_history: Dictionary = {}
var _latest_snapshot: float = -1.0
var _snapshot_arrival: float = 0.0
var _arrival_variation: float = 0.0
var _playback_time: float = 0.0
var _log_network: bool = "--net-diagnostics" in OS.get_cmdline_user_args()
var _sent_input_at: Dictionary[int, float] = {}
var _next_network_log: float = 0.0
var _max_input_ack: float = 0.0
var _max_snapshot_gap: float = 0.0
var _max_frame_time: float = 0.0

## Only the main snapshot sets the playback clock. Prop batches may arrive out of order.
func observe_snapshot(at: float, now: float) -> void:
	if at <= _latest_snapshot:
		return
	if _latest_snapshot < 0.0:
		_playback_time = at - SNAPSHOT_DELAY
	else:
		var gap: float = now - _snapshot_arrival
		var variation: float = absf(gap - (at - _latest_snapshot))
		_arrival_variation = lerpf(_arrival_variation, variation, 0.18 if variation > _arrival_variation else 0.05)
		_max_snapshot_gap = maxf(_max_snapshot_gap, gap)
	_latest_snapshot = at
	_snapshot_arrival = now

func time() -> float:
	return _playback_time

## Absorb arrival jitter by adjusting playback speed, without rewinding the render timeline.
func advance(delta: float, now: float) -> void:
	if _latest_snapshot < 0.0:
		return
	var delay: float = clampf(SNAPSHOT_DELAY + 2.0 * _arrival_variation, SNAPSHOT_DELAY, MAX_SNAPSHOT_DELAY)
	var target: float = _latest_snapshot + minf(now - _snapshot_arrival, delay) - delay
	var rate: float = clampf(1.0 + (target - _playback_time) * 2.0, 0.8, 1.25)
	if _latest_snapshot - _playback_time > 0.75:
		_playback_time = _latest_snapshot - delay
	_playback_time = minf(_playback_time + delta * rate, _latest_snapshot + MAX_EXTRAPOLATION)

func report_frame(delta: float, now: float) -> void:
	if not _log_network:
		return
	_max_frame_time = maxf(_max_frame_time, delta)
	if _next_network_log == 0.0:
		_next_network_log = now + 5.0
	if now < _next_network_log:
		return
	print("Мережа. Максимум за 5 с. Підтвердження вводу %.1f мс, проміжок між знімками %.1f мс, кадр %.1f мс." %
		[_max_input_ack * 1000.0, _max_snapshot_gap * 1000.0, _max_frame_time * 1000.0])
	_next_network_log = now + 5.0
	_max_input_ack = 0.0
	_max_snapshot_gap = 0.0
	_max_frame_time = 0.0

func push(key: Variant, at: float, value: Variant) -> void:
	if at < 0.0:
		return
	var history: Array = _net_history.get(key, [])
	if not history.is_empty() and at <= float(history[-1][0]):
		return
	history.append([at, value])
	while history.size() > 2 and float(history[1][0]) < at - 1.0:
		history.pop_front()
	_net_history[key] = history

## [earlier, later, weight] around `at`; the weight runs past 1.0 for a short extrapolation.
func sample(key: Variant, at: float) -> Array:
	var history: Array = _net_history.get(key, [])
	if history.is_empty():
		return []
	if history.size() == 1 or at <= float(history[0][0]):
		return [history[0][1], history[0][1], 0.0]
	for index in range(1, history.size()):
		var later: Array = history[index]
		if float(later[0]) >= at:
			var earlier: Array = history[index - 1]
			var span: float = maxf(float(later[0]) - float(earlier[0]), 0.001)
			return [earlier[1], later[1], (at - float(earlier[0])) / span]
	var last: Array = history[-1]
	var before: Array = history[-2]
	var gap: float = maxf(float(last[0]) - float(before[0]), 0.001)
	return [before[1], last[1], 1.0 + minf(at - float(last[0]), MAX_EXTRAPOLATION) / gap]

static func blend_pose(a: Transform3D, b: Transform3D, weight: float) -> Transform3D:
	if weight <= 1.0:
		return a.interpolate_with(b, weight)
	return Transform3D(b.basis, b.origin + (b.origin - a.origin) * (weight - 1.0))

func forget(key: Variant) -> void:
	_net_history.erase(key)

func record_input(sequence: int, now: float) -> void:
	if not _log_network:
		return
	_sent_input_at[sequence] = now
	if _sent_input_at.size() > 64:
		_sent_input_at.erase(_sent_input_at.keys()[0])

func acknowledge_input(sequence: int, now: float) -> void:
	if _sent_input_at.has(sequence):
		_max_input_ack = maxf(_max_input_ack, now - _sent_input_at[sequence])

func forget_input(sequence: int) -> void:
	_sent_input_at.erase(sequence)

func clear_inputs() -> void:
	_sent_input_at.clear()
