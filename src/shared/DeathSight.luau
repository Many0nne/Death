-- Vue de la Mort (#69, voilée / révélée #142) : réglages et règles pures, appliqués par Client.DeathSight au seul
-- joueur Mort. La nuit est son milieu : elle y lit les lieux au-dessus de l'ambiance commune (Shared.NightLighting,
-- inchangée pour les mortels). Les lampes, rougies et renforcées pour elle seule, se lisent comme les endroits où l'on
-- peut la voir.
-- - Voilée (itération 4, rouverte un peu par #169) : la gaze de son voile (Shared.DeathGauze) est épaisse. Un
--   brouillard sombre propre à son client (`fog`) avale tout au-delà d'une vingtaine de studs ; en deçà, murs, sol et
--   obstacles sont des masses sombres et floues, lisibles jusqu'à une douzaine de studs : de quoi se déplacer, pas de quoi chasser à vue. Les sources de lumière (lampes,
--   lampadaires, lampes torche) transparaissent en halos flous à travers le tissu, à toute distance, sauf derrière un
--   mur (`halo`) : ce sont ses repères. Les mortels n'ont plus qu'une silhouette pâle de tout près (`silhouetteAt`),
--   en attendant la perception des cœurs (#143), qui se dessinera par-dessus la gaze.
-- - Révélée : vue normale, nette et sans teinte, plus de brouillard, de halos ni de silhouettes.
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

-- Vue voilée (#142) : les masses proches sont floues (DepthOfFieldEffect de Lighting, local à la Mort, intensité au
-- loin pleine voilée, nulle révélée ; itération 4 : nette à 1,5 stud seulement, le brouillard fait le reste ; #169 :
-- nette jusqu'à 4 studs, flou plus léger au-delà, pour lire les masses jusqu'au brouillard)
DeathSight.focus = table.freeze({
	FocusDistance = 0,
	InFocusRadius = 4,
	FarIntensity = 0.45,
	NearIntensity = 0,
})

-- Brouillard de la gaze (itération 4, Lighting.FogStart / FogEnd / FogColor, posés par le seul client de la Mort ;
-- Roblox les ignore tant qu'une Atmosphere est sous Lighting, Client.DeathSight la retire donc localement le temps du
-- voile) : début et fin (studs, voilée), couleur presque noire (celle du tissu), fin au-delà de laquelle il ne compte
-- plus (studs) et part voilée de la vue à partir de laquelle il remplace l'Atmosphere ; en deçà, l'Atmosphere de la
-- nuit s'épaissit jusqu'à `haze` (Density), pour que le passage de l'une à l'autre ne saute pas (revue de code)
-- (réglé dans Studio : de 0,5 à 5, un mur à 3 studs était déjà noyé ; #169, retour de l'utilisateur : de 1,5 à 5,5,
-- la Mort ne voyait vraiment plus rien ; de 3,5 à 12, un mur éclairé à 11 studs restait noir ; de 5 à 24, il se lit en
-- masse sombre avec ses ouvertures, plus rien au-delà d'une vingtaine de studs. Seuil relevé de 0,3 à 0,5 pour que le
-- brouillard prenne la place de la brume avant 100 studs)
DeathSight.fog = table.freeze({
	start = 5,
	finish = 24,
	color = Color3.fromRGB(8, 7, 12),
	far = 2000,
	threshold = 0.5,
	haze = 0.75,
})

-- Halos des lumières à travers la gaze (itération 4, Client.DeathSight) : diamètre apparent de la lueur (studs) et
-- bornes (part de la hauteur de l'écran), opacité à pleine force, distance à laquelle elle est divisée par deux
-- (studs), éclat de référence (un lampadaire vu par la Mort : 1,5 x lamp.brightnessFactor) et renfort d'un faisceau
-- de lampe torche tourné vers elle
DeathSight.halo = table.freeze({
	size = 7,
	minSize = 0.07,
	maxSize = 0.55,
	opacity = 1,
	falloff = 70,
	reference = 2.4,
	beam = 1.5,
})

-- Silhouettes des mortels à travers la gaze (itération 4 ; #169 : suivent le brouillard repoussé) : pleines jusqu'à
-- `near` studs, plus rien au-delà de `far`
DeathSight.prey = table.freeze({ near = 6, far = 10 })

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
	elseif DeathRules.isShown(state) then
		return 0
	end
	return 1
end

-- Cette méthode permet de donner le début et la fin du brouillard de la gaze (studs) lorsque la vue est voilée d'autant
-- (0 à 1) : fog.finish voilée, qui s'éloigne vite pendant la révélation ; nil sans brouillard (sous fog.threshold,
-- l'Atmosphere de la nuit garde la main, épaissie : hazeAt).
function DeathSight.fogRange(veiled: number): (number?, number?)
	if veiled < DeathSight.fog.threshold then
		return nil, nil
	end
	local f = DeathSight.fog
	local k = veiled * veiled
	return math.min(f.start / k, f.far), math.min(f.finish / k, f.far)
end

-- Cette méthode permet de donner la densité de l'Atmosphere de la nuit vue par la Mort lorsque sa vue est voilée
-- d'autant, sous le seuil du brouillard : de celle de la Mort révélée (`atmosphere.Density`) à fog.haze.
function DeathSight.hazeAt(veiled: number): number
	local k = math.clamp(veiled / DeathSight.fog.threshold, 0, 1)
	return DeathSight.atmosphere.Density + (DeathSight.fog.haze - DeathSight.atmosphere.Density) * k
end

-- Cette méthode permet de donner la taille (part de la hauteur de l'écran) et l'opacité (0 à 1) du halo d'une lumière
-- vue à travers la gaze lorsqu'elle est à `distance` studs, d'éclat `brightness` ; `facing` : faisceau de lampe torche
-- tourné vers la Mort. Visible à toute distance, plus petit et plus pâle au loin.
function DeathSight.haloLook(distance: number, brightness: number, facing: boolean): (number, number)
	local h = DeathSight.halo
	local k = math.clamp(brightness / h.reference, 0, 1.5) * (if facing then h.beam else 1)
	if k <= 0 then
		return 0, 0
	end
	local size = math.clamp(h.size / math.max(distance, 0.5), h.minSize, h.maxSize) * (0.7 + 0.3 * math.min(k, 1))
	local opacity = math.clamp(h.opacity * math.min(k, 1.2) / (1 + distance / h.falloff), 0, 1)
	return size, opacity
end

-- Cette méthode permet de donner la part visible de la silhouette d'un mortel à `distance` studs lorsque la Mort est
-- voilée : pleine de tout près, plus rien au-delà de prey.far.
function DeathSight.silhouetteAt(distance: number): number
	local p = DeathSight.prey
	return 1 - smooth(p.near, p.far, distance)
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
