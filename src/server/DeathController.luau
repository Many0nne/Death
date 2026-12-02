-- Contrôleur de la Mort (serveur) : décide qui agit comme la Mort ou comme mortel sur la lumière (attribut LightRole),
-- tient son état voilée / révélée (#142, règles Shared.DeathRules : bascule demandée par son client, transitions,
-- recharge) et règle sa vitesse selon cet état. Il publie l'état et ses instants (attributs DeathVeil, DeathVeilAt,
-- DeathVeilReadyAt, DeathVeilHold), que chaque client traduit en trouble ou en vrai modèle (Client.DeathView), en
-- gestes (Client.CloakAnimator, Client.DeathViewmodel) et en vue (Client.DeathSight), ainsi que la lumière ambiante
-- sur elle (DeathLit : son trouble se lit de près, sans la gêner). Pas de collision avec les mortels (groupes de
-- collision) : elle ne peut pas leur barrer le passage.
--
-- API, via `DeathController.get()` : :roleOf(player), :getDeath(), :veilOf(player), :isRevealed(player),
-- :toggleVeil(player), :veilNow(player) (dissipée), :setRooted(player, rooted) (la Mort immobile pendant la lutte pour
-- une âme, #6).
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathRules = require(Shared.DeathRules)
local LightAttributes = require(Shared.LightAttributes)
local MapTags = require(Shared.MapTags)
local TrapAttributes = require(Shared.TrapAttributes)
local Match = require(Shared.Match)

local LA = LightAttributes
local Role = DeathRules.Role

-- Groupes de collision : la Mort traverse les mortels (et inversement), les deux heurtent le décor
local GROUP_DEATH = "Death"
local GROUP_MORTALS = "Mortals"

local DeathController = {}
DeathController.__index = DeathController

-- Cette méthode permet de construire les dépendances réelles lorsque le contrôleur est créé en jeu.
local function defaultDeps()
	local RunService = game:GetService("RunService")
	local match = require(script.Parent.MatchService).get()
	return {
		-- Joueurs et faux joueurs de debug (Server.Roster) : un bot reçoit son rôle de lumière comme un joueur
		players = match:roster(),
		match = match,
		lights = require(script.Parent.LightService).get(),
		heartbeat = RunService.Heartbeat,
		isStudio = RunService:IsStudio(),
		-- Cette méthode permet de lire l'horloge partagée avec les clients lorsque l'état de voile change (ils calent les
		-- animations sur l'instant publié).
		serverTime = function()
			return workspace:GetServerTimeNow()
		end,
		-- Cette méthode permet de dire au joueur pourquoi sa bascule est refusée lorsqu'il appuie trop tôt (bandeau des
		-- messages de Client.TrapCues, événement de Server.TrapService).
		notify = function(player, text)
			local event = ReplicatedStorage:FindFirstChild(TrapAttributes.NoticeEvent)
			if event and event:IsA("RemoteEvent") and typeof(player) == "Instance" and player:IsA("Player") then
				event:FireClient(player, text)
			end
		end,
		-- Cette méthode permet de recevoir les demandes de bascule voilée / révélée lorsque le client de la Mort appuie sur
		-- sa touche (RemoteEvent LightAttributes.VeilEvent).
		listenToggle = function(handler)
			local event = Instance.new("RemoteEvent")
			event.Name = LA.VeilEvent
			event.Parent = ReplicatedStorage
			event.OnServerEvent:Connect(handler)
		end,
		-- Corps de la Mort (#73) : modèle revêtu par le joueur Mort, avatar rendu ensuite
		body = require(script.Parent.DeathBody),
		defer = task.defer,
		log = function(message)
			print("[Mort] " .. message)
		end,
	}
end

-- Cette méthode permet de créer le contrôleur à l'arrêt lorsqu'on veut l'instance du jeu (`get`) ou un contrôleur
-- isolé.
function DeathController.new(deps)
	return setmetatable({
		deps = deps or defaultDeps(),
		started = false,
		roles = {} :: { [any]: string }, -- Player -> rôle effectif publié
		characters = {} :: { [any]: Model }, -- Player -> personnage auquel le rôle a été appliqué
		-- Player -> état de voile, pour chaque joueur Mort (une seule en manche ; plusieurs possibles en bac à sable)
		veils = {} :: { [any]: DeathRules.VeilState },
		-- Player -> valeurs publiées (état, instants, lumière), pour ne réécrire un attribut que s'il change
		published = {} :: { [any]: { [string]: any } },
		-- Player immobilisé (lutte pour une âme) -> saut d'origine à rendre
		rooted = {} :: { [any]: { jumpHeight: number, jumpPower: number } },
		bodyPending = {} :: { [any]: boolean }, -- Player dont le changement de corps attend la frame suivante
	}, DeathController)
end

local instance = nil

-- Cette méthode permet de récupérer le contrôleur du serveur lorsqu'un autre module doit savoir qui est la Mort.
function DeathController.get()
	if not instance then
		instance = DeathController.new()
	end
	return instance
end

-- Cette méthode permet de déclarer les groupes de collision et de suivre joueurs et frames lorsque le serveur démarre
-- (une seule fois).
function DeathController:start()
	if self.started then
		return
	end
	self.started = true
	PhysicsService:RegisterCollisionGroup(GROUP_DEATH)
	PhysicsService:RegisterCollisionGroup(GROUP_MORTALS)
	PhysicsService:CollisionGroupSetCollidable(GROUP_DEATH, GROUP_MORTALS, false)
	local players = self.deps.players
	for _, player in players:GetPlayers() do
		self:_watchPlayer(player)
	end
	players.PlayerAdded:Connect(function(player)
		self:_watchPlayer(player)
	end)
	players.PlayerRemoving:Connect(function(player)
		self.roles[player] = nil
		self.characters[player] = nil
		self.veils[player] = nil
		self.published[player] = nil
		self.rooted[player] = nil
		self.bodyPending[player] = nil
	end)
	self.deps.heartbeat:Connect(function(dt)
		self:_step(dt)
	end)
	if self.deps.listenToggle then
		self.deps.listenToggle(function(player)
			local ok, err = self:toggleVeil(player)
			if not ok and err and self.deps.notify then
				self.deps.notify(player, err)
			end
		end)
	end
end

-- Lecture ------------------------------------------------------------------------------------------------------

-- Cette méthode permet de lire le rôle effectif d'un joueur pour la lumière lorsque disjoncteur ou ampoules le
-- demandent ("Death", "Mortal" ou nil).
function DeathController:roleOf(player): string?
	return self.roles[player]
end

-- Cette méthode permet de trouver le joueur qui joue la Mort lorsqu'un système agit sur elle (nil sinon ; en bac à
-- sable avec plusieurs Morts, la première trouvée).
function DeathController:getDeath(): any
	return next(self.veils)
end

-- Cette méthode permet de lire l'heure du contrôleur lorsque l'état de voile avance : l'horloge partagée avec les
-- clients (os.clock dans un contrôleur isolé qui ne la fournit pas).
function DeathController:_now(): number
	local serverTime = self.deps.serverTime
	return if serverTime then serverTime() else os.clock()
end

-- Cette méthode permet de lire l'état de voile d'un joueur Mort lorsqu'un système en dépend (DeathRules.Veil, nil
-- s'il n'est pas la Mort).
function DeathController:veilOf(player): string?
	local veil = self.veils[player]
	return if veil then veil.state else nil
