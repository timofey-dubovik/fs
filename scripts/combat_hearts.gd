extends Control

const HEART := [Vector2(0, 10), Vector2(-9, 2), Vector2(-11, -3), Vector2(-9, -8), Vector2(-5, -10), Vector2(0, -7), Vector2(5, -10), Vector2(9, -8), Vector2(11, -3), Vector2(9, 2)]

var total := 3
var tint := Color("ff8b98")
var remaining := 3:
	set(value):
		remaining = value
		tooltip_text = "%d of %d hearts" % [remaining, total]
		queue_redraw()

func _ready() -> void:
	custom_minimum_size = Vector2(total * 29 - 5, 24)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _draw() -> void:
	for i in range(total):
		var center := Vector2(12 + i * 29, size.y * 0.5)
		var points := PackedVector2Array()
		for point in HEART:
			points.append(center + point)
		draw_colored_polygon(points, tint if i < remaining else Color("263546"))
		if i >= remaining:
			points.append(points[0])
			draw_polyline(points, Color("5a697b"), 1.4, true)
