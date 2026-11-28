class_name Bosses
extends RefCounted
## Die Bosse der Kapitel 3–6. Grundlage (Zustände, Geschosse, Bodengefahren) ist Enemies.Boss.
## Alle sind Geräte oder Dinge, keine Menschen. Jeder kündigt seine Angriffe an („-hot“-Bild blinkt)
## und ist nur in seiner offenen Phase verwundbar.


# ====================================================================== Der Essensautomat (Kapitel 3)

## Ablauf: Puddings werfen (hüpfen einmal und hinterlassen heiße Vanillesoße) → Tabletts über den Boden
## schlittern lassen → klemmt („Bitte warten …“), die Ausgabeklappe geht auf (verwundbar!).
## Phase 2: mehr Puddings, zwei Tablett-Runden, alles schneller.
class FoodMachine extends Enemies.Boss:
	var shots_left := 0

	func _init(g: Game, ground_pos: Vector2) -> void:
		super(g, ground_pos)
		kind = "automat"
		title = "DER ESSENSAUTOMAT"
		phase2_text = "Münze klemmt!"
		open_cue = "jam"
		tex = "automat"
		img = Enemies.make_standing(g, tex, ground_pos, Enemies.S, 7)

	func hitbox() -> Rect2:
		return Rect2(base.x - 48, base.y - 120, 96, 120)

	func weak_point() -> Vector2:
		return base + Vector2(0, -30)

	func think(now: float, _dt: float) -> void:
		var sp := speed()
		match state:
			"idle":
				img.position.x = base.x
				if now > until:
					state = ["aim_throw", "aim_tray", "jam"][step % 3]
					step += 1
					until = now + 650 * sp
			"aim_throw", "aim_tray":
				look("-hot" if int(now / 90) % 2 else "")
				if now > until:
					look("")
					if state == "aim_throw":
						state = "throw"
						shots_left = 5 if phase2() else 3
						until = now
					else:
						_trays()
						state = "tray2" if phase2() else "idle"
						until = now + (800.0 if phase2() else 1100.0 * sp)
			"throw":
				if now > until:
					# landet zuerst vor der Figur, hüpft einmal und wird bei ihr zur Pfütze
					lob("pudding", base + Vector2(0, -100), -560, 1.97, 50, { "bounces": 1, "spin": 5.0, "size": Vector2(18, 18), "on_land": _puddle })
					Sfx.play("swing")
					shots_left -= 1
					until = now + 320 * sp
					if shots_left <= 0:
						state = "idle"
						until = now + 1000 * sp
			"tray2":
				if now > until:
					_trays()
					state = "idle"
					until = now + 1100 * sp
			"jam":
				img.position.x = base.x + sin(now / 14.0) * 2.5
				look("-hot" if int(now / 140) % 2 else "")
				if int(now / 150) % 2:
					game.fx.dust(base + Vector2(randf_range(-40, 40), -112), 1)
				if now > until + 600:
					img.position.x = base.x
					state = "open"
					_set_open(true)
					Sfx.play("land")
					game.fx.text(base + Vector2(0, -150), "BITTE WARTEN …", Color("#ffe066"))
					until = now + open_ms * (0.85 if phase2() else 1.0)
			"open":
				if now > until:
					_set_open(false)
					state = "idle"
					until = now + 600

	func _puddle(pos: Vector2) -> void:
		if pos.x < left_edge() + 20 or pos.x > right_edge() - 20:
			return  # an der Wand zerplatzt der Pudding einfach
		zone(Rect2(pos.x - 30, base.y - 12, 60, 12), 350, 1300, "puddle")
		Sfx.play("crunch")

	func _trays() -> void:
		for d in [-1, 1]:
			shoot("tray", base + Vector2(d * 55, -7), Vector2(d * (390.0 if phase2() else 340.0), 0), { "ground": true, "size": Vector2(40, 14) })
		Sfx.play("blow")
		game.shake(140, 0.005)


