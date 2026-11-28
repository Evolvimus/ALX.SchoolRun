class_name Bot
extends RefCounted
## Einfacher Testbot (Startoption --bot): läuft nach rechts, springt über Lücken und Hindernisse,
## schlägt nach Gegnern, klettert Sprossenwände hoch, fährt mit Rollwagen und Aufzügen
## und wartet bei Brennern, Magneten und Bällen. Er prüft, ob ein Level lösbar ist.

var hold_until := 0.0
var stuck_x := 0.0
var stuck_since := 0.0
var escape_dir := 0.0


func controls(g: Game, now: float) -> Dictionary:
	var p := g.player
	var r := p.rect()
	var c := { "left": false, "right": true, "jump": false, "attack": false, "up": false, "down": false }
	var ground := p.on_ground()
	var want_jump := false
	var feet := r.end.y - 6

	# Bosskampf und Arena haben eigene Regeln
	if g.boss and g.boss.awake and g.boss.alive:
		if g.boss is Enemies.Copier:
			return _fight_boss(g, now, c)
		return _fight_big(g, now, c)
	var arena := g.active_arena()
	if not arena.is_empty():
		return _fight_arena(g, now, c, arena)

	# Sprossenwand: hochklettern, wenn rechts eine Wand ist
	var wall_ahead := g.solid_at(r.end.x + 14, feet) or g.solid_at(r.end.x + 14, r.position.y + 10) or g.crate_at(r.end.x + 14, feet)
	if p.climbing or ((g.ladder_at(p.position) or g.ladder_at(Vector2(p.position.x, feet))) and wall_ahead):
		c["up"] = true
		c["right"] = false
		stuck_since = now
		return c

	for e in g.enemies:
		if not e.alive:
			continue
		if e is Enemies.Burner:
			var dx: float = e.x - p.position.x
			if dx > 0 and dx < 105 and e.safe_for(now) < 650:
				c["right"] = false
			continue
		if e is Enemies.Magnet:
			var dx: float = e.center.x - p.position.x
			if ground and dx > 60 and dx < 300 and not (e.mode(now) > 0 and e.remaining(now) > 1500):
				c["right"] = false
			continue
		if e is Enemies.Bookworm:
			var h = e.active_hole()
			if h != null and absf(h.y - r.end.y) < 60 and h.x - p.position.x > 30 and h.x - p.position.x < 95 and not e.hitbox().has_area():
				c["right"] = false  # vor dem raschelnden Loch warten
		var hb: Rect2 = e.hitbox()
		if not hb.has_area():
			continue
		var dx := hb.get_center().x - p.position.x
		var dy := hb.get_center().y - p.position.y
		var reach := 135.0 if e is Enemies.PaperPlane else 88.0
		if e.hittable and dx > -20 and dx < reach and absf(dy) < 70:
			c["attack"] = int(now / 70) % 2 == 0
		if e is Enemies.Ball and ground and dx > 20 and dx < 125 and not (e.vy < 0 and hb.end.y < r.position.y - 20):
			c["right"] = false  # warten, bis der Ball wieder hochsteigt

	if ground:
		var on_mover := p.floor_node is AnimatableBody2D
		var floor_ahead := g.solid_at(r.get_center().x + 10, r.end.y + 10) or _mover_at(g, r.get_center().x + 10, r.end.y + 6)
		# gerade von einem Wagen auf festen Boden gestiegen (unter der Mitte noch Lücke, vorne schon Boden)
		if not g.solid_at(r.get_center().x, r.end.y + 10) and g.solid_at(r.end.x + 8, r.end.y + 10):
			floor_ahead = true
		var lift_m := _mover_of(g, p.floor_node)
		if on_mover and not lift_m.is_empty() and lift_m["axis"] == Vector2.UP:
			# Aufzug: mittig stehen bleiben, oben angekommen nach rechts auf den Sims springen
			var center: float = (p.floor_node as Node2D).position.x
			if g.mover_phase(lift_m)[0] > 0.99:
				want_jump = true
			else:
				c["right"] = p.position.x < center - 12
				c["left"] = p.position.x > center + 12
		elif on_mover:
			# zum rechten Rand des Wagens gehen und absteigen, sobald vorne fester Boden auf gleicher Höhe ist
			var edge: float = (p.floor_node as Node2D).position.x + 45
			if r.end.x > edge - 6 and not (g.solid_at(r.end.x + 12, r.end.y + 10) or g.solid_at(r.end.x + 12, r.end.y + 30)):
				c["right"] = false
		else:
			var lift := _lift_ahead(g, r)
			if not lift.is_empty():
				if not lift["here"]:
					c["right"] = false
				elif lift["dx"] < 22 and now > hold_until + 60:
					hold_until = now + 90  # kurzer Hüpfer auf den Aufzug, solange er unten steht
			elif g.solid_at(r.end.x + 14, feet) or g.crate_at(r.end.x + 14, feet) or g.door_at(r.end.x + 14, feet):
				want_jump = true  # Wand
			if not floor_ahead:
				# Abgrund: Gibt es hier einen Rollwagen oder Aufzug? Dann warten, bis er da ist, und draufgehen.
				var ride := _mover_ahead(g, r)
				if ride.is_empty():
					want_jump = true
				elif not ride["here"]:
					c["right"] = false
			for s in g.spikes:
				if s.position.x - r.end.x < 34 and s.end.x > r.position.x and absf(s.end.y - r.end.y) < 40:
					want_jump = true
		if absf(p.position.x - stuck_x) > 8:
			stuck_x = p.position.x
			stuck_since = now
		elif c["right"] and now - stuck_since > 2500:
			want_jump = true
			c["attack"] = true
			stuck_since = now
	elif not p.climbing:
		# in der Luft über einem Aufzug: zur Mitte steuern
		for m in g.movers:
			if m["axis"] == Vector2.UP:
				var pos: Vector2 = (m["body"] as Node2D).position
				if absf(pos.x - p.position.x) < 70 and pos.y > r.end.y - 10 and pos.y - r.end.y < 160 and g.mover_phase(m)[0] < 0.5:
					c["right"] = p.position.x < pos.x - 10
					c["left"] = p.position.x > pos.x + 10
	if not c["right"]:
		stuck_since = now
		want_jump = false
	if want_jump and now > hold_until + 60:
		hold_until = now + 420
	c["jump"] = now < hold_until
	return c


