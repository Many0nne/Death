-- Rendu de la Mort selon qui la regarde (#80, voilée / révélée #142, docs/design.md « La Mort ») : règles pures lues à
-- chaque frame par Client.DeathView (transparences, trouble dans le faisceau), Client.CloakAnimator (gestes du corps,
-- cape) et Client.DeathCues (traces et signal de révélation), indépendantes du modèle (la faux, `Scythe`, est retrouvée
-- par son nom).
-- - Un mortel (itération 2 de #142) : voilée, la Mort est invisible, quel que soit l'éclairage : rien sur le corps, ni
--   trouble, ni fumée. Seules des traces discrètes la trahissent de près (TRACES : lampes et lampes torche qui
--   vacillent faiblement, buée de respiration du mortel, givre au sol à chacun de ses pas, frôlement de tissu), et un
--   léger trouble là où elle se tient quand elle est dans le faisceau d'une lampe torche (BEAM, attribut DeathInBeam).
--   Révélée, le vrai modèle et la faux. Les transitions sont calées sur le geste (veilFrame) : en se révélant, le vrai
--   modèle apparaît à partir de rien pendant que la capuche se rabat et que la cape se déploie ; en se voilant, la cape
--   s'enroule et il se dissout jusqu'à disparaître. Le signal de révélation (REVEAL_SIGNAL) reste nettement plus fort
--   que les traces.
-- - La Mort elle-même (vue libre, hors première personne) : son corps et sa faux toujours visibles, voilés de noir
--   tant qu'elle est voilée, pleins révélée.
local DeathRules = require(script.Parent.DeathRules)
local DeathViewmodelPose = require(script.Parent.DeathViewmodelPose)
local ScytheGesture = require(script.Parent.ScytheGesture)

local DeathLook = {}

local Veil = DeathRules.Veil

-- Qui regarde : la Mort elle-même ou un autre joueur (mortel, spectateur)
DeathLook.View = table.freeze({ Self = "Self", Mortal = "Mortal" })

-- Voile de la Mort sur son propre corps (transparence du remplissage) : voilée / révélée
DeathLook.SELF_VEIL = table.freeze({ veiled = 0.6, revealed = 0.05 })

-- Trouble dans le faisceau d'une lampe torche (#142, itération 2) : la Mort voilée prise dans un faisceau (attribut
-- DeathInBeam) fait onduler l'air là où elle se tient, pleinement jusqu'à `near` studs du regard, plus rien à `far` ;
-- transparence des volumes de verre à pleine force (le matériau Glass déforme ce qu'il y a derrière : un léger
-- trouble, sans remplissage ni contour). Hors du faisceau : rien.
DeathLook.BEAM = table.freeze({ near = 12, far = 18, glass = 0.9 })
-- Ondulation rapide de l'air (en plus de l'onde lente du flanc) : part de la taille de chaque volume, pulsation (rad/s)
DeathLook.SHIMMER = table.freeze({ amount = 0.05, speed = 7.3 })

