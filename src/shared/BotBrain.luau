-- Comportements des faux joueurs de debug qui jouent (#66), règles pures (testables sous Lune) : choix de l'objectif
-- d'un bot d'après ce qu'il voit, puis machine à états d'une action (aller, tenir, agir). Server.BotDriver fournit les
-- vues (clés, voiture, sortie, pièges, agonisants) et applique les actions par les API des services.
-- Comportements simples et lisibles, pas une IA : de quoi jouer une manche seul.
-- - Mortel vivant : sortie ouverte -> y courir ; voiture démarrable -> la démarrer ; sinon la clé la plus proche
--   parmi celles qu'il aperçoit (KEY_SIGHT : un joueur ne sait pas où elles sont) ; sinon errer de pièce en pièce. Lampe allumée dans le noir, éteinte à la lumière (économie de batterie).
-- - Mort : souffler un piège armé dès qu'un mortel est dans sa zone (à portée de souffle, comme l'invite) ; faucher l'agonisant le plus proche ; finir la
--   préparation d'un piège commencé ; préparer le piège libre le plus proche des mortels (dans l'ombre, sous la
--   limite : un piège à la cave, où personne ne passe, ne sert à rien) ; sinon errer. Voilée / révélée (#142) : elle
--   se révèle en approchant d'un agonisant (REVEAL_RANGE), puis se voile pour tout le reste ; elle n'agit que dans
--   l'état voulu (souffle et pièges voilée, fauchage révélée). Coup de faux (#144) : un mortel vivant à portée de chasse
--   (HUNT_RANGE), sans agonisant à faucher, elle le poursuit, se révèle en approchant (REVEAL_RANGE) et frappe à
--   STRIKE_REACH ; puis se voile quand plus personne n'est proche.
-- - Mortel marqué (#144) : la Mort révélée proche (FLEE_RANGE), il fuit vers le point d'errance le plus éloigné d'elle.
local DeathRules = require(script.Parent.DeathRules)
local GameConfig = require(script.Parent.GameConfig)
local Match = require(script.Parent.Match)
local Traps = require(script.Parent.Traps)

local BotBrain = {}

BotBrain.Goal = table.freeze({
	Exit = "Exit",
	Car = "Car",
	Key = "Key",
	Wander = "Wander",
	Blow = "Blow",
	Reap = "Reap",
	Prepare = "Prepare",
	Strike = "Strike", -- Mort : frapper un mortel vivant de sa faux (#144)
	Flee = "Flee", -- mortel marqué : fuir la Mort révélée (#144)
})
local Goal = BotBrain.Goal

-- Portées horizontales (studs) en deçà desquelles un bot agit : sous celles des invites (clé 8, voiture 8 depuis son
-- centre, piège 10 depuis l'objet, fauchage 8), pour que le même joueur à cet endroit puisse le faire aussi
-- Clé : 5,5 et non 4 (#147) : sur un meuble de 4 studs de côté, le point d'approche que rend le pathfinding tombe à
-- un peu plus de 4 studs du centre, et le bot s'arrêtait là sans jamais ramasser
BotBrain.KEY_REACH = 5.5
BotBrain.CAR_REACH = 7
BotBrain.TRAP_REACH = 5
BotBrain.REAP_REACH = 5
BotBrain.EXIT_REACH = 1.5
BotBrain.WANDER_REACH = 4
-- Portée horizontale de souffle d'un bot Mort (studs) : sous celle de l'invite (Traps.BREATH_DISTANCE, mesurée en 3D
-- depuis l'objet, parfois au plafond)
BotBrain.BLOW_REACH = 18
-- Distance (studs, même niveau) à laquelle un mortel bot aperçoit une clé : au-delà, il fouille la maison
BotBrain.KEY_SIGHT = 20
-- Rayon d'approche de la sortie (studs), sous EXIT_REACH : être sur la sortie suffit à être sauvé
BotBrain.EXIT_APPROACH = table.freeze({ 1 })
-- Rayons d'approche de la voiture (studs) : elle est large (12 x 6), son centre est dans la carrosserie
BotBrain.CAR_APPROACH = table.freeze({ 4.5, 6.5 })
-- Lampe : délai minimal entre deux bascules (s), contre le clignotement sur un seuil de porte
BotBrain.LIGHT_SWITCH_DELAY = 2
-- Mort bot (#142) : distance horizontale à un agonisant en deçà de laquelle elle se révèle (studs) ; elle avance au pas
-- pendant la révélation puis la faux dressée (DeathRules.REVEAL_TIME + RAISE_TIME, 2 s à 6 studs/s : 12 studs), d'où un
-- peu de marge sur la portée du fauchage
BotBrain.REVEAL_RANGE = 14
-- Coup de faux d'un bot Mort (#144) : distance horizontale d'où elle frappe (sous Scythe.RANGE : le mortel avance encore
-- pendant l'armé, elle le suit), distance de chasse (studs, même niveau)
BotBrain.STRIKE_REACH = 4.5
BotBrain.HUNT_RANGE = 30
-- Mortel bot marqué (#144) : distance horizontale à la Mort révélée en deçà de laquelle il fuit (studs)
BotBrain.FLEE_RANGE = 30

export type Goal = {
	kind: string,
	id: any?, -- clé, piège ou UserId de l'agonisant
	position: Vector3?, -- où aller (nil : action sur place, souffle)
	approach: { number }?, -- rayons d'approche si la cible n'est pas praticable (BotBrain.approachPoints)
	reach: number, -- distance horizontale d'action
	hold: number, -- maintien avant d'agir (s)
}

export type Memory = { key: string?, since: number?, lightAt: number }

-- Cette méthode permet de mesurer la distance horizontale entre deux points lorsqu'un bot juge s'il est à portée
-- (un lustre au plafond se prépare depuis le sol).
function BotBrain.flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Cette méthode permet de savoir si un bot est à portée de son objectif lorsqu'il avance : distance horizontale sous la
-- portée et même niveau (Traps.LEVEL_HEIGHT) ; un objectif sans position (souffle) est toujours à portée.
function BotBrain.inReach(goal: Goal, from: Vector3): boolean
	local target = goal.position
	if not target then
		return true
	end
	return BotBrain.flatDistance(from, target) <= goal.reach and math.abs(from.Y - target.Y) <= Traps.LEVEL_HEIGHT
end

-- Cette méthode permet de trouver l'élément le plus proche (champ `position`) lorsqu'un bot choisit une clé, un piège
-- ou un agonisant ; à distance égale, le premier de la liste. nil si la liste est vide.
function BotBrain.nearest<T>(list: { T }, from: Vector3): T?
	local best, bestDistance = nil, math.huge
	for _, item in list do
		local distance = ((item :: any).position - from).Magnitude
		if distance < bestDistance then
			best, bestDistance = item, distance
		end
	end
	return best
end

-- Cette méthode permet de choisir où fuit un mortel marqué lorsque la Mort révélée approche (#144) : le point
-- d'errance qui l'éloigne le plus d'elle sans trop de chemin (distance à la Mort moins la moitié du trajet) ; nil sans
-- point.
function BotBrain.fleeSpot(spots: { Vector3 }, from: Vector3, threat: Vector3): Vector3?
	local best, bestScore = nil, -math.huge
	for _, spot in spots do
		local score = BotBrain.flatDistance(spot, threat) - 0.5 * BotBrain.flatDistance(spot, from)
		if score > bestScore then
			best, bestScore = spot, score
		end
	end
	return best
end

-- Cette méthode permet de choisir l'objectif d'un bot mortel lorsqu'il réfléchit (nil s'il ne joue plus) ; `view` :
-- { state, position, keys = { { id, position } }, car = { position, available }?, exit = { position, open }?, wander,
-- marked (#144), death = { position, shown }?, spots (points d'errance) }.
function BotBrain.mortalGoal(view): Goal?
	if view.state ~= Match.MortalState.Alive then
		return nil
	end
	if view.exit and view.exit.open then
		return {
			kind = Goal.Exit,
			position = view.exit.position,
			reach = BotBrain.EXIT_REACH,
			hold = 0,
			approach = BotBrain.EXIT_APPROACH,
		}
	end
	local death = view.death
	if
		view.marked
		and death
		and death.shown
		and BotBrain.flatDistance(death.position, view.position) <= BotBrain.FLEE_RANGE
	then
		local spot = BotBrain.fleeSpot(view.spots or {}, view.position, death.position)
		if spot then
			return { kind = Goal.Flee, position = spot, reach = BotBrain.WANDER_REACH, hold = 0 }
		end
	end
	if view.car and view.car.available then
		return {
			kind = Goal.Car,
			position = view.car.position,
			reach = BotBrain.CAR_REACH,
			hold = GameConfig.CAR_START_DURATION,
			approach = BotBrain.CAR_APPROACH,
		}
	end
	local seen = {}
	for _, key in view.keys or {} do
		local offset = key.position - view.position
		if offset.Magnitude <= BotBrain.KEY_SIGHT and math.abs(offset.Y) <= Traps.LEVEL_HEIGHT then
			table.insert(seen, key)
		end
	end
	local key = BotBrain.nearest(seen, view.position)
	if key then
		return {
			kind = Goal.Key,
			id = key.id,
			position = key.position,
			reach = BotBrain.KEY_REACH,
			hold = GameConfig.KEY_PICKUP_DURATION,
		}
	end
	return BotBrain.wanderGoal(view.wander)
end

-- Cette méthode permet de trouver le piège le plus proche d'un mortel lorsque la Mort bot en choisit un nouveau (le
-- plus proche d'elle sans mortel en jeu) ; nil si la liste est vide.
function BotBrain.closestToMortals(traps: { any }, mortals: { Vector3 }, from: Vector3): any?
	if #mortals == 0 then
		return BotBrain.nearest(traps, from)
	end
	local best, bestDistance = nil, math.huge
	for _, trap in traps do
		for _, mortal in mortals do
			local distance = (trap.position - mortal).Magnitude
			if distance < bestDistance then
				best, bestDistance = trap, distance
			end
		end
	end
	return best
end

-- Cette méthode permet de choisir l'objectif d'un bot Mort lorsqu'il réfléchit ; `view` : { position, blowable, agonizing,
-- traps (TrapService:botTraps), mortals (positions des mortels vivants), targets (mortels vivants { id, position },
-- #144), wander, veil (son état de voile) }. Déjà révélée (ou en train) près d'un agonisant ou d'un mortel à frapper
-- (REVEAL_RANGE, la portée où elle reste révélée), elle finit de faucher ou de frapper avant de souffler : se voiler
-- puis se révéler à nouveau coûterait 8 s (#142). Ordre : souffle, fauchage, coup de faux, pièges, errance.
function BotBrain.deathGoal(view): Goal?
	local dying = BotBrain.nearest(view.agonizing or {}, view.position)
	local hunted = {}
	for _, target in view.targets or {} do
		local flat = BotBrain.flatDistance(target.position, view.position)
		if flat <= BotBrain.HUNT_RANGE and math.abs(target.position.Y - view.position.Y) <= Traps.LEVEL_HEIGHT then
			table.insert(hunted, target)
		end
	end
	local target = BotBrain.nearest(hunted, view.position)
	local shown = DeathRules.isShown(view.veil) or view.veil == DeathRules.Veil.Revealing
	local close = dying ~= nil and BotBrain.flatDistance(dying.position, view.position) <= BotBrain.REVEAL_RANGE
	local closeTarget = target ~= nil and BotBrain.flatDistance(target.position, view.position) <= BotBrain.REVEAL_RANGE
	local blow = BotBrain.nearest(view.blowable or {}, view.position)
	if blow and not (shown and (close or closeTarget)) then
		return { kind = Goal.Blow, id = blow.id, position = blow.position, reach = BotBrain.BLOW_REACH, hold = 0 }
	end
	if dying then
		return {
			kind = Goal.Reap,
			id = dying.id,
			position = dying.position,
			reach = BotBrain.REAP_REACH,
			hold = GameConfig.REAP_DURATION,
		}
	end
	if target then
		return {
			kind = Goal.Strike,
			id = target.id,
			position = target.position,
			reach = BotBrain.STRIKE_REACH,
			hold = 0,
		}
	end
	local started, fresh = {}, {}
	for _, trap in view.traps or {} do
		if trap.preparable and trap.nextStep then
			table.insert(if trap.state == Traps.State.Preparing then started else fresh, trap)
		end
	end
	local trap = BotBrain.nearest(started, view.position)
		or BotBrain.closestToMortals(fresh, view.mortals or {}, view.position)
	if trap then
		return {
			kind = Goal.Prepare,
			id = trap.id,
			position = trap.position,
			reach = BotBrain.TRAP_REACH,
			hold = trap.nextStep,
		}
	end
	return BotBrain.wanderGoal(view.wander)
end

-- Cette méthode permet de donner l'état de voile que veut un bot Mort pour son objectif lorsqu'il réfléchit (#142) :
-- révélée près d'un agonisant à faucher ou d'un mortel à frapper (#144), voilée sinon (souffle, pièges, errance). Déjà
-- montrée (`current`) en chasse, elle le reste tant que sa cible est à portée de chasse : révélée, elle court plus vite
-- qu'un mortel, alors que se voiler puis se révéler lui coûterait 4 s (constaté dans Studio : elle lâchait tout fuyard).
function BotBrain.wantedVeil(goal: Goal?, from: Vector3, current: string?): string
	if goal and (goal.kind == Goal.Reap or goal.kind == Goal.Strike) and goal.position then
		local distance = BotBrain.flatDistance(goal.position, from)
		if distance <= BotBrain.REVEAL_RANGE then
			return DeathRules.Veil.Revealed
		end
		local shown = DeathRules.isShown(current) or current == DeathRules.Veil.Revealing
		if goal.kind == Goal.Strike and shown and distance <= BotBrain.HUNT_RANGE then
			return DeathRules.Veil.Revealed
		end
	end
	return DeathRules.Veil.Veiled
end

-- Cette méthode permet de savoir si un bot Mort doit basculer maintenant lorsqu'il connaît son état et celui qu'il veut :
-- seulement depuis un état stable (une transition se finit d'abord).
function BotBrain.shouldToggleVeil(current: string?, wanted: string): boolean
	local Veil = DeathRules.Veil
	return (current == Veil.Veiled and wanted == Veil.Revealed) or (current == Veil.Revealed and wanted == Veil.Veiled)
end

-- Cette méthode permet de savoir si un bot Mort peut agir sur son objectif dans son état de voile lorsqu'il est à
-- portée (#142) : faucher révélée (pas pendant la révélation ni la faux dressée), souffler ou préparer voilée ; les autres objectifs ne dépendent pas du voile.
function BotBrain.veilAllows(goal: Goal?, current: string?): boolean
	if not goal then
		return true
	end
	if goal.kind == Goal.Reap or goal.kind == Goal.Strike then
		return DeathRules.canStrike(current)
	elseif goal.kind == Goal.Blow or goal.kind == Goal.Prepare then
		return DeathRules.canBlow(current)
	end
	return true
end

-- Cette méthode permet de donner l'objectif d'errance lorsqu'un bot n'a rien de mieux à faire (nil sans destination).
function BotBrain.wanderGoal(wander: Vector3?): Goal?
	if not wander then
		return nil
	end
	return { kind = Goal.Wander, position = wander, reach = BotBrain.WANDER_REACH, hold = 0 }
end

-- Cette méthode permet de tirer la prochaine pièce où errer lorsqu'un bot arrive ou commence : une autre que la
-- pièce actuelle quand il y en a plusieurs ; `pick(n)` tire un index de 1 à n.
function BotBrain.pickWander(spots: { Vector3 }, current: Vector3?, pick: (number) -> number): Vector3?
	local pool = {}
	for _, spot in spots do
		if spot ~= current then
			table.insert(pool, spot)
		end
	end
	if #pool == 0 then
		return spots[1]
	end
	return pool[pick(#pool)]
end

-- Rayons d'approche (studs) d'une cible hors du sol praticable (clé sur un meuble, pied d'une étagère) : sous la plus
-- petite portée d'action
BotBrain.APPROACH_RADII = table.freeze({ 2.5, 3.5 })

-- Cette méthode permet de proposer où se tenir lorsque le chemin vers la cible elle-même échoue : la cible, puis 8 points
-- autour d'elle à chaque rayon (APPROACH_RADII par défaut), les plus proches d'abord.
function BotBrain.approachPoints(target: Vector3, radii: { number }?): { Vector3 }
	local points = { target }
	for _, radius in radii or BotBrain.APPROACH_RADII do
		for k = 0, 7 do
			local angle = k * math.pi / 4
			table.insert(points, target + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius))
		end
	end
	return points
end

-- Cette méthode permet de nommer un objectif lorsqu'on veut savoir s'il a changé (le maintien repart de zéro).
function BotBrain.goalKey(goal: Goal?): string?
	return goal and (goal.kind .. ":" .. tostring(goal.id or ""))
end

-- Cette méthode permet de créer la mémoire d'un bot lorsqu'il entre en manche (objectif suivi, début du maintien).
function BotBrain.newMemory(): Memory
	return { key = nil, since = nil, lightAt = -math.huge }
end

-- Cette méthode permet d'avancer la machine à états d'un bot lorsqu'il réfléchit : "idle", "move", "hold" puis "act" ;
-- changer d'objectif ou sortir de portée remet le maintien à zéro, comme un joueur qui lâche l'invite.
function BotBrain.advance(memory: Memory, goal: Goal?, from: Vector3, now: number): string
	local key = BotBrain.goalKey(goal)
	if key ~= memory.key then
		memory.key = key
		memory.since = nil
	end
	if not goal then
		return "idle"
	end
	if not BotBrain.inReach(goal, from) then
		memory.since = nil
		return "move"
	end
	if goal.hold <= 0 then
		return "act"
	end
	local since = memory.since or now
	memory.since = since
	if now - since >= goal.hold then
		memory.since = nil
		return "act"
	end
	return "hold"
end

-- Cette méthode permet de décider si un bot mortel bascule sa lampe lorsqu'il réfléchit : allumée dans le noir,
-- éteinte à la lumière ou en agonie, jamais plus d'une bascule par LIGHT_SWITCH_DELAY ; true s'il faut basculer.
function BotBrain.shouldToggleLight(memory: Memory, view, now: number): boolean
	local wanted = view.alive and not view.lit and view.battery > 0
	if wanted == view.on or now - memory.lightAt < BotBrain.LIGHT_SWITCH_DELAY then
		return false
	end
	memory.lightAt = now
	return true
end

return BotBrain
