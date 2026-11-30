-- Viewmodel de la Mort (#74) : états des mains et de la faux en première personne, choix de l'état d'après les
-- événements du jeu, pose de chaque groupe (espace caméra, Shared.ViewmodelMotion), manches d'ombre et rendu selon la
-- lumière. Logique pure, testée en Lune ; le client (Client.DeathViewmodel) lit les événements et monte le modèle.
--
-- Le maillage `Hands` (deux avant-bras et deux mains d'un seul tenant, pose du modèle : la gauche tendue, la droite
-- serrée sur le manche) ne suit pas ses os dans le viewmodel (constaté dans Studio : Bone.Transform, pièces soudées,
-- AnimationController et Animator, rien ne le déforme). Il est donc cloné, un clone par main montrée, chacun posé de
-- sorte que son autre main reste hors du champ : les mains bougent chacune de leur côté. Trois groupes, une même
-- ancre (position de la pièce RightHand du rig, orientation du corps) :
-- - left : clone gauche (on n'en voit que la main gauche, griffes ouvertes ; pendant la lutte pour l'âme, refermée
--   sur le manche, au-dessus de la main droite) ;
-- - right : clone droit (on n'en voit que la main droite, serrée sur le manche) ;
-- - scythe : la faux, dans la main droite, tournée sur l'axe de son manche et glissée le long de celui-ci (la main
--   fermée reste sur le manche) : tenue par le bas au repos, lame vers l'arrière, au-dessus du cadre ; ramenée devant
--   pour faucher et tirer.
-- Le maillage s'arrête juste derrière le poignet (bout ouvert) : une manche d'ombre par bras le couvre et file vers
-- l'épaule, sous le cadre (SLEEVE).
-- Cadrage (fraction de l'écran, (0 ; 0) en haut à gauche) : griffes gauches en bas à gauche, manche dans le tiers
-- droit, penché vers le bord droit en haut ; centre de l'écran et panneaux du HUD (Shared.HudLayout) laissés libres.
local GameConfig = require(script.Parent.GameConfig)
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

-- Points du modèle (repère de la racine, mesurés dans Studio sur ReplicatedStorage.Characters.Death) : ancre (pièce
-- RightHand du rig jusqu'à #115 ; depuis #110, repère fixe des poses), bout des griffes de la main gauche (la main qui
-- se tend vers une cible)
DeathViewmodelPose.ANCHOR = Vector3.new(1.27, 0.5, -0.97)
DeathViewmodelPose.CLAW = Vector3.new(-0.8, 1.2, -2.9)

-- #110 : sur le corps, la Mort tient désormais la faux en bâton (bras plié, main à hauteur de poitrine, avant-bras
-- perpendiculaire au manche, manche penché vers l'avant). Le viewmodel garde l'ancienne prise jusqu'à #111 : ses
-- clones viennent de l'ancien maillage des mains (`ViewmodelHands`, gardé dans le modèle pour lui seul), et la faux
-- est ramenée à son ancienne place par son repère de montage (repère de la racine) : sa pose dans le modèle
-- (tools/blender/death/scythe.placement, repère Roblox : x, z, -y de Blender), puis l'ancre. Toutes les mesures de la
-- faux ci-dessous restent celles de l'ancienne place.
DeathViewmodelPose.SCYTHE_MOUNT = CFrame.new(
	1.19801,
	0.65559,
	-1.12413,
	0.99990,
	0.00044,
	-0.01434,
	0.00301,
	0.97086,
	0.23961,
	0.01402,
	-0.23963,
	0.97076
)

-- Axe du manche de la faux dans le repère de l'ancre (mesuré sur le modèle : du pommeau à la douille, passant par la
-- prise de la main)
DeathViewmodelPose.SCYTHE_AXIS = table.freeze({
	point = Vector3.new(0.17, 0, -0.2),
	direction = Vector3.new(-0.039, 0.998, 0.032).Unit,
})

-- Poignets du maillage des mains (repère de la racine) et direction poignet -> coude (os L_Hand, L_Forearm, R_Hand,
-- R_Forearm mesurés sur le modèle), épaule de chaque bras (espace caméra, sous le cadre : la manche y file).
DeathViewmodelPose.SLEEVES = table.freeze({
	left = {
		wrist = Vector3.new(-0.78, 1.2, -2.12),
		direction = Vector3.new(-0.19, -0.12, 1.32).Unit,
		shoulder = Vector3.new(-2.633, -2.752, -0.52),
	},
	right = {
		wrist = Vector3.new(1.14, 0.4, -0.88),
		direction = Vector3.new(0.09, 0.6, 1.2).Unit,
		shoulder = Vector3.new(3.6, -2.2, -1.273),
	},
})
-- Manche d'ombre : chapelet d'ellipsoïdes noirs (la couleur de la robe) qui se chevauchent le long d'un tracé du
-- poignet à l'épaule : droit le long de l'avant-bras (le maillage des mains en garde 0,75 stud derrière le poignet, bout
-- ouvert : la manche le couvre), puis en courbe vers l'épaule. Fine au poignet, plus large vers l'épaule ; les creux
-- entre deux ellipsoïdes font des plis, pas un contour d'ellipse net. Au poignet, un ourlet opaque, effilé vers la
-- main, couvre la jointure : un bout à demi transparent se lisait comme un disque gris sur un mur clair (constaté).
DeathViewmodelPose.SLEEVE = table.freeze({
	count = 7, -- ellipsoïdes opaques
	wrist = 0.075, -- studs, rayon au poignet
	shoulder = 0.13, -- studs, rayon à l'épaule
	forearm = 0.85, -- studs : tronçon droit le long de l'avant-bras, depuis le poignet
	bend = 0.5, -- studs : départ de la courbe dans le prolongement de l'avant-bras, puis vers l'épaule
	stretch = 2.2, -- longueur d'un ellipsoïde / écart entre deux centres (chevauchement)
	cuff = { at = 0.06, length = 0.42, scale = 1.15, transparency = 0 }, -- ourlet (studs depuis le poignet)
})

-- Zones de l'écran interdites au viewmodel dans tous les états (fraction de l'écran, (0 ; 0) en haut à gauche), avec
-- de la marge : panneau du rôle en bas à droite (ombre / lumière, souffle, pièges) et liste des mortels en haut à
-- gauche, quatre mortels compris (Shared.HudLayout)
DeathViewmodelPose.HUD_CLEAR = table.freeze({ x = 0.7, y = 0.8 })
DeathViewmodelPose.TOP_CLEAR = table.freeze({ x = 0.22, y = 0.35 })

