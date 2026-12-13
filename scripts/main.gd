extends Node2D
## Builds the whole race from data: a loop of track cells (tiles are picked
## automatically from neighbours), decor obstacles, checkpoints, HUD, audio.

const TILE := 32
const SAVE_PATH := "user://best_time.cfg"

# Track loop corners (tile coords, inclusive segments, closed loop).
# Layout: long start straight, tight chicane notch on the right side, long
# bottom straight, technical S-section and a hairpin on the left side.
const LOOP_CORNERS: Array[Vector2i] = [
	Vector2i(6, 2), Vector2i(22, 2),
	Vector2i(22, 4), Vector2i(19, 4), Vector2i(19, 7),
	Vector2i(22, 7), Vector2i(22, 12), Vector2i(13, 12),
	Vector2i(13, 9), Vector2i(10, 9), Vector2i(10, 14),
	Vector2i(4, 14), Vector2i(4, 9),
	Vector2i(6, 9), Vector2i(6, 7), Vector2i(4, 7),
	Vector2i(4, 2), Vector2i(6, 2),
]
const N_CHECKPOINTS := 6
# Decor: kind -> cells. Trees/bushes/rocks/hay are solid obstacles; tufts
# are pure decoration (no collision).
const DECOR := {
	"tree": [Vector2i(2, 1), Vector2i(7, 1), Vector2i(13, 1), Vector2i(18, 1),
			 Vector2i(24, 2), Vector2i(24, 6), Vector2i(24, 10), Vector2i(24, 16),
			 Vector2i(2, 6), Vector2i(1, 12), Vector2i(2, 17), Vector2i(9, 18),
			 Vector2i(15, 18), Vector2i(21, 17), Vector2i(12, 15), Vector2i(7, 10),
			 Vector2i(16, 6), Vector2i(17, 10), Vector2i(8, 3), Vector2i(15, 15)],
	"bush": [Vector2i(7, 3), Vector2i(12, 3), Vector2i(17, 3), Vector2i(7, 7),
			 Vector2i(17, 7), Vector2i(3, 4), Vector2i(3, 10), Vector2i(23, 2)],
	"tuft": [Vector2i(9, 3), Vector2i(2, 2), Vector2i(15, 8), Vector2i(11, 7),
			 Vector2i(16, 10), Vector2i(6, 12), Vector2i(9, 12), Vector2i(15, 13),
			 Vector2i(6, 15), Vector2i(12, 17), Vector2i(19, 18), Vector2i(3, 3)],
	"rock": [Vector2i(11, 5), Vector2i(16, 13), Vector2i(6, 17), Vector2i(1, 8)],
	"hay": [Vector2i(15, 10), Vector2i(2, 7), Vector2i(16, 16)],
	"hay2": [Vector2i(19, 15), Vector2i(5, 4)],
}
# Sand cells (off-track, slows the car): an infield patch and a runoff trap
# outside the bottom-right corner.
const SAND_CELLS := [Vector2i(14, 4), Vector2i(15, 4), Vector2i(13, 5), Vector2i(14, 5),
					 Vector2i(15, 5), Vector2i(14, 6),
					 Vector2i(22, 13), Vector2i(23, 13), Vector2i(22, 14), Vector2i(23, 14)]
# Wedge cells beyond the automatic corner fills: pockets where the swept
# makadam must reach the far band (notch east side, hairpin west, S south).
const WIDE_CELLS := [Vector2i(22, 5), Vector2i(22, 6), Vector2i(4, 8), Vector2i(11, 11)]
# Haybale arc per corner type: three bales swept around the bend's outer
# rim, from the inner corner point (tile-local px) between angles a0/a1
# (degrees; screen coords, 0 = east, 90 = south).
const HAY_ARC := {
	"road-corner-es": {"inner": Vector2(26, 26), "a0": -90.0, "a1": -180.0},
	"road-corner-ws": {"inner": Vector2(6, 26), "a0": -90.0, "a1": 0.0},
	"road-corner-wn": {"inner": Vector2(6, 6), "a0": 90.0, "a1": 0.0},
	"road-corner-en": {"inner": Vector2(26, 6), "a0": 90.0, "a1": 180.0},
}
# Inner-wedge direction per corner type: the apex tile that widens the bend.
const CORNER_INNER := {
	"road-corner-es": Vector2i(1, 1),
	"road-corner-ws": Vector2i(-1, 1),
	"road-corner-wn": Vector2i(-1, -1),
	"road-corner-en": Vector2i(1, -1),
}

