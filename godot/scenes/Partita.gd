extends Node
## Tavolo di gioco: tabellone 3D con pedine, schede dei combattenti, mano di carte
## e risoluzione guidata. Funziona con mouse e con il tocco (iPad).

const CARTA_MANO := Vector2(150, 209)
const CARTA_TAV := Vector2(128, 178)

var g: Game
var bot: Bot
var sincro: Sincro = null
var tel: Telefoni = null       ## partita con gli smartphone
var tel_pan: PanelContainer = null
var n_richiesta := 0
var io := 0
var req: Dictionary = {}

# mondo 3D
var mondo: Node3D
var perno: Node3D
var cam: Camera3D
var yaw := 0.0
var pitch := 1.02
var dist := 13.0
var celle_mat: Dictionary = {}
var pedine: Array = []
var terreni_3d: Array = []
var terreni_nodi: Dictionary = {}   ## cella del pezzo -> nodi 3D
var trappole_3d: Dictionary = {}    ## cella -> segnalino (shuriken)
var evid: Dictionary = {}      ## cella -> colore (opzioni)
var lampi: Dictionary = {}     ## cella -> colore (attacchi/blocchi)
var opz_celle: Dictionary = {} ## cella -> Array di [orientamento, indice opzione]
var sel_cella = null
var sel_k := 0

# hud
var hud: Control
var schede: Array = []
var lbl_turno: Label
var lbl_banner: Label
var cronaca: RichTextLabel
var pan_cronaca: PanelContainer
var lbl_richiesta: Label
var box_bottoni: HFlowContainer
var box_mano: HBoxContainer
var pan_richiesta: PanelContainer
var anteprima: PanelContainer
var ant_img: TextureRect
var ant_txt: RichTextLabel
var ant_azione: Button
var ant_idx := -1
var fine_pan: PanelContainer
var b_menu: Button
var b_rivincita: Button
var tex_cache: Dictionary = {}

# input
var tocchi: Dictionary = {}
var tap_inizio := Vector2.ZERO
var tap_mosso := false
var mouse_sx := false
var mouse_dx := false
var mouse_mosso := false
var cam_toccata := false
var vista_base: Array = []
var segui_n := 0
var tw_cam: Tween


func _ready() -> void:
	_mondo()
	_hud()
	_nuova()


# ─────────────────────────── Partita ───────────────────────────

func _nuova() -> void:
	g = Game.new()
	var mio: String = Sessione.setup.get("io", "warrior")
	var suo: String = Sessione.setup.get("avv", "ronin")
	if suo == mio:
		suo = "ronin" if mio != "ronin" else "warrior"
	io = 0
	bot = Bot.new(1, randi())
	var online: bool = Sessione.setup.get("modo", "solo") == "online"
	if not online:
		g.ask.connect(_su_richiesta)
	g.logged.connect(_su_log)
	g.event.connect(_su_evento)
	g.ritmo = _ritmo
	cronaca.text = ""
	fine_pan.visible = false
	for p in pedine:
		p.queue_free()
	pedine = []
	for t in terreni_3d:
		if is_instance_valid(t):
			t.queue_free()
	terreni_3d = []
	terreni_nodi = {}
	for c in trappole_3d:
		trappole_3d[c].queue_free()
	trappole_3d = {}
	var con_tel: bool = Sessione.setup.get("modo", "solo") == "telefoni"
	var solo: bool = Sessione.setup.get("modo", "solo") == "solo" or (con_tel and Sessione.setup.get("tel_solo", false))
	if con_tel and tel == null:
		await _prepara_telefoni(mio, suo, solo)
		if tel == null:
			return
	if online:
		var pt: Dictionary = Sessione.setup.partita
		io = int(Sessione.setup.posto)
		var mz: Array = pt.get("mazzi", [{}, {}])
		g.prepara({"seed": int(pt.seed), "terreno": pt.get("terreno", "nessuno"),
			"players": [{"char": pt.pers[0], "mazzo": mz[0]}, {"char": pt.pers[1], "mazzo": mz[1]}]})
		sincro = Sincro.new()
		sincro.rete = Sessione.rete
		sincro.codice = Sessione.setup.codice
		sincro.posto = io
		add_child(sincro)
		lbl_richiesta.text = "Collegamento alla stanza %s…" % sincro.codice
		await sincro.avvia(g)
		sincro.tocca_a_me.connect(func(r):
			req = r
			_mostra_richiesta())
		sincro.attesa.connect(func(t):
			lbl_richiesta.text = t
			_aggiorna())
	elif Sessione.setup.get("modo", "") == "campagna":
		var cs := Campagna.setup_partita(Sessione.setup.scenario, Campagna.carica(), Sessione.setup.get("strada", ""))
		Sessione.setup["mazzo_dopo"] = cs.mazzo_dopo
		g.prepara(cs)
		_segni_scenario()
	else:
		g.prepara({"seed": randi(), "terreno": Sessione.setup.get("terreno", "nessuno"),
			"players": [{"char": mio, "mazzo": Mazzi.in_uso(mio)},
			{"char": suo, "solo": solo, "incubo": Sessione.setup.get("incubo", false)}]})
	for i in g.F.size():
		pedine.append(_crea_pedina(i))
	if tel != null:
		tel.g = g
		tel.richieste.clear()
		g.event.connect(func(_e): tel.pubblica())
		if not tel.anteprima.is_connected(_anteprima_telefono):
			tel.anteprima.connect(_anteprima_telefono)
		box_mano.visible = false
		tel.pubblica()
	_aggiorna()
	_partita()


## Crea la stanza, mostra i QR code e aspetta che i telefoni entrino.
func _prepara_telefoni(mio: String, suo: String, solo: bool) -> void:
	tel = Telefoni.new()
	add_child(tel)
	tel.posti_necessari = 1 if solo else 2
	tel_pan = PanelContainer.new()
	tel_pan.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	tel_pan.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tel_pan.grow_vertical = Control.GROW_DIRECTION_BOTH
	hud.add_child(tel_pan)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	tel_pan.add_child(v)
	var tit := Tema.etichetta("Partita con gli smartphone", 28, Tema.VERMIGLIO, true)
	tit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tit)
	var st := Tema.etichetta("Creo la stanza…", 19)
	st.custom_minimum_size = Vector2(560, 0)
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(st)
	var celle: Array = []
	if true:
		for c in Carte.db().maps.villaggio.cells:
			var a := Hex.da_offset(int(c[0]), int(c[1]))
			celle.append([a.x, a.y])
	var ok := await tel.crea({"t": "tel", "np": tel.posti_necessari, "pers": [mio, suo], "celle": celle})
	if not ok:
		st.text = "Non riesco a creare la stanza. " + tel.rete.last_error
		var bm := Tema.bottone("Menu", 120)
		bm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		bm.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/Menu.tscn"))
		v.add_child(bm)
		tel = null
		return
	st.text = "Inquadrate il QR code con la fotocamera del telefono (oppure aprite %s e scrivete il codice %s)." % [Telefoni.PAGINA.replace("https://", ""), tel.codice]
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 30)
	v.add_child(h)
	var etich: Array = []
	var pers := [mio, suo]
	for i in tel.posti_necessari:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 6)
		h.add_child(col)
		var l := Tema.etichetta("Giocatore %d: %s" % [i + 1, Carte.db().characters[pers[i]].name], 20, Tema.GIOCATORI[i], true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
		var qr := TextureRect.new()
		qr.texture = ImageTexture.create_from_image(QR.immagine(tel.indirizzo(i + 1), 6))
		qr.custom_minimum_size = Vector2(240, 240)
		qr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		qr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		col.add_child(qr)
		var stato := Tema.etichetta("In attesa…", 18)
		stato.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stato.custom_minimum_size = Vector2(240, 0)
		col.add_child(stato)
		etich.append(stato)
	var cod := Tema.etichetta("Codice stanza: %s" % tel.codice, 24, Tema.INCHIOSTRO, true)
	cod.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cod)
	var bm2 := Tema.bottone("Annulla", 130)
	bm2.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bm2.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/Menu.tscn"))
	v.add_child(bm2)
	tel.giocatori_cambiati.connect(func(posti):
		for i in etich.size():
			etich[i].text = ("Collegato: %s" % posti[str(i + 1)]) if posti.has(str(i + 1)) else "In attesa…")
	await tel.attendi_giocatori()
	tel_pan.queue_free()
	tel_pan = null


