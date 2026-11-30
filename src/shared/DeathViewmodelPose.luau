-- Viewmodel de la Mort (#74, refait en #111) : états des bras, des mains et de la faux en première personne, choix
-- de l'état d'après les événements du jeu, pose du rig du corps et rendu selon la lumière. Logique pure, testée en
-- Lune ; le client (Client.DeathViewmodel) lit les événements, monte le modèle et écrit les os.
--
-- Les bras sont ceux du modèle (maillages `Hands` et `Sleeves`, la vraie manche jusqu'au poignet), posés os par os :
-- les poses clés sont des images clés sur le rig, doigts compris (Shared.DeathViewmodelKeys, généré par
-- tools/blender/viewmodel_keys.py). Une pose est une table { [os] = rotation locale } (autour de la tête de l'os,
-- après celle de son parent, axes de la racine) ; `fk` la compose le long du rig en déplacements (repère de la racine
-- du modèle), que le client écrit dans `Bone.Transform`. La faux suit l'os `R_Hand` (elle ne glisse plus dans la
-- main) ; la racine est collée à la caméra (Keys.VIEW : les bras partent des vraies épaules du modèle).
--
-- États : repos (main gauche paume vers le haut, doigts qui bougent lentement ; main droite au milieu du manche, lame
-- levée derrière l'épaule), main tendue (vers l'objet de l'invite), souffle, fauchage et traction de l'âme (la main
-- gauche monte sur le manche, au-dessus de la droite). Les changements d'état sont fondus (BLEND_TIME).
local GameConfig = require(script.Parent.GameConfig)
local Keys = require(script.Parent.DeathViewmodelKeys)
local ViewmodelMotion = require(script.Parent.ViewmodelMotion)

local DeathViewmodelPose = {}

DeathViewmodelPose.State = table.freeze({
	Rest = "Rest", -- flottement lent
	Reach = "Reach", -- préparer un piège, saboter une lampe : main tendue vers la cible, maintenue
	Blow = "Blow", -- souffle : poussée courte de la main gauche
	Reap = "Reap", -- fauchage : la faux se lève, s'abat devant le regard puis remonte (GameConfig.REAP_DURATION)
	Pull = "Pull", -- lutte pour l'âme : les deux mains sur le manche, la lame crochetée tire vers soi
})
local State = DeathViewmodelPose.State

-- Durées (secondes) : geste du souffle, fauchage (celui de l'invite « Faucher »)
DeathViewmodelPose.BLOW_TIME = 0.7
DeathViewmodelPose.REAP_TIME = GameConfig.REAP_DURATION
-- Fondu entre deux états (secondes, Shared.ViewmodelMotion.crossfade) : un changement d'état ne saute jamais
DeathViewmodelPose.BLEND_TIME = 0.35

-- Cadrage du viewmodel : champ de vision de la caméra (CameraRules.FOV_FIRST_PERSON) et rapport largeur / hauteur de
-- référence (capture Studio 1611 x 759) pour les contrôles de cadrage
DeathViewmodelPose.FOV = 80
DeathViewmodelPose.ASPECT = 1611 / 759

-- Rig : os dans l'ordre de la chaîne, repère de la racine dans l'espace de la caméra
DeathViewmodelPose.BONES = Keys.BONES
DeathViewmodelPose.VIEW = Keys.VIEW
DeathViewmodelPose.KEYS = Keys.KEYS
-- dos de la main gauche au repos du modèle (repère de la racine)
DeathViewmodelPose.KEYS_BACK = Keys.LEFT_BACK
local BY_NAME = {}
for _, b in Keys.BONES do
	BY_NAME[b.name] = b
end
DeathViewmodelPose.BONE = BY_NAME

-- Os qui portent la faux et la griffe de la main tendue (bout de l'index gauche)
DeathViewmodelPose.SCYTHE_BONE = "R_Hand"
DeathViewmodelPose.CLAW_BONE = "L_Index3"
-- Os des manches (#111, Shared.SleeveMotion) : posés par le mouvement de la manche, pas par les poses
DeathViewmodelPose.SLEEVES = table.freeze({
	{ side = "R", first = "R_Sleeve1", second = "R_Sleeve2", parent = "R_Forearm" },
	{ side = "L", first = "L_Sleeve1", second = "L_Sleeve2", parent = "L_Forearm" },
})

-- Zones de l'écran interdites aux mains et à la faux dans tous les états (fraction de l'écran, (0 ; 0) en haut à
-- gauche), avec de la marge : panneau du rôle en bas à droite (ombre / lumière, souffle, pièges) et liste des mortels
-- en haut à gauche, quatre mortels compris (Shared.HudLayout)
DeathViewmodelPose.HUD_CLEAR = table.freeze({ x = 0.7, y = 0.8 })
DeathViewmodelPose.TOP_CLEAR = table.freeze({ x = 0.22, y = 0.35 })

-- Repos : la main gauche ouvre et referme lentement les doigts (fondu entre Rest et RestCurl, période en secondes)
DeathViewmodelPose.FINGERS = table.freeze({ period = 4.6, amount = 0.85 })

-- Main tendue vers la cible : le bras gauche (pose Reach) tourne à l'épaule pour amener les griffes le long du regard
-- vers la cible, dans une zone de l'écran (sous le centre, qui garde l'invite lisible), en tremblant à peine
DeathViewmodelPose.REACH = table.freeze({
	minX = -0.5,
	maxX = 0.05,
	minY = -0.62,
	maxY = -0.2,
	maxTurn = math.rad(25), -- radians : rotation de l'épaule au plus, depuis la pose clé
	tremble = 0.004, -- radians
})

-- Fauchage (retour de l'utilisateur) : avancée (0 à 1 sur REAP_TIME) de chaque pose clé ; la main gauche vient sur
-- le manche sous la droite (Reap0, la Mort est droitière), la faux s'arme levée en diagonale haute droite (Reap1),
-- s'abat en diagonale vers le bas à gauche devant le regard, lame vers l'avant (Reap2, en 0,4 s), finit en bas à
-- gauche (Reap3), puis revient (Reap4)
DeathViewmodelPose.REAP_KEYS = table.freeze({
	{ at = 0, pose = "Rest" },
	{ at = 0.15, pose = "Reap0" },
	{ at = 0.5, pose = "Reap1" },
	{ at = 0.6, pose = "Reap2" },
	{ at = 0.72, pose = "Reap3" },
	{ at = 1, pose = "Reap4" },
})

-- Lutte pour l'âme (retour de l'utilisateur) : la main gauche seule, paume vers l'avant, tire l'âme à distance ; la
-- faux reste au repos dans la main droite. De PullFrom (main tendue vers l'âme) à PullTo (ramenée vers soi, doigts
-- refermés) selon la part de l'âme sortie ; la résistance la tire vers PullTug par à-coups irréguliers (cycle de
-- `period` secondes, part `amount`) et la main tremble (bras `tremble`, main `handTremble`, radians)
DeathViewmodelPose.PULL = table.freeze({
	period = 1,
	amount = 0.8,
	tremble = math.rad(1.1),
	handTremble = math.rad(2.5),
})

-- Flottement : le décalage de Shared.ViewmodelMotion.float, vu à `reach` studs de l'épaule, devient une rotation de
-- l'épaule (les deux bras ne montent pas ensemble)
DeathViewmodelPose.FLOAT = table.freeze({ reach = 2, leftPhase = 2.1 })

-- Rendu selon la lumière (part de lumière 0 à 1, fondue en FADE_TIME) : dans l'ombre, bras, manches et faux voilés de
-- noir et à demi transparents (discrets) ; à la lumière, pleins, texture visible.
DeathViewmodelPose.LOOK = table.freeze({
	shadow = { transparency = 0.35, fill = 0.15 },
	light = { transparency = 0, fill = 1 },
})
DeathViewmodelPose.FADE_TIME = 0.3

-- Attribut de debug (Studio seulement), sur le Player : impose un état pour les captures, "Rest", "Reach", "Blow",
-- "Blow:<secondes depuis le souffle>", "Reap:<avancée 0..1>" ou "Pull:<part 0..1>" (sans valeur : geste en boucle) ;
-- nil rend la main aux événements du jeu
DeathViewmodelPose.DEBUG_ATTRIBUTE = "DebugViewmodel"

export type Input = {
	pull: number?, -- lutte en cours : part de l'âme sortie
	reaping: boolean, -- invite « Faucher » tenue
	reaching: boolean, -- autre invite de la Mort tenue (préparer, saboter)
	blowAge: number?, -- secondes depuis le dernier souffle
}

-- Cette méthode permet de choisir l'état du viewmodel lorsque les événements du jeu changent : la lutte passe avant le
-- fauchage, puis le geste du souffle en cours, puis la main tendue ; sinon le repos.
function DeathViewmodelPose.choose(input: Input): string
	if input.pull ~= nil then
		return State.Pull
	end
	if input.reaping then
		return State.Reap
	end
	if input.blowAge ~= nil and input.blowAge >= 0 and input.blowAge < DeathViewmodelPose.BLOW_TIME then
		return State.Blow
	end
	if input.reaching then
		return State.Reach
	end
	return State.Rest
end

-- Cette méthode permet de lire l'attribut de debug lorsqu'il est posé : état imposé et sa valeur (âge du souffle,
-- avancée du fauchage, part de l'âme) ; nil si la valeur n'est pas un état connu.
function DeathViewmodelPose.parseDebug(value: any): (string?, number?)
	if type(value) ~= "string" then
		return nil, nil
	end
	local name, amount = string.match(value, "^(%a+):?([%d%.]*)$")
	if not name or not State[name] then
		return nil, nil
	end
	return State[name], tonumber(amount)
end

export type Pose = { [string]: CFrame }

-- Cette méthode permet de lire une pose clé du rig lorsqu'un état est calculé : { [os] = rotation locale } (les os
-- absents ne tournent pas).
function DeathViewmodelPose.key(name: string): Pose
	local key = Keys.KEYS[name]
	assert(key, "pose clé inconnue : " .. name)
	local out = {}
	for bone, q in key do
		out[bone] = CFrame.new(0, 0, 0, q[1], q[2], q[3], q[4])
	end
	return out
end

-- poses clés lues une fois
local CACHE: { [string]: Pose } = {}
local function cached(name: string): Pose
	local pose = CACHE[name]
	if not pose then
		pose = DeathViewmodelPose.key(name)
		CACHE[name] = pose
	end
	return pose
end

local IDENTITY = CFrame.new()

-- Cette méthode permet de fondre deux poses lorsqu'un geste passe de l'une à l'autre (part `w` de la seconde, rotation
-- sphérique os par os ; un os absent d'une pose y est au repos).
function DeathViewmodelPose.blend(a: Pose, b: Pose, w: number): Pose
	if w <= 0 then
		return table.clone(a)
	elseif w >= 1 then
		return table.clone(b)
	end
	local out = {}
	for bone, q in a do
		out[bone] = q:Lerp(b[bone] or CFrame.identity, w)
	end
	for bone, q in b do
		if not a[bone] then
			out[bone] = IDENTITY:Lerp(q, w)
		end
	end
	return out
end

-- Cette méthode permet de composer une pose le long du rig lorsque le viewmodel est rendu ou contrôlé : déplacement de
-- chaque os (repère de la racine : point de repos -> point posé), parent avant enfant.
function DeathViewmodelPose.fk(pose: Pose): { [string]: CFrame }
	local out = {}
	for _, b in Keys.BONES do
		local q = pose[b.name]
		local parent = if b.parent then out[b.parent] else CFrame.identity
		if q then
			out[b.name] = parent * CFrame.new(b.head) * q * CFrame.new(-b.head)
		else
			out[b.name] = parent
		end
	end
	return out
end

-- Prise de la main gauche sur la faux à sa place dans le modèle (poignet, rotation de L_Hand), recollée à l'exécution
local HOLD = Keys.LEFT_HOLD
local HOLD_ROTATION = CFrame.new(0, 0, 0, HOLD.rotation[1], HOLD.rotation[2], HOLD.rotation[3], HOLD.rotation[4])
DeathViewmodelPose.HOLD_PASSES = 3

-- Cette méthode permet de donner la plus petite rotation qui amène la direction `a` sur `b`.
local function between(a: Vector3, b: Vector3): CFrame
	return ViewmodelMotion.between(a.Unit, b.Unit)
end

-- Cette méthode permet de recoller la main gauche sur le manche lorsque les deux mains tiennent la faux (fauchage,
-- lutte) : IK à deux os du bras gauche (coude dans le plan de la pose clé), main tournée comme sur la faux, part
-- `weight` (0 : pose clé seule) ; entre deux poses clés (ou pendant un fondu), la main ne glisse donc pas sur le
-- manche. Les doigts gardent la forme de la pose clé.
function DeathViewmodelPose.holdLeft(pose: Pose, weight: number)
	if weight <= 0 then
		return
	end
	local up, fo, ha = BY_NAME.L_UpperArm, BY_NAME.L_Forearm, BY_NAME.L_Hand
	local before = { L_UpperArm = pose.L_UpperArm, L_Forearm = pose.L_Forearm, L_Hand = pose.L_Hand }
	local d = DeathViewmodelPose.fk(pose)
	local scythe = d[DeathViewmodelPose.SCYTHE_BONE]
	local target = scythe * HOLD.wrist
	local targetRotation = scythe.Rotation * HOLD_ROTATION
	local sh = up.head
	local l1 = (fo.head - up.head).Magnitude
	local l2 = (ha.head - fo.head).Magnitude
	local aim = target
	for _ = 1, DeathViewmodelPose.HOLD_PASSES do
		local elbowNow = d.L_UpperArm * fo.head
		local reach = aim - sh
		local dist = math.clamp(reach.Magnitude, 1e-3, (l1 + l2) * 0.999)
		local axis = reach.Unit
		local a = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
		local h = math.sqrt(math.max(l1 * l1 - a * a, 0))
		local bend = elbowNow - sh
		bend -= axis * bend:Dot(axis)
		if bend.Magnitude < 1e-4 then
			bend = Vector3.new(0, -1, 0)
		end
		local elbow = sh + axis * a + bend.Unit * h
		pose.L_UpperArm = between(elbowNow - sh, elbow - sh) * (pose.L_UpperArm or CFrame.identity)
		d = DeathViewmodelPose.fk(pose)
		local forearm = d.L_Forearm * ha.head - d.L_Forearm * fo.head
		local rotation = between(forearm, sh + axis * dist - elbow) * d.L_Forearm.Rotation
		pose.L_Forearm = d.L_UpperArm.Rotation:Inverse() * rotation
		d = DeathViewmodelPose.fk(pose)
		pose.L_Hand = d.L_Radius.Rotation:Inverse() * targetRotation
		d = DeathViewmodelPose.fk(pose)
		aim += target - d.L_Hand * ha.head
	end
	if weight < 1 then
		for name, q in before do
			pose[name] = (q or CFrame.identity):Lerp(pose[name], weight)
		end
	end
end

-- Cette méthode permet de tourner un bras entier à l'épaule lorsqu'il flotte ou vise : rotation `turn` (axes de la
-- racine) ajoutée avant la rotation de l'os du bras.
local function turnArm(pose: Pose, side: string, turn: CFrame)
	local name = side .. "_UpperArm"
	pose[name] = turn * (pose[name] or CFrame.identity)
end

-- Cette méthode permet de donner la rotation de l'épaule qui fait flotter un bras lorsque le viewmodel est rendu
-- (Shared.ViewmodelMotion.float vu à FLOAT.reach studs de l'épaule).
local function floatTurn(t: number, phase: number, moving: number): CFrame
	local f = ViewmodelMotion.float(t, phase, moving)
	local p = f.Position / DeathViewmodelPose.FLOAT.reach
	local _, _, roll = f:ToEulerAnglesXYZ()
	return CFrame.Angles(p.Y, -p.X, roll)
end

-- Cette méthode permet de placer un point du rig (repère de la racine) dans l'espace de la caméra.
function DeathViewmodelPose.toCamera(point: Vector3): Vector3
	return Keys.VIEW * point
end

-- Cette méthode permet de donner le bout des griffes gauches (espace caméra) pour des déplacements d'os.
function DeathViewmodelPose.claw(deltas: { [string]: CFrame }): Vector3
	local b = BY_NAME[DeathViewmodelPose.CLAW_BONE]
	return Keys.VIEW * (deltas[b.name] * b.tail)
end

-- Cette méthode permet de tourner le bras gauche de la pose Reach vers la cible (direction en espace caméra) lorsque
-- la Mort tient une invite : les griffes vont le long de la direction de la cible, ramenées dans leur zone de l'écran,
-- en tournant l'épaule de REACH.maxTurn au plus.
function DeathViewmodelPose.aim(pose: Pose, direction: Vector3?, t: number)
	local r = DeathViewmodelPose.REACH
	local shoulder = Keys.VIEW * BY_NAME.L_UpperArm.head
	local claw = DeathViewmodelPose.claw(DeathViewmodelPose.fk(pose))
	local dir = if direction and direction.Magnitude > 1e-3 then direction.Unit else Vector3.new(0, -0.3, -1).Unit
	if dir.Z > -0.2 then
		-- cible de côté ou derrière : la main va droit devant, sous le regard
		dir = Vector3.new(dir.X * 0.3, -0.3, -1).Unit
	end
	local depth = -claw.Z
	local screen = ViewmodelMotion.project(
		dir * depth / math.max(-dir.Z, 1e-3),
		DeathViewmodelPose.FOV,
		DeathViewmodelPose.ASPECT
	) or Vector2.zero
	screen = Vector2.new(math.clamp(screen.X, r.minX, r.maxX), math.clamp(screen.Y, r.minY, r.maxY))
	local wanted = ViewmodelMotion.unproject(screen, depth, DeathViewmodelPose.FOV, DeathViewmodelPose.ASPECT)
	local from, to = (claw - shoulder).Unit, (wanted - shoulder).Unit
	local axis = from:Cross(to)
	local angle = math.min(math.acos(math.clamp(from:Dot(to), -1, 1)), r.maxTurn)
	local turn = if axis.Magnitude > 1e-6 then CFrame.fromAxisAngle(axis.Unit, angle) else CFrame.identity
	local tremble = CFrame.Angles(math.sin(t * 41) * r.tremble, math.sin(t * 53 + 1) * r.tremble, 0)
	turnArm(pose, "L", tremble * turn)
end

-- Cette méthode permet de lire le fauchage à l'avancée `p` lorsque l'état Reap est rendu : fondu lissé entre les deux
-- poses clés qui encadrent `p`.
function DeathViewmodelPose.reap(p: number): Pose
	local keys = DeathViewmodelPose.REAP_KEYS
	if p <= keys[1].at then
		return table.clone(cached(keys[1].pose))
	end
	for k = 2, #keys do
		local key = keys[k]
		if p <= key.at then
			local prev = keys[k - 1]
			local x = ViewmodelMotion.ease((p - prev.at) / (key.at - prev.at))
			return DeathViewmodelPose.blend(cached(prev.pose), cached(key.pose), x)
		end
	end
	return table.clone(cached(keys[#keys].pose))
end

-- Cette méthode permet de donner le recul de la traction à l'instant `t` lorsque la Mort tire l'âme : 0 à 1, cycle
-- lent de PULL.period secondes, sans à-coup.
function DeathViewmodelPose.tug(t: number): number
	return (1 - math.cos(2 * math.pi * t / DeathViewmodelPose.PULL.period)) / 2
end

export type Info = {
	t: number, -- horloge (secondes)
	moving: number, -- 0 à 1, part de la vitesse maximale
	target: Vector3?, -- Reach : direction de la cible, espace caméra
	progress: number?, -- Reap : avancée 0 à 1
	pull: number?, -- Pull : part de l'âme sortie 0 à 1
	blowAge: number?, -- Blow : secondes depuis le souffle
}

-- Cette méthode permet de calculer la pose voulue du rig lorsque le viewmodel est rendu dans un état : poses clés de
-- l'état (fondues selon l'avancée du geste), flottement des bras par-dessus (décalé entre les bras ; pendant la lutte
-- et le fauchage, les deux mains tiennent le manche et flottent ensemble).
function DeathViewmodelPose.pose(state: string, info: Info): Pose
	local pose
	local together = false
	local hold = 0
	if state == State.Reach then
		pose = table.clone(cached("Reach"))
		DeathViewmodelPose.aim(pose, info.target, info.t)
	elseif state == State.Blow then
		pose = DeathViewmodelPose.blend(
			cached("Rest"),
			cached("Blow"),
			ViewmodelMotion.pulse(info.blowAge, DeathViewmodelPose.BLOW_TIME)
		)
	elseif state == State.Reap then
		local p = math.clamp(info.progress or 0, 0, 1)
		pose = DeathViewmodelPose.reap(p)
		together = p > 0.1
		-- la main gauche arrive sur le manche à la première clé du fauchage (Reap0), puis ne le quitte plus
		hold = ViewmodelMotion.ease((p - 0.05) / (DeathViewmodelPose.REAP_KEYS[2].at - 0.05))
	elseif state == State.Pull then
		local pl = DeathViewmodelPose.PULL
		local held = DeathViewmodelPose.blend(
			cached("PullFrom"),
			cached("PullTo"),
			ViewmodelMotion.ease(math.clamp(info.pull or 0, 0, 1))
		)
		-- à-coups de la résistance : la saccade lente, rendue irrégulière par une seconde onde
		local jerk = DeathViewmodelPose.tug(info.t) * (0.75 + 0.25 * math.sin(info.t * 2.7 + 1))
		pose = DeathViewmodelPose.blend(held, cached("PullTug"), pl.amount * jerk)
		-- l'effort fait trembler le bras, et plus encore la main
		local shake = CFrame.Angles(
			math.sin(info.t * 57) * pl.tremble,
			math.sin(info.t * 83 + 2) * pl.tremble,
			math.sin(info.t * 61 + 4) * pl.tremble
		)
		turnArm(pose, "L", shake)
		local hand =
			CFrame.Angles(math.sin(info.t * 71 + 1) * pl.handTremble, 0, math.sin(info.t * 97 + 3) * pl.handTremble)
		pose.L_Hand = (pose.L_Hand or CFrame.identity) * hand
	else
		local f = DeathViewmodelPose.FINGERS
		local w = f.amount * (0.5 - 0.5 * math.cos(2 * math.pi * info.t / f.period))
		pose = DeathViewmodelPose.blend(cached("Rest"), cached("RestCurl"), w)
	end
	turnArm(pose, "R", floatTurn(info.t, 0, info.moving))
	turnArm(pose, "L", floatTurn(info.t, if together then 0 else DeathViewmodelPose.FLOAT.leftPhase, info.moving))
	DeathViewmodelPose.holdLeft(pose, hold)
	return pose
end

-- Cette méthode permet de donner le déplacement de la faux (repère de la racine) lorsque les os sont posés : elle suit
-- la main droite.
function DeathViewmodelPose.scythe(deltas: { [string]: CFrame }): CFrame
	return deltas[DeathViewmodelPose.SCYTHE_BONE]
end

-- Cette méthode permet de donner la transparence des pièces et celle du voile noir lorsque la part de lumière sur la
-- Mort change (0 : ombre, 1 : lumière).
function DeathViewmodelPose.look(light: number): (number, number)
	local k = math.clamp(light, 0, 1)
	local s, l = DeathViewmodelPose.LOOK.shadow, DeathViewmodelPose.LOOK.light
	return s.transparency + (l.transparency - s.transparency) * k, s.fill + (l.fill - s.fill) * k
end

return DeathViewmodelPose