# ====================================================================== Der Bücherturm (Kapitel 4)

## Ablauf: Bücher werfen → hochhüpfen und stampfen, dann fallen Bücher von der Decke (rote Schatten
## zeigen, wo) → wackelt und stürzt ein (verwundbar!), danach sortiert er sich neu.
## Phase 2: mehr Bücher, zwei Stampfer mit mehr Schatten, schneller.
class BookTower extends Enemies.Boss:
	var shots_left := 0
	var stomps := 0

	func _init(g: Game, ground_pos: Vector2) -> void:
		super(g, ground_pos)
		kind = "tower"
		title = "DER BÜCHERTURM"
		phase2_text = "Eselsohren!"
		open_cue = "wobble"
		tex = "tower"
		img = Enemies.make_standing(g, tex, ground_pos, Enemies.S, 7)

	func hitbox() -> Rect2:
		if state == "open":
			return Rect2(base.x - 45, base.y - 80, 90, 80)
		return Rect2(base.x - 39, base.y - 168, 78, 168)

	func weak_point() -> Vector2:
		return base + Vector2(0, -40)

	func think(now: float, _dt: float) -> void:
		var sp := speed()
		match state:
			"idle":
				img.rotation = 0
				img.position = base
				if now > until:
					state = ["aim_throw", "jump", "wobble"][step % 3]
					step += 1
					until = now + 650 * sp
					stomps = 2 if phase2() else 1
			"aim_throw":
				img.rotation = sin(now / 50.0) * 0.04
				look("-hot" if int(now / 90) % 2 else "")
				if now > until:
					look("")
					img.rotation = 0
					state = "throw"
					shots_left = 5 if phase2() else 3
					until = now
			"throw":
				if now > until:
					lob("book", base + Vector2(0, -150), -520, 1.39, 45, { "spin": 7.0, "size": Vector2(22, 18) })
					Sfx.play("swing")
					shots_left -= 1
					until = now + 330 * sp
					if shots_left <= 0:
						state = "idle"
						until = now + 1000 * sp
			"jump":
				# holt Schwung (hoch), dann Stampfer
				look("-hot")
				var t := clampf(1.0 - (until - now) / (650.0 * sp), 0.0, 1.0)
				img.position.y = base.y - sin(t * PI) * 50
				if now > until:
					img.position.y = base.y
					look("")
					_stomp()
					stomps -= 1
					state = "jump" if stomps > 0 else "after_stomp"
					until = now + (1300.0 * sp if stomps > 0 else 1700.0 * sp)
			"after_stomp":
				if now > until:
					state = "idle"
					until = now + 400
			"wobble":
				var k := clampf(1.0 - (until + 650 - now) / (1300.0 * sp), 0.0, 1.0)
				img.rotation = sin(now / 45.0) * (0.04 + 0.1 * k)
				look("-hot" if int(now / 120) % 2 else "")
				if now > until + 650:
					img.rotation = 0
					state = "open"
					_set_open(true)
					Sfx.play("crunch")
					game.shake(200, 0.008)
					for i in 3:
						game.fx.burst(base + Vector2(randf_range(-40, 40), -90 + i * 20), Color("#ffe066"), 6)
					until = now + open_ms * (0.85 if phase2() else 1.0)
			"open":
				if now > until:
					_set_open(false)
					state = "idle"
					until = now + 700
					game.fx.dust(base + Vector2(0, -20), 6)

	## Stampfer: Boden bebt, von der Decke fallen Bücher – eins genau über der Figur, die anderen verteilt.
	func _stomp() -> void:
		Sfx.play("bonk")
		game.shake(220, 0.012)
		game.fx.dust(base + Vector2(-40, 0), 4)
		game.fx.dust(base + Vector2(40, 0), 4)
		for x in Bosses.spots(self, game.player.position.x, 4 if phase2() else 2, 40, 70, 110):
			zone(Rect2(x - 30, base.y - 20, 60, 20), 950 * speed(), 650, "", func(_z): _drop_book(x))

	func _drop_book(x: float) -> void:
		shoot("bigbook", Vector2(x, base.y - 380), Vector2(0, 200), { "gravity": 1600.0, "size": Vector2(36, 24) })

	func on_close() -> void:
		img.rotation = 0


