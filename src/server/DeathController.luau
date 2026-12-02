-- Contrôleur de la Mort (serveur) : décide qui agit comme la Mort ou comme mortel sur la lumière (attribut LightRole),
-- tient son état voilée / révélée (#142, règles Shared.DeathRules : bascule demandée par son client, transitions,
-- recharge) et règle sa vitesse selon cet état. Il publie l'état et ses instants (attributs DeathVeil, DeathVeilAt,
-- DeathVeilReadyAt, DeathVeilHold), que chaque client traduit en trouble ou en vrai modèle (Client.DeathView), en
-- gestes (Client.CloakAnimator, Client.DeathViewmodel) et en vue (Client.DeathSight). La lumière ne la gêne en rien.
-- Pas de collision avec les mortels (groupes de collision) : elle ne peut pas leur barrer le passage.
-- Coup de faux (#144, règles Shared.Scythe) : demandé par son client (RemoteEvent ScytheAttributes.StrikeEvent), un
-- bot ou le debug ; armé, puis la frappe tranche et Server.ScytheService décide du touché ; essuie (arrêtée) ou
-- récupération. Publié par les attributs DeathSwing, DeathSwingAt, DeathSwingHit (Shared.ScytheAttributes).
--
-- API, via `DeathController.get()` : :roleOf(player), :getDeath(), :veilOf(player), :isRevealed(player),
-- :toggleVeil(player), :veilNow(player) (dissipée), :setRooted(player, rooted) (la Mort immobile pendant la lutte pour
-- une âme, #6), :strike(player) (coup de faux), :swingOf(player) (phase du coup, nil : prête),
-- :setStrikeResolver(fn) (qui décide du touché : Server.ScytheService, branché par le point d'entrée du serveur).
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathRules = require(Shared.DeathRules)
local LightAttributes = require(Shared.LightAttributes)
local MapTags = require(Shared.MapTags)
local Scythe = require(Shared.Scythe)
local ScytheAttributes = require(Shared.ScytheAttributes)
local TrapAttributes = require(Shared.TrapAttributes)
local Match = require(Shared.Match)

local LA = LightAttributes
local SA = ScytheAttributes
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
		-- Cette méthode permet de recevoir les demandes de coup de faux lorsque le client de la Mort clique (RemoteEvent
		-- ScytheAttributes.StrikeEvent, #144).
		listenStrike = function(handler)
			local event = Instance.new("RemoteEvent")
			event.Name = SA.StrikeEvent
			event.Parent = ReplicatedStorage
			event.OnServerEvent:Connect(handler)
		end,
		-- Cette méthode permet de jouer le sifflement de la faux sur le corps de la Mort lorsque la frappe tranche (son
		-- provisoire fourni avec le client Roblox, entendu des mortels proches ; #150 fera le vrai).
		playSwing = function(player)
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not root then
				return
			end
			local sound = Instance.new("Sound")
			sound.Name = "ScytheSwing"
			sound.SoundId = "rbxasset://sounds/swordslash.wav"
			sound.Volume = 0.9
			sound.PlaybackSpeed = 0.7
			sound.RollOffMaxDistance = 60
			sound.Parent = root
			sound:Play()
			game:GetService("Debris"):AddItem(sound, 2)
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
		-- Player -> coup de faux en cours (#144), pour chaque joueur Mort
		swings = {} :: { [any]: Scythe.Swing },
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
		self.swings[player] = nil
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
	if self.deps.listenStrike then
		self.deps.listenStrike(function(player)
			local ok, err = self:strike(player)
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
		self:_cancelSwing(player)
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
	local swing = self.swings[player]
	if swing and Scythe.blocksVeil(swing.phase) then
		return false, if swing.phase == Scythe.Phase.Wipe then "tu essuies ta faux" else "coup de faux engagé"
	end
	local ok, err = DeathRules.toggleVeil(veil, self:_now(), self.rooted[player] ~= nil)
	if ok then
		self:_publishVeil(player)
		self.deps.log(string.format("%s : %s", player.Name, veil.state))
	end
	return ok, err
end

-- Cette méthode permet de lancer un coup de faux lorsque la Mort le demande (clic, bot, debug) : révélée seulement,
-- pas pendant un autre coup ni pendant la lutte pour une âme ; renvoie si le coup part et la raison d'un refus.
function DeathController:strike(player): (boolean, string?)
	local veil = self.veils[player]
	local swing = self.swings[player]
	if not veil or not swing then
		return false, "pas la Mort"
	end
	if self.rooted[player] then
		return false, "ta faux tient une âme"
	end
	local ok, err = Scythe.begin(swing, self:_now(), veil.state)
	if ok then
		self:_publishSwing(player)
		self.deps.log(string.format("%s : coup de faux armé", player.Name))
	end
	return ok, err
end

-- Cette méthode permet de brancher qui décide du touché lorsque le serveur démarre (Server.ScytheService:strike :
-- portée, cône, vue ; marque ou agonie) ; `resolver(player)` renvoie si un mortel est touché.
function DeathController:setStrikeResolver(resolver: (any) -> boolean)
	self.deps.landStrike = resolver
end

-- Cette méthode permet de lire la phase du coup d'un joueur Mort lorsqu'un système en dépend (Scythe.Phase, nil :
-- prête ou pas la Mort).
function DeathController:swingOf(player): string?
	local swing = self.swings[player]
	return if swing then swing.phase else nil
end

-- Cette méthode permet d'annuler le coup d'un joueur Mort lorsqu'il cesse d'être révélée pendant l'armé (dissipée).
function DeathController:_cancelSwing(player)
	local swing = self.swings[player]
	if swing and swing.phase then
		Scythe.cancel(swing)
		self:_publishSwing(player)
	end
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
end

-- Cette méthode permet de publier le coup de faux d'un joueur Mort lorsqu'il change : phase, début du dernier coup,
-- touché ou raté (Shared.ScytheAttributes).
function DeathController:_publishSwing(player)
	local swing = self.swings[player]
	self:_set(player, SA.Swing, if swing then swing.phase else nil)
	self:_set(player, SA.SwingAt, if swing then swing.at else nil)
	self:_set(player, SA.SwingHit, if swing then swing.hit else nil)
end

-- Cette méthode permet d'avancer le coup de faux d'un joueur Mort lorsqu'une frame passe : la frappe tranche au bout de
-- l'armé (touché décidé par Server.ScytheService ; annulée si elle n'est plus révélée ou que sa faux tient une âme),
-- puis la Mort redevient prête.
function DeathController:_stepSwing(player, veil: DeathRules.VeilState, now: number)
	local swing = self.swings[player]
	if not swing then
		return
	end
	if self.deps.isStudio and player:GetAttribute(SA.DebugStrike) ~= nil then
		player:SetAttribute(SA.DebugStrike, nil)
		local ok, err = self:strike(player)
		self.deps.log(string.format("%s : DebugStrike %s", player.Name, if ok then "lancé" else tostring(err)))
	end
	local event = Scythe.step(swing, now)
	if event == "Land" then
		-- plus révélée (dissipée) ou la faux tient une âme (lutte commencée pendant l'armé) : coup annulé
		if not DeathRules.canStrike(veil.state) or self.rooted[player] then
			Scythe.cancel(swing)
		else
			-- la frappe est posée avant de résoudre le touché : une erreur du résolveur ne la rejoue pas à la frame suivante
			Scythe.land(swing, false)
			local hit = false
			if self.deps.landStrike then
				local ok, result = pcall(self.deps.landStrike, player)
				hit = ok and result == true
				if not ok then
					self.deps.log(string.format("%s : touché non résolu (%s)", player.Name, tostring(result)))
				end
			end
			Scythe.land(swing, hit)
			if self.deps.playSwing then
				self.deps.playSwing(player)
			end
			self.deps.log(string.format("%s : coup de faux %s", player.Name, if hit then "touché" else "raté"))
		end
		self:_publishSwing(player)
	elseif event == "Ready" then
		self:_publishSwing(player)
	end
end

-- Cette méthode permet d'avancer l'état de voile d'un joueur Mort lorsqu'une frame passe (fin de transition, debug),
-- puis son coup de faux, et de régler sa vitesse selon ces états.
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
	self:_stepSwing(player, veil, now)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return
	end
	-- Réécrite à chaque frame : un autre script (ou un reset du personnage) ne peut pas la faire dériver ; une transition
	-- figée par le debug fige aussi la Mort (captures sous des angles fixes)
	local rooted = self.rooted[player] ~= nil
	local swing = self.swings[player]
	local swingSpeed = Scythe.speedDuring(if swing then swing.phase else nil)
	humanoid.WalkSpeed = if rooted or veil.hold then 0 else swingSpeed or DeathRules.speedOf(veil.state)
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
			self.swings[player] = nil
			self:_publishVeil(player)
			self:_publishSwing(player)
		end
		self.published[player] = nil
	elseif previous ~= role then
		-- la Mort commence voilée
		self.veils[player] = DeathRules.newVeil(self:_now())
		self.swings[player] = Scythe.newSwing()
		self:_publishVeil(player)
		self:_publishSwing(player)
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
