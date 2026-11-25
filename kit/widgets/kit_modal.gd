class_name KitModal
extends Control
## Dimmed full-screen dialog with a centred card. Show it with App.push_modal().
## `closed` fires exactly once with the id of the button that closed it
## ("dismiss" when the backdrop or the back button closed it).

signal closed(result: String)

var dismissible: bool = true
var card: PanelContainer
var content: VBoxContainer
var buttons: VBoxContainer
var result: String = ""

var _closing: bool = false
var _dim: ColorRect
var _title: Label
var _scroll: ScrollContainer
var _max_width: float = 420.0


func _init(title_text: String = "", p_dismissible: bool = true, max_width: float = 420.0) -> void:
	dismissible = p_dismissible
	_max_width = max_width
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.62)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.gui_input.connect(_on_dim_input)
	add_child(_dim)

	card = UI.card(22.0)
	card.name = "Card"
	add_child(card)
	var outer := UI.vbox(14)
	card.add_child(outer)
	_title = UI.title(title_text, 26)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.visible = not title_text.is_empty()
	outer.add_child(_title)
	content = UI.vbox(12)
	_scroll = UI.scroll(content)
	outer.add_child(_scroll)
	buttons = UI.vbox(10)
	outer.add_child(buttons)


func _ready() -> void:
	get_viewport().size_changed.connect(_layout)
	App.safe_area_changed.connect(_layout)
	_layout()
	_layout.call_deferred()
	modulate.a = 0.0
	var t := create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(self, "modulate:a", 1.0, 0.05 if App.reduced_motion() else 0.14)
	if not App.reduced_motion():
		card.scale = Vector2(0.94, 0.94)
		t.parallel().tween_property(card, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func add(control: Control) -> KitModal:
	content.add_child(control)
	_layout.call_deferred()
	return self


func add_text(text: String, size: float = 17.0) -> KitModal:
	return add(UI.body(text, size))


## Adds a button that closes the modal with `id` (and calls `on_press` first if given).
func add_button(text: String, kind: String = "primary", id: String = "", on_press: Callable = Callable(), icon: String = "") -> KitButton:
	var b := UI.button(text, kind, icon)
	b.name = (id if not id.is_empty() else text).to_pascal_case() + "Button"
	b.pressed.connect(func() -> void:
		if on_press.is_valid():
			on_press.call()
		close(id if not id.is_empty() else text.to_lower()))
	buttons.add_child(b)
	_layout.call_deferred()
	return b


## Adds a button that does NOT close the modal. `id` names the node (<Id>Button).
func add_action(text: String, kind: String, on_press: Callable, icon: String = "", id: String = "") -> KitButton:
	var b := UI.button(text, kind, icon)
	b.name = (id if not id.is_empty() else text).to_pascal_case() + "Button"
	b.pressed.connect(on_press)
	buttons.add_child(b)
	_layout.call_deferred()
	return b


func close(p_result: String = "dismiss") -> void:
	if _closing:
		return
	_closing = true
	result = p_result
	closed.emit(p_result)
	# A closing dialog must not react any more (e.g. to a fast double tap):
	# an invisible shield on top swallows input until it is gone.
	var shield := Control.new()
	shield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shield.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shield)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(self, "modulate:a", 0.0, 0.04 if App.reduced_motion() else 0.1)
	t.tween_callback(queue_free)


func is_closing() -> bool:
	return _closing


func _on_dim_input(event: InputEvent) -> void:
	if dismissible and event is InputEventMouseButton and event.pressed:
		close("dismiss")


func _layout() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport_rect().size
	var m: Dictionary = App.safe_margins()
	var left: float = m["left"]
	var top: float = m["top"]
	var avail_w: float = vp.x - left - float(m["right"]) - 32.0
	var avail_h: float = vp.y - top - float(m["bottom"]) - 48.0
	var w := minf(_max_width, avail_w)
	card.custom_minimum_size.x = w
	# Let the content take its natural height up to the space available, then scroll.
	var chrome := 44.0 + (_title.get_combined_minimum_size().y + 14.0 if _title.visible else 0.0) + buttons.get_combined_minimum_size().y + 14.0
	var want := content.get_combined_minimum_size().y
	_scroll.custom_minimum_size.y = clampf(want, 0.0, maxf(80.0, avail_h - chrome))
	card.reset_size()
	var sz := card.get_combined_minimum_size()
	card.size = Vector2(w, sz.y)
	card.position = Vector2(left + 16.0 + (avail_w - w) * 0.5, top + 24.0 + (avail_h - sz.y) * 0.5)
	card.pivot_offset = card.size * 0.5