# ====================================================================== Der Beamer (Kapitel 5)

## Hängt an der Decke und schwebt über die Figur. Ablauf: Lichtfleck fegt über den Boden (drüberspringen!)
## → lässt Pixelkäfer fallen → überhitzt, landet und kühlt ab (verwundbar!), dann zieht er sich wieder hoch.
## Phase 2: der Lichtfleck kommt zurück, mehr Käfer, schneller.
class Beamer extends Enemies.Boss:
	var pos: Vector2
	var hang_y := 0.0
	var cable: Line2D
	var cone: Polygon2D
	var beam = null
	var bugs_left := 0

	func _init(g: Game, ground_pos: Vector2) -> void:
		super(g, ground_pos)
		kind = "beamer"
		title = "DER BEAMER"
		phase2_text = "Kein Signal!"
		tex = "beamer"
		hang_y = ground_pos.y - 215  # tief genug, dass er unter den Anzeigen oben zu sehen ist
		harmful = false  # oben an der Decke tut er bei Berührung nichts – gefährlich ist nur die Landung
		pos = Vector2(ground_pos.x, hang_y)
		cable = Line2D.new()
		cable.width = 4
		cable.default_color = Color("#555b66")
		cable.z_index = 6
		g.add_child(cable)
		cone = Polygon2D.new()
		cone.color = Color(1.0, 0.95, 0.6, 0.28)
		cone.z_index = 8
		cone.visible = false
		g.add_child(cone)
		img = Enemies.make_sprite(g, tex, pos, Enemies.S, 7)
		_place()

	func hitbox() -> Rect2:
		return Rect2(pos - Vector2(48, 33), Vector2(96, 66))

	func weak_point() -> Vector2:
		return pos

	## Hängt er gerade oben (dann kann man ihn nicht erreichen)?
	func hanging() -> bool:
		return not (state in ["open", "landing", "aim_land"]) and pos.y < base.y - 150

	func _place() -> void:
		img.position = pos
		cable.points = PackedVector2Array([Vector2(pos.x, base.y - 430), pos + Vector2(0, -30)])

	func think(now: float, dt: float) -> void:
		var sp := speed()
		match state:
			"idle":
				harmful = false
				var tx := clampf(game.player.position.x, left_edge() + 90, right_edge() - 90)
				pos.x = Enemies.approach(pos.x, tx, 80.0 * dt / sp)
				if now > until:
					state = ["aim_beam", "aim_bugs", "aim_land"][step % 3]
					step += 1
					until = now + 650 * sp
			"aim_beam", "aim_bugs":
				look("-hot" if int(now / 90) % 2 else "")
				if now > until:
					look("")
					if state == "aim_beam":
						_beam()
						state = "beaming"
					else:
						bugs_left = 3 if phase2() else 2
						state = "bugs"
					until = now
			"beaming":
				if beam == null:
					state = "idle"
					until = now + 900 * sp
			"bugs":
				if now > until:
					var bug := Bosses.PixelBug.new(game, pos + Vector2(0, 30), base.y)
					game.enemies.append(bug)
					minions.append(bug)
					Sfx.play("rustle")
					bugs_left -= 1
					until = now + 450
					if bugs_left <= 0:
						state = "idle"
						until = now + 1300 * sp
			"aim_land":
				look("-hot" if int(now / 120) % 2 else "")
				if int(now / 140) % 2:
					game.fx.dust(pos + Vector2(randf_range(-30, 30), -30), 1)
				if now > until + 500:
					look("")
					state = "landing"
			"landing":
				harmful = true  # nicht drunter stehen!
				pos.y = Enemies.approach(pos.y, base.y - 33, 650.0 * dt)
				if pos.y >= base.y - 33.5:
					state = "open"
					_set_open(true)
					Sfx.play("land")
					game.shake(200, 0.01)
					game.fx.dust(pos + Vector2(0, 33), 6)
					game.fx.text(pos + Vector2(0, -80), "ABKÜHLEN …", Color("#9be7ff"))
					until = now + open_ms * (0.85 if phase2() else 1.0)
			"open":
				if now > until:
					_set_open(false)
					harmful = false
					state = "rising"
			"rising":
				harmful = false
				pos.y = Enemies.approach(pos.y, hang_y, 420.0 * dt)
				if pos.y <= hang_y + 0.5:
					state = "idle"
					until = now + 700
		_place()

	## Lichtfleck startet an der Wand, die von der Figur weiter weg ist, und fegt durch die ganze Arena
	func _beam() -> void:
		var from_right := game.player.position.x < (left_edge() + right_edge()) / 2
		var x := right_edge() - 10 if from_right else left_edge() + 10
		var dir := -1.0 if from_right else 1.0
		beam = shoot("beamspot", Vector2(x, base.y - 12), Vector2(dir * (360.0 if phase2() else 300.0), 0),
			{ "ground": true, "pierce": true, "returns": 1 if phase2() else 0, "size": Vector2(44, 24) })
		Sfx.play("blow")

	func on_shots_moved() -> void:
		if beam == null:
			return
		if not shots.has(beam):
			beam = null
			cone.visible = false
			return
		var lens := pos + Vector2(-19, -2)
		var spot: Vector2 = beam["pos"]
		cone.polygon = PackedVector2Array([lens + Vector2(-8, 0), lens + Vector2(8, 0), spot + Vector2(24, 10), spot + Vector2(-24, 10)])
		cone.visible = true

	func on_clear() -> void:
		beam = null
		if cone:
			cone.visible = false

	func on_close() -> void:
		harmful = false
		state = "rising"

	func on_reset() -> void:
		pos = Vector2(base.x, hang_y)
		harmful = false
		_place()

	func on_die(dir: int) -> void:
		super(dir)
		cable.queue_free()
		cone.queue_free()


