class_name Radio
extends CanvasLayer
## Every message the game gives: who says it, their words on screen and their voice on the net.
## Lines and clips are written by tools/make_radio.py.

const FOLDER: String = "res://audio/radio/"
const COLORS: Dictionary[String, Color] = {
	"SERGEANT": Color("#a6f08c"), "DRIVER": Color("#ffd66b"), "COMMAND": Color("#6fd0ff")
}
const WAITING: int = 3
## How long the words stay after the voice has finished.
const LINGER: float = 1.5

static var _lines: Dictionary = {}

var speaking: String = ""
var _queue: Array[String] = []
var _left: float = 0.0
var _panel: Control
var _speaker: Label
var _text: Label
var _voice: AudioStreamPlayer = AudioStreamPlayer.new()


static func lines() -> Dictionary:
	if _lines.is_empty():
		_lines = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "lines.json"))
	return _lines


func _ready() -> void:
	name = "Radio"
	layer = 11
	var rows: VBoxContainer = FieldInterface.panel(self, Control.PRESET_CENTER_BOTTOM, "Net")
	_panel = rows.get_parent() as Control
	_panel.offset_bottom = -92.0
	_panel.offset_top = -92.0
	rows.custom_minimum_size.x = 380.0
	_speaker = FieldInterface.label(rows, "", 14)
	_text = FieldInterface.label(rows, "", 20)
	_panel.hide()
	_voice.volume_db = -3.0
	add_child(_voice)


## Queues a spoken line. An urgent one cuts in over whatever is being said.
func say(id: String, urgent: bool = false) -> void:
	if not lines().has(id):
		push_warning("No radio line '%s'" % id)
		return
	if id == speaking or id in _queue:
		return
	if urgent:
		_queue.push_front(id)
		_left = 0.0
	elif _queue.size() < WAITING:
		_queue.append(id)


## Words from the game itself, with no voice: saving, missing things.
func notice(text: String, seconds: float = 4.0) -> void:
	_show("", text, seconds)


func _process(delta: float) -> void:
	_left -= delta
	if _left > 0.0:
		return
	speaking = ""
	if _queue.is_empty():
		_panel.hide()
		return
	var id: String = _queue.pop_front()
	var line: Dictionary = lines()[id]
	var clip: AudioStream = load(FOLDER + id + ".wav")
	_voice.stream = clip
	_voice.play()
	speaking = id
	_show(line["speaker"], line["text"], clip.get_length() + LINGER)


func _show(speaker: String, text: String, seconds: float) -> void:
	_speaker.text = speaker
	_speaker.visible = not speaker.is_empty()
	_speaker.add_theme_color_override(&"font_color", COLORS.get(speaker, Color.WHITE))
	_text.text = text
	_left = seconds
	_panel.show()
