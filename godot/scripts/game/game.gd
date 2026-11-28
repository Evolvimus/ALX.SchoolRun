class_name Game
extends Node2D
## Ein Level: baut Gelände und Objekte aus der Kachelkarte, steuert Spielfigur, Gegner, Anzeige und Levelende.
##
## Regeln: Man hat je nach Schwierigkeitsstufe 5, 3 oder 1 Leben (grüne Blätter). Ein Setzling füllt sie wieder auf.
## Sind alle weg oder stürzt man ab, ist das ein FEHLVERSUCH: Es geht sofort am letzten Setzling weiter,
## der Zähler läuft mit. Ein „Game Over“ gibt es nicht.

const T := 45.0
const BAR := 72.0
const FULL := "#KRL"
const TILE_TEX := { "K": "box", "R": "shelf", "L": "lab", "H": "ladder", "^": "spikes" }
const DIFFICULTY := {
	"entspannt": { "label": "Entspannt", "lives": 5, "invuln": 2200.0, "door": 7000.0, "reward": 1.0 },
	"normal": { "label": "Normal", "lives": 3, "invuln": 1500.0, "door": 5000.0, "reward": 1.0 },
	"abi": { "label": "Abiprüfung", "lives": 1, "invuln": 1200.0, "door": 4000.0, "reward": 1.5 },
}
const MEDALS := [["leaves", "Alle Blätter"], ["clean", "Ohne Treffer"], ["time", "Zielzeit"]]

var params := {}
## Spielzeit in Millisekunden (läuft nicht während des kurzen Einfrierens bei Treffern)
var now := 0.0
var player: Player
var fx: Fx
var enemies: Array = []
var spikes: Array[Rect2] = []
var mats: Array[Rect2] = []
## Rollwagen und Aufzüge: { body, origin, axis, dist, move, rest }
var movers: Array[Dictionary] = []
var collected := 0
var checkpoint_index := -1
var attempts := 0
## Kampfarenen: { left, right (Gitter-Dicts), rect, floor, spawners (Array[Vector2]), boss, state, wave, spawned }
var arenas: Array[Dictionary] = []
var boss: Enemies.Boss

var level: Dictionary
var level_index := 0
var grid: PackedStringArray
var width := 0.0
var height := 0.0
var _diff: Dictionary
var _max_lives := 3
var _hits := 0
var _leaves: Array[Dictionary] = []
var _hefte: Array[Dictionary] = []
var _hefte_new := 0
var _checkpoints: Array[Dictionary] = []
var _doors: Array[Dictionary] = []
var _plates: Array[Dictionary] = []
var _crumbles: Array[Dictionary] = []
var _crates: Array[StaticBody2D] = []
var _solids: StaticBody2D
var _spawn := Vector2.ZERO
var _safe_pos := Vector2.ZERO
var _goal := Vector2.ZERO
var _tree_gold: Sprite2D
var _total := 0
var _bonus := 0
var _combo := 0
var _last_leaf_at := -9999.0
var _done := false
var _bot: Bot
var _tutorial: Tutorial
var _freeze := 0
var _shake_until := 0.0
var _shake_amount := 0.0
var _lead := 90.0
var _follow := true
var _toasts: Array[String] = []
var _toast_busy := false
var _panel_x := 480.0
var _up_latched := false
var _floor_line := 405.0

var _cam: Camera2D
var _bg: Sprite2D
var _hud: Control
var _overlay: CanvasLayer
var _flash: ColorRect
var _hud_lives: Array[TextureRect] = []
var _hud_leaves: Label
var _hud_hefte: Label
var _hud_time: Label
var _hud_attempts: Label
var _boss_bar: Control
var _boss_fill: Panel
var _touch: TouchControls
## Tagesaufgabe: Zusatzregel (siehe Daily.MODIFIERS), sonst leer
var _daily := {}
var _ghost: Ghost
## Geschosse der Fach-Fähigkeiten (Schallwelle, Zirkel)
var _shots: Array[Dictionary] = []
var _last_swing := 0
var _compass: TextureRect
var _compass_label: Label
var _rec: Array = []
var _rec_next := 0.0
var _pause: PauseMenu
var _vw := 960.0


# ====================================================================== Aufbau

func _ready() -> void:
	_vw = UI.vw()
	level_index = clampi(int(params.get("level", 0)), 0, Levels.list.size() - 1)
	level = Levels.list[level_index]
	grid = level["map"]
	_total = Levels.count_leaves(level)
	width = grid[0].length() * T
	height = grid.size() * T
	_floor_line = height - 3 * T
	_diff = DIFFICULTY.get(Save.data["difficulty"], DIFFICULTY["normal"])
	_max_lives = _diff["lives"]
	if params.get("daily", false):
		_daily = Daily.modifier()
		if _daily["id"] == "one_life":
			_max_lives = 1
		elif _daily["id"] == "fast":
			Engine.time_scale = 1.2
	_bot = Bot.new() if Nav.args.has("bot") else null
	var c := Chars.get_char(Save.data["selected"])

	_build_background()
	fx = Fx.new()
	add_child(fx)
	_build_terrain()
	_build_objects()
	_build_hints(c)

	player = Player.new()
	add_child(player)
	player.setup(self, c, _spawn)
	player.lives = _max_lives
	player.invuln_ms = _diff["invuln"]
	_safe_pos = _spawn

	_cam = Camera2D.new()
	_cam.limit_left = 0
	_cam.limit_top = 0
	_cam.limit_right = int(width)
	_cam.limit_bottom = int(height)
	_cam.position = _cam_target()
	add_child(_cam)
	_cam.make_current()

	_overlay = CanvasLayer.new()
	_overlay.layer = 20
	add_child(_overlay)
	_build_hud(c)
	_build_touch()
	_flash = ColorRect.new()
	_flash.color = Color(1, 0.3, 0.3, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_flash)
	_flash.size = Vector2(_vw, 540)
	if level.has("tutorial"):
		_tutorial = Tutorial.new()
		add_child(_tutorial)
		_tutorial.setup(self, level["tutorial"], _overlay, Nav.touch_enabled(), _weapon_name(c))
	_level_banner(c)
	_build_ghost()
	Music.play(Music.track_for(level))
	if Nav.args.has("pause-test"):
		get_tree().create_timer(1.0).timeout.connect(_open_pause)


func _weapon_name(c: Dictionary) -> String:
	return "LINEAL-HIEB" if c["weapon"] == "ruler" else "HAMMER-SCHLAG"


## Der Hintergrund wiederholt sich waagerecht und alle 9 Kacheln (ein Stockwerk) auch senkrecht.
func _build_background() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -10
	add_child(layer)
	_bg = Sprite2D.new()
	_bg.texture = Art.tex(level["bg"])
	_bg.centered = false
	_bg.scale = Vector2(3, 3)
	_bg.region_enabled = true
	_bg.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_bg.region_rect = Rect2(0, 0, 320, 180)
	layer.add_child(_bg)
	# unterhalb des untersten Bodens ist es dunkel (Abgrund)
	var dark := ColorRect.new()
	dark.color = Color("#0b0b0d")
	dark.z_index = -5
	add_child(dark)
	dark.position = Vector2(-1000, _floor_line)
	dark.size = Vector2(width + 2000, 1200)


func _thin_shape(parent: Node, center: Vector2, w: float) -> CollisionShape2D:
	var shape := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = Vector2(w, 18)
	shape.shape = r
	shape.position = center
	shape.one_way_collision = true
	parent.add_child(shape)
	return shape


