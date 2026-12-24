extends SceneTree
## Test delle regole: scenari costruiti a mano con decisioni pilotate.

var g: Game
var piano: Array = [{}, {}]
var falliti := 0
var registro: Array = []


func _decidi(gg: Game, req: Dictionary) -> int:
	var pl: Dictionary = piano[req.p]
	var k: String = req.kind
	if k == "card" and not req.get("scarto", false) and pl.has("carta") and req.text.contains("coperta"):
		for i in req.opts.size():
			if req.opts[i].card == pl.carta:
				return i
		push_error("carta %d non giocabile" % pl.carta)
	if k == "speed" and pl.has("vel"):
		for i in req.opts.size():
			if req.opts[i].v == pl.vel:
				return i
	if k == "move" and pl.has("mossa"):
		var m: Array = pl.mossa.pop_front() if pl.mossa.size() > 0 else []
		if m.size() == 2:
			for i in req.opts.size():
				if req.opts[i].pos == m[0] and req.opts[i].face == m[1]:
					return i
			push_error("mossa %s non disponibile fra %s" % [m, req.opts])
		pl["ultime_mosse"] = req.opts
	if k == "move":
		pl["ultime_mosse"] = req.opts
		for i in req.opts.size():
			if req.opts[i].pos == gg.F[req.p].pos and req.opts[i].face == gg.F[req.p].face:
				return i
	if pl.has(k):
		var v = pl[k]
		if v is Array:
			return v.pop_front() if v.size() > 0 else 0
		return int(v)
	return 0


func nuovo(c0 := "warrior", c1 := "ronin") -> void:
	g = Game.new()
	g.deciders = [_decidi, _decidi]
	registro = []
	g.logged.connect(func(t): registro.append(t))
	g.prepara({"seed": 3, "players": [{"char": c0}, {"char": c1}]})
	piano = [{}, {}]
	# posizioni di base: uno di fronte all'altro, adiacenti, al centro
	metti(0, Vector2i(3, -2), 2)
	metti(1, Vector2i(4, -2), 5)


func metti(p: int, pos: Vector2i, face: int) -> void:
	g.F[p].pos = pos
	g.F[p].face = face


func mano(p: int, ids: Array) -> void:
	var f: Dictionary = g.F[p]
	for id in ids:
		if not f.hand.has(id):
			f.deck.erase(id)
			f.hand.append(id)


func ok(cond: bool, nome: String) -> void:
	if cond:
		print("  ok  ", nome)
	else:
		falliti += 1
		printerr("  FALLITO  ", nome)
		for r in registro:
			printerr("      | ", r)


func turno(c0: int, c1: int) -> void:
	piano[0]["carta"] = c0
	piano[1]["carta"] = c1
	for pc in [[0, c0], [1, c1]]:
		var ff: Dictionary = g.F[pc[0]]
		if ff.ai:
			ff.deck.erase(pc[1])
			ff.discard.erase(pc[1])
			ff.deck.append(pc[1])
		else:
			mano(pc[0], [pc[1]])
	await g._turno()


