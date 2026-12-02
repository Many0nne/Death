-- Règles du coup de faux et de l'éblouie vus d'un mortel (#150, itération 2), sur le corps de la Mort : poses du corps
-- (Shared.DeathLook.gesturePose, BODY_KEYS) posées comme le jeu les pose (Client.CloakAnimator : rotations des os, main
-- gauche recollée au manche, buste tourné), faux et mains relevées dans le repère de la racine (HumanoidRootPart). Chaque
-- règle relève des écarts { why = texte, amount = ampleur > 0 } ; la spec DeathBodyGesture exige zéro écart.
local P = require("src/shared/DeathViewmodelPose")
local G = require("src/shared/ScytheGesture")
local Look = require("src/shared/DeathLook")
local Points = require("tests/lib/DeathHandPoints")

local Body = {}

-- Repères du corps (studs, repère de la racine) : sol (les yeux du spectre à 6,3 studs du sol, docs/design.md « Vue »,
-- sont à 2,68 au-dessus de la racine, DeathViewmodelKeys.VIEW), haut du capuchon (pièce Shroud, centre 2,52 et demi-
-- hauteur 1,02, tools/models/death.measured.json), épaules (tête des os des bras), demi-largeur de la silhouette (robe et
-- capuchon, 1,83 et 1,97 de large)
Body.GROUND = -P.VIEW.Position.Y - 6.3
Body.HOOD_TOP = 3.54
Body.SHOULDER = P.BONE.R_UpperArm.head.Y
Body.SILHOUETTE = 0.95
-- Une main tient ce qu'elle touche à moins de HAND_GAP stud (centre de sa prise : têtes des phalanges de base de l'index
-- et du majeur)
Body.HAND_GAP = 0.4
-- Aire de la lame vue d'un mortel : cases de CELL stud ; vue de trois quarts à THREE_QUARTER degrés
Body.CELL = 0.2
Body.THREE_QUARTER = 40

export type View = {
	frame: any,
	deltas: { [string]: CFrame },
	blade: { Vector3 },
	marks: { [string]: Vector3 },
}

