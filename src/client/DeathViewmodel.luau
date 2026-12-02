-- Bras, mains et faux de la Mort en première personne (#74, refait en #111), pour le seul joueur Mort, pendant la
-- manche. Un clone du modèle de la Mort (ReplicatedStorage.Characters.Death) réduit aux bras : maillages skinnés `Hands`
-- (os des avant-bras et des mains) et `Sleeves` (la vraie manche de la cape), pièces du rig R15 qui portent leurs os,
-- faux. Ses os sont posés à chaque image depuis Shared.DeathViewmodelPose (poses clés sur le rig, doigts compris) ; la
-- manche bouge avec Shared.SleeveMotion, comme celle du corps vu par un mortel (Client.CloakAnimator). La racine du
-- clone suit la caméra (les bras partent des vraies épaules du modèle). Les états suivent les vrais événements :
-- - main tendue : une invite de la Mort tenue (préparer ou désarmer un piège, griller une ampoule, couper le
--   disjoncteur ; ProximityPromptService), l'index pointé vers le point regardé ;
-- - souffle : une charge de souffle dépensée (conteneur privé, Shared.TrapAttributes.BreathCharges) ;
-- - fauchage : l'invite « Faucher » tenue (avancée = temps tenu / durée de l'invite) ;
-- - frappe : l'invite « Faucher » accomplie (PromptTriggered), jouée en entier en temps réel ;
-- - traction : une lutte pour l'âme en cours (attribut SoulPull sur l'agonisant, joueur ou faux joueur de debug) ;
-- - révélation et voile (#142) : l'état de voile publié par le serveur (attributs DeathVeil, DeathVeilAt), le geste
--   calé sur son instant de début ; avec le tissu au bord du regard (Shared.DeathDrape : capuche en haut du cadre et
--   pans de la cape sur les côtés tant qu'elle est voilée, rabattus et ouverts à la révélation, refermés devant la
--   caméra puis dissous en fumée au voile).
-- Voilée, bras, manches et faux sont voilés de noir et à demi transparents ; révélée, pleins.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AgonyAttributes = require(Shared:WaitForChild("AgonyAttributes"))
local CameraRules = require(Shared:WaitForChild("CameraRules"))
local DeathDrape = require(Shared:WaitForChild("DeathDrape"))
local DeathLook = require(Shared:WaitForChild("DeathLook"))
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local DeathViewmodelPose = require(Shared:WaitForChild("DeathViewmodelPose"))
local DeathWelds = require(Shared:WaitForChild("DeathWelds"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local Match = require(Shared:WaitForChild("Match"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))
local SleeveMotion = require(Shared:WaitForChild("SleeveMotion"))
local TrapAttributes = require(Shared:WaitForChild("TrapAttributes"))
local ViewmodelMotion = require(Shared:WaitForChild("ViewmodelMotion"))

local State = DeathViewmodelPose.State

-- Pièces du modèle de la Mort gardées : maillages skinnés des bras (à la racine du modèle, #101), faux, racine et
-- pièces du rig R15 qui portent les os du corps (invisibles), avec LowerTorso : sans lui, l'articulation Waist ne relie
-- plus le haut du rig à la racine et les maillages restent rigides (constaté dans Studio) ; le reste (voile, robe,
-- lanières, torse, jambes, tête) est retiré du clone
local KEEP = {
	HumanoidRootPart = true,
	LowerTorso = true,
	UpperTorso = true,
	LeftUpperArm = true,
	LeftLowerArm = true,
	LeftHand = true,
	RightUpperArm = true,
	RightLowerArm = true,
	RightHand = true,
	Hands = true,
	Sleeves = true,
	Scythe = true,
}
-- Pièces dessinées (voilées dans l'ombre) : maillages des bras ; la faux s'y ajoute. La manche reste opaque : à demi
-- transparente, elle laissait voir les os de l'avant-bras qu'elle couvre (constaté dans Studio), et sans voile noir :
-- voilée, elle n'était plus qu'une forme noire plate, sans le modelé du tissu (constaté dans Studio)
local DRAWN = { "Hands", "Sleeves" }
local OPAQUE = { Sleeves = true }
local SCYTHE_NAME = "Scythe"
-- Attribut du modèle du viewmodel qui porte l'état affiché (Shared.DeathViewmodelPose.State)
local STATE_ATTRIBUTE = "State"
-- Constante de temps du balancement quand la caméra tourne (secondes)
local SWAY_TAU = 0.12
-- Période de répétition des gestes imposés par l'attribut de debug (souffle, fauchage), secondes
local DEBUG_LOOP = {
	[State.Blow] = 1.5,
	[State.Reap] = DeathViewmodelPose.REAP_TIME + 1,
	[State.Strike] = DeathViewmodelPose.STRIKE_TIME + 1,
	[State.Reveal] = DeathRules.REVEAL_TIME + 1,
	[State.Veil] = DeathRules.VEIL_TIME + 1,
}
-- État de voile que joue un geste imposé par le debug (le tissu suit le même état)
local DEBUG_VEIL = { [State.Reveal] = DeathRules.Veil.Revealing, [State.Veil] = DeathRules.Veil.Veiling }
-- Tissu au bord du regard (#142) : matière de la cape du modèle, teinte un peu plus claire que sa couleur de base
-- (tools/models/death.manifest.json, Cloak : 12, 12, 15) : si près de l'œil, sans sa texture, celle-ci donnait un
-- aplat noir sans plis (constaté dans Studio)
local DRAPE_COLOR = Color3.fromRGB(34, 31, 40)
-- Fumée de la cape qui se dissout (texture de l'ombre de #98, Client.DeathView) : bouffées par lé du pan
local DRAPE_SMOKE_TEXTURE = "rbxassetid://105518246295498"
local DRAPE_PUFFS = 4
-- Studio : attribut du Player qui reçoit le coût moyen par image du viewmodel (microsecondes, mesures #111)
local COST_ATTRIBUTE = "DebugViewmodelCost"

local DeathViewmodel = {}

type BoneState = { bone: Bone, name: string, parent: string?, rest: CFrame, restInverse: CFrame }
type Mount = {
	model: Model,
	root: BasePart,
	parts: { BasePart },
	offsets: { CFrame },
	scythe: { BasePart },
	scytheRest: { CFrame },
	all: { BasePart },
	frames: { CFrame },
	bones: { BoneState },
	drawn: { [BasePart]: number },
	highlights: { Highlight },
	chains: { [string]: any },
	shown: boolean,
	look: number?,
	drape: { BasePart },
	drapeSmoke: { ParticleEmitter },
	drapeFrames: { CFrame },
	drapeFade: number?,
}

-- Cette méthode permet de rendre une pièce du viewmodel inerte lorsqu'il est monté : ancrée, sans collision, ni
-- rayon, ni contact, ni ombre portée.
local function inert(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
end

-- Cette méthode permet de construire le viewmodel lorsque le joueur devient la Mort pour la première fois : clone du
-- modèle de la Mort réduit aux bras et à la faux, os relevés au repos ; nil si le modèle manque (place sans les
-- assets).
local function build(): Mount?
	local characters = ReplicatedStorage:FindFirstChild("Characters")
	local template = characters and characters:FindFirstChild("Death")
	if not template or not template:IsA("Model") then
		warn("[Mort] ReplicatedStorage.Characters.Death introuvable : pas de bras en première personne")
		return nil
	end
	local model = template:Clone()
	model.Name = "DeathViewmodel"
	for _, child in model:GetChildren() do
		if not KEEP[child.Name] then
			child:Destroy()
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BaseScript") or d:IsA("Sound") or d:IsA("ParticleEmitter") then
			d:Destroy()
		end
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	local hands = model:FindFirstChild("Hands")
	if not root or not root:IsA("BasePart") or not hands or not hands:IsA("BasePart") then
		warn("[Mort] racine ou maillage des mains absent du modèle de la Mort : pas de bras en première personne")
		model:Destroy()
		return nil
	end
	-- Un maillage skinné ne suit ses os que relié par une articulation aux pièces qui les portent (#101) : soudures
	-- gardées et réparées ; toutes les pièces sont ancrées et placées une à une (les articulations restent).
	DeathWelds.repair(model)
	local scythe = model:FindFirstChild(SCYTHE_NAME)
	local blade: { BasePart } = {}
	if scythe then
		for _, d in scythe:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(blade, d)
			elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") then
				-- la faux suit l'os R_Hand, pas la pièce RightHand du rig (immobile dans le viewmodel)
				d:Destroy()
			end
		end
	end
	local rootFrame = root.CFrame
	local parts, offsets = {}, {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and not (scythe and d:IsDescendantOf(scythe)) then
			inert(d)
			table.insert(parts, d)
			table.insert(offsets, rootFrame:ToObjectSpace(d.CFrame))
		end
	end
	local scytheRest = {}
	for _, part in blade do
		inert(part)
		table.insert(scytheRest, rootFrame:ToObjectSpace(part.CFrame))
	end
	-- os du corps : repère de repos (racine), parent Roblox (os ou pièce du rig)
	local bones: { BoneState } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Bone") and DeathViewmodelPose.BONE[d.Name] then
			d.Transform = CFrame.identity
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("Bone") and DeathViewmodelPose.BONE[d.Name] then
			local rest = rootFrame:ToObjectSpace(d.WorldCFrame)
			local parent = d.Parent
			table.insert(bones, {
				bone = d,
				name = d.Name,
				parent = if parent and parent:IsA("Bone") then parent.Name else nil,
				rest = rest,
				restInverse = rest:Inverse(),
			})
		end
	end
	local drawn = {}
	for _, name in DRAWN do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			drawn[part] = part.Transparency
		end
	end
	for _, part in blade do
		if part.Transparency < 1 then
			drawn[part] = part.Transparency
		end
	end
	-- voile noir des os et de la faux (pas de la manche)
	local highlights = {}
	for _, target in { hands, scythe } do
		if target then
			local highlight = Instance.new("Highlight")
			highlight.Name = "ViewmodelVeil"
			highlight.FillColor = Color3.new(0, 0, 0)
			highlight.OutlineTransparency = 1
			highlight.FillTransparency = 1
			highlight.DepthMode = Enum.HighlightDepthMode.Occluded
			highlight.Enabled = false
			highlight.Adornee = target
			highlight.Parent = model
			table.insert(highlights, highlight)
		end
	end
	local chains = {}
	for k, s in DeathViewmodelPose.SLEEVES do
		local first, second = DeathViewmodelPose.BONE[s.first], DeathViewmodelPose.BONE[s.second]
		if first and second then
			chains[s.side] = SleeveMotion.new(first.head, second.head, second.tail, k * 1.7)
		end
	end
	local frames = table.create(#parts + #blade)
	local all = table.clone(parts)
	table.move(blade, 1, #blade, #parts + 1, all)
	-- tissu au bord du regard (Shared.DeathDrape) : lés sombres de la cape, une fumée par lé des pans
	local drapeFolder = Instance.new("Folder")
	drapeFolder.Name = "Drape"
	drapeFolder.Parent = model
	local drape, drapeSmoke = {}, {}
	for k = 1, DeathDrape.count() do
		local strip = Instance.new("Part")
		strip.Name = "Drape" .. k
		strip.Material = Enum.Material.Fabric
		strip.Color = DRAPE_COLOR
		strip.Size = Vector3.new(0.2, 0.2, 0.03)
		inert(strip)
		strip.Parent = drapeFolder
		table.insert(drape, strip)
		if k > DeathDrape.HOOD.strips then
			local smoke = Instance.new("ParticleEmitter")
			smoke.Name = "Dissolve"
			smoke.Enabled = false
			smoke.Texture = DRAPE_SMOKE_TEXTURE
			smoke.Color = ColorSequence.new(DRAPE_COLOR)
			smoke.LightInfluence = 0
			smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0.7) })
			smoke.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.1),
				NumberSequenceKeypoint.new(0.6, 0.5),
				NumberSequenceKeypoint.new(1, 1),
			})
			smoke.Lifetime = NumberRange.new(0.5, 0.9)
			smoke.Speed = NumberRange.new(0.3, 0.9)
			smoke.SpreadAngle = Vector2.new(180, 180)
			smoke.Drag = 3
			smoke.Rotation = NumberRange.new(0, 360)
			smoke.RotSpeed = NumberRange.new(-40, 40)
			smoke.Shape = Enum.ParticleEmitterShape.Box
			smoke.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
			smoke.Parent = strip
			table.insert(drapeSmoke, smoke)
		end
	end
	return {
		model = model,
		root = root,
		parts = parts,
		offsets = offsets,
		scythe = blade,
		scytheRest = scytheRest,
		all = all,
		frames = frames,
		bones = bones,
		drawn = drawn,
		highlights = highlights,
		chains = chains,
		shown = false,
		look = nil,
		drape = drape,
		drapeSmoke = drapeSmoke,
		drapeFrames = table.create(#drape),
		drapeFade = nil,
	}
end

-- Cette méthode permet de poser le tissu au bord du regard lorsque l'image est rendue (Shared.DeathDrape, espace de la
-- caméra) : lés placés autour de l'œil, fondus pendant la dissolution, rangés hors de vue quand il n'y a rien à
-- dessiner.
local function renderDrape(mount: Mount, cameraFrame: CFrame, frame: DeathDrape.Frame, t: number)
	local visible = DeathDrape.visible(frame)
	if not visible then
		if mount.drapeFade ~= 1 then
			mount.drapeFade = 1
			for _, strip in mount.drape do
				strip.Transparency = 1
			end
		end
		return
	end
	mount.drapeFade = frame.fade
	local frames = mount.drapeFrames
	for k, piece in DeathDrape.pieces(frame, t) do
		local strip = mount.drape[k]
		strip.Size = piece.size
		if strip.Transparency ~= piece.transparency then
			strip.Transparency = piece.transparency
		end
		frames[k] = cameraFrame * piece.cframe
	end
	workspace:BulkMoveTo(mount.drape, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

-- Cette méthode permet d'afficher ou de cacher le viewmodel lorsque le joueur entre dans l'état qui le montre ou en
-- sort (le modèle quitte le monde quand il est caché : rien n'est dessiné ni posé).
local function show(mount: Mount, visible: boolean)
	if mount.shown == visible then
		return
	end
	mount.shown = visible
	mount.model.Parent = if visible then workspace.CurrentCamera else nil
	if not visible then
		for _, chain in mount.chains do
			chain.points = nil
		end
	end
end

-- Cette méthode permet de poser le viewmodel lorsque l'image est rendue : racine collée à la caméra (`rootFrame`),
-- os posés (`deltas` : déplacements de Shared.DeathViewmodelPose.fk, repère de la racine), faux dans la main droite.
local function render(mount: Mount, rootFrame: CFrame, deltas: { [string]: CFrame })
	local frames = mount.frames
	local n = #mount.parts
	for k, offset in mount.offsets do
		frames[k] = rootFrame * offset
	end
	local scythe = rootFrame * DeathViewmodelPose.scythe(deltas)
	for k, rest in mount.scytheRest do
		frames[n + k] = scythe * rest
	end
	workspace:BulkMoveTo(mount.all, frames, Enum.BulkMoveMode.FireCFrameChanged)
	for _, b in mount.bones do
		local d = deltas[b.name]
		local parent = if b.parent then deltas[b.parent] else nil
		if d then
			local relative = if parent then parent:Inverse() * d else d
			b.bone.Transform = b.restInverse * relative * b.rest
		end
	end
end

-- Cette méthode permet de régler l'aspect du viewmodel lorsque la Mort se voile ou se révèle : transparence ajoutée
-- aux pièces dessinées et transparence du voile noir (1 : pas de voile).
local function setLook(mount: Mount, transparency: number, fill: number)
	local key = transparency * 1e3 + fill
	if mount.look == key then
		return
	end
	mount.look = key
	for part, base in mount.drawn do
		part.Transparency = if OPAQUE[part.Name] then base else base + (1 - base) * transparency
	end
	for _, highlight in mount.highlights do
		highlight.Enabled = fill < 1
		highlight.FillTransparency = fill
	end
end

-- Cette méthode permet de trouver la lutte pour l'âme en cours lorsque l'image est rendue : part de l'âme sortie, lue
-- sur les joueurs et les faux joueurs de debug (une seule Mort : toute lutte est la sienne) ; nil sans lutte.
local function soulPull(): number?
	for _, other in Players:GetPlayers() do
		local pull = other:GetAttribute(AgonyAttributes.SoulPull)
		if type(pull) == "number" then
			return pull
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		local pull = mannequin:GetAttribute(AgonyAttributes.SoulPull)
		if type(pull) == "number" then
			return pull
		end
	end
	return nil
end

-- Cette méthode permet de démarrer le viewmodel de la Mort lorsque le client se lance.
function DeathViewmodel.start()
	local player = Players.LocalPlayer
	local studio = RunService:IsStudio()
	local mount: Mount? = nil
	local built = false
	-- invite de la Mort tenue : { prompt, start, reap }
	local holding: { prompt: ProximityPrompt, start: number, reap: boolean }? = nil
	local blowAt: number? = nil
	local strikeAt: number? = nil
	local state = State.Rest
	local shown: { [string]: CFrame } = {}
	local fadeFrom: { [string]: CFrame } = {}
	local changedAt = -math.huge
	local fadeTime = DeathViewmodelPose.BLEND_TIME
	local revealed = 0
	local sway = Vector3.zero
	local lastLook: Vector3? = nil
	local debugValue: any = nil
	local debugSetAt = 0
	local cost, costFrames = 0, 0
	-- âge du voile à l'image précédente : la fumée de dissolution part au passage de l'instant prévu
	local lastVeilAge = math.huge

	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt)
		if prompt:GetAttribute(LightAttributes.PromptRole) == DeathRules.Role.Death then
			holding = { prompt = prompt, start = os.clock(), reap = prompt.Name == AgonyAttributes.PromptName }
		end
	end)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt)
		if holding and holding.prompt == prompt then
			holding = nil
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		if holding and holding.prompt == prompt then
			holding = nil
		end
		-- fauchage accompli : la frappe part en temps réel et se joue en entière (même si la lutte commence)
		if
			prompt.Name == AgonyAttributes.PromptName
			and prompt:GetAttribute(LightAttributes.PromptRole) == DeathRules.Role.Death
		then
			strikeAt = os.clock()
		end
	end)

	-- Souffle : la charge dépensée se lit dans le conteneur privé (seul ce joueur le reçoit)
	task.spawn(function()
		local private = player:WaitForChild("PlayerGui"):WaitForChild(TrapAttributes.PrivateName)
		local charges = private:GetAttribute(TrapAttributes.BreathCharges)
		private:GetAttributeChangedSignal(TrapAttributes.BreathCharges):Connect(function()
			local now = private:GetAttribute(TrapAttributes.BreathCharges)
			if type(now) == "number" and type(charges) == "number" and now < charges then
				blowAt = os.clock()
			end
			charges = now
		end)
	end)

	player:GetAttributeChangedSignal(DeathViewmodelPose.DEBUG_ATTRIBUTE):Connect(function()
		debugValue = player:GetAttribute(DeathViewmodelPose.DEBUG_ATTRIBUTE)
		debugSetAt = os.clock()
	end)

	RunService.RenderStepped:Connect(function(dt)
		local camera = workspace.CurrentCamera
		local active = camera ~= nil
			and player:GetAttribute(MatchAttributes.Role) == Match.Role.Death
			and CameraRules.modeFor(
					ReplicatedStorage:GetAttribute(MatchAttributes.Phase),
					player:GetAttribute(MatchAttributes.Role),
					player:GetAttribute(MatchAttributes.MortalState)
				)
				== CameraRules.Mode.FirstPerson
		if active and not built then
			built = true
			mount = build()
		end
		if not mount then
			return
		end
		show(mount, active)
		if not active then
			holding, lastLook, strikeAt, blowAt = nil, nil, nil, nil
			return
		end
		local started = os.clock()
		local now = started
		local cameraCFrame = camera.CFrame

		-- Invite lâchée sans signal (détruite, désactivée, hors de portée) : la main revient
		if holding and (holding.prompt.Parent == nil or not holding.prompt.Enabled) then
			holding = nil
		end
		local pull = soulPull()
		-- voilée / révélée (#142) : état publié par le serveur, geste calé sur son instant de début
		local veil = player:GetAttribute(LightAttributes.Veil)
		local info = {
			t = now,
			moving = 0,
			progress = nil :: number?,
			pull = pull,
			blowAge = if blowAt then now - blowAt else nil,
			strikeAge = if strikeAt then now - strikeAt else nil,
			veilAge = DeathRules.veilAge(
				veil,
				player:GetAttribute(LightAttributes.VeilAt),
				player:GetAttribute(LightAttributes.VeilHold),
				workspace:GetServerTimeNow()
			),
		}
		local wanted = DeathViewmodelPose.choose({
			pull = pull,
			reaping = holding ~= nil and holding.reap,
			reaching = holding ~= nil and not holding.reap,
			blowAge = info.blowAge,
			strikeAge = info.strikeAge,
			veil = veil,
		})
		if holding then
			local hold = math.max(holding.prompt.HoldDuration, 1e-3)
			info.progress = math.clamp((now - holding.start) / hold, 0, 1)
		end
		-- Studio : état imposé pour les captures (gestes répétés en boucle)
		local forced, amount = nil, nil
		if studio then
			forced, amount = DeathViewmodelPose.parseDebug(debugValue)
		end
		if forced then
			wanted = forced
			local age = now - debugSetAt
			local loop = DEBUG_LOOP[forced]
			if forced == State.Blow then
				info.blowAge = amount or age % loop
			elseif forced == State.Reap then
				info.progress = amount or math.min((age % loop) / DeathViewmodelPose.REAP_TIME, 1)
			elseif forced == State.Strike then
				info.strikeAge = amount or math.min(age % loop, DeathViewmodelPose.STRIKE_TIME - 1e-3)
			elseif forced == State.Pull then
				info.pull = amount or (0.5 + 0.5 * math.sin(age))
			elseif DEBUG_VEIL[forced] then
				veil = DEBUG_VEIL[forced]
				info.veilAge = amount or age % loop
			end
		end

		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local v = root.AssemblyLinearVelocity
			info.moving = math.clamp(Vector3.new(v.X, 0, v.Z).Magnitude / DeathRules.SPEED_VEILED, 0, 1)
		end

		-- Balancement : les bras traînent quand le regard tourne
		local look = cameraCFrame.LookVector
		local target = Vector3.zero
		if lastLook and dt > 0 then
			local local_ = cameraCFrame:VectorToObjectSpace(lastLook)
			-- l'ancien regard vu du nouveau : à droite quand la caméra a tourné vers la gauche
			target = ViewmodelMotion.sway(local_.X / dt, -local_.Y / dt)
		end
		lastLook = look
		sway = sway:Lerp(target, ViewmodelMotion.smoothing(dt, SWAY_TAU))

		if wanted ~= state then
			-- la frappe part de l'armé presque sans fondu ; depuis un autre état, fondu normal
			fadeTime = if wanted == State.Strike and state == State.Reap
				then DeathViewmodelPose.STRIKE_BLEND
				else DeathViewmodelPose.BLEND_TIME
			state = wanted
			fadeFrom = shown
			changedAt = now
			-- lisible depuis Studio (vérification des événements), sans effet sur le jeu
			mount.model:SetAttribute(STATE_ATTRIBUTE, state)
		end
		local pose =
			ViewmodelMotion.crossfade(fadeFrom, DeathViewmodelPose.pose(state, info), now - changedAt, fadeTime)
		shown = pose
		local rootFrame = cameraCFrame * CFrame.new(sway) * DeathViewmodelPose.VIEW
		-- manches : le pan suit le mouvement de l'avant-bras dans le monde (marche, caméra, gestes)
		local deltas = DeathViewmodelPose.fk(pose)
		local posed = table.clone(pose)
		for _, s in DeathViewmodelPose.SLEEVES do
			local chain = mount.chains[s.side]
			if chain then
				SleeveMotion.step(chain, dt, rootFrame * deltas[s.parent], now)
				posed[s.first] = chain.q1
				posed[s.second] = chain.q2
			end
		end
		render(mount, rootFrame, DeathViewmodelPose.fk(posed))

		-- tissu au bord du regard : le bord du pan gauche suit la main qui referme la cape
		local veilAge = info.veilAge or 0
		local viewport = camera.ViewportSize
		local drapeFrame = DeathDrape.frame(
			veil,
			veilAge,
			DeathViewmodelPose.leftHandAngle(deltas),
			DeathDrape.restFor(math.rad(camera.FieldOfView), viewport.X / math.max(viewport.Y, 1))
		)
		renderDrape(mount, cameraCFrame, drapeFrame, now)
		local dissolveAt = DeathDrape.VEIL_TIMES.dissolve
		if veil == DeathRules.Veil.Veiling and lastVeilAge < dissolveAt and veilAge >= dissolveAt then
			for _, smoke in mount.drapeSmoke do
				smoke:Emit(DRAPE_PUFFS)
			end
		end
		lastVeilAge = if veil == DeathRules.Veil.Veiling then veilAge else math.huge

		-- voilée : bras voilés de noir, à demi transparents ; révélée : pleins (calé sur le geste, Shared.DeathLook)
		revealed = DeathLook.approach(
			revealed,
			DeathLook.veilFrame(veil, veilAge).body,
			DeathViewmodelPose.FADE_TIME,
			DeathViewmodelPose.FADE_TIME,
			dt
		)
		setLook(mount, DeathViewmodelPose.look(revealed))

		if studio then
			cost += os.clock() - started
			costFrames += 1
			if costFrames >= 120 then
				player:SetAttribute(COST_ATTRIBUTE, math.round(cost / costFrames * 1e6))
				cost, costFrames = 0, 0
			end
		end
	end)
end

return DeathViewmodel
