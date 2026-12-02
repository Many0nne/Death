-- Lampe torche du joueur local (client, #8) : interrupteur (clic gauche, gâchette droite, bouton tactile) pour un
-- mortel en jeu, regard envoyé au serveur lampe allumée, et rendu des faisceaux (#68). Le serveur
-- (Server.FlashlightService) décide de tout : batterie, cône, ligne de vue, dissipation de la Mort ; il pose le faisceau
-- de chaque mortel (Attachment « FlashlightBeam » sur la tête, SpotLight allumée selon l'interrupteur) sans l'orienter.
-- Rendu, à chaque image, juste après la mise à jour de la caméra (BindToRenderStep) :
-- - porteur local : faisceau à lui, posé dans le monde (Attachment sous Terrain) depuis son œil et sur sa caméra, donc
--   indépendant de la tête animée et de la réplication ; celui de sa tête est masqué chez lui ;
-- - autres mortels (joueurs et faux mortels de debug) : faisceau de leur tête orienté sur le regard publié par le
--   serveur (FlashlightLook), interpolé entre deux regards reçus (Shared.FlashlightBeam).
local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local FlashlightBeam = require(Shared:WaitForChild("FlashlightBeam"))
local FlashlightRules = require(Shared:WaitForChild("Flashlight"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local LineOfSight = require(Shared:WaitForChild("LineOfSight"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))

local LA = LightAttributes
local Source = FlashlightBeam.Source

local ACTION = "Flashlight"
local RENDER_STEP = "Flashlight"
-- Juste après la caméra : le faisceau suit la caméra de l'image affichée, pas celle d'avant
-- +2 : après le geste d'un mortel frappé (Client.MarkView, +1), le faisceau part de la vue secouée
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 2
-- Regard envoyé au serveur au plus AIM_RATE fois par seconde s'il a bougé (cosinus), et renvoyé toutes les
-- AIM_REFRESH secondes même immobile : l'événement n'est pas fiable, un paquet perdu ne fige pas le faisceau
local AIM_RATE = FlashlightRules.AIM_RATE
local AIM_MIN_DOT = 0.9995
local AIM_REFRESH = 0.25
-- Lampe tenue devant le visage, à droite, comme pour la règle du serveur. Le faisceau partira plus tard du modèle de
-- lampe tenu en main (#67) : seul `localOrigin` est à changer
local BEAM_OFFSET = FlashlightRules.HOLD_OFFSET
local SERVER_BEAM = "FlashlightBeam"
local LOCAL_BEAM = "LocalFlashlightBeam"

local Flashlight = {}

-- Cette méthode permet de dire si rien du décor ne sépare deux points lorsque le client place l'origine d'un faisceau.
local function clear(from: Vector3, to: Vector3): boolean
	return LineOfSight.clear(from, to, nil)
end

-- Cette méthode permet de lire le faisceau posé par le serveur sur la tête d'un personnage lorsqu'il est affiché
-- (tête, Attachment et SpotLight, ou nil).
local function serverBeam(character: Instance?): (BasePart?, Attachment?, SpotLight?)
	local head = character and character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return nil, nil, nil
	end
	local attachment = head:FindFirstChild(SERVER_BEAM)
	if not attachment or not attachment:IsA("Attachment") then
		return head, nil, nil
	end
	local light = attachment:FindFirstChildOfClass("SpotLight")
	return head, attachment, light
end

-- Cette méthode permet de donner l'origine du faisceau du porteur local lorsqu'il est posé : la lampe tenue depuis l'œil
-- (première personne), le centre si un mur est trop près. Point unique à déplacer pour partir du modèle de lampe (#67).
-- Écart accepté avec la règle du serveur (tête animée * HOLD_OFFSET) : 0,6 stud en terrain dégagé (mesuré en jeu), rien
-- sur la direction.
local function localOrigin(camera: CFrame, head: BasePart): Vector3
	return FlashlightBeam.origin(FlashlightBeam.holdFrame(camera, head.CFrame), BEAM_OFFSET, clear)
end

-- Cette méthode permet de créer le faisceau propre au porteur local lorsque le client démarre : Attachment posé dans le
-- monde (sous Terrain, jamais répliqué), même lumière que celle du serveur, éteint.
local function createLocalBeam(): (Attachment, SpotLight)
	local attachment = Instance.new("Attachment")
	attachment.Name = LOCAL_BEAM
	local light = Instance.new("SpotLight")
	FlashlightRules.styleBeam(light)
	light.Enabled = false
	light.Parent = attachment
	attachment.Parent = workspace.Terrain
	return attachment, light
end

-- Cette méthode permet de démarrer la lampe du joueur local lorsque le client se lance.
function Flashlight.start()
	local player = Players.LocalPlayer
	local toggle = ReplicatedStorage:WaitForChild(LA.FlashlightEvent) :: RemoteEvent
	local aim = ReplicatedStorage:WaitForChild(LA.FlashlightAimEvent) :: UnreliableRemoteEvent
	local bound = false
	local sentAim: Vector3? = nil
	local aimClock = 0
	local localBeam, localLight = createLocalBeam()
	-- Faisceau d'un autre mortel -> lissage en cours (recréé quand la lampe se rallume ou que le personnage change)
	local smoothers: { [Attachment]: FlashlightBeam.Smoother } = {}

	-- Cette méthode permet de demander au serveur d'allumer ou d'éteindre la lampe lorsque le joueur appuie.
	local function onAction(_name: string, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			toggle:FireServer("toggle")
		end
		-- Le clic reste disponible pour le reste du jeu (interface, invites)
		return Enum.ContextActionResult.Pass
	end

	-- Cette méthode permet de proposer l'interrupteur seulement à un mortel en jeu lorsque son rôle change.
	local function updateBinding()
		local mortal = player:GetAttribute(LA.LightRole) == DeathRules.Role.Mortal
		if mortal and not bound then
			bound = true
			ContextActionService:BindAction(
				ACTION,
				onAction,
				true,
				Enum.UserInputType.MouseButton1,
				Enum.KeyCode.ButtonR2
			)
			ContextActionService:SetTitle(ACTION, "Lampe")
		elseif not mortal and bound then
			bound = false
			ContextActionService:UnbindAction(ACTION)
		end
	end

	updateBinding()
	player:GetAttributeChangedSignal(LA.LightRole):Connect(updateBinding)

	-- Cette méthode permet de poser le faisceau du porteur local et d'envoyer son regard lorsqu'une image se prépare :
	-- depuis l'œil, sur la caméra ; le faisceau de sa tête, répliqué et animé, est masqué chez lui.
	local function stepLocal(dt: number, camera: Camera?)
		local character = player.Character
		local head, _, headLight = serverBeam(character)
		if headLight and headLight.Enabled then
			-- Écriture locale : le serveur la réécrase à chaque interrupteur, elle est refaite avant l'affichage
			headLight.Enabled = false
		end
		local on = camera ~= nil and head ~= nil and player:GetAttribute(LA.FlashlightOn) == true
		if localLight.Enabled ~= on then
			localLight.Enabled = on
		end
		if not on or not camera or not head then
			sentAim = nil
			return
		end
		local cameraFrame = camera.CFrame
		local look = cameraFrame.LookVector
		local origin = localOrigin(cameraFrame, head)
		localBeam.WorldCFrame = CFrame.lookAt(origin, origin + look)
		aimClock += dt
		local moved = sentAim == nil or sentAim:Dot(look) < AIM_MIN_DOT
		if (aimClock >= 1 / AIM_RATE and moved) or aimClock >= AIM_REFRESH then
			aimClock = 0
			sentAim = look
			aim:FireServer(look)
		end
	end

	-- Cette méthode permet de poser le faisceau d'un participant lorsqu'une image se prépare, selon sa source
	-- (Shared.FlashlightBeam.sourceFor) : caméra pour le joueur local ; pour un autre mortel lampe allumée, son regard
	-- publié, interpolé, ou sa tête s'il n'en a pas. `owner` porte les attributs (Player, ou mannequin d'un faux mortel).
	local function stepBeam(owner: Instance, character: Instance?, dt: number, seen: { [Attachment]: boolean })
		local look = owner:GetAttribute(LA.FlashlightLook)
		local target: Vector3? = if typeof(look) == "Vector3" and look.Magnitude > 0.5 then look else nil
		local source = FlashlightBeam.sourceFor(owner == player, target)
		if source == Source.Camera then
			stepLocal(dt, workspace.CurrentCamera)
			return
		end
		if owner:GetAttribute(LA.FlashlightOn) ~= true then
			return
		end
		local head, attachment = serverBeam(character)
		if not head or not attachment then
			return
		end
		local origin = FlashlightBeam.origin(head.CFrame, BEAM_OFFSET, clear)
		if source == Source.Head then
			-- Aucun regard connu (faux mortel, lampe tout juste allumée) : devant la tête, en deçà d'un mur trop proche
			local wanted = CFrame.new(head.CFrame:PointToObjectSpace(origin))
			if not attachment.CFrame:FuzzyEq(wanted, 1e-4) then
				attachment.CFrame = wanted
			end
			return
		end
		-- Source Aim : un regard a été reçu
		local aimed = target :: Vector3
		seen[attachment] = true
		local smoother = smoothers[attachment]
		if not smoother then
			-- Départ du faisceau tel qu'il est affiché (devant la tête à l'allumage) : il glisse vers le regard
			smoother = FlashlightBeam.newSmoother((head.CFrame * attachment.CFrame).LookVector)
			smoothers[attachment] = smoother
		end
		FlashlightBeam.retarget(smoother, aimed)
		local direction = FlashlightBeam.advance(smoother, dt)
		attachment.CFrame = head.CFrame:ToObjectSpace(CFrame.lookAt(origin, origin + direction))
	end

	-- Cette méthode permet de poser tous les faisceaux lorsqu'une image se prépare, juste après la caméra.
	local seen: { [Attachment]: boolean } = {}
	local function step(dt: number)
		table.clear(seen)
		for _, owner in Players:GetPlayers() do
			stepBeam(owner, owner.Character, dt, seen)
		end
		-- Faux mortels de debug (Studio) : attributs sur le mannequin (Server.DebugBots)
		for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
			stepBeam(mannequin, mannequin, dt, seen)
		end
		for attachment in smoothers do
			if not seen[attachment] then
				smoothers[attachment] = nil
			end
		end
	end

	RunService:BindToRenderStep(RENDER_STEP, RENDER_PRIORITY, step)
end

return Flashlight