func _partita() -> void:
	await g._piazzamento()
	await g._preparazione()
	while not g.over:
		await g._turno()
	g.fase = "fine"
	_aggiorna()
	_mostra_fine()


func _ritmo(tipo: String) -> void:
	if sincro != null and sincro.recupero:
		return
	var t: float = {"reveal": 1.4, "init": 1.0, "resolve": 1.2, "move": 0.6, "attack": 0.9, "hit": 0.7, "end": 0.6}.get(tipo, 0.4)
	await get_tree().create_timer(t).timeout


func _su_log(t: String) -> void:
	cronaca.append_text(t + "\n")


func _su_evento(e: Dictionary) -> void:
	match e.t:
		"move":
			_muovi_pedina(e.p, true)
			_segui([g.F[e.p].pos])
		"terreno":
			_crea_terreno(e.c, int(e.get("d", 0)), str(e.get("tipo", "")))
		"ghiaccio":
			var nd: Node3D = segni_ghiaccio.get(e.c)
			if nd != null:
				var mt: StandardMaterial3D = nd.get_meta("mat")
				var spezzato: bool = g.ghiaccio.get(e.c, "") == "spezzato"
				mt.albedo_color = Color(0.05, 0.08, 0.14) if spezzato else Color(0.85, 0.93, 1.0, 0.5)
				var lb: Label3D = nd.get_meta("lb")
				lb.text = "ROTTO" if spezzato else ""
		"terreno_via":
			for nd in terreni_nodi.get(e.c, []):
				var tw := create_tween()
				tw.tween_property(nd, "scale", Vector3(1, 0.05, 1), 0.5)
				tw.tween_callback(nd.queue_free)
			terreni_nodi.erase(e.c)
		"attack":
			_lampo(e.cells, Color(0.85, 0.1, 0.05, 0.6))
			_segui(e.cells + [g.F[e.p].pos])
		"block":
			_lampo(e.cells, Color(0.15, 0.4, 0.9, 0.55))
		"damage":
			_scuoti(e.p)
		"resolve":
			lbl_banner.text = "Iniziativa %d — %s: %s" % [int(e.init), g.F[e.p].name, Carte.nome(int(e.card))]
		"view":
			if e.p == io:
				var nomi: Array = []
				for c in e.cards:
					nomi.append(Carte.nome(int(c)))
				cronaca.append_text("[color=#27456b]Carte viste: %s.[/color]\n" % ", ".join(nomi))
		"turn":
			lbl_banner.text = ""
	_aggiorna()


func _su_richiesta(r: Dictionary) -> void:
	if tel != null and not g.F[r.p].ai:
		req = r
		n_richiesta += 1
		var mio_n := n_richiesta
		_mostra_richiesta()
		lbl_richiesta.text = "%s sceglie sul telefono…\n%s" % [g.F[r.p].name, r.text]
		var idx := await tel.chiedi(r)
		if idx >= 0 and mio_n == n_richiesta and not req.is_empty():
			_rispondi(idx)
		return
	if r.p != io:
		lbl_richiesta.text = "%s sta decidendo…" % g.F[r.p].name
		await get_tree().create_timer(0.5).timeout
		g.answer(bot.decidi(g, r))
		return
	req = r
	_mostra_richiesta()


func _rispondi(idx: int) -> void:
	if req.is_empty():
		return
	if tel != null:
		tel.annulla(int(req.p))
	req = {}
	evid.clear()
	opz_celle.clear()
	sel_cella = null
	anteprima.visible = false
	_svuota(box_bottoni)
	lbl_richiesta.text = ""
	_ridisegna_celle()
	if sincro != null:
		lbl_richiesta.text = "Invio…"
		sincro.rispondi(idx)
	else:
		g.answer(idx)
	_aggiorna()


func _mostra_richiesta() -> void:
	_svuota(box_bottoni)
	lbl_richiesta.text = req.text
	match req.kind:
		"place", "move", "hex":
			opz_celle.clear()
			for i in req.opts.size():
				var o: Dictionary = req.opts[i]
				if not opz_celle.has(o.pos):
					opz_celle[o.pos] = []
				opz_celle[o.pos].append([o.face, i])
			for c in opz_celle:
				evid[c] = Color(0.95, 0.75, 0.1, 0.5)
			lbl_richiesta.text += "\nTocca una casella evidenziata."
			if req.kind == "move" and opz_celle.has(g.F[int(req.get("f", io))].pos):
				_seleziona_cella(g.F[int(req.get("f", io))].pos)
			_ridisegna_celle()
		"card":
			var in_mano := true
			for o in req.opts:
				if not g.F[io].hand.has(o.card):
					in_mano = false
			if in_mano:
				lbl_richiesta.text += "\nTocca una carta della tua mano."
			else:
				for i in req.opts.size():
					var b := Tema.bottone(Carte.nome(req.opts[i].card), 200)
					b.pressed.connect(_apri_anteprima.bind(int(req.opts[i].card), i))
					box_bottoni.add_child(b)
		_:
			for i in req.opts.size():
				var b2 := Tema.bottone(req.opts[i].label, 120)
				b2.pressed.connect(_rispondi.bind(i))
				box_bottoni.add_child(b2)
			if req.has("card"):
				var b3 := Tema.bottone("Vedi la carta", 150)
				b3.pressed.connect(_apri_anteprima.bind(int(req.card), -1))
				box_bottoni.add_child(b3)
			else:
				for o in req.opts:
					if o.has("card") and int(o.card) >= 0 and req.kind != "replace":
						var b4 := Tema.bottone("Vedi «%s»" % Carte.nome(o.card), 150)
						b4.pressed.connect(_apri_anteprima.bind(int(o.card), -1))
						box_bottoni.add_child(b4)
	_aggiorna()


## Il telefono prova una casella o una rotazione: la miniatura sullo schermo la mostra.
func _anteprima_telefono(r: Dictionary, idx: int) -> void:
	if req.is_empty() or req.get("kind", "") != r.kind or req.opts.size() != r.opts.size():
		return
	var o: Dictionary = r.opts[idx]
	_posa_pedina(int(r.get("f", r.p)), o.pos, int(o.face), true)
	evid.clear()
	for c in opz_celle:
		evid[c] = Color(0.95, 0.75, 0.1, 0.5)
	evid[o.pos] = Color(0.2, 0.8, 0.3, 0.6)
	_ridisegna_celle()


