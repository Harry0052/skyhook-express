class_name TestCase
extends RefCounted
## Base class for headless tests. Put files named `test_*.gd` in res://tests,
## extend TestCase and add methods named `test_*`. A fresh instance is created
## for every test method.

var tree: SceneTree
var failures: PackedStringArray = PackedStringArray()
var checks: int = 0
## Set true in a test that deliberately provokes engine errors.
var allow_errors: bool = false

var _owned: Array[Node] = []


func before_each() -> void:
	pass


func after_each() -> void:
	pass


# ---- assertions ---------------------------------------------------------------
func ok(cond: bool, msg: String = "") -> bool:
	checks += 1
	if not cond:
		failures.append("expected true: " + msg)
	return cond


func no(cond: bool, msg: String = "") -> bool:
	checks += 1
	if cond:
		failures.append("expected false: " + msg)
	return not cond


func eq(got: Variant, want: Variant, msg: String = "") -> bool:
	checks += 1
	var same: bool = typeof(got) == typeof(want) and got == want
	if not same and typeof(got) in [TYPE_INT, TYPE_FLOAT] and typeof(want) in [TYPE_INT, TYPE_FLOAT]:
		same = is_equal_approx(float(got), float(want))
	if not same:
		failures.append("%s: got %s, want %s" % [msg, _show(got), _show(want)])
	return same


func ne(got: Variant, unwanted: Variant, msg: String = "") -> bool:
	checks += 1
	if got == unwanted:
		failures.append("%s: got unwanted value %s" % [msg, _show(got)])
		return false
	return true


func near(got: float, want: float, tolerance: float, msg: String = "") -> bool:
	checks += 1
	if is_nan(got) or absf(got - want) > tolerance:
		failures.append("%s: got %s, want %s (+/- %s)" % [msg, got, want, tolerance])
		return false
	return true


func gt(got: float, limit: float, msg: String = "") -> bool:
	checks += 1
	if not got > limit:
		failures.append("%s: got %s, want > %s" % [msg, got, limit])
		return false
	return true


func ge(got: float, limit: float, msg: String = "") -> bool:
	checks += 1
	if not got >= limit:
		failures.append("%s: got %s, want >= %s" % [msg, got, limit])
		return false
	return true


func lt(got: float, limit: float, msg: String = "") -> bool:
	checks += 1
	if not got < limit:
		failures.append("%s: got %s, want < %s" % [msg, got, limit])
		return false
	return true


func le(got: float, limit: float, msg: String = "") -> bool:
	checks += 1
	if not got <= limit:
		failures.append("%s: got %s, want <= %s" % [msg, got, limit])
		return false
	return true


func fail(msg: String) -> void:
	checks += 1
	failures.append(msg)


# ---- scene helpers ------------------------------------------------------------
## Adds a node under the root for the duration of this test.
func add(node: Node) -> Node:
	tree.root.add_child(node)
	_owned.append(node)
	return node


func frames(count: int = 1) -> void:
	for i in count:
		await tree.process_frame


func physics_frames(count: int = 1) -> void:
	for i in count:
		await tree.physics_frame


## A unique scratch save path for tests that touch the file system.
func temp_path(tag: String = "save") -> String:
	return "user://test_%s_%d_%d.json" % [tag, Time.get_ticks_usec(), randi() % 100000]


func cleanup() -> void:
	for n in _owned:
		if is_instance_valid(n):
			n.queue_free()
	_owned.clear()


func _show(v: Variant) -> String:
	var s := var_to_str(v)
	return s if s.length() <= 160 else s.substr(0, 157) + "..."