## Kleiner Käfer, den der Beamer fallen lässt: krabbelt zur Figur. Draufspringen oder zuschlagen.
class PixelBug extends Enemies.Enemy:
	var pos: Vector2
	var vy := 0.0
	var floor_y := 0.0
	var falling := true
	var img: Sprite2D

	func _init(g: Game, from: Vector2, ground_y: float) -> void:
		super(g)
		kind = "bug"
		hp = 1
		stompable = true
		reward = 1
		pos = from
		floor_y = ground_y
		img = Enemies.make_sprite(g, "bug-0", from, 3.0, 9)

	func tick(now: float, dt: float) -> void:
		if not alive:
			return
		if falling:
			vy += 1200 * dt
			pos.y += vy * dt
			if pos.y >= floor_y - 9:
				pos.y = floor_y - 9
				falling = false
		else:
			var dx := game.player.position.x - pos.x
			if absf(dx) > 4:
				pos.x += signf(dx) * 95.0 * dt
				img.flip_h = dx < 0
			img.texture = Art.tex("bug-%d" % (int(now / 120) % 2))
		img.position = pos

	func hitbox() -> Rect2:
		return Rect2(pos - Vector2(12, 9), Vector2(24, 18)) if alive else Rect2()

	func on_die(_dir: int) -> void:
		game.fx.burst(pos, Color("#3ddc84"), 6)
		img.queue_free()

	func remove() -> void:
		alive = false
		if is_instance_valid(img):
			img.queue_free()


# ====================================================================== Die Kaffeemaschine (Kapitel 6)