-- Pose de repos de chaque clone (ancre, espace caméra), rotation de la faux sur son manche (radians ; π/2 : lame vers
-- l'arrière) et glissement le long du manche (studs, vers la douille : la main tient la faux près du pommeau, la lame
-- reste au-dessus du cadre). Poses calées par le calcul sur les règles de cadrage des tests.
DeathViewmodelPose.REST = table.freeze({
	left = CFrame.new(-2.1781, -3.4816, -1.7423) * CFrame.fromEulerAnglesYXZ(-0.0536, 0.6129, -1.0297),
	right = CFrame.new(2.4804, 0.1473, -2.2622) * CFrame.fromEulerAnglesYXZ(0.4739, 1.4328, -0.3196),
	twist = math.pi / 2,
	slide = 3.6092,
})
local REST = DeathViewmodelPose.REST

-- Main tendue vers la cible : le clone gauche glisse pour amener les griffes le long du regard vers la cible, à une
-- profondeur bornée et dans une zone de l'écran (sous le centre, qui garde l'invite lisible)
DeathViewmodelPose.REACH = table.freeze({
	distance = 1.9,
	minDepth = 1.6,
	maxDepth = 2.4,
	minX = -0.45,
	maxX = 0.05,
	minY = -0.6,
	maxY = -0.2,
	tremble = 0.004, -- studs : la main qui travaille tremble à peine
	forearm = 1.33, -- studs, du poignet au coude (os L_Hand, L_Forearm) : le coude reste en place
})