var loop_cells: Array[Vector2i] = []
var road_set := {}
var tilemap: TileMapLayer
var player: CharacterBody2D
var sfx: AudioStreamPlayer
var lap_label: Label
var hud_best_label: Label
var speed_label: Label
var countdown_label: Label
var toast_label: Label
var menu_best_label: Label
var hud_layer: CanvasLayer
var menu_layer: CanvasLayer
var pause_layer: CanvasLayer
var pause_resume_btn: Button

var lap_time := 0.0
var best_time := 0.0
var next_checkpoint := 0
var checkpoint_positions: Array[Vector2] = []
var checkpoint_flags: Array[Sprite2D] = []
var racing := false          # true once the start countdown finished
var countdown := 0.0         # >0 counts down to the start; shows GO! until -0.8
var toast_time := 0.0
var hay_turn_count := 0
var fill_claims := {}        # wedge cells claimed by corner widening


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keep handling Esc while paused
	# beyond the forest ring the clear colour is canopy, so no grey void
	# can show even if the view ever escapes the map
	RenderingServer.set_default_clear_color(Color(0.157, 0.227, 0.102))
	_setup_input()
	_build_loop()
	_build_tileset_and_map()
	_spawn_decor()
	_place_turn_hay()
	_place_checkpoints()
	_spawn_player()
	_build_ui()
	_load_best()
	next_checkpoint = 1  # race starts with checkpoint 1 armed
	sfx = AudioStreamPlayer.new()
	add_child(sfx)
	_show_menu()


func _process(delta: float) -> void:
	if Input.is_action_just_pressed("pause") and not menu_layer.visible:
		_toggle_pause()
	if get_tree().paused:
		return
	if racing:
		lap_time += delta
	if toast_time > 0.0:
		toast_time -= delta
		toast_label.visible = toast_time > 0.0
	_update_hud()
	if Input.is_action_just_pressed("restart") and racing and countdown <= 0.0:
		_restart()
	player.surface = _surface_at(player.global_position)


# ---------------------------------------------------------------- track build

func _build_loop() -> void:
	for i in range(LOOP_CORNERS.size() - 1):
		var a := LOOP_CORNERS[i]
		var b := LOOP_CORNERS[i + 1]
		var step := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
		var c := a
		while c != b:
			if not c in loop_cells:
				loop_cells.append(c)
			c += step
	if loop_cells.back() != loop_cells[0]:
		loop_cells.append(loop_cells[0])


func _tile_name_for(cell: Vector2i) -> String:
	var n := Vector2i(cell.x, cell.y - 1) in loop_cells
	var s := Vector2i(cell.x, cell.y + 1) in loop_cells
	var e := Vector2i(cell.x + 1, cell.y) in loop_cells
	var w := Vector2i(cell.x - 1, cell.y) in loop_cells
	if n and s: return "road-straight"
	if e and w: return "road-straight-h"
	if w and s: return "road-corner-ws"
	if e and s: return "road-corner-es"
	if w and n: return "road-corner-wn"
	if e and n: return "road-corner-en"
	return "road-straight"


