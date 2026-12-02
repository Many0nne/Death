-- Gaze du voile de la Mort en première personne (#142, itération 2) : la Mort voilée voit à travers le voile de sa
-- tête, une gaze translucide qui couvre tout l'écran (trame visible, plus épaisse et plus sombre aux bords et dans les
-- plis, qui bouge avec la marche et le souffle). Règles pures, en fractions de l'écran ((0 ; 0) en haut à gauche, 1 en
-- bas à droite) : Client.DeathGauzeView dessine la gaze en colonnes dont le bas suit l'ourlet (hemAt).
-- - Voilée : l'ourlet est sous le bas de l'écran (REST_HEM), la gaze couvre tout.
-- - Révélation (DeathRules.REVEAL_TIME) : la main gauche saisit l'ourlet en bas du cadre, le soulève (le bas de l'écran
--   se dégage, le tissu pincé monte avec la main, les côtés pendent plus bas) jusqu'en haut du cadre, puis le lance
--   par-dessus la tête : l'ourlet quitte les doigts et sort seul par le haut (GONE_HEM).
-- - Voile (DeathRules.VEIL_TIME) : la main monte en haut du cadre ; la gaze retombe de derrière la tête jusqu'à ses
--   doigts, qui la ramènent sur le visage (la gaze descend avec la main, en pointe sous les doigts, les côtés encore
--   relevés), puis la lâchent : elle tombe et reprend sa place en se balançant un peu.
-- Pendant la prise, l'ourlet est sous les doigts (point de prise de la main, DeathViewmodelPose.gripPoint, projeté à
-- l'écran) : la gaze suit exactement la main. Itération 3 : la main **pince** le tissu, l'ourlet forme une pointe tirée
-- vers elle (pas une vague symétrique), quelques plis partent de la pointe en éventail (folds) ; ailleurs, l'ourlet est
-- irrégulier (bruit de faible amplitude, pas une sinusoïde).
local DeathRules = require(script.Parent.DeathRules)

local DeathGauze = {}

local Veil = DeathRules.Veil

