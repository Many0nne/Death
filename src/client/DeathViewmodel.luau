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
--   calé sur son instant de début ; avec la gaze du voile sur l'écran (Shared.DeathGauze, Client.DeathGauzeView) :
--   voilée, elle couvre tout ; la main gauche la soulève par l'ourlet et la rejette par-dessus la tête pour se révéler,
--   la reprend au-dessus de la tête et la ramène sur le visage pour se voiler (l'ourlet suit ses doigts) ;
-- - coup de faux (#150, Shared.ScytheGesture) : l'armé démarre au clic (Client.ScytheControl.pressedAt), tenu armé
--   jusqu'au coup publié par le serveur (attribut DeathSwingAt), puis calé sur lui : frappe, puis selon l'issue
--   (DeathSwingHit) hitstop et essuie, ou dépassement et récupération ; sans coup publié dans CONFIRM_TIME, l'armé
--   s'annule (retour en garde) ; la vue recule, tourne et tremble avec le geste (posée après la caméra de Roblox) ;
-- - éblouie (#150, pour #145) : imposée par le debug seulement (DebugViewmodel = "Dazzle:<s>").
-- Voilée, bras et faux sont un peu assombris (vus à travers la gaze) ; révélée, pleins.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AgonyAttributes = require(Shared:WaitForChild("AgonyAttributes"))
local CameraRules = require(Shared:WaitForChild("CameraRules"))
local DeathGauze = require(Shared:WaitForChild("DeathGauze"))
local DeathLook = require(Shared:WaitForChild("DeathLook"))
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local DeathViewmodelPose = require(Shared:WaitForChild("DeathViewmodelPose"))
local DeathWelds = require(Shared:WaitForChild("DeathWelds"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local Match = require(Shared:WaitForChild("Match"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))
local ScytheAttributes = require(Shared:WaitForChild("ScytheAttributes"))
local ScytheGesture = require(Shared:WaitForChild("ScytheGesture"))
local SleeveMotion = require(Shared:WaitForChild("SleeveMotion"))
local TrapAttributes = require(Shared:WaitForChild("TrapAttributes"))
local ViewmodelMotion = require(Shared:WaitForChild("ViewmodelMotion"))

local DeathGauzeView = require(script.Parent:WaitForChild("DeathGauzeView"))
local ScytheControl = require(script.Parent:WaitForChild("ScytheControl"))
local ScytheTrail = require(script.Parent:WaitForChild("ScytheTrail"))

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
-- Attribut du modèle du viewmodel qui porte la phase du geste du coup ou de l'éblouie (Shared.ScytheGesture.Phase),
-- lisible depuis Studio pour mesurer les temps vus du client (#150), sans effet sur le jeu
local PHASE_ATTRIBUTE = "Phase"
-- Constante de temps du balancement quand la caméra tourne (secondes)
local SWAY_TAU = 0.12
-- Période de répétition des gestes imposés par l'attribut de debug (souffle, fauchage), secondes
local DEBUG_LOOP = {
	[State.Blow] = 1.5,
	[State.Reap] = DeathViewmodelPose.REAP_TIME + 1,
	[State.Strike] = DeathViewmodelPose.STRIKE_TIME + 1,
	[State.Reveal] = DeathRules.REVEAL_TIME + 1,
	[State.Raise] = DeathRules.RAISE_TIME + 1,
	[State.Veil] = DeathRules.VEIL_TIME + 1,
	[State.Dazzle] = DeathViewmodelPose.DAZZLE_TIME + 1,
}
-- Armé local au clic (#150) : un clic sans coup publié par le serveur dans ce délai (secondes, plus qu'un aller-retour
-- réseau) est annulé, le geste revient en garde sans frappe
local CONFIRM_TIME = 0.6
-- Constante de temps du lissage de l'écart de la vue (secondes) : un geste annulé ne la fait pas sauter
local KICK_TAU = 0.04
-- Pas de rendu : l'écart de la vue est retiré avant la caméra de Roblox et reposé après elle (comme Client.MarkView),
-- le viewmodel est posé après lui, sur la vue écartée ; il est aussi retiré avant la physique (PreSimulation) : en
-- première personne verrouillée, le corps se tourne vers le regard, et le coup du serveur vise le devant du corps
-- (revue de code : la vue tournée de 5° à l'armé faisait viser le coup 5° à côté)
local STEP_UNDO = "DeathViewmodelUndo"
local STEP_RENDER = "DeathViewmodel"
-- État de voile que joue un geste imposé par le debug (la gaze suit le même état)
local DEBUG_VEIL = {
	[State.Reveal] = DeathRules.Veil.Revealing,
	[State.Raise] = DeathRules.Veil.Raised,
	[State.Veil] = DeathRules.Veil.Veiling,
}
-- Bornes du point de prise à l'écran (part de la hauteur) : au-delà, l'ourlet sort de toute façon du cadre
local GRIP_TOP, GRIP_BOTTOM = -0.6, 1.3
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
	gauze: DeathGauzeView.View,
	trail: Trail?,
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
	-- gaze du voile sur l'écran (Client.DeathGauzeView), cachée tant que le viewmodel ne la montre pas
	local gauze = DeathGauzeView.new(Players.LocalPlayer:WaitForChild("PlayerGui"))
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
		gauze = gauze,
		-- traînée de la lame pendant la frappe (#150)
		trail = ScytheTrail.attach(scythe),
	}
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
		DeathGauzeView.show(mount.gauze, false)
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
	-- dernier point de prise de la main gauche à l'écran (gaze), gardé si la projection manque une image
	local lastGrip: Vector2? = nil
	-- coup de faux (#150) : dernier appui vu, appui en attente du coup publié, début local du coup apparié et sa valeur
	-- DeathSwingAt ; coup suivi et âge du coup quand son issue est arrivée
	local lastPress: number? = nil
	local pending: number? = nil
	local pendingBase: any = nil
	local localStart: number? = nil
	local matchedAt: number? = nil
	local trackedAt: any = nil
	local knownAge: number? = nil
	-- écart de la vue montré (lissé) et posé sur la caméra à cette image
	local kickShown = CFrame.identity
	local applied = CFrame.identity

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

	-- Cette méthode permet de retirer l'écart de la vue posé sur la caméra lorsque l'image est rendue (avant la physique
	-- et avant la caméra de Roblox).
	local function undoKick()
		local camera = workspace.CurrentCamera
		if camera and applied ~= CFrame.identity then
			camera.CFrame = camera.CFrame * applied:Inverse()
		end
		applied = CFrame.identity
	end
	RunService.PreSimulation:Connect(undoKick)
	RunService:BindToRenderStep(STEP_UNDO, Enum.RenderPriority.Camera.Value - 1, undoKick)

	-- Cette méthode permet de suivre le coup de faux lorsque l'image est rendue : âge du geste (armé parti du clic, annulé
	-- sans coup publié en CONFIRM_TIME, puis calé sur le serveur), issue et instant où elle est arrivée.
	local function swingNow(now: number, serverNow: number): (number?, boolean?, number?)
		local press = ScytheControl.pressedAt()
		local swingAt = player:GetAttribute(ScytheAttributes.SwingAt)
		if press ~= nil and press ~= lastPress then
			lastPress, pending, pendingBase = press, press, swingAt
		end
		if pending and type(swingAt) == "number" and swingAt ~= pendingBase then
			-- le serveur a publié le coup : l'armé local s'y cale
			localStart, matchedAt, pending = pending, swingAt, nil
		elseif pending and now - pending > CONFIRM_TIME then
			-- refusé (aucun coup publié) : l'armé s'annule, retour en garde sans frappe
			pending = nil
		end
		if swingAt ~= trackedAt then
			trackedAt, knownAge = swingAt, nil
		end
		local W = ScytheGesture.WINDUP
		if pending then
			return math.min(now - pending, W - 1e-3), nil, nil
		end
		if type(swingAt) ~= "number" then
			return nil, nil, nil
		end
		local age = serverNow - swingAt
		if localStart and swingAt == matchedAt and age < W then
			-- armé parti du clic, en avance sur le serveur : tenu armé jusqu'à la frappe du serveur
			age = math.min(math.max(now - localStart, age), W - 1e-3)
		end
		local hit = player:GetAttribute(ScytheAttributes.SwingHit)
		-- une issue lue pendant l'armé est celle du coup précédent (elle arrive au plus tôt quand la frappe tranche)
		if type(hit) ~= "boolean" or age < W - 0.05 then
			return age, nil, nil
		end
		if knownAge == nil then
			knownAge = age
		end
		return age, hit, knownAge
	end

	RunService:BindToRenderStep(STEP_RENDER, Enum.RenderPriority.Camera.Value + 1, function(dt)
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
			pending, localStart, kickShown = nil, nil, CFrame.identity
			-- coupé en plein geste : traînée éteinte, plus de phase
			ScytheTrail.set(mount.trail, nil)
			mount.model:SetAttribute(PHASE_ATTRIBUTE, nil)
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
		local serverNow = workspace:GetServerTimeNow()
		-- coup de faux (#150) : armé parti du clic, calé sur le coup publié par le serveur, issue
		local swingAge, swingHit, swingKnown = swingNow(now, serverNow)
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
				serverNow
			),
			swingAge = swingAge,
			swingHit = swingHit,
			swingKnown = swingKnown,
			dazzleAge = nil :: number?,
		}
		local wanted = DeathViewmodelPose.choose({
			pull = pull,
			reaping = holding ~= nil and holding.reap,
			reaching = holding ~= nil and not holding.reap,
			blowAge = info.blowAge,
			strikeAge = info.strikeAge,
			veil = veil,
			swingAge = info.swingAge,
			swingHit = info.swingHit,
		})
		if holding then
			local hold = math.max(holding.prompt.HoldDuration, 1e-3)
			info.progress = math.clamp((now - holding.start) / hold, 0, 1)
		end
		-- Studio : état imposé pour les captures (gestes répétés en boucle)
		local forced, amount, variant = nil, nil, nil
		if studio then
			forced, amount, variant = DeathViewmodelPose.parseDebug(debugValue)
		end
		if forced then
			wanted = forced
			local age = now - debugSetAt
			local loop = DEBUG_LOOP[forced] or (ScytheGesture.duration(variant) + 1)
			if forced == State.Blow then
				info.blowAge = amount or age % loop
			elseif forced == State.Reap then
				info.progress = amount or math.min((age % loop) / DeathViewmodelPose.REAP_TIME, 1)
			elseif forced == State.Strike then
				info.strikeAge = amount or math.min(age % loop, DeathViewmodelPose.STRIKE_TIME - 1e-3)
			elseif forced == State.Swing then
				-- "Swing" : issue inconnue (armé, frappe) ; "SwingHit", "SwingMiss" : issue imposée, connue à la frappe
				info.swingHit, info.swingKnown = variant, nil
				info.swingAge = amount or math.min(age % loop, ScytheGesture.duration(variant) - 1e-3)
			elseif forced == State.Dazzle then
				info.dazzleAge = amount or math.min(age % loop, DeathViewmodelPose.DAZZLE_TIME - 1e-3)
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
				elseif wanted == State.Swing then DeathViewmodelPose.SWING_BLEND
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
		-- écart de la vue (#150) : recul, rotation et tremblement du geste, lissé, posé sur la caméra après celle de Roblox ;
		-- le viewmodel suit la vue écartée (le corps tourne avec elle)
		local gesture = DeathViewmodelPose.gesture(state, info)
		ScytheTrail.set(mount.trail, gesture)
		local phase = if gesture then gesture.phase else nil
		if mount.model:GetAttribute(PHASE_ATTRIBUTE) ~= phase then
			mount.model:SetAttribute(PHASE_ATTRIBUTE, phase)
		end
		-- seul l'écart lissé : le tremblement, rapide, est ajouté après (lissé, il perdait les deux tiers de son ampleur)
		local kick = if gesture then ScytheGesture.viewKick(gesture) else CFrame.identity
		kickShown = kickShown:Lerp(kick, ViewmodelMotion.smoothing(dt, KICK_TAU))
		local offset = kickShown * (if gesture then ScytheGesture.viewShake(gesture, now) else CFrame.identity)
		camera.CFrame = cameraCFrame * offset
		applied = offset
		cameraCFrame = camera.CFrame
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

		-- gaze du voile : l'ourlet suit les doigts de la main gauche (point de prise projeté à l'écran, balancement compris,
		-- comme la main dessinée), seulement quand le geste de la gaze est joué (une frappe en cours passe avant : la
		-- gaze suit alors son minutage seul, revue de code)
		local veilAge = info.veilAge or 0
		local viewport = camera.ViewportSize
		local grip: Vector2? = nil
		if state == State.Reveal or state == State.Veil then
			local screen = ViewmodelMotion.project(
				sway + DeathViewmodelPose.gripPoint(deltas),
				camera.FieldOfView,
				viewport.X / math.max(viewport.Y, 1)
			)
			if screen then
				-- bornée près des bords (main tout près de l'œil : la projection s'emballe), gardée si elle manque
				lastGrip = Vector2.new(
					math.clamp((screen.X + 1) / 2, -0.2, 1.2),
					math.clamp((1 - screen.Y) / 2, GRIP_TOP, GRIP_BOTTOM)
				)
			end
			grip = lastGrip
		else
			lastGrip = nil
		end
		DeathGauzeView.render(mount.gauze, DeathGauze.frame(veil, veilAge, grip), now, info.moving, sway)

		-- voilée : bras un peu assombris, vus à travers la gaze ; révélée : pleins (calé sur le geste, Shared.DeathLook)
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
