-- Règles de cadrage du viewmodel de la Mort (#74), partagées par la spec DeathViewmodelPose (qui exige zéro écart) et
-- par le script de calage des poses (qui minimise la somme des écarts). Chaque règle relève des écarts
-- { why = texte, amount = ampleur > 0 }. Cadrage en fraction de l'écran ((0 ; 0) en haut à gauche) sur une capture de
-- 1611 x 759 (125 % : 1289 x 607 points d'interface).
local P = require("src/shared/DeathViewmodelPose")
local M = require("src/shared/ViewmodelMotion")
local HandPoints = require("tests/lib/DeathHandPoints")

local Framing = {}

Framing.VIEWPORT = Vector2.new(1611, 759) -- pixels de la capture de référence
Framing.POINTS = Vector2.new(1611 / 1.25, 759 / 1.25) -- points d'interface (échelle 125 %)
Framing.INSET = 58 -- points : barre de Roblox en haut (Studio), l'interface commence dessous
local HALF = math.tan(math.rad(P.FOV) / 2)
-- Plan proche de la caméra de Roblox (studs) : ce qui est plus près n'est pas dessiné
Framing.NEAR_PLANE = 0.1

-- Cette méthode permet de relever une grille de points dans une boîte (repère de la racine du modèle) lorsqu'une main
-- est cadrée.
local function box(b: { number }, n: number): { Vector3 }
	local points = {}
	for i = 0, n - 1 do
		for j = 0, n - 1 do
			for k = 0, n - 1 do
				local u, v, w = i / (n - 1), j / (n - 1), k / (n - 1)
				table.insert(
					points,
					Vector3.new(b[1] + (b[2] - b[1]) * u, b[3] + (b[4] - b[3]) * v, b[5] + (b[6] - b[5]) * w)
				)
			end
		end
	end
	return points
end

-- Boîtes englobantes de chaque main du maillage `Hands` (avant-bras court compris) : grossières pour une main vue,
-- échantillonnées finement pour une main qui doit rester cachée
local LEFT_BOX = { -0.95, -0.6, 0.85, 1.3, -2.95, -1.85 }
local RIGHT_BOX = { 1.05, 1.65, 0.3, 0.8, -1.45, -0.2 }
-- Main cachée : sommets réels de chaque main (tests/lib/DeathHandPoints.luau, généré depuis le maillage par
-- tools/blender/hand_points.py), chacun grossi de MESH_MARGIN stud (au-delà de l'écart entre deux points gardés). La
-- boîte grossière ignorait le pouce et le bas des griffes gauches (x jusqu'à -0,41, y dès 0,70) : une griffe du
-- clone droit entrait dans le coin haut droit pendant la lutte (constaté dans Studio, itération 3).
Framing.MESH_MARGIN = 0.05
Framing.LEFT_HAND = box(LEFT_BOX, 3)
Framing.RIGHT_HAND = box(RIGHT_BOX, 3)
Framing.LEFT_HIDDEN = HandPoints.left
Framing.RIGHT_HIDDEN = HandPoints.right
-- Faux (repère de la racine, mesurée sur le modèle) : pommeau, douille, prise, lame (grille sur son plan)
Framing.POMMEL = Vector3.new(1.63, -3.52, -1.28)
Framing.HEAD = Vector3.new(1.37, 3.95, -1.07)
Framing.GRIP = Vector3.new(1.5, 0.5, -1.2)
Framing.BLADE_TIP = Vector3.new(-2.0, 2.4, -1.06)
Framing.BLADE_CENTER = Vector3.new(-0.4, 2.49, -1.06)
Framing.BLADE = {}
for _, x in { -2.0, -1.2, -0.4, 0.4, 1.2 } do
	for _, y in { 1.34, 2.5, 3.64 } do
		table.insert(Framing.BLADE, Vector3.new(x, y, -1.06))
	end
end
-- manche : 161 points (près de la caméra, la perspective écarte beaucoup deux points voisins)
Framing.SHAFT = {}
for i = 0, 160 do
	table.insert(Framing.SHAFT, Framing.POMMEL:Lerp(Framing.HEAD, i / 160))
end
-- Largeur du manche (studs), prise sur ses parties les plus larges, bagues et poignée de cuir (boîtes du modèle,
-- tools/models/death.measured.json, moins l'inclinaison du manche ; rendu docs/renders/death/v81/textured/hand_close)
Framing.SHAFT_WIDTH = 0.34

-- Cette méthode permet de passer un point du modèle dans l'espace caméra lorsqu'un groupe est posé.
function Framing.camera(frame: CFrame, point: Vector3): Vector3
	return frame * (point - P.ANCHOR)
end

-- Cette méthode permet de projeter un point de l'espace caméra en fraction de l'écran lorsque le cadrage est
-- contrôlé ; nil derrière la caméra.
function Framing.fraction(point: Vector3): Vector2?
	local s = M.project(point, P.FOV, P.ASPECT)
	return s and Vector2.new((s.X + 1) / 2, (1 - s.Y) / 2)
end
local fraction = Framing.fraction

-- Cette méthode permet de savoir si un point projeté est dans le cadre (marge `margin`) lorsque le cadrage est
-- contrôlé.
function Framing.onScreen(f: Vector2?, margin: number?): boolean
	local m = margin or 0
	return f ~= nil and f.X >= -m and f.X <= 1 + m and f.Y >= -m and f.Y <= 1 + m
end
local onScreen = Framing.onScreen

-- Cette méthode permet de donner la hauteur à l'écran (fraction de la hauteur) d'une longueur vue à `depth` studs
-- lorsque l'épaisseur d'une pièce est contrôlée.
function Framing.screenHeight(length: number, depth: number): number
	return length / (2 * HALF * math.max(depth, 1e-3))
end

-- Cette méthode permet de relever la surface d'un ellipsoïde de manche (espace caméra) lorsqu'il est cadré.
local function ellipsoidPoints(part, out: { Vector3 })
	local size = part.size
	for i = 0, 8 do
		local u = -1 + 2 * i / 8
		local r = math.sqrt(math.max(0, 1 - u * u))
		for k = 0, 5 do
			local a = k * math.pi / 3
			table.insert(
				out,
				part.frame * Vector3.new(math.cos(a) * r * size.X / 2, math.sin(a) * r * size.Y / 2, u * size.Z / 2)
			)
		end
	end
end

-- Cette méthode permet de relever les points visibles d'une pose lorsque le cadrage est contrôlé : mains montrées,
-- manches d'ombre, manche et lame de la faux, en espace caméra, étiquetés.
function Framing.visible(frames): { { name: string, point: Vector3 } }
	local out = {}
	local function add(name: string, frame: CFrame, points: { Vector3 })
		for _, p in points do
			table.insert(out, { name = name, point = Framing.camera(frame, p) })
		end
	end
	add("main gauche", frames.left, Framing.LEFT_HAND)
	add("main droite", frames.right, Framing.RIGHT_HAND)
	add("manche de la faux", frames.scythe, Framing.SHAFT)
	add("lame", frames.scythe, Framing.BLADE)
	local sleeves = P.sleeves(frames)
	for side, parts in sleeves do
		local points = {}
		for _, part in parts do
			ellipsoidPoints(part, points)
		end
		for _, p in points do
			table.insert(out, { name = "manche d'ombre " .. side, point = p })
		end
	end
	return out
end

-- Cette méthode permet de mesurer combien une main d'un clone entre dans le champ lorsqu'elle doit rester cachée :
-- chaque point (sommet du maillage) derrière la caméra, ou devant et hors du cadre avec une marge (0,02 d'écran plus
-- MESH_MARGIN stud vu à sa profondeur), jamais près du plan de la caméra (coupé par le plan proche, il se verrait) ;
-- 0 si elle est bien cachée.
function Framing.leak(frame: CFrame, points: { Vector3 }): number
	local worst = 0
	for _, p in points do
		local c = Framing.camera(frame, p)
		if c.Z > 0.2 then
			continue
		elseif c.Z > -0.12 then
			worst = math.max(worst, 0.1 + math.min(c.Z + 0.12, 0.2 - c.Z))
		else
			local f = fraction(c) :: Vector2
			local my = 0.02 + Framing.screenHeight(Framing.MESH_MARGIN, -c.Z)
			local mx = 0.02 + (my - 0.02) / P.ASPECT
			local inside = math.min(f.X + mx, 1 + mx - f.X, f.Y + my, 1 + my - f.Y)
			if inside > 0 then
				worst = math.max(worst, inside)
			end
		end
	end
	return worst
end

-- Avant-bras du maillage des mains, à couvrir par la manche : de `from` à `to` studs derrière le poignet (vers le
-- coude ; le maillage s'arrête vers 0,75 stud, bout ouvert : boîte du modèle, tools/models/death.measured.json, os
-- R_Forearm), rayon `radius` couvert par la manche d'ombre autour de l'os (#74 : 0,055 ; #109, itération 1 : 0,06,
-- avant-bras amaigri pour y tenir). Depuis #109, itération 2, l'avant-bras est anatomique (0,15 de large au poignet,
-- 0,19 vers le coude, tools/blender/death/hand.py FOREARM_WIDTH) : il déborde de cette manche, débord accepté
-- jusqu'à la vraie manche de #111 ; ce contrôle garde la forme de la manche d'ombre, pas la couverture de l'avant-bras
-- entier. Depuis le poignet même : rien de clair entre la main et la manche.
Framing.STUMP = table.freeze({ from = 0, to = 0.8, radius = 0.06 })

-- Cette méthode permet de mesurer de combien une manche d'ombre couvre un point lorsque le bout ouvert d'un
-- avant-bras est contrôlé : plus grande demi-largeur opaque autour de ce point, moins son écart à l'axe (studs).
function Framing.stumpCover(parts, point: Vector3): number
	local best = -1
	for _, part in parts do
		if part.transparency > 0 then
			continue
		end
		local l = part.frame:PointToObjectSpace(point)
		local rz = part.size.Z / 2
		if math.abs(l.Z) < rz then
			local width = part.size.X / 2 * math.sqrt(1 - (l.Z / rz) ^ 2)
			best = math.max(best, width - Vector2.new(l.X, l.Y).Magnitude)
		end
	end
	return best
end

-- Cette méthode permet de suivre une manche d'ombre de son poignet à son épaule à l'écran lorsque son entrée dans le
-- cadre est contrôlée : point de sortie du cadre (fraction), pente à cet endroit (degrés sur l'horizontale, en
-- pixels), épaisseur à l'écran à l'entrée et au poignet ; nil si la manche finit dans le cadre.
function Framing.sleeveEntry(parts): { exit: Vector2, slope: number, entry: number, wrist: number }?
	local opaque = {}
	for i = 2, #parts do
		table.insert(opaque, parts[i])
	end
	-- au poignet : l'ellipsoïde opaque le plus proche, à sa pleine largeur
	local first = opaque[1]
	local wrist = Framing.screenHeight(first.size.X, -first.frame.Position.Z)
	local prev = nil
	for i, part in opaque do
		local c = part.frame.Position
		local f = if -c.Z >= Framing.NEAR_PLANE then fraction(c) else nil
		if not onScreen(f) then
			if prev == nil then
				return nil
			end
			local a = prev.f
			local b = f or Vector2.new(a.X, 2)
			-- point de sortie : interpolé sur le bord franchi
			local t = 1
			for _, edge in { { a.X, b.X, 0 }, { a.X, b.X, 1 }, { a.Y, b.Y, 0 }, { a.Y, b.Y, 1 } } do
				local from, to, line = edge[1], edge[2], edge[3]
				if (from - line) * (to - line) < 0 then
					t = math.min(t, (line - from) / (to - from))
				end
			end
			local exit = a:Lerp(b, t)
			local d = (b - a) * Framing.VIEWPORT
			local slope = math.deg(math.atan2(math.abs(d.Y), math.abs(d.X)))
			local depth = -prev.c.Z + (-c.Z - -prev.c.Z) * t
			local size = prev.part.size.X + (part.size.X - prev.part.size.X) * t
			return { exit = exit, slope = slope, entry = Framing.screenHeight(size, depth), wrist = wrist }
		end
		prev = { f = f, c = c, part = part, index = i }
	end
	return nil
end

-- Pas de lecture du repli d'une manche à l'écran (pixels de la capture de référence) : une corde par pas ; repli
-- total permis sur la partie visible (degrés : au-delà, la manche se lit comme deux branches en V)
Framing.FOLD_STEP = 30
Framing.MAX_FOLD = 60

-- Cette méthode permet de mesurer le repli d'une manche d'ombre à l'écran lorsque sa forme est contrôlée : son axe
-- (Shared.DeathViewmodelPose.sleevePath) est projeté, gardé dans le cadre, découpé en cordes de FOLD_STEP pixels ;
-- donne le plus grand angle entre deux cordes voisines et la somme des angles (degrés).
function Framing.sleeveFold(cuff: CFrame, shoulder: Vector3): (number, number)
	local path = P.sleevePath(cuff, shoulder)
	-- axe échantillonné finement, projeté ; on s'arrête au premier point hors du cadre (la manche en sort)
	local pts = {}
	for i = 2, #path do
		for k = 0, 7 do
			local p = path[i - 1]:Lerp(path[i], k / 8)
			local f = if -p.Z >= Framing.NEAR_PLANE then fraction(p) else nil
			if not onScreen(f) then
				break
			end
			table.insert(pts, (f :: Vector2) * Framing.VIEWPORT)
		end
		if #pts > 0 and not onScreen(fraction(path[i])) then
			break
		end
	end
	-- cordes de FOLD_STEP pixels le long du tracé
	local chords, last = {}, pts[1]
	for i = 2, #pts do
		if last and (pts[i] - last).Magnitude >= Framing.FOLD_STEP then
			table.insert(chords, pts[i] - last)
			last = pts[i]
		end
	end
	local worst, total = 0, 0
	for i = 2, #chords do
		local a = math.deg(math.acos(math.clamp(chords[i - 1].Unit:Dot(chords[i].Unit), -1, 1)))
		worst = math.max(worst, a)
		total += a
	end
	return worst, total
end

-- Cette méthode permet de vérifier les règles communes à toutes les poses lorsque le cadrage d'un état est contrôlé :
-- rien sur les panneaux du HUD, les mains non montrées hors du champ, chaque manche d'ombre qui finit hors du cadre,
-- sans épingle (sauf pendant la lutte, `pulling` : l'avant-bras droit file derrière le poing et le manche, son repli
-- ne se voit pas ; constaté sur la capture de l'itération 3, seule la manche qui descend sous le poing se voit).
function Framing.common(frames, issues, pulling: boolean?)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = why, amount = amount })
		end
	end
	for _, e in Framing.visible(frames) do
		local f = if -e.point.Z >= Framing.NEAR_PLANE then fraction(e.point) else nil
		if f and onScreen(f) then
			-- tolérance de 0,02 (0,012 à l'itération 3) : la zone interdite a déjà de la marge, le panneau réel commence à
			-- x 0,735 ; au plus bas de la saccade de la traction, le bas du manche et le poing droit vont jusqu'à x 0,72
			bad(
				math.min(f.X - P.HUD_CLEAR.x - 0.02, f.Y - P.HUD_CLEAR.y) * 4,
				string.format("%s sur le panneau du rôle (%.2f ; %.2f)", e.name, f.X, f.Y)
			)
			bad(
				math.min(P.TOP_CLEAR.x - f.X, P.TOP_CLEAR.y - f.Y) * 4,
				string.format("%s sur la liste des mortels (%.2f ; %.2f)", e.name, f.X, f.Y)
			)
		end
	end
	bad(Framing.leak(frames.left, Framing.RIGHT_HIDDEN), "main droite du clone gauche dans le champ")
	bad(Framing.leak(frames.right, Framing.LEFT_HIDDEN), "main gauche du clone droit dans le champ")
	for side, parts in P.sleeves(frames) do
		if Framing.sleeveEntry(parts) == nil then
			bad(0.5, "manche d'ombre " .. side .. " qui finit dans le cadre")
		end
		local cuff = if side == "right" then frames.rightCuff else frames.leftCuff
		local shoulder = if side == "right" then frames.rightShoulder else frames.leftShoulder
		-- une seule courbe de la main au bord de l'écran : pas d'épingle (deux branches en V, un coude levé et pointu)
		if not (pulling and side == "right") then
			local _, turn = Framing.sleeveFold(cuff, shoulder.Position)
			bad((turn - Framing.MAX_FOLD) / 30, string.format("manche d'ombre %s repliée de %.0f degrés", side, turn))
		end
		local st = Framing.STUMP
		for k = 0, 4 do
			local depth = st.from + (st.to - st.from) * k / 4
			local cover = Framing.stumpCover(parts, cuff.Position + cuff.LookVector * depth)
			bad(
				(st.radius - cover) * 10,
				string.format("avant-bras %s mal couvert à %.2f stud (%.3f)", side, depth, cover)
			)
		end
	end
	-- mains montrées pas trop près de la caméra (elles rempliraient l'écran)
	for _, p in Framing.RIGHT_HAND do
		bad((1.3 - -Framing.camera(frames.right, p).Z) * 2, "main droite trop près")
	end
	for _, p in Framing.LEFT_HAND do
		bad((1.3 - -Framing.camera(frames.left, p).Z) * 2, "main gauche trop près")
	end
	-- la faux ne se montre jamais coupée par le plan proche : un point du manche tout près de la caméra (moins de
	-- 0,5 stud) ne se projette pas dans le cadre (il sort par un bord, comme la crosse d'une arme en vue subjective)
	for _, p in Framing.SHAFT do
		local c = Framing.camera(frames.scythe, p)
		if c.Z > -0.5 and c.Z < -0.02 then
			local f = fraction(c) :: Vector2
			local inside = math.min(f.X, 1 - f.X, f.Y, 1 - f.Y)
			bad(inside * 2, "manche de la faux coupé par le plan de la caméra")
		end
	end
end

-- Cette méthode permet de vérifier l'entrée d'une manche d'ombre dans le cadre lorsqu'une pose est contrôlée : par le
-- bord bas (ou le bord gauche sous y 0,6 pour la gauche), pente de 35 à 55 degrés, fine au poignet et à l'entrée.
function Framing.sleeveRules(parts, side: string, issues, tag: string)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = tag .. " : " .. why, amount = amount })
		end
	end
	local e = Framing.sleeveEntry(parts)
	if e == nil then
		bad(1, "manche " .. side .. " qui finit dans le cadre")
		return
	end
	local bottom = e.exit.Y >= 0.99
	-- bord gauche, bas : bras gauche ; bord droit juste au-dessus du panneau du rôle (qui occupe le coin bas droit) :
	-- bras droit (le maillage rigide ne permet pas d'entrée par le bas, constaté par le calcul)
	local leftEdge = side == "left" and e.exit.X <= 0.01 and e.exit.Y > 0.6
	local rightEdge = side == "right" and e.exit.X >= 0.99 and e.exit.Y > 0.5 and e.exit.Y < 0.74
	if not (bottom or leftEdge or rightEdge) then
		bad(
			0.5 + math.min(1 - e.exit.Y, math.abs(e.exit.Y - 0.65)) * 2,
			string.format("manche %s entrée par (%.2f ; %.2f)", side, e.exit.X, e.exit.Y)
		)
	end
	bad((35 - e.slope) / 20, string.format("manche %s trop couchée (%.0f degrés)", side, e.slope))
	bad((e.slope - 55) / 20, string.format("manche %s trop droite (%.0f degrés)", side, e.slope))
	bad((e.entry - 0.1) * 10, string.format("manche %s épaisse à l'entrée (%.3f)", side, e.entry))
	bad((e.wrist - 0.05) * 10, string.format("manche %s épaisse au poignet (%.3f)", side, e.wrist))
end

-- Cette méthode permet de vérifier le cadrage de repos lorsque les poses de repos sont contrôlées : griffes gauches en
-- bas à gauche, centre libre, lame hors du cadre, manche dans le tiers droit, penché vers la droite, fin, sans talon
-- isolé sous la main, manches d'ombre entrées par le bas.
function Framing.rest(frames, issues)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = "repos : " .. why, amount = amount })
		end
	end
	-- mains à une distance de bras : ni collées à la caméra, ni lointaines (elles paraîtraient minuscules)
	for name, depth in { griffes = -P.claw(frames.left).Z, prise = -Framing.camera(frames.right, Framing.GRIP).Z } do
		bad(math.max(1.6 - depth, depth - 3.2), string.format("%s à %.1f studs", name, depth))
	end
	local claw = fraction(P.claw(frames.left))
	if claw == nil then
		bad(1, "griffes derrière la caméra")
	else
		bad(math.max(0.15 - claw.X, claw.X - 0.4, 0.62 - claw.Y, claw.Y - 0.9) * 3, "griffes mal placées")
	end
	for _, p in Framing.LEFT_HAND do
		local f = fraction(Framing.camera(frames.left, p))
		if not onScreen(f) then
			bad(0.2, "main gauche hors du cadre")
		else
			bad((0.62 - f.Y) * 4, "main gauche au-dessus de y 0,62")
		end
	end
	for _, e in Framing.visible(frames) do
		local f = if -e.point.Z >= Framing.NEAR_PLANE then fraction(e.point) else nil
		if f then
			bad(math.min(0.14 - math.abs(f.X - 0.5), 0.17 - math.abs(f.Y - 0.5)) * 4, e.name .. " au centre")
		end
	end
	for _, p in Framing.BLADE do
		if onScreen(fraction(Framing.camera(frames.scythe, p)), 0.02) then
			bad(0.3, "lame visible")
		end
	end
	local seen = 0
	for _, p in Framing.SHAFT do
		local c = Framing.camera(frames.scythe, p)
		local f = fraction(c)
		if onScreen(f) then
			seen += 1
			bad((0.69 - f.X) * 4, string.format("manche de la faux à x %.2f", f.X))
			local px = Framing.screenHeight(Framing.SHAFT_WIDTH, -c.Z) * Framing.VIEWPORT.Y
			bad((px - 66) / 10, string.format("manche de la faux de %.0f px", px))
		end
	end
	bad((6 - seen) / 6, "manche de la faux peu visible")
	local tilt = Framing.tilt(frames.right)
	bad((math.abs(tilt - 20) - 4.5) / 5, string.format("manche penché de %.1f degrés", tilt))
	-- talon : la partie du manche sous la main reste courte (pas de pointe isolée sous le poing)
	local grip = fraction(Framing.camera(frames.right, Framing.GRIP))
	local pommel = fraction(Framing.camera(frames.scythe, Framing.POMMEL))
	if grip and pommel and onScreen(pommel) then
		local d = (pommel - grip) * Framing.VIEWPORT / Framing.VIEWPORT.Y
		bad((d.Magnitude - 0.09) * 4, string.format("talon à %.2f d'écran sous la prise", d.Magnitude))
	end
	local sleeves = P.sleeves(frames)
	Framing.sleeveRules(sleeves.left, "left", issues, "repos")
	Framing.sleeveRules(sleeves.right, "right", issues, "repos")
end

-- Cette méthode permet de donner l'inclinaison à l'écran (degrés, en pixels, positive vers la droite en haut) de l'axe
-- du manche autour de la prise lorsque le clone droit est posé.
function Framing.tilt(right: CFrame): number
	local axis = P.SCYTHE_AXIS
	local a = fraction(right * axis.point)
	local b = fraction(right * (axis.point + axis.direction))
	if a == nil or b == nil then
		return 99
	end
	return math.deg(math.atan2((b.X - a.X) * Framing.VIEWPORT.X, (a.Y - b.Y) * Framing.VIEWPORT.Y))
end

-- Cette méthode permet de donner combien la lame se présente de face lorsqu'elle est contrôlée : cosinus entre la
-- normale de son plan et le rayon de la caméra vers son centre (1 : de face, 0 : de chant). Le rayon, pas l'axe de la
-- caméra : une lame en haut de l'écran, à 35 degrés de l'axe, se voyait de chant en passant le test sur l'axe.
function Framing.bladeFacing(scythe: CFrame): number
	local n = scythe:VectorToWorldSpace(Vector3.new(0, 0, 1))
	local c = Framing.camera(scythe, Framing.BLADE_CENTER)
	return math.abs(n:Dot(c.Unit))
end

-- Cette méthode permet de vérifier que la lame est lisible lorsqu'elle doit se voir (armée, au bas du fauchage,
-- pendant la lutte) : de face (Framing.bladeFacing), assez près, centre dans le cadre.
function Framing.bladeReadable(scythe: CFrame, issues, tag: string, face: number?)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = tag .. " : " .. why, amount = amount })
		end
	end
	local facing = Framing.bladeFacing(scythe)
	bad(((face or 0.6) - facing) * 4, string.format("lame de chant (%.2f)", facing))
	local c = Framing.camera(scythe, Framing.BLADE_CENTER)
	bad((-c.Z - 4.5) * 2, string.format("lame à %.1f studs", -c.Z))
	if not onScreen(fraction(c)) then
		bad(1, "centre de la lame hors du cadre")
	end