func _build_tileset_and_map() -> void:
	tilemap = TileMapLayer.new()
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	var source_ids := {}
	var paths := {
		"road-straight": "res://assets/road-straight.png",
		"road-straight-h": "res://assets/road-straight-h.png",
		"road-corner-ws": "res://assets/road-corner-ws.png",
		"road-corner-es": "res://assets/road-corner-es.png",
		"road-corner-wn": "res://assets/road-corner-wn.png",
		"road-corner-en": "res://assets/road-corner-en.png",
		"finish": "res://assets/finish-tile.png",
		"start": "res://assets/start-title.png",
		"forest-1": "res://assets/forest-1.png",
		"forest-2": "res://assets/forest-2.png",
		"grass-1": "res://assets/grass-1.png",
		"grass-2": "res://assets/grass-2.png",
		"sand": "res://assets/sand.png",
	}
	for n in range(3):
		for e in range(3):
			for s in range(3):
				for w in range(3):
					var key := "fill-%d%d%d%d" % [n, e, s, w]
					paths[key] = "res://assets/" + key + ".png"
	var idx := 0
	for name in paths:
		var src := TileSetAtlasSource.new()
		src.texture = load(paths[name])
		src.texture_region_size = Vector2i(TILE, TILE)
		src.create_tile(Vector2i.ZERO)
		ts.add_source(src, idx)
		source_ids[name] = idx
		idx += 1
	# start/finish art is drawn for the horizontal top straight directly
	tilemap.tile_set = ts
	add_child(tilemap)

	# grass/sand everywhere under the track (hashed pick avoids visible
	# stripes); the outer two tiles are a solid forest border
	for y in range(20):
		for x in range(26):
			var name := "sand" if Vector2i(x, y) in SAND_CELLS else ("grass-2" if (x * 928371 + y * 123457) % 100 < 14 else "grass-1")
			if x <= 1 or y <= 1 or x >= 24 or y >= 18:
				name = "forest-1" if (x * 7 + y * 13) % 2 == 0 else "forest-2"
			tilemap.set_cell(Vector2i(x, y), source_ids[name], Vector2i.ZERO)
	# track tiles
	for cell in loop_cells:
		var name := _tile_name_for(cell)
		tilemap.set_cell(cell, source_ids[name], Vector2i.ZERO)
		road_set[cell] = true
	# start/finish: FINISH sits under the grid position (crossing it again
	# completes a lap), START marks the line the timed lap begins at
	tilemap.set_cell(loop_cells[0], source_ids["finish"], Vector2i.ZERO)
	tilemap.set_cell(loop_cells[3], source_ids["start"], Vector2i.ZERO)
	# widen every corner into its inner wedge so bends drive big and open.
	# Each wedge gets a fill tile with dithered grass strips on whichever of
	# its sides face grass, so fills fade out gradually like the straights.
	fill_claims.clear()
	for cell in WIDE_CELLS:
		fill_claims[cell] = true
	for cell in loop_cells:
		var name := _tile_name_for(cell)
		if CORNER_INNER.has(name):
			var apex: Vector2i = cell + CORNER_INNER[name]
			if not fill_claims.has(apex):
				fill_claims[apex] = true
	for apex: Vector2i in fill_claims:
		road_set[apex] = true
	for apex: Vector2i in fill_claims:
		var key := "fill-%d%d%d%d" % [
				_fill_side_state(apex + Vector2i(0, -1)),
				_fill_side_state(apex + Vector2i(1, 0)),
				_fill_side_state(apex + Vector2i(0, 1)),
				_fill_side_state(apex + Vector2i(-1, 0))]
		tilemap.set_cell(apex, source_ids[key], Vector2i.ZERO)
	# the forest border bounds the map
	var bounds := StaticBody2D.new()
	for rect: Rect2 in [Rect2(-64, -64, 896, 128), Rect2(-64, 576, 896, 128),
			Rect2(-64, -64, 128, 768), Rect2(768, -64, 128, 768)]:
		var shape := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = rect.size
		shape.shape = box
		shape.position = rect.position + rect.size / 2.0
		bounds.add_child(shape)
	add_child(bounds)


func _fill_side_state(pos: Vector2i) -> int:
	# 0 = another wedge fill (plain makadam, seamless), 1 = road tile
	# (soft fade covering its baked grass edge), 2 = grass/forest (strong)
	if fill_claims.has(pos):
		return 0
	return 1 if road_set.has(pos) else 2