## Ablauf: spuckt heiße Kaffeetropfen → Dampfsäulen schießen aus dem Boden (der Boden blinkt vorher rot,
## eine Säule immer unter der Figur) → „Wasser leer!“: Deckel auf (verwundbar!).
## Phase 2: mehr Tropfen, zweite Dampfrunde, schneller.
class CoffeeMachine extends Enemies.Boss:
	var shots_left := 0
	var rounds := 0

	func _init(g: Game, ground_pos: Vector2) -> void:
		super(g, ground_pos)
		kind = "coffee"
		title = "DIE KAFFEEMASCHINE"
		phase2_text = "Entkalken!"
		open_cue = "refill"
		tex = "coffee"
		img = Enemies.make_standing(g, tex, ground_pos, Enemies.S, 7)

	func hitbox() -> Rect2:
		return Rect2(base.x - 45, base.y - 120, 90, 120)

	func weak_point() -> Vector2:
		return base + Vector2(0, -40)

	func think(now: float, _dt: float) -> void:
		var sp := speed()
		match state:
			"idle":
				img.position.x = base.x
				if now > until:
					state = ["aim_drops", "aim_steam", "refill"][step % 3]
					step += 1
					until = now + 650 * sp
					rounds = 2 if phase2() else 1
			"aim_drops":
				look("-hot" if int(now / 90) % 2 else "")
				if now > until:
					look("")
					state = "drops"
					shots_left = 6 if phase2() else 4
					until = now
			"drops":
				if now > until:
					lob("drop", base + Vector2(-4, -60), -600, 1.5, 70, { "size": Vector2(14, 16) })
					Sfx.play("flame")
					shots_left -= 1
					until = now + 230 * sp
					if shots_left <= 0:
						state = "idle"
						until = now + 1000 * sp
			"aim_steam":
				look("-hot" if int(now / 90) % 2 else "")
				img.position.x = base.x + sin(now / 20.0) * 1.5
				if now > until:
					look("")
					img.position.x = base.x
					_steam()
					rounds -= 1
					state = "steaming"
					until = now + 2000 * sp
			"steaming":
				for z in zones:
					if now < z["warn_until"] and int(now / 140) % 2:
						game.fx.dust(Vector2((z["rect"] as Rect2).get_center().x, base.y), 1)
				if now > until:
					if rounds > 0:
						state = "aim_steam"
						until = now + 400
					else:
						state = "idle"
						until = now + 600
			"refill":
				img.position.x = base.x + sin(now / 14.0) * 2.0
				look("-hot" if int(now / 140) % 2 else "")
				if now > until + 600:
					img.position.x = base.x
					state = "open"
					_set_open(true)
					Sfx.play("land")
					game.fx.text(base + Vector2(0, -150), "WASSER LEER!", Color("#9be7ff"))
					until = now + open_ms * (0.85 if phase2() else 1.0)
			"open":
				if now > until:
					_set_open(false)
					state = "idle"
					until = now + 600

	## Dampfsäulen: eine unter der Figur, die anderen verteilt (nicht direkt am Automaten)
	func _steam() -> void:
		Sfx.play("blow")
		for x in Bosses.spots(self, game.player.position.x, 3 if phase2() else 2, 30, 80, 120):
			zone(Rect2(x - 25, base.y - 190, 50, 190), 1000 * speed(), 900, "steam")


# ====================================================================== Hilfen

## Stellen für Bodengefahren: zuerst unter der Figur, dazu `extra` zufällige, mit Abstand zueinander
## und nicht direkt am Boss.
static func spots(b: Enemies.Boss, player_x: float, extra: int, margin: float, keep_from_boss: float, gap: float) -> Array[float]:
	var lo := b.left_edge() + margin
	var hi := b.right_edge() - margin
	var xs: Array[float] = [clampf(player_x, lo, hi)]
	var tries := 0
	while xs.size() < extra + 1 and tries < 60:
		tries += 1
		var x := randf_range(lo, hi)
		if absf(x - b.base.x) < keep_from_boss:
			continue
		var ok := true
		for o in xs:
			if absf(o - x) < gap:
				ok = false
		if ok:
			xs.append(x)
	return xs
