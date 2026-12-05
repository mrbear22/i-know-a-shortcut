@tool
extends EditorPlugin

const ContentDigest = preload("res://src/content/content_digest.gd")

class DigestExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "Content fingerprints"

	func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		var filesystem: EditorFileSystem = EditorInterface.get_resource_filesystem()
		var paths: Array[String] = []
		_collect_paths(filesystem.get_filesystem(), paths)
		add_file(ContentDigest.INDEX_PATH, JSON.stringify(ContentDigest.build_index(paths)).to_utf8_buffer(), false)

	func _collect_paths(directory: EditorFileSystemDirectory, paths: Array[String]) -> void:
		for index: int in directory.get_file_count():
			paths.append(directory.get_file_path(index))
		for index: int in directory.get_subdir_count():
			_collect_paths(directory.get_subdir(index), paths)

var _exporter: DigestExport

func _enter_tree() -> void:
	_exporter = DigestExport.new()
	add_export_plugin(_exporter)

func _exit_tree() -> void:
	remove_export_plugin(_exporter)