func _spawn_decor() -> void:
	var textures := {"tree": "res://assets/tree-1.png", "tree2": "res://assets/tree-2.png",
					"bush": "res://assets/bush-1.png", "tuft": "res://assets/tuft-1.png",
					"rock": "res://assets/rock.png", "hay": "res://assets/haybale-1.png",
					"hay2": "res://assets/hay-shquere-1.png"}
	var radii := {"tree": 10.0, "bush": 7.0, "tuft": 0.0, "rock": 8.0,
			"hay": 9.0, "hay2": 10.0}
	var i := 0
	for kind in DECOR:
		for cell in DECOR[kind]:
			var spr := Sprite2D.new()
			spr.position = Vector2(cell) * TILE + Vector2(TILE, TILE) / 2.0
			var tex_name: String = ("tree2" if i % 3 == 1 else "tree") if kind == "tree" else kind
			spr.texture = load(textures[tex_name])
			add_child(spr)
			if radii[kind] > 0.0:  # radius 0 = decoration only, no collision
				var body: PhysicsBody2D
				if kind == "hay" or kind == "hay2":
					body = RigidBody2D.new()  # pushable: forgiving, not a wall
					body.mass = 0.25
					body.gravity_scale = 0.0
					body.linear_damp = 5.0
					body.process_mode = Node.PROCESS_MODE_PAUSABLE
				else:
					body = StaticBody2D.new()
				body.position = spr.position
				var shape := CollisionShape2D.new()
				var circle := CircleShape2D.new()
				circle.radius = radii[kind]
				shape.shape = circle
				body.add_child(shape)
				add_child(body)
			i += 1


func _place_turn_hay() -> void:
	# Three haybales swept around the outer rim of every bend; a cell-hash
	# jitter keeps the lines natural instead of grid-rigid (deterministic).
	var tex := load("res://assets/haybale-1.png")
	for cell in loop_cells:
		var name: String = _tile_name_for(cell)
		if not HAY_ARC.has(name):
			continue
		var arc: Dictionary = HAY_ARC[name]
		var inner: Vector2 = arc["inner"]
		var center: Vector2 = Vector2(cell) * TILE + inner
		for k in 3:
			var t := 0.12 + 0.76 * (float(k) / 2.0)
			var ang := deg_to_rad(lerpf(arc["a0"], arc["a1"], t))
			var h := int(abs(cell.x * 73856093 + cell.y * 19349663 + k * 83492791)) % 49
			var jitter := Vector2(float(h % 7) - 3.0, float((h / 7) % 7) - 3.0)
			var body := RigidBody2D.new()  # pushable: forgiving, not a wall
			body.mass = 0.25
			body.gravity_scale = 0.0
			body.linear_damp = 5.0
			body.process_mode = Node.PROCESS_MODE_PAUSABLE
			body.position = center + Vector2.from_angle(ang) * 26.0 + jitter
			var spr := Sprite2D.new()
			spr.texture = tex
			body.add_child(spr)
			var shape := CollisionShape2D.new()
			var circle := CircleShape2D.new()
			circle.radius = 7.0
			shape.shape = circle
			body.add_child(shape)
			add_child(body)
			hay_turn_count += 1


# ------------------------------------------------------------------- racing

func _place_checkpoints() -> void:
	var step := loop_cells.size() / N_CHECKPOINTS
	for i in range(N_CHECKPOINTS):
		var cell := loop_cells[i * step]
		checkpoint_positions.append(Vector2(cell) * TILE + Vector2(TILE, TILE) / 2.0)
		if i == 0:
			continue  # finish is the tile itself, not a flag
		var flag := Sprite2D.new()
		flag.texture = load("res://assets/checkpoint.png")
		flag.position = checkpoint_positions[i] + Vector2(0, -12)
		add_child(flag)
		checkpoint_flags.append(flag)


