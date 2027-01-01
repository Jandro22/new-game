class_name InputActions
extends RefCounted
## Default key bindings, added at startup. Safe to call more than once.

const KEYS: Dictionary[StringName, Array] = {
	&"move_forward": [KEY_W],
	&"move_back": [KEY_S],
	&"move_left": [KEY_A],
	&"move_right": [KEY_D],
	&"jump": [KEY_SPACE],
	&"sprint": [KEY_SHIFT],
	&"crouch": [KEY_CTRL, KEY_C],
	&"reload": [KEY_R],
	&"prone": [KEY_Z],
	&"vault": [KEY_V],
	&"lean_left": [KEY_Q],
	&"lean_right": [KEY_E],
	&"free_look": [KEY_ALT],
	&"bandage": [KEY_H],
	&"grenade": [KEY_G],
	&"board": [KEY_F],
	&"change_seat": [KEY_J],
	&"sleep": [KEY_T],
	&"binoculars": [KEY_B],
	&"sidearm": [KEY_2],
	&"fire_selector": [KEY_3],
	&"optic": [KEY_X],
	&"zero_up": [KEY_BRACKETRIGHT, KEY_PAGEUP],
	&"zero_down": [KEY_BRACKETLEFT, KEY_PAGEDOWN],
	&"smoke": [KEY_4],
	&"armoury": [KEY_N],
}
const BUTTONS: Dictionary[StringName, MouseButton] = {
	&"fire": MOUSE_BUTTON_LEFT,
	&"aim": MOUSE_BUTTON_RIGHT,
}


static func register() -> void:
	for action: StringName in KEYS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for code: Key in KEYS[action]:
			var key: InputEventKey = InputEventKey.new()
			key.physical_keycode = code
			InputMap.action_add_event(action, key)
	for action: StringName in BUTTONS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var button: InputEventMouseButton = InputEventMouseButton.new()
		button.button_index = BUTTONS[action]
		InputMap.action_add_event(action, button)
