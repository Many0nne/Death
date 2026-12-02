-- Rendu de la Mort (client), d'après les attributs du serveur (LightRole, DeathVeil, DeathVeilAt, DeathInBeam) et les
-- règles pures de Shared.DeathLook (#80, voilée / révélée #142) :
-- - pour un mortel : voilée, rien (#142, itération 2), quel que soit l'éclairage ; seulement, quand elle est dans le
--   faisceau d'une lampe torche (DeathInBeam) et assez près, un léger trouble là où elle se tient : l'air ondule dans
--   le volume de sa silhouette (volumes en verre, qui déforment ce qu'il y a derrière, sans remplissage ni fumée). Les
--   traces de près (lampes, buée, givre, frôlement) sont dans Client.DeathCues. Révélée, le vrai modèle et la faux.
--   Les transitions suivent le geste (Shared.DeathLook.veilFrame) : en se révélant, le vrai modèle apparaît à partir de
--   rien ; en se voilant, il se dissout jusqu'à disparaître ;
-- - pour la Mort elle-même : en première personne (manche), son corps et sa faux sont cachés pour elle seule, ses mains
--   et sa faux sont celles du viewmodel (#91, #74, Client.DeathViewmodel) ; en vue libre, ils restent visibles, voilés
--   de noir tant qu'elle est voilée, pleins révélée (l'état est aussi dans le HUD, Client.Hud) ;
-- - pour tous : la Mort ne fait aucun bruit de pas.
-- Indépendant du modèle : la faux (`Scythe`) et le suaire (`Shroud`, tête penchée) sont retrouvés par leur nom, les
-- anneaux d'os de la robe (`Cxx_1`, `Cxx_3`) par Shared.CloakMotion ; sans eux, le trouble se pose d'après la boîte du
-- corps. Les valeurs d'origine (CastShadow, fumées du modèle) sont mémorisées et rétablies (#78).
-- Studio : un faux joueur Mort de debug (mannequin tagué MatchAttributes.BotTag, attributs sur le mannequin) est rendu
-- comme un joueur (#63).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CloakMotion = require(Shared:WaitForChild("CloakMotion"))
local DeathLook = require(Shared:WaitForChild("DeathLook"))
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))
local ShadowMemory = require(Shared:WaitForChild("ShadowMemory"))

local LA = LightAttributes
local View = DeathLook.View

-- Nom de la faux dans le modèle de la Mort (docs/assets.md)
local SCYTHE_NAME = "Scythe"
-- Nom du suaire, dont la position donne la tête penchée du trouble
local SHROUD_NAME = "Shroud"
-- Remplissage du voile de la Mort sur elle-même (inchangé depuis #4)
local SELF_COLOR = Color3.fromRGB(0, 0, 0)
-- Trouble dans un faisceau : verre presque neutre (il ne fait que déformer)
local GLASS_COLOR = Color3.fromRGB(70, 68, 80)
-- Au-delà, sans faux à mettre à part, un seul voile couvre tout le personnage (vue de la Mort sur elle-même)
local MAX_GROUPS = 8
-- Rang des os de la robe qui donnent le centre du trouble : milieu et bas de chaque chaîne (Shared.CloakMotion)
local MID_BONE, HEM_BONE = 1, 3
-- Pas des transparences : elles ne sont réécrites que quand elles changent d'un pas (la transparence du corps parcourt
-- tous ses descendants)
local STEP = 0.05

local DeathView = {}

-- Cette méthode permet d'arrondir une transparence au pas STEP lorsqu'elle est réécrite (1 reste 1).
local function quantize(value: number): number
	if value >= 1 then
		return 1
	end
	return math.floor(value / STEP + 0.5) * STEP
end

-- Cette méthode permet de savoir si une instance fait partie d'un morceau mis à part (la faux) lorsque le rendu le
-- traite autrement que le corps.
local function within(instance: Instance, piece: Instance?): boolean
	return piece ~= nil and (instance == piece or instance:IsDescendantOf(piece))
end

-- Cette méthode permet de savoir si un morceau du personnage a quelque chose à dessiner lorsque les voiles sont
-- posés : les pièces du rig, invisibles (Transparency = 1), n'en reçoivent pas.
local function hasVisible(instance: Instance): boolean
	if instance:IsA("BasePart") and instance.Transparency < 1 then
		return true
	end
	for _, d in instance:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 then
			return true
		end
	end
	return false
end

-- Cette méthode permet de lister les morceaux du corps à voiler lorsque le modèle apparaît ou change : un Highlight ne
-- prend qu'un Model ou une BasePart, donc un par Model visible hors de la faux, un par pièce visible ; on descend dans
-- tout le reste (dossier, accessoire, outil, pièce invisible du rig, Model qui contient la faux).
local function collectGroups(container: Instance, scythe: Instance?, out: { Instance })
	for _, child in container:GetChildren() do
		if child == scythe then
			continue
		end
		local holdsScythe = scythe ~= nil and scythe:IsDescendantOf(child)
		if child:IsA("Model") and not holdsScythe then
			if hasVisible(child) then
				table.insert(out, child)
			end
			continue
		end
		if child:IsA("BasePart") and child.Transparency < 1 then
			table.insert(out, child)
		end
		collectGroups(child, scythe, out)
	end
end

-- Cette méthode permet de créer un remplissage (Highlight) sur un morceau lorsque le modèle est relevé ou que le
-- trouble est créé.
local function newHighlight(adornee: Instance, color: Color3): Highlight
	local highlight = Instance.new("Highlight")
	highlight.Name = "DeathShadow"
	highlight.FillColor = color
	highlight.OutlineColor = color
	highlight.FillTransparency = 1
	highlight.OutlineTransparency = 1
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Enabled = false
	highlight.Adornee = adornee
	highlight.Parent = adornee
	return highlight
end

-- Cette méthode permet de créer une pièce locale, ancrée et inerte (ni collision, ni rayon, ni ombre portée) lorsque
-- les effets d'un corps sont créés.
local function newPart(name: string, parent: Instance): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Parent = parent
	return part
end

-- Cette méthode permet de créer le volume du trouble (#142) lorsqu'un mortel voit une Mort dans un faisceau pour la
-- première fois : un ellipsoïde en verre par morceau (Shared.DeathLook.column : couches serrées, pointe de capuche,
-- jupe, langue ; le verre déforme ce qu'il y a derrière : l'air ondule), local à ce client, hors du personnage.
local function newTrouble(folder: Instance)
	local model = Instance.new("Model")
	model.Name = "Trouble"
	local parts = {}
	for k = 1, DeathLook.columnPieces() do
		local part = newPart("Trouble" .. k, model)
		part.Material = Enum.Material.Glass
		part.Color = GLASS_COLOR
		part.Reflectance = 0
		-- la sphère remplit la pièce : la pièce prend la vraie taille du morceau (une pièce de 1 stud agrandie par son
		-- seul maillage n'est plus dessinée au loin, mesuré à 20 studs)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
		table.insert(parts, part)
	end
	model.Parent = folder
	return { model = model, parts = parts }
end

-- Cette méthode permet d'appliquer la transparence locale au corps et à la faux lorsque leur part visible change ;
-- caché, un morceau ne projette plus d'ombre (qui le trahirait sous une lampe) et ses fumées s'arrêtent, comme celles
-- du modèle tant que le trouble les remplace. Les valeurs d'origine (CastShadow, ParticleEmitter.Enabled) sont
-- relevées à la première écriture et rétablies ensuite (#78).
local function applyTransparency(character: Model, state, body: number, scythe: number, modelSmoke: boolean)
	for _, d in character:GetDescendants() do
		local value = if within(d, state.scythe) then scythe else body
		if d:IsA("BasePart") then
			local origin = ShadowMemory.remember(state.castShadow, d, d.CastShadow)
			d.LocalTransparencyModifier = value
			d.CastShadow = ShadowMemory.resolve(origin, value)
		elseif d:IsA("Decal") then
			d.LocalTransparencyModifier = value
		elseif d:IsA("ParticleEmitter") then
			if state.emitters[d] == nil then
				state.emitters[d] = d.Enabled
			end
			d.Enabled = state.emitters[d] and value < 1 and modelSmoke
			if value >= 1 then
				-- corps disparu : ses fumées en vol aussi
				d:Clear()
			end
		end
	end
end

-- Cette méthode permet de donner le centre d'un anneau d'os de la robe (monde) lorsque le trouble est posé ; nil sans
-- os (avatar d'un bot).
local function ringCenter(bones: { Bone }): Vector3?
	if #bones == 0 then
		return nil
	end
	local sum = Vector3.zero
	for _, bone in bones do
		sum += bone.TransformedWorldCFrame.Position
	end
	return sum / #bones
end

-- Cette méthode permet de régler le verre du trouble lorsque sa transparence change d'un pas.
local function setTrouble(state, trouble, glass: number)
	local g = quantize(glass)
	if state.troubleLevel == g then
		return
	end
	state.troubleLevel = g
	for _, part in trouble.parts do
		part.Transparency = g
	end
end

-- Cette méthode permet de poser le trouble à chaque frame lorsqu'un mortel voit la Mort dans un faisceau
-- (Shared.DeathLook.column) : sol réel sous elle, centre des anneaux d'os de la robe, tête penchée, vitesse, ondulation
-- de l'air.
local function placeTrouble(state, trouble)
	local root = state.root
	local rootCFrame = root.CFrame
	-- vrai sol sous la Mort (rayon qui ignore son corps et les effets) ; à défaut, le bas du corps
	local floorY = rootCFrame:PointToWorldSpace(Vector3.new(0, state.bounds.bottom, 0)).Y
	if not state.floorParams then
		-- seules les pièces qui portent comptent (pas les ancres invisibles de la maison ni une batterie posée)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { state.character, trouble.model.Parent }
		params.RespectCanCollide = true
		state.floorParams = params
	end
	local hit = workspace:Raycast(root.Position, Vector3.new(0, -12, 0), state.floorParams)
	if hit then
		floorY = hit.Position.Y
	end
	local shroud = state.shroud
	local t = os.clock()
	local column = DeathLook.column({
		root = rootCFrame,
		floorY = floorY,
		top = rootCFrame:PointToWorldSpace(Vector3.new(0, state.bounds.top, 0)).Y,
		hem = ringCenter(state.rings.hem),
		mid = ringCenter(state.rings.mid),
		head = if shroud and shroud.Parent then shroud.Position else nil,
		velocity = root.AssemblyLinearVelocity,
		t = t,
	})
	local frames = table.create(#column.pieces)
	local sizes = table.create(#column.pieces)
	for k, piece in column.pieces do
		frames[k] = piece.cframe
		sizes[k] = piece.size
	end
	for k, size in DeathLook.shimmer(sizes, t) do
		trouble.parts[k].Size = size
	end
	workspace:BulkMoveTo(trouble.parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

-- Cette méthode permet de lister les Morts à rendre lorsque la frame commence : les joueurs de rôle Mort (attributs sur
-- le Player) et, en Studio, les mannequins des faux joueurs Mort (attributs sur le mannequin).
local function subjects(): { [Model]: Instance }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and player:GetAttribute(LA.LightRole) == DeathRules.Role.Death then
			list[character] = player
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		if mannequin:IsA("Model") and mannequin:GetAttribute(LA.LightRole) == DeathRules.Role.Death then
			list[mannequin] = mannequin
		end
	end
	return list
end

-- Cette méthode permet de démarrer le rendu de la Mort lorsque le client se lance.
function DeathView.start()
	local localPlayer = Players.LocalPlayer
	-- Trouble local (hors des personnages : ni ombre portée, ni transparence à poser)
	local fxFolder = Instance.new("Folder")
	fxFolder.Name = "DeathTroubleFx"
	fxFolder.Parent = workspace
	-- Personnage suivi comme Mort -> état de rendu (voir render)
	local tracked: { [Model]: any } = {}

	-- Cette méthode permet de relever la faux, le suaire, les anneaux d'os de la robe, les voiles de la Mort sur
	-- elle-même et les mesures du corps lorsque le personnage apparaît ou qu'une pièce lui est ajoutée.
	local function scan(character: Model, state)
		for _, highlight in state.highlights do
			highlight:Destroy()
		end
		if state.scytheHighlight then
			state.scytheHighlight:Destroy()
		end
		state.highlights = {}
		state.scytheHighlight = nil
		local scythe = character:FindFirstChild(SCYTHE_NAME, true)
		state.scythe = scythe
		local shroud = character:FindFirstChild(SHROUD_NAME, true)
		state.shroud = if shroud and shroud:IsA("BasePart") then shroud else nil
		if state.view == View.Self then
			-- Voile de la Mort sur son propre corps : un remplissage par morceau, la faux à part
			local groups = {}
			collectGroups(character, scythe, groups)
			if #groups > MAX_GROUPS and not scythe then
				-- Avatar en pièces détachées (mannequin R15 d'un bot) : un seul remplissage, Roblox n'en dessine que 31
				groups = { character }
			end
			for _, group in groups do
				table.insert(state.highlights, newHighlight(group, SELF_COLOR))
			end
			state.scytheHighlight = if scythe then newHighlight(scythe, SELF_COLOR) else nil
		end
		local root = character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
		state.root = if root and root:IsA("BasePart") then root else nil
		-- anneaux d'os du milieu et du bas de la robe, que le trouble suit (ondulation, traîne de la cape)
		state.rings = { mid = {}, hem = {} }
		for _, d in character:GetDescendants() do
			if d:IsA("Bone") then
				local _, index = CloakMotion.parseBone(d.Name)
				if index == MID_BONE then
					table.insert(state.rings.mid, d)
				elseif index == HEM_BONE then
					table.insert(state.rings.hem, d)
				end
			end
		end
		state.bounds = nil
		if state.root then
			local boxes = {}
			for _, d in character:GetDescendants() do
				if d:IsA("BasePart") and d.Transparency < 1 and not within(d, scythe) then
					table.insert(boxes, { cframe = d.CFrame, size = d.Size })
				end
			end
			state.bounds = DeathLook.bounds(state.root.CFrame, boxes)
		end
		state.dirty = false
		state.applied = nil
		-- une pièce ajoutée reçoit le masquage de la Mort sur elle-même au prochain passage
		state.selfHidden = nil
	end

	-- Cette méthode permet de rendre au personnage son apparence et ses sons lorsqu'il n'est plus la Mort : valeurs
	-- d'origine rétablies, voiles et trouble détruits.
	local function release(character: Model)
		local state = tracked[character]
		tracked[character] = nil
		state.added:Disconnect()
		for _, highlight in state.highlights do
			highlight:Destroy()
		end
		if state.scytheHighlight then
			state.scytheHighlight:Destroy()
		end
		if state.trouble then
			state.trouble.model:Destroy()
		end
		for sound, volume in state.muted do
			if sound.Parent then
				sound.Volume = volume
			end
		end
		for part, castShadow in state.castShadow do
			if part.Parent then
				part.LocalTransparencyModifier = 0
				part.CastShadow = castShadow
			end
		end
		for emitter, enabled in state.emitters do
			if emitter.Parent then
				emitter.Enabled = enabled
			end
		end
		if state.applied and character.Parent then
			for _, d in character:GetDescendants() do
				if d:IsA("Decal") then
					d.LocalTransparencyModifier = 0
				end
			end
		end
	end

	-- Cette méthode permet de couper à chaque frame les sons du personnage (pas, chute, atterrissage) lorsque c'est la
	-- Mort : le script de sons de Roblox réécrit leur volume à chaque mouvement.
	local function mute(character: Model, state)
		local root = character:FindFirstChild("HumanoidRootPart")
		if not root then
			return
		end
		for _, sound in root:GetChildren() do
			if sound:IsA("Sound") then
				if state.muted[sound] == nil then
					state.muted[sound] = sound.Volume
				end
				sound.Volume = 0
			end
		end
	end

	-- Cette méthode permet de régler et poser le trouble à chaque frame lorsqu'un mortel voit une Mort : verre selon la
	-- vue (`layers`), posé seulement quand il se voit ; caché quand le corps n'est plus mesurable (racine ou pièces
	-- disparues : rien ne doit rester à l'ancienne place).
	local function renderTrouble(state, layers: DeathLook.Layers)
		local measurable = state.root ~= nil and state.bounds ~= nil
		if not state.trouble then
			if not measurable or layers.glass >= 1 then
				return
			end
			state.trouble = newTrouble(fxFolder)
		end
		local glass = if measurable then layers.glass else 1
		setTrouble(state, state.trouble, glass)
		if glass < 1 then
			placeTrouble(state, state.trouble)
		end
	end

	-- Cette méthode permet de mettre à jour l'apparence de la Mort à chaque frame lorsqu'un joueur (ou un faux joueur)
	-- a ce rôle : état de voile et geste (Shared.DeathLook.veilFrame), puis corps, voiles et trouble.
	local function render(subject: Instance, character: Model, now: number, dt: number)
		local state = tracked[character]
		if not state then
			state = {
				view = if subject == localPlayer then View.Self else View.Mortal,
				character = character,
				highlights = {},
				rings = { mid = {}, hem = {} },
				-- Clés faibles : une pièce détruite pendant que la Mort est suivie ne reste pas en mémoire
				muted = setmetatable({}, { __mode = "k" }),
				castShadow = setmetatable({}, { __mode = "k" }),
				emitters = setmetatable({}, { __mode = "k" }),
				dirty = true,
			}
			state.added = character.DescendantAdded:Connect(function(d)
				-- Seul ce qui se dessine ou porte la robe change le modèle (pas un son, une soudure ni les voiles)
				if
					d:IsA("BasePart")
					or d:IsA("Decal")
					or d:IsA("ParticleEmitter")
					or d:IsA("Model")
					or d:IsA("Accessory")
					or d:IsA("Bone")
				then
					state.dirty = true
				end
			end)
			tracked[character] = state
		end
		if state.dirty then
			scan(character, state)
		end
		mute(character, state)
		local veil = subject:GetAttribute(LA.Veil)
		local age = DeathRules.veilAge(veil, subject:GetAttribute(LA.VeilAt), subject:GetAttribute(LA.VeilHold), now)
		local frame = DeathLook.veilFrame(veil, age)

		if state.view == View.Self then
			-- Première personne verrouillée (#24) : pas de voile sur ses propres bras, le HUD l'indique. Son corps est
			-- caché pour elle seule (#91 : voile, suaire, manches, mains, faux et fumée du modèle, que la caméra aux yeux du
			-- spectre traverserait) ; ses mains et sa faux sont celles du viewmodel (Client.DeathViewmodel). Rendu en
			-- quittant la première personne ; les mortels ne sont pas concernés (transparence locale à ce client).
			local layers = DeathLook.layers(View.Self, frame, 1)
			local veiled = localPlayer.CameraMode ~= Enum.CameraMode.LockFirstPerson
			if state.selfHidden ~= not veiled then
				state.selfHidden = not veiled
				local value = if veiled then 0 else 1
				applyTransparency(character, state, value, value, veiled)
			end
			for _, highlight in state.highlights do
				highlight.Enabled = veiled
				highlight.FillTransparency = layers.fill
			end
			if state.scytheHighlight then
				state.scytheHighlight.Enabled = veiled
				state.scytheHighlight.FillTransparency = layers.fill
			end
			return
		end

		local camera = workspace.CurrentCamera
		local distance = if camera and state.root
			then (camera.CFrame.Position - state.root.Position).Magnitude
			else math.huge
		local layers =
			DeathLook.layers(View.Mortal, frame, DeathLook.beamSight(subject:GetAttribute(LA.InBeam) == true, distance))
		-- dissipée et reformée ailleurs : rien ne doit trahir où elle reparaît, le temps que son état de voile arrive
		local position = if state.root then state.root.Position else nil
		if DeathLook.jumped(state.position, position, dt) then
			state.jumpUntil = now + DeathLook.JUMP_HOLD
		end
		state.position = position
		if state.jumpUntil and now < state.jumpUntil then
			layers = DeathLook.hidden()
		end
		local body = quantize(layers.body)
		local applied = state.applied
		if not applied or applied.body ~= body or applied.modelSmoke ~= layers.modelSmoke then
			state.applied = { body = body, modelSmoke = layers.modelSmoke }
			applyTransparency(character, state, body, body, layers.modelSmoke)
		end
		renderTrouble(state, layers)
	end

	RunService.RenderStepped:Connect(function(dt)
		local now = workspace:GetServerTimeNow()
		local seen = subjects()
		for character, subject in seen do
			render(subject, character, now, dt)
		end
		for character in tracked do
			if not seen[character] then
				release(character)
			end
		end
	end)
end

return DeathView