func _spawn_player() -> void:
	player = CharacterBody2D.new()
	player.set_script(load("res://scripts/player.gd"))
	player.position = checkpoint_positions[0]
	player.rotation = _heading_at(loop_cells[0])
	var spr := Sprite2D.new()
	spr.texture = load("res://assets/audi-red-top-detail.png")
	spr.name = "Sprite"
	player.add_child(spr)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(14, 26)
	shape.shape = rect
	player.add_child(shape)
	var cam := Camera2D.new()
	cam.zoom = Vector2(2, 2)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 8.0
	# never show past the forest border
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = 26 * TILE
	cam.limit_bottom = 20 * TILE
	player.add_child(cam)
	# keep the car off the trees/rocks/hay
	player.collision_layer = 1
	player.collision_mask = 1
	player.process_mode = Node.PROCESS_MODE_PAUSABLE  # freeze the car on pause
	add_child(player)
	cam.make_current()


func _heading_at(cell: Vector2i) -> float:
	# rotation that makes the car's forward (sprite up) point along the track
	var i := loop_cells.find(cell)
	var dir := Vector2(loop_cells[(i + 1) % loop_cells.size()] - cell)
	return dir.angle() + PI / 2.0


func _surface_at(pos: Vector2) -> String:
	var cell := Vector2i((pos / TILE).floor())
	if cell in road_set:
		return "road"
	if cell in SAND_CELLS:
		return "sand"
	return "grass"


func _on_checkpoint_reached(index: int) -> void:
	if index != next_checkpoint:
		return
	next_checkpoint += 1
	sfx.stream = load("res://assets/sfx/checkpoint.wav")
	sfx.play()


func _check_finish() -> void:
	var cell := Vector2i((player.global_position / TILE).floor())
	if next_checkpoint == N_CHECKPOINTS and cell == loop_cells[0]:
		var t := lap_time
		if best_time == 0.0 or t < best_time:
			best_time = t
			_save_best()
			_toast("NEW BEST %s!" % _fmt(t))
		else:
			_toast("LAP %s" % _fmt(t))
		sfx.stream = load("res://assets/sfx/lap_done.wav")
		sfx.play()
		next_checkpoint = 1
		lap_time = 0.0


func _restart() -> void:
	player.reset_to(checkpoint_positions[0])
	player.rotation = _heading_at(loop_cells[0])
	next_checkpoint = 1
	lap_time = 0.0


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if countdown > -0.8:  # ticks to 0, then shows GO! for a moment
		countdown -= delta
		if countdown > 0.0:
			countdown_label.text = str(mini(int(ceil(countdown)), 3))
		else:
			countdown_label.text = "GO!"
			if not racing:
				racing = true
				player.input_enabled = true
		if countdown <= -0.8:
			countdown_label.visible = false
	if not racing:
		return
	# sequential checkpoints by distance (small map, exact enough)
	if next_checkpoint > 0 and next_checkpoint < N_CHECKPOINTS:
		if player.global_position.distance_to(checkpoint_positions[next_checkpoint]) < 40.0:
			_on_checkpoint_reached(next_checkpoint)
	_check_finish()


# ----------------------------------------------------------------------- ui
# Muted forest palette with a hay-amber accent, matching the hand-drawn art.
const UI_PANEL := Color(0.055, 0.075, 0.045, 0.94)       # solid cards
const UI_PANEL_SOFT := Color(0.055, 0.075, 0.045, 0.66)  # translucent HUD cards
const UI_BORDER := Color(0.42, 0.48, 0.30)
const UI_TEXT := Color(0.92, 0.90, 0.80)
const UI_MUTED := Color(0.60, 0.63, 0.50)
const UI_ACCENT := Color(0.91, 0.76, 0.26)               # hay amber
const UI_FONT := "res://assets/fonts/PressStart2P-Regular.ttf"

var ui_theme: Theme


func _build_ui() -> void:
	ui_theme = _build_theme()
	_build_hud_labels()
	_build_menu()
	_build_pause()