end

-- Cette méthode permet de savoir si un joueur Mort est révélée lorsqu'il veut frapper ou faucher.
function DeathController:isRevealed(player): boolean
	return DeathRules.canStrike(self:veilOf(player))
end

-- Cette méthode permet de remettre un joueur Mort voilée sur-le-champ lorsqu'un faisceau l'a dissipée (elle se reforme
-- ailleurs, Server.FlashlightService) : son vrai corps ne doit pas apparaître là où elle reparaît ; recharge avant la
-- révélation suivante (#145 refera le faisceau).
function DeathController:veilNow(player)
	local veil = self.veils[player]
	if not veil then
		return
	end
	local now = self:_now()
	if veil.state ~= DeathRules.Veil.Veiled then
		DeathRules.forceVeil(veil, DeathRules.Veil.Veiled, now)
		veil.readyAt = now + DeathRules.REVEAL_COOLDOWN
		self:_publishVeil(player)
		self.deps.log(string.format("%s : voilée (dissipée)", player.Name))
	end
end

-- Cette méthode permet de basculer un joueur Mort entre voilée et révélée lorsqu'il le demande (touche, bot) ; renvoie
-- si la bascule a eu lieu et la raison d'un refus (pas la Mort, transition, recharge, lutte en cours).
function DeathController:toggleVeil(player): (boolean, string?)
	local veil = self.veils[player]
	if not veil then
		return false, "pas la Mort"
	end
	local ok, err = DeathRules.toggleVeil(veil, self:_now(), self.rooted[player] ~= nil)
	if ok then
		self:_publishVeil(player)
		self.deps.log(string.format("%s : %s", player.Name, veil.state))
	end
	return ok, err
end

-- Cette méthode permet d'immobiliser la Mort ou de lui rendre sa vitesse lorsque sa faux tire une âme (lutte pendant
-- un massage, Server.AgonyService).
function DeathController:setRooted(player, rooted: boolean)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local saved = self.rooted[player]
	if rooted and not saved then
		self.rooted[player] = {
			jumpHeight = if humanoid then humanoid.JumpHeight else 7.2,
			jumpPower = if humanoid then humanoid.JumpPower else 50,
		}
	elseif not rooted and saved then
		self.rooted[player] = nil
		if humanoid then
			humanoid.JumpHeight = saved.jumpHeight
			humanoid.JumpPower = saved.jumpPower
		end
	end
