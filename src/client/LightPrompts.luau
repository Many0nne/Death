-- Mécanisme unique de visibilité des invites d'action (client) : lumière, fuite (#18, #19) et pièges (#5).
-- Pour qu'une invite soit gérée ici, le serveur la crée avec `Enabled = false` puis :
-- (une invite dont l'état est privé, comme celles des pièges de la Mort, est créée par le client de son seul
-- utilisateur avec le même tag et les mêmes attributs : Client.DeathTrapPrompts, #49 ; jamais par le serveur, qui la
-- répliquerait à tous)
--   prompt:AddTag(LightAttributes.PromptTag)
--   prompt:SetAttribute(LightAttributes.PromptRole, "Mortal" | "Death")   -- rôle qui peut s'en servir (nil : tous)
--   prompt:SetAttribute(LightAttributes.PromptState, "Alive")             -- état de mortel requis (nil : aucun)
--   prompt:SetAttribute(LightAttributes.PromptAvailable, true | false)    -- action possible maintenant (à tenir à jour)
--   prompt:SetAttribute(LightAttributes.PromptSight, true)                -- optionnel : cible visible depuis le personnage
--   prompt:SetAttribute(LightAttributes.PromptVeil, "Veiled" | "Revealed") -- optionnel : voile requis de la Mort (#142)
-- Le client active ensuite l'invite pour le joueur local seulement (Shared.PromptVisibility, règle pure testée). Le
-- serveur ne réécrit jamais Enabled (Triggered arrive quand même) et revérifie toute action : le client n'est qu'un
-- affichage.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local LineOfSight = require(Shared:WaitForChild("LineOfSight"))
local CameraRules = require(Shared:WaitForChild("CameraRules"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))
local PromptVisibility = require(Shared:WaitForChild("PromptVisibility"))

local LA = LightAttributes

-- Fréquence du test de vue des invites PromptSight (secondes) : assez vif pour suivre la marche, peu coûteux
local SIGHT_PERIOD = 0.1

local LightPrompts = {}

-- Cette méthode permet de démarrer le filtrage des invites lorsque le client se lance.
function LightPrompts.start()
	local player = Players.LocalPlayer
	-- Invite PromptSight -> cible visible depuis le personnage au dernier test
	local inSight: { [ProximityPrompt]: boolean } = {}
	-- Première personne verrouillée (#24) : l'invite n'est active que si le regard est posé sur sa cible
	local firstPerson = false
	-- Invite -> cible dans le cône du regard au dernier test (utilisé seulement en première personne)
	local inView: { [ProximityPrompt]: boolean } = {}
	-- Invite en cours de maintien : elle reste active même si le regard dérive (sinon l'action serait annulée)
	local holding: { [ProximityPrompt]: boolean } = {}

	-- Cette méthode permet d'activer ou non une invite pour le joueur local lorsque son rôle, l'action ou la vue change.
	local function refresh(prompt: ProximityPrompt)
		-- Une invite posée sur son propre personnage n'est jamais pour soi (« Relever » sur un marqué, #144)
		local character = player.Character
		if character and prompt:IsDescendantOf(character) then
			prompt.Enabled = false
			return
		end
		local spec = {
			role = prompt:GetAttribute(LA.PromptRole),
			state = prompt:GetAttribute(LA.PromptState),
			available = prompt:GetAttribute(LA.PromptAvailable) == true,
			veil = prompt:GetAttribute(LA.PromptVeil),
		}
		prompt.Enabled = PromptVisibility.visible(
			spec,
			player:GetAttribute(LA.LightRole),
			player:GetAttribute(MatchAttributes.MortalState),
			player:GetAttribute(LA.Veil)
		) and (prompt:GetAttribute(LA.PromptSight) ~= true or inSight[prompt] == true) and (not firstPerson or inView[prompt] == true or holding[prompt] == true)
	end

	-- Cette méthode permet de suivre une invite lorsqu'elle arrive sur le client.
	-- Invites déjà suivies : le signal d'ajout se redéclenche quand une invite revient (streaming, reparentage)
	local tracked: { [Instance]: boolean } = {}

	-- Cette méthode permet de suivre une invite lorsqu'elle arrive sur le client (une seule fois par invite).
	local function track(prompt: Instance)
		if not prompt:IsA("ProximityPrompt") then
			return
		end
		refresh(prompt)
		if tracked[prompt] then
			return
		end
		tracked[prompt] = true
		prompt.AttributeChanged:Connect(function()
			refresh(prompt)
		end)
		prompt.PromptButtonHoldBegan:Connect(function()
			holding[prompt] = true
		end)
		prompt.PromptButtonHoldEnded:Connect(function()
			holding[prompt] = nil
			refresh(prompt)
		end)
		prompt.Destroying:Connect(function()
			inSight[prompt] = nil
			inView[prompt] = nil
			holding[prompt] = nil
			tracked[prompt] = nil
		end)
	end

	-- Cette méthode permet de retester la vue des invites PromptSight proches lorsque le personnage bouge ; seules
	-- celles dont le résultat change sont rafraîchies.
	local function updateSight()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local checking = root ~= nil and player:GetAttribute(LA.LightRole) ~= nil
		local camera = workspace.CurrentCamera
		local wasFirstPerson = firstPerson
		firstPerson = player.CameraMode == Enum.CameraMode.LockFirstPerson and camera ~= nil
		if firstPerson ~= wasFirstPerson then
			table.clear(inView)
			for _, prompt in CollectionService:GetTagged(LA.PromptTag) do
				if prompt:IsA("ProximityPrompt") then
					refresh(prompt)
				end
			end
		end
		for _, prompt in CollectionService:GetTagged(LA.PromptTag) do
			if prompt:IsA("ProximityPrompt") and firstPerson and camera then
				local target = prompt.Parent
				local looked = false
				if target and target:IsA("BasePart") then
					local size = target.Size
					looked = CameraRules.isLookedAt(
						camera.CFrame.Position,
						camera.CFrame.LookVector,
						target.Position,
						math.max(size.X, size.Y, size.Z) / 2
					)
				end
				if inView[prompt] ~= looked then
					inView[prompt] = looked
					refresh(prompt)
				end
			end
			if prompt:IsA("ProximityPrompt") and prompt:GetAttribute(LA.PromptSight) == true then
				local target = prompt.Parent
				local visible = false
				if checking and root and target and target:IsA("BasePart") then
					local distance = (target.Position - root.Position).Magnitude
					visible = distance <= prompt.MaxActivationDistance
						and LineOfSight.clear(root.Position, target.Position, target)
				end
				if inSight[prompt] ~= visible then
					inSight[prompt] = visible
					refresh(prompt)
				end
			end
		end
	end

	for _, prompt in CollectionService:GetTagged(LA.PromptTag) do
		track(prompt)
	end
	CollectionService:GetInstanceAddedSignal(LA.PromptTag):Connect(track)
	-- Cette méthode permet de réévaluer toutes les invites lorsque le rôle ou l'état de mortel du joueur change.
	local function refreshAll()
		for _, prompt in CollectionService:GetTagged(LA.PromptTag) do
			if prompt:IsA("ProximityPrompt") then
				refresh(prompt)
			end
		end
	end
	player:GetAttributeChangedSignal(LA.LightRole):Connect(refreshAll)
	player:GetAttributeChangedSignal(MatchAttributes.MortalState):Connect(refreshAll)
	player:GetAttributeChangedSignal(LA.Veil):Connect(refreshAll)
	-- nouveau personnage : une invite posée sur lui (« Relever », #144) a pu arriver avant que Character ne le désigne
	player.CharacterAdded:Connect(function()
		task.defer(refreshAll)
	end)
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed >= SIGHT_PERIOD then
			elapsed = 0
			updateSight()
		end
	end)
end

return LightPrompts
