extends Node
## Autoload "Audio": one-shot sound effects and looping music.
##
## Every .wav/.ogg in res://assets/audio is registered by its file name
## (without extension): `Audio.play("tap")`, `Audio.play_music("theme")`.
## Music and SFX have independent volumes stored in Save settings.

const DIR := "res://assets/audio"
const VOICES := 10
const MIN_REPEAT_MSEC := 30
const LOG_SIZE := 64

## Names of the most recent sounds played (newest last). Tests read this to
## prove feedback really fired.
var play_log: Array[String] = []

var _streams: Dictionary = {}
var _voices: Array[AudioStreamPlayer] = []
var _next_voice: int = 0
var _music: AudioStreamPlayer
var _music_name: String = ""
var _last_msec: Dictionary = {}
var _fade: Tween
var _warned: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus("Music")
	_ensure_bus("SFX")
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_voices.append(p)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	_scan()
	Save.settings_changed.connect(_on_setting_changed)
	apply_volumes()


func _exit_tree() -> void:
	shutdown()


## Stops everything and drops the loaded streams (call before quitting).
func shutdown() -> void:
	_kill_fade()
	_music_name = ""
	_music.stop()
	_music.stream = null
	for p in _voices:
		p.stop()
		p.stream = null
	_streams.clear()


func has_sound(sound: String) -> bool:
	return _streams.has(sound)


## Plays a one-shot effect. `pitch_spread` adds a little random pitch variety.
func play(sound: String, volume_db: float = 0.0, pitch: float = 1.0, pitch_spread: float = 0.0) -> void:
	_log(sound)
	if not _streams.has(sound):
		if not _warned.has(sound):
			_warned[sound] = true
			push_warning("Audio: no sound named '%s'" % sound)
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_msec.get(sound, -1000)) < MIN_REPEAT_MSEC:
		return
	_last_msec[sound] = now
	var p := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % VOICES
	p.stream = _streams[sound]
	p.volume_db = volume_db
	p.pitch_scale = maxf(0.05, pitch + (randf_range(-pitch_spread, pitch_spread) if pitch_spread > 0.0 else 0.0))
	p.play()


func play_music(track: String, fade_in: float = 0.8) -> void:
	if track == _music_name and _music.playing:
		return
	if not _streams.has(track):
		if not _warned.has(track):
			_warned[track] = true
			push_warning("Audio: no music named '%s'" % track)
		return
	_music_name = track
	var stream: AudioStream = _streams[track]
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
	_music.stream = stream
	_kill_fade()
	_music.volume_db = -40.0 if fade_in > 0.0 else 0.0
	_music.play()
	if fade_in > 0.0:
		_fade = create_tween()
		_fade.tween_property(_music, "volume_db", 0.0, fade_in)


func stop_music(fade_out: float = 0.5) -> void:
	_music_name = ""
	_kill_fade()
	if not _music.playing:
		return
	if fade_out <= 0.0:
		_music.stop()
		return
	_fade = create_tween()
	_fade.tween_property(_music, "volume_db", -40.0, fade_out)
	_fade.tween_callback(_music.stop)


func current_music() -> String:
	return _music_name


## Quietens the music while a pause/menu is on top.
func duck_music(ducked: bool) -> void:
	if not _music.playing:
		return
	_kill_fade()
	_fade = create_tween()
	_fade.tween_property(_music, "volume_db", -12.0 if ducked else 0.0, 0.25)


func apply_volumes() -> void:
	_set_bus("Music", float(Save.setting("music", 0.7)))
	_set_bus("SFX", float(Save.setting("sfx", 1.0)))


func _on_setting_changed(key: String) -> void:
	if key in ["music", "sfx"]:
		apply_volumes()


func _set_bus(bus: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, linear <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(linear, 0.001, 1.0)))


func _ensure_bus(bus: String) -> void:
	if AudioServer.get_bus_index(bus) >= 0:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus)
	AudioServer.set_bus_send(idx, "Master")


func _scan() -> void:
	if not DirAccess.dir_exists_absolute(DIR):
		return
	for file in ResourceLoader.list_directory(DIR):
		var ext := file.get_extension().to_lower()
		if ext in ["wav", "ogg", "mp3"]:
			var res: Resource = load(DIR.path_join(file))
			if res is AudioStream:
				_streams[file.get_basename()] = res


func _kill_fade() -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = null


func _log(sound: String) -> void:
	play_log.append(sound)
	if play_log.size() > LOG_SIZE:
		play_log.remove_at(0)
