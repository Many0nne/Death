-- Coups de faux reçus (serveur, #144), règles Shared.Scythe, abonné aux événements de Server.MatchService :
-- - touché : quand la frappe d'une Mort tranche (Server.DeathController), le mortel vivant le plus proche dans son cône,
--   à portée et sans mur entre eux (Shared.LineOfSight) ; jamais décidé par un client ;
-- - 1er coup : marqué (attributs DeathMarked, DeathMarkedAt ; DeathHit = "Mark" : son écran trébuche et se teinte de
--   gris, Client.MarkView), poussée de vitesse Scythe.BOOST_SPEED pendant Scythe.BOOST_TIME, massage interrompu ;
-- - 2e coup sur un marqué : accident (MatchService:accident : agonie, ou mort sans agonie s'il a déjà été ranimé),
--   DeathHit = "Down" (son écran chute) ;
-- - mort par Roblox pendant la manche (#48, Server.MatchSpawner) : compte comme un coup (`hit`, sans trébucher) ;
-- - un mortel ranimé (sorti de l'agonie) reste marqué ; mort ou sauvé, il ne l'est plus ;
-- - relever : invite « Relever » sur un marqué, tenue Scythe.HELP_TIME par un autre mortel vivant à côté de lui ; elle
--   est interrompue si l'un des deux bouge (Scythe.helpIntact). Seul, on reste marqué.
--
-- API, via `ScytheService.get()` : :strike(death) (frappe qui tranche, renvoie le touché), :hit(player, quiet?) (coup
-- reçu : Scythe.Outcome ou nil et la raison), :mark(player, quiet?), :unmark(player), :isMarked(player).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathRules = require(Shared.DeathRules)
local HudFormat = require(Shared.HudFormat)
local LightAttributes = require(Shared.LightAttributes)
local Match = require(Shared.Match)
local Scythe = require(Shared.Scythe)
local ScytheAttributes = require(Shared.ScytheAttributes)

local LA = LightAttributes
local SA = ScytheAttributes
local Role = DeathRules.Role
local Outcome = Scythe.Outcome

-- Hauteur d'où part la faux au-dessus de la racine de la Mort (studs) : à hauteur de poitrine, pour la ligne de vue
local BLADE_HEIGHT = 1
-- Invite « Relever » interrompue (un des deux a bougé) : cachée ce temps-là (secondes), ce qui lâche le maintien
local HELP_BREAK = 0.6
-- Maintien lâché : gardé ce temps-là (secondes) pour le déclenchement, que Roblox envoie après PromptButtonHoldEnded
-- (constaté dans Studio : sans ce délai, toute relève finie était refusée), puis oublié
local HELP_RELEASE = 0.5

local ScytheService = {}
ScytheService.__index = ScytheService

export type Deps = {
	match: any, -- MatchService : MortalStateChanged, PhaseChanged, MatchStarted, getRole, getMortalState, accident
	players: any, -- participants (Server.Roster, API de Players) : GetPlayers, PlayerRemoving
	agony: any?, -- AgonyService : stopMassage(player)
	isStudio: boolean,
	clock: () -> number,
	serverTime: () -> number, -- horloge partagée avec les clients (workspace:GetServerTimeNow)
	lineOfSight: (Vector3, Vector3, Instance) -> boolean,
	-- branche Triggered, PromptButtonHoldBegan et PromptButtonHoldEnded d'une invite (joueur en argument)
	connectPrompt: (any, (any) -> (), (any) -> (), (any) -> ()) -> (),
	notify: (any, string) -> (),
	heartbeat: any?,
	log: (string) -> (),
	warn: (string) -> (),
}

-- Cette méthode permet de construire les dépendances réelles (services Roblox) lorsque le service est créé en jeu.
local function defaultDeps(): Deps
	local RunService = game:GetService("RunService")
	local LineOfSight = require(Shared.LineOfSight)
	local TrapAttributes = require(Shared.TrapAttributes)
	local match = require(script.Parent.MatchService).get()
	return {
		match = match,
		players = match:roster(), -- joueurs et faux joueurs de debug (Server.Roster) : un bot est frappé comme un joueur
		agony = require(script.Parent.AgonyService).get(),
		isStudio = RunService:IsStudio(),
		clock = os.clock,
		-- Cette méthode permet de lire l'horloge partagée avec les clients lorsqu'un instant est publié.
		serverTime = function()
			return workspace:GetServerTimeNow()
		end,
		lineOfSight = LineOfSight.clear,
		-- Cette méthode permet de brancher une invite lorsqu'elle est créée : début et fin du maintien, déclenchement.
		connectPrompt = function(prompt, onTriggered, onHoldBegan, onHoldEnded)
			prompt.PromptButtonHoldBegan:Connect(onHoldBegan)
			prompt.PromptButtonHoldEnded:Connect(onHoldEnded)
			prompt.Triggered:Connect(onTriggered)
		end,
		-- Cette méthode permet d'afficher un message bref à un joueur lorsque son action est refusée (bandeau des pièges) ;
		-- un faux joueur de debug n'a pas de client à prévenir.
		notify = function(player, text)
			local notice = ReplicatedStorage:FindFirstChild(TrapAttributes.NoticeEvent)
			if notice and notice:IsA("RemoteEvent") and typeof(player) == "Instance" and player:IsA("Player") then
				notice:FireClient(player, text)
			end
		end,
		heartbeat = RunService.Heartbeat,
		-- Cette méthode permet d'écrire un message de la faux dans la sortie lorsqu'un coup touche ou qu'une marque change.
		log = function(message)
			print("[Faux] " .. message)
		end,
		-- Cette méthode permet de signaler un refus ou une anomalie de la faux dans la sortie.
		warn = function(message)
			warn("[Faux] " .. message)
		end,
	}
end

-- Cette méthode permet de créer le service à l'arrêt lorsqu'on veut l'instance du jeu (`get`) ou un service isolé en
-- test (`deps` simulées).
function ScytheService.new(deps: Deps?)
	return setmetatable({
		deps = deps or defaultDeps(),
		started = false,
		-- Tables ordinaires (une clé faible sur un Player peut être ramassée en pleine manche, #58) : vidées au départ
		marks = {} :: { [any]: { prompt: any?, root: any? } }, -- mortel marqué -> invite « Relever » posée sur lui
		boosts = {} :: { [any]: number }, -- mortel -> fin de sa poussée de vitesse (horloge)
		-- invite -> mortel qui relève -> son maintien : début (horloge), positions de départ des deux, fin du maintien
		-- (plusieurs mortels peuvent relever le même marqué en même temps : chacun son maintien)
		helps = {} :: {
			[any]: { [any]: { began: number, helperFrom: Vector3, markedFrom: Vector3, endedAt: number? } },
		},
		blocked = {} :: { [any]: number }, -- invite cachée après une relève interrompue -> fin (horloge)
	}, ScytheService)
end

local instance = nil

-- Cette méthode permet de récupérer le service du serveur lorsqu'un autre module en a besoin (Mort qui frappe, mort par
-- Roblox) ; il est créé au premier appel avec les services Roblox.
function ScytheService.get()
	if not instance then
		instance = ScytheService.new()
	end
	return instance
end

-- Cette méthode permet de brancher le service sur la manche et les frames lorsque le serveur démarre (une seule fois).
function ScytheService:start()
	if self.started then
		return
	end
	self.started = true
	local match = self.deps.match
	match.MortalStateChanged:Connect(function(change)
		self:_onStateChanged(change)
	end)
	match.PhaseChanged:Connect(function(phase)
		if phase ~= Match.Phase.Running then
			self:reset()
		end
	end)
	match.MatchStarted:Connect(function()
		self:reset()
	end)
	local players = self.deps.players
	if players.PlayerRemoving then
		players.PlayerRemoving:Connect(function(player)
			self:_forget(player)
		end)
	end
	if self.deps.heartbeat then
		self.deps.heartbeat:Connect(function()
			self:step()
		end)
	end
end

-- Corps -----------------------------------------------------------------------------------------------------------

-- Cette méthode permet de lire la racine et l'Humanoid d'un participant lorsqu'on agit sur son personnage (nil sinon).
local function bodyOf(player): (BasePart?, Humanoid?)
	local character = player and player.Character
	if not character then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return if root and root:IsA("BasePart") then root else nil, humanoid
end

-- Cette méthode permet de savoir si un participant est un mortel vivant de la manche lorsqu'il peut être frappé ou
-- relever.
function ScytheService:_isAliveMortal(player): boolean
	local match = self.deps.match
	return match:getRole(player) == Match.Role.Mortal and match:getMortalState(player) == Match.MortalState.Alive
end

-- Frappe ----------------------------------------------------------------------------------------------------------

-- Cette méthode permet de décider du touché lorsque la frappe d'une Mort tranche : mortel vivant le plus proche dans
-- son cône (Scythe.pickTarget), sans mur entre eux ; renvoie true s'il est touché (marqué ou mis à terre).
function ScytheService:strike(death): boolean
	local root = bodyOf(death)
	if not root then
		return false
	end
	local origin = root.CFrame.Position
	local look = root.CFrame.LookVector
	local blade = origin + Vector3.new(0, BLADE_HEIGHT, 0)
	local candidates = {}
	for _, player in self.deps.players:GetPlayers() do
		if player ~= death and self:_isAliveMortal(player) then
			local target = bodyOf(player)
			if target then
				table.insert(candidates, { player = player, root = target, position = target.CFrame.Position })
			end
		end
	end
	-- du plus proche au plus loin dans le cône : un mortel caché derrière un mur ne protège pas celui qui est à découvert
	while true do
		local best = Scythe.pickTarget(origin, look, candidates)
		if not best then
			return false
		end
		if self.deps.lineOfSight(blade, best.position, best.root) then
			local outcome = self:hit(best.player)
			return outcome ~= nil
		end
		table.remove(candidates, table.find(candidates, best))
	end
end

-- Cette méthode permet d'appliquer un coup reçu par un mortel vivant lorsqu'une faux le touche ou qu'il meurt par
-- Roblox (#48, `quiet` : sans trébucher ni poussée) : marqué la première fois, agonie (accident) s'il l'était déjà.
-- Renvoie l'issue (Scythe.Outcome) ou nil et la raison.
function ScytheService:hit(player, quiet: boolean?): (string?, string?)
	if not self:_isAliveMortal(player) then
		return nil, "pas un mortel vivant"
	end
	local outcome = Scythe.outcome(self:isMarked(player))
	if outcome == Outcome.Mark then
		self:mark(player, quiet)
		return outcome
	end
	local ok, err = self.deps.match:accident(player)
	if not ok then
		self.deps.warn(string.format("%s : coup refusé (%s)", player.Name, tostring(err)))
		return nil, err
	end
	if not quiet then
		player:SetAttribute(SA.Hit, Outcome.Down)
		player:SetAttribute(SA.HitAt, self.deps.serverTime())
	end
	self.deps.log(string.format("%s : 2e coup, à terre", player.Name))
	return outcome
end

-- Marque ----------------------------------------------------------------------------------------------------------

-- Cette méthode permet de savoir si un mortel est marqué lorsqu'un coup le touche ou que le HUD l'affiche.
function ScytheService:isMarked(player): boolean
	return self.marks[player] ~= nil
end

-- Cette méthode permet de marquer un mortel lorsqu'un 1er coup le touche (trébuche, poussée de vitesse, massage
-- interrompu) ou qu'il est ranimé ou tué par Roblox (`quiet` : marque seule).
function ScytheService:mark(player, quiet: boolean?)
	if not self.marks[player] then
		self.marks[player] = { prompt = nil, root = nil }
		player:SetAttribute(SA.Marked, true)
		player:SetAttribute(SA.MarkedAt, self.deps.serverTime())
	end
	if not quiet then
		player:SetAttribute(SA.Hit, Outcome.Mark)
		player:SetAttribute(SA.HitAt, self.deps.serverTime())
		self.boosts[player] = self.deps.clock() + Scythe.BOOST_TIME
		if self.deps.agony and self.deps.agony.stopMassage then
			self.deps.agony:stopMassage(player)
		end
		self:_applyBoost(player)
	end
	self:_attach(player)
	self.deps.log(string.format("%s : marqué%s", player.Name, if quiet then "" else " (1er coup)"))
end

-- Cette méthode permet de retirer la marque d'un mortel lorsqu'il est relevé, meurt, est sauvé ou que la manche
-- s'arrête : attributs et invite retirés.
function ScytheService:unmark(player)
	local entry = self.marks[player]
	if not entry then
		return
	end
	self.marks[player] = nil
	self:_detach(entry)
	player:SetAttribute(SA.Marked, nil)
	player:SetAttribute(SA.MarkedAt, nil)
end

-- Cette méthode permet de donner sa poussée de vitesse à un mortel marqué lorsqu'elle commence ou que son personnage
-- change ; un mortel immobilisé par l'agonie (massage) n'est pas poussé.
function ScytheService:_applyBoost(player)
	local _, humanoid = bodyOf(player)
	if humanoid and humanoid.WalkSpeed > 0 and humanoid.WalkSpeed ~= Scythe.BOOST_SPEED then
		humanoid.WalkSpeed = Scythe.BOOST_SPEED
	end
end

-- Cette méthode permet de rendre sa vitesse de mortel à un participant lorsque sa poussée se termine (seulement si
-- personne d'autre ne l'a changée entre-temps).
function ScytheService:_endBoost(player)
	self.boosts[player] = nil
	local _, humanoid = bodyOf(player)
	if humanoid and humanoid.WalkSpeed == Scythe.BOOST_SPEED then
		humanoid.WalkSpeed = DeathRules.MORTAL_SPEED
	end
end

-- Relever ---------------------------------------------------------------------------------------------------------

-- Cette méthode permet de poser l'invite « Relever » sur le personnage actuel d'un marqué lorsqu'il est marqué ou
-- réapparaît (rien tant qu'il n'a pas de personnage).
function ScytheService:_attach(player)
	local entry = self.marks[player]
	local root = bodyOf(player)
	if not entry or root == entry.root then
		return
	end
	self:_detach(entry)
	if not root then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = SA.HelpPromptName
	prompt.Enabled = false
	prompt.RequiresLineOfSight = false
	prompt.ActionText = "Relever"
	prompt.ObjectText = HudFormat.displayName((player :: any).DisplayName, player.Name)
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = Scythe.HELP_TIME
	prompt.MaxActivationDistance = Scythe.HELP_DISTANCE
	prompt:SetAttribute(LA.PromptRole, Role.Mortal)
	prompt:SetAttribute(LA.PromptState, Match.MortalState.Alive)
	prompt:SetAttribute(LA.PromptAvailable, true)
	prompt:SetAttribute(LA.PromptSight, true)
	prompt:AddTag(LA.PromptTag)
	prompt.Parent = root
	entry.prompt = prompt
	entry.root = root
	self.deps.connectPrompt(prompt, function(helper)
		self:_onHelp(player, prompt, helper)
	end, function(helper)
		self:_onHelpBegan(player, prompt, helper)
	end, function(helper)
		local holds = self.helps[prompt]
		local help = holds and holds[helper]
		if help then
			help.endedAt = self.deps.clock()
		end
	end)
end

-- Cette méthode permet de retirer l'invite « Relever » d'un marqué lorsqu'il n'est plus marqué ou que son personnage
-- change.
function ScytheService:_detach(entry)
	if entry.prompt then
		self.helps[entry.prompt] = nil
		self.blocked[entry.prompt] = nil
		entry.prompt:Destroy()
	end
	entry.prompt = nil
	entry.root = nil
end

-- Cette méthode permet de noter le début d'une relève lorsqu'un mortel commence à tenir l'invite : positions de départ
-- des deux, surveillées jusqu'à la fin du maintien.
function ScytheService:_onHelpBegan(marked, prompt, helper)
	local from = bodyOf(helper)
	local to = bodyOf(marked)
	if not from or not to or helper == marked then
		return
	end
	local holds = self.helps[prompt]
	if not holds then
		holds = {}
		self.helps[prompt] = holds
	end
	holds[helper] = {
		began = self.deps.clock(),
		helperFrom = from.CFrame.Position,
		markedFrom = to.CFrame.Position,
	}
end

-- Cette méthode permet de relever un marqué lorsqu'un mortel a tenu l'invite jusqu'au bout : rôle, état, maintien
-- complet et intact (personne n'a bougé), distance et vue revérifiés par le serveur.
function ScytheService:_onHelp(marked, prompt, helper)
	local holds = self.helps[prompt]
	local help = holds and holds[helper]
	if holds then
		holds[helper] = nil
	end
	if helper == marked or not self:_isAliveMortal(helper) or not self:_isAliveMortal(marked) then
		return
	end
	if not help then
		self.deps.warn(helper.Name .. " : relève refusée, maintien inconnu")
		return
	end
	if not DeathRules.isHoldValid(self.deps.clock() - help.began, Scythe.HELP_TIME) then
		self.deps.warn(helper.Name .. " : relève refusée, maintien invalide")
		return
	end
	local from = bodyOf(helper)
	local to = bodyOf(marked)
	if not from or not to then
		return
	end
	if not Scythe.helpIntact(help.helperFrom, from.CFrame.Position, help.markedFrom, to.CFrame.Position) then
		self.deps.notify(helper, "relève interrompue : ne bougez pas")
		return
	end
	local distance = (to.CFrame.Position - from.CFrame.Position).Magnitude
	if distance > Scythe.HELP_DISTANCE + DeathRules.DISTANCE_TOLERANCE then
		self.deps.warn(helper.Name .. " : relève refusée, trop loin")
		return
	end
	if not self.deps.lineOfSight(from.CFrame.Position, to.CFrame.Position, to) then
		self.deps.warn(helper.Name .. " : relève refusée, hors de vue")
		return
	end
	self:unmark(marked)
	self.deps.log(string.format("%s relève %s", helper.Name, marked.Name))
end

-- Boucle ----------------------------------------------------------------------------------------------------------

-- Cette méthode permet d'avancer d'une frame lorsque le Heartbeat tombe : commandes de debug, invites sur le personnage
-- actuel des marqués, relèves interrompues (l'un a bougé), poussées de vitesse.
function ScytheService:step()
	local now = self.deps.clock()
	if self.deps.isStudio then
		for _, player in self.deps.players:GetPlayers() do
			local debug = player:GetAttribute(SA.DebugMark)
			if debug ~= nil then
				player:SetAttribute(SA.DebugMark, nil)
				self:_onDebugMark(player, debug)
			end
		end
	end
	for player in self.marks do
		self:_attach(player)
	end
	for prompt, holds in self.helps do
		local marked = nil
		for player, entry in self.marks do
			if entry.prompt == prompt then
				marked = player
			end
		end
		local to = if marked then bodyOf(marked) else nil
		for helper, help in holds do
			-- maintien lâché : plus surveillé, oublié s'il n'a pas été déclenché à temps
			if help.endedAt then
				if now - help.endedAt > HELP_RELEASE then
					holds[helper] = nil
				end
				continue
			end
			local from = bodyOf(helper)
			local helperStill = from ~= nil
				and Scythe.helpIntact(help.helperFrom, from.CFrame.Position, help.helperFrom, help.helperFrom)
			local markedStill = to ~= nil
				and Scythe.helpIntact(help.markedFrom, help.markedFrom, help.markedFrom, to.CFrame.Position)
			if not markedStill then
				-- le marqué a bougé : l'invite cachée un instant lâche tous les maintiens (Client.LightPrompts)
				table.clear(holds)
				self.blocked[prompt] = now + HELP_BREAK
				self.deps.notify(helper, "relève interrompue : ne bougez pas")
				if marked then
					self.deps.notify(marked, "relève interrompue : ne bouge pas")
				end
				break
			elseif not helperStill then
				-- celui qui relève a bougé : son maintien seul est perdu
				holds[helper] = nil
				self.deps.notify(helper, "relève interrompue : ne bougez pas")
			end
		end
		if next(holds) == nil then
			self.helps[prompt] = nil
		end
	end
	for prompt, untilTime in self.blocked do
		if now >= untilTime then
			self.blocked[prompt] = nil
		end
	end
	-- « Relever » seulement sur un marqué debout (un agonisant marqué se masse), hors relève interrompue
	for player, entry in self.marks do
		local prompt = entry.prompt
		if prompt then
			local available = self:_isAliveMortal(player) and self.blocked[prompt] == nil
			if prompt:GetAttribute(LA.PromptAvailable) ~= available then
				prompt:SetAttribute(LA.PromptAvailable, available)
			end
		end
	end
	for player, untilTime in self.boosts do
		if now >= untilTime or not self:_isAliveMortal(player) then
			self:_endBoost(player)
		else
			self:_applyBoost(player)
		end
	end
end

-- Cette méthode permet de réagir à un changement d'état d'un mortel lorsque la manche le publie : un ranimé reste (ou
-- devient) marqué ; mort ou sauvé, il n'est plus marqué ; un mortel qui quitte l'état vivant perd sa poussée (sa
-- vitesse est rendue : sauvé ou mort pendant la poussée, il la garderait sinon jusqu'à la manche suivante).
function ScytheService:_onStateChanged(change)
	local player = change.player
	if not player then
		return
	end
	if change.from == Match.MortalState.Agony and change.to == Match.MortalState.Alive then
		self:mark(player, true)
	elseif change.to == Match.MortalState.Dead or change.to == Match.MortalState.Saved then
		self:unmark(player)
	end
	if change.to ~= Match.MortalState.Alive and self.boosts[player] then
		self:_endBoost(player)
	end
end

-- Cette méthode permet de tout effacer lorsqu'une manche commence ou se termine : marques, invites, poussées.
function ScytheService:reset()
	for player in table.clone(self.marks) do
		self:unmark(player)
	end
	for player in table.clone(self.boosts) do
		self:_endBoost(player)
	end
	table.clear(self.helps)
	table.clear(self.blocked)
end

-- Cette méthode permet d'oublier un participant lorsqu'il quitte le serveur (ou qu'un bot est retiré) : marque,
-- invite et poussée, sans réécrire ses attributs (Roblox ne garantit pas l'ordre des abonnés de PlayerRemoving).
function ScytheService:_forget(player)
	local entry = self.marks[player]
	if entry then
		self.marks[player] = nil
		self:_detach(entry)
	end
	self.boosts[player] = nil
	for _, holds in self.helps do
		holds[player] = nil
	end
end

-- Cette méthode permet d'exécuter une commande DebugMark lorsqu'elle est posée sur un mortel (Studio) : true le marque
-- comme un 1er coup (mortel vivant de la manche), false le relève.
function ScytheService:_onDebugMark(player, value: any)
	if value == true then
		if not self:_isAliveMortal(player) then
			self.deps.warn(string.format("DebugMark refusé pour %s : pas un mortel vivant", player.Name))
			return
		end
		self:mark(player)
	elseif value == false then
		self:unmark(player)
		self.deps.log(player.Name .. " : relevé (debug)")
	else
		self.deps.warn("DebugMark attend true ou false : " .. tostring(value))
	end
end

return ScytheService
