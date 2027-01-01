class_name SpaceYaml
extends RefCounted
## Minimal dependency-free YAML-subset parser for SpaceBlueprint files.


static func parse(text: String, errors: Array[String]) -> Dictionary:
	var lines: Array[Dictionary] = []
	for raw: String in text.split("\n"):
		var clean: String = _strip_comment(raw)
		if clean.strip_edges().is_empty():
			continue
		var indent: int = 0
		while indent < clean.length() and clean[indent] == " ":
			indent += 1
		lines.append({"indent": indent, "text": clean.strip_edges()})
	if lines.is_empty():
		errors.append("empty blueprint")
		return {}
	var idx: Array[int] = [0]
	var root: Variant = _parse_block(lines, idx, lines[0]["indent"] as int, errors)
	return root if root is Dictionary else {}


static func to_vec2(v: Variant) -> Vector2:
	if v is Vector2:
		return v as Vector2
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float((v as Array)[0]), float((v as Array)[1]))
	return Vector2.ZERO


static func _parse_block(
	lines: Array[Dictionary], idx: Array[int], min_indent: int, errors: Array[String]
) -> Variant:
	if idx[0] >= lines.size():
		return {}
	var first_text: String = lines[idx[0]]["text"]
	if first_text.begins_with("- "):
		return _parse_array(lines, idx, min_indent, errors)
	return _parse_dict(lines, idx, min_indent, errors)


static func _parse_array(
	lines: Array[Dictionary], idx: Array[int], min_indent: int, errors: Array[String]
) -> Array:
	var arr: Array = []
	while idx[0] < lines.size():
		var ln: Dictionary = lines[idx[0]]
		if (ln["indent"] as int) < min_indent or not (ln["text"] as String).begins_with("- "):
			break
		var body: String = (ln["text"] as String).substr(2).strip_edges()
		var item_indent: int = ln["indent"] as int
		idx[0] += 1
		if body.begins_with("{") or body.begins_with("["):
			arr.append(_parse_scalar(body))
		elif body.contains(":"):
			var item_dict: Dictionary = {}
			var colon: int = body.find(":")
			var k: String = body.substr(0, colon).strip_edges()
			var v: String = body.substr(colon + 1).strip_edges()
			if v.is_empty():
				if idx[0] < lines.size() and (lines[idx[0]]["indent"] as int) > item_indent:
					item_dict[k] = _parse_block(lines, idx, lines[idx[0]]["indent"] as int, errors)
				else:
					item_dict[k] = null
			else:
				item_dict[k] = _parse_scalar(v)
			if idx[0] < lines.size() and (lines[idx[0]]["indent"] as int) > item_indent:
				var more: Variant = _parse_block(lines, idx, lines[idx[0]]["indent"] as int, errors)
				if more is Dictionary:
					for mk: Variant in more as Dictionary:
						item_dict[mk] = (more as Dictionary)[mk]
			arr.append(item_dict)
		else:
			arr.append(_parse_scalar(body))
	return arr


static func _parse_dict(
	lines: Array[Dictionary], idx: Array[int], min_indent: int, errors: Array[String]
) -> Dictionary:
	var dict: Dictionary = {}
	while idx[0] < lines.size():
		var ln: Dictionary = lines[idx[0]]
		var ind: int = ln["indent"] as int
		var t: String = ln["text"]
		if ind < min_indent or t.begins_with("- "):
			break
		var colon: int = t.find(":")
		if colon < 0:
			errors.append("invalid blueprint line: '%s'" % t)
			idx[0] += 1
			continue
		var k: String = t.substr(0, colon).strip_edges()
		var v: String = t.substr(colon + 1).strip_edges()
		idx[0] += 1
		if v.is_empty():
			if idx[0] < lines.size() and (lines[idx[0]]["indent"] as int) > ind:
				dict[k] = _parse_block(lines, idx, lines[idx[0]]["indent"] as int, errors)
			else:
				dict[k] = {}
		else:
			dict[k] = _parse_scalar(v)
	return dict


static func _parse_scalar(raw: String) -> Variant:
	var s: String = raw.strip_edges()
	var result: Variant = s
	if s.begins_with("[") and s.ends_with("]"):
		var inner: String = s.substr(1, s.length() - 2).strip_edges()
		var out: Array = []
		for part: String in _split_top_level(inner, ","):
			if not part.strip_edges().is_empty():
				out.append(_parse_scalar(part))
		result = out
	elif s.begins_with("{") and s.ends_with("}"):
		var inner: String = s.substr(1, s.length() - 2).strip_edges()
		var out: Dictionary = {}
		for part: String in _split_top_level(inner, ","):
			var c: int = part.find(":")
			if c >= 0:
				var k: String = part.substr(0, c).strip_edges()
				var v: String = part.substr(c + 1).strip_edges()
				out[k] = _parse_scalar(v)
		result = out
	elif (s.begins_with('"') and s.ends_with('"')) or (s.begins_with("'") and s.ends_with("'")):
		result = s.substr(1, s.length() - 2)
	elif s == "true":
		result = true
	elif s == "false":
		result = false
	else:
		var num_s: String = s.trim_suffix("m")
		if num_s.is_valid_int():
			result = num_s.to_int()
		elif num_s.is_valid_float():
			result = num_s.to_float()
	return result


static func _split_top_level(s: String, sep: String) -> PackedStringArray:
	var out := PackedStringArray()
	var depth: int = 0
	var start: int = 0
	for i: int in s.length():
		var ch: String = s[i]
		if ch == "[" or ch == "{" or ch == "(":
			depth += 1
		elif ch == "]" or ch == "}" or ch == ")":
			depth = maxi(0, depth - 1)
		elif ch == sep and depth == 0:
			out.append(s.substr(start, i - start))
			start = i + 1
	out.append(s.substr(start))
	return out


static func _strip_comment(line: String) -> String:
	var in_quote: String = ""
	for i: int in line.length():
		var ch: String = line[i]
		if (ch == '"' or ch == "'") and in_quote.is_empty():
			in_quote = ch
		elif ch == in_quote:
			in_quote = ""
		elif ch == "#" and in_quote.is_empty():
			return line.substr(0, i)
	return line