end

-- Boucle -------------------------------------------------------------------------------------------------------

-- Cette méthode permet de calculer le rôle effectif d'un joueur lorsque la manche ou le debug change (règle pure
-- DeathRules.lightRole).
function DeathController:_computeRole(player): string?
	local match = self.deps.match
	local running = match:getPhase() == Match.Phase.Running
	return DeathRules.lightRole({
		running = running,
		matchRole = if running then match:getRole(player) else nil,
		alive = running and match:getMortalState(player) == Match.MortalState.Alive,
		isStudio = self.deps.isStudio,
		debugDeath = player:GetAttribute(LA.DebugDeath) == true,
	})
end

-- Cette méthode permet d'avancer d'une frame lorsque le Heartbeat tombe : rôles publiés, puis état de voile, vitesse
-- et lumière de chaque joueur Mort.
function DeathController:_step(dt: number)
	for _, player in self.deps.players:GetPlayers() do
		local role = self:_computeRole(player)
		local character = player.Character
		if role ~= self.roles[player] or character ~= self.characters[player] then
			self:_applyRole(player, role, character)
		end
		if role == Role.Death then
			self:_stepDeath(player, dt)
		end
	end
end

-- Cette méthode permet d'écrire un attribut de voile d'un joueur Mort lorsqu'il change (nil : retiré).
function DeathController:_set(player, name: string, value: any)
	local published = self.published[player]
	if not published then
		published = {}
		self.published[player] = published
	end
	if published[name] ~= value or player:GetAttribute(name) ~= value then
		published[name] = value
		player:SetAttribute(name, value)
	end
end

-- Cette méthode permet de publier l'état de voile d'un joueur Mort lorsqu'il change : état, instant de début, fin de
-- la recharge, avancée figée (debug).
function DeathController:_publishVeil(player)
	local veil = self.veils[player]
	self:_set(player, LA.Veil, if veil then veil.state else nil)
	self:_set(player, LA.VeilAt, if veil then veil.since else nil)
	self:_set(player, LA.VeilReadyAt, if veil then veil.readyAt else nil)
	self:_set(player, LA.VeilHold, if veil then veil.hold else nil)
	if not veil then
		self:_set(player, LA.Lit, nil)
	end
end

-- Cette méthode permet d'avancer l'état de voile d'un joueur Mort lorsqu'une frame passe (fin de transition, debug),
-- puis de régler sa vitesse selon cet état et de publier la lumière ambiante sur lui (le trouble se lit de près).
function DeathController:_stepDeath(player, _dt: number)
	local veil = self.veils[player]
	local now = self:_now()
	if self.deps.isStudio then
		local forced = player:GetAttribute(LA.DebugDeathVeil)
		if forced ~= nil then
			player:SetAttribute(LA.DebugDeathVeil, nil)
			if DeathRules.forceVeil(veil, forced, now) then
				self:_publishVeil(player)
				self.deps.log(string.format("%s : %s (debug)", player.Name, tostring(forced)))
			end
		end
	end
	if DeathRules.stepVeil(veil, now) then
		self:_publishVeil(player)
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return
	end
	-- CFrame.Position : lisible aussi sous Lune (tests), comme dans les autres services
	self:_set(player, LA.Lit, self.deps.lights:isLit(root.CFrame.Position))
	-- Réécrite à chaque frame : un autre script (ou un reset du personnage) ne peut pas la faire dériver ; une transition
	-- figée par le debug fige aussi la Mort (captures sous des angles fixes)
	local rooted = self.rooted[player] ~= nil
	humanoid.WalkSpeed = if rooted or veil.hold then 0 else DeathRules.speedOf(veil.state)
	if rooted and humanoid.JumpHeight ~= 0 then
		humanoid.JumpHeight = 0
		humanoid.JumpPower = 0
	end