-- Souffle : poussée de la main gauche vers l'avant et le haut, griffes relevées (rotation autour des griffes) ; la
-- main droite garde la faux immobile
DeathViewmodelPose.BLOW = table.freeze({
	push = Vector3.new(-0.1, 0.15, -0.4),
	lift = 0.25, -- radians
})

-- Fauchage, poses clés du clone droit, rotation de la faux sur son manche (value) et glissement (slide) selon
-- l'avancée (0 à 1 sur REAP_TIME) : la faux se lève et tourne, lame armée en haut, s'abat devant le regard (la pointe
-- passe devant le centre de l'écran), puis remonte. La main gauche s'efface un peu vers le bas pendant le geste
-- (REAP_DIP). Armée et au bas du geste, la lame est présentée de face (vue de chant, elle disparaît : constaté).
-- `shoulder` : épaule du bras droit (espace caméra) ; bras levé, elle passe au-dessus du cadre, à droite, pour que la
-- manche file d'une seule courbe vers le bord haut droit au lieu de se replier en épingle vers le bas.
DeathViewmodelPose.REAP_KEYS = table.freeze({
	{ at = 0, frame = REST.right, value = REST.twist, slide = REST.slide },
	{
		at = 0.3,
		frame = CFrame.new(3.4855, 0.0846, -2.5184) * CFrame.fromEulerAnglesYXZ(1.1827, 0.4272, -1.8123),
		value = 4.3375,
		slide = 3.5798,
		shoulder = Vector3.new(4.856, -0.007, -0.300),
	},
	{
		at = 0.55,
		frame = CFrame.new(2.8642, 0.2354, -2.4796) * CFrame.fromEulerAnglesYXZ(0.4904, 1.6383, 0.3453),
		value = -2.4313,
		slide = -0.9617,
		shoulder = Vector3.new(4.815, 1.723, -1.600),
	},
	{
		at = 0.8,
		frame = CFrame.new(1.4698, 0.2778, -2.4288) * CFrame.fromEulerAnglesYXZ(-0.0219, 1.3499, -0.7266),
		value = -2.1526,
		slide = -1.4884,
		shoulder = Vector3.new(2.903, -0.417, -0.300),
	},
	{
		at = 1,
		frame = CFrame.new(2.0242, 1.3113, -1.7821) * CFrame.fromEulerAnglesYXZ(1.4703, 0.8524, -1.3749),
		value = -0.0081,
		slide = -0.8531,
		shoulder = Vector3.new(2.069, -1.496, -0.300),
	},
})
DeathViewmodelPose.REAP_DIP = Vector3.new(-0.05, -0.12, 0.05)

-- Lutte pour l'âme : les deux mains sur le manche (main droite en bas, griffes gauches refermées au-dessus), manche en
-- diagonale du bas à droite vers le haut, au centre, lame crochetée devant, côté centre. La faux est ramenée vers soi à
-- mesure que l'âme sort (part 0 à 1), et tire par saccades lentes (tug, cycle de `period` secondes) : levier autour de
-- la main droite (`angle`, radians : le haut du manche et la lame reviennent vers la caméra et vers le bas) et léger
-- recul de l'ensemble (`offset`).
DeathViewmodelPose.PULL = table.freeze({
	from = CFrame.new(1.4123, -0.9024, -2.3323) * CFrame.fromEulerAnglesYXZ(0.5089, 2.6193, -0.3057),
	to = CFrame.new(1.2368, -0.8326, -2.0727) * CFrame.fromEulerAnglesYXZ(0.5800, 2.7491, -0.2596),
	-- main gauche sur le manche : repère du clone gauche dans celui du clone droit (elle suit la faux et ses saccades)
	-- (#109 : abaissé de 0,02 stud, la main droite anatomique, au poignet plus large, restait au bord du champ ; encore
	-- 0,02 à l'itération 2, avant-bras anatomique de 0,15 au poignet ; encore 0,02 à #115, radius et cubitus de 0,186
	-- au poignet)
	hold = CFrame.new(1.4026, -1.4167, 1.5025) * CFrame.fromEulerAnglesYXZ(0.1117, 1.2113, -1.8751),
	twist = 3.1997,
	slide = 0.8332,
	tug = { period = 1, offset = Vector3.new(0.000, -0.040, 0.120), angle = 0.1700 },
	-- épaules pendant la lutte (espace caméra, sous le cadre) : les bras se rapprochent du manche
	shoulders = { left = Vector3.new(-2.916, -3.279, -1.274), right = Vector3.new(-0.380, -1.798, -1.111) },
	tremble = 0.008,
})

-- Rendu selon la lumière (part de lumière 0 à 1, fondue en FADE_TIME) : dans l'ombre, mains et faux voilées de noir
-- et à demi transparentes (discrètes), manches plus transparentes encore (jamais plus lisibles que la main) ; à la
-- lumière, pleines, texture visible.
DeathViewmodelPose.LOOK = table.freeze({
	shadow = { transparency = 0.35, fill = 0.15, sleeve = 0.6 },
	light = { transparency = 0, fill = 1, sleeve = 0 },
})
DeathViewmodelPose.FADE_TIME = 0.3

-- Phase du flottement de la main gauche (radians) : les deux mains ne montent pas ensemble
local LEFT_PHASE = 2.1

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

-- Cette méthode permet de donner le poignet d'une main d'un clone posé (espace caméra) lorsque sa manche est calculée :
-- repère au poignet, regard (LookVector) du poignet vers le coude.
function DeathViewmodelPose.cuff(frame: CFrame, side: string): CFrame
	local spec = DeathViewmodelPose.SLEEVES[side]
	return frame * ViewmodelMotion.aim(spec.wrist - DeathViewmodelPose.ANCHOR, spec.direction)
end

export type SleevePart = { frame: CFrame, size: Vector3, transparency: number }

-- Cette méthode permet de tracer l'axe d'une manche d'ombre (espace caméra) lorsque ses ellipsoïdes sont placés ou
-- que son repli est contrôlé : quelques points droits le long de l'avant-bras, puis une courbe (Bézier quadratique)
-- jusqu'à l'épaule.
function DeathViewmodelPose.sleevePath(cuff: CFrame, shoulder: Vector3): { Vector3 }
	local s = DeathViewmodelPose.SLEEVE
	local look = cuff.LookVector
	local p0 = cuff.Position
	local elbow = p0 + look * s.forearm
	local control = elbow + look * s.bend
	local points = {}
	for i = 0, 3 do
		table.insert(points, p0 + look * (s.forearm * i / 4))
	end
	for i = 0, 20 do
		local t = i / 20
		local u = 1 - t
		table.insert(points, elbow * (u * u) + control * (2 * u * t) + shoulder * (t * t))
	end
	return points
end

-- Cette méthode permet de calculer les ellipsoïdes d'une manche d'ombre (espace caméra) lorsque le viewmodel est
-- rendu : tracé du poignet (`cuff`) vers l'épaule (`shoulder`), droit le long de l'avant-bras puis en courbe ; le
-- premier est l'ourlet, les suivants s'élargissent vers l'épaule.
function DeathViewmodelPose.sleeveParts(cuff: CFrame, shoulder: Vector3): { SleevePart }
	local s = DeathViewmodelPose.SLEEVE
	local look = cuff.LookVector
	local p0 = cuff.Position
	local points = DeathViewmodelPose.sleevePath(cuff, shoulder)
	local lengths = { 0 }
	for i = 2, #points do
		lengths[i] = lengths[i - 1] + (points[i] - points[i - 1]).Magnitude
	end
	local total = lengths[#points]
	-- Cette méthode permet de lire le tracé à une distance du poignet lorsqu'un ellipsoïde est placé : point et
	-- direction locale.
	local function along(d: number): (Vector3, Vector3)
		for i = 2, #points do
			if lengths[i] >= d or i == #points then
				local span = lengths[i] - lengths[i - 1]
				local k = if span > 0 then math.clamp((d - lengths[i - 1]) / span, 0, 1) else 0
				local dir = points[i] - points[i - 1]
				return points[i - 1]:Lerp(points[i], k), if dir.Magnitude > 1e-6 then dir else look
			end
		end
		return p0, look
	end
	local parts = {}
	-- Cette méthode permet d'ajouter un ellipsoïde à la manche lorsqu'il est placé à une distance du poignet : posé sur
	-- la corde entre ses deux bouts sur le tracé (`chord`), il ne déborde pas à l'extérieur d'une courbe (un ellipsoïde
	-- droit, tangent en son centre, y faisait un ergot : constaté au fauchage) ; sinon tangent en son centre.
	local function add(d: number, length: number, radius: number, transparency: number, chord: boolean?)
		local at, dir = along(d)
		if chord then
			local a = along(math.max(d - length / 2, 0))
			local b = along(math.min(d + length / 2, total))
			if (b - a).Magnitude > 1e-3 then
				at, dir = (a + b) / 2, b - a
			end
		end
		table.insert(parts, {
			frame = ViewmodelMotion.aim(at, dir),
			size = Vector3.new(radius * 2, radius * 2, length),
			transparency = transparency,
		})
	end
	-- Cette méthode permet de donner le rayon de la manche à une distance du poignet lorsqu'un ellipsoïde est placé.
	local function radiusAt(d: number): number
		return s.wrist + (s.shoulder - s.wrist) * math.clamp(d / math.max(total, 1e-6), 0, 1)
	end
	add(s.cuff.at, s.cuff.length, radiusAt(0) * s.cuff.scale, s.cuff.transparency)
	local half = s.stretch * total / (2 * s.count)
	for i = 1, s.count do
		local d = half + (i - 1) * (total - half) / (s.count - 1)
		-- le long de l'avant-bras (tronçon droit), tangent : il couvre le bout ouvert du maillage ; au-delà, sur la corde
		add(d, half * 2, radiusAt(d), 0, d - half > s.forearm)
	end
	return parts
end

-- Cette méthode permet de tourner la faux sur l'axe de son manche lorsque sa pose est calculée : repère à appliquer
-- après celui de l'ancre.
function DeathViewmodelPose.twist(angle: number): CFrame
	local axis = DeathViewmodelPose.SCYTHE_AXIS
	return CFrame.new(axis.point) * CFrame.fromAxisAngle(axis.direction, angle) * CFrame.new(-axis.point)
end

-- Cette méthode permet de poser la faux dans la main droite lorsque la pose du clone droit est connue : tournée de
-- `angle` sur l'axe du manche et glissée de `slide` studs le long de celui-ci (la main fermée reste sur le manche).
function DeathViewmodelPose.scythe(right: CFrame, angle: number, slide: number): CFrame
	return right * DeathViewmodelPose.twist(angle) * CFrame.new(DeathViewmodelPose.SCYTHE_AXIS.direction * slide)
end

-- Cette méthode permet de donner la position des griffes (espace caméra) pour une pose du clone gauche lorsque la
-- main se tend.
function DeathViewmodelPose.claw(left: CFrame): Vector3
	return left * (DeathViewmodelPose.CLAW - DeathViewmodelPose.ANCHOR)
end

-- Cette méthode permet de poser le clone gauche lorsque la Mort tient une invite : les griffes vont le long de la
-- direction de la cible (espace caméra), ramenées dans leur zone de l'écran et leur plage de profondeur ; `rest`
-- (pose de repos du clone, REST.left par défaut) sert au calage.
function DeathViewmodelPose.reachFrame(direction: Vector3?, t: number, rest: CFrame?): CFrame
	local from = rest or REST.left
	local r = DeathViewmodelPose.REACH
	local dir = if direction and direction.Magnitude > 1e-3 then direction.Unit else Vector3.new(0, -0.3, -1).Unit
	if dir.Z > -0.2 then
		-- cible de côté ou derrière : la main va droit devant, sous le regard
		dir = Vector3.new(dir.X * 0.3, -0.3, -1).Unit
	end
	local wanted = dir * r.distance
	local depth = math.clamp(-wanted.Z, r.minDepth, r.maxDepth)
	local screen = ViewmodelMotion.project(
		Vector3.new(wanted.X, wanted.Y, -depth),
		DeathViewmodelPose.FOV,
		DeathViewmodelPose.ASPECT
	) or Vector2.zero
	screen = Vector2.new(math.clamp(screen.X, r.minX, r.maxX), math.clamp(screen.Y, r.minY, r.maxY))
	local claw = ViewmodelMotion.unproject(screen, depth, DeathViewmodelPose.FOV, DeathViewmodelPose.ASPECT)
	local tremble = Vector3.new(math.sin(t * 41), math.sin(t * 53 + 1), 0) * r.tremble
	-- le coude reste en place : l'avant-bras pivote pour suivre la main (sinon sa manche balaierait l'écran)
	local spec = DeathViewmodelPose.SLEEVES.left
	local clawRest = DeathViewmodelPose.claw(from)
	local wrist = from * (spec.wrist - DeathViewmodelPose.ANCHOR)
	local elbow = from * (spec.wrist + spec.direction * r.forearm - DeathViewmodelPose.ANCHOR)
	local turn = ViewmodelMotion.between((elbow - wrist).Unit, (elbow - (wrist + claw - clawRest)).Unit)
	return CFrame.new(claw + tremble) * turn * CFrame.new(-clawRest) * from
end

-- Cette méthode permet de lire le fauchage à l'avancée `p` lorsque l'état Reap est rendu : pose du clone droit,
-- rotation et glissement de la faux, épaule droite, interpolés entre les poses clés.
function DeathViewmodelPose.reap(p: number): (CFrame, number, number, Vector3)
	local frame, twist = ViewmodelMotion.keyframes(DeathViewmodelPose.REAP_KEYS :: any, p)
	local slides = {}
	for i, key in DeathViewmodelPose.REAP_KEYS do
		slides[i] = {
			at = key.at,
			frame = CFrame.new(key.shoulder or DeathViewmodelPose.SLEEVES.right.shoulder),
			value = key.slide,
		}
	end
	local shoulder, slide = ViewmodelMotion.keyframes(slides, p)
	return frame, twist, slide, shoulder.Position
end

-- Cette méthode permet de donner le recul de la traction à l'instant `t` lorsque la Mort tire l'âme : 0 à 1, cycle
-- lent de PULL.tug.period secondes, sans à-coup.
function DeathViewmodelPose.tug(t: number): number
	return (1 - math.cos(2 * math.pi * t / DeathViewmodelPose.PULL.tug.period)) / 2
end

export type Info = {
	t: number, -- horloge (secondes)
	moving: number, -- 0 à 1, part de la vitesse maximale
	target: Vector3?, -- Reach : direction de la cible, espace caméra
	progress: number?, -- Reap : avancée 0 à 1
	pull: number?, -- Pull : part de l'âme sortie 0 à 1
	blowAge: number?, -- Blow : secondes depuis le souffle
}

export type Frames = {
	left: CFrame,
	right: CFrame,
	scythe: CFrame,
	leftCuff: CFrame, -- poignet de chaque bras, d'où part sa manche
	rightCuff: CFrame,
	leftShoulder: CFrame, -- épaule de chaque bras (position seule), où file sa manche
	rightShoulder: CFrame,
}

-- Cette méthode permet de calculer la pose voulue de chaque groupe (espace caméra) lorsque le viewmodel est rendu
-- dans un état : pose de chaque clone, flottement par-dessus (décalé entre les mains), la faux dans la main droite,
-- puis le poignet et l'épaule de chaque bras pour sa manche (fondus comme les mains au changement d'état).
function DeathViewmodelPose.frames(state: string, info: Info): Frames
	local left, right, twist, slide = REST.left, REST.right, REST.twist, REST.slide
	local rightShoulder = DeathViewmodelPose.SLEEVES.right.shoulder
	local pulling = false
	if state == State.Reach then
		left = DeathViewmodelPose.reachFrame(info.target, info.t)
	elseif state == State.Blow then
		local k = ViewmodelMotion.pulse(info.blowAge, DeathViewmodelPose.BLOW_TIME)
		local b = DeathViewmodelPose.BLOW
		local claw = DeathViewmodelPose.claw(REST.left)
		left = CFrame.new(b.push * k + claw) * CFrame.Angles(b.lift * k, 0, 0) * CFrame.new(-claw) * REST.left
	elseif state == State.Reap then
		local p = math.clamp(info.progress or 0, 0, 1)
		right, twist, slide, rightShoulder = DeathViewmodelPose.reap(p)
		left = CFrame.new(DeathViewmodelPose.REAP_DIP * ViewmodelMotion.pulse(p, 1)) * REST.left
	elseif state == State.Pull then
		local pl = DeathViewmodelPose.PULL
		pulling = true
		local v = ViewmodelMotion.ease(math.clamp(info.pull or 0, 0, 1))
		local shake = Vector3.new(math.sin(info.t * 57), math.sin(info.t * 83 + 2), math.sin(info.t * 61 + 4))
			* pl.tremble
		local k = DeathViewmodelPose.tug(info.t)
		local held = pl.from:Lerp(pl.to, v)
		local pivot = held * DeathViewmodelPose.SCYTHE_AXIS.point
		local lever = CFrame.new(pivot) * CFrame.Angles(0, 0, pl.tug.angle * k) * CFrame.new(-pivot)
		right = CFrame.new(pl.tug.offset * k + shake) * lever * held
		left = right * pl.hold
		twist, slide = pl.twist, pl.slide
	end
	-- pendant la lutte, la main gauche est sur le manche : elle flotte avec la droite
	left = ViewmodelMotion.float(info.t, if pulling then 0 else LEFT_PHASE, info.moving) * left
	right = ViewmodelMotion.float(info.t, 0, info.moving) * right
	return {
		left = left,
		right = right,
		scythe = DeathViewmodelPose.scythe(right, twist, slide),
		leftCuff = DeathViewmodelPose.cuff(left, "left"),
		rightCuff = DeathViewmodelPose.cuff(right, "right"),
		leftShoulder = CFrame.new(
			if pulling then DeathViewmodelPose.PULL.shoulders.left else DeathViewmodelPose.SLEEVES.left.shoulder
		),
		rightShoulder = CFrame.new(if pulling then DeathViewmodelPose.PULL.shoulders.right else rightShoulder),
	}
end

-- Cette méthode permet de calculer les deux manches d'ombre (espace caméra) lorsque les poses d'une image sont
-- connues (fondues, balancement compris) : du poignet de chaque bras à son épaule.
function DeathViewmodelPose.sleeves(frames: { [string]: CFrame }): { left: { SleevePart }, right: { SleevePart } }
	return {
		left = DeathViewmodelPose.sleeveParts(frames.leftCuff, frames.leftShoulder.Position),
		right = DeathViewmodelPose.sleeveParts(frames.rightCuff, frames.rightShoulder.Position),
	}
end

-- Cette méthode permet de donner la transparence des pièces, celle du voile noir et celle des manches lorsque la part
-- de lumière sur la Mort change (0 : ombre, 1 : lumière).
function DeathViewmodelPose.look(light: number): (number, number, number)
	local k = math.clamp(light, 0, 1)
	local s, l = DeathViewmodelPose.LOOK.shadow, DeathViewmodelPose.LOOK.light
	return s.transparency + (l.transparency - s.transparency) * k,
		s.fill + (l.fill - s.fill) * k,
		s.sleeve + (l.sleeve - s.sleeve) * k
end

return DeathViewmodelPose
