-- Rendu du faisceau de lampe torche côté client (#68), logique pure (testable sous Lune) : d'où vient l'orientation du
-- faisceau (caméra pour le porteur, regard reçu pour les autres, tête sinon), d'où part la lampe, et interpolation du
-- faisceau des autres entre deux regards reçus. La règle (cône, portée, dissipation) reste dans Shared.Flashlight,
-- appliquée par Server.FlashlightService ; Client.Flashlight affiche.
local FlashlightBeam = {}

-- Source de l'orientation d'un faisceau affiché
FlashlightBeam.Source = table.freeze({
	Camera = "Camera", -- porteur local : sa caméra, à chaque image
	Aim = "Aim", -- autre mortel : son regard publié par le serveur (attribut FlashlightLook), interpolé
	Head = "Head", -- aucun regard connu (faux mortel de debug, lampe tout juste allumée) : devant la tête
})
-- Faisceau vu des autres : secondes pour rejoindre un regard reçu. Le regard arrive au plus Flashlight.AIM_RATE (15)
-- fois par seconde, soit toutes les 0,067 s : un peu plus long, le faisceau glisse sans s'arrêter entre deux regards
FlashlightBeam.INTERP_TIME = 0.1
-- Caméra à moins de FIRST_PERSON_RANGE studs de la tête : première personne, la lampe est tenue depuis l'œil
FlashlightBeam.FIRST_PERSON_RANGE = 2

-- Cette méthode permet de choisir d'où vient l'orientation d'un faisceau lorsque le client l'affiche : sa caméra pour le
-- joueur local, le regard reçu pour un autre, la tête si aucun regard n'est connu.
function FlashlightBeam.sourceFor(isLocal: boolean, aim: Vector3?): string
	if isLocal then
		return FlashlightBeam.Source.Camera
	end
	if aim ~= nil then
		return FlashlightBeam.Source.Aim
	end
	return FlashlightBeam.Source.Head
end

-- Cette méthode permet de donner le repère d'où le porteur local tient sa lampe lorsque son faisceau est posé : l'œil
-- (caméra), tourné comme elle à l'horizontale, en première personne ; la tête sinon. Indépendant de la tête animée.
function FlashlightBeam.holdFrame(camera: CFrame, head: CFrame): CFrame
	if (camera.Position - head.Position).Magnitude > FlashlightBeam.FIRST_PERSON_RANGE then
		return head
	end
	-- Lacet lu sur le vecteur droit, toujours horizontal (caméra sans roulis), même en regardant à la verticale
	local right = camera.RightVector
	return CFrame.new(camera.Position) * CFrame.Angles(0, math.atan2(-right.Z, right.X), 0)
end

-- Cette méthode permet de trouver d'où part le faisceau lorsqu'il est posé : la lampe tenue (`offset` dans le repère
-- `frame`), ou le centre du repère si un mur les sépare (`clear(a, b)` : rien entre deux points), comme le serveur.
function FlashlightBeam.origin(frame: CFrame, offset: CFrame, clear: (Vector3, Vector3) -> boolean): Vector3
	local center = frame.Position
	local held = (frame * offset).Position
	return if clear(center, held) then held else center
end

-- Cette méthode permet d'interpoler deux directions unitaires sur l'arc qui les joint lorsque le faisceau glisse d'un
-- regard à l'autre (vitesse angulaire constante) ; `t` de 0 (a) à 1 (b).
function FlashlightBeam.slerp(a: Vector3, b: Vector3, t: number): Vector3
	local cos = math.clamp(a:Dot(b), -1, 1)
	local angle = math.acos(cos)
	if angle < 1e-4 then
		return b
	end
	if math.pi - angle < 1e-4 then
		-- Demi-tour : aucun arc privilégié, on passe par la verticale (ou par X si a est vertical)
		local axis = if math.abs(a.Y) < 0.9 then Vector3.new(0, 1, 0) else Vector3.new(1, 0, 0)
		local side = (axis - a * a:Dot(axis)).Unit
		return (a * math.cos(angle * t) + side * math.sin(angle * t)).Unit
	end
	local s = math.sin(angle)
	return (a * (math.sin((1 - t) * angle) / s) + b * (math.sin(t * angle) / s)).Unit
end

-- `received` : regard tel que reçu, comparé tel quel (`to` est normalisé, ses derniers bits peuvent différer)
export type Smoother = { from: Vector3, to: Vector3, current: Vector3, elapsed: number, received: Vector3? }

-- Cette méthode permet de créer le lissage du faisceau d'un autre mortel lorsque le client le voit allumé, posé sur
-- une direction de départ.
function FlashlightBeam.newSmoother(look: Vector3): Smoother
	return { from = look, to = look, current = look, elapsed = FlashlightBeam.INTERP_TIME, received = nil }
end

-- Cette méthode permet de viser un nouveau regard reçu lorsque l'attribut change : le faisceau part d'où il est
-- affiché (jamais de saut) ; le même regard, relu à chaque image, ne relance rien.
function FlashlightBeam.retarget(smoother: Smoother, target: Vector3)
	if target == smoother.received then
		return
	end
	smoother.received = target
	smoother.from = smoother.current
	smoother.to = target.Unit
	smoother.elapsed = 0
end

-- Cette méthode permet d'avancer le faisceau lissé d'une image de `dt` secondes lorsque le client l'affiche ; renvoie
-- la direction à afficher.
function FlashlightBeam.advance(smoother: Smoother, dt: number): Vector3
	smoother.elapsed = math.min(smoother.elapsed + dt, FlashlightBeam.INTERP_TIME)
	smoother.current = FlashlightBeam.slerp(smoother.from, smoother.to, smoother.elapsed / FlashlightBeam.INTERP_TIME)
	return smoother.current
end

return FlashlightBeam