func _seleziona_cella(c: Vector2i) -> void:
	if req.is_empty() or not opz_celle.has(c):
		return
	var lista: Array = opz_celle[c]
	if req.kind == "hex":
		_rispondi(lista[0][1])
		return
	var voglio: int = g.F[int(req.get("f", io))].face
	if req.kind == "place":
		voglio = Hex.verso(c, Hex.da_offset(3, 0) if Sessione.setup.get("modo", "") != "campagna" else celle_campo[celle_campo.size() / 2])
	# orientamenti in ordine di rotazione (antiorario -> orario) rispetto a quello attuale:
	# "Ruota a destra" gira di un lato in senso orario, senza mai fare il giro completo
	var rel := func(fc: int) -> int: return ((fc - voglio + 9) % 6) - 3
	lista.sort_custom(func(a, b): return rel.call(int(a[0])) < rel.call(int(b[0])))
	sel_cella = c
	sel_k = 0
	var meglio := 99
	for k in lista.size():
		var d: int = absi(rel.call(int(lista[k][0])))
		if d < meglio:
			meglio = d
			sel_k = k
	_anteprima_mossa()


func _anteprima_mossa() -> void:
	var lista: Array = opz_celle[sel_cella]
	_posa_pedina(int(req.get("f", io)), sel_cella, int(lista[sel_k][0]), true)
	_svuota(box_bottoni)
	if lista.size() > 1:
		var bs := Tema.bottone("Ruota a sinistra", 170)
		bs.pressed.connect(_ruota_sel.bind(-1))
		bs.disabled = sel_k == 0
		box_bottoni.add_child(bs)
		var bd := Tema.bottone("Ruota a destra", 170)
		bd.pressed.connect(_ruota_sel.bind(1))
		bd.disabled = sel_k == lista.size() - 1
		box_bottoni.add_child(bd)
	var bc := Tema.bottone("Conferma", 150)
	bc.pressed.connect(func(): _rispondi(opz_celle[sel_cella][sel_k][1]))
	box_bottoni.add_child(bc)
	evid.clear()
	for c in opz_celle:
		evid[c] = Color(0.95, 0.75, 0.1, 0.5)
	evid[sel_cella] = Color(0.2, 0.8, 0.3, 0.6)
	_ridisegna_celle()


func _ruota_sel(v: int) -> void:
	var n: int = opz_celle[sel_cella].size()
	sel_k = clampi(sel_k + v, 0, n - 1)
	_anteprima_mossa()


func _mostra_fine() -> void:
	var t := "Pareggio"
	if g.winner >= 0:
		t = "Hai vinto!" if g.winner == io else "%s ti ha sconfitto" % g.F[g.winner].name
	fine_pan.get_node("V/Titolo").text = t
	if Sessione.setup.get("modo", "") == "campagna":
		fine_pan.get_node("V/Titolo").text = "Scenario vinto!" if g.winner == 0 else "Scenario perso"
		b_rivincita.text = "Riprova" if g.winner != 0 else "Rigioca"
		if g.winner == 0:
			Sessione.setup["vinto"] = Sessione.setup.scenario
		b_menu.text = "Campagna"
	if sincro != null:
		b_rivincita.visible = false
		Sessione.rete.remember_room("")
	fine_pan.visible = true
	lbl_richiesta.text = "Partita conclusa."


# ─────────────────────────── Mondo 3D ───────────────────────────

var celle_campo: Array = []
var campo_rett := Rect2(-1, -6, 11, 13)
var segni_ghiaccio := {}


func _mondo() -> void:
	mondo = Node3D.new()
	add_child(mondo)
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("1a1512")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 0.7
	we.environment = e
	mondo.add_child(we)
	var sole := DirectionalLight3D.new()
	sole.rotation_degrees = Vector3(-55, 35, 0)
	sole.light_energy = 0.9
	mondo.add_child(sole)
	var m: Dictionary = Carte.db().maps[Sessione.setup.get("mappa", "villaggio") if Sessione.setup.get("modo", "") == "campagna" else "villaggio"]
	var strati := Carte.strati_mappa(m)
	for si in strati.size():
		var sm: Dictionary = strati[si]
		var k: float = 1.0 / float(sm.hex_px)
		var iw: float = float(sm.img_w)
		var ih: float = float(sm.img_h)
		var pm := PlaneMesh.new()
		pm.size = Vector2(iw * k, ih * k)
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load("res://assets/maps/" + sm.img)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.albedo_color = Color(0.9, 0.89, 0.87)
		mi.material_override = mat
		# il primo strato sta sopra gli altri
		mi.position = Vector3((iw / 2.0 - float(sm.origin_px[0])) * k, -0.02 - 0.006 * si, (ih / 2.0 - float(sm.origin_px[1])) * k)
		mondo.add_child(mi)
	# tavolo sotto il campo: stuoia scura a trama, al posto del nero
	var tav := MeshInstance3D.new()
	var tpm := PlaneMesh.new()
	tpm.size = Vector2(160, 160)
	tav.mesh = tpm
	var tmat := StandardMaterial3D.new()
	tmat.albedo_texture = load("res://assets/maps/tavolo.webp")
	tmat.uv1_scale = Vector3(20, 20, 1)
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tav.material_override = tmat
	tav.position = Vector3(0, -0.08, 0)
	mondo.add_child(tav)
	celle_campo = Carte.celle_mappa(m)
	var esag := _mesh_esagono(0.93)
	for cell in celle_campo:
		var ci := MeshInstance3D.new()
		ci.mesh = esag
		var cm := StandardMaterial3D.new()
		cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cm.cull_mode = BaseMaterial3D.CULL_DISABLED
		cm.albedo_color = Color(1, 1, 1, 0)
		ci.material_override = cm
		var p := Hex.centro(cell)
		ci.position = Vector3(p.x, 0.01, p.y)
		mondo.add_child(ci)
		celle_mat[cell] = cm
	perno = Node3D.new()
	mondo.add_child(perno)
	cam = Camera3D.new()
	cam.fov = 42
	perno.add_child(cam)
	_inquadra()
	get_viewport().size_changed.connect(func():
		if not cam_toccata:
			_inquadra())


## Inquadra tutto il campo nello spazio libero fra le schede laterali e la mano.
func _inquadra() -> void:
	var vs: Vector2 = get_viewport().get_visible_rect().size
	yaw = 0.0
	pitch = 1.12
	# riquadro che contiene tutte le caselle del campo
	var r := Rect2(Hex.centro(celle_campo[0]), Vector2.ZERO)
	for x in celle_campo:
		r = r.expand(Hex.centro(x))
	r = r.grow(1.0)
	campo_rett = r
	# spazio libero sullo schermo: sotto il riquadro in alto, sopra la mano, fra le schede
	var lato: float = minf(250.0, vs.x * 0.22)
	var libero := Rect2(lato, 112.0, vs.x - 2.0 * lato, vs.y - 112.0 - CARTA_MANO.y - 18.0)
	var angoli: Array = [Vector3(r.position.x, 0, r.position.y), Vector3(r.end.x, 0, r.position.y),
		Vector3(r.position.x, 0, r.end.y), Vector3(r.end.x, 0, r.end.y)]
	var c := r.get_center()
	perno.position = Vector3(c.x, 0, c.y)
	# si allontana finché tutto il campo sta nello spazio libero, ricentrandolo a ogni passo
	dist = 7.0
	for _giro in 80:
		_aggiorna_cam()
		var pr := Rect2(cam.unproject_position(angoli[0]), Vector2.ZERO)
		for a in angoli:
			pr = pr.expand(cam.unproject_position(a))
		var px: float = 2.0 * dist * tan(deg_to_rad(cam.fov * 0.5)) / vs.y
		perno.position.x += (pr.get_center().x - libero.get_center().x) * px
		perno.position.z += (pr.get_center().y - libero.get_center().y) * px / sin(pitch)
		if pr.size.x <= libero.size.x and pr.size.y <= libero.size.y:
			break
		dist += 0.6
	_aggiorna_cam()
	vista_base = [perno.position, dist]