## Zusammenhängende Kacheln einer Zeile werden zu einem Kollisionskörper – das verhindert Hängenbleiben an Kanten.
## Bretter (=) und das obere Ende einer Sprossenwand sind von unten durchspringbar.
func _build_terrain() -> void:
	_solids = StaticBody2D.new()
	_solids.collision_layer = 1
	add_child(_solids)
	for ry in grid.size():
		var row := grid[ry]
		var run := -1
		var thin := -1
		for rx in row.length() + 1:
			var ch := row[rx] if rx < row.length() else " "
			var full := FULL.contains(ch)
			if full and run < 0:
				run = rx
			if not full and run >= 0:
				var shape := CollisionShape2D.new()
				var r := RectangleShape2D.new()
				r.size = Vector2((rx - run) * T, T)
				shape.shape = r
				shape.position = Vector2(run * T + r.size.x / 2, ry * T + T / 2)
				_solids.add_child(shape)
				run = -1
			var is_thin := ch == "=" or (ch == "H" and (ry == 0 or grid[ry - 1][rx] != "H"))
			if is_thin and thin < 0:
				thin = rx
			if not is_thin and thin >= 0:
				var w := (rx - thin) * T
				_thin_shape(_solids, Vector2(thin * T + w / 2, ry * T + 9), w)
				thin = -1
	var view := Node2D.new()
	view.z_index = 5
	view.draw.connect(func():
		for ry in grid.size():
			var row := grid[ry]
			for rx in row.length():
				var ch := row[rx]
				var key := ""
				if ch == "#":
					key = "under" if ry > 0 and grid[ry - 1][rx] == "#" else "ground"
				elif TILE_TEX.has(ch):
					key = TILE_TEX[ch]
				elif ch == "=":
					view.draw_texture_rect(Art.tex("platform"), Rect2(rx * T, ry * T, T, 18), false)
				if key != "":
					view.draw_texture_rect(Art.tex(key), Rect2(rx * T, ry * T, T, T), false))
	add_child(view)


func _static_box(pos: Vector2, size: Vector2, group: String) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.position = pos
	var shape := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = size
	shape.shape = r
	body.add_child(shape)
	if group != "":
		body.add_to_group(group)
	add_child(body)
	return body


func _build_objects() -> void:
	var gates: Array = []
	var spawners: Array = []
	var holes: Array = []
	var burners := 0
	var owned: Array = Save.data["hefte"].get(level["id"], [])
	for ry in grid.size():
		var row := grid[ry]
		for rx in row.length():
			var ch := row[rx]
			var x := rx * T + T / 2
			var y := ry * T + T / 2
			var floor_y := (ry + 1) * T
			match ch:
				"M":
					Enemies.make_standing(self, "mat", Vector2(x, floor_y), 3.0, 5)
					mats.append(Rect2(x - T / 2, floor_y - 15, T, 15))
				"B":
					var crate := _static_box(Vector2(x, y), Vector2(T, T), "crate")
					Enemies.make_sprite(crate, "crate", Vector2.ZERO, 3.0, 5)
					_crates.append(crate)
				"^":
					spikes.append(Rect2(x - 20, floor_y - 14, 40, 14))
				"c":
					add_leaf(Enemies.make_sprite(self, "leaf", Vector2(x, y), 2.0, 6), Vector2(x, y), 1)
				"h":
					var index := _hefte.size()
					var node := Enemies.make_sprite(self, "heft", Vector2(x, y), 3.0, 6)
					var had := index in owned
					if had:
						node.modulate.a = 0.35
					var tw := node.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
					tw.tween_property(node, "position:y", y - 6, 0.8)
					tw.tween_property(node, "position:y", y, 0.8)
					_hefte.append({ "node": node, "pos": Vector2(x, y), "index": index, "taken": false, "had": had })
				"S":
					_checkpoints.append({ "x": x, "floor": floor_y, "active": false,
						"img": Enemies.make_standing(self, "seed-0", Vector2(x, floor_y), 3.0, 6) })
				"F":
					_goal = Vector2(x, floor_y)
					Enemies.make_standing(self, "tree-bare", _goal, 3.0, 4)
					_tree_gold = Enemies.make_standing(self, "tree-gold", _goal, 3.0, 4)
					_tree_gold.modulate.a = 0
				"P":
					_spawn = Vector2(x, floor_y - 42)
				"D":
					var body := _static_box(Vector2(x, floor_y - 90), Vector2(T, 180), "")
					_doors.append({ "body": body, "shape": body.get_child(0), "x": x, "floor": floor_y, "open": false, "close_at": -1.0,
						"img": Enemies.make_standing(self, "door", Vector2(x, floor_y), 3.0, 5) })
				"_":
					_plates.append({ "rect": Rect2(x - 20, floor_y - 14, 40, 14), "x": x, "pressed": false, "door": -1,
						"img": Enemies.make_standing(self, "plate-0", Vector2(x, floor_y), 3.0, 5) })
				"~":
					var body := StaticBody2D.new()
					body.collision_layer = 1
					add_child(body)
					var shape := _thin_shape(body, Vector2(x, ry * T + 9), T)
					var img := Enemies.make_sprite(self, "crumble", Vector2(x, ry * T + 9), 3.0, 5)
					_crumbles.append({ "shape": shape, "img": img, "base": img.position, "state": "idle", "t": 0.0,
						"rect": Rect2(rx * T, ry * T, T, 18) })
				"-", "|":
					var body := AnimatableBody2D.new()
					body.collision_layer = 1
					body.sync_to_physics = true
					# Der Rollwagen liegt bündig im Boden (in einer Lücke), der Aufzug steht auf dem Boden: aufspringen!
					var origin := Vector2(rx * T + T, ry * T + 9) if ch == "-" else Vector2(rx * T + T, floor_y - 9)
					body.position = origin
					add_child(body)
					_thin_shape(body, Vector2.ZERO, 2 * T)
					Enemies.make_sprite(body, "mover", Vector2.ZERO, 3.0, 5)
					movers.append({ "body": body, "origin": origin,
						"axis": Vector2.RIGHT if ch == "-" else Vector2.UP,
						"dist": 5 * T if ch == "-" else 4 * T, "move": 1800.0, "rest": 900.0 if ch == "-" else 1300.0 })
				"m": enemies.append(Enemies.DustMouse.new(self, Vector2(x, y)))
				"e":
					for i in 3:
						enemies.append(Enemies.PaperPlane.new(self, Vector2(x, y), i))
				"w": holes.append({ "pos": Vector2(x, floor_y), "col": rx })
				"o": enemies.append(Enemies.Ball.new(self, Vector2(x, y), _floor_below(rx, ry)))
				"<": enemies.append(Enemies.Blower.new(self, Vector2(x, floor_y), -1))
				">": enemies.append(Enemies.Blower.new(self, Vector2(x, floor_y), 1))
				"N": enemies.append(Enemies.Magnet.new(self, Vector2(x, y)))
				"f":
					enemies.append(Enemies.Burner.new(self, Vector2(x, floor_y), burners * 1100.0))
					burners += 1
				"C": enemies.append(Enemies.Caterpillar.new(self, Vector2(x, floor_y)))
				"T": enemies.append(Enemies.Target.new(self, Vector2(x, floor_y)))
				"A":
					var body := _static_box(Vector2(x, floor_y - 90), Vector2(T, 180), "")
					(body.get_child(0) as CollisionShape2D).disabled = true
					gates.append({ "body": body, "shape": body.get_child(0), "x": x, "floor": floor_y,
						"img": Enemies.make_standing(self, "gate-open", Vector2(x, floor_y - 168), 3.0, 5) })
				"Y":
					Enemies.make_sprite(self, "spawner", Vector2(x, ry * T + 9), 3.0, 5)
					spawners.append(Vector2(x, ry * T + 30))
				"X", "U", "V", "Z", "G":
					var bp := Vector2(x, floor_y)
					match ch:
						"X": boss = Enemies.Copier.new(self, bp)
						"U": boss = Bosses.FoodMachine.new(self, bp)
						"V": boss = Bosses.BookTower.new(self, bp)
						"Z": boss = Bosses.Beamer.new(self, bp)
						"G": boss = Bosses.CoffeeMachine.new(self, bp)
					enemies.append(boss)
	# Benachbarte Löcher gehören zu einem Bücherwurm
	holes.sort_custom(func(a, b): return a["col"] < b["col"])
	var group: Array = []
	for h in holes:
		if group.size() > 0 and h["col"] - group[-1]["col"] > 14:
			enemies.append(Enemies.Bookworm.new(self, group.map(func(g): return g["pos"])))
			group = []
		group.append(h)
	if group.size() > 0:
		enemies.append(Enemies.Bookworm.new(self, group.map(func(g): return g["pos"])))
	_checkpoints.sort_custom(func(a, b): return a["x"] < b["x"])
	_doors.sort_custom(func(a, b): return a["x"] < b["x"])
	# Arenen: je zwei Gitter auf gleicher Höhe (von links nach rechts) bilden eine Arena
	gates.sort_custom(func(a, b): return a["floor"] < b["floor"] if a["floor"] != b["floor"] else a["x"] < b["x"])
	var gi := 0
	while gi + 1 < gates.size():
		var l: Dictionary = gates[gi]
		var r: Dictionary = gates[gi + 1]
		if l["floor"] != r["floor"]:
			gi += 1
			continue
		var rect := Rect2(l["x"] + T / 2, l["floor"] - 9 * T, r["x"] - l["x"] - T, 9 * T)
		var inside := spawners.filter(func(sp): return rect.has_point(sp))
		var arena_boss: Enemies.Boss = boss if boss and rect.has_point(boss.base - Vector2(0, 10)) else null
		if arena_boss:
			arena_boss.arena = rect
		arenas.append({ "left": l, "right": r, "rect": rect, "floor": l["floor"], "spawners": inside, "boss": arena_boss,
			"state": "idle", "wave": 0, "spawned": [], "next_wave": 0.0 })
		gi += 2
	# Jede Druckplatte öffnet die nächste Tür rechts von ihr (auf ähnlicher Höhe)
	for p in _plates:
		for i in _doors.size():
			if _doors[i]["x"] > p["x"] and absf(_doors[i]["floor"] - p["rect"].end.y) < 4 * T:
				p["door"] = i
				break