func _build_theme() -> Theme:
	var t := Theme.new()
	var font: Font = load(UI_FONT)
	if font:
		t.default_font = font
	t.default_font_size = 8
	t.set_color("font_color", "Label", UI_TEXT)
	t.set_stylebox("normal", "Button", _style(UI_PANEL, UI_BORDER, 4, 6))
	var hover := _style(Color(0.10, 0.14, 0.075, 0.94), UI_BORDER, 4, 6)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", _style(Color(0.03, 0.045, 0.025, 0.94), UI_BORDER, 4, 6))
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = UI_ACCENT
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(4)
	t.set_stylebox("focus", "Button", focus)
	t.set_color("font_color", "Button", UI_TEXT)
	t.set_color("font_hover_color", "Button", UI_ACCENT)
	t.set_color("font_focus_color", "Button", UI_ACCENT)
	t.set_color("font_pressed_color", "Button", UI_MUTED)
	return t


func _style(bg: Color, border: Color, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb


func _build_hud_labels() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 5
	hud_layer.visible = false
	add_child(hud_layer)
	# lap + checkpoint readout, best time on a second muted line
	lap_label = _make_label(8)
	hud_best_label = _make_label(8, UI_MUTED)
	var lap_box := VBoxContainer.new()
	lap_box.add_theme_constant_override("separation", 4)
	lap_box.add_child(lap_label)
	lap_box.add_child(hud_best_label)
	hud_layer.add_child(_hud_card(lap_box, Vector2(8, 6)))
	# speed, mirrored top-right
	speed_label = _make_label(8)
	hud_layer.add_child(_hud_card(speed_label, Vector2(-8, 6), true))
	# countdown floats top-centre (clear of the car), lap toast dead centre
	var top_center := CenterContainer.new()
	top_center.theme = ui_theme
	top_center.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top_center.grow_vertical = Control.GROW_DIRECTION_END
	top_center.position += Vector2(0, 22)
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(top_center)
	countdown_label = _make_label(32, UI_ACCENT)
	countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	countdown_label.add_theme_color_override("font_outline_color", Color(0.05, 0.075, 0.045, 0.9))
	countdown_label.add_theme_constant_override("outline_size", 6)
	countdown_label.visible = false
	top_center.add_child(countdown_label)
	var center := CenterContainer.new()
	center.theme = ui_theme
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(center)
	var stack := VBoxContainer.new()
	center.add_child(stack)
	toast_label = _make_label(16, UI_ACCENT)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	toast_label.add_theme_constant_override("outline_size", 4)
	toast_label.visible = false
	stack.add_child(toast_label)


func _hud_card(content: Control, pos: Vector2, right := false) -> PanelContainer:
	var card := PanelContainer.new()
	card.theme = ui_theme
	card.add_theme_stylebox_override("panel", _style(UI_PANEL_SOFT, UI_BORDER, 4, 6))
	if right:
		card.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		card.position += pos
	else:
		card.position = pos
	card.add_child(content)
	return card


func _build_menu() -> void:
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 10
	add_child(menu_layer)
	_make_dim(menu_layer, 0.86)
	var center := CenterContainer.new()
	center.theme = ui_theme
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _style(UI_PANEL, UI_BORDER, 8, 16))
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(box)
	var title := _make_label(24, UI_ACCENT)
	title.text = "MAKEDAM"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var subtitle := _make_label(8, UI_MUTED)
	subtitle.text = "TOP-DOWN RALLY"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)
	box.add_child(_menu_sprites())
	var start_btn := _menu_button("START", _start_race)
	box.add_child(start_btn)
	if not OS.has_feature("web"):
		box.add_child(_menu_button("QUIT", func() -> void: get_tree().quit()))
	menu_best_label = _make_label(8, UI_MUTED)
	menu_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(menu_best_label)
	for line in ["WASD/ARROWS DRIVE   SPACE HANDBRAKE", "R RESTART   ESC PAUSE"]:
		var hint := _make_label(8, UI_MUTED)
		hint.text = line
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(hint)
	start_btn.grab_focus()  # keyboard: Enter starts the race


