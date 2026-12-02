-- Pose des buissons qui cassent les lignes de vue de plus de 115 studs (docs/carte-regles.md, règle 9) :
-- lune run tools/house-haies [-- pas directions tours parTour taille]
-- Part de la ferme sans ses buissons « Breaker » (FarmLayout.BREAKERS), lance des rayons depuis une grille de points
-- dehors (Shared.MapMetrics.castRay), puis choisit à chaque tour les points qui coupent le plus de rayons longs
-- (couverture gloutonne) : un point n'est retenu que hors des zones interdites (FarmLayout.naturalBlocked) et si le
-- buisson y dépasse la ligne des yeux. Imprime la liste à recopier dans FarmLayout.BREAKERS et les vues longues qui
-- restent. Valeurs par défaut : pas 6, 40 directions, 14 tours de 14 buissons, buissons de 9 studs.
local process = require("@lune/process")
local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local FarmLayout = loader:require("src/shared/FarmLayout")
local HouseGeometry = loader:require("src/shared/HouseGeometry")
local MapMetrics = loader:require("src/shared/MapMetrics")

local args = {}
for _, a in process.args do
	if a ~= "--" then
		table.insert(args, tonumber(a))
	end
end
local STEP, DIRS = args[1] or 6, args[2] or 40
local ROUNDS, PER_ROUND, SIZE = args[3] or 14, args[4] or 14, args[5] or 9
local LIMIT = 115
local EYE = MapMetrics.EYE

-- La ferme sans les buissons déjà posés par cet outil : la liste est recalculée de zéro
local layout = table.clone(FarmLayout)
layout.features = {}
for _, f in FarmLayout.features do
	if string.sub(f.id, 1, 7) ~= "Breaker" then
		table.insert(layout.features, f)
	end
end
local r = MapMetrics.raster(layout, HouseGeometry.build(layout))

-- Cette méthode permet de lister les rayons dont la vue porte au-delà de LIMIT lorsque l'on cherche où poser un
-- buisson : { x, z, dx, dz, distance vue }.
local function longRays()
	local rays = {}
	for z = STEP / 2, r.h, STEP do
		for x = STEP / 2, r.w, STEP do
			local origin = MapMetrics.cellIndex(r, x, z)
			if origin and MapMetrics.standable(r, origin) then
				for k = 1, DIRS do
					local a = (k - 0.5) / DIRS * 2 * math.pi
					local dx, dz = math.cos(a), math.sin(a)
					local seen = MapMetrics.castRay(r, x, z, dx, dz)
					if seen > LIMIT then
						table.insert(rays, { x, z, dx, dz, seen })
					end
				end
			end
		end
	end
	return rays
end

-- Cette méthode permet d'ajouter un buisson au raster lorsque l'outil vient de le choisir (même forme qu'en jeu :
-- boule enfoncée de HouseGeometry.BUSH_SINK).
local function stamp(cx: number, cz: number)
	local radius = SIZE / 2
	local cy = HouseGeometry.groundHeight(layout, cx, cz) + SIZE * (0.5 - HouseGeometry.BUSH_SINK)
	for x = math.floor(cx - radius), math.ceil(cx + radius) do
		for z = math.floor(cz - radius), math.ceil(cz + radius) do
			local index = MapMetrics.cellIndex(r, x + 0.5, z + 0.5)
			local d2 = (x + 0.5 - cx) ^ 2 + (z + 0.5 - cz) ^ 2
			if index and d2 <= radius * radius then
				r.sight[index] = math.max(r.sight[index], cy + math.sqrt(radius * radius - d2))
			end
		end
	end
end

-- Cette méthode permet de compter, pour chaque point candidat (grille de 2 studs), les rayons longs qu'un buisson
-- posé là couperait (la ligne des yeux passe sous son sommet) lorsque l'on choisit le prochain buisson.
local function coverage(rays, covered)
	local counts = {}
	for index, ray in rays do
		if covered[index] then
			continue
		end
		local x, z, dx, dz, seen = ray[1], ray[2], ray[3], ray[4], ray[5]
		local a = MapMetrics.cellIndex(r, x, z) :: number
		local b = MapMetrics.cellIndex(r, x + dx * seen, z + dz * seen) or a
		local eyeA, eyeB = r.ground[a] + EYE, r.ground[b] + EYE
		local marked = {}
		for t = 12, seen - 12, 2 do
			local px, pz = x + dx * t, z + dz * t
			local line = eyeA + (eyeB - eyeA) * t / seen
			for _, o in { { 0, 0 }, { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 } } do
				local gx, gz = math.floor((px + o[1]) / 2 + 0.5) * 2, math.floor((pz + o[2]) / 2 + 0.5) * 2
				local key = gx * 1000 + gz
				local top = HouseGeometry.groundHeight(layout, gx, gz) + SIZE * (1 - HouseGeometry.BUSH_SINK)
				if not marked[key] and line < top - 0.5 and (gx - px) ^ 2 + (gz - pz) ^ 2 <= 6.25 then
					marked[key] = true
					counts[key] = (counts[key] or 0) + 1
				end
			end
		end
	end
	return counts
end

local chosen = {}
for round = 1, ROUNDS do
	local rays = longRays()
	print(string.format("tour %d : %d rayons au-delà de %d studs", round, #rays, LIMIT))
	if #rays == 0 then
		break
	end
	local covered = {}
	for _ = 1, PER_ROUND do
		local bestKey, bestCount = nil, 0
		for key, n in coverage(rays, covered) do
			if n > bestCount then
				local gx, gz = key // 1000, key % 1000
				local index = MapMetrics.cellIndex(r, gx, gz)
				if
					index
					and MapMetrics.standable(r, index)
					and not FarmLayout.naturalBlocked(gx, gz, SIZE / 2 - 1, true)
				then
					bestKey, bestCount = key, n
				end
			end
		end
		if not bestKey then
			break
		end
		local gx, gz = bestKey // 1000, bestKey % 1000
		table.insert(chosen, string.format("{ %d, %d }", gx, gz))
		stamp(gx, gz)
		for index, ray in rays do
			local t = (gx - ray[1]) * ray[3] + (gz - ray[2]) * ray[4]
			if t > 0 and t < ray[5] then
				local px, pz = ray[1] + ray[3] * t, ray[2] + ray[4] * t
				if (px - gx) ^ 2 + (pz - gz) ^ 2 < 9 then
					covered[index] = true
				end
			end
		end
	end
end

local remaining = longRays()
table.sort(remaining, function(a, b)
	return a[5] > b[5]
end)
print(string.format("\n%d buissons ; %d rayons restent au-delà de %d studs", #chosen, #remaining, LIMIT))
print("FarmLayout.BREAKERS = {")
for i = 1, #chosen, 8 do
	print("\t" .. table.concat(chosen, ", ", i, math.min(i + 7, #chosen)) .. ",")
end
print("}")
print("\nVues longues restantes (départ → arrivée) :")
local shown = {}
for _, ray in remaining do
	local key = ray[1] * 1000 + ray[2]
	if not shown[key] then
		shown[key] = true
		print(
			string.format(
				"  (%d, %d) → (%.0f, %.0f) : %.0f studs",
				ray[1],
				ray[2],
				ray[1] + ray[3] * ray[5],
				ray[2] + ray[4] * ray[5],
				ray[5]
			)
		)
	end
	if #remaining > 0 and ray == remaining[math.min(#remaining, 15)] then
		break
	end
end
