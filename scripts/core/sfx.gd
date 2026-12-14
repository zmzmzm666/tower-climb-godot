extends Node
## 小音效播放器（autoload：Sfx）。音效文件和音量在 data/audio.json。
## 网页端浏览器要求用户先交互（例如点「开始爬塔」）才会出声；
## 在那之前调用 play() 不会报错，只是听不到。

const POOL_SIZE := 12

var cfg: Dictionary = {}
var muted: bool = false
var played_count: Dictionary = {}   # 调试 / 验证用：每个事件实际触发播放的次数
var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _last_played: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reload()
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)

func reload() -> void:
	cfg = ConfigDB.audio if ConfigDB.audio is Dictionary else {}
	muted = bool(cfg.get("startMuted", false))
	_apply_master()
	_streams.clear()
	var sounds: Dictionary = cfg.get("sounds", {})
	for key in sounds.keys():
		var path := str(sounds[key].get("file", ""))
		if path != "" and ResourceLoader.exists(path):
			_streams[key] = load(path)
		else:
			push_warning("音效缺失: %s -> %s" % [key, path])

func _apply_master() -> void:
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, float(cfg.get("masterVolumeDb", -6.0)))
	AudioServer.set_bus_mute(bus, muted)

func set_muted(v: bool) -> void:
	muted = v
	_apply_master()

func toggle_muted() -> bool:
	set_muted(not muted)
	return muted

func loaded_count() -> int:
	return _streams.size()

func play(key: String) -> void:
	var sounds: Dictionary = cfg.get("sounds", {})
	if not sounds.has(key) or not _streams.has(key):
		return
	var s: Dictionary = sounds[key]
	var now := Time.get_ticks_msec() / 1000.0
	var min_interval := float(s.get("minInterval", 0.0))
	if min_interval > 0.0 and _last_played.has(key) and now - float(_last_played[key]) < min_interval:
		return
	_last_played[key] = now
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[key]
	p.volume_db = float(s.get("volumeDb", 0.0))
	var variation := float(s.get("pitchVariation", 0.0))
	p.pitch_scale = float(s.get("pitch", 1.0)) * (1.0 + randf_range(-variation, variation))
	p.play()
	played_count[key] = int(played_count.get(key, 0)) + 1
