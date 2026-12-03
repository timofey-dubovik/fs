extends Control

var value := 1

func _ready() -> void:
	custom_minimum_size = Vector2(30, 30)

func _draw() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("ffe2a0")
	style.set_corner_radius_all(5)
	draw_style_box(style, Rect2(0, 0, 28, 28))
	var dots := {
		1: [Vector2(14, 14)],
		2: [Vector2(8, 8), Vector2(20, 20)],
		3: [Vector2(8, 8), Vector2(14, 14), Vector2(20, 20)],
		4: [Vector2(8, 8), Vector2(20, 8), Vector2(8, 20), Vector2(20, 20)],
		5: [Vector2(8, 8), Vector2(20, 8), Vector2(14, 14), Vector2(8, 20), Vector2(20, 20)],
		6: [Vector2(8, 7), Vector2(20, 7), Vector2(8, 14), Vector2(20, 14), Vector2(8, 21), Vector2(20, 21)]
	}
	for dot in dots.get(value, []): draw_circle(dot, 2.3, Color("273447"))
