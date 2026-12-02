-- Règles pures de la Mort (docs/design.md « La Mort », concept v2 #140, #142) : voilée / révélée (état, durées,
-- vitesses, ce qu'elle peut faire), rôle effectif pour les actions de lumière, et réglages du disjoncteur et des
-- ampoules (v1, gardés jusqu'à leur remplacement).
-- Voilée : invisible (seules des traces de près et un trouble dans le faisceau d'une lampe la trahissent,
-- Shared.DeathLook), rapide, souffle sur les pièges, ne frappe pas. Révélée : le vrai
-- modèle et la faux, vitesse normale, fauche, ne souffle plus. Se révéler prend REVEAL_TIME (au pas, sans frapper),
-- suivi de RAISE_TIME de faux dressée (révélée, toujours au pas, sans frapper : itération 4, premier coup possible au
-- bout de 2 s) ; se voiler VEIL_TIME (immobile), suivi d'une recharge avant la révélation suivante. La lumière ne ralentit plus la
-- Mort et ne lui retire aucun pouvoir (règle v1 « exposée » retirée, #142).
-- Bac à sable (Studio, hors manche) : le joueur DebugDeath joue la Mort, les autres des mortels ; jeu publié hors
-- manche : personne n'agit sur la lumière.
local DeathRules = {}

-- Vitesse d'un mortel (vitesse par défaut de Roblox)
DeathRules.MORTAL_SPEED = 16

-- Voilée / révélée (#142) : état publié sur la Mort (attribut LightAttributes.Veil)
DeathRules.Veil = table.freeze({
	Veiled = "Veiled", -- voilée : invisible, rapide, souffle
	Revealing = "Revealing", -- se révèle : capuche rabattue, cape qui se déploie, au pas, sans frapper
	Raised = "Raised", -- faux dressée : révélée (vrai modèle), la faux se met en garde, au pas, sans frapper
	Revealed = "Revealed", -- révélée : vrai modèle, faux, fauche
	Veiling = "Veiling", -- se voile : immobile, la cape se referme et se dissout
})
local Veil = DeathRules.Veil

-- Réglages de départ (docs/design.md), à ajuster en test : vitesses (studs/s), durées et recharge (secondes), portée
-- du signal de révélation pour les mortels (studs)
DeathRules.SPEED = table.freeze({
	[Veil.Veiled] = 22,
	[Veil.Revealing] = 6, -- au pas
	[Veil.Raised] = 6, -- au pas
	[Veil.Revealed] = 18.5,
	[Veil.Veiling] = 0, -- immobile
})
DeathRules.SPEED_VEILED = DeathRules.SPEED[Veil.Veiled]
DeathRules.SPEED_REVEALED = DeathRules.SPEED[Veil.Revealed]
DeathRules.REVEAL_TIME = 1.2
DeathRules.RAISE_TIME = 0.8
DeathRules.VEIL_TIME = 2
DeathRules.REVEAL_COOLDOWN = 4
DeathRules.REVEAL_SIGNAL_RADIUS = 25

-- Disjoncteur (cave) : une seule aile coupée à la fois, recharge après chaque rétablissement
DeathRules.BREAKER_COOLDOWN = 20
DeathRules.CUT_HOLD = 1
DeathRules.RESTORE_HOLD = 3
DeathRules.BREAKER_DISTANCE = 8
-- Ampoules : toute la pièce grille d'un coup, recharge entre deux pièces
DeathRules.BURN_COOLDOWN = 20
DeathRules.BURN_HOLD = 1.5
DeathRules.LAMP_DISTANCE = 16
-- Marge de latence acceptée par le serveur sur la distance d'une action déclenchée par le client
DeathRules.DISTANCE_TOLERANCE = 4
-- Marge de latence acceptée par le serveur sur la durée de maintien d'une invite (secondes)
DeathRules.HOLD_TOLERANCE = 0.25
-- Au-delà de la durée de maintien plus ce délai, le début de maintien enregistré est périmé (secondes)
DeathRules.HOLD_STALE = 1.5

-- Cette méthode permet de savoir si un maintien d'invite est valable lorsque le serveur reçoit son déclenchement :
-- `elapsed` (nil si inconnu) atteint la durée, latence près, sans être périmé ; sans maintien, toujours valable.
function DeathRules.isHoldValid(elapsed: number?, hold: number): boolean
	if hold <= 0 then
		return true
	end
	return elapsed ~= nil and elapsed >= hold - DeathRules.HOLD_TOLERANCE and elapsed <= hold + DeathRules.HOLD_STALE
end

-- Rôle effectif pour la lumière (attribut LightRole du joueur)
DeathRules.Role = table.freeze({ Death = "Death", Mortal = "Mortal" })

export type RoleContext = {
	running: boolean, -- une manche est en cours
	matchRole: string?, -- Match.Role du joueur dans la manche
	alive: boolean, -- mortel vivant (pas en agonie, mort ni sauvé)
	isStudio: boolean,
	debugDeath: boolean, -- attribut DebugDeath : jouer la Mort sans manche (Studio)
}

-- Cette méthode permet de décider qui agit comme la Mort ou comme mortel sur la lumière lorsque la manche change :
-- en manche, selon le rôle tiré (un mortel doit être vivant), sinon selon le bac à sable ci-dessus.
function DeathRules.lightRole(ctx: RoleContext): string?
	if ctx.running then
		if ctx.matchRole == DeathRules.Role.Death then
			return DeathRules.Role.Death
		elseif ctx.matchRole == DeathRules.Role.Mortal and ctx.alive then
			return DeathRules.Role.Mortal
		end
		return nil
	end
	if ctx.isStudio then
		return if ctx.debugDeath then DeathRules.Role.Death else DeathRules.Role.Mortal
	end
	return nil
end

-- Cette méthode permet de savoir si la Mort peut préparer un piège à un endroit lorsque #5 lance une préparation :
-- jamais dans la lumière ambiante.
function DeathRules.canPrepare(illumination, position: Vector3): boolean
	return not illumination:isLit(position)
end

export type VeilState = {
	state: string, -- DeathRules.Veil
	since: number, -- instant (horloge du serveur) où l'état a commencé
	readyAt: number, -- instant à partir duquel la Mort peut se révéler (recharge après le voile)
	hold: number?, -- debug : transition figée à cette avancée (0 à 1), nil sinon
}

-- Cette méthode permet de créer l'état de voile lorsque la Mort prend le rôle : voilée, prête à se révéler.
function DeathRules.newVeil(now: number): VeilState
	return { state = Veil.Veiled, since = now, readyAt = now, hold = nil }
end

-- Cette méthode permet de donner la durée d'une transition (0 pour un état stable) lorsque son avancée est calculée.
function DeathRules.veilDuration(state: string): number
	if state == Veil.Revealing then
		return DeathRules.REVEAL_TIME
	elseif state == Veil.Raised then
		return DeathRules.RAISE_TIME
	elseif state == Veil.Veiling then
		return DeathRules.VEIL_TIME
	end
	return 0
end

-- Cette méthode permet de donner l'avancée (0 à 1) de l'état en cours à l'instant `now` lorsqu'une transition se joue
-- (1 pour un état stable) ; une avancée figée (debug) passe avant le temps.
function DeathRules.veilProgress(v: VeilState, now: number): number
	if v.hold then
		return math.clamp(v.hold, 0, 1)
	end
	local duration = DeathRules.veilDuration(v.state)
	if duration <= 0 then
		return 1
	end
	return math.clamp((now - v.since) / duration, 0, 1)
end

-- Cette méthode permet de demander la bascule lorsque la Mort appuie sur sa touche : voilée et rechargée, elle se
-- révèle ; révélée, elle se voile ; refusée pendant une transition, pendant la recharge ou immobilisée (lutte pour
-- une âme). Renvoie si la bascule a eu lieu et la raison d'un refus.
function DeathRules.toggleVeil(v: VeilState, now: number, rooted: boolean?): (boolean, string?)
	if rooted then
		return false, "ta faux tient une âme"
	end
	if v.state == Veil.Veiled then
		if now < v.readyAt then
			return false, string.format("révélation possible dans %.1f s", v.readyAt - now)
		end
		v.state, v.since, v.hold = Veil.Revealing, now, nil
		return true
	elseif v.state == Veil.Revealed then
		v.state, v.since, v.hold = Veil.Veiling, now, nil
		return true
	end
	return false, "transition en cours"
end

-- Cette méthode permet d'avancer l'état de voile lorsque le temps passe : une transition finie donne l'état suivant
-- (révélation -> faux dressée -> révélée, ou voilée avec la recharge), plusieurs d'un coup si une frame a sauté ; une
-- transition figée (debug) ne finit pas. Renvoie si l'état a changé.
function DeathRules.stepVeil(v: VeilState, now: number): boolean
	local changed = false
	while not v.hold and DeathRules.veilProgress(v, now) >= 1 do
		if v.state == Veil.Revealing then
			v.state, v.since = Veil.Raised, v.since + DeathRules.REVEAL_TIME
		elseif v.state == Veil.Raised then
			v.state, v.since = Veil.Revealed, v.since + DeathRules.RAISE_TIME
		elseif v.state == Veil.Veiling then
			v.state, v.since = Veil.Veiled, v.since + DeathRules.VEIL_TIME
			v.readyAt = v.since + DeathRules.REVEAL_COOLDOWN
		else
			break
		end
		changed = true
	end
	return changed
end

-- Cette méthode permet d'imposer un état lorsque le debug le demande (Studio, attribut DebugDeathVeil) : "Veiled",
-- "Revealed" (stables, sans recharge), "Revealing", "Raised" ou "Veiling" (transition depuis maintenant), suivis de
-- ":<avancée 0..1>" pour figer la transition (captures). Renvoie false si la valeur n'est pas comprise.
function DeathRules.forceVeil(v: VeilState, value: any, now: number): boolean
	if type(value) ~= "string" then
		return false
	end
	local name, amount = string.match(value, "^(%a+):?([%d%.]*)$")
	if not name or not Veil[name] then
		return false
	end
	local hold = tonumber(amount)
	local duration = DeathRules.veilDuration(name)
	v.state = name
	v.hold = if duration > 0 and hold then math.clamp(hold, 0, 1) else nil
	v.since = now - (if v.hold then v.hold * duration else 0)
	v.readyAt = now
	return true
end

-- Cette méthode permet de lire l'âge de l'état de voile publié (secondes depuis son début) lorsqu'un client cale une
-- animation dessus : `at` (attribut DeathVeilAt, horloge du serveur), `hold` (DeathVeilHold : transition figée par le
-- debug, l'âge vaut alors sa part de la durée) ; jamais négatif.
function DeathRules.veilAge(state: string?, at: any, hold: any, now: number): number
	if type(hold) == "number" and state then
		return math.clamp(hold, 0, 1) * DeathRules.veilDuration(state)
	end
	if type(at) == "number" then
		return math.max(now - at, 0)
	end
	return 0
end

-- Cette méthode permet de donner la vitesse de marche de la Mort dans un état de voile.
function DeathRules.speedOf(state: string): number
	return DeathRules.SPEED[state] or DeathRules.SPEED_VEILED
end

-- Cette méthode permet de savoir si la Mort peut souffler sur un piège (ou y travailler) dans cet état : voilée
-- seulement.
function DeathRules.canBlow(state: string?): boolean
	return state == nil or state == Veil.Veiled
end

-- Cette méthode permet de savoir si la Mort peut frapper ou faucher dans cet état : révélée seulement (pas pendant
-- la révélation ni la faux dressée).
function DeathRules.canStrike(state: string?): boolean
	return state == Veil.Revealed
end

-- Cette méthode permet de savoir si le vrai modèle de la Mort est pleinement montré dans cet état : faux dressée ou
-- révélée (la révélation et le voile sont des fondus, Shared.DeathLook).
function DeathRules.isShown(state: string?): boolean
	return state == Veil.Raised or state == Veil.Revealed
end

-- Changement de corps à faire sur un personnage (#73) : revêtir le modèle de la Mort ou rendre l'avatar du joueur
DeathRules.BodyChange = table.freeze({ Dress = "Dress", Undress = "Undress" })

-- Cette méthode permet de décider du corps d'un personnage lorsque son rôle de lumière ou le personnage change : le
-- joueur Mort porte le modèle de la Mort, tout autre joueur son avatar ; nil s'il n'y a rien à changer.
function DeathRules.bodyChange(role: string?, wearsDeathBody: boolean): string?
	local isDeath = role == DeathRules.Role.Death
	if isDeath and not wearsDeathBody then
		return DeathRules.BodyChange.Dress
	elseif not isDeath and wearsDeathBody then
		return DeathRules.BodyChange.Undress
	end
	return nil
end

return DeathRules
