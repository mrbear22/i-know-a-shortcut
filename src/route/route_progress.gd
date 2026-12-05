extends RefCounted
## Host-owned progress for one expedition. The studio has no course progress.

var distance: float = 0.0
var _start: Vector3
var _finish: CollisionShape3D
var _camps: Dictionary[int, bool] = {}

func _init(start: Vector3, finish: CollisionShape3D) -> void:
	_start = start
	_finish = finish

func record_camp(station: int) -> void:
	if station > 0:
		_camps[station] = true

func camp_count() -> int:
	return _camps.size()

func measure(peers: Dictionary, downed: Dictionary, lost: Dictionary) -> bool:
	var box: BoxShape3D = _finish.shape as BoxShape3D
	var bounds: AABB = AABB(-box.size * 0.5, box.size)
	var together: bool = true
	var arrived: int = 0
	for peer: int in peers:
		if lost.has(peer):
			continue
		var body: Node3D = downed.get(peer, peers[peer])
		var offset: Vector3 = body.position - _start
		distance = maxf(distance, Vector2(offset.x, offset.z).length())
		if bounds.has_point(_finish.to_local(body.global_position)):
			arrived += 1
		else:
			together = false
	return together and arrived > 0