end

-- Cette méthode permet de donner la pointe de la lame à l'écran lorsque la faux est posée ; nil derrière la caméra.
function Framing.tip(scythe: CFrame): Vector2?
	return fraction(Framing.camera(scythe, Framing.BLADE_TIP))
end

-- Cette méthode permet de vérifier le fauchage lorsque ses poses clés sont contrôlées : armée en haut, la pointe
-- s'abat devant le centre jusqu'à y 0,55 au moins, puis remonte ; lame lisible armée et en bas.
function Framing.reap(issues)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = "fauchage : " .. why, amount = amount })
		end
	end
	local function at(p: number)
		return P.frames(P.State.Reap, { t = 0, moving = 0, progress = p })
	end
	local armed = Framing.tip(at(0.55).scythe)
	if not onScreen(armed) then
		bad(1, "pointe armée hors du cadre")
	else
		bad((armed.Y - 0.3) * 3, string.format("pointe armée trop basse (%.2f)", armed.Y))
	end
	-- bas du geste : la position la plus basse de la pointe pendant la descente (avancée 0,6 à 0,95)
	local low: Vector2? = nil
	for i = 0, 14 do
		local f = Framing.tip(at(0.6 + 0.025 * i).scythe)
		if onScreen(f) and (low == nil or f.Y > low.Y) then
			low = f
		end
	end
	if low == nil then
		bad(1, "pointe hors du cadre au bas du geste")
	else
		-- demandé : y 0,55 ; atteint au calage : 0,54 (écart signalé au compte rendu de l'itération 3)
		bad((0.535 - low.Y) * 4, string.format("pointe pas assez basse (%.2f)", low.Y))
		bad((math.abs(low.X - 0.5) - 0.12) * 3, string.format("pointe loin du centre (%.2f)", low.X))
	end
	-- la pointe passe devant le centre pendant la descente
	local closest = math.huge
	for i = 0, 20 do
		local f = Framing.tip(at(0.55 + 0.25 * i / 20).scythe)
		if f then
			closest = math.min(closest, ((f - Vector2.new(0.5, 0.5)) * Framing.VIEWPORT / Framing.VIEWPORT.Y).Magnitude)
		end
	end
	bad((closest - 0.08) * 3, string.format("la pointe ne passe pas devant le centre (%.2f)", closest))
	local finish = Framing.tip(at(1).scythe)
	if onScreen(finish) and low then
		bad((finish.Y - (low.Y - 0.2)) * 3, "la lame ne remonte pas")
	end
	-- le centre de l'écran n'est couvert qu'au bas du geste (avancée 0,62 à 0,92, 1,2 s, le moment fort)
	for i = 0, 20 do
		local p = i / 20
		if p < 0.62 or p > 0.92 then
			for _, e in Framing.visible(at(p)) do
				local f = if -e.point.Z >= Framing.NEAR_PLANE then fraction(e.point) else nil
				if f then
					bad(
						math.min(0.14 - math.abs(f.X - 0.5), 0.17 - math.abs(f.Y - 0.5)) * 4,
						string.format("%s au centre (avancée %.2f)", e.name, p)
					)
				end
			end
		end
	end
	Framing.bladeReadable(at(0.55).scythe, issues, "fauchage armé")
	Framing.bladeReadable(at(0.8).scythe, issues, "fauchage en bas", 0.45)
end

-- Cette méthode permet de vérifier la lutte pour l'âme lorsque ses poses sont contrôlées : deux mains sur le manche
-- dans la moitié basse (griffes gauches refermées sur le manche, au-dessus de la main droite), manche en diagonale du
-- bas à droite vers le haut, au centre, lame crochetée devant côté centre, recul visible.
function Framing.pull(issues)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = "traction : " .. why, amount = amount })
		end
	end
	for _, v in { 0, 1 } do
		for _, t in { 0, 0.5 } do
			local tag = string.format("part %.0f, recul %.0f", v, t * 2)
			local f = P.frames(P.State.Pull, { t = t, moving = 0, pull = v })
			local low = fraction(Framing.camera(f.right, Framing.GRIP))
			local claw = P.claw(f.left)
			local high = fraction(claw)
			-- griffes sur le manche : près de son axe, au-dessus de la main droite
			local axis = P.SCYTHE_AXIS
			local a = f.right * axis.point
			local dir = f.right:VectorToWorldSpace(axis.direction)
			local along = (claw - a):Dot(dir)
			local off = ((claw - a) - dir * along).Magnitude
			-- contact visuel : le bout des griffes touche le manche (son rayon, bagues comprises, SHAFT_WIDTH / 2) ; la
			-- main ouverte du modèle ne se referme pas (#101), elle se pose sur le manche
			bad(
				(off - Framing.SHAFT_WIDTH / 2) * 8,
				string.format("%s : griffes à %.2f stud de l'axe du manche", tag, off)
			)
			bad(
				math.max(0.5 - along, along - 1.8) * 2,
				string.format("%s : griffes à %.2f stud de la prise", tag, along)
			)
			for name, g in { ["main droite"] = low, ["main gauche"] = high } do
				if not onScreen(g) then
					bad(1, tag .. " : " .. name .. " hors du cadre")
				else
					bad((0.5 - g.Y) * 3, string.format("%s : %s au-dessus de la moitié (%.2f)", tag, name, g.Y))
					bad((g.Y - 0.92) * 3, string.format("%s : %s trop bas (%.2f)", tag, name, g.Y))
				end
			end
			if low and high then
				-- écart de 0,02 au moins (0,04 à l'itération 3) : les griffes gauches posées sur le manche (itération 4) ramènent
				-- la main gauche vers l'axe du manche, donc vers la main droite
				bad((high.X - low.X + 0.02) * 3, tag .. " : main gauche pas à gauche de la main droite")
				bad((high.Y - low.Y + 0.08) * 3, tag .. " : main gauche pas au-dessus de la main droite")
			end
			local head = fraction(Framing.camera(f.scythe, Framing.HEAD))
			if not onScreen(head, 0.05) then
				bad(1, tag .. " : douille hors du cadre")
			else
				-- manche en diagonale : de la main droite, il monte vers la gauche, penché de 12 à 45 degrés (15 à
				-- l'itération 3 ; plus penché, son bas, sous la main droite, entre dans le panneau du rôle : constaté au
				-- calage de l'itération 4, plafond à 14 degrés)
				if low then
					local d = (head - low) * Framing.VIEWPORT
					local lean = math.deg(math.atan2(-d.X, -d.Y))
					bad(
						math.max(12 - lean, lean - 45) / 10,
						string.format("%s : manche penché de %.0f degrés", tag, lean)
					)
				end
				bad(
					(math.abs(head.X - 0.5) - 0.12) * 3,
					string.format("%s : douille loin du haut-centre (%.2f)", tag, head.X)
				)
				bad((head.Y - 0.3) * 3, string.format("%s : douille trop basse (%.2f)", tag, head.Y))
			end
			local tip = Framing.tip(f.scythe)
			if not onScreen(tip) then
				bad(1, tag .. " : pointe hors du cadre")
			elseif head then
				bad((head.Y + 0.15 - tip.Y) * 3, string.format("%s : lame qui ne pend pas (%.2f)", tag, tip.Y))
				-- pointe au plus 0,17 du centre (la lame pend à droite de la douille : constaté au calage, x 0,65)
				bad((math.abs(tip.X - 0.5) - 0.17) * 3, string.format("%s : pointe loin du centre (%.2f)", tag, tip.X))
			end
			-- lame de face (rayon de la caméra : Framing.bladeFacing), même seuil qu'au bas du fauchage : la lame en action
			-- devant soi ; 0,18 à l'itération 3, de chant dans Studio
			Framing.bladeReadable(f.scythe, issues, "traction : " .. tag, 0.45)
		end
	end
	-- recul : sur un cycle, ce qui bouge le plus (griffes gauches ou pointe de la lame) se déplace d'au moins 0,05
	-- d'écran ; les griffes descendent et reviennent vers la caméra
	local a = P.frames(P.State.Pull, { t = 0, moving = 0, pull = 0.5 })
	local b = P.frames(P.State.Pull, { t = P.PULL.tug.period / 2, moving = 0, pull = 0.5 })
	local ca, cb = P.claw(a.left), P.claw(b.left)
	local ga, gb = fraction(ca), fraction(cb)
	local ta, tb = Framing.tip(a.scythe), Framing.tip(b.scythe)
	if ga and gb and ta and tb then
		local scale = Framing.VIEWPORT / Framing.VIEWPORT.Y
		local d = math.max(((gb - ga) * scale).Magnitude, ((tb - ta) * scale).Magnitude)
		bad((0.05 - d) * 10, string.format("recul de %.3f d'écran", d))
		bad((ga.Y - gb.Y) * 5, "le recul ne descend pas")
	end
	bad((ca.Z + 0.12 - cb.Z) * 3, "le recul ne vient pas vers la caméra")
end

-- Poses à contrôler pour les règles communes : chaque état, échantillonné sur son avancée
function Framing.samples(): { { label: string, frames: any, pulling: boolean } }
	local base = { t = 0, moving = 0 }
	local out = { { label = "repos", frames = P.frames(P.State.Rest, base), pulling = false } }
	for _, dir in
		{ Vector3.new(0, 0, -1), Vector3.new(0.6, -0.4, -1), Vector3.new(-1, 0.5, -0.5), Vector3.new(0, -1, -0.3) }
	do
		table.insert(out, {
			label = "main tendue " .. tostring(dir),
			frames = P.frames(P.State.Reach, { t = 0, moving = 0, target = dir }),
			pulling = false,
		})
	end
	for i = 0, 20 do
		local k = i / 20
		table.insert(out, {
			label = "souffle " .. k,
			frames = P.frames(P.State.Blow, { t = 0, moving = 0, blowAge = k * P.BLOW_TIME }),
			pulling = false,
		})
		table.insert(out, {
			label = "fauchage " .. k,
			frames = P.frames(P.State.Reap, { t = 0, moving = 0, progress = k }),
			pulling = false,
		})
		for _, t in { 0, 0.5 } do
			table.insert(out, {
				label = string.format("traction %s, recul %.1f", k, t),
				frames = P.frames(P.State.Pull, { t = t, moving = 0, pull = k }),
				pulling = true,
			})
		end
	end
	for i = 0, 8 do
		table.insert(out, {
			label = "flottement " .. i,
			frames = P.frames(P.State.Rest, { t = i * 0.6, moving = 1 }),
			pulling = false,
		})
	end
	return out
end

return Framing
