-- Règles pures de la faux en deux coups (#144, docs/design.md « Frapper : la faux en deux coups »), sans Instance
-- Roblox (testables sous Lune) :
-- - le coup de la Mort : seulement révélée (DeathRules.canStrike), armé visible (WINDUP), puis la frappe tranche au
--   bout de l'armé ; raté : récupération (RECOVER) ; touché : la Mort s'arrête et essuie la faux (WIPE) ;
-- - le touché : portée RANGE (distance horizontale entre les racines), cône étroit devant elle (CONE, demi-angle,
--   élargi par le gabarit de la cible de près), même étage (VERTICAL_REACH) ; la ligne de vue est vérifiée par le
--   serveur (Shared.LineOfSight) ;
-- - le coup reçu : un mortel vivant non marqué est marqué (poussée de vitesse BOOST_SPEED pendant BOOST_TIME), un
--   marqué tombe en agonie (accident, MatchService:accident) ;
-- - relever un marqué : un autre mortel, à côté de lui (HELP_DISTANCE), tient HELP_TIME sans que l'un ou l'autre ne
--   bouge (HELP_MOVE).
-- Le serveur applique ces règles (Server.DeathController pour le coup, Server.ScytheService pour le touché, la marque
-- et la relève) et les publie par attributs (Shared.ScytheAttributes).
local DeathRules = require(script.Parent.DeathRules)

local Scythe = {}

-- Coup de faux (valeurs de départ de docs/design.md, à ajuster en test) : portée (studs), demi-angle du cône
-- (radians), écart de hauteur toléré entre les racines (studs), rayon prêté à la cible de près (studs : un mortel collé
-- à la Mort, un peu de côté, est dans le cône), durées (secondes)
Scythe.RANGE = 7
Scythe.CONE = math.rad(25)
Scythe.VERTICAL_REACH = 5
Scythe.TARGET_RADIUS = 1.5
Scythe.WINDUP = 0.4
Scythe.RECOVER = 1.5
Scythe.WIPE = 2
-- Mortel marqué : poussée de vitesse pour fuir (studs/s, secondes) ; un mortel court à DeathRules.MORTAL_SPEED
Scythe.BOOST_SPEED = 22
Scythe.BOOST_TIME = 2
-- Relever un marqué : maintien (secondes), portée de l'invite (studs), dérive tolérée de chacun pendant le maintien
-- (studs, horizontale)
Scythe.HELP_TIME = 8
Scythe.HELP_DISTANCE = 6
Scythe.HELP_MOVE = 1.5

-- Phases d'un coup (attribut DeathSwing ; nil : prête)
Scythe.Phase = table.freeze({
	WindUp = "WindUp", -- armé : la faux recule, la frappe part au bout de WINDUP
	Recover = "Recover", -- raté : pas d'autre coup pendant RECOVER
	Wipe = "Wipe", -- touché : la Mort s'arrête et essuie la faux pendant WIPE
})
local Phase = Scythe.Phase

-- Issue d'un coup reçu par un mortel vivant
Scythe.Outcome = table.freeze({
	Mark = "Mark", -- 1er coup : marqué (trébuche, poussée de vitesse, écran gris)
	Down = "Down", -- 2e coup : agonie (accident ; mort sans agonie s'il a déjà été ranimé)
})

export type Swing = {
	phase: string?, -- Scythe.Phase, nil : prête
	at: number?, -- début du dernier coup (horloge du serveur)
	landedAt: number?, -- instant où sa frappe a tranché
	hit: boolean?, -- le dernier coup a touché (nil pendant l'armé)
}

-- Cette méthode permet de créer l'état du coup lorsque la Mort prend le rôle : prête, aucun coup encore.
function Scythe.newSwing(): Swing
	return { phase = nil, at = nil, landedAt = nil, hit = nil }
end

-- Cette méthode permet de donner l'instant où la phase en cours se termine lorsque le serveur avance ou que le HUD
-- affiche le temps restant (nil : prête).
function Scythe.phaseEnd(phase: string?, at: number?, landedAt: number?): number?
	if phase == Phase.WindUp and at then
		return at + Scythe.WINDUP
	elseif phase == Phase.Recover and landedAt then
		return landedAt + Scythe.RECOVER
	elseif phase == Phase.Wipe and landedAt then
		return landedAt + Scythe.WIPE
	end
	return nil
end

-- Cette méthode permet de lancer un coup lorsque la Mort le demande (clic, bot, debug) : révélée seulement, et pas
-- pendant un autre coup (armé, récupération, essuie). Renvoie si le coup part et la raison d'un refus.
function Scythe.begin(swing: Swing, now: number, veil: string?): (boolean, string?)
	if not DeathRules.canStrike(veil) then
		return false, "frapper : seulement révélée, faux prête"
	end
	if swing.phase == Phase.WindUp then
		return false, "coup déjà armé"
	elseif swing.phase == Phase.Recover then
		return false, "faux en récupération"
	elseif swing.phase == Phase.Wipe then
		return false, "tu essuies ta faux"
	end
	swing.phase, swing.at, swing.landedAt, swing.hit = Phase.WindUp, now, nil, nil
	return true
end

-- Cette méthode permet d'avancer le coup lorsque le temps passe : renvoie "Land" quand l'armé est fini (le serveur
-- décide alors du touché et appelle Scythe.land), "Ready" quand la récupération ou l'essuie se termine, nil sinon.
function Scythe.step(swing: Swing, now: number): string?
	local ends = Scythe.phaseEnd(swing.phase, swing.at, swing.landedAt)
	if not ends or now < ends then
		return nil
	end
	if swing.phase == Phase.WindUp then
		return "Land"
	end
	swing.phase = nil
	return "Ready"
end

-- Cette méthode permet de finir la frappe lorsque le serveur a décidé du touché : essuie si elle a touché, récupération
-- sinon, comptées depuis la fin de l'armé (une frame en retard ne les rallonge pas).
function Scythe.land(swing: Swing, hit: boolean)
	swing.landedAt = (swing.at or 0) + Scythe.WINDUP
	swing.hit = hit
	swing.phase = if hit then Phase.Wipe else Phase.Recover
end

-- Cette méthode permet d'annuler un coup lorsque la Mort cesse d'être révélée pendant l'armé (dissipée), que sa faux
-- tient une âme ou qu'elle perd le rôle : prête, sans récupération, début effacé (les clients ne jouent pas la frappe).
function Scythe.cancel(swing: Swing)
	swing.phase, swing.at, swing.landedAt, swing.hit = nil, nil, nil, nil
end

-- Cette méthode permet de savoir si un coup interdit de basculer le voile lorsque la Mort appuie sur sa touche : pendant
-- l'armé (le coup est engagé) et pendant l'essuie (elle est arrêtée).
function Scythe.blocksVeil(phase: string?): boolean
	return phase == Phase.WindUp or phase == Phase.Wipe
end

-- Cette méthode permet de donner la vitesse de la Mort pendant un coup lorsque le serveur la règle : arrêtée pendant
-- l'essuie, nil sinon (vitesse de son état de voile).
function Scythe.speedDuring(phase: string?): number?
	return if phase == Phase.Wipe then 0 else nil
end

-- Cette méthode permet de savoir si une cible est touchée par la faux lorsque la frappe tranche : `origin` et `look`
-- (regard de la Mort, seule sa direction horizontale compte), `target` (racine du mortel). Renvoie le touché et la
-- distance horizontale.
function Scythe.inCone(origin: Vector3, look: Vector3, target: Vector3): (boolean, number)
	local offset = target - origin
	local flat = Vector3.new(offset.X, 0, offset.Z)
	local distance = flat.Magnitude
	if distance > Scythe.RANGE or math.abs(offset.Y) > Scythe.VERTICAL_REACH then
		return false, distance
	end
	if distance < 1e-3 then
		return true, distance
	end
	local forward = Vector3.new(look.X, 0, look.Z)
	if forward.Magnitude < 1e-6 then
		return false, distance
	end
	local cos = math.clamp(forward.Unit:Dot(flat.Unit), -1, 1)
	local angle = math.acos(cos)
	-- de près, le corps de la cible déborde du rayon central : l'angle sous lequel on voit son gabarit s'ajoute au cône
	local widen = math.atan(Scythe.TARGET_RADIUS / distance)
	return angle <= Scythe.CONE + widen and cos > 0, distance
end

-- Cette méthode permet de choisir la cible d'une frappe lorsque plusieurs mortels sont devant la Mort : la plus proche
-- dans le cône (`candidates` : { position, ... }), nil si aucune.
function Scythe.pickTarget<T>(origin: Vector3, look: Vector3, candidates: { T }): T?
	local best, bestDistance = nil, math.huge
	for _, candidate in candidates do
		local hit, distance = Scythe.inCone(origin, look, (candidate :: any).position)
		if hit and distance < bestDistance then
			best, bestDistance = candidate, distance
		end
	end
	return best
end

-- Cette méthode permet de donner l'issue d'un coup reçu par un mortel vivant lorsqu'il est touché (faux, ou mort par
-- Roblox #48) : marqué la première fois, agonie s'il l'était déjà.
function Scythe.outcome(marked: boolean): string
	return if marked then Scythe.Outcome.Down else Scythe.Outcome.Mark
end

-- Cette méthode permet de savoir si une relève tient toujours lorsque le serveur la surveille : ni le mortel qui
-- relève ni le marqué n'ont dérivé de plus de HELP_MOVE (horizontalement) depuis le début du maintien.
function Scythe.helpIntact(helperFrom: Vector3, helperNow: Vector3, markedFrom: Vector3, markedNow: Vector3): boolean
	-- Cette méthode permet de mesurer le déplacement horizontal d'un personnage lorsque la relève est vérifiée.
	local function drift(a: Vector3, b: Vector3): number
		return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
	end
	return drift(helperFrom, helperNow) <= Scythe.HELP_MOVE and drift(markedFrom, markedNow) <= Scythe.HELP_MOVE
end

return Scythe