-- Ourlet au repos (sous le bas de l'écran, ses effilochures comprises) et rejeté (au-dessus du haut, côtés compris)
DeathGauze.REST_HEM = 1.12
DeathGauze.GONE_HEM = -0.45
-- Révélation : prise de l'ourlet (la main l'atteint en bas du cadre), puis lancer par-dessus la tête depuis le haut du
-- cadre (la gaze part de `throw` et sort par le haut à `gone`, secondes)
-- (réglé dans Studio : sortie à 0,8 s, la gaze disparaissait en un dixième de seconde, sans qu'on la voie glisser)
DeathGauze.REVEAL = table.freeze({ grab = 0.2, held = 0.32, throw = 0.6, gone = 0.95 })
-- Voile : la gaze retombe jusqu'aux doigts en haut du cadre (de `grab` à `held`), puis lâcher sur le visage et fin de
-- la chute (secondes)
-- (réglé dans Studio : à partir de 0,4 s, la main montait seule et la gaze n'apparaissait qu'une fois la main en haut)
DeathGauze.VEIL = table.freeze({ grab = 0.25, held = 0.6, release = 1.28, fallen = 1.5 })
-- Forme de l'ourlet autour de la prise : écart des côtés (part de la hauteur de l'écran ; positif : les côtés pendent
-- plus bas que les doigts quand la main soulève, négatif : ils restent relevés quand elle ramène la gaze) et largeur
-- du pincement (part de la largeur de l'écran : la pointe atteint 63 % de l'écart à cette distance, 95 % au triple)
-- (itération 3 : pointe de 15 à 20 % de l'écran demandée ; à 0,32 et 0,22 sur une gaussienne de 0,22, l'ourlet faisait
-- une vague symétrique, « le bas d'un rideau »)
DeathGauze.SAG = table.freeze({ lift = 0.18, pull = -0.17 })
DeathGauze.PINCH = 0.075
-- Arrondi de la pointe (part de la largeur) : le tissu pincé n'est pas une aiguille
DeathGauze.TIP = 0.01
-- Ourlet irrégulier : amplitude du bruit (part de la hauteur), effacé près de la prise, et dérive lente du bruit
-- pendant le geste (le tissu bouge ; part de la largeur par seconde)
DeathGauze.RAGGED = table.freeze({ amount = 0.025, drift = 0.05 })
-- Plis en éventail depuis la pointe, vers le haut (dans le tissu) : angle depuis la verticale (degrés, négatif : vers
-- la gauche), longueur (part de la hauteur de l'écran) et force relative
DeathGauze.FOLDS = table.freeze({
	table.freeze({ angle = -62, length = 0.36, strength = 0.8 }),
	table.freeze({ angle = -14, length = 0.5, strength = 1 }),
	table.freeze({ angle = 44, length = 0.32, strength = 0.7 }),
})
-- Éventail resserré quand la pointe descend vers la main (part des angles : au plus 25° depuis la verticale ; les
-- flancs de la pointe montent à environ 38° de la verticale en 16:9, 30° en 4:3)
DeathGauze.FOLD_NARROW = 0.4
-- Tissu froncé sous les doigts : plus dense près de la prise (largeur, part de la largeur de l'écran)
DeathGauze.GATHER = 0.1
-- Balancement après le lâcher : amortissement (1/s) et pulsation (rad/s)
DeathGauze.SETTLE = table.freeze({ damping = 3, speed = 9 })
-- Prise par défaut (sans main posée : tests, modèle sans rig) : au milieu de l'écran, un peu à gauche
DeathGauze.DEFAULT_PINCH = 0.45

export type Frame = {
	hem: number, -- ourlet sous les doigts (ordonnée, 0 en haut ; au-delà de 1 : sous l'écran)
	pinch: number, -- abscisse de la prise
	sag: number, -- écart des côtés par rapport aux doigts (ordonnée)
	hold: number, -- part tenue par la main (0 à 1) : fronces sous les doigts
	settle: number, -- balancement après le lâcher (-1 à 1, amorti)
	ripple: number, -- décalage du bruit de l'ourlet (part de la largeur), qui dérive pendant le geste
}

-- Un pli qui part de la pointe : origine (fraction de l'écran), direction (angle depuis la verticale vers le haut,
-- degrés), longueur (part de la hauteur) et force (0 à 1)
export type Fold = { origin: Vector2, angle: number, length: number, strength: number }

-- Cette méthode permet de lisser une montée de 0 à 1 entre `a` et `b` (secondes).
local function smooth(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

-- Cette méthode permet de mélanger deux valeurs (part `t` de la seconde).
local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Cette méthode permet de donner la place de la gaze dans un état de voile, `age` secondes après son début, lorsque le
-- viewmodel est rendu ; `grip` : point de prise de la main gauche à l'écran (fraction ; nil sans main posée).
function DeathGauze.frame(state: string?, age: number, grip: Vector2?): Frame
	local pinch = if grip then math.clamp(grip.X, 0, 1) else DeathGauze.DEFAULT_PINCH
	if state == Veil.Revealing then
		local R = DeathGauze.REVEAL
		local hold = smooth(R.grab, R.held, age)
		local gripY = if grip
			then grip.Y
			else lerp(DeathGauze.REST_HEM, DeathGauze.GONE_HEM, smooth(R.grab, R.gone, age))
		local hem = lerp(DeathGauze.REST_HEM, gripY, hold)
		local thrown = smooth(R.throw, R.gone, age)
		return {
			hem = lerp(hem, DeathGauze.GONE_HEM, thrown),
			pinch = pinch,
			sag = DeathGauze.SAG.lift * hold * (1 - smooth(R.throw - 0.08, R.gone, age)),
			hold = hold * (1 - thrown),
			settle = 0,
			ripple = DeathGauze.RAGGED.drift * age,
		}
	elseif state == Veil.Veiling then
		local V = DeathGauze.VEIL
		local grabbed = smooth(V.grab, V.held, age)
		local fallen = smooth(V.release, V.fallen, age)
		local gripY = if grip then grip.Y else lerp(DeathGauze.GONE_HEM, 0.75, smooth(V.grab, V.release, age))
		local hem = lerp(lerp(DeathGauze.GONE_HEM, gripY, grabbed), DeathGauze.REST_HEM, fallen)
		local since = age - V.release
		local S = DeathGauze.SETTLE
		return {
			hem = hem,
			pinch = pinch,
			sag = DeathGauze.SAG.pull * grabbed * (1 - fallen),
			hold = grabbed * (1 - fallen),
			settle = if since > 0 then math.exp(-S.damping * since) * math.sin(S.speed * since) else 0,
			ripple = -DeathGauze.RAGGED.drift * age,
		}
	elseif DeathRules.isShown(state) then
		return { hem = DeathGauze.GONE_HEM, pinch = pinch, sag = 0, hold = 0, settle = 0, ripple = 0 }
	end
	return { hem = DeathGauze.REST_HEM, pinch = pinch, sag = 0, hold = 0, settle = 0, ripple = 0 }
end

-- Cette méthode permet de donner le bruit de l'ourlet (-1 à 1) à l'abscisse `u` du tissu lorsque l'ourlet est
-- irrégulier : trois ondes de fréquences sans commune mesure, qui ne se répètent pas à l'écran.
local function ragged(u: number): number
	local tau = 2 * math.pi
	return 0.5 * math.sin(tau * (2.3 * u + 0.13))
		+ 0.3 * math.sin(tau * (5.9 * u + 0.71))
		+ 0.2 * math.sin(tau * (13.7 * u + 0.37))
end

-- Cette méthode permet de donner l'ourlet à l'abscisse `x` (fraction de la largeur) lorsque la gaze est dessinée en
-- colonnes : pointe sous les doigts (le tissu pincé), côtés écartés de `sag` au-delà, bord irrégulier ailleurs.
function DeathGauze.hemAt(frame: Frame, x: number): number
	local d = math.abs(x - frame.pinch)
	-- pointe arrondie : distance adoucie à la prise, nulle aux doigts
	local soft = math.sqrt(d * d + DeathGauze.TIP * DeathGauze.TIP) - DeathGauze.TIP
	local peak = 1 - math.exp(-soft / DeathGauze.PINCH)
	-- le bruit s'efface sous les doigts : la pointe reste nette
	local near = d / (2 * DeathGauze.PINCH)
	local calm = 1 - math.exp(-near * near)
	return frame.hem + frame.sag * peak + DeathGauze.RAGGED.amount * calm * ragged(x + frame.ripple)
end

-- Cette méthode permet de donner les plis qui partent de la pointe en éventail lorsque la main tient l'ourlet (aucun
-- sans prise) : ils montent dans le tissu, plus marqués à mesure que la main serre.
function DeathGauze.folds(frame: Frame): { Fold }
	local list = {}
	if frame.hold <= 0.01 then
		return list
	end
	local origin = Vector2.new(frame.pinch, DeathGauze.hemAt(frame, frame.pinch))
	-- pointe vers le bas (voile ramené sur le visage) : l'ourlet remonte raide de part et d'autre, un éventail large
	-- sortirait du tissu ; resserré, il reste dedans (revue de code)
	local spread = if frame.sag < 0 then DeathGauze.FOLD_NARROW else 1
	for _, f in DeathGauze.FOLDS do
		table.insert(list, {
			origin = origin,
			angle = f.angle * spread,
			length = f.length * (0.6 + 0.4 * frame.hold),
			strength = f.strength * frame.hold,
		})
	end
	return list
end

-- Cette méthode permet de découper la largeur en `count` colonnes lorsque la gaze est dessinée : bornes (0 à 1,
-- `count` + 1 valeurs), plus serrées près de la prise quand la main tient l'ourlet (la pointe est raide : des colonnes
-- larges y feraient des marches).
function DeathGauze.columns(frame: Frame, count: number): { number }
	-- densité 1 + k / s près de la prise ; F, sa primitive, croît : on l'inverse en un seul passage sur une grille fine
	-- (interpolation linéaire ; une dichotomie par borne coûtait trop cher à chaque image, mesuré dans Studio)
	-- (réglé dans Studio : à 0,16 et 0,06, 3,7 fois plus serrées, les flancs raides de la pointe faisaient des marches)
	local k = 0.3 * math.clamp(frame.hold * 1.5, 0, 1)
	local bounds = table.create(count + 1, 0)
	if k <= 0 then
		for i = 1, count do
			bounds[i + 1] = i / count
		end
		return bounds
	end
	local s = 0.05
	local p = frame.pinch
	local base = math.tanh(-p / s)
	local samples = count * 3
	local total = 1 + k * (math.tanh((1 - p) / s) - base)
	local prevX, prevF = 0, 0
	local i = 1
	for j = 1, samples do
		local x = j / samples
		local f = x + k * (math.tanh((x - p) / s) - base)
		while i < count and total * i / count <= f do
			local target = total * i / count
			bounds[i + 1] = prevX + (x - prevX) * (target - prevF) / (f - prevF)
			i += 1
		end
		prevX, prevF = x, f
	end
	bounds[count + 1] = 1
	return bounds
end

-- Cette méthode permet de donner les fronces à l'abscisse `x` (0 à 1) lorsque la main tient l'ourlet : le tissu
-- ramassé sous les doigts est plus dense.
function DeathGauze.gatherAt(frame: Frame, x: number): number
	local d = (x - frame.pinch) / DeathGauze.GATHER
	return frame.hold * math.exp(-d * d)
end

-- Cette méthode permet de savoir si la gaze couvre tout l'écran sans que son ourlet s'y voie lorsque l'image est rendue
-- (voilée au repos) : une seule colonne suffit alors.
function DeathGauze.resting(frame: Frame): boolean
	return frame.sag == 0 and frame.hold == 0 and frame.hem - DeathGauze.RAGGED.amount >= 1.02
end

-- Cette méthode permet de savoir si une partie de la gaze est à l'écran lorsque l'image est rendue (ourlet sous les
-- doigts ou sur les côtés plus bas que le haut de l'écran).
function DeathGauze.visible(frame: Frame): boolean
	if math.max(frame.hem, frame.hem + frame.sag) + DeathGauze.RAGGED.amount <= 0 then
		return false
	end
	-- la pointe d'abord : plus étroite que l'écart entre deux échantillons, elle entre la première au voile (revue de
	-- code)
	if DeathGauze.hemAt(frame, frame.pinch) > 0.002 then
		return true
	end
	-- bord irrégulier : au plus près du haut, seul le bruit dépasse peut-être (moins d'un pixel n'est rien)
	for k = 0, 64 do
		if DeathGauze.hemAt(frame, k / 64) > 0.002 then
			return true
		end
	end
	return false
end

return table.freeze(DeathGauze)