func _floor_below(col: int, row: int) -> float:
	for r in range(row, grid.size()):
		if FULL.contains(grid[r][col]):
			return r * T
	return height


func _build_hints(c: Dictionary) -> void:
	var touch := Nav.touch_enabled()
	var keys := { "LAUFEN": "STICK LINKS" if touch else "PFEILTASTEN", "SPRINGEN": "SPRUNG-KNOPF" if touch else "LEERTASTE",
		"HOCH": "STICK NACH OBEN" if touch else "PFEIL HOCH", "HIEB": "HIEB-KNOPF" if touch else "X", "WAFFE": _weapon_name(c) }
	for h in level["hints"]:
		var text: String = h[2]
		for k in keys:
			text = text.replace("{%s}" % k, keys[k])
		var l := Label.new()
		l.text = text
		l.z_index = 3
		l.add_theme_font_size_override("font_size", 10)
		l.add_theme_constant_override("line_spacing", 6)
		var bg := UI.box(Color(0.05, 0.06, 0.14, 0.82), 10, 2, Color(UI.YELLOW, 0.5), 0)
		bg.content_margin_left = 12
		bg.content_margin_right = 12
		bg.content_margin_top = 9
		bg.content_margin_bottom = 9
		l.add_theme_stylebox_override("normal", bg)
		add_child(l)
		l.position = Vector2(h[0], h[1])


## Ein einsammelbares Blatt (auch von der Raupe gerettete große Blätter).
func add_leaf(node: Sprite2D, pos: Vector2, value: int) -> void:
	var entry := { "node": node, "pos": pos, "value": value, "taken": false, "tweens": [] }
	_leaves.append(entry)
	if value == 1:
		var bob := node.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		var d := 0.9 + fmod(pos.x, 7) * 0.04
		bob.tween_property(node, "position:y", pos.y - 5, d)
		bob.tween_property(node, "position:y", pos.y, d)
		var spin := node.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		var e := 1.3 + fmod(pos.x, 5) * 0.06
		spin.tween_property(node, "rotation_degrees", 9.0, e)
		spin.tween_property(node, "rotation_degrees", -9.0, e)
		entry["tweens"] = [bob, spin]


func _build_hud(c: Dictionary) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_hud = Control.new()
	UI.screen(_hud)
	layer.add_child(_hud)
	var e := UI.edges()
	var pill := Color(0.05, 0.06, 0.14, 0.78)
	# links: Porträt und Leben
	var lx := e.x + 14
	var lw := 66.0 + _max_lives * 30.0
	UI.rect(_hud, Rect2(lx, 12, lw, 56), pill, 2, UI.LINE, 28)
	var portrait := Panel.new()
	portrait.add_theme_stylebox_override("panel", UI.box(Color("#1d2246"), 22, 2, Art.col(Chars.RARITY_COLOR[c["rarity"]]), 0))
	portrait.clip_contents = true
	_hud.add_child(portrait)
	portrait.position = Vector2(lx + 6, 18)
	portrait.size = Vector2(44, 44)
	UI.fit(portrait, "bust-" + c["id"], Vector2(22, 26), Vector2(38, 38))
	_hud_lives.clear()
	for i in _max_lives:
		_hud_lives.append(UI.image(_hud, "leaf-green", Vector2(lx + 72 + i * 30, 40), 1.25))
	_hud_attempts = UI.label(_hud, "", Vector2(lx + 10, 76), 7, Color("#ff9fb0"), HORIZONTAL_ALIGNMENT_LEFT, 240)
	UI.outline(_hud_attempts, 4)
	# Mitte: Blätter (und Geheimhefte)
	var cw := 300.0 if _hefte.size() > 0 else 180.0
	var cx := 480.0 - cw / 2
	UI.rect(_hud, Rect2(cx, 16, cw, 48), pill, 2, UI.LINE, 24)
	UI.image(_hud, "leaf", Vector2(cx + 34, 40), 1.4)
	_hud_leaves = UI.label(_hud, "", Vector2(cx + 56, 33), 14, Color("#ffd23f"), HORIZONTAL_ALIGNMENT_LEFT, 120)
	if _hefte.size() > 0:
		UI.image(_hud, "heft", Vector2(cx + 196, 40), 2.2)
		_hud_hefte = UI.label(_hud, "", Vector2(cx + 214, 33), 14, Color("#8fb4ff"), HORIZONTAL_ALIGNMENT_LEFT, 80)
	# rechts: Zeit und Pause
	var pause := UI.icon_button(_hud, "icon-pause", Vector2(e.y - 42, 40), _open_pause, 52, 2.4)
	pause.focus_mode = Control.FOCUS_NONE
	pause.add_theme_stylebox_override("normal", UI.box(pill, 26, 2, UI.LINE))
	pause.add_theme_stylebox_override("hover", UI.box(Color("#262c5a"), 26, 2, Color("#4a5394")))
	var tw := 116.0
	UI.rect(_hud, Rect2(e.y - 82 - tw, 16, tw, 48), pill, 2, UI.LINE, 24)
	UI.image(_hud, "icon-clock", Vector2(e.y - 82 - tw + 24, 40), 2.0)
	_hud_time = UI.label(_hud, "", Vector2(e.y - 82 - tw + 42, 34), 12, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 80)
	if Chars.has_ability(c, "compass") and _hefte.size() > 0:
		UI.rect(_hud, Rect2(cx + cw + 10, 16, 84, 48), pill, 2, Color("#8fb4ff"), 24)
		_compass = UI.image(_hud, "icon-arrow", Vector2(cx + cw + 34, 40), 2.4)
		_compass.pivot_offset = _compass.size / 2
		_compass.modulate = Color("#8fb4ff")
		_compass_label = UI.label(_hud, "", Vector2(cx + cw + 54, 34), 10, Color("#8fb4ff"), HORIZONTAL_ALIGNMENT_LEFT, 40)
	if boss:
		_boss_bar = Control.new()
		_hud.add_child(_boss_bar)
		_boss_bar.visible = false
		UI.rect(_boss_bar, Rect2(290, 76, 380, 40), pill, 2, Color("#ff5c8a"), 20)
		UI.label(_boss_bar, boss.title, Vector2(306, 90), 7, Color("#ff9fb0"), HORIZONTAL_ALIGNMENT_LEFT, 170)
		UI.rect(_boss_bar, Rect2(482, 89, 172, 14), Color("#2a1022"), 0, Color.TRANSPARENT, 7)
		_boss_fill = UI.rect(_boss_bar, Rect2(482, 89, 172, 14), Color("#ff5c8a"), 0, Color.TRANSPARENT, 7)
	_refresh_hud()


func _refresh_hud() -> void:
	for i in _hud_lives.size():
		_hud_lives[i].texture = Art.tex("leaf-green" if i < player.lives else "leaf-wilt")
	if _hud_hefte:
		var have := 0
		for h in _hefte:
			if h["had"] or h["taken"]:
				have += 1
		_hud_hefte.text = "%d/%d" % [have, _hefte.size()]
	_hud_attempts.text = "" if _tutorial or attempts == 0 else "Fehlversuche: %d" % attempts


