extends RefCounted
## Reliable clip transfer with one acknowledged part in flight per peer.

const Clips := preload("res://src/route/expedition_camera.gd")
const PART_BYTES: int = 128 * 1024
const MAX_PARTS: int = 40
const RETRY_MSEC: int = 2000
static var _key_pattern: RegEx = RegEx.create_from_string("^[a-f0-9]{64}$")

enum Part { IGNORE, ACKNOWLEDGE, COMPLETE }

class Upload:
	var key: String
	var data: PackedByteArray
	var index: int = 0
	var retry_at: int = 0

class Download:
	var key: String
	var count: int
	var next: int = 0
	var data: PackedByteArray
	var completed: bool = false

var _pending: Dictionary[int, Dictionary] = {}
var _uploads: Dictionary[int, Upload] = {}
var _downloads: Dictionary[int, Download] = {}

func enqueue(peer: int, key: String, run: String) -> void:
	if not _pending.has(peer):
		_pending[peer] = {}
	_pending[peer][key] = run

func has_run(peer: int, run: String) -> bool:
	var queue: Dictionary = _pending.get(peer, {})
	return run in queue.values()

func advance(now: int, send: Callable, preferred_run: String = "") -> void:
	for peer: int in _pending.keys():
		var queue: Dictionary = _pending[peer]
		var upload: Upload = _uploads.get(peer)
		if not upload:
			var key: String = queue.find_key(preferred_run) if not preferred_run.is_empty() and preferred_run in queue.values() else queue.keys()[0]
			var clip: Dictionary = Clips.load_clip(Clips.segment_path(key))
			var data: PackedByteArray = var_to_bytes(clip)
			if Clips.segment_key(clip) != key or data.size() > MAX_PARTS * PART_BYTES:
				_drop(peer, key)
				continue
			upload = Upload.new()
			upload.key = key
			upload.data = data
			_uploads[peer] = upload
		if now < upload.retry_at:
			continue
		var count: int = _part_count(upload.data.size())
		var offset: int = upload.index * PART_BYTES
		upload.retry_at = now + RETRY_MSEC
		send.call(peer, upload.key, upload.index, count, upload.data.slice(offset, offset + PART_BYTES))

func acknowledge(peer: int, key: String, index: int) -> void:
	var upload: Upload = _uploads.get(peer)
	if not upload or upload.key != key or upload.index != index:
		return
	upload.index += 1
	upload.retry_at = 0
	if upload.index == _part_count(upload.data.size()):
		_drop(peer, key)

func receive(peer: int, key: String, index: int, count: int, part: PackedByteArray) -> Part:
	if key.length() != 64 or not _key_pattern.search(key) or count < 1 or count > MAX_PARTS or index < 0 or index >= count:
		return Part.IGNORE
	if part.is_empty() or part.size() > PART_BYTES or (index < count - 1 and part.size() != PART_BYTES):
		return Part.IGNORE
	var download: Download = _downloads.get(peer)
	if index == 0 and (not download or download.key != key):
		download = Download.new()
		download.key = key
		download.count = count
		_downloads[peer] = download
	if not download or download.key != key or download.count != count or index > download.next:
		return Part.IGNORE
	if index < download.next:
		return Part.ACKNOWLEDGE
	if not download.completed:
		download.data.append_array(part)
		if index == count - 1:
			download.completed = true
		else:
			download.next += 1
	return Part.COMPLETE if download.completed else Part.ACKNOWLEDGE

func assembled(peer: int) -> Variant:
	return bytes_to_var(_downloads[peer].data)

func finish(peer: int) -> void:
	var download: Download = _downloads[peer]
	download.next += 1
	download.data.clear()

func retain_peers(players: Dictionary) -> void:
	for peer: int in _pending.keys():
		if not players.has(peer):
			_pending.erase(peer)
			_uploads.erase(peer)
	for peer: int in _downloads.keys():
		if not players.has(peer):
			_downloads.erase(peer)

func reset(keep_pending: bool) -> void:
	_uploads.clear()
	_downloads.clear()
	if not keep_pending:
		_pending.clear()

func _drop(peer: int, key: String) -> void:
	_uploads.erase(peer)
	var queue: Dictionary = _pending[peer]
	queue.erase(key)
	if queue.is_empty():
		_pending.erase(peer)

static func _part_count(size: int) -> int:
	return ceili(float(size) / PART_BYTES)
