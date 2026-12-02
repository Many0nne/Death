-- Règles de cadrage du viewmodel de la Mort (#74, refaites en #111), partagées par la spec DeathViewmodelPose (qui
-- exige zéro écart) et par les mesures des poses. Chaque règle relève des écarts { why = texte, amount = ampleur > 0 }.
-- Cadrage en fraction de l'écran ((0 ; 0) en haut à gauche) sur une capture de 1611 x 759.
--
-- Les points sont les sommets du modèle (tests/lib/DeathHandPoints.luau, générés par tools/blender/hand_points.py),
-- posés comme le jeu pose le maillage : skinning linéaire sur les déplacements des os (Shared.DeathViewmodelPose.fk),
-- puis placés dans l'espace de la caméra (Shared.DeathViewmodelKeys.VIEW). Les manches sont au repos (os des manches
-- non tournés) : leur mouvement (Shared.SleeveMotion) est contrôlé à part.
local P = require("src/shared/DeathViewmodelPose")
local M = require("src/shared/ViewmodelMotion")
local Points = require("tests/lib/DeathHandPoints")

local Framing = {}

Framing.VIEWPORT = Vector2.new(1611, 759) -- pixels de la capture de référence
Framing.POINTS = Vector2.new(1611 / 1.25, 759 / 1.25) -- points d'interface (échelle 125 %)
Framing.INSET = 58 -- points : barre de Roblox en haut (Studio), l'interface commence dessous
-- Plan proche de la caméra de Roblox (studs) : ce qui est plus près n'est pas dessiné ; une pièce coupée par lui
-- se voit (bord net) : rien de visible plus près que NEAR_CUT
Framing.NEAR_PLANE = 0.1
Framing.NEAR_CUT = 0.3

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

-- os du corps par indice (DeathHandPoints.bones) ; points des mains séparés par côté
local BONES = Points.bones
local function side(point): string
	return string.sub(BONES[point[4]], 1, 1)
end
Framing.LEFT_HAND, Framing.RIGHT_HAND, Framing.LEFT_SLEEVE, Framing.RIGHT_SLEEVE = {}, {}, {}, {}
-- os de l'avant-bras gauche (radius, cubitus) : dans la manche, sauf quand le bras se lève (éblouie, Framing.cover)
Framing.LEFT_FOREARM = {}
-- mains : os de la main et des doigts ; l'avant-bras (radius, cubitus) reste dans la manche
for _, p in Points.hands do
	local bone = BONES[p[4]]
	if not string.find(bone, "Forearm") and not string.find(bone, "Radius") then
		table.insert(if side(p) == "L" then Framing.LEFT_HAND else Framing.RIGHT_HAND, p)
	elseif side(p) == "L" then
		table.insert(Framing.LEFT_FOREARM, p)
	end
end
for _, p in Points.sleeves do
	table.insert(if side(p) == "L" then Framing.LEFT_SLEEVE else Framing.RIGHT_SLEEVE, p)
end

