-- Ce qui trahit la Mort aux mortels (#142, docs/design.md « Voilée / révélée »), client, réglages et règles dans
-- Shared.DeathLook (TRACES, REVEAL_SIGNAL). Tout est local à ce client ; la Mort elle-même et les spectateurs n'ont rien.
-- - Traces de la Mort voilée, discrètes et de près : les lampes de la maison et les lampes torche proches d'elle
--   vacillent faiblement (sans coupure), la buée du mortel se voit quand elle est tout près, du givre se pose au sol à
--   chacun de ses pas et s'efface en quelques secondes, un frôlement de tissu très bas la suit (son provisoire).
-- - Signal de la révélation, le moment fort : quand une Mort commence à se révéler (attribut DeathVeil à "Revealing")
--   à moins de DeathRules.REVEAL_SIGNAL_RADIUS studs du mortel, l'air se glace (buée épaisse devant son visage), les
--   lampes proches d'elle vacillent fort avec des coupures franches le temps de la révélation, un souffle grave part
--   d'elle (son provisoire). Un mortel attentif a le temps de partir.
-- Les lampes : éclat d'origine relevé au premier vacillement (et relu si le jeu le change entre-temps), rendu quand
-- plus rien ne les fait vaciller ou que le joueur n'est plus mortel (Client.DeathSight relève alors leur éclat).
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathLook = require(Shared:WaitForChild("DeathLook"))
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local MapTags = require(Shared:WaitForChild("MapTags"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))

local LA = LightAttributes
local TRACES = DeathLook.TRACES
local SIGNAL = DeathLook.REVEAL_SIGNAL

-- Faisceaux des lampes torche (Server.FlashlightService : Attachment sur la tête ; Client.Flashlight : celui du
-- porteur local, sous Terrain)
local SERVER_BEAM = "FlashlightBeam"
local LOCAL_BEAM = "LocalFlashlightBeam"
-- Fumée claire des buées : sans texture, Roblox dessine des étincelles en étoile (constaté dans Studio)
local BREATH_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
-- Souffle grave de la révélation (provisoire) : le bruit d'eau de Roblox ralenti, porté par la Mort
local RUMBLE = { id = "rbxasset://sounds/action_swim.mp3", speed = 0.32, rollOff = 30 }
-- Frôlement de la Mort voilée (provisoire) : le vent de la chute de Roblox, ralenti et très bas, en boucle
local RUSTLE = { id = "rbxasset://sounds/action_falling.mp3", speed = 0.55, rollOffMin = 2 }
-- Givre : deux taches ovales de glace pâle posées à plat, un peu au-dessus du sol, de tailles et d'angles tirés au
-- hasard (constaté dans Studio : un disque unique de 0,95 stud se lisait comme une pièce posée au sol, trop net) ;
-- largeur et longueur de la tache principale (studs), part de la seconde, décalage de la seconde
local FROST_COLOR = Color3.fromRGB(214, 232, 246)
local FROST_SIZE = { width = NumberRange.new(0.5, 0.75), length = NumberRange.new(0.8, 1.15) }
local FROST_SECOND = 0.6
local FROST_SPREAD = 0.35
-- Vacillement des traces : vitesse du bruit (le facteur change en douceur, pas d'une image à l'autre)
local TRACE_FLICKER_SPEED = 9

local DeathCues = {}

type Subject = { root: BasePart }
type Flicker = { base: number, written: number? }

-- Cette méthode permet de lister les Morts suivies lorsque la frame commence : joueurs de rôle Mort (attributs sur le
-- Player) et, en Studio, mannequins des faux joueurs Mort (attributs sur le mannequin), avec leur racine.
local function deaths(): { [Instance]: Subject }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and player:GetAttribute(LA.LightRole) == DeathRules.Role.Death then
			list[player] = { root = root }
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		local root = mannequin:FindFirstChild("HumanoidRootPart")
		if
			mannequin:IsA("Model")
			and root
			and root:IsA("BasePart")
			and mannequin:GetAttribute(LA.LightRole) == DeathRules.Role.Death
		then
			list[mannequin] = { root = root }
		end
	end
	return list
end

-- Cette méthode permet de lister les lumières qui peuvent vaciller lorsque la frame commence, avec leur position :
-- lampes de la maison (PointLight « Light » des parts MapTags.Lamp) et faisceaux des lampes torche (celui du porteur
-- local et ceux posés sur la tête des autres, joueurs et, en Studio, mortels bots).
local function lights(): { [Light]: Vector3 }
	local list = {}
	for _, part in CollectionService:GetTagged(MapTags.Lamp) do
		local light = part:FindFirstChild("Light")
		if light and light:IsA("Light") and part:IsA("BasePart") then
			list[light] = part.Position
		end
	end
	local own = workspace.Terrain:FindFirstChild(LOCAL_BEAM)
	if own and own:IsA("Attachment") then
		for _, light in own:GetChildren() do
			if light:IsA("Light") then
				list[light] = own.WorldPosition
			end
		end
	end
	local bodies: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(bodies, player.Character)
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		table.insert(bodies, mannequin)
	end
	for _, body in bodies do
		local head = body:FindFirstChild("Head")
		local beam = head and head:FindFirstChild(SERVER_BEAM)
		if beam and beam:IsA("Attachment") then
			for _, light in beam:GetChildren() do
				if light:IsA("Light") then
					list[light] = beam.WorldPosition
				end
			end
		end
	end
	return list
end

-- Cette méthode permet de lister les personnages (joueurs et mannequins des bots) lorsque le rayon du givre doit les
-- traverser : la Mort passe à travers les mortels, le givre ne doit pas se poser sur eux.
local function characters(): { Instance }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		table.insert(list, mannequin)
	end
	return list
end

-- Cette méthode permet de créer un émetteur de buée (replacé devant la caméra à chaque image) lorsque le client
-- démarre : `transparency` et `size` de départ (la buée du signal est épaisse, celle des traces à peine visible).
local function makeBreath(parent: Attachment, name: string, transparency: number, size: number): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Enabled = false
	emitter.Texture = BREATH_TEXTURE
	emitter.Color = ColorSequence.new(Color3.fromRGB(235, 240, 245))
	emitter.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, transparency), NumberSequenceKeypoint.new(1, 1) })
	emitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.2), NumberSequenceKeypoint.new(1, size) })
	emitter.Lifetime = NumberRange.new(0.8, 1.3)
	emitter.Speed = NumberRange.new(0.6, 1)
	emitter.SpreadAngle = Vector2.new(25, 15)
	emitter.Drag = 2
	-- devant le visage : l'attache suit la caméra, la buée part vers l'avant
	emitter.EmissionDirection = Enum.NormalId.Front
	emitter.Parent = parent
	return emitter