func _mover_of(g: Game, body: Node) -> Dictionary:
	for m in g.movers:
		if m["body"] == body:
			return m
	return {}


## Steht an dieser Stelle gerade ein Rollwagen/Aufzug?
func _mover_at(g: Game, x: float, y: float) -> bool:
	for m in g.movers:
		var pos: Vector2 = (m["body"] as Node2D).position
		if absf(pos.x - x) < 45 and absf(pos.y - y) < 14:
			return true
	return false


## Aufzug, der direkt vor der Figur auf dem Boden steht: {} oder { here = steht unten und bleibt noch kurz }
func _lift_ahead(g: Game, r: Rect2) -> Dictionary:
	for m in g.movers:
		if m["axis"] != Vector2.UP:
			continue
		var origin: Vector2 = m["origin"]
		var dx := (origin.x - 45) - r.end.x
		if dx > -10 and dx < 70 and absf(origin.y + 9 - r.end.y) < 12:
			return { "here": g.mover_phase(m)[1] > 650, "dx": dx }
	return {}


## Arena: zum nächsten Gegner laufen und zuschlagen
func _fight_arena(g: Game, now: float, c: Dictionary, arena: Dictionary) -> Dictionary:
	var p := g.player
	var target = null
	var best := INF
	for e in arena["spawned"]:
		if e.alive:
			var d := absf(e.hitbox().get_center().x - p.position.x)
			if d < best:
				best = d
				target = e
	c["right"] = false
	if target == null:
		return c
	var dx: float = target.hitbox().get_center().x - p.position.x
	if absf(dx) > 50:
		c["right"] = dx > 0
		c["left"] = dx < 0
	elif signf(dx) != p.facing and absf(dx) > 8:
		c["right"] = dx > 0
		c["left"] = dx < 0
	if absf(dx) < 85 and signf(dx) == p.facing:
		c["attack"] = int(now / 70) % 2 == 0
	return c


## Boss: Abstand halten, Papierwellen überspringen, bei offenem Deckel hinlaufen und zuschlagen
func _fight_boss(g: Game, now: float, c: Dictionary) -> Dictionary:
	var p := g.player
	var b: Enemies.Copier = g.boss
	var dx := b.base.x - p.position.x
	c["right"] = false
	if b.state == "open" and b.open_left() > 380:
		if absf(dx) > 70:
			c["right"] = dx > 0
			c["left"] = dx < 0
		elif signf(dx) != p.facing:
			c["right"] = dx > 0
			c["left"] = dx < 0
		c["attack"] = int(now / 70) % 2 == 0
	else:
		# auf ca. 260 px Abstand gehen (auf der Seite, auf der man gerade steht)
		var side := -1.0 if dx > 0 else 1.0
		var want: float = b.base.x + side * 260
		if absf(want - p.position.x) > 30:
			c["right"] = want > p.position.x
			c["left"] = want < p.position.x
	# fallenden Blättern ausweichen (vom Boss weg)
	for sh in b.sheets:
		var sx: float = sh["pos"].x + sh["vel"].x * 0.25
		if sh["vel"].y > -200 and absf(sx - p.position.x) < 60 and sh["pos"].y < p.position.y:
			var away := -1.0 if dx > 0 else 1.0
			c["right"] = away > 0
			c["left"] = away < 0
	for w in b.waves:
		var wd: float = w["x"] - p.position.x
		if signf(wd) == -signf(w["dir"]) and absf(wd) < 130 and p.on_ground():
			c["jump"] = true
			hold_until = now + 420
	if now < hold_until:
		c["jump"] = true
	return c