-- Cette méthode permet de poser des points skinnés (skinning linéaire) puis de les placer dans l'espace caméra.
local function skin(deltas, points): { Vector3 }
	local out = table.create(#points)
	for k, p in points do
		local v = Vector3.new(p[1], p[2], p[3])
		local acc = Vector3.zero
		local total = 0
		local i = 4
		while p[i] do
			acc += (deltas[BONES[p[i]]] * v) * p[i + 1]
			total += p[i + 1]
			i += 2
		end
		out[k] = P.VIEW * (if total > 0 then acc / total else v)
	end
	return out
end

-- Cette méthode permet de placer des points rigides de la faux dans l'espace caméra.
local function rigid(frame: CFrame, points): { Vector3 }
	local out = table.create(#points)
	for k, p in points do
		out[k] = P.VIEW * (frame * Vector3.new(p[1], p[2], p[3]))
	end
	return out
end

export type View = {
	deltas: { [string]: CFrame },
	scythe: CFrame,
	sets: { [string]: { Vector3 } },
	marks: { [string]: Vector3 },
	normal: Vector3,
}

-- Cette méthode permet de poser le viewmodel dans un état (Shared.DeathViewmodelPose.pose) et d'en relever les points
-- en espace caméra : mains, manches, manche et lame de la faux, repères de la faux.
function Framing.view(state: string, info): View
	local deltas = P.fk(P.pose(state, info))
	local scythe = P.scythe(deltas)
	local marks = {}
	for name, v in Points.scythe do
		if name ~= "bladeNormal" then
			marks[name] = P.VIEW * (scythe * v)
		end
	end
	return {
		deltas = deltas,
		scythe = scythe,
		sets = {
			["main gauche"] = skin(deltas, Framing.LEFT_HAND),
			["main droite"] = skin(deltas, Framing.RIGHT_HAND),
			["manche gauche"] = skin(deltas, Framing.LEFT_SLEEVE),
			["manche droite"] = skin(deltas, Framing.RIGHT_SLEEVE),
			["manche de la faux"] = rigid(scythe, Points.shaft),
			["lame"] = rigid(scythe, Points.blade),
		},
		marks = marks,
		normal = (P.VIEW * scythe):VectorToWorldSpace(Points.scythe.bladeNormal),
	}
end

-- Cette méthode permet de donner un point du rig posé (tête ou queue d'un os) dans l'espace caméra.
function Framing.joint(view: View, bone: string, tail: boolean?): Vector3
	local b = P.BONE[bone]
	return P.VIEW * (view.deltas[bone] * (if tail then b.tail else b.head))
end

-- Cette méthode permet de relever la part visible d'un ensemble de points et leur centre à l'écran (points visibles).
function Framing.seen(points: { Vector3 }): (number, Vector2?)
	local n, acc = 0, Vector2.zero
	for _, c in points do
		local f = if -c.Z >= Framing.NEAR_PLANE then fraction(c) else nil
		if onScreen(f) then
			n += 1
			acc += f :: Vector2
		end
	end
	return n / math.max(#points, 1), if n > 0 then acc / n else nil
end

-- Pas d'échantillonnage des sommets (stud, tests/lib/DeathHandPoints.luau) : un sommet cache un disque de OCCLUDE fois
-- son pas autour de lui
Framing.SPACING = { mains = 0.04, manches = 0.08, faux = 0.16 }
-- Source des points de chaque ensemble de Framing.view (pas d'échantillonnage ci-dessus)
Framing.SET_SOURCE = {
	["main gauche"] = "mains",
	["main droite"] = "mains",
	["manche gauche"] = "manches",
	["manche droite"] = "manches",
	["manche de la faux"] = "faux",
	["lame"] = "faux",
}
Framing.OCCLUDE = 0.7

-- Cette méthode permet de relever la part visible d'un ensemble de points (view.sets[name]) et son centre à l'écran,
-- ce qui est devant compris (#150, itération 2 : en jeu, le manche cachait la pointe de la lame à l'armé).
function Framing.unoccluded(view: View, name: string): (number, Vector2?)
	-- un point est caché par tout sommet d'un autre ensemble plus proche de la caméra qui se projette à moins de
	-- OCCLUDE fois son pas d'échantillonnage (ramené à l'écran)
	local occluders = {}
	for other, points in view.sets do
		if other ~= name then
			local step = Framing.SPACING[Framing.SET_SOURCE[other] or "faux"]
			for _, c in points do
				local depth = -c.Z
				local f = if depth >= Framing.NEAR_PLANE then fraction(c) else nil
				if f and onScreen(f, 0.1) then
					-- rayon à l'écran, en fraction de la hauteur (le champ vertical couvre 2 tan(FOV / 2) par stud)
					local r = Framing.OCCLUDE * step / (depth * 2 * math.tan(math.rad(P.FOV / 2)))
					table.insert(occluders, { f = Vector2.new(f.X * P.ASPECT, f.Y), depth = depth, r = r })
				end
			end
		end
	end
	local points = view.sets[name]
	local n, acc = 0, Vector2.zero
	for _, c in points do
		local depth = -c.Z
		local f = if depth >= Framing.NEAR_PLANE then fraction(c) else nil
		if f and onScreen(f) then
			local at = Vector2.new(f.X * P.ASPECT, f.Y)
			local hidden = false
			for _, o in occluders do
				if o.depth < depth and (o.f - at).Magnitude < o.r then
					hidden = true
					break
				end
			end
			if not hidden then
				n += 1
				acc += f
			end
		end
	end
	return n / math.max(#points, 1), if n > 0 then acc / n else nil
end

-- Cette méthode permet de donner l'angle de flexion d'un coude (degrés, 0 : bras tendu) lorsqu'une pose est contrôlée.
function Framing.elbow(view: View, s: string): number
	local sh = Framing.joint(view, s .. "_UpperArm")
	local el = Framing.joint(view, s .. "_Forearm")
	local wr = Framing.joint(view, s .. "_Hand")
	return 180 - math.deg(math.acos(math.clamp((sh - el).Unit:Dot((wr - el).Unit), -1, 1)))
end

-- Cette méthode permet de donner combien la lame se présente de face lorsqu'elle est contrôlée : cosinus entre la
-- normale de son plan et le rayon de la caméra vers son centre (1 : de face, 0 : de chant).
function Framing.bladeFacing(view: View): number
	return math.abs(view.normal:Dot(view.marks.bladeCenter.Unit))
end

-- Cette méthode permet de mesurer la distance (stud) de la main gauche à l'axe du manche lorsqu'elle le tient : centre
-- de sa prise (tête de la phalange de base du majeur et de l'index) jusqu'à l'axe posé de la faux.
function Framing.leftSlip(view: View): number
	local a, b = view.marks.grip, view.marks.head
	local axis = (b - a).Unit
	local g = (Framing.joint(view, "L_Middle1") + Framing.joint(view, "L_Index1")) / 2
	local d = g - a
	return (d - axis * d:Dot(axis)).Magnitude
end

-- Plafond de flexion du coude dans tous les gestes (degrés) : au-delà, la manche se tasse au pli intérieur (#127)
Framing.ELBOW_MAX = 120
-- Distance minimale des mains à la caméra (stud) ; éblouie (#150, itération 2) : l'avant-bras levé devant les yeux, la
-- main plus près pour faire écran (elle couvre le quart de la moitié haute de l'écran)
Framing.HAND_NEAR = 0.9
Framing.DAZZLE_HAND_NEAR = 0.6

-- Cette méthode permet de vérifier les règles communes à toutes les poses : HUD libre, rien coupé par le plan proche,
-- bras jamais croisés, coudes sous ELBOW_MAX, mains pas collées à la caméra (`handNear` : main gauche, défaut HAND_NEAR).
function Framing.common(view: View, issues, tag: string, handNear: number?)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = tag .. " : " .. why, amount = amount })
		end
	end
	for name, points in view.sets do
		local sleeve = string.find(name, "^manche [gd]") ~= nil
		local worstHud, worstTop, worstNear = 0, 0, 0
		for _, c in points do
			local depth = -c.Z
			local f = if depth >= Framing.NEAR_PLANE then fraction(c) else nil
			if f and onScreen(f) then
				if depth < Framing.NEAR_CUT then
					worstNear = math.max(worstNear, Framing.NEAR_CUT - depth)
				end
				if not sleeve then
					worstHud = math.max(worstHud, math.min(f.X - P.HUD_CLEAR.x - 0.02, f.Y - P.HUD_CLEAR.y))
				end
				worstTop = math.max(worstTop, math.min(P.TOP_CLEAR.x - f.X, P.TOP_CLEAR.y - f.Y))
			end
		end
		bad(worstHud * 4, name .. " sur le panneau du rôle")
		bad(worstTop * 4, name .. " sur la liste des mortels")
		bad(worstNear * 4, name .. " coupée par le plan proche")
	end
	local le, re = Framing.joint(view, "L_Forearm"), Framing.joint(view, "R_Forearm")
	bad(le.X - re.X + 0.3, string.format("bras croisés (coudes en x %.2f et %.2f)", le.X, re.X))
	for _, s in { "L", "R" } do
		local e = Framing.elbow(view, s)
		bad((e - Framing.ELBOW_MAX) / 10, string.format("coude %s plié de %.0f degrés", s, e))
	end
	for _, name in { "main gauche", "main droite" } do
		local near = math.huge
		for _, c in view.sets[name] do
			near = math.min(near, c.Magnitude)
		end
		-- la distance assouplie (éblouie) ne vaut que pour la main gauche levée
		local limit = if name == "main gauche" then handNear or Framing.HAND_NEAR else Framing.HAND_NEAR
		bad((limit - near) * 2, string.format("%s à %.2f stud de la caméra", name, near))
	end
end

-- Cette méthode permet de vérifier le cadrage du repos : centre libre, lame cachée, main gauche à demi visible en bas
-- à gauche, main droite et manche de la faux dans le tiers droit.
function Framing.rest(view: View, issues, tag: string)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = tag .. " : " .. why, amount = amount })
		end
	end
	for name, points in view.sets do
		for _, c in points do
			local f = if -c.Z >= Framing.NEAR_PLANE then fraction(c) else nil
			if f then
				bad(math.min(0.14 - math.abs(f.X - 0.5), 0.17 - math.abs(f.Y - 0.5)) * 4, name .. " au centre")
			end
		end
	end
	local blade = Framing.seen(view.sets["lame"])
	bad(blade * 10, string.format("lame visible (%.0f %%)", blade * 100))
	local share, centre = Framing.seen(view.sets["main gauche"])
	if centre == nil then
		bad(1, "main gauche hors du cadre")
	else
		bad(math.max(0.05 - centre.X, centre.X - 0.4, 0.62 - centre.Y) * 3, "main gauche hors du bas gauche")
		bad((0.3 - share) * 2, string.format("main gauche trop peu visible (%.0f %%)", share * 100))
	end
	local _, right = Framing.seen(view.sets["main droite"])
	if right == nil then
		bad(1, "main droite hors du cadre")
	else
		bad((0.6 - right.X) * 3, string.format("main droite à x %.2f", right.X))
	end
	local shaft = Framing.seen(view.sets["manche de la faux"])
	bad((0.1 - shaft) * 4, string.format("manche de la faux peu visible (%.0f %%)", shaft * 100))
	for _, c in view.sets["manche de la faux"] do
		local f = if -c.Z >= Framing.NEAR_PLANE then fraction(c) else nil
		if onScreen(f) then
			bad((0.55 - (f :: Vector2).X) * 3, "manche de la faux à gauche de x 0,55")
		end
	end
end

-- Cette méthode permet de donner la pointe de la lame à l'écran ; nil derrière la caméra.
function Framing.tip(view: View): Vector2?
	return fraction(view.marks.tip)
end

-- Cette méthode permet de mesurer où se trouve la main gauche sur le manche, par rapport à la droite, lorsque les deux
-- tiennent la faux : abscisse le long de l'axe (vers la douille) du centre de la prise gauche moins celle de la prise
-- droite (négative : la gauche est sous la droite).
function Framing.leftBelow(view: View): number
	local a, b = view.marks.grip, view.marks.head
	local axis = (b - a).Unit
	local g = (Framing.joint(view, "L_Middle1") + Framing.joint(view, "L_Index1")) / 2
	return (g - a):Dot(axis)
end

-- Cette méthode permet de donner la vue de la frappe à `age` secondes de la fin de l'invite.
function Framing.strike(age: number): View
	return Framing.view(P.State.Strike, { t = 0, moving = 0, strikeAge = age })
end

-- Cette méthode permet de vérifier le fauchage (retours de l'utilisateur) : main gauche sous la droite et sur le
-- manche ; armée pendant l'invite, la faux est levée en haut à droite ; à la fin de l'invite, la frappe l'abat en
-- diagonale vers le bas à gauche, la lame balayant le centre de l'écran.
function Framing.reap(issues)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = "fauchage : " .. why, amount = amount })
		end
	end
	local function at(p: number): View
		return Framing.view(P.State.Reap, { t = 0, moving = 0, progress = p })
	end
	local armed = at(1)
	local _, right = Framing.seen(armed.sets["main droite"])
	if right == nil then
		bad(1, "main droite hors du cadre à l'armé")
	else
		bad((0.55 - right.X) * 3, string.format("armé : mains pas à droite (%.2f)", right.X))
	end
	local head = fraction(armed.marks.head)
	if head and onScreen(head) then
		bad((head.Y - 0.3) * 3, string.format("armé : douille pas en haut (%.2f)", head.Y))
	end
	-- pendant le coup, la lame balaie le centre de l'écran (un de ses points y passe)
	local s = P.STRIKE
	local closest = math.huge
	for i = 0, 20 do
		local view = Framing.strike((s.descent + s.follow) * i / 20)
		for _, c in view.sets["lame"] do
			local f = if -c.Z >= Framing.NEAR_PLANE then fraction(c) else nil
			if f then
				closest =
					math.min(closest, ((f - Vector2.new(0.5, 0.5)) * Framing.VIEWPORT / Framing.VIEWPORT.Y).Magnitude)
			end
		end
	end
	bad((closest - 0.1) * 3, string.format("la lame ne passe pas devant le centre (%.2f)", closest))
	-- en bas à gauche à la fin du coup : la douille plus bas et plus à gauche qu'à l'armé
	local low = Framing.strike(s.descent + s.follow)
	local h0, h1 = armed.marks.head, low.marks.head
	bad((h1.Y - h0.Y + 0.5) * 2, "fin du coup : la douille ne descend pas")
	bad((h1.X - h0.X + 0.5) * 2, "fin du coup : la douille ne va pas à gauche")
	local views = {}
	for i = 6, 40 do
		table.insert(views, { string.format("avancée %.2f", i / 40), at(i / 40) })
	end
	for i = 0, 20 do
		local age = (s.descent + s.follow + s.hold) * i / 20
		table.insert(views, { string.format("frappe %.2f s", age), Framing.strike(age) })
	end
	for _, item in views do
		local slip = Framing.leftSlip(item[2])
		bad((slip - 0.25) * 5, string.format("main gauche à %.2f stud du manche (%s)", slip, item[1]))
		bad(Framing.leftBelow(item[2]) * 5, string.format("main gauche au-dessus de la droite (%s)", item[1]))
	end
end

-- Cette méthode permet de vérifier la lutte pour l'âme (retour de l'utilisateur) : la main gauche seule, paume vers
-- l'avant, dans le bas du champ, tire l'âme : elle revient vers soi à mesure que l'âme sort, et bouge par à-coups ; la
-- faux reste au repos (lame cachée).
function Framing.pull(issues)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = "traction : " .. why, amount = amount })
		end
	end
	for _, v in { 0, 0.5, 1 } do
		for _, t in { 0, 0.25, 0.5 } do
			local tag = string.format("part %.1f, recul %.2f", v, t)
			local view = Framing.view(P.State.Pull, { t = t, moving = 0, pull = v })
			local _, left = Framing.seen(view.sets["main gauche"])
			if left == nil then
				bad(1, tag .. " : main gauche hors du cadre")
			else
				bad(math.max(0.2 - left.X, left.X - 0.62) * 3, string.format("%s : main gauche à x %.2f", tag, left.X))
				bad(math.max(0.3 - left.Y, left.Y - 0.85) * 3, string.format("%s : main gauche à y %.2f", tag, left.Y))
			end
			-- paume vers l'avant : le dos de la main regarde la caméra
			local hand = view.deltas.L_Hand
			local back = (P.VIEW * hand):VectorToWorldSpace(P.KEYS_BACK)
			bad((0.3 - back.Z) * 2, string.format("%s : paume pas vers l'avant (%.2f)", tag, back.Z))
			local blade = Framing.seen(view.sets["lame"])
			bad(blade * 10, string.format("%s : lame visible (%.0f %%)", tag, blade * 100))
		end
	end
	local a = Framing.view(P.State.Pull, { t = 0, moving = 0, pull = 0 })
	local b = Framing.view(P.State.Pull, { t = 0, moving = 0, pull = 1 })
	local ca, cb = Framing.joint(a, "L_Hand"), Framing.joint(b, "L_Hand")
	bad(
		(0.25 - (ca - cb).Magnitude) * 4,
		string.format("la main ne revient pas vers soi (%.2f stud)", (ca - cb).Magnitude)
	)
	bad((cb.Z - ca.Z - 0.0) < 0.15 and 0.5 or 0, "la main ne se rapproche pas de la caméra")
	local c = Framing.view(P.State.Pull, { t = P.PULL.period / 2, moving = 0, pull = 0.5 })
	local m = Framing.view(P.State.Pull, { t = 0, moving = 0, pull = 0.5 })
	local d = (Framing.joint(c, "L_Hand") - Framing.joint(m, "L_Hand")).Magnitude
	bad((0.08 - d) * 10, string.format("à-coup de %.3f stud", d))
end

-- Cette méthode permet de donner la vue du coup de faux `age` secondes après son début, issue `hit`.
function Framing.swing(age: number, hit: boolean?): View
	return Framing.view(P.State.Swing, { t = 0, moving = 0, swingAge = age, swingHit = hit })
end

-- Cette méthode permet de mesurer la distance (stud) de la prise de la main gauche (tête de la phalange de base du
-- majeur et de l'index) au point de la lame le plus proche lorsqu'elle essuie la lame.
function Framing.leftOnBlade(view: View): number
	local g = (Framing.joint(view, "L_Middle1") + Framing.joint(view, "L_Index1")) / 2
	local best = math.huge
	for _, c in view.sets["lame"] do
		best = math.min(best, (c - g).Magnitude)
	end
	return best
end

-- Cette méthode permet de vérifier le coup de faux (#150) : armé chargé derrière l'épaule droite (lame et douille hors
-- du cadre, en haut à droite, mains en haut à droite) ; frappe en diagonale de haut-droite vers bas-gauche, la lame
-- devant le centre de l'écran ; la main gauche sur le manche, sous la droite, de l'armé au bout du dépassement ;
-- touché : lame figée au hitstop, puis la main gauche sur la lame pendant l'essuie, lame bien visible ; raté : la lame
-- dépasse plus à gauche que celle du touché au même instant.
function Framing.swingRules(issues)
	local G = require("src/shared/ScytheGesture")
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = "coup de faux : " .. why, amount = amount })
		end
	end
	local W, T = G.WINDUP, G.TIMING
	-- armé (itération 2) : la lame reste derrière l'épaule, seule sa pointe entre dans le coin haut droit (au moins 10 %
	-- de la largeur de l'écran, sous le bord haut), la douille hors du cadre
	for _, age in { T.armed, W - 0.02 } do
		local armed = Framing.swing(age)
		local blade = Framing.seen(armed.sets["lame"])
		bad((blade - 0.35) * 10, string.format("armé %.2f s : lame trop visible (%.0f %%)", age, blade * 100))
		-- et pas cachée par le manche, les mains ou les manches (en jeu, le manche cachait la pointe)
		local shown = Framing.unoccluded(armed, "lame")
		bad((0.08 - shown) * 10, string.format("armé %.2f s : lame cachée (%.0f %% à vue)", age, shown * 100))
		local tip = Framing.tip(armed)
		if tip == nil or not onScreen(tip) then
			bad(1, string.format("armé %.2f s : pointe hors du cadre", age))
		else
			bad(
				math.max(0.7 - tip.X, tip.X - 0.9, 0.05 - tip.Y, tip.Y - 0.3) * 3,
				string.format("armé %.2f s : pointe en (%.2f ; %.2f), pas dans le coin haut droit", age, tip.X, tip.Y)
			)
		end
		local head = armed.marks.head
		local f = if -head.Z >= Framing.NEAR_PLANE then fraction(head) else nil
		bad(if f and onScreen(f) then 1 else 0, string.format("armé %.2f s : douille dans le cadre", age))
		bad(math.max(0.5 - head.X, 0.3 - head.Y), string.format("armé %.2f s : douille pas en haut à droite", age))
		local _, right = Framing.seen(armed.sets["main droite"])
		if right == nil then
			bad(1, "armé : main droite hors du cadre")
		else
			bad(
				math.max(0.62 - right.X, right.Y - 0.45) * 3,
				string.format("armé : main droite en (%.2f ; %.2f)", right.X, right.Y)
			)
		end
	end
	-- frappe (itération 2) : la lame à l'écran et à vue sur au moins 6 des 8 images à 60 i/s, de la fin de l'armé au bout de la
	-- frappe ; à mi-frappe (fin de l'armé + 0,05 s), la pointe dans le quart haut droit, sous le bord haut
	local shown = 0
	for i = 0, 7 do
		local share = Framing.unoccluded(Framing.swing(W + i / 60, false), "lame")
		if share >= 0.05 then
			shown += 1
		end
	end
	bad((6 - shown) / 2, string.format("frappe : lame à l'écran sur %d images sur 8", shown))
	local mid = Framing.tip(Framing.swing(W + 0.05, false))
	if mid == nil then
		bad(1, "mi-frappe : pointe derrière la caméra")
	else
		bad(
			math.max(0.5 - mid.X, mid.X - 1, 0.02 - mid.Y, mid.Y - 0.5) * 3,
			string.format("mi-frappe : pointe en (%.2f ; %.2f), pas dans le quart haut droit", mid.X, mid.Y)
		)
	end
	-- frappe : la lame passe devant le centre ; la douille va du haut à droite (derrière) au bas à gauche
	local closest = math.huge
	for i = 0, 20 do
		local view = Framing.swing(W + T.sweep * i / 20, false)
		for _, c in view.sets["lame"] do
			local f = if -c.Z >= Framing.NEAR_PLANE then fraction(c) else nil
			if f then
				closest =
					math.min(closest, ((f - Vector2.new(0.5, 0.5)) * Framing.VIEWPORT / Framing.VIEWPORT.Y).Magnitude)
			end
		end
	end
	bad((closest - 0.08) * 3, string.format("la lame ne passe pas devant le centre (%.2f)", closest))
	local h0, h1 = Framing.swing(W - 0.01).marks.head, Framing.swing(W + T.sweep, false).marks.head
	bad(h1.X - h0.X + 1, string.format("frappe : la douille ne va pas à gauche (%.2f -> %.2f)", h0.X, h1.X))
	bad(h1.Y - h0.Y + 1, string.format("frappe : la douille ne descend pas (%.2f -> %.2f)", h0.Y, h1.Y))
	-- deux mains sur le manche, la gauche sous la droite
	local held = {}
	for i = 0, 12 do
		table.insert(
			held,
			{ string.format("armé %.2f s", T.grip + (W - T.grip) * i / 12), T.grip + (W - T.grip) * i / 12 }
		)
	end
	for i = 0, 12 do
		local age = W + (T.sweep + T.over + T.overHold) * i / 12
		table.insert(held, { string.format("frappe ratée %.2f s", age), age, false })
		table.insert(
			held,
			{ string.format("frappe touchée %.2f s", age), math.min(age, W + G.CONTACT + T.hitstop + T.finish), true }
		)
	end
	for _, item in held do
		local view = Framing.swing(item[2], item[3])
		local slip = Framing.leftSlip(view)
		bad((slip - 0.25) * 5, string.format("main gauche à %.2f stud du manche (%s)", slip, item[1]))
		bad(Framing.leftBelow(view) * 5, string.format("main gauche au-dessus de la droite (%s)", item[1]))
	end
	-- touché : lame figée au hitstop
	local stopAt = W + G.CONTACT
	local a, b = Framing.swing(stopAt + 0.005, true), Framing.swing(stopAt + T.hitstop - 0.005, true)
	local moved = (a.marks.tip - b.marks.tip).Magnitude
	bad((moved - 0.02) * 10, string.format("hitstop : la pointe bouge de %.2f stud", moved))
	-- touché et raté ne se ressemblent pas : le raté dépasse plus à gauche
	local age = W + T.sweep + T.over
	local hitHead, missHead = Framing.swing(age, true).marks.head, Framing.swing(age, false).marks.head
	bad(
		missHead.X - hitHead.X + 0.5,
		string.format("raté pas plus à gauche que le touché (%.2f / %.2f)", missHead.X, hitHead.X)
	)
	-- essuie : la main gauche sur la lame, lame bien visible
	local span = G.HIT_TIME - (W + G.CONTACT + T.hitstop + T.finish)
	local t0 = G.HIT_TIME - span
	for i = 0, 8 do
		local at = t0 + T.lower + (span - T.release - T.lower) * i / 8
		local view = Framing.swing(at, true)
		local gap = Framing.leftOnBlade(view)
		bad((gap - 0.35) * 5, string.format("essuie %.2f s : main gauche à %.2f stud de la lame", at, gap))
		local blade = Framing.seen(view.sets["lame"])
		bad((0.25 - blade) * 4, string.format("essuie %.2f s : lame peu visible (%.0f %%)", at, blade * 100))
	end
end

-- Cette méthode permet de donner l'enveloppe convexe d'un ensemble de points à l'écran (fractions, abscisse mise à
-- l'échelle de la hauteur), dans le sens trigonométrique.
local function hull(points: { Vector3 }): { Vector2 }
	local pts = {}
	for _, c in points do
		local f = if -c.Z >= Framing.NEAR_PLANE then fraction(c) else nil
		if f then
			table.insert(pts, Vector2.new(f.X * P.ASPECT, f.Y))
		end
	end
	table.sort(pts, function(a, b)
		return a.X < b.X or (a.X == b.X and a.Y < b.Y)
	end)
	local function cross(o: Vector2, a: Vector2, b: Vector2): number
		return (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X)
	end
	local out = {}
	for pass = 1, 2 do
		local chain = {}
		for k = (if pass == 1 then 1 else #pts), (if pass == 1 then #pts else 1), (if pass == 1 then 1 else -1) do
			local p = pts[k]
			while #chain >= 2 and cross(chain[#chain - 1], chain[#chain], p) <= 0 do
				table.remove(chain)
			end
			table.insert(chain, p)
		end
		table.remove(chain)
		for _, p in chain do
			table.insert(out, p)
		end
	end
	return out
end

-- Cette méthode permet de savoir si un point de l'écran (même échelle que hull) est dans une enveloppe convexe.
local function inHull(poly: { Vector2 }, p: Vector2): boolean
	if #poly < 3 then
		return false
	end
	for k = 1, #poly do
		local a, b = poly[k], poly[k % #poly + 1]
		if (b.X - a.X) * (p.Y - a.Y) - (b.Y - a.Y) * (p.X - a.X) < 0 then
			return false
		end
	end
	return true
end

-- Grille de mesure de la couverture de la moitié haute de l'écran (colonnes, lignes)
Framing.COVER_GRID = Vector2.new(64, 16)

-- Cette méthode permet de mesurer la part de la moitié haute de l'écran cachée par l'avant-bras gauche, et si le centre
-- l'est, lorsque l'éblouie est contrôlée (#150, itération 2).
function Framing.cover(view: View): (number, boolean)
	-- main et poignet : enveloppe convexe des os sortis de la manche (une main de squelette fait écran par sa forme) ;
	-- manche : ses sommets, à une case près
	local bones = table.clone(view.sets["main gauche"])
	for _, c in skin(view.deltas, Framing.LEFT_FOREARM) do
		table.insert(bones, c)
	end
	local poly = hull(bones)
	local sleeve = {}
	local g = Framing.COVER_GRID
	for _, c in view.sets["manche gauche"] do
		local f = if -c.Z >= Framing.NEAR_PLANE then fraction(c) else nil
		if f then
			sleeve[math.floor(f.X * g.X) .. ":" .. math.floor(f.Y * 2 * g.Y)] = true
		end
	end
	-- Cette méthode permet de savoir si une case de la grille (moitié haute étendue au centre) est couverte.
	local function covered(i: number, j: number): boolean
		if inHull(poly, Vector2.new((i + 0.5) / g.X * P.ASPECT, (j + 0.5) / (2 * g.Y))) then
			return true
		end
		for dx = -1, 1 do
			for dy = -1, 1 do
				if sleeve[i + dx .. ":" .. j + dy] then
					return true
				end
			end
		end
		return false
	end
	local n = 0
	for i = 0, g.X - 1 do
		for j = 0, g.Y - 1 do
			if covered(i, j) then
				n += 1
			end
		end
	end
	-- centre : l'une des quatre cases qui touchent le centre de l'écran
	local cx = g.X / 2
	return n / (g.X * g.Y), covered(cx - 1, g.Y - 1) or covered(cx, g.Y - 1) or covered(cx - 1, g.Y) or covered(cx, g.Y)
end

-- Cette méthode permet de vérifier l'éblouie (#150, itération 2) : avant-bras gauche en travers, du bas gauche vers le
-- centre, dos de la main vers la caméra, 22 à 40 % de la moitié haute cachée, centre compris ; lame cachée.
function Framing.dazzleRules(issues)
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = "éblouie : " .. why, amount = amount })
		end
	end
	local view = Framing.view(P.State.Dazzle, { t = 0, moving = 0, dazzleAge = P.DAZZLE_TIME / 2 })
	local _, left = Framing.seen(view.sets["main gauche"])
	if left == nil then
		bad(1, "main gauche hors du cadre")
	else
		bad(
			math.max(0.4 - left.X, left.X - 0.7, 0.15 - left.Y, left.Y - 0.45) * 3,
			string.format("main gauche en (%.2f ; %.2f)", left.X, left.Y)
		)
	end
	local share, centre = Framing.cover(view)
	bad(
		math.max(0.22 - share, share - 0.4) * 5,
		string.format("l'avant-bras cache %.0f %% de la moitié haute", share * 100)
	)
	bad(if centre then 0 else 1, "le centre de l'écran n'est pas caché")
	-- dos de la main vers la caméra (la paume face à la lumière)
	local back = (P.VIEW * view.deltas.L_Hand):VectorToWorldSpace(P.KEYS_BACK)
	bad((0.3 - back.Z) * 2, string.format("dos de la main pas vers la caméra (%.2f)", back.Z))
	-- l'avant-bras monte du bas gauche : le coude plus bas et plus à gauche que le poignet
	local elbow, wrist = Framing.joint(view, "L_Forearm"), Framing.joint(view, "L_Hand")
	bad((elbow.Y - wrist.Y + 0.05) * 3, "l'avant-bras ne monte pas vers le centre")
	bad((elbow.X - wrist.X + 0.2) * 3, "l'avant-bras ne vient pas de la gauche")
	local blade = Framing.seen(view.sets["lame"])
	bad(blade * 10, string.format("lame visible (%.0f %%)", blade * 100))
end

-- Poses à contrôler pour les règles communes : chaque état, échantillonné sur son avancée
function Framing.samples(): { { label: string, state: string, info: any, handNear: number? } }
	local out = {}
	for i = 0, 4 do
		table.insert(out, { label = "repos " .. i, state = P.State.Rest, info = { t = i * 1.15, moving = 0 } })
	end
	for _, t in { 0, 1.3 } do
		for _, moving in { 0, 1 } do
			table.insert(out, {
				label = string.format("main tendue %.1f s, marche %d", t, moving),
				state = P.State.Reach,
				info = { t = t, moving = moving },
			})
		end
	end
	for i = 0, 10 do
		local k = i / 10
		table.insert(out, {
			label = "souffle " .. k,
			state = P.State.Blow,
			info = { t = 0, moving = 0, blowAge = k * P.BLOW_TIME },
		})
		table.insert(
			out,
			{ label = "fauchage " .. k, state = P.State.Reap, info = { t = 0, moving = 0, progress = k } }
		)
		table.insert(out, {
			label = "frappe " .. k,
			state = P.State.Strike,
			info = { t = 0, moving = 0, strikeAge = k * P.STRIKE_TIME },
		})
		for _, t in { 0, 0.5 } do
			table.insert(out, {
				label = string.format("traction %s, recul %.1f", k, t),
				state = P.State.Pull,
				info = { t = t, moving = 0, pull = k },
			})
		end
	end
	for i = 0, 6 do
		table.insert(out, { label = "flottement " .. i, state = P.State.Rest, info = { t = i * 0.7, moving = 1 } })
	end
	-- coup de faux (#150) : armé, frappe, puis essuie (touché) ou dépassement et récupération (raté), d'un bout à
	-- l'autre du geste ; issue inconnue (lame tenue au bout de la frappe) ; éblouie
	local G = require("src/shared/ScytheGesture")
	for _, case in { { "touché", true }, { "raté", false }, { "issue inconnue", nil } } do
		local length = G.duration(case[2])
		for i = 0, 40 do
			local age = i * length / 40
			table.insert(out, {
				label = string.format("coup de faux %s %.2f s", case[1], age),
				state = P.State.Swing,
				info = { t = i * 0.11, moving = 0, swingAge = age, swingHit = case[2] },
			})
		end
	end
	for i = 0, 12 do
		local age = i * P.DAZZLE_TIME / 12
		table.insert(out, {
			label = string.format("éblouie %.2f s", age),
			state = P.State.Dazzle,
			info = { t = i * 0.13, moving = 0, dazzleAge = age },
			handNear = Framing.DAZZLE_HAND_NEAR,
		})
	end
	-- révélation et voile (#142), d'un bout à l'autre du geste
	for i = 0, 12 do
		table.insert(out, {
			label = string.format("révélation %.2f s", i * P.REVEAL_TIME / 12),
			state = P.State.Reveal,
			info = { t = 0, moving = 0, veilAge = i * P.REVEAL_TIME / 12 },
		})
		table.insert(out, {
			label = string.format("faux dressée %.2f s", i * P.RAISE_TIME / 12),
			state = P.State.Raise,
			info = { t = i * 0.13, moving = 0, veilAge = i * P.RAISE_TIME / 12 },
		})
		table.insert(out, {
			label = string.format("voile %.2f s", i * P.VEIL_TIME / 12),
			state = P.State.Veil,
			info = { t = 0, moving = 0, veilAge = i * P.VEIL_TIME / 12 },
		})
	end
	return out
end

return Framing
