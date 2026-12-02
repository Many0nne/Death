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
-- l'écran) : la gaze suit exactement la main.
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
-- du pincement (part de la largeur de l'écran)
DeathGauze.SAG = table.freeze({ lift = 0.32, pull = -0.22 })
DeathGauze.PINCH = 0.22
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
}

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
		}
	elseif state == Veil.Revealed then
		return { hem = DeathGauze.GONE_HEM, pinch = pinch, sag = 0, hold = 0, settle = 0 }
	end
	return { hem = DeathGauze.REST_HEM, pinch = pinch, sag = 0, hold = 0, settle = 0 }
end

-- Cette méthode permet de donner l'ourlet à l'abscisse `x` (fraction de la largeur) lorsque la gaze est dessinée en
-- colonnes : les doigts à la prise, les côtés écartés de `sag` au-delà du pincement.
function DeathGauze.hemAt(frame: Frame, x: number): number
	local d = (x - frame.pinch) / DeathGauze.PINCH
	return frame.hem + frame.sag * (1 - math.exp(-d * d))
end

-- Cette méthode permet de donner les fronces à l'abscisse `x` (0 à 1) lorsque la main tient l'ourlet : le tissu
-- ramassé sous les doigts est plus dense.
function DeathGauze.gatherAt(frame: Frame, x: number): number
	local d = (x - frame.pinch) / DeathGauze.GATHER
	return frame.hold * math.exp(-d * d)
end

-- Cette méthode permet de savoir si une partie de la gaze est à l'écran lorsque l'image est rendue (ourlet sous les
-- doigts ou sur les côtés plus bas que le haut de l'écran).
function DeathGauze.visible(frame: Frame): boolean
	return math.max(frame.hem, frame.hem + frame.sag) > 0
end

return table.freeze(DeathGauze)
