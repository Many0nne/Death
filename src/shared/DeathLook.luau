-- Rendu de la Mort selon qui la regarde (#80, voilée / révélée #142, docs/design.md « La Mort ») : règles pures lues à
-- chaque frame par Client.DeathView (transparences, trouble) et Client.CloakAnimator (gestes du corps, cape),
-- indépendantes du modèle (la faux, `Scythe`, est retrouvée par son nom).
-- - Un mortel : voilée, un trouble (l'air ondule dans le volume de la silhouette, à peine devinable, un filet de fumée
--   au ras du sol et quelques braises) : presque rien dans le noir, lisible de près dans une zone éclairée ; révélée,
--   le vrai modèle et la faux. Les transitions sont calées sur le geste (veilFrame) : en se révélant, la capuche se
--   rabat, la cape se déploie et la silhouette sort du trouble ; en se voilant, la cape s'enroule et la silhouette se
--   dissout dans le trouble.
-- - La Mort elle-même (vue libre, hors première personne) : son corps et sa faux toujours visibles, voilés de noir
--   tant qu'elle est voilée, pleins révélée.
local DeathRules = require(script.Parent.DeathRules)

local DeathLook = {}

local Veil = DeathRules.Veil

-- Qui regarde : la Mort elle-même ou un autre joueur (mortel, spectateur)
DeathLook.View = table.freeze({ Self = "Self", Mortal = "Mortal" })

-- Voile de la Mort sur son propre corps (transparence du remplissage) : voilée / révélée
DeathLook.SELF_VEIL = table.freeze({ veiled = 0.6, revealed = 0.05 })

-- Trouble vu d'un mortel (#142) : part visible selon la lumière sur la Mort (attribut DeathLit) et la distance au
-- regard. Éclairée : pleinement lisible jusqu'à `near` studs, plus rien à `far` ; dans le noir : au plus `dark`, et
-- seulement tout près.
DeathLook.TROUBLE_SIGHT = table.freeze({
	lit = table.freeze({ amount = 1, near = 15, far = 25 }),
	dark = table.freeze({ amount = 0.15, near = 6, far = 14 }),
})
-- Rendu du trouble à pleine force : transparence des volumes de verre (le matériau Glass déforme ce qu'il y a
-- derrière : l'air ondule) et du remplissage sombre qui laisse deviner la silhouette ; la poussée de la révélation
-- monte au-delà de 1 (`swell`)
DeathLook.TROUBLE = table.freeze({ glass = 0.8, fill = 0.88, swell = 1.5 })
-- Ondulation rapide de l'air (en plus de l'onde lente du flanc) : part de la taille de chaque volume, pulsation (rad/s)
DeathLook.SHIMMER = table.freeze({ amount = 0.05, speed = 7.3 })

-- Cette méthode permet de lisser une montée de 0 à 1 entre `a` et `b` (secondes) lorsqu'un geste est calé dans le
-- temps.
local function smooth(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end
DeathLook.smooth = smooth

-- Gestes du corps vus d'un mortel (poses clés du viewmodel, Shared.DeathViewmodelKeys, posées sur le corps ; "Bind" :
-- pose du modèle), aux instants (secondes depuis le début de la transition) : la révélation (DeathRules.REVEAL_TIME)
-- monte la main gauche à la capuche, la rabat en arrière, ouvre le bras pendant que la faux se dresse, puis revient ;
-- le voile (DeathRules.VEIL_TIME) referme la cape de la main gauche devant le corps, puis revient pendant que la
-- silhouette se dissout.
DeathLook.REVEAL_KEYS = table.freeze({
	{ at = 0, pose = "Bind" },
	{ at = 0.3, pose = "HoodGrab" },
	{ at = 0.55, pose = "HoodThrow" },
	{ at = 0.85, pose = "ScytheRaise" },
	{ at = 1.2, pose = "Bind" },
})
DeathLook.VEIL_KEYS = table.freeze({
	{ at = 0, pose = "Bind" },
	{ at = 0.3, pose = "VeilStart" },
	{ at = 0.75, pose = "VeilSweep" },
	{ at = 1.1, pose = "VeilSweep" },
	{ at = 1.6, pose = "Bind" },
})

export type VeilFrame = {
	body: number, -- part visible du vrai modèle (0 : caché, 1 : plein)
	trouble: number, -- force du trouble (0 : aucun, 1 : voilée ; plus pendant la poussée de la révélation)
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
-- son début (DeathRules.veilProgress fois la durée) : part du vrai modèle, force du trouble, cape déployée ou enroulée,
-- geste. Révélation : le trouble enfle (l'air se déchire) pendant que la main monte à la capuche, la silhouette en sort
-- pendant que la capuche se rabat et que la cape se déploie, la faux se dresse. Voile : la cape s'enroule pendant que la
-- main la referme, puis la silhouette se dissout dans le trouble.
function DeathLook.veilFrame(state: string?, age: number): VeilFrame
	if state == Veil.Revealing then
		local from, to, w = DeathLook.keyAt(DeathLook.REVEAL_KEYS, age)
		local swell = DeathLook.TROUBLE.swell - 1
		return {
			body = smooth(0.2, 0.8, age),
			trouble = (1 + swell * smooth(0.05, 0.3, age)) * (1 - smooth(0.35, 0.9, age)),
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
			trouble = smooth(0.5, 1.1, age),
			flare = 0,
			wrap = smooth(0.15, 0.75, age) * (1 - smooth(1.4, 2, age)),
			from = from,
			to = to,
			weight = w,
		}
	elseif state == Veil.Revealed then
		return { body = 1, trouble = 0, flare = 0, wrap = 0, from = "Bind", to = "Bind", weight = 0 }
	end
	return { body = 0, trouble = 1, flare = 0, wrap = 0, from = "Bind", to = "Bind", weight = 0 }
end

-- Cette méthode permet de donner la part visible du trouble pour un mortel lorsque la lumière sur la Mort (`lit`) et
-- la distance au regard sont connues : lisible de près dans une zone éclairée, presque rien dans le noir.
function DeathLook.troubleSight(lit: boolean, distance: number): number
	local s = if lit then DeathLook.TROUBLE_SIGHT.lit else DeathLook.TROUBLE_SIGHT.dark
	return s.amount * (1 - smooth(s.near, s.far, distance))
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
-- vides : ni corps, ni trouble, ni fumée).
function DeathLook.hidden(): Layers
	return { body = 1, fill = 1, glass = 1, smoke = 0, modelSmoke = false }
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
	-- Self : transparence du voile noir de son corps ; mortel : remplissage sombre du trouble (1 : aucun)
	fill: number,
	glass: number, -- transparence des volumes de verre du trouble (1 : aucun)
	smoke: number, -- part (0 à 1) du filet de fumée et des braises du trouble
	-- fumées du modèle lui-même (HemSmoke...) : coupées tant que le vrai corps n'est pas montré
	modelSmoke: boolean,
}

-- Cette méthode permet de calculer ce qu'il faut dessiner lorsque l'état de voile est rendu (`frame`, veilFrame) et que
-- la part visible du trouble pour ce regard est connue (`sight`, troubleSight ; ignorée pour Self).
function DeathLook.layers(view: string, frame: VeilFrame, sight: number): Layers
	if view == DeathLook.View.Self then
		local v = DeathLook.SELF_VEIL
		return {
			body = 0,
			fill = v.veiled + (v.revealed - v.veiled) * frame.body,
			glass = 1,
			smoke = 0,
			modelSmoke = true,
		}
	end
	local t = DeathLook.TROUBLE
	local strength = math.clamp(frame.trouble * sight, 0, t.swell)
	return {
		body = 1 - frame.body,
		fill = 1 - math.min((1 - t.fill) * strength, 1),
		glass = 1 - math.min((1 - t.glass) * strength, 1),
		-- le filet de fumée et les braises suivent la vue, comme le verre : presque rien dans le noir ni au loin
		smoke = math.clamp(frame.trouble * sight, 0, 1),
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

-- Volume du trouble vu d'un mortel (#142, forme de la colonne d'ombre de #98) : des ellipsoïdes très recouvrants dont
-- la réunion donne un flanc lisse (revue : pas de pile de boules), rendus en verre (l'air ondule) sous un remplissage
-- sombre à peine visible. Du sol au centre de la capuche, des couches serrées
-- (demi-hauteur OVERLAP fois leur écart) dont la largeur suit un profil lissé : évasé vers le sol, régulier, à peine
-- plus large aux épaules, rétréci vers la capuche ; leur centre suit les anneaux d'os de la robe (le bas ondule et
-- traîne avec la cape) puis la tête penchée ; une onde lente, différente à gauche et à droite, déforme doucement le
-- flanc (revue : pas une chaussette régulière). Au sommet, la pointe de capuche ; au sol, une jupe basse pas plus
-- large que le pied et, en glissant, une langue qui s'effile vers l'arrière (fondues dans la fumée du sol). Le bord
-- bouillonne par la fumée (Client.DeathView), pas par la géométrie.
-- Profil : demi-largeur en part de la hauteur sol -> sommet, à des hauteurs (part du sol au centre de la capuche) ;
-- profondeur (avant-arrière) en part de la largeur (la même partout : une capuche plus creuse que le corps faisait
-- une bosse de profil) ; dôme de la capuche sous le sommet (part de la hauteur) ; centre de la capuche (part de la
-- hauteur) ; onde du flanc (part de la largeur, période à droite et à gauche en secondes ; au plus une demi-onde sur
-- la hauteur) ; pointe (demi-hauteur en part de la hauteur, largeur en part de la capuche, penchée vers l'arrière en
-- radians) ; jupe (demi-largeur en part de la largeur du bas, demi-hauteur visible en studs) ; hauteur sous laquelle
-- les couches ne descendent pas (studs : le pied se perd dans la fumée du sol au lieu de toucher le plancher en ellipse
-- nette) ; langue (demi-longueur
-- par stud de traîne, demi-largeur en part de la largeur du bas, demi-hauteur en studs) ; recul du bas par stud/s de
-- vitesse et au plus (studs) ; flancs de fumée (bandes, en part du sol au centre de la capuche : sous les épaules).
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
	FLANK_BANDS = table.freeze({ table.freeze({ 0.04, 0.32 }), table.freeze({ 0.32, 0.55 }) }),
})

