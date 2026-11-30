-- Mouvement de la manche de la Mort (#111) : le pan qui pend sous l'avant-bras et l'ourlet du poignet portent deux os
-- (`<côté>_Sleeve1`, `<côté>_Sleeve2`, sous l'avant-bras, tools/blender/death/veil.py). Logique pure, testée en Lune ;
-- appliquée par Client.DeathViewmodel (première personne) et Client.CloakAnimator (Mort vue par un mortel), avec les
-- mêmes réglages : les deux vues ont le même tissu.
--
-- Chaque manche est une chaîne de deux points (milieu du pan, bas de l'ourlet) suspendue à la tête de l'os Sleeve1, sur
-- l'axe de l'avant-bras. Les points vivent dans le monde (le repère où le bras bouge) : le bras les entraîne par un
-- ressort vers leur place de repos dans le repère de l'avant-bras, et ils gardent leur élan. D'où, sans rien coder par
-- geste :
-- - traîne : l'air freine le tissu, la manche part à l'opposé du déplacement (marche, course) ;
-- - retard : quand le bras accélère ou tourne (geste, rotation de la caméra), le pan suit avec un temps de retard puis
--   oscille un peu ;
-- - pesanteur : bras levé, le pan retombe vers le bas (écart à la pose de repos du modèle, où il pend déjà) ;
-- - ondulation : un souffle lent fait bouger le pan même immobile (la Mort n'est jamais figée, comme sa robe).
-- Résultat : la rotation de chaque os (autour de sa tête, axes du repère de repos de son parent), bornée.

local SleeveMotion = {}

SleeveMotion.PARAMS = table.freeze({
	stiffness = 60, -- rappel vers la place de repos (1/s², par stud d'écart)
	damping = 6, -- amortissement de la vitesse relative au bras (1/s)
	drag = 3.2, -- frottement de l'air (1/s) : traîne à l'opposé du déplacement
	gravity = 28, -- pesanteur ajoutée quand le bras n'est plus dans sa pose de repos (studs/s²)
	breeze = 2.4, -- souffle lent (studs/s²)
	breezeFrequency = 0.4, -- Hz
	maxAngle = math.rad(55), -- rotation maximale de chaque os depuis sa pose de repos
	step = 1 / 120, -- pas d'intégration (secondes)
	maxDt = 0.1, -- au-delà (image figée, onglet en arrière-plan), le temps écoulé est tronqué
	snap = 1.5, -- studs : au-delà d'un tel saut de la manche en une image (téléport, réapparition, corps resté caché),
	-- la chaîne repart de sa place de repos au lieu de balancer (constaté dans Studio : bot téléporté, pan bloqué à 55°)
})
local PARAMS = SleeveMotion.PARAMS

local DOWN = Vector3.new(0, -1, 0)

export type Chain = {
	head: Vector3, -- tête de Sleeve1 (repère de repos du parent)
	rest: { Vector3 }, -- milieu et bas de la chaîne au repos (même repère)
	lengths: { number },
	points: { Vector3 }?, -- positions dans le monde (nil avant le premier pas)
	velocities: { Vector3 },
	targets: { Vector3 }?, -- places de repos dans le monde au pas précédent
	pivot: Vector3?, -- tête de Sleeve1 dans le monde au pas précédent
	phase: number,
	q1: CFrame,
	q2: CFrame,
}

-- Cette méthode permet de créer la chaîne d'une manche lorsque ses os sont relevés : tête de Sleeve1, tête de Sleeve2
-- (milieu) et queue de Sleeve2 (bas de l'ourlet), dans le repère de repos du parent (racine du modèle) ; `phase`
-- décale le souffle d'une manche à l'autre.
function SleeveMotion.new(head: Vector3, mid: Vector3, hem: Vector3, phase: number): Chain
	return {
		head = head,
		rest = { mid, hem },
		lengths = { (mid - head).Magnitude, (hem - mid).Magnitude },
		points = nil,
		velocities = { Vector3.zero, Vector3.zero },
		targets = nil,
		pivot = nil,
		phase = phase,
		q1 = CFrame.identity,
		q2 = CFrame.identity,
	}
end

-- Cette méthode permet de donner la plus petite rotation qui amène la direction `a` sur `b`, bornée à `limit` radians.
local function turn(a: Vector3, b: Vector3, limit: number): CFrame
	local ua, ub = a.Unit, b.Unit
	local axis = ua:Cross(ub)
	if axis.Magnitude < 1e-6 then
		return CFrame.identity
	end
	local angle = math.min(math.acos(math.clamp(ua:Dot(ub), -1, 1)), limit)
	return CFrame.fromAxisAngle(axis.Unit, angle)
end

-- Cette méthode permet d'avancer la chaîne de `dt` secondes lorsque l'image est calculée : `frame` est le repère du
-- parent dans le monde (repère de repos du parent -> monde : la racine du modèle composée du déplacement de
-- l'avant-bras), `t` l'horloge. Met à jour les rotations des deux os (chain.q1, chain.q2).
function SleeveMotion.step(chain: Chain, dt: number, frame: CFrame, t: number)
	local targets = { frame * chain.rest[1], frame * chain.rest[2] }
	local pivot = frame * chain.head
	if
		chain.points == nil
		or chain.targets == nil
		or chain.pivot == nil
		or ((chain.pivot :: Vector3) - pivot).Magnitude > PARAMS.snap
	then
		chain.points = { targets[1], targets[2] }
		chain.targets = targets
		chain.pivot = pivot
		chain.velocities = { Vector3.zero, Vector3.zero }
		chain.q1, chain.q2 = CFrame.identity, CFrame.identity
		return
	end
	local points = chain.points :: { Vector3 }
	local prev = chain.targets :: { Vector3 }
	local total = math.clamp(dt, 0, PARAMS.maxDt)
	local n = math.max(1, math.ceil(total / PARAMS.step - 1e-6))
	local h = total / n
	-- pesanteur : écart entre le bas du monde et le bas de la pose de repos vu dans le repère du bras
	local sag = (DOWN - frame:VectorToWorldSpace(DOWN)) * PARAMS.gravity
	local prevPivot = chain.pivot :: Vector3
	for k = 1, n do
		local a = k / n
		local w = 2 * math.pi * PARAMS.breezeFrequency
		local tk = t - total + h * k
		local breeze = Vector3.new(
			math.sin(w * tk + chain.phase),
			0.3 * math.sin(0.7 * w * tk + 2 * chain.phase),
			math.cos(0.8 * w * tk + 1.3 * chain.phase)
		) * PARAMS.breeze
		local p0 = prevPivot:Lerp(pivot, a)
		for i = 1, 2 do
			local target = prev[i]:Lerp(targets[i], a)
			local targetVelocity = if total > 0 then (targets[i] - prev[i]) / total else Vector3.zero
			local v = chain.velocities[i]
			local acc = (target - points[i]) * PARAMS.stiffness
				- (v - targetVelocity) * PARAMS.damping
				- v * PARAMS.drag
				+ sag
				+ breeze * (i * 0.5 + 0.5)
			v += acc * h
			local x = points[i] + v * h
			-- longueur gardée : le tissu ne s'étire pas
			local anchor = if i == 1 then p0 else points[1]
			local d = x - anchor
			if d.Magnitude > 1e-6 then
				x = anchor + d.Unit * chain.lengths[i]
			end
			chain.velocities[i] = (x - points[i]) / h
			points[i] = x
		end
	end
	chain.targets = targets
	chain.pivot = pivot
	-- rotations, bornées (le pan ne remonte pas dans le bras) ; points ramenés sur la chaîne bornée
	local inv = frame:Inverse()
	local d1 = inv:VectorToWorldSpace(points[1] - pivot)
	local q1 = turn(chain.rest[1] - chain.head, d1, PARAMS.maxAngle)
	local d2 = q1:Inverse() * inv:VectorToWorldSpace(points[2] - points[1])
	local q2 = turn(chain.rest[2] - chain.rest[1], d2, PARAMS.maxAngle)
	chain.q1, chain.q2 = q1, q2
end

-- Cette méthode permet de donner l'angle (radians) dont le bas de l'ourlet s'écarte de sa place de repos, vu de la tête
-- de Sleeve1 (mesures et tests).
function SleeveMotion.swing(chain: Chain): number
	local rest = chain.rest[2] - chain.head
	local mid = chain.head + chain.q1 * (chain.rest[1] - chain.head)
	local hem = mid + chain.q1 * chain.q2 * (chain.rest[2] - chain.rest[1])
	local now = hem - chain.head
	return math.acos(math.clamp(rest.Unit:Dot(now.Unit), -1, 1))
end

return SleeveMotion
