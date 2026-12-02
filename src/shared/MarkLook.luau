-- Ce que voit un mortel frappé par la faux (#144), règles pures (testables sous Lune), rendues par Client.MarkView :
-- - marqué : l'écran se teinte de gris (couleurs presque éteintes) tant qu'il l'est, avec un fondu ;
-- - 1er coup : il trébuche (la vue plonge et penche brièvement, sans chute) ;
-- - 2e coup : il chute en agonie (la vue tombe vers le sol et se couche, puis se redresse à demi : il rampe).
-- Gestes provisoires (#150 fera l'animation définitive du coup) ; valeurs de départ.
local MarkLook = {}

-- Teinte grise du marqué (ColorCorrectionEffect) : saturation, luminosité, contraste, teinte ; fondus (secondes)
MarkLook.TINT = table.freeze({
	saturation = -0.85,
	brightness = -0.04,
	contrast = 0.12,
	color = Color3.fromRGB(214, 216, 222),
	fadeIn = 0.35,
	fadeOut = 0.8,
})

-- Écart de la vue (radians, studs) au plus fort de chaque geste, et durées : montée `rise`, tenue `hold`, retour `back`
-- (secondes) ; `rest` : part de l'écart gardée à la fin (0 : la vue revient droite)
MarkLook.SHAKE = table.freeze({
	Mark = { pitch = math.rad(9), roll = math.rad(7), drop = 0.6, rise = 0.12, hold = 0.08, back = 0.5, rest = 0 },
	Down = { pitch = math.rad(28), roll = math.rad(22), drop = 2.2, rise = 0.3, hold = 0.35, back = 0.9, rest = 0 },
})

-- Cette méthode permet de lisser une avancée de 0 à 1 lorsque la vue part ou revient (départ et arrivée en douceur).
local function ease(x: number): number
	local t = math.clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
end

-- Cette méthode permet de donner l'écart de la vue d'un mortel frappé `age` secondes après le coup (`kind` :
-- Scythe.Outcome, "Mark" ou "Down") : plongée vers l'avant (radians), penché sur le côté (radians), descente (studs) ;
-- zéro avant le coup, après le geste ou pour un geste inconnu.
function MarkLook.shake(kind: string?, age: number): (number, number, number)
	local s = kind and MarkLook.SHAKE[kind]
	if not s or age < 0 then
		return 0, 0, 0
	end
	local k
	if age < s.rise then
		-- montée brusque : le coup surprend
		k = 1 - (1 - age / s.rise) ^ 2
	elseif age < s.rise + s.hold then
		k = 1
	elseif age < s.rise + s.hold + s.back then
		k = 1 - (1 - s.rest) * ease((age - s.rise - s.hold) / s.back)
	else
		k = s.rest
	end
	return s.pitch * k, s.roll * k, s.drop * k
end

-- Cette méthode permet de savoir si le geste d'un coup est fini lorsque le client cesse de toucher la vue.
function MarkLook.shakeDone(kind: string?, age: number): boolean
	local s = kind and MarkLook.SHAKE[kind]
	return not s or age >= s.rise + s.hold + s.back
end

-- Cette méthode permet d'avancer la teinte grise vers sa cible lorsque l'image passe : `amount` (0 à 1) monte en
-- TINT.fadeIn tant qu'il est marqué, redescend en TINT.fadeOut sinon.
function MarkLook.approachTint(amount: number, marked: boolean, dt: number): number
	local t = MarkLook.TINT
	if marked then
		return math.min(1, amount + dt / t.fadeIn)
	end
	return math.max(0, amount - dt / t.fadeOut)
end

return MarkLook
