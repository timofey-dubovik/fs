extends Control

var terrain := ""
var recoil := Vector2.ZERO:
	set(value):
		recoil = value
		queue_redraw()

func _ready() -> void:
	custom_minimum_size = Vector2(164, 128)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var unit := minf(size.x / 156.0, size.y / 122.0)
	var center := size * Vector2(0.5, 0.51)
	var scale_vector := Vector2.ONE * unit
	draw_set_transform(center, 0.0, scale_vector)
	var frame := Rect2(-78, -62, 156, 122)
	draw_rect(frame, Color("151e2b"))
	draw_rect(frame.grow(-0.5), Color("394858"), false, 1.0)
	draw_line(Vector2(-57, 30), Vector2(57, 30), Color("253240"), 1.0)
	draw_line(Vector2(-63, 42), Vector2(63, 42), Color("374352"), 1.0)
	draw_set_transform(center + recoil, 0.0, scale_vector)
	match terrain:
		"marsh": draw_troll()
		"forest": draw_wolf()
		"cursed ground": draw_goblin()
		"boss": draw_golem()
		_: draw_monster_symbol()

func draw_monster_symbol() -> void:
	var symbol: String = {"meadow":"✿", "swamp":"≈", "ice":"❄", "bridge":"⚔", "quicksand":"≋", "wasteland":"◌", "snow":"❅", "graveyard":"☠"}.get(terrain, "◆")
	draw_circle(Vector2(0, -5), 43, Color("252e42"))
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(symbol, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x
	draw_string(font, Vector2(-width / 2.0, 13), symbol, HORIZONTAL_ALIGNMENT_LEFT, -1, 48, Color("d8d1ef"))

func draw_imp() -> void:
	var violet := Color("ad7bba")
	draw_circle(Vector2(0, -9), 27, Color("734b87"))
	for angle in range(0, 360, 45):
		var direction := Vector2.RIGHT.rotated(deg_to_rad(angle))
		var base := Vector2(0, -9) + direction * 21.0
		draw_colored_polygon(PackedVector2Array([base + direction * 23.0, base + direction.orthogonal() * 9.0, base - direction.orthogonal() * 9.0]), violet)
	draw_circle(Vector2(0, 8), 19, violet)
	draw_line(Vector2(-10, 19), Vector2(-21, 36), Color("ad7bba"), 8.0)
	draw_line(Vector2(10, 19), Vector2(21, 36), Color("ad7bba"), 8.0)
	draw_eyes(2, 7, Color("fff0ab"))

func draw_toad() -> void:
	var green := Color("658b61")
	draw_circle(Vector2(-27, 18), 23, Color("4c6b4b"))
	draw_circle(Vector2(27, 18), 23, Color("4c6b4b"))
	draw_rect(Rect2(-28, -8, 56, 39), green)
	for side in [-1, 1]:
		draw_circle(Vector2(side * 20, -13), 15, green)
		draw_circle(Vector2(side * 20, -15), 6, Color("e6cb75"))
		draw_line(Vector2(side * 16, -15), Vector2(side * 24, -15), Color("253527"), 2.0)
	draw_line(Vector2(-25, 14), Vector2(25, 14), Color("294339"), 3.0)
	draw_line(Vector2(-21, 28), Vector2(21, 28), Color("90aa75"), 4.0)

func draw_wolf() -> void:
	var fur := Color("849d8e")
	draw_colored_polygon(PackedVector2Array([Vector2(-39, 34), Vector2(-28, -14), Vector2(-23, -44), Vector2(-6, -23), Vector2(13, -22), Vector2(30, -42), Vector2(32, -5), Vector2(40, 9), Vector2(16, 39), Vector2(-13, 42)]), fur)
	draw_colored_polygon(PackedVector2Array([Vector2(-24, 3), Vector2(24, 3), Vector2(14, 30), Vector2(0, 37), Vector2(-14, 30)]), Color("b6c6b5"))
	draw_colored_polygon(PackedVector2Array([Vector2(-10, 13), Vector2(10, 13), Vector2(0, 23)]), Color("202b30"))
	draw_eyes(-4, 14, Color("ffd881"))

func draw_troll() -> void:
	var moss := Color("829455")
	draw_rect(Rect2(-52, 8, 104, 33), Color("4d644f"))
	draw_rect(Rect2(-28, -30, 56, 61), moss)
	draw_rect(Rect2(-37, -12, 13, 25), moss)
	draw_rect(Rect2(24, -12, 13, 25), moss)
	draw_line(Vector2(-20, 15), Vector2(20, 15), Color("313d2e"), 5.0)
	for side in [-1, 1]:
		draw_colored_polygon(PackedVector2Array([Vector2(side * 15, 18), Vector2(side * 21, 18), Vector2(side * 19, 2)]), Color("f4db9b"))
	draw_eyes(-12, 12, Color("f7ae60"))

func draw_mite() -> void:
	var ice := Color("a2dce5")
	for side in [-1, 1]:
		for y in [-12, 0, 12]:
			draw_polyline(PackedVector2Array([Vector2(side * 13, y), Vector2(side * 30, y - 12), Vector2(side * 52, y + 8)]), ice, 4.0, true)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -43), Vector2(27, -15), Vector2(22, 18), Vector2(0, 33), Vector2(-22, 18), Vector2(-27, -15)]), Color("538fae"))
	draw_colored_polygon(PackedVector2Array([Vector2(0, -43), Vector2(10, -8), Vector2(0, 26), Vector2(-12, -8)]), ice)
	draw_eyes(11, 9, Color("e8f9ff"))

