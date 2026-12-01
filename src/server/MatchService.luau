-- Service de manche (serveur) : tire les rôles, fait tourner le sablier, applique les règles de `Match` et réplique
-- l'état aux clients par attributs (`MatchAttributes`). Cycle : Waiting -> Running -> Ended -> Waiting.
--
-- API pour les étapes suivantes (pièges #5, agonie #6, fuite #7), via `MatchService.get()` :
--   :accident(player)               mortel vivant -> agonie, ou mort sans agonie s'il a déjà été ranimé (#6)
--   :down(player)                   mortel vivant -> agonie
--   :revive(player)                 agonie -> vivant
--   :kill(player, reaped?, cause?)  -> mort ; reaped = fauché par la Mort (depuis l'agonie seulement)
--   :save(player)                   vivant -> sauvé
-- Chaque appel renvoie (true) ou (false, raison). Événements : PhaseChanged(phase), MatchStarted(info),
-- MortalStateChanged(change), MatchEnded(result), MatchCancelled() (manche annulée, sans résultat).
-- Un nettoyage de fin de manche (pièges, sons) écoute MatchEnded et MatchCancelled, ou PhaseChanged(Waiting).
-- Lecture : getPhase, getRole, getMortalState, getTimeLeft.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local HudFormat = require(Shared.HudFormat)
local Match = require(Shared.Match)
local MatchAttributes = require(Shared.MatchAttributes)
local Signal = require(Shared.Signal)
local DebugBots = require(script.Parent.DebugBots)
local Roster = require(script.Parent.Roster)

local Phase = Match.Phase
local A = MatchAttributes

local MatchService = {}
MatchService.__index = MatchService

-- Dépendances injectables (faux objets dans les tests Lune)
export type Deps = {
	players: any, -- service Players : GetPlayers, PlayerAdded, PlayerRemoving
	replicated: any, -- Instance qui porte les attributs de la manche (ReplicatedStorage)
	heartbeat: any, -- signal appelé à chaque frame avec dt (RunService.Heartbeat)
	isStudio: boolean, -- active le mode test et les attributs de debug
	createMannequin: ((string, string) -> any)?, -- fabrique le mannequin d'un faux joueur (DebugBots.createMannequin par défaut)
	pick: (number) -> number, -- tirage d'un index de 1 à n
	encode: (any) -> string, -- encodage JSON du résultat
	log: (string) -> (),
	warn: (string) -> (),
}

-- États acceptés par DebugSetState : nom de l'état visé -> méthode de l'API et argument `reaped`
local DEBUG_STATES = {
	Agony = { method = "down" },
	Accident = { method = "accident" },
	Alive = { method = "revive" },
	Dead = { method = "kill", reaped = false },
	Reaped = { method = "kill", reaped = true },
	Saved = { method = "save" },
}

-- Cette méthode permet de construire les dépendances réelles (services Roblox) lorsque le service est créé en jeu.
local function defaultDeps(): Deps
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local HttpService = game:GetService("HttpService")
	local rng = Random.new()

	-- Cette méthode permet de tirer un index de 1 à n lorsque la Mort est choisie.
	local function pick(n: number): number
		return rng:NextInteger(1, n)
	end
	-- Cette méthode permet d'encoder le résultat en JSON lorsqu'il est publié en attribut.
	local function encode(value: any): string
		return HttpService:JSONEncode(value)
	end
	-- Cette méthode permet d'écrire un message de manche dans la sortie lorsque le cycle avance.
	local function log(message: string)
		print("[Manche] " .. message)
	end
	-- Cette méthode permet de signaler un refus ou une anomalie de manche dans la sortie.
	local function warnManche(message: string)
		warn("[Manche] " .. message)
	end

	return {
		players = Players,
		replicated = ReplicatedStorage,
		heartbeat = RunService.Heartbeat,
		isStudio = RunService:IsStudio(),
		pick = pick,
		encode = encode,
		log = log,
		warn = warnManche,
	}
end

-- Cette méthode permet de créer un service de manche à l'arrêt lorsqu'on veut l'instance du jeu (`get`) ou un
-- service isolé en test (`deps` simulées).
function MatchService.new(deps: Deps?)
	local resolved = deps or defaultDeps()
	local bots = DebugBots.new(resolved.createMannequin or DebugBots.createMannequin) -- faux joueurs de debug (#12)
	return setmetatable({
		deps = resolved,
		bots = bots,
		everyone = Roster.new(resolved.players, bots), -- joueurs + bots, API de Players (#52)
		started = false,
		phase = Phase.Waiting,
		phaseClock = 0, -- secondes passées dans la phase (attente avant démarrage auto, affichage du résultat)
		match = nil,
		participants = {}, -- UserId -> Player de la manche en cours
		names = {}, -- UserId -> nom, gardé pour le résultat si le joueur part
		timeScale = 1,
		timeScaleOwner = nil :: number?, -- UserId dont le DebugTimeScale est appliqué
		leaving = nil, -- Player en cours de départ (encore listé par GetPlayers pendant PlayerRemoving)
		shownTime = nil :: number?,
		PhaseChanged = Signal.new(),
		MatchStarted = Signal.new(),
		MortalStateChanged = Signal.new(),
		MatchEnded = Signal.new(),
		MatchCancelled = Signal.new(),
	}, MatchService)
end

local instance = nil

-- Cette méthode permet de récupérer le service de manche du serveur lorsqu'un autre module (pièges, agonie, fuite)
-- doit agir sur la manche ; il est créé au premier appel avec les services Roblox.
function MatchService.get()
	if not instance then
		instance = MatchService.new()
	end
	return instance
end

-- Cette méthode permet de brancher le service sur les joueurs et sur la boucle de frames lorsque le serveur démarre
-- (une seule fois).
function MatchService:start()
	if self.started then
		return
	end
	self.started = true
	self:_setPhase(Phase.Waiting)
	local players = self.deps.players
	for _, player in players:GetPlayers() do
		self:_watchPlayer(player)
	end
	players.PlayerAdded:Connect(function(player)
		self:_watchPlayer(player)
	end)
	players.PlayerRemoving:Connect(function(player)
		self:_onPlayerRemoving(player)
	end)
	self.deps.heartbeat:Connect(function(dt)
		self:_step(dt)
	end)
end

-- Lecture ------------------------------------------------------------------------------------------------------

-- Cette méthode permet de lire la phase courante (Match.Phase) lorsqu'un système dépend du cycle de manche.
function MatchService:getPhase(): string
	return self.phase
end

-- Cette méthode permet de lire le rôle d'un joueur dans la manche en cours ou terminée lorsqu'un système doit
-- distinguer la Mort des mortels (nil hors manche).
function MatchService:getRole(player): string?
	return self.match and self.match:roleOf(player.UserId)
end

-- Cette méthode permet de lire l'état d'un mortel (Match.MortalState) lorsqu'un système en dépend (nil sinon).
function MatchService:getMortalState(player): string?
	return self.match and self.match:stateOf(player.UserId)
end

-- Cette méthode permet de lire le temps restant au sablier en secondes lorsqu'une manche est en cours (nil sinon).
function MatchService:getTimeLeft(): number?
	return if self.phase == Phase.Running then self.match.timeLeft else nil
end

-- API d'état des mortels ---------------------------------------------------------------------------------------

-- Cette méthode permet d'appliquer une règle de `Match` à un joueur lorsqu'une API publique est appelée, puis de
-- répliquer le changement ; renvoie (true) ou (false, raison).
function MatchService:_mutate(player, method: string, ...): (boolean, string?)
	if self.phase ~= Phase.Running then
		return false, "aucune manche en cours"
	end
	local change, err = self.match[method](self.match, player.UserId, ...)
	if not change then
		return false, err
	end
	self:_applyChanges({ change })
	return true
end

-- Cette méthode permet de faire tomber un mortel vivant en agonie lorsqu'un piège le touche.
function MatchService:down(player): (boolean, string?)
	return self:_mutate(player, "down")
end

-- Cette méthode permet d'appliquer un accident à un mortel vivant lorsqu'un piège le touche ou qu'il meurt par Roblox
-- (#48) : agonie, ou mort sans agonie (âme échappée) s'il a déjà été ranimé.
function MatchService:accident(player): (boolean, string?)
	return self:_mutate(player, "accident")
end

-- Cette méthode permet de ranimer un mortel en agonie lorsque le massage ou le défibrillateur réussit.
function MatchService:revive(player): (boolean, string?)
	return self:_mutate(player, "revive")
end

-- Cette méthode permet de déclarer un mortel mort lorsque la Mort le fauche (`reaped`, depuis l'agonie) ou qu'il
-- meurt sans être fauché (âme échappée) ; `cause` : Match.DeathCause, pour le bilan.
function MatchService:kill(player, reaped: boolean?, cause: string?): (boolean, string?)
	return self:_mutate(player, "kill", reaped, cause)
end

-- Cette méthode permet de déclarer un mortel vivant sauvé lorsqu'il atteint la sortie, objectif rempli.
function MatchService:save(player): (boolean, string?)
	return self:_mutate(player, "save")
end

-- Cycle de manche ----------------------------------------------------------------------------------------------

-- Cette méthode permet de démarrer une manche avec les joueurs présents lorsque le serveur est complet ou que le
-- mode test le demande (`options.test`, Studio : 1 Mort et 1 à 4 mortels) ; renvoie (true) ou (false, raison).
function MatchService:startMatch(options: { test: boolean? }?): (boolean, string?)
	if self.phase == Phase.Running then
		return false, "une manche est déjà en cours"
	end
	local test = options ~= nil and options.test == true
	if test and not self.deps.isStudio then
		return false, "le mode test est réservé à Studio"
	end
	local players = self:_presentPlayers()
	local mortalCount = #players - 1
	local canStart = if test then GameConfig.canStartTestMatch else GameConfig.canStartMatch
	if not canStart(mortalCount, #players > 0) then
		return false,
			string.format(
				"%d joueur(s) : il faut 1 Mort et %s mortels",
				#players,
				if test
					then string.format("%d à %d", GameConfig.TEST_MIN_MORTALS, GameConfig.MORTALS_PER_MATCH)
					else tostring(GameConfig.MORTALS_PER_MATCH)
			)
	end

	local ids, byId, forced = {}, {}, {}
	for _, player in players do
		table.insert(ids, player.UserId)
		byId[player.UserId] = player
		local forcedRole = if self.deps.isStudio then player:GetAttribute(A.DebugRole) else nil
		if forcedRole == Match.Role.Death or forcedRole == Match.Role.Mortal then
			forced[player.UserId] = forcedRole
		elseif forcedRole ~= nil then
			self.deps.warn(string.format("DebugRole ignoré pour %s : %s", player.Name, tostring(forcedRole)))
		end
	end
	local deathId, mortalIds = Match.assignRoles(ids, forced, self.deps.pick)
	if not deathId then
		return false, "aucun joueur ne peut être la Mort (tous forcés Mortal)"
	end

	-- Depuis l'écran de résultat : on repasse par l'attente pour que le cycle (et ses nettoyages) reste complet
	if self.phase == Phase.Ended then
		self:_returnToWaiting()
		if self.phase ~= Phase.Waiting then
			return false, "une manche a été relancée pendant le retour à l'attente"
		end
	end
	self:_clearParticipants()
	local match = Match.new(deathId, mortalIds, GameConfig.MATCH_DURATION)
	self.match = match
	self.participants = byId
	self.names = {}
	-- Noms du bilan : deux homonymes (même DisplayName) se distinguent par leur @Name (#103), dans l'ordre des UserId
	local sortedIds = {}
	for id in byId do
		table.insert(sortedIds, id)
	end
	table.sort(sortedIds)
	local entries = {}
	for i, id in sortedIds do
		local player = byId[id]
		-- Un faux joueur (mannequin) n'a pas de DisplayName : repli sur son Name
		-- (les faux joueurs des tests sont de simples tables, sans IsA : même repli)
		local real = typeof(player) == "Instance" and player:IsA("Player")
		entries[i] = {
			label = HudFormat.displayName(if real then (player :: Player).DisplayName else nil, player.Name),
			account = player.Name,
		}
	end
	for i, label in HudFormat.disambiguate(entries) do
		self.names[sortedIds[i]] = label
	end
	for id, player in byId do
		local role = self.match:roleOf(id)
		player:SetAttribute(A.Role, role)
		player:SetAttribute(A.MortalState, self.match:stateOf(id))
	end
	local replicated = self.deps.replicated
	replicated:SetAttribute(A.Result, nil)
	replicated:SetAttribute(A.EndReason, nil)
	replicated:SetAttribute(A.Duration, GameConfig.MATCH_DURATION)
	self.shownTime = nil
	self:_publishTime()
	self:_setPhase(Phase.Running)
	-- Un abonné de PhaseChanged a pu annuler ou relancer la manche : pas d'événement pour une manche disparue
	if self.match ~= match then
		return false, "la manche a été interrompue pendant son démarrage"
	end
	self.deps.log(
		string.format(
			"manche lancée%s : Mort = %s, %d mortel(s), sablier %d s",
			if test then " (test)" else "",
			self.names[deathId],
			#mortalIds,
			GameConfig.MATCH_DURATION
		)
	)
	self.MatchStarted:Fire({ deathId = deathId, mortalIds = table.clone(mortalIds), test = test })
	return true
end

-- Cette méthode permet d'annuler la manche (MatchCancelled, sans résultat) ou d'écourter le résultat lorsque le mode
-- test le demande ou que la Mort part ; retour à l'attente, false si rien n'est en cours.
function MatchService:stopMatch(): boolean
	if self.phase == Phase.Waiting then
		return false
	end
	local cancelled = self.phase == Phase.Running
	self:_returnToWaiting()
	if cancelled then
		self.deps.log("manche annulée")
		self.MatchCancelled:Fire()
	end
	return true
end

-- Cette méthode permet d'avancer le cycle d'une frame lorsque le Heartbeat tombe : sablier (accéléré par le mode
-- test) en manche, minuterie du résultat, puis démarrage automatique quand le serveur est complet.
function MatchService:_step(dt: number)
	if self.phase == Phase.Running then
		local changes = self.match:advance(dt * self.timeScale)
		self:_publishTime()
		self:_applyChanges(changes)
	elseif self.phase == Phase.Ended then
		self.phaseClock += dt
		if self.phaseClock >= GameConfig.RESULT_DURATION then
			self:_returnToWaiting()
		end
	else
		-- Démarrage automatique : vrais joueurs seulement, les bots ne lancent pas une manche seuls
		local count = #self:_presentPlayers(false)
		if GameConfig.canStartMatch(count - 1, count > 0) then
			self.phaseClock += dt
			if self.phaseClock >= GameConfig.INTERMISSION_DURATION then
				local ok, err = self:startMatch()
				if not ok then
					self.phaseClock = 0
					self.deps.warn("démarrage automatique impossible : " .. tostring(err))
				end
			end
		else
			self.phaseClock = 0
		end
	end
end

-- Cette méthode permet de répliquer des changements d'état de mortels et de prévenir les abonnés lorsque les règles
-- en produisent ; elle clôt la manche si la dernière transition l'a terminée.
function MatchService:_applyChanges(changes: { Match.Change })
	-- Un abonné peut annuler ou relancer la manche pendant la boucle : on s'arrête dès qu'elle n'est plus la même
	local match = self.match
	for _, change in changes do
		if self.match ~= match then
			return
		end
		local player = self.participants[change.userId]
		if player then
			player:SetAttribute(A.MortalState, change.to)
			player:SetAttribute(A.SoulFate, change.soul)
		end
		self.MortalStateChanged:Fire({
			player = player,
			userId = change.userId,
			from = change.from,
			to = change.to,
			soul = change.soul,
			cause = change.cause,
		})
	end
	if self.match == match and self.phase == Phase.Running and match.phase == Phase.Ended then
		self:_endMatch()
	end
end

-- Cette méthode permet de publier le résultat puis de passer en phase Ended lorsque la manche vient de se terminer ;
-- le résultat est écrit avant la phase pour qu'un client qui voit Ended le lise aussitôt.
function MatchService:_endMatch()
	local match = self.match
	local raw = match:result()
	local result = {
		reason = raw.reason,
		death = { userId = raw.deathId, name = self.names[raw.deathId] },
		mortals = {},
		saved = raw.saved,
		reaped = raw.reaped,
		escaped = raw.escaped,
	}
	for _, mortal in raw.mortals do
		table.insert(result.mortals, {
			userId = mortal.userId,
			name = self.names[mortal.userId],
			state = mortal.state,
			soul = mortal.soul,
			cause = mortal.cause,
		})
	end
	local replicated = self.deps.replicated
	self:_publishTime()
	replicated:SetAttribute(A.EndReason, result.reason)
	replicated:SetAttribute(A.Result, self.deps.encode(result))
	self:_setPhase(Phase.Ended)
	-- Un abonné de PhaseChanged a pu relancer ou annuler : MatchEnded ne doit pas tomber sur la manche suivante
	if self.match ~= match then
		return
	end
	self.deps.log(
		string.format(
			"manche terminée (%s) : %d sauvé(s), %d âme(s) fauchée(s), %d âme(s) échappée(s)",
			result.reason,
			result.saved,
			result.reaped,
			result.escaped
		)
	)
	self.MatchEnded:Fire(result)
end

-- Cette méthode permet de revenir à l'attente lorsque l'affichage du résultat est écoulé ou que la manche est
-- annulée : attributs de joueurs et de sablier effacés, dernier résultat gardé jusqu'à la manche suivante.
function MatchService:_returnToWaiting()
	self:_clearParticipants()
	self.match = nil
	local replicated = self.deps.replicated
	replicated:SetAttribute(A.TimeLeft, nil)
	replicated:SetAttribute(A.Duration, nil)
	replicated:SetAttribute(A.EndReason, nil)
	self.shownTime = nil
	self:_setPhase(Phase.Waiting)
end

-- Cette méthode permet d'effacer les attributs de manche des joueurs lorsque la manche se termine ou recommence.
function MatchService:_clearParticipants()
	for _, player in self.participants do
		player:SetAttribute(A.Role, nil)
		player:SetAttribute(A.MortalState, nil)
		player:SetAttribute(A.SoulFate, nil)
	end
	self.participants = {}
end

-- Cette méthode permet de lister les joueurs présents lorsqu'une manche peut démarrer, sans le joueur en train de
-- partir (Players:GetPlayers le liste encore pendant PlayerRemoving).
function MatchService:_presentPlayers(withBots: boolean?): { any }
	local present = {}
	for _, player in self.deps.players:GetPlayers() do
		if player ~= self.leaving then
			table.insert(present, player)
		end
	end
	if withBots ~= false then
		for _, bot in self.bots:list() do
			if bot ~= self.leaving then
				table.insert(present, bot)
			end
		end
	end
	return present
end

-- Cette méthode permet de fournir les participants (vrais joueurs et bots, API de Players) lorsqu'un service de jeu
-- doit viser les bots comme des joueurs (Server.Roster).
function MatchService:roster()
	return self.everyone
end

-- Cette méthode permet de lister les faux joueurs lorsqu'un module de manche doit les ramener à l'attente.
function MatchService:listBots(): { any }
	return self.bots:list()
end

-- Cette méthode permet de retrouver un faux joueur par son UserId lorsqu'un module de manche doit le placer.
function MatchService:getBot(userId: number): any?
	return self.bots:find(userId)
end

-- Cette méthode permet d'ajouter un faux participant lorsque DebugAddBot est posé en Studio ; il est écouté comme un
-- joueur (ses attributs Debug* sont lus sur son mannequin).
function MatchService:_addBot(role: any)
	if role ~= Match.Role.Death and role ~= Match.Role.Mortal then
		self.deps.warn('DebugAddBot attend "Death" ou "Mortal" : ' .. tostring(role))
		return
	end
	local bot = self.bots:add(role)
	self:_watchPlayer(bot)
	self.deps.log(string.format("faux joueur ajouté : %s", bot.Name))
end

-- Cette méthode permet de retirer tous les faux joueurs lorsque DebugClearBots est posé : chacun part comme un joueur
-- (la Mort annule la manche, un mortel meurt, âme échappée).
function MatchService:_clearBots()
	for _, bot in self.bots:list() do
		self:_onPlayerRemoving(bot)
		self.bots:remove(bot)
	end
end

-- Cette méthode permet de changer de phase, de la répliquer et de prévenir les abonnés lorsque le cycle avance.
function MatchService:_setPhase(phase: string)
	self.phase = phase
	self.phaseClock = 0
	self.deps.replicated:SetAttribute(A.Phase, phase)
	self.PhaseChanged:Fire(phase)
end

-- Cette méthode permet de répliquer le temps restant en secondes entières lorsque l'affichage change (une écriture
-- par seconde au plus, pas une par frame).
function MatchService:_publishTime()
	local shown = math.ceil(self.match.timeLeft)
	if shown ~= self.shownTime then
		self.shownTime = shown
		self.deps.replicated:SetAttribute(A.TimeLeft, shown)
	end
end

-- Joueurs et debug ---------------------------------------------------------------------------------------------

-- Cette méthode permet de traiter le départ d'un joueur lorsqu'une manche est en cours : la Mort partie annule la
-- manche, un mortel parti meurt sans être fauché (âme échappée, cause Left).
function MatchService:_onPlayerRemoving(player)
	local id = player.UserId
	-- Le sablier accéléré par ce joueur reprend sa vitesse normale (personne d'autre ne pourrait le retirer)
	if id == self.timeScaleOwner then
		self:_setTimeScale(1, nil, "joueur parti")
	end
	if self.phase ~= Phase.Running then
		return
	end
	self.leaving = player
	local match = self.match
	if id == match.deathId then
		self.deps.warn("la Mort a quitté la partie")
		self:stopMatch()
	else
		local state = match:stateOf(id)
		if state and not Match.isResolved(state) then
			-- Le joueur reste dans `participants` le temps de l'événement : les abonnés reçoivent son Player
			local change = match:kill(id, false, Match.DeathCause.Left)
			if change then
				self:_applyChanges({ change })
			end
		end
		if self.match == match then
			self.participants[id] = nil
		end
	end
	self.leaving = nil
end

-- Cette méthode permet de changer la vitesse du sablier lorsque le mode test l'accélère ou la rétablit ; `owner`
-- est le UserId dont l'attribut DebugTimeScale est appliqué (nil pour la vitesse normale).
function MatchService:_setTimeScale(scale: number, owner: number?, reason: string?)
	if scale == self.timeScale and owner == self.timeScaleOwner then
		return
	end
	self.timeScale = scale
	self.timeScaleOwner = owner
	self.deps.log(string.format("sablier x%g%s", scale, if reason then " (" .. reason .. ")" else ""))
end

-- Cette méthode permet d'écouter les attributs de debug d'un joueur lorsqu'il rejoint le serveur, en Studio seulement.
function MatchService:_watchPlayer(player)
	if not self.deps.isStudio then
		return
	end
	player.AttributeChanged:Connect(function(name)
		self:_onDebugAttribute(player, name)
	end)
end

-- Cette méthode permet d'exécuter une commande de debug lorsqu'un attribut Debug* change sur un joueur ; les
-- commandes ponctuelles sont remises à nil une fois lues, DebugRole et DebugTimeScale restent en place.
function MatchService:_onDebugAttribute(player, name: string)
	local value = player:GetAttribute(name)
	if value == nil then
		-- DebugTimeScale retiré par le joueur qui l'avait imposé : le sablier reprend sa vitesse normale
		if name == A.DebugTimeScale and player.UserId == self.timeScaleOwner then
			self:_setTimeScale(1, nil)
		end
		return
	end
	if name == A.DebugStart then
		player:SetAttribute(name, nil)
		local ok, err = self:startMatch({ test = true })
		if not ok then
			self.deps.warn("DebugStartMatch refusé : " .. tostring(err))
		end
	elseif name == A.DebugStop then
		player:SetAttribute(name, nil)
		self:stopMatch()
	elseif name == A.DebugAddBot then
		player:SetAttribute(name, nil)
		self:_addBot(value)
	elseif name == A.DebugClearBots then
		player:SetAttribute(name, nil)
		self:_clearBots()
	elseif name == A.DebugState then
		player:SetAttribute(name, nil)
		local target = DEBUG_STATES[value]
		if not target then
			self.deps.warn("DebugSetState inconnu : " .. tostring(value))
			return
		end
		local ok, err = self[target.method](self, player, target.reaped)
		if not ok then
			self.deps.warn(string.format("DebugSetState %s refusé pour %s : %s", value, player.Name, tostring(err)))
		end
	elseif name == A.DebugTimeScale then
		-- `value == value` écarte NaN ; math.huge est refusé aussi (sablier vidé en une frame sans le dire)
		if type(value) == "number" and value == value and value > 0 and value < math.huge then
			self:_setTimeScale(value, player.UserId)
		else
			self.deps.warn("DebugTimeScale attend un nombre positif fini")
		end
	elseif name == A.DebugTimeLeft then
		player:SetAttribute(name, nil)
		if type(value) ~= "number" or value ~= value then
			self.deps.warn("DebugTimeLeft attend un nombre")
		elseif self.phase == Phase.Running then
			self.match:setTimeLeft(value)
			self:_step(0)
		end
	end
end

return MatchService
