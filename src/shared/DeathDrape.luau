-- Tissu de la Mort au bord du regard, en première personne (#142) : bord de la capuche en haut du cadre et pans de la
-- cape sur les côtés, faits de lés de tissu sombre posés autour de l'œil (espace de la caméra : X à droite, Y en haut,
-- -Z devant). Règles pures : Client.DeathViewmodel crée les lés une fois et les place à chaque image.
-- - Voilée : la capuche tombe en haut du cadre, la cape borde les deux côtés : la Mort regarde depuis son voile.
-- - Révélation (DeathRules.REVEAL_TIME) : la main gauche rabat la capuche en arrière (le bord remonte et sort du cadre
--   par le haut, avec la main), les pans s'ouvrent et sortent par les côtés.
-- - Voile (DeathRules.VEIL_TIME) : la main gauche saisit le bord gauche de la cape et le tire devant la caméra (le bord
--   suit la main), le pan droit vient à sa rencontre ; fermée, la cape se dissout en fumée, puis la capuche retombe et
--   les pans reprennent leur place au bord du regard.
-- Le bord de chaque lé est irrégulier (lambeaux) et chaque lé ondule lentement : le tissu n'est jamais figé.
local DeathRules = require(script.Parent.DeathRules)

local DeathDrape = {}

local Veil = DeathRules.Veil

-- Bord de la capuche : lés répartis sur un arc autour de l'œil (rayon en studs, de -span/2 à +span/2), hauteur du bas
-- du lé du milieu (studs, à la distance `radius` ; il descend moins sur les côtés : arc d'une capuche vue de dedans),
-- hauteur d'un lé, irrégularité du bas, épaisseur, pli alterné (radians : faible, un pli fort découpait le bord en
-- dents de scie, constaté dans Studio), bascule quand la capuche est rabattue (radians, autour de l'axe X de l'œil : le
-- bord remonte et passe derrière la tête)
DeathDrape.HOOD = table.freeze({
	strips = 17,
	radius = 1.05,
	span = math.rad(150),
	edge = 0.68,
	height = 0.7,
	ragged = 0.05,
	thickness = 0.03,
	pleat = math.rad(4),
	lift = math.rad(115),
})
-- Pans de la cape : lés côte à côte du bord intérieur jusqu'à `outer` (radians depuis le centre du regard, bien au-delà
-- du bord du cadre : fermée, la cape couvre tout le regard ; constaté dans Studio, des lés de largeur fixe laissaient
-- les côtés à nu), de `top` à `bottom` (studs), sur un cercle de rayon `radius` autour de l'œil. Angle du bord intérieur
-- (positif à droite) : au repos voilée, sur les côtés du cadre (`edge` du demi-champ horizontal de la caméra, restFor :
-- 56° à 1611 x 759, 52° en 16:9 ; `rest` en est la valeur de référence), ouvert (hors du cadre) et fermé (les deux bords
-- se croisent au centre). Le bord du pan gauche passe sous les doigts de la main qui le tire (`lead` après le poignet).
DeathDrape.CAPE = table.freeze({
	strips = 8,
	radius = 1.15,
	outer = math.rad(118),
	top = 1.5,
	bottom = -1.9,
	ragged = 0.15,
	thickness = 0.03,
	pleat = math.rad(8),
	overlap = 1.5,
	rest = math.rad(56),
	edge = 0.92,
	open = math.rad(100),
	closed = math.rad(4),
	lead = math.rad(5),
})
-- Ondulation lente des lés (radians, pulsation en rad/s)
DeathDrape.SWAY = table.freeze({ amount = math.rad(3), speed = 1.3 })

-- Instants du voile (secondes) : la cape est fermée à `closed`, se dissout de `dissolve` à `dissolved` (fumée à
-- `dissolve`), puis la capuche retombe et les pans reviennent de `back` à la fin
DeathDrape.VEIL_TIMES = table.freeze({ grab = 0.3, closed = 0.8, dissolve = 1.0, dissolved = 1.5, back = 1.5 })

