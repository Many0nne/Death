-- Vue de la Mort (#69, voilée / révélée #142), client, réservée au joueur Mort (réglages et règles : Shared.DeathSight) :
-- - Lighting (lumière ambiante, exposition) et brouillard (Atmosphere) réglés localement, valeurs d'origine rétablies
--   quand le joueur quitte le rôle ; rien n'est écrit côté serveur, les mortels gardent Shared.NightLighting ;
-- - correction colorimétrique propre (« DeathSight » sous Lighting, locale) à la place de celle de la nuit,
--   désactivée localement le temps du rôle : violet de nuit voilée, neutre révélée ;
-- - vue voilée (itération 4 : elle ne voit presque rien) : brouillard sombre local (Lighting.Fog*, l'Atmosphere de la
--   nuit retirée localement le temps du voile, sinon Roblox l'ignore) qui avale tout au-delà de 5 studs, masses
--   proches floues (« DeathSightFocus », DepthOfFieldEffect local), retirés révélée ; le passage suit le geste
--   (Shared.DeathSight.veiledAmount, calé sur DeathVeilAt) ;
-- - halos des lumières (lampes, lampes torche : Client.SceneLights) à travers la gaze, une interface locale juste sous
--   elle (« DeathHalos », DisplayOrder -2 : la gaze, à -1, passe devant et y pose sa trame), cachés derrière un mur
--   (un rayon par image, à tour de rôle) ;
-- - lampes de la maison (PointLight) rougies et renforcées localement : là où l'on peut la voir ;
-- - voilée, silhouette pâle (Highlight caché derrière les murs) sur chaque mortel en jeu de tout près
--   (Shared.DeathSight.silhouetteAt), joueurs et, en Studio, faux joueurs (mannequins tagués MatchAttributes.BotTag,
--   attributs sur le mannequin). Un mortel déjà surligné par l'agonie (Client.AgonyClient, « AgonyReveal ») garde ce
--   seul surlignage.
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathRules = require(Shared:WaitForChild("DeathRules"))
local LightAttributes = require(Shared:WaitForChild("LightAttributes"))
local MapTags = require(Shared:WaitForChild("MapTags"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))
local Sight = require(Shared:WaitForChild("DeathSight"))

local SceneLights = require(script.Parent:WaitForChild("SceneLights"))

local LA = LightAttributes

local EFFECT_NAME = "DeathSight"
local FOCUS_NAME = "DeathSightFocus"
local OUTLINE_NAME = "DeathSightPrey"
-- Surlignage posé par Client.AgonyClient sur un mortel ranimé révélé à la Mort
local REVEAL_NAME = "AgonyReveal"
-- Attribut des corps de la Mort (Server.DeathBody.ATTRIBUTE) : un faux joueur Mort hors manche a le rôle Mortal
local BODY_ATTRIBUTE = "DeathBody"
-- Halos : texture de bouffée ronde au bord vaporeux (celle de la fumée de l'ombre, #98, docs/assets.md) ; la lueur est
-- sous la gaze, le cœur plus clair par-dessus, dans l'interface de la gaze (la lumière qui perce entre les fils ; réglé
-- dans Studio : sous la gaze seule, le lampadaire n'était qu'une tache brune) : part de la taille, part de blanc,
-- opacité ; vitesse d'apparition et de disparition (1/s), rayon arrêté avant la lumière (studs : l'abat-jour ne la
-- cache pas), pièces traversées au plus (vitres, voiles)
local HALO_TEXTURE = "rbxassetid://105518246295498"
local HALO_CORE = table.freeze({ size = 0.55, white = 0.35, opacity = 0.32, z = 4 })
-- Interface de la gaze (Client.DeathGauzeView) où se pose le cœur des halos
local GAUZE_GUI = "DeathGauze"
local HALO_FADE = 6
local HALO_SHORT = 1.5
local HALO_PASSES = 3
-- Propriétés du brouillard de Lighting, rendues quand le joueur quitte le rôle
local FOG_PROPS = { "FogStart", "FogEnd", "FogColor" }

type Halo = { glow: ImageLabel, core: ImageLabel, shown: number, clear: boolean }

type Saved = {
	lighting: { [string]: any },
	fog: { [string]: any },
	atmosphere: { instance: Instance, props: { [string]: any } }?,
	colors: { ColorCorrectionEffect },
	lamps: { [Light]: { color: Color3, brightness: number } },
}

local DeathSight = {}

-- Cette méthode permet de rougir et renforcer une lampe pour la Mort lorsque sa vue se pose ou qu'une lampe apparaît
-- pendant le rôle ; ses valeurs d'origine sont mémorisées une seule fois.
local function burnLamp(memo: Saved, part: Instance)
	local light = part:FindFirstChild("Light")
	if not light or not light:IsA("Light") or memo.lamps[light] then
		return
	end
	-- éclat d'origine : celui que Client.DeathCues a relevé si la lampe vacille encore (passage direct de mortel à Mort)
	local base = light:GetAttribute(LA.CueBase)
	local brightness = if type(base) == "number" then base else light.Brightness
	memo.lamps[light] = { color = light.Color, brightness = brightness }
	light.Color = Sight.lamp.Color
	light.Brightness = brightness * Sight.lamp.brightnessFactor
end

-- Cette méthode permet de lister les proies à montrer à la Mort lorsque la frame commence : personnages des autres
-- joueurs et mannequins des faux joueurs, retenus par Shared.DeathSight.isPrey.
local function preys(localPlayer: Player): { [Model]: boolean }
	local list = {}
	for _, other in Players:GetPlayers() do
		local character = other.Character
		if
			other ~= localPlayer
			and character
			and Sight.isPrey(
				other:GetAttribute(LA.LightRole),
				other:GetAttribute(MatchAttributes.MortalState),
				character:GetAttribute(BODY_ATTRIBUTE) == true
			)
		then
			list[character] = true
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		if
			mannequin:IsA("Model")
			and Sight.isPrey(
				mannequin:GetAttribute(LA.LightRole),
				mannequin:GetAttribute(MatchAttributes.MortalState),
				mannequin:GetAttribute(BODY_ATTRIBUTE) == true
			)
		then
			list[mannequin] = true
		end
	end
	return list
end

-- Cette méthode permet de créer la silhouette d'un mortel lorsque la Mort le voit pour la première fois.
local function newOutline(model: Model): Highlight
	local highlight = Instance.new("Highlight")
	highlight.Name = OUTLINE_NAME
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	for property, value in Sight.silhouette do
		(highlight :: any)[property] = value
	end
	highlight.Adornee = model
	highlight.Parent = model
	return highlight
end

-- Cette méthode permet de créer le halo d'une lumière lorsque la Mort voilée la voit pour la première fois : lueur
-- large et cœur plus clair, centrés sur la lumière.
-- Cette méthode permet de créer une image de halo (cachée) lorsqu'un halo est construit ou que son cœur est à refaire.
local function haloImage(gui: Instance, name: string, z: number): ImageLabel
	local image = Instance.new("ImageLabel")
	image.Name = name
	image.BackgroundTransparency = 1
	image.Image = HALO_TEXTURE
	image.ImageTransparency = 1
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.ZIndex = z
	image.Parent = gui
	return image
end

local function newHalo(gui: ScreenGui): Halo
	return {
		glow = haloImage(gui, "Glow", 1),
		core = haloImage(gui, "Core", HALO_CORE.z),
		shown = 0,
		clear = false,
	}
end

-- Cette méthode permet de savoir si rien de solide ne cache une lumière à la caméra lorsque son tour de vérification
-- vient : personnages, viewmodel (sous la caméra) et pièce de la lampe exclus, vitres et voiles traversés.
local function inSight(from: Vector3, light: Light, at: Vector3): boolean
	local toward = at - from
	local length = toward.Magnitude - HALO_SHORT
	if length <= 0 then
		return true
	end
	local exclude = SceneLights.bodies()
	table.insert(exclude, workspace.CurrentCamera)
	if light.Parent and light.Parent:IsA("BasePart") then
		table.insert(exclude, light.Parent)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	for _ = 1, HALO_PASSES do
		params.FilterDescendantsInstances = exclude
		local hit = workspace:Raycast(from, toward.Unit * length, params)
		if not hit then
			return true
		end
		-- Volume invisible d'un meuble habillé de la ferme : il cache comme le meuble gris
		if hit.Instance.Transparency < 0.5 or hit.Instance:GetAttribute(MapTags.Attributes.SightBlocker) == true then
			return false
		end
		table.insert(exclude, hit.Instance)
	end
	return false
end

-- Cette méthode permet de démarrer la vue de la Mort lorsque le client se lance.
function DeathSight.start()
	local player = Players.LocalPlayer
	local saved: Saved? = nil
	local effect: ColorCorrectionEffect? = nil
	local focus: DepthOfFieldEffect? = nil
	local veiled = -1
	local outlines: { [Model]: Highlight } = {}
	local halos: { [Light]: Halo } = {}
	local haloGui: ScreenGui? = nil
	-- lumières vérifiées à tour de rôle (une par image) : liste et place dans la liste
	local checkOrder: { Light } = {}
	local checkIndex = 0
	-- brouillard posé (l'Atmosphere de la nuit est alors retirée localement)
	local fogged = false

	CollectionService:GetInstanceAddedSignal(MapTags.Lamp):Connect(function(part)
		if saved then
			burnLamp(saved, part)
		end
	end)

	-- Cette méthode permet de poser la vue de la Mort lorsque le joueur prend le rôle : valeurs d'origine mémorisées.
	local function enable()
		-- Table forte : en clés faibles, le ramasse-miettes peut perdre la poignée Lua d'une lampe encore en place, qui ne
		-- serait plus rétablie (et serait renforcée deux fois). Les lampes sont posées une fois, au démarrage du serveur.
		local memo: Saved = { lighting = {}, fog = {}, atmosphere = nil, colors = {}, lamps = {} }
		for property, value in Sight.lighting do
			memo.lighting[property] = (Lighting :: any)[property];
			(Lighting :: any)[property] = value
		end
		for _, property in FOG_PROPS do
			memo.fog[property] = (Lighting :: any)[property]
		end
		Lighting.FogColor = Sight.fog.color
		fogged = false
		local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
		if atmosphere then
			local props = {}
			for property, value in Sight.atmosphere do
				props[property] = (atmosphere :: any)[property];
				(atmosphere :: any)[property] = value
			end
			memo.atmosphere = { instance = atmosphere, props = props }
		end
		-- Seule la correction de la nuit est remplacée : les autres (frisson d'un piège, Client.TrapCues) restent
		for _, child in Lighting:GetChildren() do
			if child:IsA("ColorCorrectionEffect") and child.Name == Sight.REPLACES and child.Enabled then
				table.insert(memo.colors, child)
				child.Enabled = false
			end
		end
		for _, part in CollectionService:GetTagged(MapTags.Lamp) do
			burnLamp(memo, part)
		end
		saved = memo
		local grade = Instance.new("ColorCorrectionEffect")
		grade.Name = EFFECT_NAME
		grade.Parent = Lighting
		effect = grade
		local depth = Instance.new("DepthOfFieldEffect")
		depth.Name = FOCUS_NAME
		for property, value in Sight.focus do
			(depth :: any)[property] = value
		end
		depth.Parent = Lighting
		focus = depth
		veiled = -1
	end

	-- Cette méthode permet de rendre la vue commune lorsque le joueur quitte le rôle de la Mort.
	local function disable()
		local memo = saved
		if memo then
			for property, value in memo.lighting do
				(Lighting :: any)[property] = value
			end
			for property, value in memo.fog do
				(Lighting :: any)[property] = value
			end
			local atmosphere = memo.atmosphere
			if atmosphere and fogged and atmosphere.instance.Parent == nil then
				atmosphere.instance.Parent = Lighting
			end
			fogged = false
			if atmosphere and atmosphere.instance.Parent then
				for property, value in atmosphere.props do
					(atmosphere.instance :: any)[property] = value
				end
			end
			for _, color in memo.colors do
				color.Enabled = true
			end
			for light, original in memo.lamps do
				light.Color = original.color
				light.Brightness = original.brightness
			end
		end
		saved = nil
		if effect then
			effect:Destroy()
			effect = nil
		end
		if focus then
			focus:Destroy()
			focus = nil
		end
		for model, highlight in outlines do
			highlight:Destroy()
			outlines[model] = nil
		end
		if haloGui then
			haloGui:Destroy()
			haloGui = nil
		end
		-- les cœurs sont dans l'interface de la gaze, pas dans celle des halos
		for _, halo in halos do
			halo.core:Destroy()
		end
		table.clear(halos)
		table.clear(checkOrder)
	end

	-- Cette méthode permet de poser le brouillard de la gaze lorsque la vue voilée change (`level` 0 à 1) : l'Atmosphere
	-- de la nuit est retirée localement tant qu'il y a du brouillard (Roblox ignorerait sinon Lighting.Fog*), remise
	-- une fois révélée.
	local function applyFog(level: number)
		local memo = saved
		if not memo then
			return
		end
		local start, finish = Sight.fogRange(level)
		local atmosphere = memo.atmosphere
		if atmosphere and not (start and finish) then
			-- sous le seuil : la brume de la nuit s'épaissit, le brouillard prendra le relais sans saut
			(atmosphere.instance :: any).Density = Sight.hazeAt(level)
		end
		if start and finish then
			Lighting.FogStart = start
			Lighting.FogEnd = finish
			if not fogged then
				fogged = true
				if atmosphere then
					atmosphere.instance.Parent = nil
				end
			end
		elseif fogged then
			fogged = false
			Lighting.FogStart = memo.fog.FogStart
			Lighting.FogEnd = memo.fog.FogEnd
			if atmosphere and atmosphere.instance.Parent == nil then
				atmosphere.instance.Parent = Lighting
			end
		end
	end

	-- Cette méthode permet de dessiner les halos des lumières à travers la gaze lorsque la frame commence (`level` : part
	-- voilée de la vue, 0 : aucun halo) : une lumière allumée devant la caméra et à découvert a sa lueur, plus petite et
	-- plus pâle au loin ; un faisceau de lampe torche tourné vers la Mort brille plus fort.
	local function updateHalos(level: number, dt: number)
		local camera = workspace.CurrentCamera
		local playerGui = player:FindFirstChildOfClass("PlayerGui")
		if not camera or not playerGui then
			return
		end
		local gui = haloGui
		if not gui or gui.Parent ~= playerGui then
			if gui then
				gui:Destroy()
			end
			local made = Instance.new("ScreenGui")
			made.Name = "DeathHalos"
			made.IgnoreGuiInset = true
			made.ResetOnSpawn = false
			-- juste sous la gaze (Client.DeathGauzeView, DisplayOrder -1) : la lumière passe à travers le tissu
			made.DisplayOrder = -2
			made.Parent = playerGui
			haloGui = made
			for _, halo in halos do
				halo.core:Destroy()
			end
			table.clear(halos)
			gui = made
		end
		local lights = if level > 0 then SceneLights.list() else {}
		local from = camera.CFrame.Position
		-- une lumière vérifiée par image, à tour de rôle (la liste est refaite à chaque tour complet)
		if level > 0 then
			if checkIndex >= #checkOrder then
				table.clear(checkOrder)
				for light in lights do
					table.insert(checkOrder, light)
				end
				checkIndex = 0
			end
			checkIndex += 1
			local light = checkOrder[checkIndex]
			local at = light and lights[light]
			if light and at then
				local halo = halos[light] or newHalo(gui)
				halos[light] = halo
				halo.clear = inSight(from, light, at)
			end
		end
		local height = gui.AbsoluteSize.Y
		-- le cœur va dans l'interface de la gaze, par-dessus le tissu (sous la lueur s'il n'y a pas de gaze)
		local gauze = playerGui:FindFirstChild(GAUZE_GUI)
		local coreParent = if gauze and gauze:IsA("ScreenGui") then gauze else gui
		for light, halo in halos do
			if halo.core.Parent == nil then
				-- la gaze a été démontée (réapparition, viewmodel refait) et le cœur avec elle : il est verrouillé, on le refait
				halo.core = haloImage(coreParent, "Core", HALO_CORE.z)
			elseif halo.core.Parent ~= coreParent then
				halo.core.Parent = coreParent
			end
			local at = lights[light]
			local target, size = 0, 0
			local screen
			if at then
				-- la place suit la caméra même pendant que le halo s'efface (revue de code)
				local point, _ = camera:WorldToViewportPoint(at)
				screen = point
				size = Sight.haloLook(math.max(point.Z, 0.5), light.Brightness, false)
			end
			if at and screen and light.Parent and light.Enabled and halo.clear then
				local point = screen
				if point.Z > 0 then
					local facing = false
					local holder = light.Parent
					if light:IsA("SpotLight") and holder and holder:IsA("Attachment") then
						local toward = (from - at).Unit
						facing = holder.WorldCFrame.LookVector:Dot(toward) > math.cos(math.rad(light.Angle / 2))
					end
					size, target = Sight.haloLook(point.Z, light.Brightness, facing)
					target *= level
				end
			end
			halo.shown += math.clamp(target - halo.shown, -HALO_FADE * dt, HALO_FADE * dt)
			if halo.shown <= 0.005 and not at then
				halo.glow:Destroy()
				halo.core:Destroy()
				halos[light] = nil
			elseif halo.shown <= 0.005 then
				halo.glow.Visible = false
				halo.core.Visible = false
			else
				if screen and screen.Z > 0 and size > 0 then
					local px = size * height
					halo.glow.Position = UDim2.fromOffset(screen.X, screen.Y)
					halo.glow.Size = UDim2.fromOffset(px, px)
					halo.core.Position = halo.glow.Position
					halo.core.Size = UDim2.fromOffset(px * HALO_CORE.size, px * HALO_CORE.size)
					halo.glow.ImageColor3 = light.Color
					halo.core.ImageColor3 = light.Color:Lerp(Color3.new(1, 1, 1), HALO_CORE.white)
				end
				halo.glow.Visible = true
				halo.core.Visible = true
				halo.glow.ImageTransparency = 1 - halo.shown
				halo.core.ImageTransparency = 1 - halo.shown * HALO_CORE.opacity
			end
		end
	end

	-- Cette méthode permet de suivre les silhouettes des mortels lorsque la frame commence (créées, masquées sous le
	-- surlignage de l'agonie ou la Mort révélée, de tout près seulement à travers la gaze, retirées quand le mortel sort
	-- du jeu).
	local function updateOutlines(shown: boolean)
		local seen = preys(player)
		local camera = workspace.CurrentCamera
		local from = if camera then camera.CFrame.Position else nil
		for model in seen do
			local highlight = outlines[model]
			if not highlight or not highlight.Parent then
				highlight = newOutline(model)
				outlines[model] = highlight
			end
			local pivot = model:GetPivot().Position
			local near = if from then Sight.silhouetteAt((pivot - from).Magnitude) else 0
			highlight.Enabled = shown and near > 0 and model:FindFirstChild(REVEAL_NAME) == nil
			if highlight.Enabled then
				local base = Sight.silhouette
				highlight.FillTransparency = 1 - (1 - base.FillTransparency) * near
				highlight.OutlineTransparency = 1 - (1 - base.OutlineTransparency) * near
			end
		end
		for model, highlight in outlines do
			if not seen[model] then
				highlight:Destroy()
				outlines[model] = nil
			end
		end
	end

	RunService.RenderStepped:Connect(function(dt)
		local active = Sight.active(player:GetAttribute(LA.LightRole))
		if active ~= (saved ~= nil) then
			if active then
				enable()
			else
				disable()
			end
		end
		if not active then
			return
		end
		local state = player:GetAttribute(LA.Veil)
		local age = DeathRules.veilAge(
			state,
			player:GetAttribute(LA.VeilAt),
			player:GetAttribute(LA.VeilHold),
			workspace:GetServerTimeNow()
		)
		-- au centième près : rien n'est réécrit tant que la vue ne change pas
		local level = math.floor(Sight.veiledAmount(state, age) * 100 + 0.5) / 100
		if level ~= veiled then
			veiled = level
			if effect then
				for property, value in Sight.gradeAt(level) do
					(effect :: any)[property] = value
				end
			end
			if focus then
				focus.FarIntensity = Sight.focus.FarIntensity * level
				focus.Enabled = level > 0
			end
			applyFog(level)
		end
		updateHalos(level, dt)
		updateOutlines(Sight.seesPrey(level))
	end)
end

return DeathSight