## Fach-Fähigkeiten: Schallwelle fliegt geradeaus, der Zirkel fliegt hin und zurück
func _update_shots(delta: float) -> void:
	var c: Dictionary = player.char_data
	if player.swing_id != _last_swing:
		_last_swing = player.swing_id
		if Chars.has_ability(c, "wave") or Chars.has_ability(c, "boomerang"):
			var wave := Chars.has_ability(c, "wave")
			var spr := Enemies.make_sprite(self, "shot-wave" if wave else "shot-compass", player.position + Vector2(player.facing * 30, -6), 3.0, 12)
			spr.flip_h = player.facing < 0
			_shots.append({ "node": spr, "dir": player.facing, "kind": "wave" if wave else "boomerang", "t": 0.0, "hit": [] })
	for sh in _shots.duplicate():
		var spr: Sprite2D = sh["node"]
		sh["t"] += delta
		if sh["kind"] == "wave":
			spr.position.x += sh["dir"] * 620.0 * delta
			spr.scale = Vector2(3, 3) * (1.0 + sh["t"] * 0.8)
			spr.modulate.a = 1.0 - sh["t"] / 0.6
			if sh["t"] > 0.6 or solid_at(spr.position.x, spr.position.y):
				spr.queue_free()
				_shots.erase(sh)
				continue
		else:
			spr.rotation += 14.0 * delta
			if sh["t"] < 0.4:
				spr.position.x += sh["dir"] * 640.0 * delta * (1.0 - sh["t"] / 0.4)
			else:  # zurück zur Figur
				var to := player.position + Vector2(0, -10) - spr.position
				if to.length() < 30 or sh["t"] > 2.5:
					spr.queue_free()
					_shots.erase(sh)
					continue
				spr.position += to.normalized() * minf(to.length(), 700.0 * delta)
		var r := Rect2(spr.position - Vector2(18, 20), Vector2(36, 40))
		for e in enemies:
			if e.alive and e.hittable and not (e in sh["hit"]) and r.intersects(e.hitbox()):
				sh["hit"].append(e)
				fx.burst(e.hitbox().get_center(), Color("#7fe8ff"), 6)
				e.hit(sh["dir"], 1)
	# Heft-Kompass: Pfeil zum nächsten noch nicht gefundenen Geheimheft
	if _compass:
		var best := INF
		var target := Vector2.ZERO
		for h in _hefte:
			if not (h["taken"] or h["had"]):
				var dist: float = (h["pos"] - player.position).length()
				if dist < best:
					best = dist
					target = h["pos"]
		_compass.visible = best < INF
		_compass_label.visible = best < INF
		if best < INF:
			_compass.rotation = (target - player.position).angle() + PI / 2
			_compass_label.text = "%d" % roundi(best / T)


## Geist der Bestzeit (nicht im Tutorial und nicht bei der Tagesaufgabe)
func _build_ghost() -> void:
	if _bot or _tutorial or not _daily.is_empty() or not Save.data["settings"].get("ghost", true):
		return
	var data: Dictionary = Save.data["ghosts"].get(level["id"], {})
	if (data.get("s", []) as Array).size() < 8:
		return
	_ghost = Ghost.new()
	add_child(_ghost)
	_ghost.setup(data, Player.SIZE.y)


func _exit_tree() -> void:
	Engine.time_scale = 1.0


## Levelname kurz einblenden
func _level_banner(c: Dictionary) -> void:
	if _bot or _tutorial:
		return
	var b := Control.new()
	UI.screen(b)
	_overlay.add_child(b)
	var p := UI.panel(b, Rect2(250, 110, 460, 96), UI.YELLOW)
	var tag_text := "TUTORIAL" if level.get("kind", "") == "tutorial" else Levels.label(level_index)
	var t := UI.tag(p, tag_text, Vector2.ZERO, UI.YELLOW, 8)
	t.position = Vector2(230 - t.size.x / 2, 14)
	UI.label(p, level["name"], Vector2(230, 44), 15, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 440)
	var sub := "%s · %s" % [c["name"], _diff["label"]]
	if not _daily.is_empty():
		sub = "TAGESAUFGABE · %s" % _daily["name"]
	UI.label(p, sub, Vector2(230, 70), 7, UI.YELLOW if not _daily.is_empty() else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 440)
	b.modulate.a = 0.0
	var tw := b.create_tween()
	tw.tween_interval(0.2)
	tw.tween_property(b, "modulate:a", 1.0, 0.25)
	tw.tween_interval(1.8)
	tw.tween_property(b, "modulate:a", 0.0, 0.4)
	tw.tween_callback(b.queue_free)


## Touch-Steuerung (Handy/Tablet oder mit --touch)
func _build_touch() -> void:
	if not Nav.touch_enabled() or _bot:
		return
	var layer := CanvasLayer.new()
	layer.layer = 11
	add_child(layer)
	_touch = TouchControls.new()
	layer.add_child(_touch)
	_touch.setup(Chars.get_char(Save.data["selected"])["weapon"])


# ====================================================================== Pause

func _open_pause() -> void:
	if _done or _pause or _bot:
		return
	Sfx.play("pause")
	if _touch:
		_touch.release_all()
	for a in ["move_left", "move_right", "move_up", "move_down", "jump", "attack"]:
		Input.action_release(a)
	var layer := CanvasLayer.new()
	layer.layer = 30
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_pause = PauseMenu.new()
	layer.add_child(_pause)
	var c := Chars.get_char(Save.data["selected"])
	_pause.build("%s · %s" % [Levels.label(level_index), level["name"]], c["name"], _diff["label"])
	_pause.resume.connect(func():
		Sfx.play("click")
		layer.queue_free()
		_pause = null
		get_tree().paused = false)
	_pause.restart.connect(func(): Nav.goto("game", { "level": level_index, "daily": not _daily.is_empty() }))
	_pause.quit_to_map.connect(func(): Nav.goto("levels", { "focus": level_index }))
	_pause.quit_to_menu.connect(func(): Nav.goto("menu"))
	_pause.settings_requested.connect(func(): SettingsPanel.open(layer))
	get_tree().paused = true


func _notification(what: int) -> void:
	# App geht in den Hintergrund (Anruf, Home-Taste): automatisch pausieren
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if is_inside_tree() and player:
			_open_pause()


# ====================================================================== Hilfen für Gegner, Tutorial und Bot

func _cell(x: float, y: float) -> String:
	var row := int(floor(y / T))
	var col := int(floor(x / T))
	if row < 0 or row >= grid.size() or col < 0 or col >= grid[0].length():
		return " "
	return grid[row][col]


func solid_at(x: float, y: float) -> bool:
	var ch := _cell(x, y)
	if FULL.contains(ch):
		return true
	if fmod(y, T) >= 20:
		return false
	return ch == "=" or ch == "~" or (ch == "H" and _cell(x, y - T) != "H")


func ladder_at(pos: Vector2) -> bool:
	return _cell(pos.x, pos.y) == "H"


func crate_at(x: float, y: float) -> bool:
	for c in _crates:
		if is_instance_valid(c) and absf(c.position.x - x) < 23 and absf(c.position.y - y) < 23:
			return true
	return false


func door_at(x: float, y: float) -> bool:
	for d in _doors:
		if not d["open"] and absf(d["x"] - x) < 23 and y < d["floor"] and y > d["floor"] - 180:
			return true
	for a in arenas:
		if a["state"] == "active":
			for g in [a["left"], a["right"]]:
				if absf(g["x"] - x) < 23 and y < g["floor"] and y > g["floor"] - 180:
					return true
	return false


## Läuft gerade ein Arena-Kampf? Dann gibt es die Arena zurück, sonst {}
func active_arena() -> Dictionary:
	for a in arenas:
		if a["state"] == "active":
			return a
	return {}


## Schaden von Geschossen (z. B. Boss)
func damage_player(from_x: float) -> void:
	_hurt(from_x)


func on_screen(x: float, margin := 100.0) -> bool:
	return absf(x - _cam.get_screen_center_position().x) < _vw / 2 + margin


func view_rect() -> Rect2:
	return Rect2(_cam.get_screen_center_position() - Vector2(_vw / 2, 270), Vector2(_vw, 540))


