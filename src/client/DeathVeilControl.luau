-- Bascule voilée / révélée de la Mort (#142), client : une seule touche, liée seulement quand le joueur local joue la
-- Mort (rôle de lumière Death, manche ou bac à sable) : V au clavier, L1 à la manette, un bouton à l'écran tactile
-- (ContextActionService). L'appui envoie la demande au serveur (RemoteEvent LightAttributes.VeilEvent), qui décide
-- (Server.DeathController, règles Shared.DeathRules : transition en cours, recharge, lutte) ; rien n'est joué ici.
-- `keyLabel` donne au HUD le nom de la touche selon la dernière entrée utilisée.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))

local LA = LightAttributes

local ACTION = "DeathVeilToggle"
-- Touches de la bascule (clavier, manette) ; V et L1 ne servent à rien d'autre pour la Mort (invites : E, F, Q, R, T,
-- manette X, Y, B, R1)
local KEY = Enum.KeyCode.V
local PAD = Enum.KeyCode.ButtonL1
-- Bouton tactile : au-dessus du bouton de saut, à gauche
local TOUCH_POSITION = UDim2.new(1, -170, 1, -150)

local DeathVeilControl = {}

-- Cette méthode permet de donner le nom de la touche de bascule lorsque le HUD l'affiche : celui de l'entrée utilisée en
-- dernier (manette, tactile ou clavier).
function DeathVeilControl.keyLabel(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Voile"
	elseif string.find(last.Name, "Gamepad", 1, true) then
		return "L1"
	end
	return "V"
end

-- Cette méthode permet de démarrer la bascule lorsque le client se lance : liée et déliée selon le rôle du joueur.
function DeathVeilControl.start()
	local player = Players.LocalPlayer
	local bound = false

	-- Cette méthode permet d'envoyer la demande de bascule au serveur lorsque la touche est enfoncée.
	local function onAction(_name: string, state: Enum.UserInputState): Enum.ContextActionResult
		if state == Enum.UserInputState.Begin then
			local event = ReplicatedStorage:FindFirstChild(LA.VeilEvent)
			if event and event:IsA("RemoteEvent") then
				event:FireServer()
			end
		end
		return Enum.ContextActionResult.Sink
	end

	-- Cette méthode permet de lier ou délier la touche lorsque le rôle de lumière du joueur change.
	local function refresh()
		local isDeath = player:GetAttribute(LA.LightRole) == DeathRules.Role.Death
		if isDeath == bound then
			return
		end
		bound = isDeath
		if isDeath then
			ContextActionService:BindAction(ACTION, onAction, true, KEY, PAD)
			ContextActionService:SetTitle(ACTION, "Voile")
			ContextActionService:SetPosition(ACTION, TOUCH_POSITION)
		else
			ContextActionService:UnbindAction(ACTION)
		end
	end

	player:GetAttributeChangedSignal(LA.LightRole):Connect(refresh)
	refresh()
end

return DeathVeilControl
