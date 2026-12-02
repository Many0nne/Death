-- Vue de la Mort (#69, voilée / révélée #142), client, réservée au joueur Mort (réglages et règles : Shared.DeathSight) :
-- - Lighting (lumière ambiante, exposition) et brouillard (Atmosphere) réglés localement, valeurs d'origine rétablies
--   quand le joueur quitte le rôle ; rien n'est écrit côté serveur, les mortels gardent Shared.NightLighting ;
-- - correction colorimétrique propre (« DeathSight » sous Lighting, locale) à la place de celle de la nuit,
--   désactivée localement le temps du rôle : violet de nuit voilée, neutre révélée ;
-- - vue voilée : nette jusqu'à 15 studs, brouillée au-delà (« DeathSightFocus », DepthOfFieldEffect local), retirée
--   révélée ; le passage suit le geste (Shared.DeathSight.veiledAmount, calé sur DeathVeilAt) ;
-- - lampes de la maison (PointLight) rougies et renforcées localement : là où l'on peut la voir ;
-- - voilée, silhouette pâle (Highlight caché derrière les murs) sur chaque mortel en jeu, joueurs et, en Studio, faux
--   joueurs (mannequins tagués MatchAttributes.BotTag, attributs sur le mannequin). Un mortel déjà surligné par
--   l'agonie (Client.AgonyClient, « AgonyReveal ») garde ce seul surlignage.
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

local LA = LightAttributes

local EFFECT_NAME = "DeathSight"
local FOCUS_NAME = "DeathSightFocus"
local OUTLINE_NAME = "DeathSightPrey"
-- Surlignage posé par Client.AgonyClient sur un mortel ranimé révélé à la Mort
local REVEAL_NAME = "AgonyReveal"
-- Attribut des corps de la Mort (Server.DeathBody.ATTRIBUTE) : un faux joueur Mort hors manche a le rôle Mortal
local BODY_ATTRIBUTE = "DeathBody"

type Saved = {
	lighting: { [string]: any },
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

-- Cette méthode permet de démarrer la vue de la Mort lorsque le client se lance.
function DeathSight.start()
	local player = Players.LocalPlayer
	local saved: Saved? = nil
	local effect: ColorCorrectionEffect? = nil
	local focus: DepthOfFieldEffect? = nil
	local veiled = -1
	local outlines: { [Model]: Highlight } = {}

	CollectionService:GetInstanceAddedSignal(MapTags.Lamp):Connect(function(part)
		if saved then
			burnLamp(saved, part)
		end
	end)

	-- Cette méthode permet de poser la vue de la Mort lorsque le joueur prend le rôle : valeurs d'origine mémorisées.
	local function enable()
		-- Table forte : en clés faibles, le ramasse-miettes peut perdre la poignée Lua d'une lampe encore en place, qui ne
		-- serait plus rétablie (et serait renforcée deux fois). Les lampes sont posées une fois, au démarrage du serveur.
		local memo: Saved = { lighting = {}, atmosphere = nil, colors = {}, lamps = {} }
		for property, value in Sight.lighting do
			memo.lighting[property] = (Lighting :: any)[property];
			(Lighting :: any)[property] = value
		end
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
			local atmosphere = memo.atmosphere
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
	end

	-- Cette méthode permet de suivre les silhouettes des mortels lorsque la frame commence (créées, masquées sous le
	-- surlignage de l'agonie ou la Mort révélée, retirées quand le mortel sort du jeu).
	local function updateOutlines(shown: boolean)
		local seen = preys(player)
		for model in seen do
			local highlight = outlines[model]
			if not highlight or not highlight.Parent then
				highlight = newOutline(model)
				outlines[model] = highlight
			end
			highlight.Enabled = shown and model:FindFirstChild(REVEAL_NAME) == nil
		end
		for model, highlight in outlines do
			if not seen[model] then
				highlight:Destroy()
				outlines[model] = nil
			end
		end
	end

	RunService.RenderStepped:Connect(function()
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
		end
		updateOutlines(Sight.seesPrey(level))
	end)
end

return DeathSight