func enemy_defeated(e, at_pos: Vector2) -> void:
	_bonus += e.reward
	fx.text(at_pos - Vector2(0, 10), "+%d" % e.reward)
	if _tutorial:
		_tutorial.defeated[e.kind] = true
	if e.kind != "":
		Save.data["defeated"][e.kind] = int(Save.data["defeated"].get(e.kind, 0)) + 1
		Save.persist()
	Sfx.play("defeat")
	_freeze = 4  # kurzes Einfrieren macht Treffer spürbar


## Karton zertrümmern (Herr Hammer)
func break_crate(body: Node) -> void:
	if not is_instance_valid(body) or body.is_queued_for_deletion() or not body in _crates:
		return
	_crates.erase(body)
	var pos: Vector2 = body.position
	fx.burst(pos, Color("#b8834c"), 14)
	fx.burst(pos, Color("#d9c7a0"), 6)
	shake(90, 0.006)
	Sfx.play("bonk")
	if player.char_data["smash_quote"] != "" and not has_meta("smash_quoted"):
		set_meta("smash_quoted", true)
		player.say(player.char_data["smash_quote"], now)
	body.queue_free()
	var bits := Enemies.make_sprite(self, "crate", pos, 3.0, 5)
	var tw := bits.create_tween().set_parallel()
	tw.tween_property(bits, "scale", Vector2(4.2, 4.2), 0.16)
	tw.tween_property(bits, "rotation", 0.2, 0.16)
	tw.tween_property(bits, "modulate:a", 0.0, 0.16)
	tw.chain().tween_callback(bits.queue_free)


## Tür öffnen. ms > 0: sie schließt sich nach dieser Zeit wieder; sonst bleibt sie offen.
func open_door(i: int, ms := -1.0) -> void:
	var d: Dictionary = _doors[i]
	d["close_at"] = now + ms if ms > 0 else -1.0
	if d["open"]:
		return
	d["open"] = true
	(d["shape"] as CollisionShape2D).set_deferred("disabled", true)
	var img: Sprite2D = d["img"]
	img.texture = Art.tex("door-open")
	fx.dust(Vector2(d["x"], d["floor"] - 20), 8)
	img.create_tween().tween_property(img, "position:y", d["floor"] - 172.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)


## Für das Tutorial: die nächste noch geschlossene Tür dauerhaft öffnen
func open_next_door() -> void:
	for i in _doors.size():
		if not _doors[i]["open"]:
			open_door(i)
			return


## Rollwagen/Aufzug: [Anteil der Strecke 0..1, verbleibende Haltezeit am Start in ms (0 = unterwegs)]
## Ablauf: am Start halten – hinfahren – am Ende halten – zurückfahren.
func mover_phase(m: Dictionary) -> Array:
	var mv: float = m["move"]
	var rest: float = m["rest"]
	var u := fmod(now, 2 * (mv + rest))
	if u < rest:
		return [0.0, rest - u]
	u -= rest
	if u < mv:
		return [smoothstep(0.0, 1.0, u / mv), 0.0]
	u -= mv
	if u < rest:
		return [1.0, 0.0]
	return [1.0 - smoothstep(0.0, 1.0, (u - rest) / mv), 0.0]


func shake(ms: float, intensity: float) -> void:
	_shake_amount = maxf(_shake_amount if now < _shake_until else 0.0, intensity * 960)
	_shake_until = maxf(_shake_until, now + ms)


func flash_screen(color: Color) -> void:
	_flash.color = color
	_flash.create_tween().tween_property(_flash, "color:a", 0.0, 0.25)


func _standing_on(r: Rect2) -> bool:
	var pr := player.rect()
	return player.is_on_floor() and absf(pr.end.y - r.position.y) < 5 and pr.end.x > r.position.x + 2 and pr.position.x < r.end.x - 2


# ====================================================================== Spielschleife

func _controls() -> Dictionary:
	if _done:
		return { "left": false, "right": false, "jump": false, "attack": false, "up": false, "down": false }
	if _bot:
		return _bot.controls(self, now)
	# Pfeil hoch (und am Handy der Sprung-Button) klettert an der Sprossenwand und springt sonst
	var near_ladder := player.climbing or ladder_at(player.position) or ladder_at(Vector2(player.position.x, player.bottom() - 4))
	var up_key := Input.is_action_pressed("move_up")
	var jump_key := Input.is_action_pressed("jump")
	var left := Input.is_action_pressed("move_left")
	var right := Input.is_action_pressed("move_right")
	# Touch-Stick nach oben klettert nur (springt nicht, damit schräges Schieben keinen Sprung auslöst)
	var climb_key := up_key or (_touch != null and _touch.up)
	if climb_key and near_ladder:
		_up_latched = true
	if not climb_key:
		_up_latched = false
	var jump := jump_key or (up_key and not _up_latched)
	return {
		"left": left, "right": right, "jump": jump,
		"attack": Input.is_action_pressed("attack"),
		"up": _up_latched, "down": Input.is_action_pressed("move_down"),
	}


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("back") and not _done:
		_open_pause()
	elif event.is_action_pressed("mute"):
		Sfx.toggle_mute()


func _physics_process(delta: float) -> void:
	if _freeze > 0:
		_freeze -= 1
		return
	now += delta * 1000.0
	var c := _controls()
	player.wind_target = 0
	player.force = Vector2.ZERO
	for m in movers:
		(m["body"] as AnimatableBody2D).position = m["origin"] + m["axis"] * m["dist"] * mover_phase(m)[0]
	for e in enemies:
		if e.alive:
			e.tick(now, delta)
	_update_doors()
	if _done:
		player.stop()
		return
	player.tick(now, delta, c)
	if now >= _rec_next and _rec.size() < 4 * 24000:  # Aufnahme für den Geist (max. 20 Minuten)
		_rec_next = now + Ghost.STEP
		_rec.append_array([roundi(player.position.x), roundi(player.position.y),
			Ghost.frame_code(player.on_ground(), absf(player.velocity.x) > 10, now), player.facing])
	if _ghost:
		_ghost.tick(now)
	_update_shots(delta)
	_lead = lerpf(_lead, player.facing * 90.0, 0.04)
	_check_leaves()
	_check_checkpoints()
	_update_crumbles()
	_update_plates()
	_discover_enemies()
	if _tutorial:
		_tutorial.tick(now)
	_update_arenas()
	_check_enemies(c)
	var pr := player.rect()
	# Turnmatte: wer drauftritt oder drauffällt, wird hochgeschleudert
	if player.velocity.y >= 0:
		for m in mats:
			if pr.end.x > m.position.x + 6 and pr.position.x < m.end.x - 6 and absf(pr.end.y - m.end.y) < 12:
				player.bounce(-880)
				break
	for s in spikes:
		if s.intersects(pr):
			_hurt(player.position.x + player.facing * 10)
			break
	if player.is_on_floor() and player.floor_node == _solids:
		_safe_pos = player.position
	if player.position.y > height + 60:
		_fail(true)
	if player.position.x > _goal.x - 60 and absf(player.bottom() - _goal.y) < 30 and player.on_ground() and not _done:
		_finish()
	_hud_leaves.text = "%d/%d" % [collected, _total]
	_hud_time.text = "%.1f" % (now / 1000.0)


func _cam_target() -> Vector2:
	return Vector2(player.position.x + _lead, player.position.y - 30)


func _process(_delta: float) -> void:
	if _follow:
		var target := _cam_target()
		_cam.position = Vector2(lerpf(_cam.position.x, target.x, 0.14), lerpf(_cam.position.y, target.y, 0.1))
	_cam.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake_amount if now < _shake_until else Vector2.ZERO
	var corner := _cam.get_screen_center_position() - Vector2(_vw / 2, 270)
	_bg.region_rect = Rect2(corner.x * 0.5 / 3.0, (corner.y - (_floor_line - 405)) / 3.0, _vw / 3.0, 180)
	if _bot:
		_report_state()


