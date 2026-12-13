extends SceneTree
## Headless smoke test: boots the main scene, starts the race from the menu,
## waits out the countdown, then simulates driving input and checkpoint/finish
## logic. Run:
##   godot47 --headless --path . --script res://tests/smoke.gd

var main: Node2D
var frame := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	physics_frame.connect(_on_physics_frame)


func _on_physics_frame() -> void:
	frame += 1
	if frame == 1:
		_check("player spawned", main.player != null)
		_check("track cells built", main.loop_cells.size() > 40)
		_check("checkpoints placed", main.checkpoint_positions.size() == main.N_CHECKPOINTS)
		_check("menu shown at boot", main.menu_layer.visible)
		_check("haybales line the turns (%d)" % main.hay_turn_count, main.hay_turn_count >= 10)
		_check("input locked in menu", not main.player.input_enabled)
		main._start_race()
		_check("menu hidden after start", not main.menu_layer.visible)
		_check("countdown gates the race", not main.racing)
		_start = main.player.global_position
	elif frame == 260:  # 3.999 s countdown is over, race is live
		_check("race live after countdown", main.racing and main.player.input_enabled)
		Input.action_press("accelerate")
	elif frame == 740:  # ~8 s of full throttle
		Input.action_release("accelerate")
		var travelled: float = main.player.global_position.distance_to(_start)
		_check("car drives (%.0f px in 8 s)" % travelled, travelled > 128.0)
		_check("engine idles at min pitch", main.player.engine_audio.pitch_scale >= 0.7)
		# open stretch of road for a clean rev-up measurement
		main.player.global_position = main.checkpoint_positions[1]
		Input.action_press("accelerate")
	elif frame == 750:
		_check("engine revs with throttle", main.player.engine_audio.pitch_scale > 0.75)
		Input.action_release("accelerate")
		var drove_through: int = main.next_checkpoint
		_check("checkpoints captured while driving (nc=%d)" % drove_through, drove_through >= 2)
		# out-of-order checkpoint must be rejected
		main.next_checkpoint = 1
		main.player.global_position = main.checkpoint_positions[3]
	elif frame == 760:
		_check("out-of-order checkpoint rejected", main.next_checkpoint == 1)
		# correct sequential capture
		main.player.global_position = main.checkpoint_positions[1]
	elif frame == 770:
		_check("checkpoint 1 captured", main.next_checkpoint == 2)
		# skip to final checkpoint, then place car on the finish cell
		main.next_checkpoint = main.N_CHECKPOINTS
		main.player.global_position = Vector2(main.loop_cells[0]) * 32.0 + Vector2(16, 16)
	elif frame == 780:
		_check("finish -> new lap, timer reset", main.next_checkpoint == 1 and main.lap_time < 1.0)
		_check("best time saved", main.best_time > 0.0)
		_check("HUD updates", "LAP" in main.lap_label.text)
		main._toggle_pause()
		_check("pause engages", paused)
		main._toggle_pause()
		_check("pause releases", not paused)
		print("SMOKE: ALL PASS" if _failed == 0 else "SMOKE: %d FAILURES" % _failed)
		quit(1 if _failed > 0 else 0)


var _start: Vector2
var _failed := 0


func _check(name: String, ok: bool) -> void:
	if not ok:
		_failed += 1
	print("%s %s" % ["PASS" if ok else "FAIL", name])
