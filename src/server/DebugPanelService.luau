-- Panneau de debug, côté serveur (#66), Studio seulement : reçoit les demandes de Client.DebugPanel par un
-- RemoteEvent (Shared.DebugPanel.EVENT, créé seulement en Studio, et chaque demande revérifie RunService:IsStudio) et
-- les traduit avec les commandes de debug existantes de Server.MatchService : DebugRole et DebugTimeScale posés sur le
-- joueur, ajout et retrait des faux joueurs, manche de test. Les règles (validation, bots à créer) sont dans
-- Shared.DebugPanel.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DebugPanel = require(Shared.DebugPanel)
local MatchAttributes = require(Shared.MatchAttributes)

local A = MatchAttributes
local Action = DebugPanel.Action

local DebugPanelService = {}

-- Cette méthode permet de lancer une manche de test dans le rôle choisi lorsque le joueur clique « Jouer » : manche en
-- cours arrêtée, bots recréés (une Mort bot si le joueur est mortel, puis les mortels), rôle imposé, manche lancée.
-- Renvoie (true, message) ou (false, raison).
function DebugPanelService.play(matchService, player, role: string, mortalBots: number): (boolean, string)
	local others = #Players:GetPlayers() - 1
	local count = DebugPanel.clampBots(role, mortalBots, others)
	matchService:stopMatch()
	-- Même effet que DebugClearBots puis DebugAddBot, sans la limite d'une commande par attribut et par frame
	matchService:_clearBots()
	player:SetAttribute(A.DebugRole, role)
	for _, botRole in DebugPanel.plan(role, count) do
		matchService:_addBot(botRole)
	end
	local ok, err = matchService:startMatch({ test = true })
	if not ok then
		return false, "manche refusée : " .. tostring(err)
	end
	return true, string.format("manche lancée : %s, %d bot(s) mortel(s)", role, count)
end

-- Cette méthode permet de brancher le panneau de debug lorsque le serveur démarre (rien hors Studio).
function DebugPanelService.start(matchService)
	if not RunService:IsStudio() then
		return
	end
	local event = Instance.new("RemoteEvent")
	event.Name = DebugPanel.EVENT
	event.Parent = ReplicatedStorage

	event.OnServerEvent:Connect(function(player, action, a, b)
		-- Garde redondante : l'événement n'existe qu'en Studio, mais le serveur ne croit jamais le client
		if not RunService:IsStudio() then
			return
		end
		local command, err = DebugPanel.parse(action, a, b)
		local ok, message = false, err or ""
		if command and command.action == Action.Play then
			ok, message =
				DebugPanelService.play(matchService, player, command.role :: string, command.mortalBots :: number)
		elseif command and command.action == Action.Stop then
			matchService:stopMatch()
			matchService:_clearBots()
			ok, message = true, "manche arrêtée, bots retirés"
		elseif command and command.action == Action.TimeScale then
			player:SetAttribute(A.DebugTimeScale, DebugPanel.timeScaleAttribute(command.scale :: number))
			ok, message = true, string.format("sablier x%g", command.scale :: number)
		end
		if ok then
			print("[Panneau] " .. player.Name .. " : " .. message)
		else
			warn("[Panneau] " .. player.Name .. " : " .. message)
		end
		event:FireClient(player, ok, message)
	end)
end

return DebugPanelService