-- Cette méthode permet de lisser une montée de 0 à 1 entre `a` et `b` (secondes).
local function smooth(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

-- Cette méthode permet de mélanger deux valeurs (part `t` de la seconde).
local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Cette méthode permet de donner l'angle du bord des pans au repos (radians) pour une caméra lorsque le tissu est
-- posé : `edge` du demi-champ horizontal (champ vertical `fov` en radians, rapport largeur / hauteur `aspect`), pour que
-- la même lisière de cape borde le regard sur tous les écrans.
function DeathDrape.restFor(fov: number, aspect: number): number
	return DeathDrape.CAPE.edge * math.atan(math.tan(fov / 2) * aspect)
end

export type Frame = {
	hood: number, -- capuche : 1 tombée en haut du cadre, 0 rabattue en arrière
	left: number, -- bord intérieur du pan gauche (radians, positif à droite : -rest au repos)
	right: number, -- bord intérieur du pan droit (radians : +rest au repos)
	fade: number, -- dissolution (0 : tissu plein, 1 : invisible)
}

-- Cette méthode permet de donner la place du tissu dans un état de voile, `age` secondes après son début, lorsque le
-- viewmodel est rendu ; `hand` : angle horizontal du poignet gauche (DeathViewmodelPose.leftHandAngle), que suit le
-- bord du pan gauche pendant que la main referme la cape ; `rest` : bord des pans au repos (restFor, CAPE.rest à
-- défaut).
function DeathDrape.frame(state: string?, age: number, hand: number?, rest: number?): Frame
	local C = table.clone(DeathDrape.CAPE)
	C.rest = rest or C.rest
	if state == Veil.Revealing then
		-- la capuche part avec la main (HoodGrab -> HoodThrow), les pans s'ouvrent pendant que la faux se dresse
		local open = smooth(0.35, 0.8, age)
		return {
			hood = 1 - smooth(0.3, 0.6, age),
			left = -lerp(C.rest, C.open, open),
			right = lerp(C.rest, C.open, open),
			fade = smooth(0.9, 1.2, age),
		}
	elseif state == Veil.Veiling then
		local T = DeathDrape.VEIL_TIMES
		if age < T.back then
			-- le pan gauche revient vers la main, la suit, puis se ferme ; le droit vient à sa rencontre
			local grabbed = if hand then hand + C.lead else -C.rest
			local left = lerp(-C.open, grabbed, smooth(0, T.grab, age))
			left = lerp(left, C.closed, smooth(T.closed - 0.2, T.closed, age))
			return {
				hood = 0,
				left = left,
				right = lerp(C.open, -C.closed, smooth(0.25, T.closed, age)),
				fade = smooth(T.dissolve, T.dissolved, age),
			}
		end
		-- dissoute : la capuche retombe en haut du cadre, les pans reprennent leur place sur les côtés
		local back = smooth(T.back, DeathRules.VEIL_TIME, age)
		return { hood = back, left = -C.rest, right = C.rest, fade = 1 - back }
	elseif state == Veil.Revealed then
		return { hood = 0, left = -C.open, right = C.open, fade = 1 }
	end
	return { hood = 1, left = -C.rest, right = C.rest, fade = 0 }
end

export type Piece = { cframe: CFrame, size: Vector3, transparency: number }

-- Cette méthode permet de donner le nombre de lés lorsque le client les crée (capuche, puis pan gauche, puis droit).
function DeathDrape.count(): number
	return DeathDrape.HOOD.strips + 2 * DeathDrape.CAPE.strips
end

-- Cette méthode permet de donner un écart pseudo-aléatoire stable (de -1 à 1) au lé `k` lorsque son bas est
-- irrégulier (lambeaux).
local function jitter(k: number): number
	return math.sin(k * 12.9898 + 4.1) * 0.6 + math.sin(k * 7.233 + 1.7) * 0.4
end

-- Cette méthode permet de donner la transparence du lé `k` pendant la dissolution (`fade` de 0 à 1) : chaque lé part à
-- son tour (constaté dans Studio : des lés tous à demi transparents se superposaient en bandes).
local function dissolved(k: number, fade: number): number
	local delay = 0.5 * (0.5 + 0.5 * jitter(k * 3.1 + 0.7))
	return math.clamp((fade - delay) / 0.5, 0, 1)
end

-- Cette méthode permet de poser chaque lé (espace de la caméra) pour une place du tissu à l'instant `t` (ondulation) :
-- capuche, pan gauche, pan droit, toujours dans le même ordre, avec sa transparence (dissolution).
function DeathDrape.pieces(frame: Frame, t: number): { Piece }
	local H, C, S = DeathDrape.HOOD, DeathDrape.CAPE, DeathDrape.SWAY
	local out = table.create(DeathDrape.count())
	-- bascule de la capuche autour de l'axe X de l'œil : le bord remonte et passe derrière la tête
	local lift = CFrame.Angles((1 - frame.hood) * H.lift, 0, 0)
	for k = 1, H.strips do
		local u = (k - 1) / (H.strips - 1) - 0.5
		local theta = u * H.span
		local sway = S.amount * math.sin(S.speed * t + 1.3 * k)
		local depth = H.radius * math.cos(theta)
		local low = H.edge * math.cos(theta) ^ 0.6 - H.ragged * (0.5 + 0.5 * jitter(k))
		local center = Vector3.new(H.radius * math.sin(theta), low + H.height / 2, -depth)
		local pleat = if k % 2 == 0 then H.pleat else -H.pleat
		local piece = CFrame.new(center) * CFrame.Angles(0, -theta + pleat, 0) * CFrame.Angles(sway, 0, 0)
		table.insert(out, {
			cframe = lift * piece,
			size = Vector3.new(2 * H.radius * math.sin(H.span / (H.strips - 1) / 2) * 1.35, H.height, H.thickness),
			transparency = dissolved(k, frame.fade),
		})
	end
	for _, side in { -1, 1 } do
		local edge = if side < 0 then frame.left else frame.right
		-- du bord intérieur jusqu'à `outer`, vers l'extérieur (vers la gauche pour le pan gauche)
		local width = math.max(C.outer - side * edge, math.rad(4)) / C.strips
		for k = 1, C.strips do
			local theta = edge + side * (k - 0.5) * width
			local sway = S.amount * math.sin(S.speed * 0.9 * t + 2.1 * k + side)
			local bottom = C.bottom - C.ragged * (0.5 + 0.5 * jitter(k + 3 * side))
			local center = Vector3.new(C.radius * math.sin(theta), (C.top + bottom) / 2, -C.radius * math.cos(theta))
			local pleat = if k % 2 == 0 then C.pleat else -C.pleat
			table.insert(out, {
				cframe = CFrame.new(center) * CFrame.Angles(0, -theta + pleat, 0) * CFrame.Angles(0, 0, sway),
				size = Vector3.new(2 * C.radius * math.sin(width / 2) * C.overlap, C.top - bottom, C.thickness),
				transparency = dissolved(H.strips + k + (if side < 0 then 0 else C.strips), frame.fade),
			})
		end
	end
	return out
end

-- Cette méthode permet de savoir s'il y a du tissu à dessiner lorsque l'image est rendue : rien une fois dissous, ni
-- quand la capuche est rabattue et les pans ouverts (Mort révélée).
function DeathDrape.visible(frame: Frame): boolean
	if frame.fade >= 1 then
		return false
	end
	return frame.hood > 0.01 or frame.left > -DeathDrape.CAPE.open + 0.01 or frame.right < DeathDrape.CAPE.open - 0.01
end

return DeathDrape
