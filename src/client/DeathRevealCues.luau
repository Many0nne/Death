-- Signal de la révélation de la Mort pour les mortels proches (#142, docs/design.md « Se révéler »), client : quand
-- une Mort commence à se révéler (attribut DeathVeil à "Revealing") à moins de DeathRules.REVEAL_SIGNAL_RADIUS studs
-- du mortel local, l'air se glace (buée de respiration devant son visage), les lampes proches de la Mort vacillent le
-- temps de la révélation et un souffle grave part de la Mort (son provisoire, fourni avec Roblox). Un mortel attentif a
-- le temps de partir. Tout est local à ce client ; la Mort elle-même et les spectateurs n'ont rien.
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local MapTags = require(Shared:WaitForChild("MapTags"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))

local LA = LightAttributes

-- Buée : bouffées devant le visage pendant BREATH_TIME secondes, une toutes les BREATH_PERIOD
local BREATH_TIME = 3
local BREATH_PERIOD = 0.9
local BREATH_PUFF = 10
-- Lampes : éclat multiplié par un facteur tiré à chaque image entre FLICKER_LOW et 1, pendant la révélation, avec des
-- coupures franches (FLICKER_CUT : part des images éteintes)
local FLICKER_LOW = 0.15
local FLICKER_CUT = 0.18
-- Souffle grave (provisoire) : le bruit d'eau de Roblox ralenti, porté par la Mort
local BREATH_SOUND = { id = "rbxasset://sounds/action_swim.mp3", volume = 1.4, speed = 0.32, rollOff = 30 }

local DeathRevealCues = {}

-- Cette méthode permet de lister les Morts suivies lorsque la frame commence : joueurs de rôle Mort (attributs sur le
-- Player) et, en Studio, mannequins des faux joueurs Mort (attributs sur le mannequin), avec leur racine.
local function deaths(): { [Instance]: BasePart }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and player:GetAttribute(LA.LightRole) == DeathRules.Role.Death then
			list[player] = root
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		local root = mannequin:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and mannequin:GetAttribute(LA.LightRole) == DeathRules.Role.Death then
			list[mannequin] = root
		end
	end
	return list
end

-- Cette méthode permet de créer l'émetteur de buée (replacé devant la caméra à chaque image) lorsque le client
-- démarre.
local function makeBreath(): (Attachment, ParticleEmitter)
	local attachment = Instance.new("Attachment")
	attachment.Name = "RevealBreath"
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Breath"
	emitter.Enabled = false
	-- fumée claire : sans texture, Roblox dessine des étincelles en étoile (constaté dans Studio)
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromRGB(235, 240, 245))
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 0.8) })
	emitter.Lifetime = NumberRange.new(0.8, 1.3)
	emitter.Speed = NumberRange.new(0.6, 1)
	emitter.SpreadAngle = Vector2.new(15, 15)
	emitter.Drag = 2
	-- devant le visage : l'attache suit la caméra, la buée part vers l'avant
	emitter.EmissionDirection = Enum.NormalId.Front
	emitter.Parent = attachment
	attachment.Parent = workspace.Terrain
	return attachment, emitter
end

-- Cette méthode permet de démarrer le signal de révélation lorsque le client se lance.
function DeathRevealCues.start()
	local player = Players.LocalPlayer
	local attachment, breath = makeBreath()
	-- Mort suivie -> dernier état de voile vu (une révélation se signale à son début)
	local seen: { [Instance]: string? } = {}
	local breathUntil, nextPuff = 0, 0
	-- Lampe qui vacille -> { éclat d'origine, fin }
	local flickering: { [Light]: { brightness: number, untilAt: number } } = {}

	-- Cette méthode permet de faire vaciller les lampes proches d'une Mort lorsqu'elle se révèle : éclat d'origine
	-- mémorisé une fois, rétabli à la fin.
	local function flicker(at: Vector3, untilAt: number)
		for _, part in CollectionService:GetTagged(MapTags.Lamp) do
			local light = part:FindFirstChild("Light")
			if
				light
				and light:IsA("Light")
				and part:IsA("BasePart")
				and (part.Position - at).Magnitude <= DeathRules.REVEAL_SIGNAL_RADIUS
			then
				local entry = flickering[light]
				if entry then
					entry.untilAt = math.max(entry.untilAt, untilAt)
				else
					flickering[light] = { brightness = light.Brightness, untilAt = untilAt }
				end
			end
		end
	end

	-- Cette méthode permet de jouer le souffle grave sur la Mort lorsqu'elle se révèle (son local, détruit à la fin).
	local function rumble(root: BasePart)
		local sound = Instance.new("Sound")
		sound.Name = "RevealBreath"
		sound.SoundId = BREATH_SOUND.id
		sound.Volume = BREATH_SOUND.volume
		sound.PlaybackSpeed = BREATH_SOUND.speed
		sound.RollOffMaxDistance = BREATH_SOUND.rollOff
		sound.Parent = root
		-- retiré au plus tard après quelques secondes : un son qui ne charge pas ne finit jamais
		Debris:AddItem(sound, 6)
		sound:Play()
	end

	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local character = player.Character
		local own = character and character:FindFirstChild("HumanoidRootPart")
		local mortal = player:GetAttribute(LA.LightRole) == DeathRules.Role.Mortal
		local current = deaths()
		for subject, root in current do
			local veil = subject:GetAttribute(LA.Veil)
			if veil ~= seen[subject] then
				seen[subject] = veil
				local near = own
					and own:IsA("BasePart")
					and (own.Position - root.Position).Magnitude <= DeathRules.REVEAL_SIGNAL_RADIUS
				if veil == DeathRules.Veil.Revealing and mortal and near then
					breathUntil = now + BREATH_TIME
					nextPuff = now
					flicker(root.Position, now + DeathRules.REVEAL_TIME)
					rumble(root)
				end
			end
		end
		for subject in seen do
			if not current[subject] then
				seen[subject] = nil
			end
		end
		-- buée devant le visage
		local camera = workspace.CurrentCamera
		if camera and now < breathUntil then
			attachment.WorldCFrame = camera.CFrame * CFrame.new(0, -0.35, -0.9) * CFrame.Angles(math.rad(-10), 0, 0)
			if now >= nextPuff then
				nextPuff = now + BREATH_PERIOD
				breath:Emit(BREATH_PUFF)
			end
		end
		-- lampes qui vacillent ; rendues tout de suite si le joueur n'est plus mortel (devenu la Mort, Client.DeathSight
		-- relève alors leur éclat d'origine)
		for light, entry in flickering do
			if not light.Parent or now >= entry.untilAt or not mortal then
				light.Brightness = entry.brightness
				flickering[light] = nil
			else
				local cut = math.random() < FLICKER_CUT
				light.Brightness = if cut
					then 0
					else entry.brightness * (FLICKER_LOW + (1 - FLICKER_LOW) * math.random())
			end
		end
	end)
end

return DeathRevealCues
