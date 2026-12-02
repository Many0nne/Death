-- Bots qui jouent (#66), Studio seulement : fait jouer les faux joueurs de debug (Server.DebugBots) d'une manche, de
-- quoi tester seul. Les choix viennent des règles pures de Shared.BotBrain ; ce module fournit leurs vues (clés,
-- voiture, sortie, pièges, agonisants) et applique les actions par les API des services, qui gardent leurs règles :
-- - déplacement par PathfindingService, cinématique : le bot, ancré pendant la manche, glisse de point en point à la
--   WalkSpeed de son Humanoid, réglée par les services (Mort voilée ou révélée : Server.DeathController ; reptation en
--   agonie, immobile pendant un massage : Server.AgonyService). La Mort bot (vrai modèle, non ancrée hors manche) ne
--   passait pas l'escalier de la cave avec Humanoid:MoveTo (marche trop haute, constaté en Studio) ; sa vitesse est posée sur la
--   racine pour la traîne de fumée et la cape (Client.DeathView, Client.CloakAnimator) ;
-- - mortel : lampe (Server.FlashlightService), clés et voiture (API de Server.EscapeService), sortie (sauvé par la
--   surveillance de la sortie, comme un joueur) ;
-- - Mort : préparation des pièges avec leur bruit et souffle (Server.TrapService), fauchage (Server.AgonyService),
--   bascule voilée / révélée (Server.DeathController, #142 : révélée pour faucher ou frapper, voilée pour le reste),
--   coup de faux (#144, Server.DeathController:strike) : tournée vers sa cible, elle la suit pendant l'armé ;
-- - mortel marqué (#144) : fuit la Mort révélée proche (Shared.BotBrain, Goal.Flee).
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AgonyAttributes = require(Shared.AgonyAttributes)
local BotBrain = require(Shared.BotBrain)
local DeathRules = require(Shared.DeathRules)
local LightAttributes = require(Shared.LightAttributes)
local LineOfSight = require(Shared.LineOfSight)
local MapTags = require(Shared.MapTags)
local Match = require(Shared.Match)
local MatchAttributes = require(Shared.MatchAttributes)
local Scythe = require(Shared.Scythe)
local ScytheAttributes = require(Shared.ScytheAttributes)
local Traps = require(Shared.Traps)

local Goal = BotBrain.Goal
local Role = Match.Role

local BotDriver = {}

-- Intervalle de réflexion d'un bot (s) : le déplacement, lui, avance à chaque frame
local THINK_PERIOD = 0.25
-- Chemin recalculé au plus tard après ce délai (porte du garage ouverte, cible qui a bougé)
local REPATH_PERIOD = 4
-- Distance horizontale à laquelle un point du chemin est atteint (studs)
local WAYPOINT_REACH = 2
-- Piège refusé au moment d'agir (le piège lui-même : éclairé, limite, hors de vue) : laissé de côté ce temps-là (s)
local REFUSED_TRAP_DELAY = 20
-- Souffle refusé (piège hors de vue d'ici) : réessayé après ce délai (s)
local REFUSED_BLOW_DELAY = 3
-- Mort bot à portée d'agir mais pas dans le bon état de voile (#142) : elle attend la fin de sa transition ce temps-là
-- au plus, puis laisse cet objectif de côté (s) ; plus long que le pire cas : se voiler, la recharge, se révéler et la
-- faux dressée, plus une marge (revue de code, itération 4 : à 8 s, la marge était nulle)
local VEIL_WAIT = DeathRules.VEIL_TIME + DeathRules.REVEAL_COOLDOWN + DeathRules.REVEAL_TIME + DeathRules.RAISE_TIME + 1
-- Hauteur des yeux d'un mortel bot au-dessus de sa racine, pour apercevoir une clé (studs)
local EYE_HEIGHT = 1.5
-- Cible déplacée de plus de cette distance : chemin recalculé
local TARGET_MOVED = 3
-- Mort bot qui arme un coup (#144) : elle suit sa cible en ligne droite jusqu'à cette distance (studs)
local CHASE_STOP = 2.5
-- Gabarit de l'agent pour PathfindingService : passe les portes de la maison, ne saute pas
local AGENT = { AgentRadius = 1.5, AgentHeight = 5, AgentCanJump = false, WaypointSpacing = 4 }

-- Cette méthode permet de lire la racine et l'Humanoid d'un bot lorsqu'il réfléchit ou avance (nil sans mannequin).
local function bodyOf(bot): (BasePart?, Humanoid?)
	local character = bot.Character
	if not character or not character.Parent then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid then
		return nil, nil
	end
	return root, humanoid
end

-- Cette méthode permet de savoir si un bot est mis en pause par le debug (DebugBotIdle sur son mannequin) lorsque le
-- pilote passe : il ne décide ni n'avance plus.
local function idle(bot): boolean
	local character = bot.Character
	return character ~= nil and character:GetAttribute(MatchAttributes.DebugBotIdle) == true
end

-- Cette méthode permet de donner la hauteur de la racine au-dessus du sol lorsqu'un bot glisse sur son chemin :
-- HipHeight plus la demi-hauteur de la racine (mannequin : 0 + 2,5 ; Mort : 2,65 + 1 = 3,65, cf. Shared.CameraRules).
local function rootHeight(root: BasePart, humanoid: Humanoid): number
	return humanoid.HipHeight + root.Size.Y / 2
end

-- Cette méthode permet de poser la racine d'un bot à `cframe` lorsqu'il glisse ou se pose au sol : PivotTo place le
-- pivot du modèle, décalé de la racine par son PivotOffset (3 studs sous la racine sur le modèle de la Mort, mesuré).
local function placeRoot(character: Model, root: BasePart, cframe: CFrame)
	character:PivotTo(cframe * root.PivotOffset)
end

-- Écart (studs) entre un emplacement d'objectif et le point d'errance posé au sol à côté : hors du meuble qui porte
-- l'emplacement (5 studs de côté au plus), avec la place d'un personnage autour
local KEY_WANDER_OFFSET = 7
-- Volume qui doit être libre de tout bloc solide autour d'un point d'errance (un personnage y tient debout)
local WANDER_CLEARANCE = Vector3.new(4, 4, 4)

-- Recherche des blocs qui arrêtent le joueur, visibles ou non (barrière de l'étang, limite du terrain)
local SOLID_OVERLAP = OverlapParams.new()
SOLID_OVERLAP.RespectCanCollide = true

-- Cette méthode permet de savoir si un personnage tient debout à un point du sol lorsque l'on pose un point d'errance :
-- aucun bloc qui arrête le joueur dans le volume au-dessus du sol (ancrages et volumes de pièce ne comptent pas).
local function clearAt(floorPoint: Vector3): boolean
	local center = floorPoint + Vector3.new(0, WANDER_CLEARANCE.Y / 2 + 0.2, 0)
	return #workspace:GetPartBoundsInBox(CFrame.new(center), WANDER_CLEARANCE, SOLID_OVERLAP) == 0
end

-- Directions essayées autour d'un point d'errance encombré : sud, nord, est, ouest
local AROUND = { Vector3.new(0, 0, -1), Vector3.new(0, 0, 1), Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0) }

-- Cette méthode permet de poser un point d'errance dégagé dans une zone lorsque le pilote démarre : le point voulu
-- (offset 0), sinon décalé de `offset` dans les directions données ; nil si tout est encombré.
local function clearSpot(zone: BasePart, x: number, z: number, offset: number, directions: { Vector3 }): Vector3?
	local floorY = zone.Position.Y - zone.Size.Y / 2
	local half = zone.Size / 2
	for _, direction in directions do
		local p = Vector3.new(x, floorY, z) + direction * offset
		local rel = p - zone.Position
		local inside = math.abs(rel.X) < half.X - 2 and math.abs(rel.Z) < half.Z - 2
		if inside and clearAt(p) then
			return p
		end
	end
	return nil
end

-- Cette méthode permet de lister les points d'errance lorsque le pilote démarre : centre dégagé de chaque pièce
-- intérieure et point dégagé près de chaque emplacement d'objectif (la moitié sont dehors, loin des bâtiments).
local function wanderSpots(house: Instance): { Vector3 }
	local spots = {}
	local zones: { [string]: BasePart } = {}
	local keySpots: { BasePart } = {}
	for _, d in house:GetDescendants() do
		if d:IsA("BasePart") and d:HasTag(MapTags.Room) then
			zones[d:GetAttribute(MapTags.Attributes.RoomId)] = d
			if d:GetAttribute(MapTags.Attributes.Outdoor) ~= true then
				local p = clearSpot(d, d.Position.X, d.Position.Z, 0, { Vector3.zero })
					or clearSpot(d, d.Position.X, d.Position.Z, KEY_WANDER_OFFSET, AROUND)
				if p then
					table.insert(spots, p)
				end
			end
		elseif d:IsA("BasePart") and d:HasTag(MapTags.KeySpot) then
			table.insert(keySpots, d)
		end
	end
	for _, spot in keySpots do
		local zone = zones[spot:GetAttribute(MapTags.Attributes.RoomId)]
		if not zone then
			continue
		end
		-- Vers le centre de la zone d'abord, puis autour : un point coincé contre un meuble bloquerait le bot
		local toCenter = Vector3.new(zone.Position.X - spot.Position.X, 0, zone.Position.Z - spot.Position.Z)
		local directions = table.clone(AROUND)
		if toCenter.Magnitude > KEY_WANDER_OFFSET then
			table.insert(directions, 1, toCenter.Unit)
		end
		local p = clearSpot(zone, spot.Position.X, spot.Position.Z, KEY_WANDER_OFFSET, directions)
		if p then
			table.insert(spots, p)
		end
	end
	return spots
end

-- Cette méthode permet de faire jouer les bots des manches de test lorsque le serveur démarre (Studio seulement) ;
-- `services` : { match, traps, agony, flashlight, lights, escape (API de Server.EscapeService), house, death
-- (Server.DeathController), scythe (Server.ScytheService) }.
function BotDriver.start(services)
	if not RunService:IsStudio() then
		return
	end
	local match = services.match
	local rng = Random.new()
	local spots = wanderSpots(services.house)
	local brains: { [any]: any } = {} -- bot -> état du pilote (mémoire de BotBrain, chemin, errance, bruit)
	local thinkClock = 0

	-- Cette méthode permet de tirer un index de 1 à n lorsque le bot choisit où errer.
	local function pick(n: number): number
		return rng:NextInteger(1, n)
	end

	-- Cette méthode permet de lire (ou créer) l'état d'un bot lorsqu'il entre en jeu.
	local function stateOf(bot)
		local st = brains[bot]
		if not st then
			st = {
				memory = BotBrain.newMemory(),
				path = nil,
				computing = false,
				wander = BotBrain.pickWander(spots, nil, pick),
				noise = nil :: string?,
				action = "idle",
				approach = {} :: { [string]: Vector3 }, -- objectif -> point d'approche praticable trouvé
				released = nil :: BasePart?, -- racine ancrée par le pilote, rendue à la physique en fin de manche
				refused = {} :: { [string]: number }, -- piège -> heure jusqu'à laquelle il est laissé de côté
			}
			brains[bot] = st
		end
		return st
	end

	-- Cette méthode permet de couper le bruit de préparation d'un bot lorsqu'il lâche le piège (ou la manche finit).
	local function setNoise(st, id: string?)
		if st.noise == id then
			return
		end
		if st.noise then
			services.traps:botNoise(st.noise, false)
		end
		if id then
			services.traps:botNoise(id, true)
		end
		st.noise = id
	end

	-- Cette méthode permet d'arrêter un bot sur place lorsqu'il n'a plus à marcher (maintien, fin de manche).
	local function halt(st, root: BasePart, humanoid: Humanoid)
		st.path = nil
		if root.Anchored then
			root.AssemblyLinearVelocity = Vector3.zero
		else
			humanoid:MoveTo(root.Position)
		end
	end

	-- Cette méthode permet de lister les positions des mortels vivants lorsqu'une Mort bot choisit où poser un piège.
	local function aliveMortals(): { Vector3 }
		local list = {}
		for _, other in match:roster():GetPlayers() do
			if match:getRole(other) == Role.Mortal and match:getMortalState(other) == Match.MortalState.Alive then
				local root = bodyOf(other)
				if root then
					table.insert(list, root.Position)
				end
			end
		end
		return list
	end

	-- Cette méthode permet de lister les mortels vivants qu'une Mort bot peut frapper lorsqu'elle réfléchit (#144) :
	-- identifiant et position.
	local function aliveTargets(): { { id: number, position: Vector3, root: BasePart } }
		local list = {}
		for _, other in match:roster():GetPlayers() do
			if match:getRole(other) == Role.Mortal and match:getMortalState(other) == Match.MortalState.Alive then
				local root = bodyOf(other)
				if root then
					table.insert(list, { id = other.UserId, position = root.Position, root = root })
				end
			end
		end
		return list
	end

	-- Cette méthode permet de trouver la Mort de la manche lorsqu'un mortel bot marqué décide s'il fuit (#144) :
	-- position et vrai modèle montré ; nil sans Mort.
	local function deathView(): { position: Vector3, shown: boolean }?
		local death = services.death and services.death:getDeath()
		local root = death and bodyOf(death)
		if not root then
			return nil
		end
		return { position = root.Position, shown = DeathRules.isShown(death:GetAttribute(LightAttributes.Veil)) }
	end

	-- Cette méthode permet de lister les agonisants qu'une Mort bot peut faucher lorsqu'elle réfléchit (pas ceux dont
	-- l'âme est déjà disputée : la lutte suit son cours).
	local function agonizing(bot): { { id: number, position: Vector3 } }
		local list = {}
		-- Sa faux tire déjà une âme : elle reste à la lutte
		if services.agony:isReaping(bot) then
			return list
		end
		for _, other in match:roster():GetPlayers() do
			if
				match:getRole(other) == Role.Mortal
				and match:getMortalState(other) == Match.MortalState.Agony
				and other:GetAttribute(AgonyAttributes.SoulPull) == nil
				and (stateOf(bot).refused[other.UserId] or 0) <= os.clock()
			then
				local root = bodyOf(other)
				if root then
					table.insert(list, { id = other.UserId, position = root.Position })
				end
			end
		end
		return list
	end

	-- Cette méthode permet de poser un point d'approche sur le sol lorsqu'un chemin le vise (premier sol sous lui, à
	-- moins de 12 studs ; le point tel quel sinon).
	local function onFloor(point: Vector3, ignore: Instance): Vector3
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { ignore }
		params.RespectCanCollide = true
		local hit = workspace:Raycast(point + Vector3.new(0, 1, 0), Vector3.new(0, -12, 0), params)
		return if hit then hit.Position else point
	end

	-- Cette méthode permet de calculer un chemin praticable de `from` à `to` lorsqu'un bot doit marcher ; renvoie ses
	-- points (nil si PathfindingService n'en trouve pas).
	local function compute(from: Vector3, to: Vector3): { Vector3 }?
		local path = PathfindingService:CreatePath(AGENT)
		local ok = pcall(function()
			path:ComputeAsync(from, to)
		end)
		if not ok or path.Status ~= Enum.PathStatus.Success then
			return nil
		end
		local points = {}
		for _, waypoint in path:GetWaypoints() do
			table.insert(points, waypoint.Position)
		end
		return if #points > 0 then points else nil
	end

	-- Cette méthode permet de calculer en tâche de fond le chemin d'un bot lorsqu'il doit marcher : vers la cible, sinon
	-- vers un point d'approche au sol autour d'elle (retenu pour les recalculs) ; sans chemin, il change d'objectif.
	local function requestPath(bot, st, goal, from: Vector3)
		if st.computing then
			return
		end
		st.computing = true
		local key = st.memory.key
		local target = goal.position
		-- La cible fait partie de la clé : toutes les errances partagent le même objectif
		local cacheKey = string.format("%s@%.0f,%.0f,%.0f", tostring(key), target.X, target.Y, target.Z)
		task.spawn(function()
			local points = nil
			local known = st.approach[cacheKey]
			if known then
				points = compute(from, known)
			end
			if not points then
				for k, candidate in BotBrain.approachPoints(target, goal.approach) do
					local spot = if k == 1 then candidate else onFloor(candidate, bot.Character)
					points = compute(from, spot)
					if points then
						st.approach[cacheKey] = spot
						break
					end
					if brains[bot] ~= st or st.memory.key ~= key then
						break
					end
				end
			end
			st.computing = false
			if brains[bot] ~= st or st.memory.key ~= key then
				return
			end
			if not points then
				-- Aucun chemin : jamais de ligne droite à travers les murs (le corps ancré ne heurte rien)
				st.path = nil
				if goal.kind == Goal.Wander then
					st.wander = BotBrain.pickWander(spots, st.wander, pick)
					return
				elseif goal.kind == Goal.Key or goal.kind == Goal.Prepare or goal.kind == Goal.Blow then
					st.refused[goal.id] = os.clock() + REFUSED_TRAP_DELAY -- un autre objectif en attendant
				else
					st.retryAt = os.clock() + REPATH_PERIOD -- voiture, sortie, agonisant : réessayé plus tard
				end
				warn(string.format("[Bots] %s : pas de chemin vers %s", bot.Name, tostring(key)))
				return
			end
			-- Le premier point d'un chemin est le départ : on vise directement le suivant
			st.path = { key = key, target = target, points = points, index = math.min(2, #points), at = os.clock() }
		end)
	end

	-- Cette méthode permet d'exécuter l'action d'un objectif lorsque le maintien est fini : mêmes API (et règles) que
	-- les actions d'un joueur.
	local function perform(bot, st, goal)
		local ok, err = true, nil
		if goal.kind == Goal.Key then
			-- Jamais de clé ramassée à travers un mur : sans vue dégagée au moment d'agir, la clé est laissée un moment
			local root = bodyOf(bot)
			for _, key in services.escape.keys() do
				if key.id == goal.id and root then
					local eye = root.Position + Vector3.new(0, EYE_HEIGHT, 0)
					if not LineOfSight.clear(eye, key.position, key.part) then
						st.memory.since = nil
						st.refused[goal.id] = os.clock() + REFUSED_TRAP_DELAY -- vue bouchée : un autre angle plus tard
						return
					end
				end
			end
			ok, err = services.escape.collect(bot, goal.id)
		elseif goal.kind == Goal.Car then
			ok, err = services.escape.startCar(bot)
		elseif goal.kind == Goal.Prepare then
			local revealed, state
			ok, err, revealed = services.traps:botCanWork(bot, goal.id)
			if ok then
				ok, err, state = services.traps:prepare(goal.id)
				if state == Traps.State.Armed then
					setNoise(st, nil) -- armé : plus de bruit de préparation
				end
			elseif not revealed then
				-- Le piège lui-même pose problème (éclairé, limite, hors de vue) : un autre plutôt que celui-ci en boucle
				st.refused[goal.id] = os.clock() + REFUSED_TRAP_DELAY
			end
		elseif goal.kind == Goal.Blow then
			ok, err = services.traps:botCanBlow(bot, goal.id)
			if ok then
				ok, err = services.traps:blow(goal.id)
			else
				st.refused[goal.id] = os.clock() + REFUSED_BLOW_DELAY -- hors de vue d'ici : réessayé un peu plus tard
			end
		elseif goal.kind == Goal.Reap then
			if services.agony:botCanReap(bot, goal.id) then
				local outcome
				outcome, err = services.agony:reap(goal.id, bot)
				ok = outcome ~= nil
			else
				ok, err = false, "hors de portée ou de vue"
			end
		elseif goal.kind == Goal.Strike then
			-- tournée vers sa cible : le cône de la faux part de son regard
			local root = bodyOf(bot)
			local target = st.target
			if root and target and target.Parent then
				local flat = Vector3.new(target.Position.X, root.Position.Y, target.Position.Z)
				if (flat - root.Position).Magnitude > 1e-3 then
					placeRoot(bot.Character, root, CFrame.lookAt(root.Position, flat))
				end
			end
			ok, err = services.death:strike(bot)
		elseif goal.kind == Goal.Wander or goal.kind == Goal.Flee then
			st.wander = BotBrain.pickWander(spots, st.wander, pick)
			return
		else
			return -- sortie : être dessus suffit
		end
		if ok then
			print(string.format("[Bots] %s : %s %s", bot.Name, goal.kind, tostring(goal.id or "")))
		else
			warn(string.format("[Bots] %s : %s %s refusé (%s)", bot.Name, goal.kind, tostring(goal.id), tostring(err)))
		end
	end

	-- Cette méthode permet de faire réfléchir un bot de la manche lorsque son tour vient : lampe, objectif (Shared.BotBrain),
	-- puis marcher, tenir ou agir.
	local function think(bot, now: number)
		local root, humanoid = bodyOf(bot)
		if not root or not humanoid then
			return
		end
		local st = stateOf(bot)
		local role = match:getRole(bot)
		if role == Role.Death and not root.Anchored then
			-- Mort bot : ancrée pendant la manche (déplacement cinématique), posée sur le sol sous elle
			root.Anchored = true
			st.released = root
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { bot.Character }
			params.RespectCanCollide = true
			local hit = workspace:Raycast(root.Position, Vector3.new(0, -12, 0), params)
			if hit then
				local standing = hit.Position + Vector3.new(0, rootHeight(root, humanoid), 0)
				placeRoot(bot.Character, root, root.CFrame.Rotation + standing)
			end
		end
		local position = root.Position
		local goal = nil
		if role == Role.Mortal then
			local state = match:getMortalState(bot)
			-- Hors de l'état vivant, Server.FlashlightService éteint lui-même la lampe (agonie, mort, sauvé)
			if state == Match.MortalState.Alive then
				local flashlight = services.flashlight
				local view = {
					alive = true,
					lit = services.lights:isLit(position),
					on = flashlight:isOn(bot),
					battery = flashlight:batteryOf(bot),
				}
				if BotBrain.shouldToggleLight(st.memory, view, now) then
					flashlight:toggle(bot)
				end
			end
			local escape = services.escape
			-- Une clé ne s'aperçoit pas à travers un mur (la portée, elle, est dans Shared.BotBrain). Une clé déjà visée
			-- le reste tant qu'elle est à portée : sur un seuil de porte, l'angle du mur la cache et la montre d'un pas à
			-- l'autre, et le bot piétinait entre la clé et son errance
			local eye = position + Vector3.new(0, EYE_HEIGHT, 0)
			local keys = {}
			for _, key in escape.keys() do
				local near = (key.position - eye).Magnitude <= BotBrain.KEY_SIGHT
				local skipped = (st.refused[key.id] or 0) > now -- injoignable d'ici (aucun chemin)
				local aimed = st.memory.key == BotBrain.goalKey({ kind = Goal.Key, id = key.id } :: any)
				if near and not skipped and (aimed or LineOfSight.clear(eye, key.position, key.part)) then
					table.insert(keys, key)
				end
			end
			goal = BotBrain.mortalGoal({
				state = state,
				position = position,
				keys = keys,
				car = escape.car(),
				exit = escape.exit(),
				wander = st.wander,
				marked = bot:GetAttribute(ScytheAttributes.Marked) == true,
				death = deathView(),
				spots = spots,
			})
		elseif role == Role.Death then
			local traps = services.traps:botTraps()
			for _, trap in traps do
				if (st.refused[trap.id] or 0) > now then
					trap.preparable = false
				end
			end
			local blowable = {}
			for _, trap in services.traps:botBlowable() do
				if (st.refused[trap.id] or 0) <= now then
					table.insert(blowable, trap)
				end
			end
			local targets = {}
			for _, target in aliveTargets() do
				if (st.refused["strike:" .. tostring(target.id)] or 0) <= now then
					table.insert(targets, target)
				end
			end
			goal = BotBrain.deathGoal({
				position = position,
				veil = bot:GetAttribute(LightAttributes.Veil),
				blowable = blowable,
				agonizing = agonizing(bot),
				mortals = aliveMortals(),
				targets = targets,
				traps = traps,
				wander = st.wander,
			})
			st.target = nil
			if goal and goal.kind == Goal.Strike then
				for _, target in targets do
					if target.id == goal.id then
						st.target = target.root
					end
				end
			end
		end
		local previousKey = st.memory.key
		local action = BotBrain.advance(st.memory, goal, position, now)
		if st.memory.key ~= previousKey or action == "move" then
			st.veilSince = nil -- l'attente du bon état de voile vaut pour un objectif, une fois arrivé
		end
		if role == Role.Death then
			-- Voilée / révélée (#142) : révélée près d'un agonisant, voilée sinon ; à portée mais pas dans le bon état,
			-- l'invite refuserait : elle attend la fin de sa transition, sans bruit, puis renonce
			local veil = bot:GetAttribute(LightAttributes.Veil)
			if services.death and BotBrain.shouldToggleVeil(veil, BotBrain.wantedVeil(goal, position, veil)) then
				services.death:toggleVeil(bot)
				veil = bot:GetAttribute(LightAttributes.Veil)
			end
			if goal and action ~= "move" and not BotBrain.veilAllows(goal, veil) then
				st.memory.since = nil
				st.veilSince = st.veilSince or now
				if now - st.veilSince >= VEIL_WAIT then
					-- un coup refusé ne cache pas ce mortel au fauchage (mêmes identifiants : UserId)
					local key = if goal.kind == Goal.Strike then "strike:" .. tostring(goal.id) else goal.id
					st.refused[key] = now + REFUSED_TRAP_DELAY
					st.veilSince = nil
				end
				action = "wait"
			else
				st.veilSince = nil
			end
			-- Coup de faux en cours (#144) : pendant l'armé elle suit sa cible ; récupération ou essuie, pas d'autre coup
			local swing = services.death and services.death:swingOf(bot)
			if swing == Scythe.Phase.WindUp and goal and goal.kind == Goal.Strike and st.target then
				action = "chase"
			elseif swing ~= nil and action == "act" then
				action = "wait"
			end
		end
		-- Bruit continu d'une étape à la suivante du même piège (comme une Mort qui garde l'invite)
		local working = (action == "hold" or action == "act") and goal and goal.kind == Goal.Prepare
		setNoise(st, if working and goal then goal.id else nil)
		st.action = action
		if action == "move" and goal and goal.position then
			local path = st.path
			if
				(not path and now >= (st.retryAt or 0))
				or path and path.key ~= st.memory.key
				or now - path.at > REPATH_PERIOD
				or path and (path.target - goal.position).Magnitude > TARGET_MOVED
				or path and path.index > #path.points
			then
				requestPath(bot, st, goal, position)
			end
		else
			halt(st, root, humanoid)
			if action == "act" then
				perform(bot, st, goal)
			end
		end
	end

	-- Cette méthode permet de faire suivre sa cible à une Mort bot qui arme un coup (#144) : glissement en ligne droite
	-- à sa WalkSpeed, tournée vers elle, jusqu'à CHASE_STOP ; jamais à travers un mur (le corps ancré ne heurte rien).
	local function chase(bot, st, dt: number)
		local root, humanoid = bodyOf(bot)
		local target = st.target
		if not root or not humanoid or not root.Anchored or not target or not target.Parent then
			return
		end
		local flat = Vector3.new(target.Position.X - root.Position.X, 0, target.Position.Z - root.Position.Z)
		local distance = flat.Magnitude
		if distance < 1e-3 then
			return
		end
		if not LineOfSight.clear(root.Position, target.Position, target) then
			root.AssemblyLinearVelocity = Vector3.zero
			return
		end
		local step = math.clamp(distance - CHASE_STOP, 0, humanoid.WalkSpeed * dt)
		local nextPosition = root.Position + flat.Unit * step
		placeRoot(bot.Character, root, CFrame.lookAt(nextPosition, nextPosition + flat.Unit))
		root.AssemblyLinearVelocity = flat.Unit * (step / math.max(dt, 1e-3))
	end

	-- Cette méthode permet d'avancer un bot sur son chemin à chaque frame lorsqu'il marche : point suivant atteint, puis
	-- glissement du corps ancré à la WalkSpeed de son Humanoid, tourné vers sa marche.
	local function move(bot, dt: number)
		local st = brains[bot]
		if st and st.action == "chase" then
			chase(bot, st, dt)
			return
		end
		local path = st and st.path
		if not path or st.action ~= "move" then
			return
		end
		local root, humanoid = bodyOf(bot)
		if not root or not humanoid then
			return
		end
		local point = path.points[path.index]
		if point and BotBrain.flatDistance(root.Position, point) < WAYPOINT_REACH then
			path.index += 1
			point = path.points[path.index]
		end
		if not point or not root.Anchored then
			if root.Anchored then
				root.AssemblyLinearVelocity = Vector3.zero -- au bout du chemin : traîne et cape au repos
			end
			return
		end
		local speed = humanoid.WalkSpeed
		local target = point + Vector3.new(0, rootHeight(root, humanoid), 0)
		local delta = target - root.Position
		local distance = delta.Magnitude
		if speed <= 0 or distance < 1e-3 then
			root.AssemblyLinearVelocity = Vector3.zero
			return
		end
		local step = math.min(speed * dt, distance)
		local nextPosition = root.Position + delta.Unit * step
		local flat = Vector3.new(delta.X, 0, delta.Z)
		local look = if flat.Magnitude > 0.05 then flat.Unit else root.CFrame.LookVector
		placeRoot(bot.Character, root, CFrame.lookAt(nextPosition, nextPosition + look))
		-- Sans effet physique sur une pièce ancrée, mais lu par les effets qui suivent la vitesse (traîne, cape)
		root.AssemblyLinearVelocity = delta.Unit * (step / math.max(dt, 1e-3))
	end

	-- Cette méthode permet d'oublier un bot lorsqu'il quitte la manche ou que la manche s'arrête : bruit coupé, arrêt.
	local function forget(bot)
		local st = brains[bot]
		if not st then
			return
		end
		brains[bot] = nil
		setNoise(st, nil)
		local root, humanoid = bodyOf(bot)
		if root and humanoid then
			halt(st, root, humanoid)
		end
		-- Mort bot rendue à la physique (debout dans la zone d'attente, comme le corps d'un joueur)
		if st.released and st.released.Parent then
			st.released.Anchored = false
		end
	end

	RunService.Heartbeat:Connect(function(dt)
		if match:getPhase() ~= Match.Phase.Running then
			for bot in brains do
				forget(bot)
			end
			return
		end
		local bots = match:listBots()
		local present = {}
		for _, bot in bots do
			present[bot] = true
		end
		for bot in brains do
			if not present[bot] then
				forget(bot)
			end
		end
		thinkClock += dt
		if thinkClock >= THINK_PERIOD then
			thinkClock = 0
			local now = os.clock()
			for _, bot in bots do
				if match:getRole(bot) and not idle(bot) then
					think(bot, now)
				end
			end
		end
		for _, bot in bots do
			if not idle(bot) then
				local st = brains[bot]
				if st then
					st.idle = nil
				end
				move(bot, dt)
			else
				-- mis en pause : plus de chemin ni de bruit de préparation (relâché, il repart de là où on l'a posé),
				-- immobile : traîne et cape au repos
				local st = brains[bot]
				local root, humanoid = bodyOf(bot)
				if st and not st.idle then
					-- une seule fois à la mise en pause (relâché, il réfléchit de nouveau avant d'avancer)
					st.idle = true
					st.action = "idle"
					setNoise(st, nil)
					if root and humanoid then
						halt(st, root, humanoid)
					end
				elseif root and root.Anchored then
					root.AssemblyLinearVelocity = Vector3.zero
				end
			end
		end
	end)
end

return BotDriver
