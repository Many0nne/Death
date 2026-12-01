-- Comportements des faux joueurs de debug qui jouent (#66), règles pures (testables sous Lune) : choix de l'objectif
-- d'un bot d'après ce qu'il voit, puis machine à états d'une action (aller, tenir, agir). Server.BotDriver fournit les
-- vues (clés, voiture, sortie, pièges, agonisants) et applique les actions par les API des services.
-- Comportements simples et lisibles, pas une IA : de quoi jouer une manche seul.
-- - Mortel vivant : sortie ouverte -> y courir ; voiture démarrable -> la démarrer ; sinon la clé la plus proche ;
--   sinon errer de pièce en pièce. Lampe allumée dans le noir, éteinte à la lumière (économie de batterie).
-- - Mort : souffler un piège armé dès qu'un mortel est dans sa zone ; faucher l'agonisant le plus proche ; finir la
--   préparation d'un piège commencé ; préparer le piège libre le plus proche (dans l'ombre, sous la limite) ; sinon errer.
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
})
local Goal = BotBrain.Goal

-- Portées horizontales (studs) en deçà desquelles un bot agit : sous celles des invites (clé 8, voiture 8 depuis son
-- centre, piège 10 depuis l'objet, fauchage 8), pour que le même joueur à cet endroit puisse le faire aussi
BotBrain.KEY_REACH = 4
BotBrain.CAR_REACH = 7
BotBrain.TRAP_REACH = 5
BotBrain.REAP_REACH = 5
BotBrain.EXIT_REACH = 1.5
BotBrain.WANDER_REACH = 4
-- Lampe : délai minimal entre deux bascules (s), contre le clignotement sur un seuil de porte
BotBrain.LIGHT_SWITCH_DELAY = 2

export type Goal = {
	kind: string,
	id: any?, -- clé, piège ou UserId de l'agonisant
	position: Vector3?, -- où aller (nil : action sur place, souffle)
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

-- Cette méthode permet de choisir l'objectif d'un bot mortel lorsqu'il réfléchit ; nil s'il ne joue plus (agonie,
-- mort, sauvé). `view` : { state, position, keys = { { id, position } }, car = { position, available }?,
-- exit = { position, open }?, wander = Vector3? }.
function BotBrain.mortalGoal(view): Goal?
	if view.state ~= Match.MortalState.Alive then
		return nil
	end
	if view.exit and view.exit.open then
		return { kind = Goal.Exit, position = view.exit.position, reach = BotBrain.EXIT_REACH, hold = 0 }
	end
	if view.car and view.car.available then
		return {
			kind = Goal.Car,
			position = view.car.position,
			reach = BotBrain.CAR_REACH,
			hold = GameConfig.CAR_START_DURATION,
		}
	end
	local key = BotBrain.nearest(view.keys or {}, view.position)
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

-- Cette méthode permet de choisir l'objectif d'un bot Mort lorsqu'il réfléchit. `view` : { position,
-- blowable = { id }, agonizing = { { id, position } }, traps = { { id, state, position, preparable, nextStep } },
-- wander = Vector3? }.
function BotBrain.deathGoal(view): Goal?
	local blowable = view.blowable or {}
	if #blowable > 0 then
		return { kind = Goal.Blow, id = blowable[1], reach = math.huge, hold = 0 }
	end
	local dying = BotBrain.nearest(view.agonizing or {}, view.position)
	if dying then
		return {
			kind = Goal.Reap,
			id = dying.id,
			position = dying.position,
			reach = BotBrain.REAP_REACH,
			hold = GameConfig.REAP_DURATION,
		}
	end
	local started, fresh = {}, {}
	for _, trap in view.traps or {} do
		if trap.preparable and trap.nextStep then
			table.insert(if trap.state == Traps.State.Preparing then started else fresh, trap)
		end
	end
	local trap = BotBrain.nearest(started, view.position) or BotBrain.nearest(fresh, view.position)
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

-- Cette méthode permet de nommer un objectif lorsqu'on veut savoir s'il a changé (le maintien repart de zéro).
function BotBrain.goalKey(goal: Goal?): string?
	return goal and (goal.kind .. ":" .. tostring(goal.id or ""))
end

-- Cette méthode permet de créer la mémoire d'un bot lorsqu'il entre en manche (objectif suivi, début du maintien).
function BotBrain.newMemory(): Memory
	return { key = nil, since = nil, lightAt = -math.huge }
end

-- Cette méthode permet d'avancer la machine à états d'un bot lorsqu'il réfléchit : "idle" sans objectif, "move" hors
-- de portée, "hold" pendant le maintien, "act" quand l'action est due (le maintien repart pour la suivante). Changer
-- d'objectif ou sortir de portée remet le maintien à zéro, comme un joueur qui lâche l'invite.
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