## Telecamera che segue l'azione (opzione del menu): si avvicina dove succede qualcosa e poi torna.
func _segui(celle: Array) -> void:
	if not Sessione.setup.get("segui", false) or cam_toccata or celle.is_empty() or vista_base.is_empty():
		return
	var m := Vector2.ZERO
	for c in celle:
		m += Hex.centro(c)
	m /= celle.size()
	segui_n += 1
	var mio := segui_n
	_vola(Vector3(m.x, 0, m.y + 0.8), maxf(8.5, float(vista_base[1]) * 0.75))
	await get_tree().create_timer(2.6).timeout
	if mio == segui_n and not cam_toccata:
		_vola(vista_base[0], vista_base[1])


func _vola(dove: Vector3, d: float) -> void:
	if tw_cam != null and tw_cam.is_valid():
		tw_cam.kill()
	tw_cam = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT).set_parallel(true)
	tw_cam.tween_property(perno, "position", dove, 0.7)
	tw_cam.tween_method(func(x): dist = x; _aggiorna_cam(), dist, d, 0.7)


func _mesh_esagono(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 6:
		var a0 := deg_to_rad(60.0 * i)
		var a1 := deg_to_rad(60.0 * (i + 1))
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3.ZERO)
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(cos(a0) * r, 0, sin(a0) * r))
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(cos(a1) * r, 0, sin(a1) * r))
	return st.commit()


func _aggiorna_cam() -> void:
	pitch = clampf(pitch, 0.45, 1.5)
	dist = clampf(dist, 5.0, 60.0)
	perno.position.x = clampf(perno.position.x, campo_rett.position.x - 3.0, campo_rett.end.x + 3.0)
	perno.position.z = clampf(perno.position.z, campo_rett.position.y - 3.0, campo_rett.end.y + 6.0)
	var o := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.position = o
	cam.look_at(perno.global_position, Vector3.UP)


func _crea_pedina(i: int) -> Node3D:
	var f: Dictionary = g.F[i]
	var n := Node3D.new()
	var ps: PackedScene = null
	if f.cd.get("model", "") != "":
		ps = load("res://assets/miniatures/" + f.cd.model)
	if ps != null:
		# miniatura con base esagonale e freccia: sotto, un bordo esagonale del colore del giocatore
		var bordo := MeshInstance3D.new()
		bordo.mesh = _prisma_esagono(0.97, 0.05)
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Tema.GIOCATORI[int(f.owner)]
		bm.cull_mode = BaseMaterial3D.CULL_DISABLED
		bordo.material_override = bm
		n.add_child(bordo)
		var holder := Node3D.new()
		holder.name = "Modello"
		var mod: Node3D = ps.instantiate()
		# il modello ha la base di raggio 1 centrata nell'origine, fronte verso +Z
		mod.scale = Vector3.ONE * 0.88
		mod.position.y = 0.05
		_colori_vertice(mod)
		holder.add_child(mod)
		n.add_child(holder)
	else:
		var base := MeshInstance3D.new()
		var cil := CylinderMesh.new()
		cil.top_radius = 0.6
		cil.bottom_radius = 0.64
		cil.height = 0.1
		base.mesh = cil
		var bm2 := StandardMaterial3D.new()
		bm2.albedo_color = Tema.GIOCATORI[int(f.owner)]
		base.material_override = bm2
		base.position.y = 0.05
		n.add_child(base)
		# triangolo del fronte (verso +Z locale)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for v in [Vector3(-0.22, 0, 0.6), Vector3(0.22, 0, 0.6), Vector3(0, 0, 0.98)]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
		var tri := MeshInstance3D.new()
		tri.mesh = st.commit()
		var tm := StandardMaterial3D.new()
		tm.albedo_color = Tema.ORO
		tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tm.cull_mode = BaseMaterial3D.CULL_DISABLED
		tri.material_override = tm
		tri.position.y = 0.06
		n.add_child(tri)
		# nessuna miniatura 3D: sagoma in piedi con il ritratto
		var sag := Sprite3D.new()
		sag.texture = _tex(f.cd.get("sprite", "res://assets/portraits/" + f.cd.portrait))
		sag.pixel_size = 1.5 / float(sag.texture.get_height())
		sag.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		sag.shaded = false
		sag.position.y = 0.87
		n.add_child(sag)
	mondo.add_child(n)
	n.visible = false
	return n


## Le miniature dipinte con i colori dei vertici (senza texture) li usano come colore base.
func _colori_vertice(nodo: Node) -> void:
	if nodo is MeshInstance3D and (nodo as MeshInstance3D).mesh is ArrayMesh:
		var mi := nodo as MeshInstance3D
		var am := mi.mesh as ArrayMesh
		for k in am.get_surface_count():
			var mat := am.surface_get_material(k) as StandardMaterial3D
			if mat == null or mat.albedo_texture != null:
				continue
			if am.surface_get_format(k) & Mesh.ARRAY_FORMAT_COLOR and mat.albedo_color.is_equal_approx(Color.WHITE):
				var m2 := mat.duplicate() as StandardMaterial3D
				m2.vertex_color_use_as_albedo = true
				mi.set_surface_override_material(k, m2)
	for ch in nodo.get_children():
		_colori_vertice(ch)


## Pezzo di terreno (modello con la sua base esagonale) sulla casella c.
## Campagna: segnalini del ghiaccio fragile e casella del traguardo.
func _segni_scenario() -> void:
	for c in g.ghiaccio:
		var n := MeshInstance3D.new()
		n.mesh = _prisma_esagono(0.7, 0.05)
		var mt := StandardMaterial3D.new()
		mt.albedo_color = Color(0.55, 0.75, 0.95)
		mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		n.material_override = mt
		var p := Hex.centro(c)
		n.position = Vector3(p.x, 0.0, p.y)
		var lb := Label3D.new()
		lb.text = "?"
		lb.font_size = 120
		lb.outline_size = 0
		lb.double_sided = false
		lb.modulate = Color(0.1, 0.15, 0.3)
		lb.rotation_degrees.x = -90
		lb.position = Vector3(0, 0.07, 0)
		n.add_child(lb)
		n.set_meta("mat", mt)
		n.set_meta("lb", lb)
		mondo.add_child(n)
		segni_ghiaccio[c] = n
	if g.scenario.has("traguardo"):
		var tg := Vector2i(int(g.scenario.traguardo[0]), int(g.scenario.traguardo[1]))
		var n2 := MeshInstance3D.new()
		n2.mesh = _mesh_esagono(0.93)
		var m2 := StandardMaterial3D.new()
		m2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m2.cull_mode = BaseMaterial3D.CULL_DISABLED
		m2.albedo_color = Color(1.0, 0.8, 0.2, 0.45)
		n2.material_override = m2
		var p2 := Hex.centro(tg)
		n2.position = Vector3(p2.x, 0.015, p2.y)
		mondo.add_child(n2)


