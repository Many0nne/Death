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
-- États : repos (main gauche paume vers la caméra, doigts qui bougent lentement ; main droite au bas du manche, lame
-- hors du cadre), main tendue (l'index vise le point regardé), souffle, fauchage (la main gauche vient sur le manche
-- sous la droite, la faux s'arme pendant l'invite), frappe (à la fin de l'invite, la faux s'abat d'un coup, en temps
-- réel) et traction de l'âme (la main gauche seule) ; révélation et voile (#142, calés sur l'état de voile publié par
-- le serveur : la main gauche saisit l'ourlet de la gaze qui couvre le visage, le soulève et le rejette par-dessus la
-- tête, puis la faux se dresse ; la main gauche reprend la gaze au-dessus de la tête et la ramène sur le visage,
-- Shared.DeathGauze) ; coup de faux (#150, chronologie de Shared.ScytheGesture : armé par-dessus l'épaule, frappe en
-- diagonale, puis hitstop et essuie au touché, dépassement et récupération au raté) et éblouie (#150, pour #145 :
-- l'avant-bras gauche devant les yeux). Les changements d'état sont fondus (BLEND_TIME, STRIKE_BLEND, SWING_BLEND).
local DeathRules = require(script.Parent.DeathRules)
local GameConfig = require(script.Parent.GameConfig)
local Scythe = require(script.Parent.Scythe)
local Keys = require(script.Parent.DeathViewmodelKeys)
local ScytheGesture = require(script.Parent.ScytheGesture)
local ViewmodelMotion = require(script.Parent.ViewmodelMotion)

local DeathViewmodelPose = {}

DeathViewmodelPose.State = table.freeze({
	Rest = "Rest", -- flottement lent
	Reach = "Reach", -- préparer un piège, saboter une lampe : main tendue vers la cible, maintenue
	Blow = "Blow", -- souffle : poussée courte de la main gauche
	Reap = "Reap", -- fauchage : la faux se lève et s'arme pendant l'invite (GameConfig.REAP_DURATION)
	Strike = "Strike", -- frappe : fauchage accompli, la faux s'abat d'un coup puis revient (STRIKE_TIME)
	Pull = "Pull", -- lutte pour l'âme : les deux mains sur le manche, la lame crochetée tire vers soi
	Reveal = "Reveal", -- se révèle (#142) : la main gauche soulève la gaze et la rejette en arrière, la faux se dresse
	Raise = "Raise", -- faux dressée (#142, itération 4) : la main gauche rejoint le manche, la faux se met en garde
	Veil = "Veil", -- se voile (#142) : la main gauche reprend la gaze au-dessus de la tête et la ramène sur le visage
	-- coup de faux (#150) : armé, frappe, puis essuie (touché) ou dépassement et récupération (raté), calés sur le début
	-- du coup publié par le serveur (DeathSwingAt) et son issue (DeathSwingHit) ; Shared.ScytheGesture
	Swing = "Swing",
	-- éblouie (#150, pour #145) : l'avant-bras gauche levé devant les yeux, la faux baissée (ScytheGesture.dazzle)
	Dazzle = "Dazzle",
})
local State = DeathViewmodelPose.State

-- Durées (secondes) : geste du souffle, fauchage (celui de l'invite « Faucher »)
DeathViewmodelPose.BLOW_TIME = 0.7
DeathViewmodelPose.REAP_TIME = GameConfig.REAP_DURATION
-- Révélation et voile (#142, itération 2) : poses clés aux instants (secondes depuis le début de la transition,
-- DeathRules.REVEAL_TIME et VEIL_TIME), fondues en douceur de l'une à l'autre, calées sur la gaze (Shared.DeathGauze).
-- Révélation : la main gauche saisit l'ourlet en bas du cadre (GauzeLow), le soulève jusqu'au front (GauzeHigh) et le
-- lance par-dessus la tête (la gaze sort seule par le haut, Shared.DeathGauze), puis s'ouvre sur le côté pendant que
-- la faux se dresse (ScytheRaise), tenue jusqu'à la fin ; l'état révélé repart au repos par un fondu. Voile : la main
-- gauche monte en haut du cadre (GauzeHigh), y rattrape l'ourlet qui retombe de derrière la tête, le ramène sur le
-- visage (GauzeLow), le lâche et revient au repos.
DeathViewmodelPose.REVEAL_KEYS = table.freeze({
	{ at = 0, pose = "Rest" },
	{ at = 0.3, pose = "GauzeLow" },
	{ at = 0.6, pose = "GauzeHigh" },
	{ at = 0.68, pose = "GauzeHigh" },
	{ at = 1.05, pose = "ScytheRaise" },
})
DeathViewmodelPose.VEIL_KEYS = table.freeze({
	{ at = 0, pose = "Rest" },
	{ at = 0.6, pose = "GauzeHigh" },
	{ at = 0.7, pose = "GauzeHigh" },
	{ at = 1.28, pose = "GauzeLow" },
	{ at = 1.85, pose = "Rest" },
})
-- Faux dressée (itération 4, DeathRules.RAISE_TIME) : la faux dressée de la révélation (ScytheRaise), la main gauche
-- vient sur le manche (Reap0), puis la faux se met en garde, armée haut à droite (Reap1), et se tend en tremblant :
-- la menace visible avant le premier coup. Révélée, elle repart au repos par un fondu.
DeathViewmodelPose.RAISE_KEYS = table.freeze({
	{ at = 0, pose = "ScytheRaise" },
	{ at = 0.3, pose = "Reap0" },
	{ at = 0.62, pose = "Reap1" },
})
DeathViewmodelPose.REVEAL_TIME = DeathRules.REVEAL_TIME
DeathViewmodelPose.RAISE_TIME = DeathRules.RAISE_TIME
DeathViewmodelPose.VEIL_TIME = DeathRules.VEIL_TIME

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

-- Main tendue (retour de l'utilisateur, itération 3) : l'index vise comme un curseur le point regardé, au centre de
-- l'écran à `aimDistance` studs (vers l'horizon), et non plus l'objet de l'invite ; la pose Reach le vise déjà
-- (tools/blender/viewmodel_keys.py, même distance), l'épaule rattrape le flottement (maxTurn au plus), en tremblant à
-- peine
DeathViewmodelPose.REACH = table.freeze({
	aimDistance = 30, -- studs
	maxTurn = math.rad(10), -- radians : rotation de l'épaule au plus, depuis la pose clé
	tremble = 0.004, -- radians
})

-- Fauchage pendant le maintien de l'invite (avancée 0 à 1 sur REAP_TIME) : la main gauche vient sur le manche sous la
-- droite (Reap0, la Mort est droitière), puis la faux s'arme levée en diagonale haute droite (Reap1) et y reste
-- tendue jusqu'à la fin de l'invite (l'épaule droite recule encore de `tension` radians, qui tremble de `tremble`)
DeathViewmodelPose.REAP_KEYS = table.freeze({
	{ at = 0, pose = "Rest" },
	{ at = 0.15, pose = "Reap0" },
	{ at = 0.55, pose = "Reap1" },
})
DeathViewmodelPose.REAP_TENSION = table.freeze({ tension = math.rad(4), tremble = math.rad(0.35) })

-- Frappe (retour de l'utilisateur, itération 3) : à la fin de l'invite, la faux armée s'abat d'un seul coup, en temps
-- réel (plus étiré par l'avancée de l'invite) : un seul fondu Reap1 -> Reap2 (bas gauche, sans clé au milieu), qui
-- accélère (ease-in) jusqu'à `reach` du chemin en `descent` secondes, un suivi qui freine jusqu'au bout du chemin en
-- `follow`, une tenue `hold`, puis le retour au repos en `back`. Découpage repris des coups de couteau de CSGO_surf_combat
-- (Ka-Bar 1P : frappe de 0,17 à 0,2 s, pas d'arrêt dans le geste, retour long).
DeathViewmodelPose.STRIKE = table.freeze({ descent = 0.2, reach = 0.88, follow = 0.12, hold = 0.1, back = 0.45 })
DeathViewmodelPose.STRIKE_TIME = DeathViewmodelPose.STRIKE.descent
	+ DeathViewmodelPose.STRIKE.follow
	+ DeathViewmodelPose.STRIKE.hold
	+ DeathViewmodelPose.STRIKE.back
-- Fondu vers la frappe (secondes) : presque nul, sinon le fondu amollit la descente
DeathViewmodelPose.STRIKE_BLEND = 0.04

-- Coup de faux (#150) : chronologie de Shared.ScytheGesture (armé en Scythe.WINDUP, fin du geste à HIT_TIME touché,
-- MISS_TIME raté) ; fondu court vers l'armé, qui ne dure que 0,4 s. Tremblement des bras au hitstop (radians au plus).
DeathViewmodelPose.SWING_WINDUP = Scythe.WINDUP
DeathViewmodelPose.SWING_BLEND = 0.08
DeathViewmodelPose.HITSTOP_TREMBLE = math.rad(1.2)
DeathViewmodelPose.DAZZLE_TIME = ScytheGesture.DAZZLE.time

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

-- Rendu selon le voile (#142, part révélée 0 à 1, calée sur le geste) : voilée, bras et faux un peu assombris (ils sont
-- vus à travers la gaze, qui les voile déjà : à demi transparents derrière elle, ils se perdaient) ; révélée, pleins.
DeathViewmodelPose.LOOK = table.freeze({
	veiled = { transparency = 0, fill = 0.65 },
	revealed = { transparency = 0, fill = 1 },
})
DeathViewmodelPose.FADE_TIME = 0.3

-- Attribut de debug (Studio seulement), sur le Player : impose un état pour les captures, "Rest", "Reach", "Blow",
-- "Blow:<secondes depuis le souffle>", "Reap:<avancée 0..1>",
-- "Strike:<secondes depuis la fin de l'invite>", "Pull:<part 0..1>", "Reveal:<secondes>", "Raise:<secondes>",
-- "Veil:<secondes>", "Swing:<secondes depuis le début du coup>" (issue inconnue : armé et frappe), "SwingHit:<s>"
-- (touché : hitstop et essuie), "SwingMiss:<s>" (raté : dépassement et récupération) ou "Dazzle:<s>" (éblouie) ; sans
-- valeur : geste en boucle ; nil rend la main aux événements du jeu
DeathViewmodelPose.DEBUG_ATTRIBUTE = "DebugViewmodel"

export type Input = {
	pull: number?, -- lutte en cours : part de l'âme sortie
	reaping: boolean, -- invite « Faucher » tenue
	reaching: boolean, -- autre invite de la Mort tenue (préparer, saboter)
	blowAge: number?, -- secondes depuis le dernier souffle
	strikeAge: number?, -- secondes depuis la fin d'un fauchage (invite accomplie)
	veil: string?, -- état de voile de la Mort (DeathRules.Veil, attribut DeathVeil)
	swingAge: number?, -- secondes depuis le début du dernier coup de faux (#144, attribut DeathSwingAt)
	swingHit: boolean?, -- issue du coup (attribut DeathSwingHit), nil tant qu'elle n'est pas connue
	dazzleAge: number?, -- secondes depuis le début de l'éblouissement (#150, pour #145)
}

-- Cette méthode permet de savoir si une frappe est en cours lorsque son âge est connu.
local function striking(age: number?): boolean
	return age ~= nil and age >= 0 and age < DeathViewmodelPose.STRIKE_TIME
end

-- Cette méthode permet de choisir l'état du viewmodel lorsque les événements du jeu changent : une frappe en cours se
-- joue en entier (même si la lutte commence), puis l'éblouissement, puis un coup de faux, joué en entier selon son
-- issue (#150), puis une révélation ou un voile en cours (#142), puis la lutte passe avant le fauchage, puis le geste
-- du souffle en cours, puis la main tendue ; sinon le repos.
function DeathViewmodelPose.choose(input: Input): string
	if striking(input.strikeAge) then
		return State.Strike
	end
	local dazzle = input.dazzleAge
	if dazzle ~= nil and dazzle >= 0 and dazzle < DeathViewmodelPose.DAZZLE_TIME then
		return State.Dazzle
	end
	local swing = input.swingAge
	if swing ~= nil and swing >= 0 and swing < ScytheGesture.duration(input.swingHit) then
		return State.Swing
	end
	if input.veil == DeathRules.Veil.Revealing then
		return State.Reveal
	elseif input.veil == DeathRules.Veil.Raised then
		return State.Raise
	elseif input.veil == DeathRules.Veil.Veiling then
		return State.Veil
	end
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

-- Variantes du coup de faux imposées par le debug : issue du coup (touché, raté)
local DEBUG_SWING = { SwingHit = true, SwingMiss = false }

-- Cette méthode permet de lire l'attribut de debug lorsqu'il est posé : état imposé, sa valeur (âge du souffle,
-- avancée du fauchage, part de l'âme, âge du coup) et l'issue imposée d'un coup de faux (SwingHit, SwingMiss) ; nil si
-- la valeur n'est pas un état connu.
function DeathViewmodelPose.parseDebug(value: any): (string?, number?, boolean?)
	if type(value) ~= "string" then
		return nil, nil, nil
	end
	local name, amount = string.match(value, "^(%a+):?([%d%.]*)$")
	if name and DEBUG_SWING[name] ~= nil then
		return State.Swing, tonumber(amount), DEBUG_SWING[name]
	end
	if not name or not State[name] then
		return nil, nil, nil
	end
	return State[name], tonumber(amount), nil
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
DeathViewmodelPose.HOLD_WRIST = HOLD.wrist
DeathViewmodelPose.HOLD_ROTATION = HOLD_ROTATION

-- Cette méthode permet de donner la plus petite rotation qui amène la direction `a` sur `b`.
local function between(a: Vector3, b: Vector3): CFrame
	return ViewmodelMotion.between(a.Unit, b.Unit)
end

-- Cette méthode permet de recoller la main gauche sur le manche lorsque les deux mains tiennent la faux (fauchage,
-- lutte) : IK à deux os du bras gauche (coude dans le plan de la pose clé), main tournée comme sur la faux, part
-- `weight` (0 : pose clé seule) ; entre deux poses clés (ou pendant un fondu), la main ne glisse donc pas sur le
-- manche. Les doigts gardent la forme de la pose clé.
function DeathViewmodelPose.holdLeft(pose: Pose, weight: number)
	DeathViewmodelPose.holdLeftAt(pose, weight, HOLD.wrist, HOLD_ROTATION)
end

-- Cette méthode permet de recoller la main gauche sur la faux à une prise donnée (poignet et rotation de L_Hand dans le
-- repère de la faux à sa place dans le modèle) lorsqu'elle glisse le long de la faux (#150, essuie vu des mortels).
function DeathViewmodelPose.holdLeftAt(pose: Pose, weight: number, wrist: Vector3, handRotation: CFrame)
	if weight <= 0 then
		return
	end
	local up, fo, ha = BY_NAME.L_UpperArm, BY_NAME.L_Forearm, BY_NAME.L_Hand
	local before = { L_UpperArm = pose.L_UpperArm, L_Forearm = pose.L_Forearm, L_Hand = pose.L_Hand }
	local d = DeathViewmodelPose.fk(pose)
	local scythe = d[DeathViewmodelPose.SCYTHE_BONE]
	local target = scythe * wrist
	local targetRotation = scythe.Rotation * handRotation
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

-- Cette méthode permet de donner l'index gauche posé (base : tête de L_Index1, bout : queue de L_Index3, espace
-- caméra) lorsque sa visée est mesurée ou corrigée.
function DeathViewmodelPose.index(deltas: { [string]: CFrame }): (Vector3, Vector3)
	local base, tip = BY_NAME.L_Index1, BY_NAME.L_Index3
	return Keys.VIEW * (deltas.L_Index1 * base.head), Keys.VIEW * (deltas.L_Index3 * tip.tail)
end

-- Cette méthode permet de donner le point regardé (espace caméra) que vise l'index de la main tendue.
function DeathViewmodelPose.aimPoint(): Vector3
	return Vector3.new(0, 0, -DeathViewmodelPose.REACH.aimDistance)
end

-- Cette méthode permet de tourner le bras gauche de la pose Reach lorsque la Mort tient une invite : l'axe de l'index
-- revient sur le point regardé (centre de l'écran, vers l'horizon) si le flottement l'en a écarté, en tournant
-- l'épaule de REACH.maxTurn au plus, avec un tremblement à peine visible.
function DeathViewmodelPose.aim(pose: Pose, t: number)
	local r = DeathViewmodelPose.REACH
	local target = DeathViewmodelPose.aimPoint()
	-- deux passes (l'épaule déplace aussi la base de l'index), maxTurn au plus en tout
	local budget = r.maxTurn
	for _ = 1, 2 do
		local base, tip = DeathViewmodelPose.index(DeathViewmodelPose.fk(pose))
		local from, to = (tip - base).Unit, (target - base).Unit
		local axis = from:Cross(to)
		local angle = math.min(math.acos(math.clamp(from:Dot(to), -1, 1)), budget)
		budget -= angle
		if axis.Magnitude > 1e-6 and angle > 0 then
			-- rotation en espace caméra, ramenée aux axes de la racine (épaule)
			local turn = Keys.VIEW.Rotation:Inverse() * CFrame.fromAxisAngle(axis.Unit, angle) * Keys.VIEW.Rotation
			turnArm(pose, "L", turn)
		end
	end
	local tremble = CFrame.Angles(math.sin(t * 41) * r.tremble, math.sin(t * 53 + 1) * r.tremble, 0)
	turnArm(pose, "L", tremble)
end

-- Cette méthode permet de lire un geste en poses clés horodatées à l'instant `age` (secondes) lorsque la révélation ou
-- le voile est rendu : fondu lissé entre les deux poses clés qui l'encadrent, puis la dernière tenue.
function DeathViewmodelPose.keyed(keys, age: number): Pose
	if age <= keys[1].at then
		return table.clone(cached(keys[1].pose))
	end
	for k = 2, #keys do
		local key = keys[k]
		if age <= key.at then
			local prev = keys[k - 1]
			local x = ViewmodelMotion.ease((age - prev.at) / (key.at - prev.at))
			return DeathViewmodelPose.blend(cached(prev.pose), cached(key.pose), x)
		end
	end
	return table.clone(cached(keys[#keys].pose))
end

-- Cette méthode permet de donner le point de prise de la main gauche dans l'espace de la caméra (milieu du majeur, là
-- où les doigts replient le tissu) lorsque la gaze suit la main qui la tient (Shared.DeathGauze).
function DeathViewmodelPose.gripPoint(deltas: { [string]: CFrame }): Vector3
	local b = BY_NAME.L_Middle2
	return Keys.VIEW * (deltas.L_Middle2 * b.head)
end

-- Cette méthode permet de lire le fauchage à l'avancée `p` de l'invite lorsque l'état Reap est rendu : fondu lissé
-- entre les deux poses clés qui encadrent `p`, puis la faux armée tenue (Reap1).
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

-- Cette méthode permet de donner la tension de l'armé (0 à 1) à l'avancée `p` de l'invite : elle monte une fois la
-- faux armée (Reap1) et reste pleine jusqu'à la fin de l'invite.
function DeathViewmodelPose.tension(p: number): number
	local armed = DeathViewmodelPose.REAP_KEYS[#DeathViewmodelPose.REAP_KEYS].at
	return ViewmodelMotion.ease(math.clamp((p - armed) / (1 - armed), 0, 1))
end

-- Cette méthode permet de donner la part du chemin de la frappe (0 : armé Reap1, 1 : bas gauche Reap2) et la part de
-- retour au repos (0 à 1) lorsque la frappe a `age` secondes : ease-in sur la descente, freinage sur le suivi.
function DeathViewmodelPose.strikePath(age: number): (number, number)
	local s = DeathViewmodelPose.STRIKE
	if age <= 0 then
		return 0, 0
	elseif age < s.descent then
		local u = age / s.descent
		return s.reach * u * u, 0
	end
	local a = age - s.descent
	if a < s.follow then
		local u = a / s.follow
		return s.reach + (1 - s.reach) * (1 - (1 - u) * (1 - u)), 0
	end
	a -= s.follow + s.hold
	return 1, ViewmodelMotion.ease(math.clamp(a / s.back, 0, 1))
end

-- Cette méthode permet de tendre l'armé lorsque la faux est levée : l'épaule droite recule encore (part `k` de
-- REAP_TENSION.tension), en tremblant à peine ; la main gauche suit par holdLeft.
local function tense(pose: Pose, k: number, t: number)
	if k <= 0 then
		return
	end
	local r = DeathViewmodelPose.REAP_TENSION
	local shake = math.sin(t * 47) * r.tremble + math.sin(t * 29 + 1) * r.tremble * 0.5
	-- autour de l'axe X de la racine, un angle positif fait passer le haut vers l'arrière (+Z)
	turnArm(pose, "R", CFrame.Angles((r.tension + shake) * k, 0, 0))
end

-- Cette méthode permet de donner le recul de la traction à l'instant `t` lorsque la Mort tire l'âme : 0 à 1, cycle
-- lent de PULL.period secondes, sans à-coup.
function DeathViewmodelPose.tug(t: number): number
	return (1 - math.cos(2 * math.pi * t / DeathViewmodelPose.PULL.period)) / 2
end

export type Info = {
	t: number, -- horloge (secondes)
	moving: number, -- 0 à 1, part de la vitesse maximale
	progress: number?, -- Reap : avancée 0 à 1
	pull: number?, -- Pull : part de l'âme sortie 0 à 1
	blowAge: number?, -- Blow : secondes depuis le souffle
	strikeAge: number?, -- Strike : secondes depuis la fin de l'invite
	veilAge: number?, -- Reveal, Raise, Veil : secondes depuis le début de la transition
	swingAge: number?, -- Swing : secondes depuis le début du coup de faux
	swingHit: boolean?, -- Swing : issue du coup (nil : pas encore connue)
	swingKnown: number?, -- Swing : âge du coup quand son issue est arrivée (défaut : à la frappe)
	dazzleAge: number?, -- Dazzle : secondes depuis le début de l'éblouissement
}

-- Cette méthode permet de donner l'image du geste du coup de faux ou de l'éblouissement (Shared.ScytheGesture) lorsque
-- l'état les joue (vue, torsion, prise) ; nil pour les autres états.
function DeathViewmodelPose.gesture(state: string, info: Info): ScytheGesture.Frame?
	if state == State.Swing then
		return ScytheGesture.swing(info.swingAge or 0, info.swingHit, info.swingKnown)
	elseif state == State.Dazzle then
		return ScytheGesture.dazzle(info.dazzleAge or 0)
	end
	return nil
end

-- Cette méthode permet de poser la frappe `age` secondes après son départ lorsque la faux armée s'abat (fauchage
-- accompli, ou coup de faux au bout de l'armé) : pose, bras qui flottent ensemble, part de la prise de la main gauche.
local function strikePose(age: number, t: number): (Pose, boolean, number)
	local path, back = DeathViewmodelPose.strikePath(age)
	local struck = DeathViewmodelPose.blend(cached("Reap1"), cached("Reap2"), path)
	-- la tension de l'armé se relâche le long du coup (relâchée d'un coup, elle cassait la trajectoire)
	tense(struck, 1 - path, t)
	-- les deux bras flottent ensemble jusqu'au bout (le fondu vers le repos reprend le décalage du bras gauche)
	return DeathViewmodelPose.blend(struck, cached("Rest"), back), true, 1 - back
end

-- Cette méthode permet de calculer la pose voulue du rig lorsque le viewmodel est rendu dans un état : poses clés de
-- l'état (fondues selon l'avancée du geste), flottement des bras par-dessus (décalé entre les bras ; pendant la lutte
-- et le fauchage, les deux mains tiennent le manche et flottent ensemble).
function DeathViewmodelPose.pose(state: string, info: Info): Pose
	local pose
	local together = false
	local hold = 0
	local aimed = false
	if state == State.Reach then
		pose = table.clone(cached("Reach"))
		aimed = true
	elseif state == State.Strike then
		pose, together, hold = strikePose(info.strikeAge or 0, info.t)
	elseif state == State.Swing or state == State.Dazzle then
		-- coup de faux et éblouie (#150) : poses clés de la chronologie, tension de l'armé, tremblement du hitstop
		local frame = DeathViewmodelPose.gesture(state, info) :: ScytheGesture.Frame
		pose = DeathViewmodelPose.blend(cached(frame.from), cached(frame.to), frame.weight)
		tense(pose, frame.tension, info.t)
		if state == State.Swing and frame.shake > 0 then
			local a = DeathViewmodelPose.HITSTOP_TREMBLE * frame.shake
			turnArm(pose, "R", CFrame.Angles(math.sin(info.t * 83) * a, 0, math.sin(info.t * 71) * a))
		end
		hold = frame.hold
		together = hold > 0.5
	elseif state == State.Blow then
		pose = DeathViewmodelPose.blend(
			cached("Rest"),
			cached("Blow"),
			ViewmodelMotion.pulse(info.blowAge, DeathViewmodelPose.BLOW_TIME)
		)
	elseif state == State.Reap then
		local p = math.clamp(info.progress or 0, 0, 1)
		pose = DeathViewmodelPose.reap(p)
		tense(pose, DeathViewmodelPose.tension(p), info.t)
		together = p > 0.1
		-- la main gauche arrive sur le manche à la première clé du fauchage (Reap0), puis ne le quitte plus
		hold = ViewmodelMotion.ease((p - 0.05) / (DeathViewmodelPose.REAP_KEYS[2].at - 0.05))
	elseif state == State.Reveal then
		pose = DeathViewmodelPose.keyed(DeathViewmodelPose.REVEAL_KEYS, info.veilAge or 0)
	elseif state == State.Raise then
		local age = info.veilAge or 0
		pose = DeathViewmodelPose.keyed(DeathViewmodelPose.RAISE_KEYS, age)
		local keys = DeathViewmodelPose.RAISE_KEYS
		-- en garde : la tension de l'armé monte une fois la faux armée, à moitié (la frappe n'est pas lancée)
		local armed = keys[#keys].at
		tense(pose, 0.5 * ViewmodelMotion.ease((age - armed) / (DeathViewmodelPose.RAISE_TIME - armed)), info.t)
		-- la main gauche se pose sur le manche avec la pose Reap0, puis ne le quitte plus ; les deux bras flottent ensemble
		hold = ViewmodelMotion.ease(age / keys[2].at)
		together = age > keys[2].at / 2
	elseif state == State.Veil then
		pose = DeathViewmodelPose.keyed(DeathViewmodelPose.VEIL_KEYS, info.veilAge or 0)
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
	-- la main tendue vise après le flottement : l'index reste sur le point regardé
	if aimed then
		DeathViewmodelPose.aim(pose, info.t)
	end
	DeathViewmodelPose.holdLeft(pose, hold)
	return pose
end

-- Cette méthode permet de donner le déplacement de la faux (repère de la racine) lorsque les os sont posés : elle suit
-- la main droite.
function DeathViewmodelPose.scythe(deltas: { [string]: CFrame }): CFrame
	return deltas[DeathViewmodelPose.SCYTHE_BONE]
end

-- Cette méthode permet de donner la transparence des pièces et celle du voile noir lorsque la part révélée de la Mort
-- change (0 : voilée, 1 : révélée).
function DeathViewmodelPose.look(revealed: number): (number, number)
	local k = math.clamp(revealed, 0, 1)
	local s, l = DeathViewmodelPose.LOOK.veiled, DeathViewmodelPose.LOOK.revealed
	return s.transparency + (l.transparency - s.transparency) * k, s.fill + (l.fill - s.fill) * k
end

return DeathViewmodelPose
