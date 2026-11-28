class_name Bestiary
extends RefCounted
## Gegner-Lexikon: Infos zu allen Gegnern. Die Reihenfolge ist die Reihenfolge im Lexikon.

const LIST := [
	{ "id": "mouse", "name": "Staubmaus", "where": "Klassenzimmer, Turnhalle", "icon": "mouse-0", "defeatable": true,
		"behavior": "Huscht unter den Bänken umher. Kommst du nah, zeigt sie ein „!“ und flitzt los.",
		"tip": "Draufspringen oder zuschlagen." },
	{ "id": "plane", "name": "Papierflieger", "where": "Klassenzimmer", "icon": "plane", "defeatable": true,
		"behavior": "Fliegen zu dritt in Formation quer durch den Raum.",
		"tip": "Lücke abpassen oder zu Papierknäueln schlagen." },
	{ "id": "worm", "name": "Bücherwurm", "where": "Klassenzimmer, Physikraum", "icon": "worm", "defeatable": true,
		"behavior": "Frisst sich durch Regale. Erst raschelt es, dann taucht er aus einem der Löcher auf.",
		"tip": "Auf das Rascheln achten. Zwei Lineal-Hiebe, solange er draußen ist." },
	{ "id": "caterpillar", "name": "Raupe", "where": "Alle Level", "icon": "cat-0", "defeatable": true,
		"behavior": "Sitzt auf einem großen Ginkgoblatt und frisst es auf, sobald du in die Nähe kommst.",
		"tip": "Schnell sein! Je früher du sie erwischst, desto mehr vom Blatt bleibt übrig (bis zu 5)." },
	{ "id": "ball", "name": "Basketball", "where": "Turnhalle", "icon": "ball", "defeatable": false,
		"behavior": "Springt unermüdlich im festen Takt auf und ab.",
		"tip": "Unten durchlaufen, wenn er oben ist, oder von oben als Sprungbrett nutzen." },
	{ "id": "blower", "name": "Laubbläser", "where": "Turnhalle", "icon": "blower-0", "defeatable": true,
		"behavior": "Bläst im Takt und schiebt dich weg. Vor dem Anspringen ruckelt er kurz.",
		"tip": "Die Pause abwarten, dann zuschlagen (Lineal: zweimal)." },
	{ "id": "magnet", "name": "Magnet", "where": "Physikraum", "icon": "magnet", "defeatable": false,
		"behavior": "Zieht dich an (blaue Ringe) und stößt dich ab (rote Ringe).",
		"tip": "Bei Blau springen, dann trägt er dich über Lücken." },
	{ "id": "copier", "name": "Der Kopierer", "where": "Boss · Kapitel 1", "icon": "copier", "defeatable": true,
		"behavior": "Wirft Papierblätter, schickt Papierwellen über den Boden und überhitzt dann. Ab halber Energie wird er schneller.",
		"tip": "Wellen überspringen. Wenn der Deckel aufgeht und es grell leuchtet: draufspringen oder zuschlagen!" },
	{ "id": "burner", "name": "Bunsenbrenner", "where": "Physikraum", "icon": "burner", "defeatable": false,
		"behavior": "Aus, dann eine kleine Zündflamme, dann eine hohe Stichflamme.",
		"tip": "Sobald die Flamme ausgeht, vorbeilaufen." },
	{ "id": "automat", "name": "Der Essensautomat", "where": "Boss · Kapitel 3", "icon": "automat", "defeatable": true,
		"behavior": "Wirft Puddings, die einmal aufhüpfen und eine heiße Soßenpfütze hinterlassen, und lässt Tabletts über den Boden schlittern.",
		"tip": "Tabletts überspringen, Pfützen meiden. Klemmt er („Bitte warten …“), geht die Klappe auf: zuschlagen!" },
	{ "id": "tower", "name": "Der Bücherturm", "where": "Boss · Kapitel 4", "icon": "tower", "defeatable": true,
		"behavior": "Wirft Bücher und stampft, dann fallen Bücher von der Decke. Rote Schatten am Boden zeigen, wo.",
		"tip": "Raus aus den roten Schatten! Wenn er wackelt und einstürzt, ist er verwundbar." },
	{ "id": "beamer", "name": "Der Beamer", "where": "Boss · Kapitel 5", "icon": "beamer", "defeatable": true,
		"behavior": "Hängt an der Decke, fegt mit einem Lichtfleck über den Boden und lässt Pixelkäfer fallen. Überhitzt er, landet er zum Abkühlen.",
		"tip": "Über den Lichtfleck springen. Gelandet ist er verwundbar – nur nicht drunter stehen, wenn er runterkommt!" },
	{ "id": "bug", "name": "Pixelkäfer", "where": "Computerraum", "icon": "bug-0", "defeatable": true,
		"behavior": "Fällt aus dem Beamer und krabbelt stur auf dich zu.",
		"tip": "Ein Hieb oder Draufspringen genügt." },
	{ "id": "coffee", "name": "Die Kaffeemaschine", "where": "Boss · Kapitel 6", "icon": "coffee", "defeatable": true,
		"behavior": "Spuckt heiße Kaffeetropfen und lässt Dampfsäulen aus dem Boden schießen. Wo der Boden rot blinkt, kommt gleich Dampf.",
		"tip": "Weg von den blinkenden Stellen. Ist das Wasser leer, geht der Deckel auf: zuschlagen!" },
]


static func find(id: String) -> Dictionary:
	for b in LIST:
		if b["id"] == id:
			return b
	return {}
