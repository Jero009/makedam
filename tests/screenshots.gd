extends SceneTree
## Captures UI screenshots for visual checks (needs a display or Xvfb):
##   xvfb-run -a godot47 --path . --script res://tests/screenshots.gd
## Writes menu.png, countdown.png, race.png, pause.png to the directory in
## OS env MAKEDAM_SHOTS (default /tmp). Time-based, so frame rate does not
## matter (Xvfb runs without vsync).

var main: Node2D
var step := 0
var t0 := 0.0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	process_frame.connect(_on_frame)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _on_frame() -> void:
	var t := _now()
	match step:
		0:
			if t > 1.2:  # first frames may still be blank under Xvfb
				_shot("menu.png")
				main._start_race()
				step = 1
		1:
			if t > 1.8:  # mid-countdown (3.999 s)
				_shot("countdown.png")
				step = 2
		2:
			if main.racing:  # countdown over, race live
				t0 = t
				Input.action_press("accelerate")
				Input.action_press("steer_right")
				step = 3
		3:
			if t - t0 > 0.4:  # straighten out again
				Input.action_release("steer_right")
				step = 4
		4:
			if t - t0 > 2.0:  # ~2 s of driving on the start straight
				Input.action_release("accelerate")
				_shot("race.png")
				main._toggle_pause()
				step = 5
		5:
			_shot("pause.png")
			main._toggle_pause()
			quit()


func _shot(name: String) -> void:
	var dir := OS.get_environment("MAKEDAM_SHOTS")
	if dir.is_empty():
		dir = "/tmp"
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var path := dir.path_join(name)
	var err := img.save_png(path)
	print("shot %s -> %s (%s)" % [name, path, error_string(err)])
