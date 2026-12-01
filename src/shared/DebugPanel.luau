-- Règles du panneau de debug (#66), Studio seulement : jouer une manche seul, dans le rôle choisi, face à des bots.
-- Partagées par Client.DebugPanel (boutons, texte d'état) et Server.DebugPanelService (validation des demandes, bots à
-- créer) ; pures, testées sous Lune.
-- Commandes : Play(rôle, bots mortels) arrête la manche en cours, recrée les bots et relance une manche de test (c'est
-- aussi le changement de rôle en cours de manche : le rôle d'une manche lancée est figé par Shared.Match) ; Stop arrête
-- la manche et retire les bots ; TimeScale(x) accélère le sablier (attribut DebugTimeScale du joueur).
local GameConfig = require(script.Parent.GameConfig)
local Match = require(script.Parent.Match)

local DebugPanel = {}

-- RemoteEvent créé par le serveur dans ReplicatedStorage, en Studio seulement
DebugPanel.EVENT = "DebugPanelEvent"
-- Touche qui replie ou déplie le panneau (nom d'un Enum.KeyCode)
DebugPanel.TOGGLE_KEY = "P"
-- Vitesses du sablier proposées : x10 joue la manche de 8 min en 48 s, x30 en 16 s
DebugPanel.TIME_SCALES = table.freeze({ 1, 10, 30 })
-- Bots mortels proposés au premier affichage
DebugPanel.DEFAULT_MORTAL_BOTS = 2

DebugPanel.Action = table.freeze({ Play = "Play", Stop = "Stop", TimeScale = "TimeScale" })
local Action = DebugPanel.Action
local Role = Match.Role

export type Command = { action: string, role: string?, mortalBots: number?, scale: number? }

-- Cette méthode permet de donner le nombre de bots mortels possible lorsque le joueur choisit son rôle ; `others` :
-- autres vrais joueurs du serveur (mortels eux aussi, la Mort est le joueur ou le bot Mort). Renvoie (min, max).
function DebugPanel.botRange(role: string, others: number): (number, number)
	local seats = GameConfig.MORTALS_PER_MATCH - math.max(others, 0)
	if role == Role.Mortal then
		-- le joueur est déjà un mortel
		return 0, math.max(seats - 1, 0)
	end
	local min = math.max(GameConfig.TEST_MIN_MORTALS - math.max(others, 0), 0)
	return min, math.max(seats, min)
end

-- Cette méthode permet de ramener un nombre de bots mortels dans la plage permise lorsque le joueur le règle ou que le
-- serveur reçoit une demande (entier).
function DebugPanel.clampBots(role: string, count: number, others: number): number
	local min, max = DebugPanel.botRange(role, others)
	return math.clamp(math.floor(count), min, max)
end

-- Cette méthode permet de lister les rôles des bots à créer lorsque le joueur lance une manche : une Mort bot s'il joue
-- un mortel, puis les bots mortels.
function DebugPanel.plan(role: string, mortalBots: number): { string }
	local roles = {}
	if role == Role.Mortal then
		table.insert(roles, Role.Death)
	end
	for _ = 1, mortalBots do
		table.insert(roles, Role.Mortal)
	end
	return roles
end

-- Cette méthode permet de valider une demande du panneau lorsque le serveur la reçoit (le client n'est jamais cru) ;
-- renvoie la commande, ou nil et la raison.
function DebugPanel.parse(action: any, a: any, b: any): (Command?, string?)
	if action == Action.Play then
		if a ~= Role.Death and a ~= Role.Mortal then
			return nil, "rôle inconnu : " .. tostring(a)
		end
		if type(b) ~= "number" or b ~= b or b < 0 or b > GameConfig.MORTALS_PER_MATCH then
			return nil, "nombre de bots invalide : " .. tostring(b)
		end
		return { action = Action.Play, role = a, mortalBots = math.floor(b) }
	elseif action == Action.Stop then
		return { action = Action.Stop }
	elseif action == Action.TimeScale then
		if not table.find(DebugPanel.TIME_SCALES, a) then
			return nil, "vitesse du sablier non proposée : " .. tostring(a)
		end
		return { action = Action.TimeScale, scale = a }
	end
	return nil, "commande inconnue : " .. tostring(action)
end

-- Cette méthode permet de donner la valeur de l'attribut DebugTimeScale lorsqu'une vitesse est choisie (nil pour x1,
-- le sablier reprend sa vitesse normale).
function DebugPanel.timeScaleAttribute(scale: number): number?
	return if scale == 1 then nil else scale
end

-- Cette méthode permet de rédiger la ligne d'état du panneau lorsque la manche change : phase, rôle du joueur, temps
-- restant et vitesse du sablier.
function DebugPanel.status(phase: string?, role: string?, timeLeft: number?, scale: number?): string
	local roleText = if role == Role.Death then "la Mort" elseif role == Role.Mortal then "mortel" else "sans rôle"
	local speed = if scale and scale ~= 1 then string.format(" (x%g)", scale) else ""
	if phase == Match.Phase.Running then
		local left = math.max(timeLeft or 0, 0)
		return string.format("En manche, %s : %d:%02d%s", roleText, left // 60, left % 60, speed)
	elseif phase == Match.Phase.Ended then
		return "Manche terminée : bilan affiché"
	end
	return "En attente" .. speed
end

return DebugPanel
