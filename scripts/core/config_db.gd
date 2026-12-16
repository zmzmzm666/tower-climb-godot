extends Node
## 从 data/*.json 加载配置。策划改表后重新运行 / 重新导出即可。
## 选用 JSON：不依赖 Godot 编辑器，便于和文档一起改、也方便 git diff。

var settings: Dictionary = {}
var player: Dictionary = {}
var enemies: Dictionary = {}
var boss: Dictionary = {}
var boss_ranged: Dictionary = {}
var floors: Array = []
var upgrades: Array = []
var deck: Dictionary = {}
var audio: Dictionary = {}

func _ready() -> void:
	reload()

func reload() -> void:
	settings = _load_json("res://data/settings.json")
	player = _load_json("res://data/player.json")
	enemies = _load_json("res://data/enemies.json")
	boss = _load_json("res://data/boss.json")
	boss_ranged = _load_json("res://data/boss_ranged.json")
	floors = _load_json("res://data/floors.json")
	upgrades = _load_json("res://data/upgrades.json")
	deck = _load_json("res://data/deck.json")
	audio = _load_json("res://data/audio.json")

func _load_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("无法打开配置: %s" % path)
		return {}
	var text := f.get_as_text()
	var data = JSON.parse_string(text)
	if data == null:
		push_error("JSON 解析失败: %s" % path)
		return {}
	return data