## Bosse der Kapitel 3–6 (Enemies.Boss mit shots/zones/minions):
## Abstand halten, rote Bodenstellen verlassen, fallenden Geschossen ausweichen, Bodengeschosse überspringen,
## Käfer erschlagen und in der offenen Phase hinlaufen und zuschlagen.
func _fight_big(g: Game, now: float, c: Dictionary) -> Dictionary:
	var p := g.player
	var b: Enemies.Boss = g.boss
	var px := p.position.x
	var w := b.weak_point()
	var dx := w.x - px
	var lo := b.left_edge() + 40
	var hi := b.right_edge() - 40
	c["right"] = false
	var target := px
	var attack := false
	var hanging: bool = b is Bosses.Beamer and (b as Bosses.Beamer).hanging()
	var turn := 0.0
	if b.is_open() and b.open_left() > 450:
		if absf(dx) > 82:
			target = w.x - signf(dx) * 74
		attack = absf(dx) < 100
	elif hanging:
		# unter dem Beamer ist es sicher, solange er oben hängt – seitlich warten (auf der Seite mit Platz)
		var side := 1.0 if px > w.x else -1.0
		if w.x + side * 140 < lo or w.x + side * 140 > hi:
			side = -side
		target = clampf(w.x + side * 140, lo, hi)
	else:
		var side := -1.0 if dx > 0 else 1.0
		# kündigt der Boss seine offene Phase an, schon mal näher herangehen
		target = w.x + side * (125.0 if b.opening_soon() else 250.0)
		if target < lo or target > hi:
			target = clampf(target, lo, hi)
	# Käfer in der Nähe: hinwenden und zuschlagen
	for m in b.minions:
		if not m.alive:
			continue
		var h: Rect2 = m.hitbox()
		var mdx := h.get_center().x - px
		if h.has_area() and absf(mdx) < 130 and absf(h.get_center().y - p.position.y) < 80:
			target = px
			if signf(mdx) != p.facing:
				turn = signf(mdx)
			if absf(mdx) < 85:
				c["attack"] = int(now / 70) % 2 == 0
	# Rote Bodenstellen: raus, bzw. nicht hineinlaufen
	var in_zone := _in_zone(b, px)
	var jump_zone := false
	if in_zone:
		target = _safe_x(b, px, lo, hi)
		escape_dir = signf(target - px)
	else:
		escape_dir = 0.0
		if absf(target - px) > 12 and _in_zone(b, px + signf(target - px) * 36):
			# flache Pfützen überspringen, vor allem anderen (Schatten, Dampf) warten
			if _low_zone_ahead(b, px, signf(target - px)) and p.on_ground():
				jump_zone = true
			else:
				target = px
	# Fallenden Geschossen ausweichen: Landepunkt auf Fußhöhe vorhersagen
	var spans: Array = []  # [von, bis] – dort schlägt bald etwas auf (inkl. Abpraller)
	var fleeing := false
	for s in b.shots:
		if s["ground"]:
			continue
		var span := _shot_span(b, s, p)
		if span.is_empty():
			continue
		var x0: float = span[1]
		var x1: float = span[2]
		if _in_zone(b, (x0 + x1) / 2) and x1 - x0 < 10:
			continue  # landet in einem roten Schatten – dem weicht die Zonen-Regel schon aus
		if span[0] < 1.4:
			spans.append([x0, x1])
		if in_zone or span[0] > 0.9 or px < x0 - 60 or px > x1 + 60:
			continue
		# raus aus dem Bereich: zur näheren Seite, die frei ist (nicht in den geschlossenen Boss)
		var best := INF
		var to := px
		for cand in [x0 - 75, x1 + 75]:
			var cx: float = clampf(cand, lo, hi)
			if cx > x0 - 60 and cx < x1 + 60:
				continue
			if _in_zone(b, cx) or (not b.is_open() and not hanging and absf(cx - b.base.x) < 150):
				continue
			if absf(cx - px) < best:
				best = absf(cx - px)
				to = cx
		if best < INF:
			target = to
			fleeing = true
	# nicht in einen Bereich hineinlaufen, in dem gleich etwas aufschlägt
	if not fleeing and absf(target - px) > 10:
		var step := px + signf(target - px) * 30
		for sp in spans:
			if step > sp[0] - 65 and step < sp[1] + 65 and not (px > sp[0] - 65 and px < sp[1] + 65):
				target = px
	if absf(target - px) > 10:
		c["right"] = target > px
		c["left"] = target < px
	elif turn != 0.0:
		c["right"] = turn > 0
		c["left"] = turn < 0
	elif attack and signf(dx) != p.facing and absf(dx) > 6:
		c["right"] = dx > 0
		c["left"] = dx < 0
	if attack:
		c["attack"] = int(now / 70) % 2 == 0
	if jump_zone and now > hold_until + 60:
		hold_until = now + 420
	# Bodengeschosse (Tabletts, Lichtfleck) überspringen
	for s in b.shots:
		if not s["ground"]:
			continue
		var sd: float = s["pos"].x - px
		if signf(sd) == -signf(s["vel"].x) and absf(sd) < absf(s["vel"].x) * 0.42 + 25 and p.on_ground():
			hold_until = now + 420
	c["jump"] = now < hold_until
	return c


