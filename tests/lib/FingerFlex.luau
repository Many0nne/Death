-- Flexion des doigts du viewmodel de la Mort (#111, itération 3), partagée par la spec DeathViewmodelPose et par les
-- mesures des poses. Pour chaque doigt d'une pose, flexion signée de chaque articulation (MCP, PIP, DIP) : angle entre
-- le segment d'avant (métacarpien, phalange proximale, moyenne) et le suivant, compté positif vers la paume (normale
-- de la paume portée par le segment d'avant), négatif vers le dos de la main (hyperextension). Segments : têtes et
-- queues des os du rig (Shared.DeathViewmodelKeys.BONES) posées par Shared.DeathViewmodelPose.fk.
local P = require("src/shared/DeathViewmodelPose")

local FingerFlex = {}

FingerFlex.FINGERS = { "Index", "Middle", "Ring", "Pinky" }
FingerFlex.JOINTS = { "MCP", "PIP", "DIP" }
-- Hyperextension tolérée d'une PIP ou d'une DIP quand l'articulation d'avant fléchit (degrés) ; flexion en dessous de
-- laquelle une articulation est dite tendue (le sens de la DIP n'est comparé à celui de la PIP qu'au-delà)
FingerFlex.HYPER_MAX = 5
FingerFlex.STRAIGHT = 3

local B = P.BONE

-- Cette méthode permet de donner le dos d'une main au repos du rig (repère de la racine) lorsqu'on mesure un côté :
-- normale du plan poignet, jointure de l'index, jointure de l'auriculaire, orientée comme
-- Shared.DeathViewmodelKeys.LEFT_BACK (la main droite est le miroir de la gauche : son plan tourne dans l'autre sens).
local function restBack(side: string): Vector3
	-- Cette méthode permet de donner la normale du plan poignet, index, auriculaire d'un côté au repos du rig.
	local function normal(s: string): Vector3
		local w = B[s .. "_Hand"].head
		return (B[s .. "_Index1"].head - w):Cross(B[s .. "_Pinky1"].head - w).Unit
	end
	local sign = if normal("L"):Dot(P.KEYS_BACK) > 0 then 1 else -1
	return if side == "L" then normal("L") * sign else normal("R") * -sign
end

-- Cette méthode permet de mesurer la flexion des quatre doigts d'un côté ("L", "R") pour des déplacements d'os
-- (Shared.DeathViewmodelPose.fk) : { [doigt] = { MCP, PIP, DIP } } en degrés, autour de l'axe latéral du doigt (porté
-- par la main : perpendiculaire au métacarpien et au dos de la main), positifs vers la paume.
function FingerFlex.measure(deltas: { [string]: CFrame }, side: string): { [string]: { number } }
	local hand = side .. "_Hand"
	local dh = deltas[hand]
	local back = dh.Rotation * restBack(side)
	local out = {}
	for _, f in FingerFlex.FINGERS do
		local base = B[side .. "_" .. f .. "1"]
		local segs = { ((dh * base.head) - (dh * B[hand].head)).Unit }
		for k = 1, 3 do
			local name = side .. "_" .. f .. k
			local d = deltas[name]
			local b = B[name]
			table.insert(segs, ((d * b.tail) - (d * b.head)).Unit)
		end
		-- axe latéral : tourner le métacarpien autour de lui dans le sens positif l'amène vers la paume
		local axis = segs[1]:Cross(-back).Unit
		local angles = {}
		for j = 1, 3 do
			local a, b = segs[j], segs[j + 1]
			angles[j] = math.deg(math.atan2(a:Cross(b):Dot(axis), a:Dot(b)))
		end
		out[f] = angles
	end
	return out
end

-- Cette méthode permet de relever les doigts dont la courbe se casse lorsqu'une pose est contrôlée : une PIP ou une DIP
-- en hyperextension (au-delà de HYPER_MAX) alors que l'articulation d'avant fléchit, ou une DIP qui plie dans le sens
-- opposé à la PIP. Écarts { why, amount }.
function FingerFlex.issues(deltas: { [string]: CFrame }, side: string, tag: string)
	local issues = {}
	for f, a in FingerFlex.measure(deltas, side) do
		for j = 2, 3 do
			if a[j - 1] > FingerFlex.STRAIGHT and a[j] < -FingerFlex.HYPER_MAX then
				table.insert(issues, {
					why = string.format(
						"%s %s_%s : %s en hyperextension %.1f° alors que %s fléchit %.1f°",
						tag,
						side,
						f,
						FingerFlex.JOINTS[j],
						a[j],
						FingerFlex.JOINTS[j - 1],
						a[j - 1]
					),
					amount = -a[j],
				})
			end
		end
		if math.abs(a[2]) > FingerFlex.STRAIGHT and math.abs(a[3]) > FingerFlex.STRAIGHT and a[2] * a[3] < 0 then
			table.insert(issues, {
				why = string.format("%s %s_%s : DIP %.1f° opposée à la PIP %.1f°", tag, side, f, a[3], a[2]),
				amount = math.abs(a[3]),
			})
		end
	end
	return issues
end

return FingerFlex