func _initialize() -> void:
	var W := 0
	var R := 1

	print("Griglia: fronte e celle a distanza 2")
	ok(Hex.walk(Vector2i(3, -2), 2, "0") == Vector2i(4, -2), "la cella di fronte (orientamento 2) è a sud-est")
	ok(Hex.dist(Vector2i(0, 0), Hex.walk(Vector2i(0, 0), 0, "01")) == 2, "\"01\" è a distanza 2")
	ok(Hex.percorsi_bloccati(Vector2i(0, 0), Vector2i(0, -2), [Vector2i(0, -1)]), "percorso unico bloccato")
	ok(not Hex.percorsi_bloccati(Vector2i(0, 0), Vector2i(1, -2), [Vector2i(0, -1)]), "due percorsi: uno solo bloccato non basta")
	ok(not Hex.percorsi_bloccati(Vector2i(0, 0), Vector2i(0, -1), []), "adiacenti: nessun percorso da bloccare")

	print("Terreno")
	nuovo()
	var dav := Hex.walk(Vector2i(3, -2), 2, "0")
	var lontano := Hex.walk(Vector2i(3, -2), 2, "00")
	ok(g.in_vista(Vector2i(3, -2), 2, lontano), "senza terreno la linea di vista è libera")
	g.terreno[dav] = "carro"
	ok(not g._libera(dav, 0), "non si entra nel terreno")
	ok(not g.in_vista(Vector2i(3, -2), 2, lontano), "il terreno in mezzo blocca la linea di vista")
	ok(Hex.percorsi_bloccati(Vector2i(3, -2), lontano, g.terreno.keys()), "il terreno blocca un attacco a distanza 2 dietro di sé")
	var st0 := g.conta_stun(g.F[0])
	await g._urta(g.F[0], dav)
	ok(g.conta_stun(g.F[0]) == st0 + 1, "urtare il terreno stordisce")
	g.terreno.clear()
	ok(g.celle_terreno().size() == 35, "terreno: tutte le caselle libere sono valide (tranne quelle dei combattenti)")
	g.metti_terreno("torii", Hex.da_offset(3, 0), 0)
	ok(g.terreno.size() == 2 and not g.terreno.has(Hex.da_offset(3, 0)), "Torii: due colonne, il passaggio centrale resta libero")
	ok(g._libera(Hex.da_offset(3, 0), 0), "sotto il Torii si passa")
	g.terreno.clear()
	g.pezzi_terreno.clear()
	g.metti_terreno("fiamme", dav, 0)
	var w0: int = g.F[0].wounds
	await g._urta(g.F[0], dav)
	ok(g.F[0].wounds == w0 + 1, "Carro in fiamme: chi ci finisce contro prende una ferita")
	ok(g.terreno.size() == 2, "Carro in fiamme su due caselle")
	g.terreno.clear()
	g.pezzi_terreno.clear()
	g.metti_terreno("bambu", dav, 0)
	await g._urta(g.F[0], dav)
	ok(not g.terreno.has(dav) and g.F[0].hobbles.size() > 0, "Bambù: azzoppa e si spezza")
	g.terreno.clear()
	g.pezzi_terreno.clear()
	g.terreno[Hex.da_offset(3, 0)] = "torii"
	ok(g.celle_terreno().all(func(c): return Hex.dist(c, Hex.da_offset(3, 0)) > 2), "terreno a più di 2 caselle dagli altri pezzi")

	print("Attacco semplice e ordine d'iniziativa")
	nuovo()
	ok(not g.giocabile(g.F[W], 119), "senza focus il Fendente Selvaggio non è giocabile")
	ok(not g.giocabile(g.F[W], 55) and not g.giocabile(g.F[W], 54), "carte con Kamae richiesta o solo istantanee non si scelgono")
	g.F[W].focus = 1
	await turno(119, 127)
	ok(g.F[R].wounds == 2, "Fendente Selvaggio: 2 ferite sul fronte")
	ok(g.F[W].focus == 0 and g.F[W].kamae == "neutral", "Fendente: focus speso, torna Neutrale")
	ok(g.F[W].pos != Vector2i(3, -2) or g.conta_stun(g.F[W]) == 1, "Spinta Indietro: il Guerriero è spinto di 2 (o urta il bordo)")

	print("Blocco alla stessa iniziativa e 'se riuscito'")
	nuovo()
	piano[R]["vel"] = 5
	await turno(126, 123)   # il Guerriero non ha Colpo d'Elsa: uso Ronin attaccante
	nuovo("ronin", "warrior")
	piano[1]["vel"] = 5
	await turno(126, 123)   # Colpo d'Elsa (5) contro Respinta a 5
	ok(g.F[1].wounds == 0, "Respinta a 5 blocca Colpo d'Elsa a 5")
	ok(g.F[0].pos != Vector2i(3, -2) or g.conta_stun(g.F[0]) > 0, "blocco riuscito: l'attaccante viene spinto")
	nuovo("ronin", "warrior")
	piano[1]["vel"] = 4
	await turno(126, 123)
	ok(g.F[1].wounds == 1, "Respinta a 4 NON blocca un attacco a 5")
	ok(g.conta_stun(g.F[1]) == 1, "Colpo d'Elsa riuscito: bersaglio stordito")

	print("Blocco fuori arco")
	nuovo("ronin", "warrior")
	metti(1, Vector2i(4, -2), 2)   # il difensore dà le spalle
	piano[1]["vel"] = 5
	await turno(126, 123)
	ok(g.F[1].wounds == 1, "il blocco frontale non ferma un attacco alle spalle")

	print("Contrattacco (1a edizione): si gioca una carta Attacco")
	nuovo("ronin", "warrior")
	piano[1]["vel"] = 8
	piano[1]["counter"] = 1
	g.F[0].kamae = "determination"   # Falciata Montante: iniziativa alternativa 8
	mano(1, [64])
	mano(0, [60])
	g.F[0].deck.append(60)
	# Ronin non ha la 60: uso il Guerriero come attaccante contro un Guerriero
	nuovo("warrior", "warrior")
	g.F[0].kamae = "determination"
	piano[1]["vel"] = 8
	piano[1]["counter"] = 1
	mano(1, [64])
	await turno(60, 63)   # Falciata Montante a 8 contro Blocco Cinereo a 8 (contrattacco 8)
	ok(g.F[1].wounds == 0, "Blocco Cinereo blocca a 8")
	ok(g.F[0].wounds == 1, "contrattacco con Testata: 1 ferita all'attaccante")
	ok(g.F[1].discard.has(64), "la carta del contrattacco va negli scarti")

	print("Commit To Hit")
	nuovo()
	metti(1, Vector2i(5, -3), 5)    # avversario a distanza 2 in linea retta
	mano(0, [64])
	piano[0]["carta"] = 64
	piano[1]["carta"] = 23
	await g._turno()
	var mosse: Array = piano[0].get("ultime_mosse", [])
	ok(g.F[1].wounds == 1, "Testata: il passo facoltativo diventa obbligato per colpire")

	print("Kamae: Punto Focus")
	nuovo()
	g.F[W].kamae = "aggression"
	var res := {}
	g._esiti_kamae(g.F[W], "aggression", "aggression", 1, 0, res)
	ok(res.get("balance", -1) == 1 and res.get("determination", -1) == 1, "Guerriero da Aggressione: 1 ramo porta a Equilibrio o Determinazione con +1 focus")
	ok(res.has("neutral") and res.neutral == 0, "Guerriero da Aggressione: può tornare Neutrale")
	res = {}
	g._esiti_kamae(g.F[W], "balance", "balance", 1, 0, res)
	ok(res.keys().size() == 2 and res.has("determination"), "Guerriero da Equilibrio: solo Determinazione")
	res = {}
	g._esiti_kamae(g.F[R], "aggression", "aggression", 1, 0, res)
	ok(res.get("aggression", -1) == 1 and res.size() == 1, "Ronin da Aggressione: tocca il Punto Focus e torna (+1 focus)")
	res = {}
	g._esiti_kamae(g.F[R], "neutral", "neutral", 2, 0, res)
	ok(res.get("aggression", -1) == 1 and res.has("determination"), "Ronin da Neutrale con 2 rami")

	print("Azzoppamento")
	nuovo()
	g.F[W].hobbles = [1]
	await turno(116, 23)
	ok(registro.any(func(t): return t.contains("Guerriero: iniziativa [b]5")), "azzoppato: Mente Rapida passa da 6 a 5")

	print("Iniziativa divisa")
	nuovo("ronin", "warrior")
	metti(1, Vector2i(5, -2), 5)   # a distanza 2 davanti al Ronin
	await turno(29, 116)           # Spazzata Feroce 6 / parte 2 a 1
	ok(g.F[1].wounds == 1, "Spazzata Feroce colpisce a distanza 2")
	var i6 := -1
	var i1 := -1
	for k in registro.size():
		if registro[k].contains("Spazzata Feroce[/b] (parte 1)"):
			i6 = k
		if registro[k].contains("Spazzata Feroce[/b] (parte 2)"):
			i1 = k
	ok(i6 >= 0 and i1 > i6, "la seconda parte si risolve dopo, a iniziativa 1")

	print("Collisione da mossa obbligatoria")
	nuovo("ronin", "warrior")
	metti(0, Vector2i(0, 0), 5)    # Carica: passo avanti obbligatorio fuori dal campo
	g.F[0].kamae = "aggression"
	g.F[0].focus = 2
	await turno(26, 116)
	ok(g.conta_stun(g.F[0]) == 1, "passo obbligatorio fuori campo: 1 stordimento")
	ok(g.F[0].pos == Vector2i(0, 0), "chi collide non si muove")

	print("Sanguinamento e mazzo vuoto")
	nuovo()
	g.F[W].bleeds = 1
	var prima: int = g.F[W].deck.size()
	await turno(53, 23)
	ok(registro.any(func(t): return t.contains("sanguina")), "ferita sanguinante: scarta la cima del mazzo prima della pesca")
	nuovo()
	g.F[R].discard.append_array(g.F[R].deck)
	g.F[R].deck.clear()
	await turno(53, 23)
	ok(g.F[R].wounds >= 1, "mazzo vuoto: pescare costa una ferita")

	print("Solitario")
	g = Game.new()
	g.deciders = [_decidi, _decidi]
	registro = []
	g.logged.connect(func(t): registro.append(t))
	g.prepara({"seed": 4, "players": [{"char": "warrior"}, {"char": "ronin", "solo": true}]})
	piano = [{}, {}]
	var ia: Dictionary = g.F[1]
	ok(ia.deck.size() == 9 and ia.hand.is_empty() and ia.lim == 7, "mazzo Solo del Ronin: 4 carte firma + 5, limite ferite 7, nessuna mano")
	ok(ia.deck.has(1001) and ia.deck.has(1004) and not ia.deck.has(1991), "le carte firma ci sono, l'Incubo no")
	# Spazzata Feroce: il giocatore è a distanza 2 di fronte -> attacca senza muoversi
	metti(0, Vector2i(5, -2), 5)
	metti(1, Vector2i(3, -2), 2)
	ia.post = "off"
	ia.deck.erase(1004)
	ia.deck.append(1004)
	await turno(53, 1004)
	ok(g.F[0].wounds == 1, "Solo: Spazzata Feroce colpisce a distanza 2")
	# carta con OPPURE quando non può attaccare: usa la seconda parte e si avvicina
	metti(0, Vector2i(6, -3), 5)
	metti(1, Vector2i(1, 0), 0)
	ia.deck.append(1003)
	var prima_d: int = Hex.dist(g.F[0].pos, ia.pos)
	registro.clear()
	await turno(53, 1003)
	ok(registro.any(func(t): return t.contains("seconda parte")), "Solo: se non può attaccare usa la parte sotto l'OPPURE")
	ok(Hex.dist(g.F[0].pos, ia.pos) < prima_d, "Solo: si muove verso la distanza preferita")
	# stordimento: va nel mazzo, e quando esce fa saltare il turno
	g._stordisci(ia)
	ok(ia.deck.has(-1), "Solo: lo stordimento viene mischiato nel mazzo")
	ia.deck.erase(-1)
	ia.deck.append(-1)
	await turno(53, -1)
	ok(ia.stun_lato == 1 and not ia.deck.has(-1), "Solo: stordimento rivelato = turno saltato, messo da parte")
	var ia15: Dictionary = ia.duplicate(true)
	ia15.dead = false
	ia15.wounds = 0
	ia15.bleeds = 0
	g._danno(ia15, 0, 1)
	ok(ia15.wounds == 1 and ia15.bleeds == 0, "Solo 1.5: la ferita sanguinante vale come ferita")
	ia15.wounds = int(ia15.lim) - 1
	ia15.stun_lato = 1
	g._verifica_morte(ia15)
	ok(ia15.dead, "Solo 1.5: sconfitto quando gli stordimenti sono pari alle ferite rimaste")
	g.over = false
	# difesa: sceglie l'iniziativa dell'attacco del giocatore
	metti(0, Vector2i(3, -2), 2)
	metti(1, Vector2i(4, -2), 5)
	ia.deck.append(1002)
	var f0: int = g.F[1].wounds
	await turno(64, 1002)   # Testata: iniziativa 4, dentro l'intervallo 8-3 della difesa
	ok(registro.any(func(t): return t.contains("Ronin blocca")), "Solo: la difesa sceglie l'iniziativa dell'attacco e lo blocca")
	ok(g.F[1].wounds == f0, "Solo: l'attacco bloccato non ferisce")

	print("Allievo")
	nuovo("student", "warrior")
	ok(not g.giocabile(g.F[0], 45), "Obbedienza non è giocabile da Neutrale")
	g.F[0].kamae = "determination"
	ok(g.giocabile(g.F[0], 45) and g.giocabile(g.F[0], 46), "Obbedienza e Colpo della Roccia giocabili in Determinazione")
	g.F[0].kamae = "balance"
	var p0: Vector2i = g.F[0].pos
	var p1: Vector2i = g.F[1].pos
	await turno(49, 116)   # Scambio della Montagna (7) contro Mente Rapida (6)
	ok(g.F[0].pos == p1 and g.F[1].pos == p0, "Scambio della Montagna: i due si scambiano di posto")
	ok(g.F[0].focus == 1, "Scambio riuscito: +1 focus")
	nuovo("student", "warrior")
	g.F[1].focus = 2
	g.F[0].kamae = "determination"
	piano[0]["vel"] = 4
	await turno(45, 64)    # Obbedienza a 4 contro Testata (4)
	ok(g.F[0].wounds == 0 and g.F[0].focus == 1 and g.F[1].focus == 1, "Obbedienza: blocca e ruba 1 focus")
	ok(g.adv[0] == 0, "Obbedienza: l'Allievo prende il Vantaggio")
	nuovo("student", "warrior")
	metti(1, Vector2i(4, -2), 5)
	g.F[0].focus = 1
	piano[0]["yesno"] = 0
	await turno(48, 53)    # Cascata Fendente: seconda griglia a iniziativa 4 pagando 1 focus
	ok(g.F[1].wounds == 2 and g.F[0].focus == 0, "Cascata Fendente: secondo colpo a iniziativa 4 con 1 focus")

	print("Maestro")
	nuovo("master", "warrior")
	g.F[0].kamae = "aggression"
	g.F[0].face = 1        # la rotazione obbligatoria lo porta a guardare l'avversario
	await turno(19, 53)    # Taglio Magistrale in Aggressione: 2 ferite sul fronte
	ok(g.F[1].wounds == 2, "Taglio Magistrale in Aggressione: 2 ferite")
	nuovo("master", "warrior")
	metti(1, Vector2i(4, -2), 2)
	metti(0, Vector2i(3, -2), 2)
	g.F[0].focus = 1
	piano[0]["yesno"] = 0
	piano[0]["mossa"] = [[Vector2i(4, -3), 2]]   # passo in diagonale: il bersaglio resta a Fronte-Dx
	await turno(10, 116)   # Zanna Celata della Vipera (8)
	ok(g.F[1].wounds == 1 and (g.F[1].deck.has(-2) or g.F[1].hand.has(-2)), "Zanna Celata: 1 ferita e veleno nel mazzo del bersaglio")
	g.F[1].deck.erase(-2)
	g.F[1].hand.erase(-2)
	g.F[1].hand.append(-2)
	registro.clear()
	await turno(8, 53)
	ok(registro.any(func(t): return t.contains("Veleno Debilitante")) and not g.F[1].hand.has(-2), "Veleno in mano: va giocato per forza e poi sparisce")
	res = {}
	g._esiti_kamae(g.F[0], "neutral", "neutral", 1, 0, res)
	ok(res.get("aggression", -1) == 1 and res.get("balance", -1) == 1 and res.get("determination", -1) == 1, "Maestro da Neutrale: Punto Focus e poi una qualsiasi delle tre Kamae")

	print("Assassino")
	nuovo("assassin", "warrior")
	ok(g.F[0].lim == 4 and g.F[0].mano == 6, "Assassino: 4 ferite, mano 6")
	g.F[0].focus = 3
	await turno(220, 116)  # Puntura d'Ombra di fronte al bersaglio: requisito non soddisfatto
	ok(not g.F[1].dead, "Puntura d'Ombra: di fronte non colpisce")
	nuovo("assassin", "warrior")
	g.F[0].focus = 3
	g.F[0].occ = true
	metti(1, Vector2i(4, -2), 2)   # il bersaglio dà le spalle
	await turno(220, 53)
	ok(g.F[1].dead, "Puntura d'Ombra alle spalle: esecuzione")
	ok(registro.any(func(t): return t.contains("Assassino: iniziativa [b]9")), "Occultato: iniziativa 9")
	ok(not g.F[0].occ, "attacco riuscito: l'Assassino si rivela")
	nuovo("assassin", "warrior")
	await turno(221, 53)   # Passo nell'Ombra
	ok(g.F[0].occ, "Passo nell'Ombra: entra in Occultamento")
	g._danno(g.F[0], 1, 0)
	ok(not g.F[0].occ, "una ferita fa perdere l'Occultamento")

	print("Monaco")
	nuovo("monk", "warrior")
	ok(not g.giocabile(g.F[0], 264) and not g.giocabile(g.F[0], 263), "Mente e Corpo Illuminati non si scelgono come carta del turno")
	g.F[0].focus = 1
	g.F[0].hand = [260, 133, 264]
	piano[0]["yesno"] = [0, 1]     # sì al focus, no allo stordimento per cercare
	await turno(133, 53)   # Yari (arma, non del Monaco): scarta Mente Illuminata
	ok(g.F[0].illum.has(264) and g.F[0].mano == 6 and g.F[0].focus == 0, "Mente Illuminata scartata dall'arma: entra in gioco con 1 focus, mano +1")
	nuovo("monk", "warrior")
	g.F[0].focus = 2
	g.F[0].wounds = 4
	mano(0, [263])
	g.F[1].kamae = "aggression"
	piano[0]["instant"] = 1
	piano[0]["yesno"] = 1
	await turno(260, 64)   # Testata: 1 ferita che sarebbe la quinta
	ok(not g.F[0].dead and g.F[0].wounds == 4 and g.F[0].lim == 6, "Corpo Illuminato: la ferita diventa stordimento, limite ferite 6")
	ok(g.F[0].kamae == "determination" and g.F[0].illum.has(263), "Corpo Illuminato resta in gioco e porta in Determinazione")
	nuovo("monk", "warrior")
	g.F[0].kamae = "balance"
	g.F[0].focus = 2
	ok(not g.giocabile(g.F[0], 262), "Squarcio dell'Onda Zen: servono 3 carte Illuminate")
	g.F[0].illum = [263, 264, 265]
	ok(g.giocabile(g.F[0], 262), "con 3 Illuminate in gioco si può giocare")

	print("Yasuke")
	nuovo("yasuke", "warrior")
	ok(g.F[0].hand.has(350) and g.F[0].hand.has(136), "Yasuke: due armi in mano")
	ok(not g.giocabile(g.F[0], 362), "Sbilanciamento non si sceglie come carta del turno")
	g.F[0].kamae = "determination"
	piano[0]["vel"] = 8
	piano[0]["speed"] = [0, 1]    # parte 1 a 8, parte 2 a 4
	piano[0]["counter"] = 1
	g.F[0].hand = [349, 350, 136, 362]
	g.F[1].kamae = "determination"   # Falciata Montante a iniziativa 8
	await turno(354, 60)
	ok(g.F[0].wounds == 0, "Anima Devota blocca a 8")
	ok(registro.any(func(t): return t.contains("contrattacca")), "Anima Devota: contrattacco a 8")
	ok(g.F[0].hand.has(350) or g.F[0].discard.has(362), "la carta del contrattacco: l'arma torna in mano, Sbilanciamento va negli scarti")

	print("Yojimbo")
	nuovo("yojimbo", "warrior")
	for k in ["reazione", "sangue", "concentrazione", "furore", "attrezzi"]:
		g.F[0].contr[k] = {"done": false, "rot": 0, "mai": false, "visti": [], "via": false}
	metti(1, Vector2i(5, -2), 5)   # a distanza 2
	await turno(325, 53)           # Lancio di Senbon (4) contro una carta a iniziativa 0
	ok(g.F[1].bleeds == 1, "Lancio di Senbon: sanguinante a distanza 2 su chi ha iniziativa inferiore")
	ok(g.F[0].contr.sangue.done, "contratto Primo Sangue completato")
	ok(g.F[0].contr.attrezzi.rot == 1, "Attrezzi del Mestiere: primo effetto di stato inflitto")
	nuovo("yojimbo", "warrior")
	metti(1, Vector2i(5, -2), 5)
	await turno(325, 62)           # contro Arco Respingente (7): iniziativa superiore
	ok(g.F[1].bleeds == 0, "Lancio di Senbon: non colpisce chi ha iniziativa superiore")
	nuovo("yojimbo", "warrior")
	for k in ["reazione", "sangue", "concentrazione", "furore", "attrezzi"]:
		g.F[0].contr[k] = {"done": true, "rot": 0, "mai": true, "visti": [], "via": false}
	g.F[0].contr.furore.done = false
	g.F[0].contr.furore.mai = false
	g._contratto(g.F[0], "furore")
	ok(g.over and g.winner == 0, "cinque contratti completati: lo Yojimbo vince")

	print("Wakou, Onna-Bugeisha, Navigatore")
	nuovo("wakou", "warrior")
	ok(g.F[0].lim == 7 and g.F[0].mano == 4, "Wakou: 7 ferite, mano 4")
	var dritto: int = g._stati(Vector2i(2, -1), 2, [{"m": "step", "dirs": [5, 1], "n": 2, "opt": true}], 1).ok.size()
	var storto: int = g._stati(Vector2i(2, -1), 2, [{"m": "step", "dirs": [5, 1], "n": 2, "opt": true}], 0).ok.size()
	ok(storto > dritto, "Ubriaco: può cambiare direzione fra un passo e l'altro")
	nuovo("onna", "warrior")
	ok(not g.giocabile(g.F[0], 296) and not g.disperata(g.F[0]), "Onna: Abbraccio Silenzioso richiede Disperazione")
	g.F[0].wounds = 3
	g.F[0].focus = 3
	ok(g.disperata(g.F[0]) and g.giocabile(g.F[0], 296), "Disperazione a 2 ferite dalla sconfitta")
	nuovo("sailor", "warrior")
	ok(not g.giocabile(g.F[0], 281), "Lancio di Pugnale richiede la Kamae a Distanza")
	g.F[0].kamae = "ranged"
	g.F[0].focus = 1
	metti(1, Vector2i(5, -2), 5)
	piano[0]["yesno"] = 1
	await turno(279, 53)   # Polvere Nera a iniziativa 4 contro iniziativa 0
	ok(g.F[1].wounds == 4, "La Temuta Polvere Nera: ferite pari alla differenza di iniziativa (4)")

	print("Ashigaru e Hachiko")
	nuovo("ashigaru", "warrior")
	ok(g.F.size() == 3 and g.F[2].cane and g.F[2].owner == 0 and g.F[2].lim == 2, "Hachiko è una seconda pedina dell'Ashigaru, con 2 ferite")
	metti(2, Vector2i(4, -3), 3)   # Hachiko a nord del Guerriero, rivolto verso di lui
	g.F[2].kamae = "aggression"
	g.F[2].deck = [256, 253]
	g.F[0].focus = 2
	await turno(236, 53)
	ok(g.F[1].wounds + g.F[1].bleeds == 1, "la carta di Hachiko si risolve e colpisce")
	ok(g.F[2].discard.size() == 2 and not g.F[2].discard.has(4253), "delle due carte guardate una è giocata e una scartata")
	g._stordisci(g.F[2])
	ok(g.F[2].deck.has(-1), "lo stordimento di Hachiko va nel suo mazzo")
	g._danno(g.F[2], 2, 0)
	ok(g.F[2].dead and not g.over and g.F[0].mano == 6, "Hachiko sconfitto: la partita continua, l'Ashigaru ha mano 6")
	g._danno(g.F[0], 4, 0)
	ok(g.over and g.winner == 1, "sconfitti entrambi: vince l'avversario")

	print("Ninja")
	nuovo("ninja", "warrior")
	g.F[0].occ = false
	metti(1, Vector2i(6, -3), 5)
	piano[0]["hex"] = 0
	await turno(170, 53)
	ok(g.trappole.size() == 1, "Lancio di Piedi di Corvo: un Piede di Corvo sul campo")
	var dove: Vector2i = g.trappole.keys()[0]
	g.F[1].pos = dove
	g._ev({"t": "move", "p": 1})
	ok(g.F[1].wounds == 1 and g.F[1].hobbles.size() == 1 and g.trappole.is_empty(), "chi entra nella casella prende 1 ferita e un azzoppamento; il Piede di Corvo è rimosso")
	nuovo("ninja", "warrior")
	g.F[0].occ = true
	metti(1, Vector2i(6, -3), 5)
	await turno(170, 53)
	var tipi: Array = g.trappole.values()
	ok(tipi.size() == 3 and tipi.count("diversivo") == 1 and tipi.count("innesco") == 2, "da Occultato: 3 segnalini Trappola, 1 Diversivo e 2 Inneschi")
	ok(not g.giocabile(g.F[1], 166), "Trappola del Tiratore Lunare richiede Occultamento")

	print("Solitario in coppia")
	g = Game.new()
	g.deciders = [_decidi, _decidi]
	g.prepara({"seed": 6, "players": [{"char": "warrior"}, {"char": "ashigaru", "solo": true}]})
	ok(g.F.size() == 3 and g.F[2].ai and g.F[2].owner == 1 and g.F[2].deck.size() == 5 and g.F[1].lim == 3 and g.F[2].lim == 3,
		"Ashigaru e Hachiko avversari: due pedine IA, 3 ferite ciascuna, Hachiko con le sue 5 carte")
	g._danno(g.F[1], 3, 0)
	ok(g.F[1].dead and not g.over, "sconfitto l'Ashigaru la partita continua")
	g._danno(g.F[2], 3, 0)
	ok(g.over and g.winner == 0, "sconfitti entrambi: vittoria")

	print("Tutte le carte hanno un testo")
	for c in Carte.db().cards.values():
		if Carte.testo(c).contains("?"):
			ok(false, "testo incompleto: " + c.name)
	print("FALLITI: %d" % falliti)
	quit(1 if falliti > 0 else 0)