## Wo ein Geschoss in Körperhöhe ankommt: [Zeit bis dahin, x von, x bis]. Bei Geschossen, die noch einmal
## abprallen, umfasst der Bereich den ganzen flachen Abpraller-Bogen. [] = trifft nicht mehr.
func _shot_span(b: Enemies.Boss, s: Dictionary, p: Player) -> Array:
	var pos: Vector2 = s["pos"]
	var vel: Vector2 = s["vel"]
	var gr: float = s["gravity"]
	var size: Vector2 = s["size"]
	var floor_y := b.base.y - size.y / 2
	var head := p.position.y - 50
	if pos.y > floor_y:
		return []
	# Zeit bis Kopfhöhe (bzw. jetzt, wenn schon darunter) und bis zum Boden
	var dy_floor := floor_y - pos.y
	var t_floor := (-vel.y + sqrt(maxf(0.0, vel.y * vel.y + 2 * gr * dy_floor))) / gr
	var t_head := 0.0
	if pos.y < head:
		var dh := head - pos.y
		var disc := vel.y * vel.y + 2 * gr * dh
		t_head = (-vel.y + sqrt(maxf(0.0, disc))) / gr if disc >= 0 else t_floor
	var xa := pos.x + vel.x * t_head
	var xb := pos.x + vel.x * t_floor
	if int(s["bounces"]) > 0:
		var vy_land := absf(vel.y + gr * t_floor) * 0.5
		var t2 := 2.0 * vy_land / gr
		xb += vel.x * 0.75 * t2
	return [t_head, minf(xa, xb) - 9, maxf(xa, xb) + 9]


## Liegt in Laufrichtung nur eine flache Gefahr (Pfütze), die man überspringen kann – und dahinter Platz?
func _low_zone_ahead(b: Enemies.Boss, px: float, dir: float) -> bool:
	var ahead := px + dir * 36
	for z in b.zones:
		var r: Rect2 = z["rect"]
		if ahead > r.position.x - 24 and ahead < r.end.x + 24:
			if r.size.y > 30:
				return false
			var land := (r.end.x + 60) if dir > 0 else (r.position.x - 60)
			if _in_zone(b, land):
				return false
	return true


func _in_zone(b: Enemies.Boss, x: float) -> bool:
	for z in b.zones:
		var r: Rect2 = z["rect"]
		if x > r.position.x - 24 and x < r.end.x + 24:
			return true
	return false


## Nächste Stelle ohne rote Bodenfläche (nicht im geschlossenen Boss). Die einmal gewählte Fluchtrichtung
## wird beibehalten, solange es in ihr in der Nähe eine sichere Stelle gibt (sonst pendelt die Figur).
func _safe_x(b: Enemies.Boss, px: float, lo: float, hi: float) -> float:
	for d in range(15, 420, 15):
		var order: Array = [px - d, px + d]
		if escape_dir > 0:
			order = [px + d, px - d]
		if escape_dir != 0.0 and d <= 150:
			order = [px + escape_dir * d]
		for x in order:
			if x < lo or x > hi or _in_zone(b, x):
				continue
			if not b.is_open() and not (b is Bosses.Beamer):
				# nicht durch den (gefährlichen) Boss hindurch
				if absf(x - b.base.x) < 75 or signf(x - b.base.x) != signf(px - b.base.x):
					continue
			return x
	return px


## Sucht einen Rollwagen/Aufzug, dessen Strecke direkt vor der Figur beginnt.
## Ergebnis: {} (keiner) oder { here = true/false } (steht er gerade bündig an der Kante?)
func _mover_ahead(g: Game, r: Rect2) -> Dictionary:
	for m in g.movers:
		if m["axis"] == Vector2.UP:
			continue
		var origin: Vector2 = m["origin"]
		var start_left := origin.x - 45
		if start_left - r.end.x > 60 or start_left - r.end.x < -50 or absf(origin.y - 9 - r.end.y) > 30:
			continue
		return { "here": g.mover_phase(m)[1] > 350 }  # steht am Start und bleibt noch kurz
	return {}
