class_name MinHeap
extends RefCounted
## Hands back the item with the lowest key first. Used by every shortest-path search.

## Key of the item `pop` last returned.
var key: float = 0.0

var _keys: PackedFloat64Array = PackedFloat64Array()
var _items: PackedInt32Array = PackedInt32Array()


func is_empty() -> bool:
	return _items.is_empty()


## The lowest key waiting.
func peek() -> float:
	return _keys[0]


func push(new_key: float, item: int) -> void:
	var i: int = _keys.size()
	_keys.append(new_key)
	_items.append(item)
	while i > 0:
		var up: int = (i - 1) >> 1
		if _keys[up] <= new_key:
			break
		_keys[i] = _keys[up]
		_items[i] = _items[up]
		i = up
	_keys[i] = new_key
	_items[i] = item


func pop() -> int:
	key = _keys[0]
	var top: int = _items[0]
	var last: int = _keys.size() - 1
	var moved: float = _keys[last]
	var item: int = _items[last]
	_keys.resize(last)
	_items.resize(last)
	if last == 0:
		return top
	var i: int = 0
	while true:
		var child: int = i * 2 + 1
		if child >= last:
			break
		if child + 1 < last and _keys[child + 1] < _keys[child]:
			child += 1
		if _keys[child] >= moved:
			break
		_keys[i] = _keys[child]
		_items[i] = _items[child]
		i = child
	_keys[i] = moved
	_items[i] = item
	return top