func _crea_terreno(c: Vector2i, d: int, tipo: String) -> void:
	if tipo == "":
		tipo = g.terreno.get(c, "masso")
	var t: Dictionary = Game.TERRENI[tipo]
	var ps: PackedScene = load("res://assets/terreno/" + t.model)
	var n := Node3D.new()
	var nodi: Array = [n]
	if ps != null:
		var m: Node3D = ps.instantiate()
		m.scale = Vector3.ONE * 0.98
		m.rotation_degrees.y = float(t.rot)
		n.add_child(m)
	var p := Hex.centro(c)
	n.position = Vector3(p.x, 0.0, p.y)
	if tipo == "fiamme":
		# modello su due esagoni lungo la diagonale a 30 gradi, origine a metà fra le due caselle
		var q := Hex.centro(c + Hex.DIRS[d])
		var v := q - p
		n.position = Vector3((p.x + q.x) / 2.0, 0.0, (p.y + q.y) / 2.0)
		n.rotation.y = atan2(-v.y, v.x) - deg_to_rad(30.0)
		n.get_child(0).scale = Vector3.ONE
	if tipo == "torii":
		# il modello ha le colonne lungo x: lo giro verso le due caselle delle colonne
		var v := Hex.centro(c + Hex.DIRS[d]) - p
		n.rotation.y = atan2(-v.y, v.x)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.22, 0.2, 0.18)
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		for x in g.celle_pezzo("torii", c, d):
			var lastra := MeshInstance3D.new()
			lastra.mesh = _prisma_esagono(0.92, 0.04)
			lastra.material_override = mat
			var q2 := Hex.centro(x)
			lastra.position = Vector3(q2.x, 0.0, q2.y)
			mondo.add_child(lastra)
			terreni_3d.append(lastra)
			nodi.append(lastra)
	mondo.add_child(n)
	terreni_3d.append(n)
	terreni_nodi[c] = nodi


## Segnalini delle trappole del Ninja (Piedi di Corvo e Trappole): uno shuriken sulla casella.
func _aggiorna_trappole() -> void:
	if g == null:
		return
	for c in trappole_3d.keys():
		if not g.trappole.has(c):
			trappole_3d[c].queue_free()
			trappole_3d.erase(c)
	for c in g.trappole:
		if trappole_3d.has(c):
			continue
		var ps: PackedScene = load("res://assets/terreno/shuriken.glb")
		if ps == null:
			continue
		var m: Node3D = ps.instantiate()
		m.scale = Vector3.ONE * 0.9
		var p := Hex.centro(c)
		m.position = Vector3(p.x, 0.0, p.y)
		mondo.add_child(m)
		trappole_3d[c] = m


## Prisma esagonale con i lati piatti verso ±Z (come le caselle).
func _prisma_esagono(r: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p: Array = []
	for k in 6:
		var a := deg_to_rad(60.0 * k)
		p.append(Vector3(r * cos(a), 0, r * sin(a)))
	for k in 6:
		var a: Vector3 = p[k]
		var b: Vector3 = p[(k + 1) % 6]
		# coperchio
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(0, h, 0))
		st.add_vertex(b + Vector3(0, h, 0))
		st.add_vertex(a + Vector3(0, h, 0))
		# lato
		var nn := ((a + b) * 0.5).normalized()
		st.set_normal(nn)
		st.add_vertex(a)
		st.add_vertex(a + Vector3(0, h, 0))
		st.add_vertex(b + Vector3(0, h, 0))
		st.set_normal(nn)
		st.add_vertex(a)
		st.add_vertex(b + Vector3(0, h, 0))
		st.add_vertex(b)
	return st.commit()


func _aabb(n: Node, t: Transform3D) -> AABB:
	var out := AABB()
	var primo := true
	var tt := t
	if n is Node3D:
		tt = t * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out = tt * (n as MeshInstance3D).mesh.get_aabb()
		primo = false
	for ch in n.get_children():
		var b := _aabb(ch, tt)
		if b.size == Vector3.ZERO:
			continue
		out = b if primo else out.merge(b)
		primo = false
	return out


func _angolo(face: int) -> float:
	var d := Hex.centro(Hex.DIRS[face])
	return atan2(d.x, d.y)


func _posa_pedina(i: int, cell: Vector2i, face: int, anima: bool) -> void:
	var n: Node3D = pedine[i]
	if cell.x > 50:
		n.visible = false
		return
	var p := Hex.centro(cell)
	var dest := Vector3(p.x, 0, p.y)
	var ang := _angolo(face)
	if not n.visible or not anima:
		n.visible = true
		n.position = dest
		n.rotation.y = ang
		return
	var tw := create_tween().set_parallel(true)
	tw.tween_property(n, "position", dest, 0.35).set_trans(Tween.TRANS_SINE)
	tw.tween_property(n, "rotation:y", n.rotation.y + wrapf(ang - n.rotation.y, -PI, PI), 0.35)


func _muovi_pedina(i: int, anima: bool) -> void:
	_posa_pedina(i, g.F[i].pos, g.F[i].face, anima)


func _scuoti(i: int) -> void:
	var n: Node3D = pedine[i]
	if not n.visible:
		return
	var tw := create_tween()
	for k in 4:
		tw.tween_property(n, "position:y", 0.25 if k % 2 == 0 else 0.0, 0.07)
	if g.F[i].dead:
		tw.tween_property(n, "rotation:x", -PI / 2.2, 0.5)


func _lampo(celle: Array, col: Color) -> void:
	for c in celle:
		lampi[c] = col
	_ridisegna_celle()
	await get_tree().create_timer(1.1).timeout
	for c in celle:
		lampi.erase(c)
	_ridisegna_celle()


func _ridisegna_celle() -> void:
	_aggiorna_trappole()
	for c in celle_mat:
		var col := Color(1, 1, 1, 0)
		if g != null and g.trappole.has(c):
			col = Color(0.45, 0.1, 0.55, 0.5)
		if evid.has(c):
			col = evid[c]
		if lampi.has(c):
			col = lampi[c]
		celle_mat[c].albedo_color = col


func _cella_da_schermo(p: Vector2):
	var o := cam.project_ray_origin(p)
	var d := cam.project_ray_normal(p)
	if absf(d.y) < 0.0001:
		return null
	var t := -o.y / d.y
	if t < 0:
		return null
	var w := o + d * t
	var q := 2.0 / 3.0 * w.x
	var r := -1.0 / 3.0 * w.x + sqrt(3.0) / 3.0 * w.z
	var s := -q - r
	var rq := roundf(q)
	var rr := roundf(r)
	var rs := roundf(s)
	var dq := absf(rq - q)
	var dr := absf(rr - r)
	var ds := absf(rs - s)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(int(rq), int(rr))


func _tocco(p: Vector2) -> void:
	if anteprima.visible:
		anteprima.visible = false
		return
	var c = _cella_da_schermo(p)
	if c != null and not req.is_empty():
		_seleziona_cella(c)


