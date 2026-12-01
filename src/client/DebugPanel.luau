-- Panneau de debug en jeu (#66), Studio seulement : jouer une manche seul, dans le rôle choisi, face à des bots, sans
-- commande Luau. À gauche de l'écran, sous la liste des mortels du HUD. Déplié en attente et au résultat ; replié en
-- manche (une ligne d'état) car la première personne verrouille la souris : la touche P (Shared.DebugPanel.TOGGLE_KEY)
-- le déplie et libère la souris (bouton Modal), un clic sur son titre aussi.
-- Boutons : bots mortels (- / +), « Jouer mortel », « Jouer la Mort » (relance la manche dans ce rôle : c'est aussi le
-- changement de rôle en cours de manche), vitesse du sablier (x1, x10, x30), « Arrêter ». Les demandes partent à
-- Server.DebugPanelService, qui les revérifie (Shared.DebugPanel).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DebugPanel = require(Shared:WaitForChild("DebugPanel"))
local Match = require(Shared:WaitForChild("Match"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))

local A = MatchAttributes
local Action = DebugPanel.Action
local Role = Match.Role

local WIDTH = 240
local BACKGROUND = Color3.fromRGB(14, 14, 20)
local BUTTON = Color3.fromRGB(48, 48, 62)
local ACTIVE = Color3.fromRGB(120, 60, 60)
local TEXT = Color3.fromRGB(230, 225, 225)
-- Délai entre deux rafraîchissements de l'état affiché (s)
local REFRESH = 0.2

local DebugPanelClient = {}

-- Cette méthode permet de créer un texte ou un bouton du panneau lorsque le panneau est construit.
local function makeText(className: string, parent: Instance, text: string, width: number, order: number): TextLabel
	local label = Instance.new(className) :: TextLabel
	label.Size = UDim2.fromOffset(width, 24)
	label.BackgroundColor3 = BUTTON
	label.BackgroundTransparency = if className == "TextButton" then 0 else 1
	label.TextColor3 = TEXT
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 14
	label.Text = text
	label.LayoutOrder = order
	if className == "TextButton" then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 4)
		corner.Parent = label
	end
	label.Parent = parent
	return label
end

-- Cette méthode permet de créer une rangée horizontale du panneau lorsque plusieurs boutons vont côte à côte.
local function makeRow(parent: Instance, order: number): Frame
	local row = Instance.new("Frame")
	row.Size = UDim2.fromOffset(WIDTH - 12, 24)
	row.BackgroundTransparency = 1
	row.LayoutOrder = order
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Parent = row
	row.Parent = parent
	return row
end

-- Cette méthode permet de démarrer le panneau de debug lorsque le client se lance (rien hors Studio).
function DebugPanelClient.start()
	if not RunService:IsStudio() then
		return
	end
	-- Sans délai : le serveur crée l'événement après la maison et tous les services (lancé dans sa propre tâche)
	local event = ReplicatedStorage:WaitForChild(DebugPanel.EVENT)
	if not event:IsA("RemoteEvent") then
		return
	end
	local player = Players.LocalPlayer
	local mortalBots = DebugPanel.DEFAULT_MORTAL_BOTS
	local expanded = true
	local awaitingPlay = false -- « Jouer » cliqué, réponse du serveur attendue
	local lastPhase: string? = nil

	local gui = Instance.new("ScreenGui")
	gui.Name = "DebugPanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.AnchorPoint = Vector2.new(0, 0.5)
	frame.Position = UDim2.new(0, 12, 0.5, 0)
	frame.Size = UDim2.fromOffset(WIDTH, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = BACKGROUND
	frame.BackgroundTransparency = 0.2
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame
	local padding = Instance.new("UIPadding")
	padding.PaddingTop, padding.PaddingBottom = UDim.new(0, 6), UDim.new(0, 6)
	padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 6), UDim.new(0, 6)
	padding.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame
	frame.Parent = gui

	local inner = WIDTH - 12
	-- Titre : un clic replie ou déplie ; Modal libère la souris en première personne tant que le panneau est déplié
	local title = makeText("TextButton", frame, "", inner, 1) :: any
	title.Name = "Title"
	title.BackgroundColor3 = BACKGROUND
	local status = makeText("TextLabel", frame, "", inner, 2)
	status.Name = "Status"
	status.TextXAlignment = Enum.TextXAlignment.Left

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.Size = UDim2.fromOffset(inner, 0)
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.BackgroundTransparency = 1
	body.LayoutOrder = 3
	local bodyLayout = Instance.new("UIListLayout")
	bodyLayout.Padding = UDim.new(0, 4)
	bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bodyLayout.Parent = body
	body.Parent = frame

	local botsRow = makeRow(body, 1)
	local botsLabel = makeText("TextLabel", botsRow, "", 140, 1)
	botsLabel.TextXAlignment = Enum.TextXAlignment.Left
	local minus = makeText("TextButton", botsRow, "-", 40, 2) :: any
	local plus = makeText("TextButton", botsRow, "+", 40, 3) :: any

	local roleRow = makeRow(body, 2)
	local playMortal = makeText("TextButton", roleRow, "Jouer mortel", (inner - 4) / 2, 1) :: any
	playMortal.Name = "PlayMortal"
	local playDeath = makeText("TextButton", roleRow, "Jouer la Mort", (inner - 4) / 2, 2) :: any
	playDeath.Name = "PlayDeath"

	local scaleRow = makeRow(body, 3)
	makeText("TextLabel", scaleRow, "Sablier", 60, 0).TextXAlignment = Enum.TextXAlignment.Left
	local scaleButtons = {}
	for k, scale in DebugPanel.TIME_SCALES do
		local button = makeText("TextButton", scaleRow, string.format("x%g", scale), 50, k) :: any
		button.Name = "Scale" .. scale
		scaleButtons[scale] = button
		button.Activated:Connect(function()
			event:FireServer(Action.TimeScale, scale)
		end)
	end

	local stop = makeText("TextButton", body, "Arrêter (bots retirés)", inner, 4) :: any
	stop.Name = "Stop"
	local message = makeText("TextLabel", body, "", inner, 5)
	message.Name = "Message"
	message.TextSize = 12
	message.TextWrapped = true
	message.Size = UDim2.fromOffset(inner, 30)
	message.TextXAlignment = Enum.TextXAlignment.Left

	gui.Parent = player:WaitForChild("PlayerGui")

	-- Cette méthode permet de montrer ou cacher le corps du panneau lorsque le joueur le replie ou que la manche change.
	local function setExpanded(value: boolean)
		expanded = value
		body.Visible = value
		title.Modal = value
		title.Text = string.format("Debug Studio  [%s] %s", DebugPanel.TOGGLE_KEY, if value then "▲" else "▼")
	end

	-- Cette méthode permet de rafraîchir l'état affiché (manche, rôle, sablier, boutons actifs) lorsque le temps passe.
	local function refresh()
		local phase = ReplicatedStorage:GetAttribute(A.Phase)
		local role = player:GetAttribute(A.Role)
		local scale = player:GetAttribute(A.DebugTimeScale)
		local scaleValue = if type(scale) == "number" then scale else 1
		status.Text = DebugPanel.status(phase, role, ReplicatedStorage:GetAttribute(A.TimeLeft), scaleValue)
		local others = #Players:GetPlayers() - 1
		local forced = player:GetAttribute(A.DebugRole)
		local botRole = if forced == Role.Death then Role.Death else Role.Mortal
		local shown = DebugPanel.clampBots(botRole, mortalBots, others)
		botsLabel.Text = string.format("Bots mortels : %d", shown)
		local running = phase == Match.Phase.Running
		playMortal.BackgroundColor3 = if running and role == Role.Mortal then ACTIVE else BUTTON
		playDeath.BackgroundColor3 = if running and role == Role.Death then ACTIVE else BUTTON
		for value, button in scaleButtons do
			button.BackgroundColor3 = if value == scaleValue then ACTIVE else BUTTON
		end
		-- Replié en manche (souris verrouillée), déplié en attente et au résultat
		if phase ~= lastPhase then
			lastPhase = phase
			setExpanded(not running)
		end
	end

	-- Cette méthode permet de demander une manche dans un rôle lorsque le joueur clique « Jouer ».
	local function play(role: string)
		local others = #Players:GetPlayers() - 1
		mortalBots = DebugPanel.clampBots(role, mortalBots, others)
		message.Text = "…"
		awaitingPlay = true
		event:FireServer(Action.Play, role, mortalBots)
	end

	title.Activated:Connect(function()
		setExpanded(not expanded)
	end)
	-- Cette méthode permet de changer le nombre de bots mortels lorsque le joueur clique - ou + : valeur gardée égale à
	-- celle affichée (plage du rôle imposé, Shared.DebugPanel.botRange).
	local function stepBots(delta: number)
		local forced = player:GetAttribute(A.DebugRole)
		local role = if forced == Role.Death then Role.Death else Role.Mortal
		mortalBots = DebugPanel.clampBots(role, mortalBots + delta, #Players:GetPlayers() - 1)
		refresh()
	end
	minus.Activated:Connect(function()
		stepBots(-1)
	end)
	plus.Activated:Connect(function()
		stepBots(1)
	end)
	playMortal.Activated:Connect(function()
		play(Role.Mortal)
	end)
	playDeath.Activated:Connect(function()
		play(Role.Death)
	end)
	stop.Activated:Connect(function()
		event:FireServer(Action.Stop)
	end)
	event.OnClientEvent:Connect(function(ok: boolean, text: string)
		message.Text = text
		message.TextColor3 = if ok then TEXT else Color3.fromRGB(240, 120, 110)
		-- Manche relancée depuis une manche (changement de rôle) : la phase repasse à Running dans la même frame, sans
		-- changement vu par refresh ; on replie ici pour rendre la souris à la première personne
		if awaitingPlay and ok then
			setExpanded(false)
		end
		awaitingPlay = false
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode.Name == DebugPanel.TOGGLE_KEY then
			setExpanded(not expanded)
		end
	end)

	setExpanded(true)
	local clock = 0
	RunService.Heartbeat:Connect(function(dt)
		clock += dt
		if clock >= REFRESH then
			clock = 0
			refresh()
		end
	end)
	refresh()
end

return DebugPanelClient
