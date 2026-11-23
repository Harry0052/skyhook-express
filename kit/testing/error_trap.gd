class_name ErrorTrap
extends Logger
## Collects engine errors and script errors while tests or the play-test bot
## run, so "no runtime errors" is a measured result instead of a claim.

var errors: PackedStringArray = PackedStringArray()
var warnings: PackedStringArray = PackedStringArray()
## Substrings of messages that are known to be harmless in a headless/CI run.
var ignore: PackedStringArray = PackedStringArray(["ALSA", "audio_driver", "Unable to open audio"])

var _mutex: Mutex = Mutex.new()


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array) -> void:
	var text := rationale if not rationale.is_empty() else code
	var msg := "%s  [%s:%d %s]" % [text, file, line, function]
	for pattern in ignore:
		if msg.contains(pattern):
			return
	_mutex.lock()
	if error_type == ERROR_TYPE_WARNING:
		warnings.append(msg)
	else:
		errors.append(msg)
	_mutex.unlock()


func _log_message(_message: String, _error: bool) -> void:
	pass


func clear() -> void:
	_mutex.lock()
	errors = PackedStringArray()
	warnings = PackedStringArray()
	_mutex.unlock()


func snapshot_errors() -> PackedStringArray:
	_mutex.lock()
	var copy := errors.duplicate()
	_mutex.unlock()
	return copy