func _check_leaves() -> void:
	for l in _leaves:
		var pos: Vector2 = l["pos"]
		if l["taken"] or absf(pos.x - player.position.x) > 30 or absf(pos.y - player.position.y) > 52:
			continue
		l["taken"] = true
		collected += l["value"]
		_combo = _combo + 1 if now - _last_leaf_at < 700 else 0
		_last_leaf_at = now
		Sfx.leaf(_combo)
		fx.burst(pos, Color("#ffe98a"), 14 if l["value"] > 1 else 5)
		if l["value"] > 1:
			fx.text(pos - Vector2(0, 20), "+%d" % l["value"])
		for tw in l["tweens"]:
			(tw as Tween).kill()
		_fly_away(l["node"])
	for h in _hefte:
		var pos: Vector2 = h["pos"]
		if h["taken"] or absf(pos.x - player.position.x) > 32 or absf(pos.y - player.position.y) > 54:
			continue
		h["taken"] = true
		Sfx.play("magic")
		fx.burst(pos, Color("#8fb4ff"), 16)
		if h["had"]:
			fx.text(pos - Vector2(0, 24), "Schon gefunden", Color("#8fb4ff"))
		else:
			_hefte_new += 1
			fx.text(pos - Vector2(0, 24), "Geheimheft!", Color("#8fb4ff"))
			var owned: Array = Save.data["hefte"].get(level["id"], [])
			owned.append(h["index"])
			Save.data["hefte"][level["id"]] = owned
			Save.persist()
		_fly_away(h["node"])
		_refresh_hud()


func _fly_away(node: Sprite2D) -> void:
	var fly := node.create_tween().set_parallel()
	fly.tween_property(node, "position:y", node.position.y - 34, 0.26)
	fly.tween_property(node, "scale", node.scale * 0.2, 0.26)
	fly.tween_property(node, "modulate:a", 0.0, 0.26)
	fly.tween_property(node, "rotation", 3.5, 0.26)
	fly.chain().tween_callback(node.queue_free)


