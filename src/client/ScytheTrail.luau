-- Traînée de la lame pendant la frappe (#150) : un Trail entre le talon et la pointe de la lame (pièce `Blade` du
-- groupe `Scythe` du modèle de la Mort), allumé seulement pendant la frappe et le dépassement d'un coup raté
-- (Shared.ScytheGesture.trails). Local au client : posé sur le viewmodel (Client.DeathViewmodel) et sur le corps de la
-- Mort vu par ce joueur (Client.CloakAnimator).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ScytheGesture = require(Shared:WaitForChild("ScytheGesture"))

local ScytheTrail = {}

-- Nom de la pièce de la lame et des instances créées
local BLADE = "Blade"
local NAME = "ScytheTrail"

-- Cette méthode permet de poser la traînée sur la lame d'une faux lorsqu'un viewmodel ou un corps de la Mort apparaît :
-- deux attaches aux bouts de la lame (le long de son plus grand côté), Trail éteint ; nil sans lame.
function ScytheTrail.attach(scythe: Instance?): Trail?
	local blade = scythe and scythe:FindFirstChild(BLADE, true)
	if not blade or not blade:IsA("BasePart") then
		return nil
	end
	local existing = blade:FindFirstChild(NAME)
	if existing and existing:IsA("Trail") then
		return existing
	end
	local size = blade.Size
	local axis = if size.X >= size.Y and size.X >= size.Z
		then Vector3.xAxis * size.X
		elseif size.Y >= size.Z then Vector3.yAxis * size.Y
		else Vector3.zAxis * size.Z
	local look = ScytheGesture.TRAIL
	local a0 = Instance.new("Attachment")
	a0.Name = NAME .. "Heel"
	a0.Position = -axis * look.reach
	a0.Parent = blade
	local a1 = Instance.new("Attachment")
	a1.Name = NAME .. "Tip"
	a1.Position = axis * look.reach
	a1.Parent = blade
	local trail = Instance.new("Trail")
	trail.Name = NAME
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = look.lifetime
	trail.MinLength = 0.05
	trail.FaceCamera = false
	trail.LightEmission = look.emission
	trail.Color = ColorSequence.new(look.color)
	trail.Transparency = NumberSequence.new(look.transparency, 1)
	trail.Enabled = false
	trail.Parent = blade
	return trail
end

-- Cette méthode permet d'allumer ou d'éteindre la traînée lorsque le geste change de phase (nil : rien à faire).
function ScytheTrail.set(trail: Trail?, frame: ScytheGesture.Frame?)
	if not trail then
		return
	end
	local on = frame ~= nil and ScytheGesture.trails(frame)
	if trail.Enabled ~= on then
		trail.Enabled = on
	end
end

return ScytheTrail