-- Cette méthode permet de poser le corps dans une image du geste (comme Client.CloakAnimator, torsion comprise) et d'en
-- relever la lame et les repères de la faux (repère de la racine).
function Body.view(frame): View
	local deltas = Look.twisted(P.fk(Look.gesturePose(frame)), frame.twist)
	local scythe = deltas[P.SCYTHE_BONE]
	local blade = table.create(#Points.blade)
	for k, p in Points.blade do
		blade[k] = scythe * Vector3.new(p[1], p[2], p[3])
	end
	local marks = {}
	for name, v in Points.scythe do
		if name ~= "bladeNormal" then
			marks[name] = scythe * v
		end
	end
	return { frame = frame, deltas = deltas, blade = blade, marks = marks }
end

-- Cette méthode permet de donner le corps `age` secondes après le début du coup, issue `hit`.
function Body.swing(age: number, hit: boolean?): View
	return Body.view(Look.swingFrame(age, hit) :: any)
end

-- Cette méthode permet de donner le centre de la prise d'une main (côté "L" ou "R").
function Body.grip(view: View, side: string): Vector3
	local mid, index = P.BONE[side .. "_Middle1"], P.BONE[side .. "_Index1"]
	return (view.deltas[mid.name] * mid.head + view.deltas[index.name] * index.head) / 2
end

-- Cette méthode permet de mesurer la distance (stud) d'une main au manche (segment embout -> douille).
function Body.shaftGap(view: View, side: string): number
	local g = Body.grip(view, side)
	local a, b = view.marks.pommel, view.marks.head
	local t = math.clamp((g - a):Dot(b - a) / (b - a):Dot(b - a), 0, 1)
	return (g - (a + (b - a) * t)).Magnitude
end

-- Cette méthode permet de mesurer la distance (stud) de la main gauche au point de la lame le plus proche.
function Body.bladeGap(view: View): number
	local g = Body.grip(view, "L")
	local best = math.huge
	for _, c in view.blade do
		best = math.min(best, (c - g).Magnitude)
	end
	return best
end

-- Regard du mortel qui juge la lisibilité : à MORTAL_DISTANCE studs devant la Mort, les yeux à MORTAL_EYE studs du sol
Body.MORTAL_DISTANCE = 8
Body.MORTAL_EYE = 4.6

-- Cette méthode permet de mesurer l'aire de la lame à l'écran d'un mortel qui regarde la Mort (perspective, studs² à
-- MORTAL_DISTANCE ; `yaw` : regard tourné autour d'elle, degrés) lorsque la lisibilité de l'armé est contrôlée.
function Body.area(view: View, yaw: number?): number
	-- cases de CELL stud touchées par les sommets projetés
	local r = CFrame.Angles(0, math.rad(yaw or 0), 0)
	local d = Body.MORTAL_DISTANCE
	local eye = Body.GROUND + Body.MORTAL_EYE
	local cells, n = {}, 0
	for _, p in view.blade do
		local q = r * p
		local depth = q.Z + d
		if depth > 0.5 then
			local x, y = q.X / depth * d, (q.Y - eye) / depth * d
			local key = math.floor(x / Body.CELL) .. ":" .. math.floor(y / Body.CELL)
			if not cells[key] then
				cells[key] = true
				n += 1
			end
		end
	end
	return n * Body.CELL * Body.CELL
end

-- Cette méthode permet de donner l'aire de référence de la lame à l'armé (main, avant l'itération 2 : la faux dressée,
-- ScytheRaise, de face), que l'armé doit égaler.
function Body.baselineArea(): number
	return Body.area(Body.view({ from = "ScytheRaise", to = "ScytheRaise", weight = 0, hold = 0, twist = 0 }))
end

-- Pose clé du corps où la main gauche essuie la lame
local WIPE = { BodyWipeA = true, BodyWipeB = true }

-- Cette méthode permet de mesurer l'écart des mains à ce qu'elles tiennent dans une image du geste (main gauche : nil
-- quand elle ne tient rien) lorsque les règles des mains sont contrôlées.
function Body.handGaps(view: View): (number, number?, string)
	-- main droite au manche (structurel : la faux est soudée à la main droite, contrôle de non-régression) ; main
	-- gauche au manche tant qu'elle le tient, à la lame pendant l'essuie, à l'un ou l'autre pendant ses passages du
	-- manche à la lame (« transfert », elle glisse le long de la faux, DeathLook.gesturePose) ; libre quand elle part
	-- de la pose du modèle ou y revient, ou pendant l'éblouie (levée devant les yeux)
	local f = view.frame
	local right = Body.shaftGap(view, "R")
	if f.from == Look.BIND or f.to == Look.BIND or f.phase == G.Phase.Dazzle then
		return right, nil, "libre"
	end
	if WIPE[f.from] and WIPE[f.to] then
		return right, Body.bladeGap(view), "lame"
	elseif WIPE[f.from] or WIPE[f.to] then
		return right, math.min(Body.shaftGap(view, "L"), Body.bladeGap(view)), "transfert"
	end
	return right, Body.shaftGap(view, "L"), "manche"
end

-- Cette méthode permet d'échantillonner le geste (coup touché, raté, issue inconnue, éblouie) pour les règles des mains :
-- { label, view }.
function Body.samples(): { { label: string, view: View } }
	local out = {}
	for _, case in { { "touché", true }, { "raté", false }, { "issue inconnue", nil } } do
		local length = G.duration(case[2])
		for i = 0, 79 do
			local age = i * length / 80
			table.insert(out, { label = string.format("%s %.2f s", case[1], age), view = Body.swing(age, case[2]) })
		end
	end
	for i = 0, 20 do
		local age = i * G.DAZZLE.time / 20
		local frame = Look.dazzleFrame(age)
		if frame then
			table.insert(out, { label = string.format("éblouie %.2f s", age), view = Body.view(frame) })
		end
	end
	return out
end

-- Cette méthode permet de vérifier le coup et l'éblouie vus d'un mortel (#150, itération 2) lorsque la spec
-- DeathBodyGesture tourne : armé, frappe, essuie, éblouie et mains (détail des règles ci-dessous).
function Body.rules(issues)
	-- armé : la faux levée au-dessus de l'épaule droite, la pointe à 1,5 stud au moins au-dessus du capuchon et à 1 stud
	-- au moins hors de la silhouette, la lame pas derrière le dos, aussi grande à l'écran que l'ancienne faux dressée,
	-- lisible de trois quarts ; buste tourné de 25 à 35° vers la droite. Frappe : de la droite de la Mort vers sa
	-- gauche, devant elle ; au contact, la lame entre 2,5 et 4,5 studs du sol (torse d'un mortel), à 4 à 7 studs
	-- devant ; 0,05 s après la fin de l'armé, déjà sous les épaules ; au bout, en bas à gauche. Essuie : la faux en
	-- travers devant, la lame vers le sol ; éblouie : la main gauche devant le capuchon, la faux baissée. Mains : à
	-- moins de HAND_GAP de ce qu'elles tiennent pendant tout le geste (Body.handGaps).
	local function bad(amount: number, why: string)
		if amount > 0 then
			table.insert(issues, { why = why, amount = amount })
		end
	end
	local W, T = G.WINDUP, G.TIMING
	local base = Body.baselineArea()
	for _, age in { T.armed + 0.01, W - 0.05 } do
		local v = Body.swing(age)
		local tip, ctr = v.marks.tip, v.marks.bladeCenter
		local tag = string.format("armé %.2f s : ", age)
		bad(
			Body.HOOD_TOP + 1.5 - tip.Y,
			tag .. string.format("pointe à %.2f au-dessus du capuchon", tip.Y - Body.HOOD_TOP)
		)
		bad(
			Body.SILHOUETTE + 1 - math.abs(tip.X),
			tag .. string.format("pointe à %.2f du bord de la silhouette", math.abs(tip.X) - Body.SILHOUETTE)
		)
		bad(ctr.Z - 0.3, tag .. string.format("lame derrière le dos (z %.2f)", ctr.Z))
		-- faux levée au-dessus de l'épaule droite : la main droite plus haute que l'épaule, du côté droit
		local hand = Body.grip(v, "R")
		bad(
			math.max(Body.SHOULDER - hand.Y, 0.3 - hand.X),
			tag .. string.format("main droite en (%.2f ; %.2f), pas levée à droite", hand.X, hand.Y)
		)
		-- aussi grande que l'ancienne faux dressée, à la précision de la mesure près (cases de CELL : 5 %)
		local face = Body.area(v)
		bad((0.95 * base - face) * 2, tag .. string.format("lame de face %.2f stud² (référence %.2f)", face, base))
		for _, yaw in { Body.THREE_QUARTER, -Body.THREE_QUARTER } do
			local a = Body.area(v, yaw)
			bad((0.6 * base - a) * 2, tag .. string.format("lame de trois quarts (%d°) %.2f stud²", yaw, a))
		end
		local twist = math.deg(v.frame.twist)
		bad(math.max(25 - twist, twist - 35) / 10, tag .. string.format("buste tourné de %.0f°", twist))
	end
	-- contact
	local contact = Body.swing(W + G.contact(G.BODY_SWEEP_EASE), true)
	local c = contact.marks.bladeCenter
	local height, ahead = c.Y - Body.GROUND, -c.Z
	bad(math.max(2.5 - height, height - 4.5), string.format("contact : lame à %.2f stud du sol", height))
	bad(math.max(4 - ahead, ahead - 7), string.format("contact : lame à %.2f stud devant", ahead))
	-- mi-frappe et bout de la frappe
	local mid = Body.swing(W + 0.05, false).marks.bladeCenter
	bad(mid.Y - Body.SHOULDER, string.format("mi-frappe : lame à %.2f, au-dessus des épaules", mid.Y))
	bad(mid.Z + 0.5, string.format("mi-frappe : lame pas devant (z %.2f)", mid.Z))
	local done = Body.swing(W + T.sweep, false).marks.bladeCenter
	bad(done.X + 0.8, string.format("bout de la frappe : lame pas à gauche (x %.2f)", done.X))
	bad(done.Y - (Body.GROUND + 3), string.format("bout de la frappe : lame à %.2f du sol", done.Y - Body.GROUND))
	bad(done.Z + 0.5, string.format("bout de la frappe : lame pas devant (z %.2f)", done.Z))
	local armed = Body.swing(W - 0.02).marks.bladeCenter
	bad(done.X - armed.X + 2, "la frappe ne va pas de la droite vers la gauche")
	-- essuie
	local wipe = Body.swing(1.0, true)
	local wc, wt = wipe.marks.bladeCenter, wipe.marks.tip
	bad(wc.Z + 0.6, string.format("essuie : lame pas devant (z %.2f)", wc.Z))
	bad(wt.Y - (wipe.marks.head.Y - 1), "essuie : lame pas vers le sol")
	-- éblouie
	local dazzle = Body.view(Look.dazzleFrame(G.DAZZLE.time / 2) :: any)
	local hand = dazzle.deltas.L_Hand * P.BONE.L_Hand.head
	bad(math.max(2.0 - hand.Y, hand.Y - 3.6), string.format("éblouie : main gauche à %.2f de haut", hand.Y))
	bad(hand.Z + 0.3, string.format("éblouie : main gauche pas devant le capuchon (z %.2f)", hand.Z))
	bad(dazzle.marks.bladeCenter.Y, "éblouie : faux pas baissée")
	-- mains
	for _, s in Body.samples() do
		local right, left, what = Body.handGaps(s.view)
		bad((right - Body.HAND_GAP) * 5, string.format("%s : main droite à %.2f stud du manche", s.label, right))
		if left then
			bad((left - Body.HAND_GAP) * 5, string.format("%s : main gauche à %.2f stud (%s)", s.label, left, what))
		end
	end
end

-- Cette méthode permet de relever les mesures du compte rendu : hauteur et distance de la lame au contact, plus grand
-- écart de chaque main par temps du geste.
function Body.report(): { [string]: any }
	local W = G.WINDUP
	local contact = Body.swing(W + G.contact(G.BODY_SWEEP_EASE), true).marks.bladeCenter
	local worst = {}
	for _, s in Body.samples() do
		local right, left, what = Body.handGaps(s.view)
		local phase = s.view.frame.phase .. (if what == "transfert" then " (transfert)" else "")
		local w = worst[phase] or { right = 0, left = 0 }
		w.right = math.max(w.right, right)
		w.left = math.max(w.left, left or 0)
		worst[phase] = w
	end
	return {
		contactHeight = contact.Y - Body.GROUND,
		contactAhead = -contact.Z,
		armed = Body.swing(G.TIMING.armed + 0.01),
		hands = worst,
	}
end

return Body
