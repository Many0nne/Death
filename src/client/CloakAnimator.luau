-- Cape vivante de la Mort (#76) : chaque frame, les os de la cape (Bone « Cxx_y » sous la racine du corps de la Mort,
-- Server.DeathBody) prennent la rotation de Shared.CloakMotion : ondulation au repos, traîne quand la Mort glisse.
-- Depuis #111, le pan des manches aussi (os `<côté>_Sleeve1` et `<côté>_Sleeve2`, Shared.SleeveMotion) : mêmes
-- réglages que la manche du viewmodel (Client.DeathViewmodel), la Mort a le même tissu des deux côtés.
-- Voilée / révélée (#142) : pendant une révélation ou un voile (attributs DeathVeil et DeathVeilAt, calés sur l'horloge
-- du serveur), la cape se déploie ou s'enroule (Shared.CloakMotion.shapeRotation) et les bras jouent le geste du
-- viewmodel sur le corps (Shared.DeathLook.veilFrame : poses clés de Shared.DeathViewmodelKeys) : la main gauche
-- rabat la capuche et la faux se dresse, ou la main gauche referme la cape. Les bras passent par les articulations du
-- rig (Motor6D : la faux, soudée à la main droite, suit) et les os qui ne portent pas de pièce (radius, doigts,
-- manches) par Bone.Transform. Coup de faux (#150) : après DeathSwingAt, les bras jouent le geste du viewmodel selon
-- l'issue du coup (DeathSwingHit ; Shared.DeathLook.swingFrame, Shared.ScytheGesture) à la place du geste de voile :
-- armé, frappe, hitstop et essuie, ou dépassement et récupération ; la main gauche reste collée au manche
-- (DeathViewmodelPose.holdLeft), le buste tourne (les bras tournent ensemble autour de l'axe du corps : le reste du
-- corps est soudé à la racine) et la cape se déploie. Éblouie (#150, pour #145) : imposée par le debug seulement.
-- Purement visuel et local : le serveur ne voit pas ces rotations. Rien n'est calculé pour une Mort lointaine ou
-- invisible pour ce joueur (Client.DeathView pose la transparence locale de son corps).
-- Écrit en PreSimulation : l'Animator du Humanoid remet Bone.Transform à zéro à chaque étape d'animation (mesuré :
-- une rotation posée avant PreAnimation est effacée avant PreSimulation), une écriture plus tôt serait perdue.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CloakMotion = require(Shared:WaitForChild("CloakMotion"))
local DeathLook = require(Shared:WaitForChild("DeathLook"))
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local DeathViewmodelPose = require(Shared:WaitForChild("DeathViewmodelPose"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local SleeveMotion = require(Shared:WaitForChild("SleeveMotion"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))
local ScytheAttributes = require(Shared:WaitForChild("ScytheAttributes"))
local ScytheGesture = require(Shared:WaitForChild("ScytheGesture"))
local ViewmodelMotion = require(Shared:WaitForChild("ViewmodelMotion"))

local ScytheTrail = require(script.Parent:WaitForChild("ScytheTrail"))

local LA = LightAttributes

-- Attribut posé par Server.DeathBody sur le corps de la Mort
local BODY_ATTRIBUTE = "DeathBody"
-- Au-delà de cette distance de la caméra (studs), la cape ne s'anime plus
local MAX_DISTANCE = 150
-- Pièces du rig qui portent un os du corps (tools/models/death.manifest.json, bones.body.attach) : une pièce bouge
-- avec son os, par l'articulation qui la relie à sa pièce parente
local ATTACH = {
	UpperTorso = "Spine",
	RightUpperArm = "R_UpperArm",
	RightLowerArm = "R_Forearm",
	RightHand = "R_Hand",
	LeftUpperArm = "L_UpperArm",
	LeftLowerArm = "L_Forearm",
	LeftHand = "L_Hand",
}
-- Pose du modèle (aucun geste) : les poses clés nommées ainsi sont vides
local BIND = "Bind"
-- Fondu du geste quand l'état de voile change (secondes) : un voile lancé juste après la faux dressée part de la faux
-- encore levée, pas de la pose du modèle (revue de code, itération 4)
local STATE_FADE = 0.3
-- Constante de temps du lissage de la torsion du buste (secondes) : un geste annulé ne la fait pas sauter
local TWIST_TAU = 0.06
-- Studio : attribut de debug sur la Mort (Player, ou mannequin d'un bot Mort), posé côté serveur, qui impose un geste
-- du corps : "Swing:<s>", "SwingHit:<s>", "SwingMiss:<s>" (secondes depuis le début du coup) ou "Dazzle:<s>" (sans
-- valeur : geste en boucle) ; nil rend la main au jeu
local DEBUG_ATTRIBUTE = "DebugDeathGesture"
-- Période de répétition d'un geste imposé sans valeur (secondes)
local DEBUG_PAUSE = 0.8

local CloakAnimator = {}

type BoneState = { bone: Bone, chain: number, index: number, rest: CFrame, restInverse: CFrame }
type ArmBone = { bone: Bone, name: string, parent: string?, rest: CFrame, restInverse: CFrame }
type Joint = { motor: Motor6D, from: string, to: string, frame: CFrame, inverse: CFrame }
type CloakState = {
	root: BasePart,
	cloak: BasePart,
	bones: { BoneState },
	arm: { ArmBone },
	joints: { Joint },
	chains: { [string]: any },
	posed: boolean,
	veil: string?, -- état de voile du dernier geste posé (suivi de « +swing » pendant un coup de faux)
	shown: DeathViewmodelPose.Pose?, -- dernière pose du geste (sans les manches)
	fadeFrom: DeathViewmodelPose.Pose?, -- pose de départ du fondu entre deux états
	fadeAt: number, -- début de ce fondu (horloge du client)
	twist: number, -- torsion du buste montrée (radians, lissée)
	swingAt: number?, -- début du coup suivi (DeathSwingAt)
	known: number?, -- âge du coup quand son issue est arrivée
	debugValue: any, -- geste imposé par le debug et instant où il l'a été
	debugAt: number,
	trail: Trail?, -- traînée de la lame pendant la frappe (#150)
}

-- Cette méthode permet de relever les os du corps (bras, mains, manches : ceux de DeathViewmodelPose) et les
-- articulations des bras lorsqu'un corps apparaît, repères de repos dans celui de la racine ; un corps sans ces os
-- (modèle d'avant #111) n'a ni manche vivante ni geste.
local function collectArm(character: Model, root: BasePart): ({ ArmBone }, { Joint }, { [string]: any })
	local arm, joints, chains = {}, {}, {}
	-- deux passes : tout au repos avant de lire les repères (un parent tourné fausserait l'enfant)
	for _, d in character:GetDescendants() do
		local isBone = d:IsA("Bone") and DeathViewmodelPose.BONE[d.Name] ~= nil
		local isJoint = d:IsA("Motor6D") and d.Part0 and d.Part1 and ATTACH[d.Part1.Name] and ATTACH[d.Part0.Name]
		if isBone or isJoint then
			(d :: any).Transform = CFrame.identity
		end
	end
	for _, d in character:GetDescendants() do
		if d:IsA("Bone") and DeathViewmodelPose.BONE[d.Name] then
			local rest = root.CFrame:ToObjectSpace(d.WorldCFrame)
			local parent = d.Parent
			local parentName = nil
			if parent and parent:IsA("Bone") then
				parentName = parent.Name
			elseif parent and ATTACH[parent.Name] then
				parentName = ATTACH[parent.Name]
			end
			table.insert(
				arm,
				{ bone = d, name = d.Name, parent = parentName, rest = rest, restInverse = rest:Inverse() }
			)
		elseif d:IsA("Motor6D") and d.Part0 and d.Part1 and ATTACH[d.Part1.Name] and ATTACH[d.Part0.Name] then
			local frame = root.CFrame:ToObjectSpace(d.Part0.CFrame * d.C0)
			table.insert(joints, {
				motor = d,
				from = ATTACH[d.Part0.Name],
				to = ATTACH[d.Part1.Name],
				frame = frame,
				inverse = frame:Inverse(),
			})
		end
	end
	for k, s in DeathViewmodelPose.SLEEVES do
		local b1, b2 = DeathViewmodelPose.BONE[s.first], DeathViewmodelPose.BONE[s.second]
		if b1 and b2 and character:FindFirstChild(s.first, true) then
			chains[s.side] = SleeveMotion.new(b1.head, b2.head, b2.tail, k * 1.7)
		end
	end
	return arm, joints, chains
end

-- Cette méthode permet de relever les os de la cape d'un corps et leur orientation de repos (repère de la racine)
-- lorsqu'un corps de la Mort apparaît ; nil tant que la racine, la robe ou tous ses os ne sont pas arrivés (le
-- client réessaie à la frame suivante).
local function collect(character: Model): CloakState?
	local root = character:FindFirstChild("HumanoidRootPart")
	-- pièce skinnée : à la racine du corps, comme ses os (tools/rbxm/remount.luau, #101)
	local cloak = character:FindFirstChild("Cloak")
	if not root or not root:IsA("BasePart") or not cloak or not cloak:IsA("BasePart") then
		return nil
	end
	-- deux passes : toutes les rotations à zéro avant de lire les repères de repos (un parent tourné fausserait l'enfant)
	local found = {}
	for _, d in root:GetDescendants() do
		if d:IsA("Bone") then
			d.Transform = CFrame.identity
			local chain, index = CloakMotion.parseBone(d.Name)
			if chain and index then
				table.insert(found, { bone = d, chain = chain, index = index })
			end
		end
	end
	if #found < CloakMotion.CHAINS * CloakMotion.BONES then
		return nil
	end
	local bones = {}
	for _, f in found do
		local rest = root.CFrame:ToObjectSpace(f.bone.WorldCFrame).Rotation
		table.insert(
			bones,
			{ bone = f.bone, chain = f.chain, index = f.index, rest = rest, restInverse = rest:Inverse() }
		)
	end
	local arm, joints, chains = collectArm(character, root)
	return {
		root = root,
		cloak = cloak,
		bones = bones,
		arm = arm,
		joints = joints,
		chains = chains,
		posed = false,
		veil = nil,
		shown = nil,
		fadeFrom = nil,
		fadeAt = 0,
		twist = 0,
		swingAt = nil,
		known = nil,
		debugValue = nil,
		debugAt = 0,
		trail = ScytheTrail.attach(character:FindFirstChild("Scythe")),
	}
end

-- Cette méthode permet de lister les corps de la Mort à animer lorsque la frame commence, avec qui porte leur état de
-- voile : personnages des joueurs (attributs sur le Player) et, en Studio, mannequins des faux joueurs Mort revêtus du
-- modèle (Server.DebugBots, #96 ; attributs sur le mannequin).
local function bodies(): { [Model]: Instance }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and character:GetAttribute(BODY_ATTRIBUTE) == true then
			list[character] = player
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		if mannequin:IsA("Model") and mannequin:GetAttribute(BODY_ATTRIBUTE) == true then
			list[mannequin] = mannequin
		end
	end
	return list
end

-- poses clés du geste lues une fois ; la pose du modèle est vide
local poses: { [string]: DeathViewmodelPose.Pose } = { [BIND] = {} }

-- Cette méthode permet de lire une pose clé du geste lorsqu'il est rendu sur le corps.
local function keyPose(name: string): DeathViewmodelPose.Pose
	local pose = poses[name]
	if not pose then
		pose = DeathViewmodelPose.key(name)
		poses[name] = pose
	end
	return pose
end

-- Cette méthode permet de tourner les os des bras autour de l'axe du corps (tête de Spine, verticale) lorsque le buste
-- tourne : Spine (pièce UpperTorso, immobile) reste en place, les articulations des épaules portent la rotation.
local function twisted(deltas: { [string]: CFrame }, angle: number): { [string]: CFrame }
	if math.abs(angle) < 1e-4 then
		return deltas
	end
	local pivot = DeathViewmodelPose.BONE.Spine.head
	-- un angle Y positif tourne le devant (-Z) vers la gauche : + vers la droite = angle négatif
	local turn = CFrame.new(pivot) * CFrame.Angles(0, -angle, 0) * CFrame.new(-pivot)
	for name, d in deltas do
		if name ~= "Spine" then
			deltas[name] = turn * d
		end
	end
	return deltas
end

-- Cette méthode permet de poser les bras et les manches d'un corps lorsqu'une frame passe : geste de voile ou du coup
-- fondu (`frame`, vide hors transition ; `gesture` : image du coup ou de l'éblouie, prise de la main gauche et torsion),
-- pan des manches qui suit l'avant-bras dans le monde, puis articulations des bras (Motor6D.Transform) et os sans
-- pièce (Bone.Transform).
local function poseArm(
	state: CloakState,
	frame: DeathLook.VeilFrame,
	veil: string?,
	dt: number,
	clock: number,
	gesture: ScytheGesture.Frame?
)
	local active = frame.weight > 0 or frame.from ~= BIND or gesture ~= nil
	local pose = DeathViewmodelPose.blend(keyPose(frame.from), keyPose(frame.to), frame.weight)
	if gesture and gesture.hold > 0 then
		-- la main gauche ne glisse pas sur le manche entre deux poses clés
		DeathViewmodelPose.holdLeft(pose, gesture.hold)
	end
	-- changement d'état : fondu depuis la dernière pose montrée (pas de saut d'une frame à l'autre)
	if veil ~= state.veil then
		state.fadeFrom = if state.veil ~= nil then state.shown else nil
		state.fadeAt = clock
		state.veil = veil
	end
	local fadeFrom = state.fadeFrom
	if fadeFrom then
		local k = (clock - state.fadeAt) / STATE_FADE
		if k < 1 then
			pose = DeathViewmodelPose.blend(fadeFrom, pose, DeathLook.smooth(0, 1, k))
			active = true
		else
			state.fadeFrom = nil
		end
	end
	state.shown = table.clone(pose)
	state.twist += ((if gesture then gesture.twist else 0) - state.twist) * ViewmodelMotion.smoothing(dt, TWIST_TAU)
	if math.abs(state.twist) > 1e-3 then
		active = true
	end
	local rootFrame = state.root.CFrame
	local deltas = twisted(DeathViewmodelPose.fk(pose), state.twist)
	for _, s in DeathViewmodelPose.SLEEVES do
		local chain = state.chains[s.side]
		if chain then
			SleeveMotion.step(chain, dt, rootFrame * deltas[s.parent], clock)
			pose[s.first] = chain.q1
			pose[s.second] = chain.q2
		end
	end
	deltas = twisted(DeathViewmodelPose.fk(pose), state.twist)
	if active or state.posed then
		for _, j in state.joints do
			local from = deltas[j.from] or CFrame.identity
			local to = deltas[j.to] or CFrame.identity
			j.motor.Transform = j.inverse * from:Inverse() * to * j.frame
		end
	end
	state.posed = active
	for _, b in state.arm do
		local d = deltas[b.name]
		if d then
			local parent = if b.parent then deltas[b.parent] else nil
			local relative = if parent then parent:Inverse() * d else d
			b.bone.Transform = b.restInverse * relative * b.rest
		end
	end
end

-- Cette méthode permet de suivre le coup publié par le serveur lorsqu'une frame passe, même corps caché ou lointain :
-- âge du coup, issue et âge où elle est arrivée (revue de code : relevée seulement à vue, elle arrivait en retard).
local function trackSwing(state: CloakState, subject: Instance, now: number): (number?, boolean?)
	local swingAt = subject:GetAttribute(ScytheAttributes.SwingAt)
	if swingAt ~= state.swingAt then
		state.swingAt, state.known = swingAt, nil
	end
	if type(swingAt) ~= "number" then
		return nil, nil
	end
	local age = now - swingAt
	local hit = subject:GetAttribute(ScytheAttributes.SwingHit)
	-- une issue lue pendant l'armé est celle du coup précédent (elle arrive au plus tôt quand la frappe tranche)
	if type(hit) ~= "boolean" or age < ScytheGesture.WINDUP - 0.05 then
		return age, nil
	end
	if state.known == nil then
		state.known = age
	end
	return age, hit
end

-- Cette méthode permet de donner le geste du coup ou de l'éblouie d'un corps lorsqu'une frame passe : imposé par le
-- debug (Studio), sinon le coup publié par le serveur ; nil hors geste.
local function gestureOf(state: CloakState, subject: Instance, now: number, clock: number, studio: boolean)
	if studio then
		local value = subject:GetAttribute(DEBUG_ATTRIBUTE)
		if value ~= state.debugValue then
			state.debugValue, state.debugAt = value, clock
		end
		local forced, amount, hit = DeathViewmodelPose.parseDebug(value)
		if forced == DeathViewmodelPose.State.Dazzle then
			local loop = ScytheGesture.DAZZLE.time + DEBUG_PAUSE
			return DeathLook.dazzleFrame(amount or math.min((clock - state.debugAt) % loop, loop - DEBUG_PAUSE - 1e-3))
		elseif forced == DeathViewmodelPose.State.Swing then
			local length = ScytheGesture.duration(hit)
			local loop = length + DEBUG_PAUSE
			return DeathLook.swingFrame(amount or math.min((clock - state.debugAt) % loop, length - 1e-3), hit)
		end
	end
	local age, hit = trackSwing(state, subject, now)
	return DeathLook.swingFrame(age, hit, state.known)
end

-- Cette méthode permet de démarrer l'animation des capes lorsque le client se lance.
function CloakAnimator.start()
	local states: { [Model]: CloakState } = {}
	local clock = 0
	local studio = RunService:IsStudio()

	RunService.PreSimulation:Connect(function(dt)
		clock += dt
		local camera = workspace.CurrentCamera
		local now = workspace:GetServerTimeNow()
		local seen = {}
		for character, subject in bodies() do
			seen[character] = true
			local state = states[character] or collect(character)
			states[character] = state
			if state then
				local far = camera and (camera.CFrame.Position - state.root.Position).Magnitude > MAX_DISTANCE
				local hidden = state.cloak.LocalTransparencyModifier >= 1
				if not far and not hidden then
					local veil = subject:GetAttribute(LA.Veil)
					local age = DeathRules.veilAge(
						veil,
						subject:GetAttribute(LA.VeilAt),
						subject:GetAttribute(LA.VeilHold),
						now
					)
					local frame = DeathLook.veilFrame(veil, age)
					-- coup de faux et éblouie (#150) : le geste passe avant celui du voile, le temps du geste ; la cape se
					-- déploie avec lui
					local gesture = gestureOf(state, subject, now, clock, studio)
					if gesture and not state.trail then
						-- lame pas encore arrivée quand le corps a été relevé : nouvelle tentative
						state.trail = ScytheTrail.attach(character:FindFirstChild("Scythe"))
					end
					ScytheTrail.set(state.trail, gesture)
					local gestureKey = veil
					if gesture then
						frame = table.clone(frame)
						frame.from, frame.to, frame.weight = gesture.from, gesture.to, gesture.weight
						frame.flare = math.max(frame.flare, gesture.flare)
						gestureKey = tostring(veil)
							.. "+"
							.. (if gesture.phase == ScytheGesture.Phase.Dazzle then "dazzle" else "swing")
					end
					local velocity = state.root.CFrame:VectorToObjectSpace(state.root.AssemblyLinearVelocity)
					for _, b in state.bones do
						local rotation = CloakMotion.shapeRotation(b.chain, frame.flare, frame.wrap)
							* CloakMotion.boneRotation(clock, b.chain, b.index, velocity)
						b.bone.Transform = b.restInverse * rotation * b.rest
					end
					-- bras (geste de voile) et manches : le pan suit l'avant-bras dans le monde
					poseArm(state, frame, gestureKey, dt, clock, gesture)
				else
					-- caché ou lointain : l'issue du coup reste relevée à son arrivée
					trackSwing(state, subject, now)
					if state.posed then
						ScytheTrail.set(state.trail, nil)
						-- sorti de la vue en plein geste : bras rendus au repos (ils ne restent pas figés)
						for _, j in state.joints do
							j.motor.Transform = CFrame.identity
						end
						for _, b in state.arm do
							b.bone.Transform = CFrame.identity
						end
						state.posed = false
						state.veil, state.shown, state.fadeFrom = nil, nil, nil
						state.twist = 0
					end
				end
			end
		end
		for character in states do
			if not seen[character] then
				states[character] = nil
			end
		end
	end)
end

return CloakAnimator