func _build_pause() -> void:
	pause_layer = CanvasLayer.new()
	pause_layer.layer = 9
	pause_layer.visible = false
	add_child(pause_layer)
	_make_dim(pause_layer, 0.6)
	var center := CenterContainer.new()
	center.theme = ui_theme
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_layer.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _style(UI_PANEL, UI_BORDER, 8, 16))
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(box)
	var title := _make_label(16, UI_ACCENT)
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	pause_resume_btn = _menu_button("RESUME", _toggle_pause)
	box.add_child(pause_resume_btn)
	box.add_child(_menu_button("RESTART", func() -> void:
		get_tree().paused = false
		pause_layer.visible = false
		_restart()))
	box.add_child(_menu_button("MENU", _show_menu))
	if not OS.has_feature("web"):
		box.add_child(_menu_button("QUIT", func() -> void: get_tree().quit()))


func _menu_sprites() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var specs := ["res://assets/tree-1.png", "res://assets/audi-red-top-detail.png",
			"res://assets/tree-2.png"]
	for path in specs:
		var tr := TextureRect.new()
		tr.texture = load(path)
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.custom_minimum_size = Vector2(32, 32) * 3.0
		row.add_child(tr)
	return row


func _make_label(size: int, color: Color = UI_TEXT) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _menu_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(200, 0)
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(cb)
	return b


func _make_dim(layer: CanvasLayer, alpha: float) -> ColorRect:
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.07, 0.03, alpha)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	return dim


func _start_race() -> void:
	menu_layer.visible = false
	hud_layer.visible = true
	player.reset_to(checkpoint_positions[0])
	player.rotation = _heading_at(loop_cells[0])
	player.input_enabled = false
	racing = false
	next_checkpoint = 1
	lap_time = 0.0
	countdown = 3.999
	countdown_label.visible = true
	countdown_label.text = "3"


func _show_menu() -> void:
	get_tree().paused = false
	pause_layer.visible = false
	hud_layer.visible = false
	menu_layer.visible = true
	racing = false
	countdown = 0.0
	countdown_label.visible = false
	toast_label.visible = false
	toast_time = 0.0
	player.input_enabled = false
	player.reset_to(checkpoint_positions[0])
	player.rotation = _heading_at(loop_cells[0])
	next_checkpoint = 1
	lap_time = 0.0
	menu_best_label.visible = best_time > 0.0
	menu_best_label.text = "BEST LAP  %s" % _fmt(best_time)


func _toggle_pause() -> void:
	var p := not get_tree().paused
	get_tree().paused = p
	pause_layer.visible = p
	if p:
		pause_resume_btn.grab_focus()  # keyboard: Enter resumes


func _toast(text: String) -> void:
	toast_label.text = text
	toast_label.visible = true
	toast_time = 2.5


func _update_hud() -> void:
	lap_label.text = "LAP %s   CP %d/%d" % [_fmt(lap_time), next_checkpoint, N_CHECKPOINTS]
	hud_best_label.text = "BEST %s" % _fmt(best_time) if best_time > 0.0 else ""
	hud_best_label.visible = best_time > 0.0
	speed_label.text = "%d KM/H" % int(player.velocity.length() * 0.6)
	# mark the next checkpoint flag (FR2.2): active bright, others dimmed
	for i in range(checkpoint_flags.size()):
		checkpoint_flags[i].modulate = Color(1, 1, 1) if i + 1 == next_checkpoint else Color(0.45, 0.45, 0.45)


func _fmt(t: float) -> String:
	var m := int(t) / 60
	var s := fmod(t, 60.0)
	return "%d:%05.2f" % [m, s]


func _load_best() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best_time = cfg.get_value("lap", "best", 0.0)


func _save_best() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("lap", "best", best_time)
	cfg.save(SAVE_PATH)


# -------------------------------------------------------------------- input

func _setup_input() -> void:
	var bindings := {
		"accelerate": [KEY_W, KEY_UP],
		"brake": [KEY_S, KEY_DOWN],
		"steer_left": [KEY_A, KEY_LEFT],
		"steer_right": [KEY_D, KEY_RIGHT],
		"handbrake": [KEY_SPACE],
		"restart": [KEY_R],
		"pause": [KEY_ESCAPE, KEY_P],
	}
	for action in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in bindings[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
