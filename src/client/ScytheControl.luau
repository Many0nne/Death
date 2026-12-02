-- Coup de faux de la Mort (#144), client : liée seulement quand le joueur local joue la Mort, révélée et prête à
-- frapper (attributs LightRole, DeathVeil, DeathSwing) : clic gauche, R2 à la manette, bouton « Faux » à l'écran
-- tactile (visible seulement quand le coup est possible ; ContextActionService). L'appui envoie la demande au serveur
-- (RemoteEvent ScytheAttributes.StrikeEvent), qui décide de tout (Server.DeathController : armé, frappe ; touché :
-- Server.ScytheService) ; rien n'est joué ici, sauf l'instant de l'appui (`pressedAt`), d'où le viewmodel démarre
-- l'armé sans attendre le serveur (#150). `keyLabel` donne au HUD le nom de la touche selon la dernière entrée.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local ScytheAttributes = require(Shared:WaitForChild("ScytheAttributes"))

local LA = LightAttributes
local SA = ScytheAttributes

local ACTION = "DeathScytheStrike"
-- Clic gauche et R2 ne servent à rien d'autre pour la Mort (invites : E, F, Q, R, T ; manette X, Y, B, R1 ; voile : V, L1)
local MOUSE = Enum.UserInputType.MouseButton1
local PAD = Enum.KeyCode.ButtonR2
-- Bouton tactile : au-dessus du bouton de saut, à droite de celui du voile
local TOUCH_POSITION = UDim2.new(1, -95, 1, -210)

local ScytheControl = {}

-- Dernier appui envoyé au serveur (os.clock), nil avant le premier
local lastPress: number? = nil

-- Cette méthode permet de donner l'instant (os.clock) du dernier appui envoyé au serveur lorsque le viewmodel démarre
-- l'armé localement (#150) ; nil avant le premier.
function ScytheControl.pressedAt(): number?
	return lastPress
end

-- Cette méthode permet de donner le nom de la touche du coup lorsque le HUD l'affiche : celui de l'entrée utilisée en
-- dernier (manette, tactile ou souris).
function ScytheControl.keyLabel(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Faux"
	elseif string.find(last.Name, "Gamepad", 1, true) then
		return "R2"
	end
	return "Clic"
end

-- Cette méthode permet de savoir si le coup est possible pour le joueur local lorsque son rôle, son voile ou son coup
-- change : la Mort révélée, sans coup en cours.
function ScytheControl.canStrike(player: Player): boolean
	return player:GetAttribute(LA.LightRole) == DeathRules.Role.Death
		and DeathRules.canStrike(player:GetAttribute(LA.Veil) :: string?)
		and player:GetAttribute(SA.Swing) == nil
end

-- Cette méthode permet de démarrer le coup de faux lorsque le client se lance : lié et délié selon l'état du joueur.
function ScytheControl.start()
	local player = Players.LocalPlayer
	local bound = false

	-- Cette méthode permet d'envoyer la demande de coup au serveur lorsque la touche est enfoncée.
	local function onAction(_name: string, state: Enum.UserInputState): Enum.ContextActionResult
		if state == Enum.UserInputState.Begin then
			local event = ReplicatedStorage:FindFirstChild(SA.StrikeEvent)
			if event and event:IsA("RemoteEvent") then
				lastPress = os.clock()
				event:FireServer()
			end
		end
		return Enum.ContextActionResult.Sink
	end

	-- Cette méthode permet de lier ou délier le coup lorsque le rôle, le voile ou le coup du joueur change.
	local function refresh()
		local possible = ScytheControl.canStrike(player)
		if possible == bound then
			return
		end
		bound = possible
		if possible then
			ContextActionService:BindAction(ACTION, onAction, true, MOUSE, PAD)
			ContextActionService:SetTitle(ACTION, "Faux")
			ContextActionService:SetPosition(ACTION, TOUCH_POSITION)
		else
			ContextActionService:UnbindAction(ACTION)
		end
	end

	for _, name in { LA.LightRole, LA.Veil, SA.Swing } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	refresh()
end

return ScytheControl