end

-- Attache qui porte les sons des traces et du signal sur la Mort : pas directement sous la racine, où Client.DeathView
-- coupe chaque son à chaque image (les pas de Roblox ; constaté en revue : le souffle grave était coupé dès l'image
-- suivante)
local SOUND_HOLDER = "DeathCueSounds"
-- Fraîcheur d'une révélation (secondes depuis DeathVeilAt) en deçà de laquelle elle se signale : une révélation déjà
-- avancée (mortel qui réapparaît, rôle qui change) ne relance pas le signal
local SIGNAL_FRESH = 0.5

-- Cette méthode permet de jouer un son local sur la Mort lorsqu'elle se révèle ou qu'elle laisse des traces (dans une
-- attache sous sa racine, créée au besoin).
local function makeSound(root: BasePart, name: string, id: string, speed: number, maxDistance: number): Sound
	local holder = root:FindFirstChild(SOUND_HOLDER)
	if not holder then
		holder = Instance.new("Attachment")
		holder.Name = SOUND_HOLDER
		holder.Parent = root
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = id
	sound.PlaybackSpeed = speed
	sound.RollOffMode = Enum.RollOffMode.Linear
	sound.RollOffMaxDistance = maxDistance
	sound.Parent = holder
	return sound
end

-- Cette méthode permet de démarrer les traces et le signal de révélation lorsque le client se lance.
function DeathCues.start()
	local player = Players.LocalPlayer
	local attachment = Instance.new("Attachment")
	attachment.Name = "DeathBreath"
	attachment.Parent = workspace.Terrain
	-- (réglé dans Studio : à 0,5 de transparence et 0,8 stud, la buée du signal faisait une boule blanche au centre de
	-- l'écran, qui cachait la Mort en train de se révéler)
	local strongBreath = makeBreath(attachment, "RevealBreath", 0.68, 0.6)
	local faintBreath = makeBreath(attachment, "TraceBreath", 0.85, 0.4)
	-- Givre posé (local, hors des personnages)
	local frostFolder = Instance.new("Folder")
	frostFolder.Name = "DeathFrost"
	frostFolder.Parent = workspace
	local frostParams = RaycastParams.new()
	frostParams.FilterType = Enum.RaycastFilterType.Exclude
	frostParams.RespectCanCollide = true
	local frosts: { { part: BasePart, at: number } } = {}
	-- Mort suivie -> dernier état de voile vu (une révélation se signale à son début), pas de givre, frôlement, dernière
	-- position et fin de l'attente après une téléportation (dissipée par un faisceau : rien ne trahit où elle reparaît,
	-- comme Client.DeathView)
	local seen: { [Instance]: string? } = {}
	local positions: { [Instance]: Vector3 } = {}
	local jumpUntil: { [Instance]: number } = {}
	local steps: { [Instance]: { at: Vector3, side: number } } = {}
	local rustles: { [Instance]: Sound } = {}
	local revealBreathUntil, nextRevealPuff, nextTracePuff = 0, 0, 0
	-- Lampe qui vacille au signal -> fin du vacillement ; lampe touchée -> éclat d'origine et dernier éclat écrit
	local revealFlicker: { [Light]: number } = {}
	local touched: { [Light]: Flicker } = {}

	-- Cette méthode permet de poser une trace de givre sous la Mort lorsqu'elle a glissé d'un pas : un peu à gauche ou à
	-- droite de sa marche (en quinconce), à plat sur le sol réel (rien s'il n'y a pas de sol dessous).
	local function frost(subject: Instance, root: BasePart, now: number)
		local step = steps[subject]
		local position = root.Position
		if not step then
			steps[subject] = { at = position, side = 1 }
			return
		end
		local moved = Vector3.new(position.X - step.at.X, 0, position.Z - step.at.Z)
		if moved.Magnitude < TRACES.frost.step then
			return
		end
		local ahead = moved.Unit
		local across = ahead:Cross(Vector3.yAxis) * step.side * TRACES.frost.side
		step.at = position
		step.side = -step.side
		local exclude = characters()
		table.insert(exclude, frostFolder)
		frostParams.FilterDescendantsInstances = exclude
		local hit = workspace:Raycast(position + across, Vector3.new(0, -12, 0), frostParams)
		if not hit then
			return
		end
		-- repère posé sur le sol, tourné dans le sens de la marche
		local base = CFrame.lookAt(hit.Position + hit.Normal * 0.03, hit.Position + hit.Normal * 0.03 + ahead)
		for k = 1, 2 do
			local scale = if k == 1 then 1 else FROST_SECOND
			local part = Instance.new("Part")
			part.Name = "Frost"
			part.Size = Vector3.new(
				FROST_SIZE.width.Min + math.random() * (FROST_SIZE.width.Max - FROST_SIZE.width.Min),
				0.04,
				FROST_SIZE.length.Min + math.random() * (FROST_SIZE.length.Max - FROST_SIZE.length.Min)
			) * Vector3.new(scale, 1, scale)
			part.Material = Enum.Material.Ice
			part.Color = FROST_COLOR
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Transparency = DeathLook.frostTransparency(0)
			-- ellipse aplatie (la sphère remplit la pièce), tournée et décalée au hasard
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = part
			local shift = if k == 1
				then Vector3.zero
				else Vector3.new(
					(math.random() - 0.5) * 2 * FROST_SPREAD,
					0,
					(math.random() - 0.5) * 2 * FROST_SPREAD
				)
			part.CFrame = base * CFrame.new(shift) * CFrame.Angles(0, math.rad(math.random(-30, 30)), 0)
			part.Parent = frostFolder
			table.insert(frosts, { part = part, at = now })
		end
	end

	-- Cette méthode permet de faire vaciller une lumière lorsque la frame passe : facteur d'éclat (1 : rien) appliqué à
	-- son éclat d'origine, relevé une fois (et posé sur la lumière, LightAttributes.CueBase) et relu si le jeu l'a changé
	-- depuis la dernière écriture.
	local function dim(light: Light, factor: number)
		local entry = touched[light]
		if not entry then
			if factor >= 1 then
				return
			end
			entry = { base = light.Brightness, written = nil }
			touched[light] = entry
		elseif entry.written ~= nil and light.Brightness ~= entry.written then
			entry.base = light.Brightness
		end
		if factor >= 1 then
			light.Brightness = entry.base
			light:SetAttribute(LA.CueBase, nil)
			touched[light] = nil
			return
		end
		if light:GetAttribute(LA.CueBase) ~= entry.base then
			light:SetAttribute(LA.CueBase, entry.base)
		end
		light.Brightness = entry.base * factor
		entry.written = light.Brightness
	end

	-- Cette méthode permet de rendre toutes les lumières touchées et de retirer givre et frôlements lorsque le joueur
	-- n'est plus mortel ; une lumière reprise entre-temps par un autre module (Client.DeathSight, qui a relu l'éclat
	-- d'origine) garde son nouvel éclat.
	local function clearAll()
		for light, entry in touched do
			if light.Parent then
				if entry.written == nil or light.Brightness == entry.written then
					light.Brightness = entry.base
				end
				light:SetAttribute(LA.CueBase, nil)
			end
		end
		table.clear(touched)
		table.clear(revealFlicker)
		for _, f in frosts do
			f.part:Destroy()
		end
		table.clear(frosts)
		for _, sound in rustles do
			sound:Destroy()
		end
		table.clear(rustles)
		table.clear(steps)
		table.clear(positions)
		table.clear(jumpUntil)
		revealBreathUntil = 0
	end

	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		local character = player.Character
		local own = character and character:FindFirstChild("HumanoidRootPart")
		local ownPosition = if own and own:IsA("BasePart") then own.Position else nil
		local mortal = player:GetAttribute(LA.LightRole) == DeathRules.Role.Mortal
		local current = deaths()
		if not mortal then
			clearAll()
			for subject in seen do
				seen[subject] = nil
			end
			return
		end
		-- Morts voilées qui laissent des traces (positions) ; la plus proche pour la buée
		local veiled: { Vector3 } = {}
		local nearest = math.huge
		for subject, s in current do
			local veil = subject:GetAttribute(LA.Veil)
			local distance = if ownPosition then (ownPosition - s.root.Position).Magnitude else math.huge
			if veil ~= seen[subject] then
				seen[subject] = veil
				local veilAt = subject:GetAttribute(LA.VeilAt)
				local fresh = type(veilAt) == "number" and workspace:GetServerTimeNow() - veilAt <= SIGNAL_FRESH
				if veil == DeathRules.Veil.Revealing and fresh and distance <= DeathRules.REVEAL_SIGNAL_RADIUS then
					-- signal de révélation : buée épaisse, lampes proches qui vacillent fort, souffle grave
					revealBreathUntil = now + SIGNAL.breathTime
					nextRevealPuff = now
					for light, at in lights() do
						if (at - s.root.Position).Magnitude <= DeathRules.REVEAL_SIGNAL_RADIUS then
							revealFlicker[light] = math.max(revealFlicker[light] or 0, now + DeathRules.REVEAL_TIME)
						end
					end
					local rumble = makeSound(s.root, "RevealBreath", RUMBLE.id, RUMBLE.speed, RUMBLE.rollOff)
					rumble.Volume = SIGNAL.volume
					-- retiré au plus tard après quelques secondes : un son qui ne charge pas ne finit jamais
					Debris:AddItem(rumble, 6)
					rumble:Play()
				end
			end
			local rustle = rustles[subject]
			if DeathLook.jumped(positions[subject], s.root.Position, dt) then
				jumpUntil[subject] = now + DeathLook.JUMP_HOLD
				steps[subject] = nil
			end
			positions[subject] = s.root.Position
			local holding = jumpUntil[subject] ~= nil and now < jumpUntil[subject]
			if DeathLook.leavesTraces(veil) and not holding then
				table.insert(veiled, s.root.Position)
				nearest = math.min(nearest, distance)
				if distance <= TRACES.frost.range then
					frost(subject, s.root, now)
				else
					steps[subject] = nil
				end
				if not rustle or not rustle:IsDescendantOf(s.root) then
					if rustle then
						rustle:Destroy()
					end
					rustle = makeSound(s.root, "VeilRustle", RUSTLE.id, RUSTLE.speed, TRACES.sound.radius)
					rustle.RollOffMinDistance = RUSTLE.rollOffMin
					rustle.Looped = true
					rustle:Play()
					rustles[subject] = rustle
				end
				local v = s.root.AssemblyLinearVelocity
				rustle.Volume = DeathLook.rustleVolume(Vector3.new(v.X, 0, v.Z).Magnitude)
			else
				steps[subject] = nil
				if rustle then
					rustle.Volume = 0
				end
			end
		end
		for subject in seen do
			if not current[subject] then
				seen[subject] = nil
				steps[subject] = nil
				positions[subject] = nil
				jumpUntil[subject] = nil
				if rustles[subject] then
					rustles[subject]:Destroy()
					rustles[subject] = nil
				end
			end
		end

		-- buées devant le visage : celle du signal, épaisse ; celle des traces, à peine visible
		local camera = workspace.CurrentCamera
		if camera then
			-- sous le regard (la bouche), la buée part vers l'avant et le bas : elle ne couvre pas le centre de l'écran
			attachment.WorldCFrame = camera.CFrame * CFrame.new(0, -0.75, -1.1) * CFrame.Angles(math.rad(-20), 0, 0)
			if now < revealBreathUntil then
				if now >= nextRevealPuff then
					nextRevealPuff = now + SIGNAL.breathPeriod
					strongBreath:Emit(SIGNAL.breathPuff)
				end
			elseif DeathLook.breathes(nearest) and now >= nextTracePuff then
				nextTracePuff = now + TRACES.breath.period
				faintBreath:Emit(TRACES.breath.puff)
			end
		end

		-- lumières : vacillement fort du signal (coupures franches) ou faible des traces (en douceur), le plus fort des deux
		local listed = lights()
		for light, at in listed do
			local factor = 1
			local revealUntil = revealFlicker[light]
			if revealUntil and now < revealUntil then
				factor = if math.random() < SIGNAL.cut
					then 0
					else SIGNAL.flickerLow + (1 - SIGNAL.flickerLow) * math.random()
			else
				revealFlicker[light] = nil
				local depth = 0
				for _, p in veiled do
					depth = math.max(depth, DeathLook.flickerDepth((at - p).Magnitude))
				end
				if depth > 0 then
					-- bruit lisse propre à chaque lampe (sa position décale la phase)
					local noise = 0.5 + 0.5 * math.noise(now * TRACE_FLICKER_SPEED, at.X * 0.37, at.Z * 0.37)
					factor = 1 - depth * math.clamp(noise, 0, 1)
				end
			end
			dim(light, factor)
		end
		for light in touched do
			if not light.Parent then
				touched[light] = nil
			elseif not listed[light] then
				-- plus suivie (faisceau d'un personnage parti) : éclat rendu
				dim(light, 1)
			end
		end

		-- givre qui s'efface
		for k = #frosts, 1, -1 do
			local f = frosts[k]
			local age = now - f.at
			if age >= TRACES.frost.life or not f.part.Parent then
				f.part:Destroy()
				table.remove(frosts, k)
			else
				f.part.Transparency = DeathLook.frostTransparency(age)
			end
		end
	end)
end

return DeathCues