func _pan(rel: Vector2) -> void:
	cam_toccata = true
	var destra := Vector3(cos(yaw), 0, -sin(yaw))
	var avanti := Vector3(sin(yaw), 0, cos(yaw))
	perno.position += (-destra * rel.x - avanti * rel.y) * dist * 0.0014
	_aggiorna_cam()


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch:
		if ev.pressed:
			tocchi[ev.index] = ev.position
			if tocchi.size() == 1:
				tap_inizio = ev.position
				tap_mosso = false
		else:
			tocchi.erase(ev.index)
			if tocchi.is_empty() and not tap_mosso:
				_tocco(ev.position)
	elif ev is InputEventScreenDrag:
		var prima: Vector2 = tocchi.get(ev.index, ev.position)
		tocchi[ev.index] = ev.position
		if tocchi.size() == 1:
			if ev.position.distance_to(tap_inizio) > 14:
				tap_mosso = true
			if tap_mosso:
				_pan(ev.relative)
		elif tocchi.size() >= 2:
			tap_mosso = true
			var altro := Vector2.ZERO
			for k in tocchi:
				if k != ev.index:
					altro = tocchi[k]
					break
			var d0: float = prima.distance_to(altro)
			var d1: float = ev.position.distance_to(altro)
			if d0 > 1.0:
				dist *= d0 / maxf(d1, 1.0)
			yaw -= wrapf((ev.position - altro).angle() - (prima - altro).angle(), -PI, PI)
			cam_toccata = true
			_aggiorna_cam()
	elif ev is InputEventMouseButton and ev.device != InputEvent.DEVICE_ID_EMULATION:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_toccata = true
			dist *= 0.92
			_aggiorna_cam()
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_toccata = true
			dist *= 1.08
			_aggiorna_cam()
		elif ev.button_index == MOUSE_BUTTON_LEFT:
			mouse_sx = ev.pressed
			if ev.pressed:
				tap_inizio = ev.position
				mouse_mosso = false
			elif not mouse_mosso:
				_tocco(ev.position)
		elif ev.button_index == MOUSE_BUTTON_RIGHT or ev.button_index == MOUSE_BUTTON_MIDDLE:
			mouse_dx = ev.pressed
	elif ev is InputEventMouseMotion and ev.device != InputEvent.DEVICE_ID_EMULATION:
		if mouse_dx:
			cam_toccata = true
			yaw -= ev.relative.x * 0.008
			pitch += ev.relative.y * 0.006
			_aggiorna_cam()
		elif mouse_sx:
			if ev.position.distance_to(tap_inizio) > 8:
				mouse_mosso = true
			if mouse_mosso:
				_pan(ev.relative)
	elif ev is InputEventMagnifyGesture:
		dist /= ev.factor
		_aggiorna_cam()


# ─────────────────────────── HUD ───────────────────────────

func _tex(percorso: String) -> Texture2D:
	if not tex_cache.has(percorso):
		tex_cache[percorso] = load(percorso)
	return tex_cache[percorso]


func _tex_carta(id: int) -> Texture2D:
	if id == -2:
		return _tex("res://assets/cards/status/veleno_debilitante.webp")
	if id < 0:
		return _tex("res://assets/cards/status/stordimento.webp")
	return _tex("res://assets/cards/" + Carte.carta(id).img)