export type ColumnInput = {
	root: CFrame, -- racine du corps (position et cap)
	floorY: number, -- hauteur du sol sous la Mort
	top: number, -- hauteur du sommet du corps (capuche)
	hem: Vector3?, -- centre de l'anneau d'os du bas de la robe (monde), s'il y en a
	mid: Vector3?, -- centre de l'anneau d'os du milieu de la robe (monde)
	head: Vector3?, -- centre de la tête (seuls X et Z comptent : la tête penchée)
	camera: Vector3?, -- position de la caméra : les fumées du bord partent des flancs tels qu'elle les voit
	velocity: Vector3,
	t: number,
}
export type Ellipsoid = { cframe: CFrame, size: Vector3 }
export type Column = {
	pieces: { Ellipsoid }, -- toujours le même nombre (DeathLook.columnPieces), dans le même ordre
	-- volumes des fumées du bord, vus de la caméra : bas gauche, bas droit, haut gauche, haut droit ; l'axe X de chacun
	-- pointe vers l'extérieur de la silhouette
	flanks: { Ellipsoid },
	body: Ellipsoid, -- volume de la colonne, d'où part la déchirure
	tail: Ellipsoid, -- volume de la langue, d'où part la fumée qui la couvre en glissant
	floor: Ellipsoid, -- volume au ras du sol (la jupe), d'où partent la fumée qui lèche le sol et les braises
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

-- Cette méthode permet de placer le volume du trouble à l'instant t lorsqu'un mortel voit la Mort voilée : ellipsoïdes
-- (repère et taille) et volumes des fumées, en coordonnées monde.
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

	-- Flancs vus de la caméra (sans caméra : côtés de la Mort), en deux bandes sous les épaules (revue : pas de fumée
	-- en cornes autour de la capuche) ; chacun posé juste en deçà du bord de la silhouette, son axe X vers l'extérieur
	local side = right
	if input.camera then
		local view = Vector3.new(center.X - input.camera.X, 0, center.Z - input.camera.Z)
		if view.Magnitude > 1e-3 then
			side = view.Unit:Cross(up)
		end
	end
	-- Cette méthode permet de donner le rayon de la silhouette dans la direction `dir` à la hauteur u lorsque les flancs
	-- sont posés (ellipse de la couche, profondeur comprise).
	local function radius(dir: Vector3, u: number): number
		local w = DeathLook.columnWidth(u) * height
		return w * math.sqrt(dir:Dot(right) ^ 2 + (C.DEPTH * dir:Dot(look)) ^ 2)
	end
	local flanks = {}
	for _, band in C.FLANK_BANDS do
		local u0, u1 = band[1], band[2]
		local uMid = (u0 + u1) / 2
		for _, sign in { -1, 1 } do
			local out = side * sign
			local y = floorY + uMid * (headY - floorY)
			local at = spineAt(points, y) + out * radius(out, uMid) * 0.92
			table.insert(flanks, {
				cframe = CFrame.fromMatrix(at, out, up, out:Cross(up)),
				size = Vector3.new(0.3, (u1 - u0) * (headY - floorY), 0.8),
			})
		end
	end

	local bodyW = 2 * C.PROFILE[4][2] * height
	local bodyMid = spineAt(points, (floorY + shoulderY) / 2)
	return {
		pieces = pieces,
		flanks = flanks,
		body = {
			cframe = CFrame.new(bodyMid) * heading,
			size = Vector3.new(bodyW, shoulderY - floorY, bodyW * C.DEPTH),
		},
		-- disque plus large que le pied, un peu au-dessus du sol : près de la moitié de la fumée qui y naît est hors du
		-- pied, devant compris, et casse son bord (au ras du sol, le plancher en cachait la moitié basse ; posée sur la
		-- colonne, elle disparaît sous son remplissage)
		floor = {
			cframe = CFrame.new(footAt + up * 0.35) * heading,
			size = Vector3.new(2 * baseW * 1.35, 0.2, 2 * baseW * C.DEPTH * 1.35),
		},
		tail = {
			cframe = CFrame.lookAt(tailAt + up * 0.15, tailAt + up * 0.15 + back),
			size = Vector3.new(2 * tailW, 0.3, 2 * tailHalf),
		},
	}
end

return DeathLook
