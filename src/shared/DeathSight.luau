-- Vue de la Mort (#69, voilée / révélée #142) : réglages et règles pures, appliqués par Client.DeathSight au seul
-- joueur Mort. La nuit est son milieu : elle y lit les lieux au-dessus de l'ambiance commune (Shared.NightLighting,
-- inchangée pour les mortels). Les lampes, rougies et renforcées pour elle seule, se lisent comme les endroits où l'on
-- peut la voir.
-- - Voilée : elle voit à travers la gaze de son voile (Shared.DeathGauze, qui assombrit et porte la trame), avec une
--   teinte froide légère propre au rôle (violet de nuit), nette jusqu'à 15 studs et brouillée au-delà (profondeur de
--   champ) ; les mortels encore en jeu gardent une silhouette pâle (âme), cachée derrière les murs, en attendant la
--   perception des cœurs (#143).
-- - Révélée : vue normale, nette et sans teinte, plus de silhouettes.
-- Le passage de l'une à l'autre suit la gaze (veiledAmount) : la vue s'éclaircit pendant que la main la soulève, se
-- voile pendant qu'elle la ramène sur le visage.
local DeathRules = require(script.Parent.DeathRules)
local Match = require(script.Parent.Match)

local Veil = DeathRules.Veil

local DeathSight = {}

-- Propriétés de Lighting posées par le client du joueur Mort, à la place de Shared.NightLighting.lighting (rétablies
-- quand il quitte le rôle). Ambient est la lumière des zones sans lampe : celle des mortels vaut (60, 63, 76).
-- Réglé en jeu (#69) : à (118, 108, 150) et exposition 0,25, les marches de bois sombre et les meubles du grenier
-- restaient noirs ; à (135, 124, 172) et 0,6, le couloir sombre ressemblait au jour et les pièces éclairées ne
-- tranchaient plus.
DeathSight.lighting = table.freeze({
	Ambient = Color3.fromRGB(128, 116, 168),
	OutdoorAmbient = Color3.fromRGB(120, 110, 160),
	ExposureCompensation = 0.45,
})

-- Brouillard (Atmosphere de Lighting) plus léger et violet : la Mort voit loin dans le noir
DeathSight.atmosphere = table.freeze({
	Density = 0.2,
	Color = Color3.fromRGB(70, 62, 96),
	Decay = Color3.fromRGB(30, 24, 46),
	Haze = 0.5,
})

export type Grade = { Saturation: number, Contrast: number, Brightness: number, TintColor: Color3 }

-- Correction colorimétrique de la Mort : voilée (`veiled`, violet de nuit) et révélée (`revealed`, neutre). Elle
-- remplace pour elle seule la correction de la nuit, l'effet REPLACES de Lighting (Server.NightAmbience), désactivé
-- localement. Teinte voilée allégée depuis la gaze (#142, itération 2 : la gaze violette assombrit déjà, une teinte
-- forte en plus rendait tout mauve). Saturation presque neutre pour que les lampes restent rouges face à l'ombre violette ; contraste faible
-- (à 0,3, les marches de bois sombre retombaient au noir). La teinte « brûlée » de la v1 (`dazzled`) est gardée pour
-- l'éblouissement par la lampe (#145), pas encore branché.
DeathSight.REPLACES = "NightColor"
DeathSight.grade = table.freeze({
	veiled = table.freeze({
		Saturation = -0.1,
		Contrast = 0.05,
		Brightness = 0,
		TintColor = Color3.fromRGB(228, 220, 255),
	}) :: Grade,
	revealed = table.freeze({
		Saturation = 0,
		Contrast = 0.05,
		Brightness = 0,
		TintColor = Color3.fromRGB(255, 255, 255),
	}) :: Grade,
	dazzled = table.freeze({
		Saturation = -0.05,
		Contrast = 0.1,
		Brightness = 0.04,
		TintColor = Color3.fromRGB(255, 206, 190),
	}) :: Grade,
})

-- Vue voilée (#142) : nette jusqu'à `InFocusRadius` studs, brouillée au-delà (DepthOfFieldEffect de Lighting, local à
-- la Mort, intensité au loin pleine voilée, nulle révélée)
DeathSight.focus = table.freeze({
	FocusDistance = 0,
	InFocusRadius = 15,
	FarIntensity = 0.8,
	NearIntensity = 0,
})

-- Lampes (PointLight « Light » des parts MapTags.Lamp) vues par la Mort : couleur rouge-orangé et éclat multiplié,
-- pour que la lumière ressorte sur une ombre devenue claire. Le serveur ne réécrit ni l'une ni l'autre après la
-- construction (Server.LightService n'allume et n'éteint que Enabled) : valeurs d'origine rétablies en quittant le rôle.
DeathSight.lamp = table.freeze({
	Color = Color3.fromRGB(255, 105, 40),
	brightnessFactor = 1.6,
})

-- Silhouette d'un mortel (Highlight, DepthMode Occluded : cachée derrière les murs)
DeathSight.silhouette = table.freeze({
	FillColor = Color3.fromRGB(214, 236, 255),
	FillTransparency = 0.82,
	OutlineColor = Color3.fromRGB(226, 242, 255),
	OutlineTransparency = 0.35,
})

-- Cette méthode permet de savoir si le joueur local voit avec les yeux de la Mort lorsque son rôle de lumière change.
function DeathSight.active(lightRole: string?): boolean
	return lightRole == DeathRules.Role.Death
end

-- Cette méthode permet de savoir si un personnage est une proie à montrer à la Mort lorsque la vue parcourt les
-- joueurs : un mortel en jeu (rôle de lumière Mortal) ou en agonie, pas un mort, un sauvé ni la Mort. `deathBody` :
-- le personnage porte le corps de la Mort (attribut DeathBody), cas d'un faux joueur Mort hors manche, rôle Mortal.
function DeathSight.isPrey(lightRole: string?, mortalState: string?, deathBody: boolean?): boolean
	if lightRole == DeathRules.Role.Death or deathBody == true then
		return false
	end
	return lightRole == DeathRules.Role.Mortal or mortalState == Match.MortalState.Agony
end

-- Cette méthode permet de lisser une montée de 0 à 1 entre `a` et `b` (secondes).
local function smooth(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

-- Cette méthode permet de donner la part voilée de la vue (1 : vue voilée, 0 : vue normale) dans un état de voile,
-- `age` secondes après son début : elle s'éclaircit pendant que la main soulève la gaze (révélation), se voile pendant
-- qu'elle la ramène sur le visage (voile, Shared.DeathGauze : REVEAL.grab à REVEAL.gone, VEIL.held à VEIL.release).
function DeathSight.veiledAmount(state: string?, age: number): number
	if state == Veil.Revealing then
		return 1 - smooth(0.3, 0.8, age)
	elseif state == Veil.Veiling then
		return smooth(0.7, 1.3, age)
	elseif state == Veil.Revealed then
		return 0
	end
	return 1
end

-- Cette méthode permet de savoir si la Mort voit les silhouettes des mortels lorsque sa vue est voilée d'autant.
function DeathSight.seesPrey(veiled: number): boolean
	return veiled > 0.5
end

-- Cette méthode permet de mélanger la vue normale et la vue voilée lorsque la Mort se voile ou se révèle : `veiled`
-- de 0 (révélée) à 1 (voilée).
function DeathSight.gradeAt(veiled: number): Grade
	local t = math.clamp(veiled, 0, 1)
	local a, b = DeathSight.grade.revealed, DeathSight.grade.veiled
	return {
		Saturation = a.Saturation + (b.Saturation - a.Saturation) * t,
		Contrast = a.Contrast + (b.Contrast - a.Contrast) * t,
		Brightness = a.Brightness + (b.Brightness - a.Brightness) * t,
		TintColor = a.TintColor:Lerp(b.TintColor, t),
	}
end

return table.freeze(DeathSight)