func _check_checkpoints() -> void:
	if _daily.get("id", "") == "no_checkpoints":
		return
	for i in _checkpoints.size():
		var cp: Dictionary = _checkpoints[i]
		if cp["active"] or absf(cp["x"] - player.position.x) > 32 or absf(cp["floor"] - 40 - player.position.y) > 70:
			continue
		cp["active"] = true
		checkpoint_index = i
		_spawn = Vector2(cp["x"], cp["floor"] - 42)
		player.lives = _max_lives  # Setzling füllt die Leben wieder auf
		_refresh_hud()
		var img: Sprite2D = cp["img"]
		img.texture = Art.tex("seed-1")
		img.scale = Vector2(1.8, 4.5)
		img.create_tween().tween_property(img, "scale", Vector2(3, 3), 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		fx.leaves(Vector2(cp["x"], cp["floor"] - 40), 8)
		fx.text(Vector2(cp["x"], cp["floor"] - 110), "Checkpoint!", Color("#a6e07a"))
		Sfx.play("checkpoint")


## Bröckelbretter: wackeln kurz, fallen dann und wachsen nach ein paar Sekunden nach
func _update_crumbles() -> void:
	for cr in _crumbles:
		var img: Sprite2D = cr["img"]
		match cr["state"]:
			"idle":
				if _standing_on(cr["rect"]):
					cr["state"] = "shake"
					cr["t"] = now + 450
					Sfx.play("crunch")
			"shake":
				img.position.x = cr["base"].x + sin(now / 14.0) * 2
				if now > cr["t"]:
					cr["state"] = "gone"
					cr["t"] = now + 3000
					(cr["shape"] as CollisionShape2D).set_deferred("disabled", true)
					fx.dust(cr["base"], 5)
					var tw := img.create_tween().set_parallel()
					tw.tween_property(img, "position:y", cr["base"].y + 130, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
					tw.tween_property(img, "modulate:a", 0.0, 0.4)
			"gone":
				if now > cr["t"] and not (cr["rect"] as Rect2).grow(8).intersects(player.rect()):
					_restore_crumble(cr)


func _restore_crumble(cr: Dictionary) -> void:
	var img: Sprite2D = cr["img"]
	cr["state"] = "idle"
	(cr["shape"] as CollisionShape2D).set_deferred("disabled", false)
	img.position = cr["base"]
	img.modulate.a = 0.0
	img.create_tween().tween_property(img, "modulate:a", 1.0, 0.25)


## Druckplatten halten ihre Tür offen; nach dem Runtergehen bleibt sie noch ein paar Sekunden auf
func _update_plates() -> void:
	var pr := player.rect()
	for p in _plates:
		var pressed: bool = (p["rect"] as Rect2).intersects(pr)
		if pressed != p["pressed"]:
			p["pressed"] = pressed
			(p["img"] as Sprite2D).texture = Art.tex("plate-1" if pressed else "plate-0")
			if pressed:
				Sfx.play("click")
		if pressed and p["door"] >= 0:
			open_door(p["door"], _diff["door"])


func _update_doors() -> void:
	for d in _doors:
		if not d["open"] or d["close_at"] < 0:
			continue
		var img: Sprite2D = d["img"]
		var left: float = d["close_at"] - now
		img.modulate = Color(1, 0.55, 0.55) if left < 1500 and int(now / 120) % 2 else Color.WHITE
		var door_rect := Rect2(d["x"] - 26, d["floor"] - 180, 52, 180)
		if left <= 0 and not door_rect.intersects(player.rect()):
			d["open"] = false
			d["close_at"] = -1.0
			(d["shape"] as CollisionShape2D).set_deferred("disabled", false)
			img.texture = Art.tex("door")
			img.modulate = Color.WHITE
			img.create_tween().tween_property(img, "position:y", d["floor"], 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			if on_screen(d["x"]):
				Sfx.play("land")


# ---------------------------------------------------------------------- Kampfarenen

func _update_arenas() -> void:
	for a in arenas:
		match a["state"]:
			"idle":
				var r: Rect2 = a["rect"]
				if player.position.x > a["left"]["x"] + 70 and player.position.x < a["right"]["x"] - 30 and absf(player.bottom() - a["floor"]) < 20:
					_start_arena(a)
			"active":
				if a["boss"]:
					var b: Enemies.Boss = a["boss"]
					_boss_fill.size.x = 172.0 * maxf(0, b.hp) / b.max_hp
					if not b.alive:
						_clear_arena(a)
					continue
				var alive := (a["spawned"] as Array).filter(func(e): return e.alive)
				if alive.is_empty() and now > a["next_wave"]:
					if a["wave"] >= 3:
						_clear_arena(a)
					else:
						_spawn_wave(a)


func _set_gate(g: Dictionary, closed: bool) -> void:
	(g["shape"] as CollisionShape2D).set_deferred("disabled", not closed)
	var img: Sprite2D = g["img"]
	img.texture = Art.tex("gate" if closed else "gate-open")
	img.create_tween().tween_property(img, "position:y", g["floor"] if closed else g["floor"] - 168, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _start_arena(a: Dictionary) -> void:
	a["state"] = "active"
	a["wave"] = 0
	a["next_wave"] = now + 700
	_set_gate(a["left"], true)
	_set_gate(a["right"], true)
	shake(200, 0.01)
	Sfx.play("bonk")
	if a["boss"]:
		var b: Enemies.Boss = a["boss"]
		b.wake(now)
		_boss_bar.visible = true
		fx.text(player.position - Vector2(0, 80), b.title + "!", Color("#ff8a8a"))
	else:
		fx.text(player.position - Vector2(0, 80), "ARENA!", Color("#ffcc33"))


func _spawn_wave(a: Dictionary) -> void:
	a["wave"] += 1
	var spawned: Array = a["spawned"]
	spawned.clear()
	var per := 1 if a["wave"] < 3 else 2
	for sp in a["spawners"]:
		for k in per:
			var mouse := Enemies.DustMouse.new(self, sp + Vector2(k * 30 - (per - 1) * 15, 0))
			enemies.append(mouse)
			spawned.append(mouse)
			fx.dust(sp, 4)
	Sfx.play("rustle")
	fx.text(Vector2(a["rect"].get_center().x, a["floor"] - 220), "Welle %d/3" % a["wave"], Color("#ffcc33"))
	a["next_wave"] = now + 900


func _clear_arena(a: Dictionary) -> void:
	a["state"] = "done"
	_set_gate(a["left"], false)
	_set_gate(a["right"], false)
	_bonus += 10
	Sfx.play("checkpoint")
	fx.leaves(player.position - Vector2(0, 40), 12)
	fx.text(player.position - Vector2(0, 90), "Arena geschafft! +10", Color("#a6e07a"))
	if _boss_bar:
		_boss_bar.visible = false


## Nach einem Fehlversuch: laufende Arena zurücksetzen (Gegner weg, Gitter auf, Boss voll)
func _reset_arenas() -> void:
	for a in arenas:
		if a["state"] != "active":
			continue
		a["state"] = "idle"
		for e in a["spawned"]:
			if e.alive:
				e.remove()
		(a["spawned"] as Array).clear()
		_set_gate(a["left"], false)
		_set_gate(a["right"], false)
		if a["boss"]:
			(a["boss"] as Enemies.Boss).reset()
			_boss_bar.visible = false


## Gegner, die zum ersten Mal ins Bild kommen, landen im Lexikon.
func _discover_enemies() -> void:
	var view := view_rect()
	for e in enemies:
		if e.seen or e.kind == "":
			continue
		var at = e.visible_at()
		if at == null or not view.has_point(at):
			continue
		e.seen = true
		if e.kind in Save.data["seen"]:
			continue
		Save.data["seen"].append(e.kind)
		Save.persist()
		_toasts.append(e.kind)
		_next_toast()


func _next_toast() -> void:
	if _toast_busy or _done or _toasts.is_empty():
		return
	if now < 2700 and not _tutorial:  # erst, wenn der Levelname wieder weg ist
		get_tree().create_timer(0.5).timeout.connect(_next_toast)
		return
	var info := Bestiary.find(_toasts.pop_front())
	if info.is_empty():
		return
	_toast_busy = true
	var y := 210.0 if _tutorial and _tutorial.y < 300 else 120.0
	var right := _vw - UI.safe_insets().y - 16
	var box := UI.panel(_overlay, Rect2(_vw + 20, y - 30, 300, 60), UI.BLUE)
	box.theme = UI.theme()
	UI.fit(box, info["icon"], Vector2(38, 30), Vector2(44, 40))
	UI.label(box, "NEU IM LEXIKON", Vector2(72, 14), 7, UI.BLUE, HORIZONTAL_ALIGNMENT_LEFT, 220)
	UI.label(box, info["name"], Vector2(72, 30), 12, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 220)
	Sfx.play("checkpoint")
	var tw := box.create_tween()
	tw.tween_property(box, "position:x", right - 300, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(2.4)
	tw.tween_property(box, "position:x", _vw + 20, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		box.queue_free()
		_toast_busy = false
		_next_toast())


func _check_enemies(c: Dictionary) -> void:
	var pr := player.rect()
	var atk := player.attack_rect(now)
	var heavy := player.heavy()
	if atk.has_area() and heavy:
		for crate in _crates.duplicate():
			if atk.intersects(Rect2(crate.position - Vector2(22, 22), Vector2(44, 44))):
				break_crate(crate)
	for e in enemies:
		if not e.alive:
			continue
		var hb: Rect2 = e.hitbox()
		if not hb.has_area():
			continue
		if atk.has_area() and e.hittable and e.last_swing != player.swing_id and atk.intersects(hb):
			e.last_swing = player.swing_id
			fx.burst(hb.get_center(), Color.WHITE, 6)
			if heavy:
				shake(110, 0.008)
				Sfx.play("bonk")
			else:
				shake(70, 0.004)
			e.hit(player.facing, 2 if heavy else 1)
			continue
		if not pr.intersects(hb):
			continue
		var from_above := player.velocity.y > 80 and pr.end.y - hb.position.y < 26
		if from_above and e.bouncy:
			player.bounce(-760)
		elif from_above and e.stompable:
			e.stomp()
			player.bounce(-620.0 if c["jump"] else -430.0)
		elif e.harmful:
			_hurt(hb.get_center().x)


func _hurt(from_x: float) -> void:
	if _done or not player.hurt(now, from_x):
		return
	flash_screen(Color(1, 0.3, 0.3, 0.45))
	Sfx.play("hurt")
	if _tutorial:  # im Tutorial verliert man keine Leben
		player.lives = _max_lives
		return
	_hits += 1
	if _touch and Save.data["settings"].get("vibration", true):
		Input.vibrate_handheld(60)
	fx.burst(player.position, Color("#ff5a5a"), 10)
	shake(180, 0.012)
	if player.lives >= 0 and player.lives < _hud_lives.size():
		var lost := _hud_lives[player.lives]
		lost.pivot_offset = lost.size / 2
		var tw := lost.create_tween().set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.tween_property(lost, "rotation_degrees", 35.0, 0.15)
		tw.tween_property(lost, "rotation_degrees", 0.0, 0.15)
	_refresh_hud()
	if player.lives <= 0:
		_fail(false)


## Fehlversuch: alle Leben weg oder abgestürzt. Es geht sofort am letzten Setzling weiter.
## In der Stufe „Entspannt“ landet man nach einem Sturz auf dem letzten sicheren Boden.
func _fail(fell: bool) -> void:
	if _done:
		return
	Sfx.play("hurt")
	flash_screen(Color(1, 0.3, 0.3, 0.6))
	if not _tutorial:
		attempts += 1
		if fell:
			_hits += 1
	var near: bool = fell and Save.data["difficulty"] == "entspannt"
	player.respawn(now, _safe_pos - Vector2(0, 4) if near else _spawn)
	player.lives = _max_lives
	for cr in _crumbles:
		if cr["state"] != "idle":
			_restore_crumble(cr)
	_reset_arenas()
	_freeze = 10
	if not _tutorial:
		fx.text(player.position - Vector2(0, 70), "Fehlversuch %d" % attempts, Color("#ff8a8a"))
	_refresh_hud()
	if _bot and attempts >= 12:
		_done = true
		_report("over")


# ====================================================================== Levelende

func _panel(title_text: String) -> Control:
	var root := Control.new()
	UI.screen(root)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(root)
	var p := UI.panel(root, Rect2(_panel_x - 270, 70, 540, 420), UI.YELLOW)
	p.name = "Panel"
	var t := UI.label(p, title_text, Vector2(270, 26), 18, UI.YELLOW, HORIZONTAL_ALIGNMENT_CENTER, 520)
	UI.outline(t, 6)
	UI.pop_in(p, 0.0, 20)
	return p


## Ergebnis der Tagesaufgabe: Bestzeit des Tages, Tagesrangliste, kleine Belohnung beim ersten Mal am Tag
func _show_daily_result(seconds: float) -> void:
	var day := Daily.today()
	var d: Dictionary = Save.data["daily"]
	var first_today: bool = d.get("day", "") != day
	var valid: bool = not (_daily["id"] == "leaves_only" and collected * 4 < _total * 3)
	var best_before := Daily.best_today()
	var new_best: bool = valid and (best_before < 0 or seconds < best_before)
	var reward := 0
	if valid:
		if first_today:
			Save.data["stats"]["dailies"] = int(Save.data["stats"].get("dailies", 0)) + 1
			reward = 100
		Save.data["daily"] = { "day": day, "best": seconds if new_best else best_before }
		Save.data["coins"] = int(Save.data["coins"]) + reward
		Save.persist()
		Backend.submit_daily(day, level["id"], seconds)
		Achievements.check({ "level_id": level["id"], "kind": "daily" })
	var p := _panel("Tagesaufgabe geschafft!" if valid else "Nicht gewertet")
	UI.label(p, "%s · %s" % [level["name"], _daily["name"]], Vector2(270, 58), 8, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 520)
	var t := UI.chip(p, "icon-clock", "%.1fs" % seconds, 0, 120, Color.WHITE, 16)
	t.position.x = 270 - t.size.x / 2
	var line := "Bestzeit heute: %.1fs" % Daily.best_today() if valid else "Für die Wertung brauchst du mindestens 3/4 der Blätter."
	if new_best:
		line = "Neue Tagesbestzeit!"
	UI.label(p, line, Vector2(270, 160), 9, UI.GREEN if new_best else UI.MUTED if valid else UI.RED, HORIZONTAL_ALIGNMENT_CENTER, 500)
	UI.label(p, "Die Rangliste „Heute“ gilt für alle Spieler*innen.", Vector2(270, 196), 7, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 500)
	if reward > 0:
		var r := UI.chip(p, "icon-coin", "+%d Ginkgo-Taler" % reward, 0, 250, Color("#ffd23f"), 12)
		r.position.x = 270 - r.size.x / 2
	var first := UI.primary(p, "Rangliste", Vector2(270, 342), func(): Nav.goto("rangliste", { "tab": "daily" }), 300, 60)
	UI.button(p, "Nochmal", Vector2(196, 392), func(): Nav.goto("game", { "level": level_index, "daily": true }), 148, 40).add_theme_font_size_override("font_size", 9)
	UI.button(p, "Hauptmenü", Vector2(344, 392), func(): Nav.goto("menu"), 148, 40).add_theme_font_size_override("font_size", 9)
	first.grab_focus.call_deferred()
	_report("win")


## Ziel erreicht: Die gesammelten Blätter fliegen in die Krone und der Ginkgo wird golden.
func _finish() -> void:
	_done = true
	if _tutorial:
		_tutorial.hide_box()
	var seconds := now / 1000.0
	_follow = false
	var pan := _cam.create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	pan.tween_property(_cam, "position:x", _goal.x - 230, 0.5)
	pan.tween_property(_cam, "position:y", _goal.y - 135, 0.5)
	_panel_x = 310
	var n := mini(collected, 36)
	var share := float(collected) / _total if _total > 0 else 0.0
	var tw := create_tween()
	for i in n:
		tw.tween_interval(0.5 if i == 0 else 0.045)
		tw.tween_callback(_fly_leaf.bind(i, n, share))
	tw.tween_interval(0.65 + 0.62)
	tw.tween_callback(_show_result.bind(seconds))


func _fly_leaf(i: int, n: int, share: float) -> void:
	var start := view_rect().position + Vector2(300, 38)
	var leaf := Enemies.make_sprite(self, "leaf", start, 1.2, 18)
	var target := Vector2(_goal.x - 66 + randf() * 132, _goal.y - 234 + 12 + randf() * 84)
	var tw := leaf.create_tween().set_parallel()
	tw.tween_property(leaf, "position:x", target.x, 0.62).set_trans(Tween.TRANS_SINE)
	tw.tween_property(leaf, "position:y", target.y, 0.62).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(leaf, "rotation", TAU, 0.62)
	tw.chain().tween_callback(func():
		Sfx.leaf(i % 14)
		_tree_gold.modulate.a = minf(1.0, (i + 1.0) / n * share * 1.15)
		fx.burst(target, Color("#ffe98a"), 2)
		leaf.queue_free())


func _show_result(seconds: float) -> void:
	var id: String = level["id"]
	var par: float = level["par"]
	var earned := {
		"leaves": collected >= _total,
		"clean": _hits == 0 and attempts == 0,
		"time": seconds <= par,
	}
	if earned["leaves"]:
		fx.leaves(_goal - Vector2(0, 175), 30)
	Sfx.play("win")
	Skins.grant_event()
	if not _daily.is_empty():
		_show_daily_result(seconds)
		return
	# Medaillen: einmal verdient, für immer behalten; jede neue bringt Bonus-Taler
	var medals: Dictionary = Save.data["medals"].get(id, {})
	var new_medals := 0
	for m in MEDALS:
		if earned[m[0]] and not medals.get(m[0], false):
			medals[m[0]] = true
			new_medals += 1
	Save.data["medals"][id] = medals
	var reward := int((collected + _bonus + player.lives * 5 + _hefte_new * 10 + new_medals * 25) * float(_diff["reward"]))
	var best = Save.data["best_times"].get(id)
	var new_best: bool = best == null or seconds < best
	var ghost_beaten := _ghost != null and seconds < _ghost.best_time
	if new_best:
		Save.data["best_times"][id] = seconds
		if not _bot and not _tutorial:
			Save.data["ghosts"][id] = { "c": Save.data["selected"], "t": seconds, "s": _rec }
	Save.data["best_leaves"][id] = maxi(int(Save.data["best_leaves"].get(id, 0)), collected)
	Save.data["coins"] = int(Save.data["coins"]) + reward
	Save.persist()
	# Rangliste (alle Level außer dem Tutorial) und Erfolge
	if not _tutorial:
		Backend.submit_score(id, seconds, Backend.points_for(collected, Levels.medal_count(id), seconds, par))
	Achievements.check({ "level_id": id, "kind": level.get("kind", ""), "hits": _hits, "attempts": attempts,
		"difficulty": Save.data["difficulty"], "all_leaves": earned["leaves"], "ghost_beaten": ghost_beaten })

	var p := _panel("Der Ginkgo leuchtet!" if earned["leaves"] else "Geschafft!")
	UI.label(p, "%s · %s" % [Levels.label(level_index), level["name"]], Vector2(270, 58), 8, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 520)
	# Werte als Pillen
	var stats := [["leaf", "%d/%d" % [collected, _total], Color("#ffd23f")]]
	if _hefte.size() > 0:
		var have := 0
		for h in _hefte:
			if h["had"] or h["taken"]:
				have += 1
		stats.append(["heft", "%d/%d" % [have, _hefte.size()], Color("#8fb4ff")])
	stats.append(["icon-clock", "%.1fs" % seconds, Color.WHITE])
	if not _tutorial:
		stats.append(["icon-restart", "%d" % attempts, Color("#ff9fb0") if attempts > 0 else Color.WHITE])
	var chips: Array[PanelContainer] = []
	var total_w := -10.0
	for st in stats:
		var ch := UI.chip(p, st[0], st[1], 0, 104, st[2], 10)
		chips.append(ch)
		total_w += ch.size.x + 10
	var x := 270 - total_w / 2
	for ch in chips:
		ch.position.x = x
		x += ch.size.x + 10
	var info := "Zielzeit %ds" % int(par)
	if new_best:
		info = "NEUE BESTZEIT! · " + info
	if ghost_beaten:
		info = "Geist geschlagen! · " + info
	UI.label(p, info, Vector2(270, 130), 7, UI.GREEN if new_best else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 520)
	# Medaillen
	for i in MEDALS.size():
		var key: String = MEDALS[i][0]
		var mx := 270 + (i - 1) * 150.0
		var icon := UI.image(p, "medal-" + key, Vector2(mx, 196), 4.0)
		var has: bool = medals.get(key, false)
		if not has:
			icon.modulate = Color(0.22, 0.24, 0.36)
		elif earned[key]:
			icon.pivot_offset = icon.size / 2
			icon.scale = Vector2(0.2, 0.2)
			icon.create_tween().tween_property(icon, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.3 + i * 0.25)
		UI.label(p, MEDALS[i][1], Vector2(mx, 230), 7, Color.WHITE if has else UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 150)
	# Belohnung
	var reward_chip := UI.chip(p, "icon-coin", "+%d Ginkgo-Taler" % reward, 0, 280, Color("#ffd23f"), 12)
	reward_chip.position.x = 270 - reward_chip.size.x / 2
	# Buttons
	var next := Levels.next_index(level_index)
	var first := UI.primary(p, "Weiter" if next >= 0 else "Nochmal", Vector2(270, 342), func(): Nav.goto("game", { "level": next if next >= 0 else level_index }), 300, 60)
	UI.button(p, "Schulplan", Vector2(196, 392), func(): Nav.goto("levels", { "focus": level_index }), 148, 40).add_theme_font_size_override("font_size", 9)
	UI.button(p, "Nochmal", Vector2(344, 392), func(): Nav.goto("game", { "level": level_index }), 148, 40).add_theme_font_size_override("font_size", 9)
	first.grab_focus.call_deferred()
	_report("win")


# ====================================================================== Testausgabe

func _report(result: String) -> void:
	if not (_bot or Nav.args.has("quit")):
		return
	print("BOT_RESULT level=%d id=%s result=%s lives=%d leaves=%d/%d time=%.1f attempts=%d" % [
		level_index, level["id"], result, player.lives, collected, _total, now / 1000.0, attempts])
	if Nav.args.has("quit"):
		get_tree().create_timer(0.3).timeout.connect(get_tree().quit)


func _report_state() -> void:
	if Engine.get_process_frames() % 60 == 0:
		print("BOT_STATE t=%.0f x=%.0f y=%.0f lives=%d attempts=%d" % [now / 1000.0, player.position.x, player.position.y, player.lives, attempts])