func draw_goblin() -> void:
	var leaf := Color("9aaa58")
	draw_colored_polygon(PackedVector2Array([Vector2(-55, -27), Vector2(-20, -9), Vector2(20, -9), Vector2(55, -27), Vector2(29, 19), Vector2(0, 33), Vector2(-29, 19)]), leaf)
	draw_rect(Rect2(-21, -26, 42, 45), leaf)
	draw_colored_polygon(PackedVector2Array([Vector2(-28, -24), Vector2(-11, -40), Vector2(22, -33), Vector2(29, -19)]), Color("ad7b56"))
	draw_line(Vector2(-11, 19), Vector2(15, 16), Color("3d502d"), 3.0)
	draw_eyes(0, 10, Color("fff1a1"))

func draw_lurker() -> void:
	var sand := Color("c58957")
	for y in [33, 18, 3, -12]:
		var offset := float(33 - y) * 0.23
		draw_rect(Rect2(-25 + offset, y - 8, 50 - offset, 16), sand.darkened(offset * 0.018))
	draw_circle(Vector2(8, -18), 25, sand)
	draw_colored_polygon(PackedVector2Array([Vector2(-9, -5), Vector2(25, -5), Vector2(8, 11)]), Color("503343"))
	for x in [-3, 7, 17]:
		draw_colored_polygon(PackedVector2Array([Vector2(x, -6), Vector2(x + 7, -6), Vector2(x + 3, 1)]), Color("ffe1a6"))
	draw_eyes(-16, 8, Color("ffdc82"), 8)

func draw_golem() -> void:
	var ash := Color("81878d")
	draw_rect(Rect2(-35, 2, 70, 35), Color("5a626b"))
	draw_rect(Rect2(-53, 12, 25, 28), ash.darkened(0.14))
	draw_rect(Rect2(28, 12, 25, 28), ash.darkened(0.14))
	draw_colored_polygon(PackedVector2Array([Vector2(-29, -24), Vector2(-17, -39), Vector2(21, -35), Vector2(31, -19), Vector2(24, 13), Vector2(-25, 15)]), ash)
	draw_polyline(PackedVector2Array([Vector2(17, -35), Vector2(7, -21), Vector2(13, -9), Vector2(3, 7)]), Color("424952"), 3.0, true)
	draw_line(Vector2(-13, 25), Vector2(15, 25), Color("343d49"), 3.0)
	draw_eyes(-12, 12, Color("ff9f6f"))

func draw_eyes(y: float, spacing: float, tint: Color, x: float = 0.0) -> void:
	for side in [-1, 1]:
		var center := Vector2(x + side * spacing, y)
		draw_rect(Rect2(center - Vector2(6, 4), Vector2(12, 8)), Color("26323b"))
		draw_rect(Rect2(center - Vector2(4, 2), Vector2(8, 4)), tint)
