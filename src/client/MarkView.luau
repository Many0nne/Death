-- Écran d'un mortel frappé par la faux (#144), client, d'après ses attributs publics (Shared.ScytheAttributes, écrits
-- par Server.ScytheService) et les règles de Shared.MarkLook :
-- - DeathMarked : teinte grise (ColorCorrectionEffect local) tant qu'il est marqué ;
-- - DeathHit / DeathHitAt : au 1er coup il trébuche, au 2e il chute (la vue plonge et penche, posée après la caméra de
--   Roblox à chaque image : la caméra de Roblox repart du regard de l'image précédente, le décalage posé est donc
--   retiré juste avant elle, sans quoi il s'accumule et la vue reste au sol, constaté dans Studio).
-- Purement local et visuel ; le cœur qui s'emballe viendra avec #143 (il lira DeathMarked).
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MarkLook = require(Shared:WaitForChild("MarkLook"))
local ScytheAttributes = require(Shared:WaitForChild("ScytheAttributes"))

local SA = ScytheAttributes

-- Étapes de rendu du geste : le décalage est retiré juste avant la caméra de Roblox et posé juste après
local STEP_UNDO = "DeathMarkShakeUndo"
local STEP_APPLY = "DeathMarkShake"

local MarkView = {}

-- Cette méthode permet de démarrer l'écran du mortel frappé lorsque le client se lance.
function MarkView.start()
	local player = Players.LocalPlayer
	local tint = Instance.new("ColorCorrectionEffect")
	tint.Name = "DeathMark"
	tint.Enabled = false
	tint.Parent = Lighting
	local amount = 0
	-- dernier coup déjà joué (instant du serveur) : un attribut relu ne rejoue pas le geste
	local playedAt: number? = player:GetAttribute(SA.HitAt)
	-- décalage posé sur la caméra à l'image précédente (retiré avant que la caméra de Roblox ne relise son regard)
	local applied: CFrame? = nil

	-- Cette méthode permet de retirer le décalage de l'image précédente lorsque la caméra de Roblox va se mettre à jour.
	local function undo()
		local camera = workspace.CurrentCamera
		if applied and camera then
			camera.CFrame = camera.CFrame * applied:Inverse()
		end
		applied = nil
	end

	-- Cette méthode permet d'arrêter le geste lorsqu'il est fini ou remplacé : décalage retiré, étapes débranchées.
	local function stop()
		undo()
		RunService:UnbindFromRenderStep(STEP_UNDO)
		RunService:UnbindFromRenderStep(STEP_APPLY)
	end

	RunService.RenderStepped:Connect(function(dt)
		amount = MarkLook.approachTint(amount, player:GetAttribute(SA.Marked) == true, dt)
		local t = MarkLook.TINT
		tint.Enabled = amount > 0
		if amount > 0 then
			tint.Saturation = t.saturation * amount
			tint.Brightness = t.brightness * amount
			tint.Contrast = t.contrast * amount
			tint.TintColor = Color3.new(1, 1, 1):Lerp(t.color, amount)
		end
	end)

	-- Cette méthode permet de jouer le geste d'un coup reçu lorsque DeathHitAt change : la vue trébuche ou chute, posée
	-- après la caméra de Roblox jusqu'à la fin du geste.
	local function onHit()
		local at = player:GetAttribute(SA.HitAt)
		local kind = player:GetAttribute(SA.Hit)
		if type(at) ~= "number" or at == playedAt then
			return
		end
		playedAt = at
		stop()
		RunService:BindToRenderStep(STEP_UNDO, Enum.RenderPriority.Camera.Value - 1, undo)
		RunService:BindToRenderStep(STEP_APPLY, Enum.RenderPriority.Camera.Value + 1, function()
			local age = workspace:GetServerTimeNow() - at
			local camera = workspace.CurrentCamera
			if MarkLook.shakeDone(kind, age) or not camera then
				stop()
				return
			end
			local pitch, roll, drop = MarkLook.shake(kind, age)
			local offset = CFrame.new(0, -drop, 0) * CFrame.Angles(-pitch, 0, roll)
			camera.CFrame = camera.CFrame * offset
			applied = offset
		end)
	end
	player:GetAttributeChangedSignal(SA.HitAt):Connect(onHit)
end

return MarkView