func _svuota(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()


func _hud() -> void:
	var cl := CanvasLayer.new()
	add_child(cl)
	hud = Control.new()
	hud.theme = Tema.tema()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cl.add_child(hud)
	for i in 2:
		schede.append(_scheda(i))
	# riquadro in alto: turno e fase, poi cosa devi fare e i pulsanti
	pan_richiesta = PanelContainer.new()
	pan_richiesta.add_theme_stylebox_override("panel", Tema.riquadro(Color(Tema.INCHIOSTRO, 0.92), Tema.ORO, 2, 10, 14, 8))
	pan_richiesta.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	pan_richiesta.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pan_richiesta.offset_top = 8
	hud.add_child(pan_richiesta)
	var testa := VBoxContainer.new()
	testa.add_theme_constant_override("separation", 4)
	pan_richiesta.add_child(testa)
	lbl_turno = Tema.etichetta("", 24, Tema.CARTA, true)
	lbl_turno.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_turno.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl_turno.custom_minimum_size = Vector2(300, 0)
	testa.add_child(lbl_turno)
	lbl_banner = Tema.etichetta("", 17, Tema.ORO)
	lbl_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl_banner.custom_minimum_size = Vector2(300, 0)
	testa.add_child(lbl_banner)
	lbl_richiesta = Tema.etichetta("", 19, Tema.CARTA)
	lbl_richiesta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_richiesta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl_richiesta.custom_minimum_size = Vector2(300, 0)
	testa.add_child(lbl_richiesta)
	box_bottoni = HFlowContainer.new()
	box_bottoni.custom_minimum_size = Vector2(300, 0)
	box_bottoni.alignment = FlowContainer.ALIGNMENT_CENTER
	box_bottoni.add_theme_constant_override("h_separation", 8)
	box_bottoni.add_theme_constant_override("v_separation", 6)
	testa.add_child(box_bottoni)
	# pulsante Menu nell'angolo in basso a destra
	var bmenu := Tema.bottone("Menu", 90)
	bmenu.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	bmenu.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	bmenu.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bmenu.offset_right = -10
	bmenu.offset_bottom = -10
	bmenu.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/Menu.tscn"))
	hud.add_child(bmenu)
	var bcr := Tema.bottone("Cronaca", 90)
	bcr.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	bcr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	bcr.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bcr.offset_right = -10
	bcr.offset_bottom = -62
	bcr.pressed.connect(func():
		pan_cronaca.visible = not pan_cronaca.visible
		Sessione.setup["cronaca"] = pan_cronaca.visible)
	hud.add_child(bcr)
	# in basso solo la mano
	box_mano = HBoxContainer.new()
	box_mano.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	box_mano.offset_left = 10
	box_mano.offset_right = -110
	box_mano.offset_bottom = -6
	box_mano.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box_mano.alignment = BoxContainer.ALIGNMENT_CENTER
	box_mano.custom_minimum_size = Vector2(0, CARTA_MANO.y)
	box_mano.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(box_mano)
	get_viewport().size_changed.connect(_adatta_hud)
	_adatta_hud()
	# anteprima carta + testo interpretato
	anteprima = PanelContainer.new()
	anteprima.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	anteprima.grow_horizontal = Control.GROW_DIRECTION_BOTH
	anteprima.grow_vertical = Control.GROW_DIRECTION_BOTH
	anteprima.visible = false
	hud.add_child(anteprima)
	var ah := HBoxContainer.new()
	ah.add_theme_constant_override("separation", 14)
	anteprima.add_child(ah)
	ant_img = TextureRect.new()
	ant_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ant_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ant_img.custom_minimum_size = Vector2(388, 540)
	ah.add_child(ant_img)
	var av := VBoxContainer.new()
	av.custom_minimum_size = Vector2(380, 0)
	ah.add_child(av)
	av.add_child(Tema.etichetta("Come la applica il gioco", 20, Tema.VERMIGLIO, true))
	ant_txt = RichTextLabel.new()
	ant_txt.custom_minimum_size = Vector2(380, 400)
	ant_txt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	av.add_child(ant_txt)
	var ab := HBoxContainer.new()
	ab.alignment = BoxContainer.ALIGNMENT_END
	ab.add_theme_constant_override("separation", 8)
	av.add_child(ab)
	ant_azione = Tema.bottone("Gioca", 190)
	ant_azione.pressed.connect(func(): _rispondi(ant_idx))
	ab.add_child(ant_azione)
	var chiudi := Tema.bottone("Chiudi", 110)
	chiudi.pressed.connect(func(): anteprima.visible = false)
	ab.add_child(chiudi)
	# fine partita
	fine_pan = PanelContainer.new()
	fine_pan.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	fine_pan.grow_horizontal = Control.GROW_DIRECTION_BOTH
	fine_pan.grow_vertical = Control.GROW_DIRECTION_BOTH
	fine_pan.visible = false
	hud.add_child(fine_pan)
	var fv := VBoxContainer.new()
	fv.name = "V"
	fv.add_theme_constant_override("separation", 16)
	fine_pan.add_child(fv)
	var ft := Tema.etichetta("", 40, Tema.VERMIGLIO, true)
	ft.name = "Titolo"
	ft.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ft.custom_minimum_size = Vector2(460, 0)
	fv.add_child(ft)
	var fh := HBoxContainer.new()
	fh.alignment = BoxContainer.ALIGNMENT_CENTER
	fh.add_theme_constant_override("separation", 12)
	fv.add_child(fh)
	var b1 := Tema.bottone("Rivincita", 170)
	b_rivincita = b1
	b1.pressed.connect(_nuova)
	fh.add_child(b1)
	var b2 := Tema.bottone("Menu", 150)
	b_menu = b2
	b2.pressed.connect(func():
		get_tree().change_scene_to_file("res://scenes/CampagnaMenu.tscn" if Sessione.setup.get("modo", "") == "campagna" else "res://scenes/Menu.tscn"))
	fh.add_child(b2)


## Il riquadro in alto sta tra le due schede dei combattenti.
func _adatta_hud() -> void:
	var w: float = get_viewport().get_visible_rect().size.x
	var larg: float = clampf(w - 2.0 * 326.0, 340.0, 720.0)
	pan_richiesta.offset_left = -larg / 2.0
	pan_richiesta.offset_right = larg / 2.0
	for c in [lbl_turno, lbl_banner, lbl_richiesta, box_bottoni]:
		c.custom_minimum_size.x = larg - 28.0
	# carte Kamae e giocata il più grandi possibile sopra la fascia della mano
	var h: float = get_viewport().get_visible_rect().size.y
	var alt: float = clampf((h - 190.0 - 150.0) / 2.0, 150.0, 320.0)
	var dim := Vector2(alt * 0.72, alt)
	for sc in schede:
		for b in [sc.kam, sc.giocata]:
			b.custom_minimum_size = dim
			b.size_flags_horizontal = Control.SIZE_SHRINK_END if sc == schede[1] else Control.SIZE_SHRINK_BEGIN
	if g != null and not g.F.is_empty():
		_aggiorna_mano()


func _scheda(i: int) -> Dictionary:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(300, 0)
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if i == 0:
		col.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		col.position = Vector2(10, 10)
	else:
		col.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		col.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		col.offset_right = -10
		col.offset_left = -310
		col.offset_top = 10
	hud.add_child(col)
	var pan := PanelContainer.new()
	pan.add_theme_stylebox_override("panel", Tema.riquadro(Tema.CARTA, Tema.GIOCATORI[i], 4, 8, 10, 8))
	pan.mouse_filter = Control.MOUSE_FILTER_STOP
	pan.tooltip_text = "Tocca per la scheda del combattente"
	pan.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and g != null and g.F.size() > i:
			SchedaPersonaggio.apri(hud, g.F[i].char))
	col.add_child(pan)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	pan.add_child(h)
	var rit := TextureRect.new()
	rit.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rit.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rit.custom_minimum_size = Vector2(76, 96)
	h.add_child(rit)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	h.add_child(v)
	var nome := Tema.etichetta("", 21, Tema.GIOCATORI[i], true)
	nome.custom_minimum_size = Vector2(190, 0)
	v.add_child(nome)
	var pips := Control.new()
	pips.custom_minimum_size = Vector2(190, 50)
	pips.draw.connect(_disegna_pips.bind(pips, i))
	v.add_child(pips)
	var info := Tema.etichetta("", 17)
	info.custom_minimum_size = Vector2(190, 0)
	v.add_child(info)
	var stato := Tema.etichetta("", 17, Tema.VERMIGLIO)
	stato.custom_minimum_size = Vector2(190, 0)
	stato.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(stato)
	# albero Kamae sopra, carta giocata sotto (dimensioni in _adatta_hud)
	var riga := VBoxContainer.new()
	riga.add_theme_constant_override("separation", 8)
	riga.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(riga)
	var giocata := TextureButton.new()
	giocata.ignore_texture_size = true
	giocata.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	giocata.custom_minimum_size = CARTA_TAV
	riga.add_child(giocata)
	var dorso := Panel.new()
	dorso.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dorso.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dorso.add_theme_stylebox_override("panel", Tema.riquadro(Tema.INCHIOSTRO, Tema.ORO, 3, 8))
	giocata.add_child(dorso)
	var dl := Tema.etichetta("", 17, Tema.ORO, true)
	dl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dorso.add_child(dl)
	var kam := TextureButton.new()
	kam.ignore_texture_size = true
	kam.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	kam.custom_minimum_size = CARTA_TAV
	riga.add_child(kam)
	var anello := Control.new()
	anello.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	anello.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anello.draw.connect(_disegna_anello.bind(anello, i))
	kam.add_child(anello)
	riga.move_child(kam, 0)
	var d := {"col": col, "rit": rit, "nome": nome, "pips": pips, "info": info, "stato": stato,
		"giocata": giocata, "dorso": dorso, "dl": dl, "kam": kam, "anello": anello}
	giocata.pressed.connect(func():
		var id: int = g.F[i].play.get("id", -99)
		if id != -99 and (i == io or g.fase != "scelta"):
			_apri_anteprima(id, -1))
	if i == 1:
		# cronaca: si apre e si chiude col pulsante sopra «Menu»
		pan_cronaca = PanelContainer.new()
		pan_cronaca.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		pan_cronaca.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		pan_cronaca.grow_vertical = Control.GROW_DIRECTION_BEGIN
		pan_cronaca.offset_right = -10
		pan_cronaca.offset_bottom = -116
		pan_cronaca.visible = Sessione.setup.get("cronaca", false)
		hud.add_child(pan_cronaca)
		cronaca = RichTextLabel.new()
		cronaca.bbcode_enabled = true
		cronaca.scroll_following = true
		cronaca.custom_minimum_size = Vector2(300, 280)
		pan_cronaca.add_child(cronaca)
	return d


func _disegna_pips(c: Control, i: int) -> void:
	if g == null or g.F.size() <= i:
		return
	var f: Dictionary = g.F[i]
	var font: Font = Tema.testo
	c.draw_string(font, Vector2(0, 17), "Ferite", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Tema.INCHIOSTRO)
	var lim := int(f.lim)
	var passo := 24 if lim <= 5 else 17
	for k in lim:
		var p := Vector2(66 + k * passo, 12)
		if k < f.wounds:
			c.draw_circle(p, 9, Tema.VERMIGLIO)
		elif k < f.wounds + f.bleeds:
			c.draw_circle(p, 9, Color("5a0d0d"))
			c.draw_circle(p, 4, Tema.VERMIGLIO)
		else:
			c.draw_arc(p, 8, 0, TAU, 20, Tema.INCHIOSTRO, 1.5)
	if f.ai:
		return
	c.draw_string(font, Vector2(0, 42), "Focus", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Tema.INCHIOSTRO)
	for k in int(f.maxfocus):
		var p2 := Vector2(66 + k * 24, 37)
		var pts := PackedVector2Array([p2 + Vector2(0, -9), p2 + Vector2(9, 0), p2 + Vector2(0, 9), p2 + Vector2(-9, 0)])
		if k < f.focus:
			c.draw_colored_polygon(pts, Color("7b3fa0"))
		else:
			pts.append(pts[0])
			c.draw_polyline(pts, Tema.INCHIOSTRO, 1.5)


func _disegna_anello(c: Control, i: int) -> void:
	if g == null or g.F.size() <= i:
		return
	var f: Dictionary = g.F[i]
	var n: Array = f.cd.kamae.nodes[f.kamae]
	# l'immagine è centrata mantenendo le proporzioni
	var r := Rect2(Vector2.ZERO, c.size)
	var asp := 463.0 / 645.0
	var w := minf(r.size.x, r.size.y * asp)
	var hgt := w / asp
	var o := (r.size - Vector2(w, hgt)) / 2.0
	var p := o + Vector2(float(n[0]) * w, float(n[1]) * hgt)
	c.draw_arc(p, w * 0.13, 0, TAU, 28, Tema.GIOCATORI[i], 5.0)
	c.draw_arc(p, w * 0.13 + 3.5, 0, TAU, 28, Tema.ORO, 2.0)