end

-- Cette méthode permet d'appliquer un rôle à un joueur et à son personnage lorsqu'il change ou que le personnage
-- réapparaît : attribut LightRole, groupe de collision, nom masqué et vitesse de la Mort, ou retour à la normale.
function DeathController:_applyRole(player, role: string?, character: Model?)
	local previous = self.roles[player]
	self.roles[player] = role
	self.characters[player] = character
	player:SetAttribute(LA.LightRole, role)
	if role ~= Role.Death then
		if self.veils[player] then
			self.veils[player] = nil
			self:_publishVeil(player)
		end
		self.published[player] = nil
	elseif previous ~= role then
		-- la Mort commence voilée
		self.veils[player] = DeathRules.newVeil(self:_now())
		self:_publishVeil(player)
	end
	if previous ~= role then
		self.deps.log(string.format("%s : rôle lumière %s", player.Name, tostring(role)))
	end
	if not character then
		return
	end
	self:_updateBody(player, role, character)
	local isDeath = role == Role.Death
	local group = if isDeath then GROUP_DEATH else GROUP_MORTALS
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = group
		end
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		-- Le nom au-dessus de la tête trahirait la Mort voilée
		humanoid.DisplayDistanceType = if isDeath
			then Enum.HumanoidDisplayDistanceType.None
			else Enum.HumanoidDisplayDistanceType.Viewer
		if not isDeath and previous == Role.Death then
			humanoid.WalkSpeed = DeathRules.MORTAL_SPEED
		end
	end
end

-- Cette méthode permet de changer le corps d'un joueur lorsqu'il devient la Mort ou cesse de l'être (#73) : différé
-- d'une frame (le personnage est remplacé), annulé si rôle ou personnage ont changé entre-temps ; un bot est ignoré.
function DeathController:_updateBody(player, role: string?, character: Model)
	local body = self.deps.body
	if not body or self.bodyPending[player] or typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local change = DeathRules.bodyChange(role, body.isWorn(character))
	if not change then
		return
	end
	self.bodyPending[player] = true
	self.deps.defer(function()
		self.bodyPending[player] = nil
		if self.roles[player] ~= role or player.Character ~= character then
			return
		end
		if change == DeathRules.BodyChange.Dress then
			body.dress(player)
		else
			body.undress(player)
		end
	end)
end

-- Cette méthode permet de suivre un joueur lorsqu'il rejoint le serveur : groupe de collision des pièces ajoutées
-- plus tard (accessoires) et, en Studio, l'attribut DebugDeath.
function DeathController:_watchPlayer(player)
	-- Cette méthode permet de ranger dans le bon groupe chaque pièce ajoutée à un personnage lorsqu'il s'équipe.
	local function watchCharacter(character: Model)
		character.DescendantAdded:Connect(function(part)
			if part:IsA("BasePart") then
				part.CollisionGroup = if self.roles[player] == Role.Death then GROUP_DEATH else GROUP_MORTALS
			end
		end)
	end
	-- Personnage déjà présent au démarrage : CharacterAdded ne se déclenchera pas pour lui
	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
	if self.deps.isStudio then
		player.AttributeChanged:Connect(function(name)
			if name == LA.DebugDeath and player:GetAttribute(name) == true then
				self:_toDeathSpawn(player)
			end
		end)
	end
end

-- Cette méthode permet de téléporter un joueur sur une apparition de la Mort (cave) lorsque DebugDeath l'active hors
-- manche, pour tester la Mort seul en Studio.
function DeathController:_toDeathSpawn(player)
	if self.deps.match:getPhase() == Match.Phase.Running then
		return
	end
	local character = player.Character
	if not character then
		return
	end
	for _, spawn in game:GetService("CollectionService"):GetTagged(MapTags.DeathSpawn) do
		if spawn:IsA("BasePart") then
			character:PivotTo(CFrame.new(spawn.Position + Vector3.new(0, 3, 0)))
			return
		end
	end
end

return DeathController
