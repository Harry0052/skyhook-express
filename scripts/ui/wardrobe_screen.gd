extends Screen
## Wardrobe: spend banked delivery stamps on cosmetic unlocks and equip them.
## Every card is functional - nothing here is a decorative or fake lock.

const SECTIONS := [["outfit", "COURIER OUTFITS"], ["grapple", "GRAPPLE LINES"], ["hood", "NEIGHBOURHOODS"]]

var _list: VBoxContainer
var _wallet: Label
var _burst: Burst
var _backdrop: SkyBackdrop


func _enter() -> void:
	App.set_state("HOME")
	_backdrop = SkyBackdrop.new(Progress.equipped_item(Save.data, "hood"))
	_backdrop.drift = 8.0
	add_child(_backdrop)
	var shade := ColorRect.new()
	shade.color = Draw.alpha(Pal.NAVY, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var safe := UI.safe_area(16.0, 560.0)
	add_child(safe)
	var col := UI.vbox(12)
	safe.add_child(col)

	var header := UI.hbox(10)
	col.add_child(header)
	var back := UI.icon_button("back", 52.0, "secondary")
	back.name = "BackButton"
	back.sound = "back"
	back.pressed.connect(func() -> void: App.go("home"))
	header.add_child(back)
	var title := UI.title("Wardrobe", 32)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var wallet_row := UI.hbox(6)
	wallet_row.custom_minimum_size.x = 52
	wallet_row.alignment = BoxContainer.ALIGNMENT_END
	wallet_row.add_child(StampIcon.new(26))
	_wallet = UI.label("0", 20, Pal.AMBER, true)
	_wallet.name = "WalletLabel"
	wallet_row.add_child(_wallet)
	header.add_child(wallet_row)

	_list = UI.vbox(10)
	_list.name = "ItemList"
	col.add_child(UI.scroll(_list))
	_burst = Burst.new()
	add_child(_burst)
	_rebuild()


func _rebuild() -> void:
	for c in _list.get_children():
		c.queue_free()
	_wallet.text = str(int(Save.data["stamps"]))
	for section in SECTIONS:
		var slot: String = section[0]
		var head := UI.label(str(section[1]), 14, Pal.TEXT_DIM, true, HORIZONTAL_ALIGNMENT_LEFT)
		_list.add_child(head)
		for item in Progress.items_in(slot):
			_list.add_child(_card(slot, item))
	var footnote := UI.label("Everything here is cosmetic. Stamps come only from deliveries.", 13, Pal.TEXT_DIM)
	footnote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # a line that cannot wrap makes the whole list wider than the screen
	_list.add_child(footnote)


func _card(slot: String, item: Dictionary) -> Control:
	var id := str(item["id"])
	var owned := Progress.owns(Save.data, id)
	var equipped := str(Save.data["equipped"][slot]) == id
	var cost := int(item["cost"])
	var stamps := int(Save.data["stamps"])

	var card := UI.card(12.0, Pal.SURFACE if not equipped else Pal.SURFACE_ALT, false)
	card.name = "Card_" + id
	if equipped:
		var sb := card.get_theme_stylebox("panel") as StyleBoxFlat
		sb.border_color = Pal.CYAN
		sb.set_border_width_all(2)
	var row := UI.hbox(12)
	card.add_child(row)

	var preview := Control.new()
	preview.custom_minimum_size = Vector2(72, 72)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.draw.connect(func() -> void: _draw_preview(preview, slot, item, owned))
	row.add_child(preview)

	var info := UI.vbox(2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_label := UI.label(str(item["name"]), 18, Pal.SNOW, true, HORIZONTAL_ALIGNMENT_LEFT)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(name_label)
	var status := "Equipped" if equipped else ("Owned" if owned else ("%d stamps" % cost if stamps >= cost else "Need %d more stamp%s" % [cost - stamps, "" if cost - stamps == 1 else "s"]))
	var status_label := UI.label(status, 14, Pal.CYAN if equipped else (Pal.TEXT_DIM if owned or stamps < cost else Pal.AMBER), true, HORIZONTAL_ALIGNMENT_LEFT)
	status_label.name = "Status"
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(status_label)
	row.add_child(info)

	var action: KitButton
	if equipped:
		action = UI.icon_button("check", 52.0, "secondary")
		action.disabled = true
	elif owned:
		action = UI.button("Equip", "secondary")
		action.pressed.connect(func() -> void: _equip(id))
	elif stamps >= cost:
		action = UI.button("Buy %d" % cost, "accent")
		action.pressed.connect(func() -> void: _buy(item))
	else:
		action = UI.icon_button("lock", 52.0, "ghost")
		action.sound = "miss"
		action.pressed.connect(func() -> void: App.toast("Deliver %d more parcel%s to unlock %s" % [cost - stamps, "" if cost - stamps == 1 else "s", str(item["name"])]))
	action.name = "Action_" + id
	action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(action)
	return card


func _equip(id: String) -> void:
	if Progress.equip(Save.data, id):
		Save.commit()
		Audio.play("equip")
		if Progress.slot_of(id) == "hood":
			_backdrop.hood = Progress.find_item(id)
			_backdrop.queue_redraw()
		_rebuild()


func _buy(item: Dictionary) -> void:
	var id := str(item["id"])
	var sure: bool = await App.confirm("Unlock %s?" % str(item["name"]), "This costs %d of your %d stamps." % [int(item["cost"]), int(Save.data["stamps"])], "Unlock", "Not now")
	if not sure:
		return
	if Progress.purchase(Save.data, id) != "ok":  # e.g. a double tap: the first purchase already went through
		_rebuild()
		return
	Progress.equip(Save.data, id)
	Save.flush()
	Audio.play("buy")
	App.haptic(30)
	_burst.confetti(Vector2(App.viewport_size().x * 0.5, App.viewport_size().y * 0.4), [Pal.AMBER, Pal.CYAN, Pal.SNOW], 44)
	App.toast("%s unlocked and equipped" % str(item["name"]))
	if Progress.slot_of(id) == "hood":
		_backdrop.hood = item
		_backdrop.queue_redraw()
	_rebuild()


func _draw_preview(c: Control, slot: String, item: Dictionary, owned: bool) -> void:
	var r := Rect2(Vector2.ZERO, c.size)
	Draw.rounded_rect(c, r, Draw.alpha(Pal.NAVY, 0.75), 14.0)
	match slot:
		"outfit":
			CourierArt.draw(c, r.get_center() + Vector2(2, 8), item, "air", 0.4, Vector2(300, -40), Vector2.UP, 0, 1.7)
		"grapple":
			var a := Vector2(14, 58)
			var b := Vector2(56, 16)
			c.draw_line(a, b, CourierArt.OUTLINE, 7.0, true)
			if str(item.get("style", "solid")) == "comet":
				Draw.dashed_line(c, a, b, Pal.CYAN, 4.5, 8.0, 5.0)
				Draw.star(c, b, 11.0, Pal.SNOW, 5.0, 4)
			else:
				c.draw_line(a, b, Pal.SNOW, 4.0, true)
				c.draw_circle(b, 8.0, CourierArt.OUTLINE)
				c.draw_circle(b, 5.5, Pal.CYAN)
		"hood":
			var sky: Array = []
			for col in item.get("sky", []):
				sky.append(Pal.hex(col))
			var inner := r.grow(-6.0)
			Draw.v_gradient(c, inner, sky)
			var tower := Pal.hex(item.get("tower", "1B2B50"))
			var win := Pal.hex(item.get("window", "FFB45E"))
			for k in 3:
				var bx := inner.position.x + 4.0 + k * 20.0
				var heights: Array[float] = [30.0, 44.0, 24.0]
				var bh: float = heights[k]
				c.draw_rect(Rect2(bx, inner.end.y - bh, 16.0, bh), tower)
				c.draw_rect(Rect2(bx + 4.0, inner.end.y - bh + 6.0, 4.0, 5.0), win)
				c.draw_rect(Rect2(bx + 9.0, inner.end.y - bh + 16.0, 4.0, 5.0), win)
	if not owned:
		c.draw_circle(Vector2(r.end.x - 13, r.position.y + 13), 11.0, Pal.NAVY)
		c.draw_set_transform(Vector2(r.end.x - 21.5, r.position.y + 4.5), 0.0, Vector2(0.7, 0.7))
		KitIcon.paint(c, "lock", Pal.TEXT_DIM)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func on_back() -> bool:
	App.go("home")
	return true