-- Traces de la Mort voilée pour un mortel (#142, itération 2), locales à son client (Client.DeathCues), toutes de près :
-- - lampes de la maison et lampes torche à moins de `flicker.radius` studs d'elle : leur éclat baisse au hasard d'au
--   plus `flicker.depth` (de plus en plus fort jusqu'à `flicker.full` studs), sans coupure franche ;
-- - buée de respiration du mortel à moins de `breath.radius` studs : une petite bouffée qui monte du bas de l'écran
--   toutes les `breath.period` secondes, brève (`breath.life` s), d'opacité `breath.opacity` au plus, de taille
--   `breath.size` (part de la hauteur de l'écran), qui se disperse en montant (puff) ;
-- - givre au sol à chacun de ses pas (un pas tous les `frost.step` studs glissés, en quinconce de `frost.side` studs),
--   qui s'efface en `frost.life` secondes (transparence de départ `frost.start` : 40 % d'opacité au plus), posé
--   seulement à moins de `frost.range` studs du mortel ;
-- - frôlement de tissu (son provisoire) qui porte à `sound.radius` studs, plus fort quand elle glisse.
DeathLook.TRACES = table.freeze({
	flicker = table.freeze({ radius = 15, full = 3, depth = 0.3 }),
	-- (itération 3 : des volutes de particules devant la caméra faisaient une tache blanche fixe, « une salissure sur
	-- l'objectif »)
	breath = table.freeze({ radius = 12, period = 2.5, life = 1, opacity = 0.13, size = 0.12 }),
	-- (itération 3 : à 0,45 de transparence, des ovales blancs pleins se lisaient comme des galets)
	frost = table.freeze({ step = 2.6, side = 0.45, life = 3.5, start = 0.6, range = 30 }),
	sound = table.freeze({ radius = 12, volume = 0.35 }),
})
-- Signal de révélation (docs/design.md « Se révéler », dans DeathRules.REVEAL_SIGNAL_RADIUS studs), le moment fort :
-- éclat des lampes tiré à chaque image entre `flickerLow` et 1 avec des coupures franches (`cut` : part des images
-- éteintes), bouffées de buée plus fortes que celles des traces (opacité `breathOpacity`, taille `breathSize`, durée
-- `breathLife`) toutes les `breathPeriod` secondes pendant `breathTime`, souffle grave
DeathLook.REVEAL_SIGNAL = table.freeze({
	flickerLow = 0.15,
	cut = 0.18,
	breathOpacity = 0.25,
	breathSize = 0.17,
	breathLife = 1.15,
	breathPeriod = 0.9,
	breathTime = 3,
	volume = 1.4,
})

-- Cette méthode permet de lisser une montée de 0 à 1 entre `a` et `b` (secondes) lorsqu'un geste est calé dans le
-- temps.
local function smooth(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end
DeathLook.smooth = smooth

-- Gestes du corps vus d'un mortel (poses clés du viewmodel, Shared.DeathViewmodelKeys, posées sur le corps ; "Bind" :
-- pose du modèle), aux instants (secondes depuis le début de la transition) : la révélation (DeathRules.REVEAL_TIME)
-- monte la main gauche à la capuche, la rabat en arrière, ouvre le bras pendant que la faux se dresse ; la faux dressée
-- (DeathRules.RAISE_TIME, itération 4) la tient levée, et le geste ne revient au repos qu'une fois révélée (RELEASE_KEYS) ;
-- le voile (DeathRules.VEIL_TIME) referme la cape de la main gauche devant le corps, puis revient pendant que la
-- silhouette se dissout.
DeathLook.REVEAL_KEYS = table.freeze({
	{ at = 0, pose = "Bind" },
	{ at = 0.3, pose = "HoodGrab" },
	{ at = 0.55, pose = "HoodThrow" },
	{ at = 0.85, pose = "ScytheRaise" },
})
DeathLook.RAISE_KEYS = table.freeze({
	{ at = 0, pose = "ScytheRaise" },
})
DeathLook.RELEASE_KEYS = table.freeze({
	{ at = 0, pose = "ScytheRaise" },
	{ at = 0.5, pose = "Bind" },
})
DeathLook.VEIL_KEYS = table.freeze({
	{ at = 0, pose = "Bind" },
	{ at = 0.3, pose = "VeilStart" },
	{ at = 0.75, pose = "VeilSweep" },
	{ at = 1.1, pose = "VeilSweep" },
	{ at = 1.6, pose = "Bind" },
})

-- Coup de faux et éblouie vus d'un mortel (#150) : la chronologie du viewmodel (Shared.ScytheGesture), la garde du
-- viewmodel ("Rest") remplacée par la pose du modèle ; le buste tourne (Frame.twist) et la cape se déploie
-- (Frame.flare), de quoi lire chaque temps de loin pour esquiver. Itération 2 : les poses clés du viewmodel, cadrées pour
-- l'œil de la Mort, se jouaient à hauteur de tête sur le corps (lame cachée derrière le capuchon à l'armé, frappe
-- au-dessus du regard d'un mortel) : le corps a ses propres poses (BODY_KEYS, tools/blender/viewmodel_keys.py), la
-- frappe y va à vitesse constante (ScytheGesture.BODY_SWEEP_EASE). Règles : tests/lib/BodyFraming.luau.
DeathLook.BIND = "Bind"
DeathLook.BODY_KEYS = table.freeze({
	Rest = DeathLook.BIND,
	Reap0 = "BodyReady",
	Swing0 = "BodySwing0",
	Swing1 = "BodySwing1",
	Swing2 = "BodySwing2",
	SwingOver = "BodySwingOver",
	WipeA = "BodyWipeA",
	WipeB = "BodyWipeB",
	Dazzle = "BodyDazzle",
})

export type VeilFrame = {
	body: number, -- part visible du vrai modèle (0 : caché, 1 : plein)
	trouble: number, -- part du trouble possible dans un faisceau (0 : aucun, 1 : voilée)
	flare: number, -- cape déployée (0 à 1) : les lambeaux s'écartent du corps
	wrap: number, -- cape enroulée (0 à 1) : les lambeaux se referment et tournent autour du corps
	from: string, -- geste : pose clé de départ, d'arrivée et part de l'arrivée
	to: string,
	weight: number,
}

-- Cette méthode permet de trouver les deux poses clés qui encadrent l'instant `age` lorsqu'un geste est rendu, et la
-- part (lissée) de la seconde.
function DeathLook.keyAt(keys, age: number): (string, string, number)
	if age <= keys[1].at then
		return keys[1].pose, keys[1].pose, 0
	end
	for k = 2, #keys do
		local key = keys[k]
		if age <= key.at then
			local prev = keys[k - 1]
			return prev.pose, key.pose, smooth(prev.at, key.at, age)
		end
	end
	local last = keys[#keys].pose
	return last, last, 0
end

-- Cette méthode permet de donner ce qu'il faut montrer du corps de la Mort dans un état de voile, `age` secondes après
-- son début (DeathRules.veilProgress fois la durée) : part du vrai modèle, part du trouble (dans un faisceau), cape
-- déployée ou enroulée, geste. Révélation : le vrai modèle apparaît à partir de rien pendant que la main rabat la
-- capuche et que la cape se déploie, la faux se dresse. Voile : la cape s'enroule pendant que la main la referme, puis
-- le corps se dissout jusqu'à disparaître.
function DeathLook.veilFrame(state: string?, age: number): VeilFrame
	if state == Veil.Revealing then
		local from, to, w = DeathLook.keyAt(DeathLook.REVEAL_KEYS, age)
		return {
			body = smooth(0.2, 0.8, age),
			trouble = 1 - smooth(0.1, 0.5, age),
			flare = smooth(0.3, 0.65, age) * (1 - smooth(0.7, 1.2, age)),
			wrap = 0,
			from = from,
			to = to,
			weight = w,
		}
	elseif state == Veil.Veiling then
		local from, to, w = DeathLook.keyAt(DeathLook.VEIL_KEYS, age)
		return {
			body = 1 - smooth(0.6, 1.3, age),
			trouble = smooth(1, 1.5, age),
			flare = 0,
			wrap = smooth(0.15, 0.75, age) * (1 - smooth(1.4, 2, age)),
			from = from,
			to = to,
			weight = w,
		}
	elseif state == Veil.Raised or state == Veil.Revealed then
		local from, to, w =
			DeathLook.keyAt(if state == Veil.Raised then DeathLook.RAISE_KEYS else DeathLook.RELEASE_KEYS, age)
		return { body = 1, trouble = 0, flare = 0, wrap = 0, from = from, to = to, weight = w }
	end
	return { body = 0, trouble = 1, flare = 0, wrap = 0, from = "Bind", to = "Bind", weight = 0 }
end

-- Cette méthode permet de poser une image du geste sur le corps lorsqu'un mortel la regarde : chaque pose clé du
-- viewmodel devient sa pose du corps (BODY_KEYS ; la garde devient la pose du modèle).
local function onBody(frame: ScytheGesture.Frame): ScytheGesture.Frame
	frame.from = DeathLook.BODY_KEYS[frame.from] or frame.from
	frame.to = DeathLook.BODY_KEYS[frame.to] or frame.to
	return frame
end

-- Cette méthode permet de donner le geste du coup de faux sur le corps `age` secondes après son début lorsqu'un mortel
-- regarde la Mort frapper, selon l'issue du coup (`hit`, nil : pas encore connue, connue à l'âge `known`) ; nil hors du
-- geste.
function DeathLook.swingFrame(age: number?, hit: boolean?, known: number?): ScytheGesture.Frame?
	if age == nil or age < 0 or age >= ScytheGesture.duration(hit) then
		return nil
	end
	return onBody(ScytheGesture.swing(age, hit, known, ScytheGesture.BODY_SWEEP_EASE))
end

-- Cette méthode permet de donner la pose éblouie sur le corps `age` secondes après son début (pour #145) ; nil hors du
-- geste.
function DeathLook.dazzleFrame(age: number?): ScytheGesture.Frame?
	if age == nil or age < 0 or age >= ScytheGesture.DAZZLE.time then
		return nil
	end
	return onBody(ScytheGesture.dazzle(age))
end

-- poses clés du corps lues une fois ; la pose du modèle est vide
local bodyPoses: { [string]: DeathViewmodelPose.Pose } = { [DeathLook.BIND] = {} }

-- Cette méthode permet de lire une pose clé du corps (ou d'un geste de voile) lorsqu'un geste est rendu sur le corps ;
-- la pose du modèle (BIND) est vide.
function DeathLook.keyPose(name: string): DeathViewmodelPose.Pose
	local pose = bodyPoses[name]
	if not pose then
		pose = DeathViewmodelPose.key(name)
		bodyPoses[name] = pose
	end
	return pose
end

-- Poses clés du corps où la main gauche pince la lame (essuie)
local WIPE_KEYS = { BodyWipeA = true, BodyWipeB = true }
-- prise de la main gauche sur la lame de chaque pose d'essuie (repère de la faux à sa place dans le modèle), calculée
-- une fois
local bladeHolds: { [string]: { wrist: Vector3, rotation: CFrame } } = {}

-- Cette méthode permet de relever où la main gauche pince la lame dans une pose d'essuie (poignet et rotation de la
-- main, repère de la faux à sa place dans le modèle).
local function bladeHold(name: string): { wrist: Vector3, rotation: CFrame }
	local hold = bladeHolds[name]
	if not hold then
		local d = DeathViewmodelPose.fk(DeathLook.keyPose(name))
		local scythe = d[DeathViewmodelPose.SCYTHE_BONE]
		hold = {
			wrist = scythe:Inverse() * (d.L_Hand * DeathViewmodelPose.BONE.L_Hand.head),
			rotation = scythe.Rotation:Inverse() * d.L_Hand.Rotation,
		}
		bladeHolds[name] = hold
	end
	return hold
end

-- Cette méthode permet de poser une image du coup ou de l'éblouie sur le corps (rotations locales des os) : poses
-- clés fondues, main gauche recollée à la faux tant qu'elle la tient (elle ne glisse pas entre deux poses clés).
function DeathLook.gesturePose(frame: ScytheGesture.Frame): DeathViewmodelPose.Pose
	local pose = DeathViewmodelPose.blend(DeathLook.keyPose(frame.from), DeathLook.keyPose(frame.to), frame.weight)
	local toBlade, fromBlade = WIPE_KEYS[frame.to], WIPE_KEYS[frame.from]
	if (toBlade or fromBlade) and not (toBlade and fromBlade) and frame.from ~= DeathLook.BIND then
		-- passage du manche à la lame (ou retour) : la main glisse le long de la faux, de sa prise sur le manche à sa
		-- prise sur la lame, au lieu de traverser l'air (revue de code : elle s'en écartait de 1,3 stud)
		local name = if toBlade then frame.to else frame.from
		-- part du chemin vers la lame (0 : prise du manche, 1 : prise de la lame)
		local w = if toBlade then frame.weight else 1 - frame.weight
		local blade = bladeHold(name)
		local wrist, rotation = blade.wrist, blade.rotation
		local heel = bladeHold("BodyWipeA")
		if name ~= "BodyWipeA" and w > 0.5 then
			-- prise plus loin sur la lame : la main passe par le talon (en ligne droite, elle coupait l'intérieur de la lame)
			local k = (w - 0.5) * 2
			wrist, rotation = heel.wrist:Lerp(blade.wrist, k), heel.rotation:Lerp(blade.rotation, k)
		elseif name ~= "BodyWipeA" then
			local k = w * 2
			wrist = DeathViewmodelPose.HOLD_WRIST:Lerp(heel.wrist, k)
			rotation = DeathViewmodelPose.HOLD_ROTATION:Lerp(heel.rotation, k)
		else
			wrist = DeathViewmodelPose.HOLD_WRIST:Lerp(blade.wrist, w)
			rotation = DeathViewmodelPose.HOLD_ROTATION:Lerp(blade.rotation, w)
		end
		DeathViewmodelPose.holdLeftAt(pose, 1, wrist, rotation)
	elseif frame.hold > 0 then
		DeathViewmodelPose.holdLeft(pose, frame.hold)
	end
	return pose
end

-- Cette méthode permet de tourner les os des bras autour de l'axe du corps (tête de Spine, verticale) lorsque le buste
-- tourne de `angle` radians (+ : vers la droite) ; modifie et renvoie `deltas`.
function DeathLook.twisted(deltas: { [string]: CFrame }, angle: number): { [string]: CFrame }
	-- Spine (pièce UpperTorso, soudée à la racine) reste en place, les épaules portent la rotation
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

-- Cette méthode permet de donner la part visible du trouble pour un mortel lorsque l'on sait si la Mort est dans le
-- faisceau d'une lampe torche (`inBeam`, attribut DeathInBeam) et à quelle distance du regard elle se tient : rien
-- hors du faisceau, pleinement de près dedans, plus rien au-delà de BEAM.far.
function DeathLook.beamSight(inBeam: boolean, distance: number): number
	if not inBeam then
		return 0
	end
	return 1 - smooth(DeathLook.BEAM.near, DeathLook.BEAM.far, distance)
end

-- Cette méthode permet de savoir si la Mort laisse des traces lorsque son état de voile est connu : voilée seulement
-- (en transition, révélée ou se voilant, c'est le vrai modèle et le signal qui comptent).
function DeathLook.leavesTraces(state: string?): boolean
	return state == nil or state == Veil.Veiled
end

-- Cette méthode permet de donner de combien l'éclat d'une lampe peut baisser au plus (0 à TRACES.flicker.depth)
-- lorsque la Mort voilée est à `distance` studs d'elle : rien au-delà du rayon, de plus en plus fort jusqu'à `full`.
function DeathLook.flickerDepth(distance: number): number
	local f = DeathLook.TRACES.flicker
	return f.depth * (1 - smooth(f.full, f.radius, distance))
end

-- Cette méthode permet de savoir si un mortel souffle de la buée lorsque la Mort voilée est à `distance` studs de lui.
function DeathLook.breathes(distance: number): boolean
	return distance <= DeathLook.TRACES.breath.radius
end

-- Cette méthode permet de donner l'allure d'une bouffée de buée `age` secondes après le souffle (durée `life`) lorsque
-- la buée du mortel est dessinée : opacité relative (0 à 1 : vite montée, lent effacement), montée et dispersion (0 à
-- 1, parts du chemin) ; nil une fois dissipée.
function DeathLook.puff(age: number, life: number): (number?, number, number)
	if age < 0 or age >= life then
		return nil, 1, 1
	end
	local u = age / life
	local opacity = smooth(0, 0.18, u) * (1 - smooth(0.3, 1, u))
	return opacity, 1 - (1 - u) ^ 2, u
end

-- Cette méthode permet de donner la transparence d'une trace de givre `age` secondes après le pas qui l'a posée : nette
-- au départ, effacée en TRACES.frost.life secondes (1 ensuite).
function DeathLook.frostTransparency(age: number): number
	local f = DeathLook.TRACES.frost
	return f.start + (1 - f.start) * smooth(0, f.life, age)
end

-- Cette méthode permet de donner le volume du frôlement pour un mortel lorsque la Mort voilée glisse à `speed` studs/s :
-- un souffle à peine audible immobile, plus fort quand elle file (le son lui-même s'éteint à TRACES.sound.radius).
function DeathLook.rustleVolume(speed: number): number
	local s = DeathLook.TRACES.sound
	return s.volume * (0.35 + 0.65 * math.clamp(speed / DeathRules.SPEED_VEILED, 0, 1))
end

-- Déplacement d'une frame à l'autre au-delà duquel la Mort a été téléportée (dissipée par un faisceau, reformée
-- ailleurs) : elle glisse à 22 studs/s au plus, moins de 5 studs même à 5 images par seconde ; JUMP_SPEED couvre une
-- frame plus longue (saccade du client). Après un saut, elle reste cachée JUMP_HOLD secondes, le temps que son état de
-- voile (remis à voilée par le serveur, Server.DeathController.veilNow) arrive : il peut arriver après sa position.
DeathLook.JUMP_DISTANCE = 12
DeathLook.JUMP_SPEED = 44
DeathLook.JUMP_HOLD = 0.6

-- Cette méthode permet de savoir si la Mort a été téléportée lorsque sa position change d'une frame à l'autre de durée
-- `dt` (nil : position inconnue, pas de saut).
function DeathLook.jumped(previous: Vector3?, current: Vector3?, dt: number): boolean
	if previous == nil or current == nil then
		return false
	end
	return (current - previous).Magnitude > math.max(DeathLook.JUMP_DISTANCE, DeathLook.JUMP_SPEED * dt)
end

-- Cette méthode permet de cacher tout ce qu'un mortel voit de la Mort lorsqu'elle vient d'être téléportée (couches
-- vides : ni corps, ni trouble).
function DeathLook.hidden(): Layers
	return { body = 1, fill = 1, glass = 1, modelSmoke = false }
end

-- Cette méthode permet de rapprocher une valeur de sa cible à chaque frame lorsqu'un fondu est en cours : `riseTime`
-- secondes pour aller de 0 à 1, `fallTime` pour redescendre (0 : immédiat).
function DeathLook.approach(current: number, target: number, riseTime: number, fallTime: number, dt: number): number
	local time = if target > current then riseTime else fallTime
	if time <= 0 then
		return target
	end
	local step = dt / time
	return math.clamp(current + math.clamp(target - current, -step, step), 0, 1)
end

export type Layers = {
	-- transparence locale du corps et de la faux (1 : invisible) ; 0 pour Self (Client.DeathView ne touche pas au
	-- corps du joueur Mort : la caméra à la première personne s'en charge)
	body: number,
	-- Self : transparence du voile noir de son corps (1 pour un mortel : aucun remplissage)
	fill: number,
	glass: number, -- transparence des volumes de verre du trouble dans un faisceau (1 : aucun)
	-- fumées du modèle lui-même (HemSmoke...) : coupées tant que le vrai corps n'est pas montré
	modelSmoke: boolean,
}

-- Cette méthode permet de calculer ce qu'il faut dessiner lorsque l'état de voile est rendu (`frame`, veilFrame) et que
-- la part visible du trouble pour ce regard est connue (`sight`, beamSight ; ignorée pour Self).
function DeathLook.layers(view: string, frame: VeilFrame, sight: number): Layers
	if view == DeathLook.View.Self then
		local v = DeathLook.SELF_VEIL
		return {
			body = 0,
			fill = v.veiled + (v.revealed - v.veiled) * frame.body,
			glass = 1,
			modelSmoke = true,
		}
	end
	local strength = math.clamp(frame.trouble * sight, 0, 1)
	return {
		body = 1 - frame.body,
		fill = 1,
		glass = 1 - (1 - DeathLook.BEAM.glass) * strength,
		modelSmoke = frame.body >= 0.5,
	}
end

-- Cette méthode permet de faire onduler l'air dans les volumes du trouble à l'instant `t` lorsque le trouble est posé :
-- chaque volume grossit et se resserre un peu, à son rythme (renvoie de nouvelles tailles, dans le même ordre).
function DeathLook.shimmer(sizes: { Vector3 }, t: number): { Vector3 }
	local s = DeathLook.SHIMMER
	local out = table.create(#sizes)
	for k, size in sizes do
		local a = 1 + s.amount * math.sin(s.speed * t + 1.9 * k)
		local b = 1 + s.amount * math.sin(s.speed * 0.83 * t + 2.7 * k + 1)
		out[k] = Vector3.new(size.X * a, size.Y * b, size.Z * a)
	end
	return out
end

export type Box = { cframe: CFrame, size: Vector3 }
export type Bounds = { bottom: number, top: number, radius: number }

-- Cette méthode permet de mesurer le corps dans le repère de sa racine lorsque le modèle apparaît ou change : bas et
-- haut (studs, axe Y de la racine) et rayon horizontal ; nil sans pièce visible.
function DeathLook.bounds(root: CFrame, boxes: { Box }): Bounds?
	local bottom, top, radius = math.huge, -math.huge, 0
	for _, box in boxes do
		local half = box.size / 2
		for _, x in { -half.X, half.X } do
			for _, y in { -half.Y, half.Y } do
				for _, z in { -half.Z, half.Z } do
					local p = root:PointToObjectSpace(box.cframe:PointToWorldSpace(Vector3.new(x, y, z)))
					bottom = math.min(bottom, p.Y)
					top = math.max(top, p.Y)
					radius = math.max(radius, Vector3.new(p.X, 0, p.Z).Magnitude)
				end
			end
		end
	end
	if bottom > top then
		return nil
	end
	return { bottom = bottom, top = top, radius = radius }
end

-- Volume du trouble dans un faisceau (#142, forme de la colonne d'ombre de #98) : des ellipsoïdes très recouvrants dont
-- la réunion donne un flanc lisse (revue : pas de pile de boules), rendus en verre (l'air ondule), sans remplissage. Du
-- sol au centre de la capuche, des couches serrées
-- (demi-hauteur OVERLAP fois leur écart) dont la largeur suit un profil lissé : évasé vers le sol, régulier, à peine
-- plus large aux épaules, rétréci vers la capuche ; leur centre suit les anneaux d'os de la robe (le bas ondule et
-- traîne avec la cape) puis la tête penchée ; une onde lente, différente à gauche et à droite, déforme doucement le
-- flanc (revue : pas une chaussette régulière). Au sommet, la pointe de capuche ; au sol, une jupe basse pas plus
-- large que le pied et, en glissant, une langue qui s'effile vers l'arrière.
-- Profil : demi-largeur en part de la hauteur sol -> sommet, à des hauteurs (part du sol au centre de la capuche) ;
-- profondeur (avant-arrière) en part de la largeur (la même partout : une capuche plus creuse que le corps faisait
-- une bosse de profil) ; dôme de la capuche sous le sommet (part de la hauteur) ; centre de la capuche (part de la
-- hauteur) ; onde du flanc (part de la largeur, période à droite et à gauche en secondes ; au plus une demi-onde sur
-- la hauteur) ; pointe (demi-hauteur en part de la hauteur, largeur en part de la capuche, penchée vers l'arrière en
-- radians) ; jupe (demi-largeur en part de la largeur du bas, demi-hauteur visible en studs) ; hauteur sous laquelle
-- les couches ne descendent pas (studs : pas d'ellipse nette posée sur le plancher) ; langue (demi-longueur par stud
-- de traîne, demi-largeur en part de la largeur du bas, demi-hauteur en studs) ; recul du bas par stud/s de vitesse et
-- au plus (studs).
DeathLook.COLUMN = table.freeze({
	LAYERS = 16,
	OVERLAP = 3,
	PROFILE = table.freeze({
		{ 0, 0.205 },
		{ 0.1, 0.176 },
		{ 0.3, 0.152 },
		{ 0.62, 0.158 },
		{ 0.82, 0.138 },
		{ 1, 0.098 },
	}),
	DEPTH = 0.8,
	DOME = 0.08,
	HEAD_AT = 0.83,
	WAVE = 0.035,
	WAVE_RIGHT = 4.1,
	WAVE_LEFT = 3.4,
	TIP = 0.1,
	TIP_WIDTH = 0.42,
	TIP_TILT = 0.3,
	SKIRT = 0.8,
	SKIRT_HEIGHT = 0.15,
	LIFT = 0.3,
	TAIL = 1.2,
	TAIL_WIDTH = 0.55,
	TAIL_HEIGHT = 0.12,
	TRAIL = 0.12,
	TRAIL_MAX = 1.8,
})

export type ColumnInput = {
	root: CFrame, -- racine du corps (position et cap)
	floorY: number, -- hauteur du sol sous la Mort
	top: number, -- hauteur du sommet du corps (capuche)
	hem: Vector3?, -- centre de l'anneau d'os du bas de la robe (monde), s'il y en a
	mid: Vector3?, -- centre de l'anneau d'os du milieu de la robe (monde)
	head: Vector3?, -- centre de la tête (seuls X et Z comptent : la tête penchée)
	velocity: Vector3,
	t: number,
}
export type Ellipsoid = { cframe: CFrame, size: Vector3 }
export type Column = {
	pieces: { Ellipsoid }, -- toujours le même nombre (DeathLook.columnPieces), dans le même ordre
}

-- Cette méthode permet de donner le nombre de morceaux de la colonne lorsque le rendu les crée : couches, pointe de
-- capuche, jupe et langue.
function DeathLook.columnPieces(): number
	return DeathLook.COLUMN.LAYERS + 3
end

-- Cette méthode permet de donner la demi-largeur de la colonne (part de la hauteur) à la hauteur u (0 au sol, 1 au
-- centre de la capuche) lorsque la colonne est posée : profil interpolé en douceur entre ses points (sans angle).
function DeathLook.columnWidth(u: number): number
	local profile = DeathLook.COLUMN.PROFILE
	if u <= profile[1][1] then
		return profile[1][2]
	end
	for k = 2, #profile do
		local a, b = profile[k - 1], profile[k]
		if u <= b[1] then
			local f = (u - a[1]) / (b[1] - a[1])
			f = f * f * (3 - 2 * f)
			return a[2] + (b[2] - a[2]) * f
		end
	end
	return profile[#profile][2]
end

-- Cette méthode permet d'interpoler la position horizontale du centre de la colonne à la hauteur y lorsque la colonne
-- est posée, entre des points triés du bas vers le haut.
local function spineAt(points: { Vector3 }, y: number): Vector3
	if y <= points[1].Y then
		return Vector3.new(points[1].X, y, points[1].Z)
	end
	for k = 2, #points do
		local a, b = points[k - 1], points[k]
		if y <= b.Y then
			local span = b.Y - a.Y
			local f = if span > 1e-6 then (y - a.Y) / span else 1
			local p = a:Lerp(b, f)
			return Vector3.new(p.X, y, p.Z)
		end
	end
	local last = points[#points]
	return Vector3.new(last.X, y, last.Z)
end

-- Cette méthode permet de placer le volume du trouble à l'instant t lorsqu'un mortel voit la Mort voilée dans un
-- faisceau : ellipsoïdes (repère et taille), en coordonnées monde.
function DeathLook.column(input: ColumnInput): Column
	local C = DeathLook.COLUMN
	local root = input.root
	local up = Vector3.yAxis
	local look = Vector3.new(root.LookVector.X, 0, root.LookVector.Z)
	look = if look.Magnitude > 1e-6 then look.Unit else Vector3.new(0, 0, -1)
	local right = look:Cross(up)
	local heading = CFrame.fromMatrix(Vector3.zero, right, up, -look)
	local floorY = input.floorY
	local height = math.max(input.top - floorY, 2)
	local t = input.t

	local flat = Vector3.new(input.velocity.X, 0, input.velocity.Z)
	local speed = flat.Magnitude
	local back = if speed > 0.05 then -flat.Unit else -look
	local trail = math.min(speed * C.TRAIL, C.TRAIL_MAX)

	local center = root.Position
	local headY = floorY + C.HEAD_AT * height
	local headFlat = if input.head then input.head else center
	local head = Vector3.new(headFlat.X, headY, headFlat.Z)
	local shoulderY = floorY + 0.62 * C.HEAD_AT * height
	local shoulder = Vector3.new(center.X, shoulderY, center.Z)
	-- le bas suit l'anneau d'os de l'ourlet (ondulation, traîne de la cape) et recule encore avec la vitesse
	local hem = input.hem or Vector3.new(center.X, floorY + 0.15 * height, center.Z)
	local foot = Vector3.new(hem.X, floorY, hem.Z) + back * trail * 0.6
	local points = { foot }
	if hem.Y > floorY + 0.05 and hem.Y < shoulderY - 0.05 then
		table.insert(points, hem)
	end
	if input.mid and input.mid.Y > hem.Y + 0.05 and input.mid.Y < shoulderY - 0.05 then
		table.insert(points, input.mid)
	end
	table.insert(points, shoulder)
	table.insert(points, head)

	local pieces = {}
	-- Couches du sol au centre de la capuche : écartées de `step`, demi-hauteur OVERLAP step (creux entre deux
	-- couches : moins de 1,5 % de la largeur), sans dépasser le dôme de la capuche, sous le sommet (la pointe en sort) ;
	-- onde lente : chaque bord (droite, gauche) avance ou recule de WAVE de la largeur, à son rythme ; la couche se
	-- décale et s'élargit d'autant (bord droit w0 (1 + aR), bord gauche w0 (1 + aL))
	local step = (headY - floorY) / (C.LAYERS - 1)
	for i = 0, C.LAYERS - 1 do
		local u = i / (C.LAYERS - 1)
		local w0 = DeathLook.columnWidth(u) * height
		local aR = C.WAVE * math.sin(2 * math.pi * t / C.WAVE_RIGHT + math.pi * 0.9 * u + 0.4)
		local aL = C.WAVE * math.sin(2 * math.pi * t / C.WAVE_LEFT + math.pi * u + 2.3)
		local w = w0 * (1 + (aR + aL) / 2)
		local depth = w * C.DEPTH
		local at = spineAt(points, floorY + u * (headY - floorY)) + right * w0 * (aR - aL) / 2
		local half = math.min(C.OVERLAP * step, input.top - C.DOME * height - at.Y)
		-- pied relevé : le bas de la couche s'arrête à LIFT du sol, son haut ne bouge pas
		local low = floorY + C.LIFT
		if at.Y - half < low then
			local topY = at.Y + half
			at = Vector3.new(at.X, (low + topY) / 2, at.Z)
			half = (topY - low) / 2
		end
		table.insert(pieces, {
			cframe = CFrame.new(at) * heading,
			size = Vector3.new(2 * w, 2 * half, 2 * depth),
		})
	end

	-- Pointe de capuche, un peu en arrière, son sommet au sommet du corps
	local hoodW = C.PROFILE[#C.PROFILE][2] * height
	local tipH = C.TIP * height
	local tipAt = Vector3.new(head.X, input.top - tipH, head.Z) - look * hoodW * 0.25
	table.insert(pieces, {
		cframe = CFrame.new(tipAt) * heading * CFrame.Angles(C.TIP_TILT, 0, 0),
		size = Vector3.new(2 * hoodW * C.TIP_WIDTH, 2 * tipH, 2 * hoodW * C.TIP_WIDTH * 1.2),
	})

	-- Jupe : basse, pas plus large que le bas, sous la Mort
	local baseW = C.PROFILE[1][2] * height
	local skirtW = baseW * C.SKIRT
	local footAt = Vector3.new(foot.X, floorY, foot.Z)
	table.insert(pieces, {
		cframe = CFrame.lookAt(footAt, footAt + back),
		size = Vector3.new(2 * skirtW, 2 * C.SKIRT_HEIGHT, 2 * skirtW * C.DEPTH),
	})
	-- Langue : en glissant, une ellipse longue et étroite qui part de sous la jupe et s'effile en pointe vers l'arrière ;
	-- immobile, réduite à rien sous le pied
	local grow = math.clamp(trail / 0.5, 0, 1)
	local tailHalf = math.max(trail * C.TAIL, 0.025)
	local tailW = math.max(baseW * C.TAIL_WIDTH * grow, 0.025)
	local tailAt = footAt + back * (tailHalf + skirtW * C.DEPTH * 0.3)
	table.insert(pieces, {
		cframe = CFrame.lookAt(tailAt, tailAt + back),
		size = Vector3.new(2 * tailW, 2 * C.TAIL_HEIGHT, 2 * tailHalf),
	})

	return { pieces = pieces }
end

return DeathLook
