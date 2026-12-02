-- Lumières de la scène vues par le client (#142) : lampes de la maison et de la ferme (PointLight « Light » des parts
-- MapTags.Lamp) et faisceaux des lampes torche (celui du porteur local, sous Terrain : Client.Flashlight ; ceux posés
-- sur la tête des autres par Server.FlashlightService, joueurs et, en Studio, mortels bots). Partagé par
-- Client.DeathCues (lampes qui vacillent près de la Mort) et Client.DeathSight (halos à travers la gaze).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MapTags = require(Shared:WaitForChild("MapTags"))
local MatchAttributes = require(Shared:WaitForChild("MatchAttributes"))

-- Faisceaux des lampes torche (Server.FlashlightService : Attachment sur la tête ; Client.Flashlight : celui du
-- porteur local, sous Terrain)
local SERVER_BEAM = "FlashlightBeam"
local LOCAL_BEAM = "LocalFlashlightBeam"

local SceneLights = {}

-- Cette méthode permet de lister les personnages (joueurs et mannequins des bots) lorsqu'une lumière ou un rayon doit
-- les parcourir.
function SceneLights.bodies(): { Instance }
	local list: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	for _, mannequin in CollectionService:GetTagged(MatchAttributes.BotTag) do
		table.insert(list, mannequin)
	end
	return list
end

-- Cette méthode permet de lister les lumières de la scène lorsque la frame commence, avec leur position.
function SceneLights.list(): { [Light]: Vector3 }
	local list = {}
	for _, part in CollectionService:GetTagged(MapTags.Lamp) do
		local light = part:FindFirstChild("Light")
		if light and light:IsA("Light") and part:IsA("BasePart") then
			list[light] = part.Position
		end
	end
	local own = workspace.Terrain:FindFirstChild(LOCAL_BEAM)
	if own and own:IsA("Attachment") then
		for _, light in own:GetChildren() do
			if light:IsA("Light") then
				list[light] = own.WorldPosition
			end
		end
	end
	for _, body in SceneLights.bodies() do
		local head = body:FindFirstChild("Head")
		local beam = head and head:FindFirstChild(SERVER_BEAM)
		if beam and beam:IsA("Attachment") then
			for _, light in beam:GetChildren() do
				if light:IsA("Light") then
					list[light] = beam.WorldPosition
				end
			end
		end
	end
	return list
end

return SceneLights