func _apri_anteprima(id: int, idx: int) -> void:
	ant_img.texture = _tex_carta(id)
	if id == -2:
		ant_txt.text = "Veleno Debilitante\n\nSe ce l'hai in mano quando scegli la carta, devi giocare questo: iniziativa 0, nessun effetto, poi torna nella riserva."
	elif id < 0:
		ant_txt.text = "Stordimento\n\nNon si può scartare e conta nel limite di mano. Puoi giocarlo al posto di una carta: iniziativa 0, nessun effetto, poi torna nella riserva.\nSe gli stordimenti in mano raggiungono il limite di mano sei sconfitto."
	else:
		ant_txt.text = Carte.testo(Carte.carta(id))
	ant_idx = idx
	ant_azione.visible = idx >= 0
	if idx >= 0:
		var az := "Gioca questa carta"
		if req.get("scarto", false):
			az = "Scarta questa carta"
		elif req.get("dal_mazzo", false):
			az = "Prendi questa carta"
		ant_azione.text = az
	anteprima.visible = true


func _tocco_carta_mano(id: int) -> void:
	var idx := -1
	if not req.is_empty() and req.kind == "card":
		for i in req.opts.size():
			if int(req.opts[i].card) == id:
				idx = i
	_apri_anteprima(id, idx)


func _aggiorna() -> void:
	if g == null or g.F.is_empty():
		return
	var fasi := {"setup": "Preparazione", "piazzamento": "Schieramento", "terreno": "Terreno", "preparazione": "Preparazione",
		"pesca": "Pesca", "scelta": "Scelta della carta", "rivela": "Rivelazione",
		"risolvi": "Risoluzione", "scarto": "Scarto", "fine": "Fine"}
	lbl_turno.text = ("Turno %d — " % g.turn if g.turn > 0 else "") + fasi.get(g.fase, "")
	for i in 2:
		var f: Dictionary = g.F[i]
		var s: Dictionary = schede[i]
		s.rit.texture = _tex("res://assets/portraits/" + f.cd.portrait)
		s.nome.text = f.name
		s.pips.queue_redraw()
		s.anello.queue_redraw()
		s.info.text = "%s\nMano %d · Mazzo %d · Scarti %d" % [Carte.KAMAE[f.kamae], g.conta_mano(f), f.deck.size(), f.discard.size()]
		if f.ai:
			s.info.text = "Avvicina da: %s\nAtteggiamento: %s\nDistanza preferita %d · Mazzo %d" % [
				Carte.COMPORTAMENTI[f.comp], "Offensivo" if f.post == "off" else "Difensivo", int(f.raggio), f.deck.size()]
		s.kam.visible = not f.ai
		var st: Array = []
		if g.adv[0] == i:
			st.append("Vantaggio")
		if g.conta_stun(f) > 0:
			st.append("Stordimenti %d" % g.conta_stun(f))
		if f.ai and int(f.sent) >= 0:
			st.append("Sentiero %d" % int(f.sent))
		if f.ai and f.stun_lato > 0:
			st.append("Stordimenti %d/%d" % [f.stun_lato, int(f.lim) - f.wounds - f.bleeds])
		if f.hobbles.size() > 0:
			st.append("Azzoppato x%d" % f.hobbles.size())
		if f.armour:
			st.append("Armatura Pesante")
		if f.get("occ", false):
			st.append("Occultato")
		if g.disperata(f):
			st.append("Disperazione")
		for x in g.F:
			if x.i >= 2 and x.owner == i:
				if x.dead:
					st.append("%s sconfitto" % x.name)
				else:
					st.append("%s: ferite %d/%d, stordimenti %d/%d%s" % [x.name, x.wounds + x.bleeds, int(x.lim), int(x.stun_lato), (int(x.lim) - x.wounds - x.bleeds) if x.ai else 2, "" if x.ai else ", " + Carte.KAMAE[x.kamae]])
					if x.play.has("id") and (i == io or g.fase != "scelta"):
						st.append("gioca «%s»" % Carte.nome(int(x.play.id)))
		if not f.get("contr", {}).is_empty():
			var fatti := 0
			for kc in f.contr:
				if f.contr[kc].mai:
					fatti += 1
			st.append("Contratti %d/5 (in gioco %d)" % [fatti, g.contratti_fatti(f)])
		if f.get("illum", []).size() > 0:
			st.append("Illuminate %d" % f.illum.size())
		if f.dead:
			st = ["SCONFITTO"]
		s.stato.text = " · ".join(st)
		s.kam.texture_normal = _tex("res://assets/cards/" + f.cd.kamae_img)
		var id: int = f.play.get("id", -99)
		var coperta: bool = id != -99 and g.fase == "scelta" and i != io
		s.giocata.texture_normal = null if (id == -99 or coperta) else _tex_carta(id)
		s.dorso.visible = coperta
		s.dl.text = "" if id == -99 else "Carta coperta"
		if id != -99 and not coperta and f.play.has("init"):
			s.giocata.tooltip_text = "Iniziativa %d" % int(f.play.init)
		if not pedine.is_empty() and pedine[i].visible == false and f.pos.x < 50:
			_muovi_pedina(i, false)
	for j in range(2, g.F.size()):
		if j < pedine.size() and pedine[j].visible == false and g.F[j].pos.x < 50:
			_muovi_pedina(j, false)
	_aggiorna_mano()
	_aggiorna_trappole()
	lbl_banner.visible = lbl_banner.text != ""
	lbl_richiesta.visible = lbl_richiesta.text != ""
	box_bottoni.visible = box_bottoni.get_child_count() > 0


func _aggiorna_mano() -> void:
	_svuota(box_mano)
	var f: Dictionary = g.F[io]
	var scelte := {}
	if not req.is_empty() and req.kind == "card":
		for o in req.opts:
			scelte[int(o.card)] = true
	var mano: Array = f.hand.duplicate()
	mano.sort()
	# carte grandi: se non ci stanno si sovrappongono a ventaglio (resta visibile il lato
	# sinistro, con iniziativa, costo e simboli), senza rimpicciolirle
	var spazio: float = get_viewport().get_visible_rect().size.x - 130.0
	var dim := CARTA_MANO
	var sep := 6.0
	if mano.size() > 1 and mano.size() * (dim.x + sep) - sep > spazio:
		sep = (spazio - mano.size() * dim.x) / (mano.size() - 1.0)
		if dim.x + sep < 70.0:
			dim = CARTA_MANO * 0.85
			sep = maxf(60.0 - dim.x, (spazio - mano.size() * dim.x) / (mano.size() - 1.0))
	box_mano.add_theme_constant_override("separation", int(sep))
	box_mano.custom_minimum_size = Vector2(0, dim.y)
	for id in mano:
		var b := TextureButton.new()
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		b.custom_minimum_size = dim
		b.texture_normal = _tex_carta(id)
		b.pressed.connect(_tocco_carta_mano.bind(id))
		if not scelte.is_empty():
			if scelte.has(id):
				var bordo := Panel.new()
				bordo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				bordo.mouse_filter = Control.MOUSE_FILTER_IGNORE
				bordo.add_theme_stylebox_override("panel", Tema.riquadro(Color(0, 0, 0, 0), Tema.ORO, 4, 8))
				b.add_child(bordo)
			else:
				b.modulate = Color(0.45, 0.45, 0.45)
		box_mano.add_child(b)
