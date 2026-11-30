-- Cape vivante de la Mort (#76) : chaque frame, les os de la cape (Bone « Cxx_y » sous la racine du corps de la Mort,
-- Server.DeathBody) prennent la rotation de Shared.CloakMotion : ondulation au repos, traîne quand la Mort glisse.
-- Depuis #111, le pan des manches aussi (os `<côté>_Sleeve1` et `<côté>_Sleeve2`, Shared.SleeveMotion) : mêmes
-- réglages que la manche du viewmodel (Client.DeathViewmodel), la Mort a le même tissu des deux côtés.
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
local DeathViewmodelPose = require(Shared:WaitForChild("DeathViewmodelPose"))
local SleeveMotion = require(Shared:WaitForChild("SleeveMotion"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))

-- Attribut posé par Server.DeathBody sur le corps de la Mort
local BODY_ATTRIBUTE = "DeathBody"
-- Au-delà de cette distance de la caméra (studs), la cape ne s'anime plus
local MAX_DISTANCE = 150

local CloakAnimator = {}

type BoneState = { bone: Bone, chain: number, index: number, rest: CFrame, restInverse: CFrame }
type SleeveState = {
	first: Bone,
	second: Bone,
	rest1: CFrame,
	rest2: CFrame,
	head1: Vector3,
	head2: Vector3,
	chain: any,
}
type CloakState = { root: BasePart, cloak: BasePart, bones: { BoneState }, sleeves: { SleeveState } }

-- Cette méthode permet de relever les os des manches d'un corps (repère de repos dans celui de la racine) lorsqu'il
-- apparaît ; un corps sans os de manche (modèle d'avant #111) n'en a pas.
local function collectSleeves(character: Model, root: BasePart): { SleeveState }
	local out = {}
	for k, s in DeathViewmodelPose.SLEEVES do
		local first = character:FindFirstChild(s.first, true)
		local second = character:FindFirstChild(s.second, true)
		local b1, b2 = DeathViewmodelPose.BONE[s.first], DeathViewmodelPose.BONE[s.second]
		if first and first:IsA("Bone") and second and second:IsA("Bone") and b1 and b2 then
			first.Transform = CFrame.identity
			second.Transform = CFrame.identity
			table.insert(out, {
				first = first,
				second = second,
				rest1 = root.CFrame:ToObjectSpace(first.WorldCFrame),
				rest2 = root.CFrame:ToObjectSpace(second.WorldCFrame),
				head1 = b1.head,
				head2 = b2.head,
				chain = SleeveMotion.new(b1.head, b2.head, b2.tail, k * 1.7),
			})
		end
	end
	return out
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
	return { root = root, cloak = cloak, bones = bones, sleeves = collectSleeves(character, root) }
end

-- Cette méthode permet de lister les corps de la Mort à animer lorsque la frame commence : personnages des joueurs
-- et, en Studio, mannequins des faux joueurs Mort revêtus du modèle (Server.DebugBots, #96).
local function bodies(): { Model }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and character:GetAttribute(BODY_ATTRIBUTE) == true then
			table.insert(list, character)
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		if mannequin:IsA("Model") and mannequin:GetAttribute(BODY_ATTRIBUTE) == true then
			table.insert(list, mannequin)
		end
	end
	return list
end

-- Cette méthode permet de démarrer l'animation des capes lorsque le client se lance.
function CloakAnimator.start()
	local states: { [Model]: CloakState } = {}
	local clock = 0

	RunService.PreSimulation:Connect(function(dt)
		clock += dt
		local camera = workspace.CurrentCamera
		local seen = {}
		for _, character in bodies() do
			seen[character] = true
			local state = states[character] or collect(character)
			states[character] = state
			if state then
				local far = camera and (camera.CFrame.Position - state.root.Position).Magnitude > MAX_DISTANCE
				local hidden = state.cloak.LocalTransparencyModifier >= 1
				if not far and not hidden then
					local velocity = state.root.CFrame:VectorToObjectSpace(state.root.AssemblyLinearVelocity)
					for _, b in state.bones do
						local rotation = CloakMotion.boneRotation(clock, b.chain, b.index, velocity)
						b.bone.Transform = b.restInverse * rotation * b.rest
					end
					-- manches : le pan suit le corps dans le monde (bras immobiles sur le corps porté)
					for _, sl in state.sleeves do
						SleeveMotion.step(sl.chain, dt, state.root.CFrame, clock)
						local d1 = CFrame.new(sl.head1) * sl.chain.q1 * CFrame.new(-sl.head1)
						local d2 = CFrame.new(sl.head2) * sl.chain.q2 * CFrame.new(-sl.head2)
						sl.first.Transform = sl.rest1:Inverse() * d1 * sl.rest1
						sl.second.Transform = sl.rest2:Inverse() * d2 * sl.rest2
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
