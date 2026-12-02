-- Geste du coup de faux et pose « éblouie » de la Mort (#150), règles pures (testables sous Lune) partagées par le
-- viewmodel (Shared.DeathViewmodelPose, Client.DeathViewmodel : vue de la Mort) et le corps vu des mortels
-- (Shared.DeathLook, Client.CloakAnimator). Le geste est calé sur les moments publiés par le serveur
-- (Shared.ScytheAttributes : début du coup DeathSwingAt, la frappe tranche à + Scythe.WINDUP, touché DeathSwingHit) :
-- - armé (WINDUP) : la main gauche rejoint le manche, les deux mains ramènent la faux par-dessus l'épaule droite (la
--   pointe de la lame à vue dans le coin haut droit, itération 2), la vue recule et tourne de quelques degrés, le buste
--   tourne ;
-- - frappe (TIMING.sweep) : balayage en diagonale, de haut-droite (Swing0) au contact au centre (Swing1) puis en bas à
--   gauche (Swing2), qui accélère, la lame en tête ;
-- - touché : la lame s'arrête net au contact (hitstop, la vue tremble), finit le coup, puis l'essuie jusqu'à la fin de
--   Scythe.WIPE : faux baissée en travers, la main gauche pince la lame au talon (WipeA) et glisse le long (WipeB),
--   retour en garde ;
-- - raté : la lame dépasse et entraîne le corps (SwingOver, la vue suit), puis la récupération jusqu'à la fin de
--   Scythe.RECOVER : remise lourde sur le manche (Reap0) et retour en garde, plus lente que l'armé ;
-- - éblouie (pour #145) : l'avant-bras gauche levé devant les yeux (Dazzle), la vue recule et se détourne.
-- Une image du geste (Frame) donne les deux poses clés encadrantes (Shared.DeathViewmodelKeys ; "Rest" : la garde du
-- viewmodel, que le corps remplace par la pose du modèle), la prise de la main gauche, la tension de l'armé, le
-- tremblement du hitstop, l'écart de la vue, la torsion du buste et la cape.
local Scythe = require(script.Parent.Scythe)

local ScytheGesture = {}

ScytheGesture.WINDUP = Scythe.WINDUP
-- Fin du geste depuis le début du coup (secondes) : touché (essuie), raté (récupération)
ScytheGesture.HIT_TIME = Scythe.WINDUP + Scythe.WIPE
ScytheGesture.MISS_TIME = Scythe.WINDUP + Scythe.RECOVER

-- Découpage (secondes). Armé : la main gauche sur le manche à `grip`, faux armée à `armed`, tendue jusqu'à la frappe.
-- Frappe : `sweep`, chemin Swing0 -> Swing1 -> Swing2 parcouru en accélérant (SWEEP_EASE) : le contact
-- (Swing1) à 76 % du temps. Touché : arrêt `hitstop`, fin du coup en `finish` ; essuie : faux relevée sur le manche
-- (Reap0) puis baissée en travers en `lower` (directement, les mains passaient sur le panneau du rôle), main tenue au
-- talon `pinch`, retour en garde en `release` à la fin, par la prise à deux mains (Reap0 : directement, la lame passait
-- sur la liste des mortels). Raté : dépassement `over` (freine), tenu `overHold`, puis la récupération jusqu'à la fin,
-- la main gauche reprise sur le manche `regrip` avant la fin.
ScytheGesture.TIMING = table.freeze({
	grip = 0.12,
	armed = 0.34,
	sweep = 0.12,
	hitstop = 0.08,
	finish = 0.08,
	lower = 0.35,
	pinch = 0.15,
	release = 0.5,
	over = 0.25,
	overHold = 0.12,
	regrip = 0.45,
})
-- Instant du contact dans la frappe (secondes depuis la fin de l'armé) ; issue en retard (réseau) : le hitstop part à
-- son arrivée, au plus tard LATE_STOP après la fin de l'armé
-- Accélération de la frappe : part du chemin 2 u^SWEEP_EASE (itération 2 : la lame, déjà à l'écran au bout de l'armé,
-- reste dans le quart haut droit à mi-frappe, puis fouette)
ScytheGesture.SWEEP_EASE = 2.5
ScytheGesture.CONTACT = ScytheGesture.TIMING.sweep * 0.5 ^ (1 / ScytheGesture.SWEEP_EASE)
-- Frappe vue des mortels (corps, Shared.DeathLook) : à vitesse constante, la lame descend déjà sous les épaules
-- à mi-frappe (vue d'un mortel, l'armé se lit au-dessus de la tête et la lame doit balayer son torse tôt)
ScytheGesture.BODY_SWEEP_EASE = 1
ScytheGesture.LATE_STOP = 0.45

-- Éblouie (#150, pour #145) : durée du geste, montée du bras, retour ; tremblement de recul au début (secondes)
ScytheGesture.DAZZLE = table.freeze({ time = 1.5, rise = 0.15, fall = 0.35, flinch = 0.3 })

export type Kick = { pitch: number, yaw: number, roll: number, back: number }

-- Écart de la vue (radians ; pitch + : lever les yeux, yaw + : tourner à droite, roll + : pencher à droite ; back +
-- studs vers l'arrière) aux moments forts : faux armée, fin de la frappe, dépassement du raté, éblouie
ScytheGesture.KICK = table.freeze({
	armed = table.freeze({ pitch = math.rad(3), yaw = math.rad(5), roll = math.rad(-4), back = 0.18 }),
	low = table.freeze({ pitch = math.rad(-3), yaw = math.rad(-5), roll = math.rad(4), back = 0 }),
	over = table.freeze({ pitch = math.rad(-5), yaw = math.rad(-10), roll = math.rad(6), back = -0.1 }),
	-- éblouie (itération 2) : la vue se détourne vers la gauche, à l'opposé de la main levée, et recule
	dazzle = table.freeze({ pitch = math.rad(6), yaw = math.rad(-13), roll = math.rad(-4), back = 0.35 }),
})
-- Tremblement de la vue au hitstop et au recul de l'éblouie (radians au plus fort)
ScytheGesture.SHAKE = math.rad(1.4)
-- Torsion du buste vu des mortels (radians, + : tourné vers la droite, épaule droite en arrière) : armé (itération 2 :
-- 30°, dans les 25 à 35° demandés), contact, fin de la frappe, dépassement, éblouie (détourné vers la gauche, comme la
-- vue)
ScytheGesture.TWIST = table.freeze({ armed = math.rad(30), contact = 0, low = math.rad(-20), over = math.rad(-32) })
ScytheGesture.DAZZLE_TWIST = math.rad(-16)
-- Cape déployée (0 à 1, Shared.CloakMotion.shapeRotation) : armé, fin de la frappe, dépassement, éblouie
ScytheGesture.FLARE = table.freeze({ armed = 0.15, low = 0.75, over = 0.9, dazzle = 0.3 })

-- Traînée de la lame (Client.ScytheTrail) : demi-longueur de la lame couverte (part de son plus grand côté), durée de
-- vie (secondes), éclat, couleur et transparence au départ ; allumée pendant la frappe, la fin du coup touché et le
-- dépassement du raté
ScytheGesture.TRAIL = table.freeze({
	reach = 0.45,
	lifetime = 0.14,
	emission = 0.25,
	color = Color3.fromRGB(205, 210, 220),
	transparency = 0.45,
})

-- Phase du geste (lisible dans Studio, mesures)
ScytheGesture.Phase = table.freeze({
	WindUp = "WindUp",
	Strike = "Strike",
	HitStop = "HitStop",
	Finish = "Finish",
	Wipe = "Wipe",
	Pending = "Pending",
	Follow = "Follow",
	Recover = "Recover",
	Dazzle = "Dazzle",
})
local Phase = ScytheGesture.Phase

export type Frame = {
	from: string,
	to: string,
	weight: number, -- part de `to`
	hold: number, -- main gauche sur le manche (0 à 1)
	tension: number, -- tension de l'armé (0 à 1)
	shake: number, -- tremblement (0 à 1)
	kick: Kick,
	twist: number,
	flare: number,
	phase: string,
}

-- Cette méthode permet de lisser une avancée de 0 à 1 lorsqu'un geste part et arrive en douceur.
local function ease(x: number): number
	local t = math.clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
end

-- Cette méthode permet de freiner une avancée de 0 à 1 lorsqu'un geste part vite et arrive en douceur.
local function easeOut(x: number): number
	local t = math.clamp(x, 0, 1)
	return 1 - (1 - t) * (1 - t)
end

-- Cette méthode permet de mélanger deux écarts de la vue (part `w` du second) lorsque le geste passe de l'un à l'autre.
local function mix(a: Kick, b: Kick, w: number): Kick
	return {
		pitch = a.pitch + (b.pitch - a.pitch) * w,
		yaw = a.yaw + (b.yaw - a.yaw) * w,
		roll = a.roll + (b.roll - a.roll) * w,
		back = a.back + (b.back - a.back) * w,
	}
end
local ZERO: Kick = table.freeze({ pitch = 0, yaw = 0, roll = 0, back = 0 })
ScytheGesture.ZERO = ZERO

-- Cette méthode permet de donner la part du chemin de la frappe (0 : Swing0, 1 : contact Swing1, 2 : Swing2) `a`
-- secondes après la fin de l'armé : elle accélère jusqu'au bout, selon `sweepEase` (défaut SWEEP_EASE ; 1 : à vitesse
-- constante).
function ScytheGesture.sweepPath(a: number, sweepEase: number?): number
	local u = math.clamp(a / ScytheGesture.TIMING.sweep, 0, 1)
	return 2 * u ^ (sweepEase or ScytheGesture.SWEEP_EASE)
end

-- Cette méthode permet de donner l'instant du contact (secondes depuis la fin de l'armé) lorsque la frappe accélère
-- selon `sweepEase` (défaut SWEEP_EASE).
function ScytheGesture.contact(sweepEase: number?): number
	return ScytheGesture.TIMING.sweep * 0.5 ^ (1 / (sweepEase or ScytheGesture.SWEEP_EASE))
end

-- Cette méthode permet de construire l'image du geste à la part `p` du chemin de la frappe (0 à 2) : poses
-- encadrantes, écart de la vue, torsion et cape qui suivent le chemin.
local function onPath(p: number, phase: string): Frame
	local from, to, w
	if p <= 1 then
		from, to, w = "Swing0", "Swing1", math.max(p, 0)
	else
		from, to, w = "Swing1", "Swing2", math.min(p - 1, 1)
	end
	local k = ScytheGesture.KICK
	local tw = ScytheGesture.TWIST
	local x = math.clamp(p / 2, 0, 1)
	return {
		from = from,
		to = to,
		weight = w,
		hold = 1,
		-- la tension de l'armé se relâche le long du coup
		tension = 1 - x,
		shake = 0,
		kick = mix(k.armed, k.low, x),
		twist = if p <= 1 then tw.armed + (tw.contact - tw.armed) * p else tw.contact + (tw.low - tw.contact) * (p - 1),
		flare = ScytheGesture.FLARE.armed + (ScytheGesture.FLARE.low - ScytheGesture.FLARE.armed) * x,
		phase = phase,
	}
end

-- Cette méthode permet de lire des poses clés horodatées `keys` à l'instant `c` (secondes) : poses encadrantes et part
-- lissée de la seconde.
local function keyed(keys: { { at: number, pose: string } }, c: number): (string, string, number, number)
	if c <= keys[1].at then
		return keys[1].pose, keys[1].pose, 0, 1
	end
	for k = 2, #keys do
		local key = keys[k]
		if c <= key.at then
			local prev = keys[k - 1]
			return prev.pose, key.pose, ease((c - prev.at) / math.max(key.at - prev.at, 1e-6)), k
		end
	end
	local last = keys[#keys].pose
	return last, last, 0, #keys + 1
end

-- Cette méthode permet de donner la fin du geste du coup lorsque son issue est connue (nil : pas encore).
function ScytheGesture.duration(hit: boolean?): number
	return if hit == true then ScytheGesture.HIT_TIME else ScytheGesture.MISS_TIME
end

-- Cette méthode permet de donner l'image du coup `age` secondes après son début lorsque son issue est `hit` (nil :
-- inconnue), arrivée à l'âge `known` (défaut : à la frappe ; en retard, hitstop et dépassement partent de là) ; la
-- frappe accélère selon `sweepEase` (défaut SWEEP_EASE : viewmodel ; BODY_SWEEP_EASE : corps).
function ScytheGesture.swing(age: number, hit: boolean?, known: number?, sweepEase: number?): Frame
	local T = ScytheGesture.TIMING
	local W = ScytheGesture.WINDUP
	local K = ScytheGesture.KICK
	local TW = ScytheGesture.TWIST
	local FL = ScytheGesture.FLARE
	if age < W then
		-- armé : la main gauche rejoint le manche (Reap0), puis la faux passe par-dessus l'épaule (Swing0) et se tend
		local from, to, w
		if age < T.grip then
			from, to, w = "Rest", "Reap0", ease(age / T.grip)
		elseif age < T.armed then
			from, to, w = "Reap0", "Swing0", ease((age - T.grip) / (T.armed - T.grip))
		else
			from, to, w = "Swing0", "Swing0", 0
		end
		local charge = ease(math.max(age, 0) / W)
		return {
			from = from,
			to = to,
			weight = w,
			hold = ease(age / T.grip),
			tension = charge,
			shake = 0,
			kick = mix(ZERO, K.armed, charge),
			twist = TW.armed * charge,
			flare = FL.armed * charge,
			phase = Phase.WindUp,
		}
	end
	local a = age - W
	local knownAt = math.max((known or W) - W, 0)
	if hit == true then
		-- le hitstop part au contact, ou à l'arrivée de l'issue si elle est en retard (la lame attend au bout de la
		-- frappe), jamais après LATE_STOP : l'essuie garde sa place
		local stop = math.clamp(knownAt, ScytheGesture.contact(sweepEase), ScytheGesture.LATE_STOP)
		if a < stop then
			return onPath(ScytheGesture.sweepPath(a, sweepEase), if a < T.sweep then Phase.Strike else Phase.Pending)
		end
		local pStop = ScytheGesture.sweepPath(stop, sweepEase)
		if a < stop + T.hitstop then
			-- hitstop : la lame s'arrête net dans la cible, la vue tremble
			local f = onPath(pStop, Phase.HitStop)
			f.shake = 1 - (a - stop) / T.hitstop
			return f
		end
		local b = a - stop - T.hitstop
		local landed = onPath(2, Phase.Finish)
		if b < T.finish then
			return onPath(pStop + (2 - pStop) * easeOut(b / T.finish), Phase.Finish)
		end
		-- essuie : faux baissée, la main gauche pince la lame au talon et glisse le long, puis retour en garde
		local c = b - T.finish
		local span = Scythe.WIPE - (stop + T.hitstop + T.finish)
		local from, to, w, k = keyed({
			{ at = 0, pose = "Swing2" },
			{ at = T.lower / 2, pose = "Reap0" },
			{ at = T.lower, pose = "WipeA" },
			{ at = T.lower + T.pinch, pose = "WipeA" },
			{ at = span - T.release, pose = "WipeB" },
			{ at = span - T.release / 2, pose = "Reap0" },
			{ at = span, pose = "Rest" },
		}, c)
		local settle = ease(c / T.lower)
		-- la main gauche relève la faux sur le manche, le quitte pour la lame, le reprend au retour en garde, puis le
		-- lâche
		local hold = 0
		if k <= 2 then
			hold = 1
		elseif k == 3 or k == 7 then
			hold = 1 - w
		elseif k == 6 then
			hold = w
		end
		return {
			from = from,
			to = to,
			weight = w,
			hold = hold,
			tension = 0,
			shake = 0,
			kick = mix(mix(landed.kick, ZERO, 0.4), ZERO, settle),
			twist = landed.twist * 0.6 * (1 - settle),
			flare = landed.flare * 0.6 * (1 - ease(c / (T.lower * 2))),
			phase = Phase.Wipe,
		}
	end
	if a < T.sweep then
		return onPath(ScytheGesture.sweepPath(a, sweepEase), Phase.Strike)
	end
	if hit == nil then
		-- issue pas encore arrivée : la lame reste au bout de la frappe
		return onPath(2, Phase.Pending)
	end
	-- raté : la lame dépasse et entraîne le corps, puis la remise en garde lourde
	local start = math.max(T.sweep, math.min(knownAt, ScytheGesture.LATE_STOP))
	if a < start then
		return onPath(2, Phase.Pending)
	end
	local b = a - start
	if b < T.over + T.overHold then
		local v = easeOut(b / T.over)
		return {
			from = "Swing2",
			to = "SwingOver",
			weight = v,
			hold = 1,
			tension = 0,
			shake = 0,
			kick = mix(K.low, K.over, v),
			twist = TW.low + (TW.over - TW.low) * v,
			flare = FL.low + (FL.over - FL.low) * v,
			phase = Phase.Follow,
		}
	end
	local c = b - T.over - T.overHold
	local span = Scythe.RECOVER - (start + T.over + T.overHold)
	local from, to, w, k = keyed({
		{ at = 0, pose = "SwingOver" },
		{ at = span - T.regrip, pose = "Reap0" },
		{ at = span, pose = "Rest" },
	}, c)
	local back = ease(c / math.max(span, 1e-6))
	return {
		from = from,
		to = to,
		weight = w,
		-- les deux mains sur le manche jusqu'à la remise en garde, puis la gauche le lâche
		hold = if k > 2 then 1 - w else 1,
		tension = 0,
		shake = 0,
		kick = mix(K.over, ZERO, back),
		twist = TW.over * (1 - back),
		flare = FL.over * (1 - ease(c / math.max(span * 0.6, 1e-6))),
		phase = Phase.Recover,
	}
end

-- Cette méthode permet de donner l'image de la pose éblouie `age` secondes après son début (pour #145) : l'avant-bras
-- gauche monte devant les yeux, tenu, puis retombe ; la vue recule et se détourne, avec un tremblement de recul.
function ScytheGesture.dazzle(age: number): Frame
	local d = ScytheGesture.DAZZLE
	local k = ease(age / d.rise) * (1 - ease((age - (d.time - d.fall)) / d.fall))
	return {
		from = "Rest",
		to = "Dazzle",
		weight = k,
		hold = 0,
		tension = 0,
		shake = math.clamp(1 - age / d.flinch, 0, 1),
		kick = mix(ZERO, ScytheGesture.KICK.dazzle, k),
		twist = ScytheGesture.DAZZLE_TWIST * k,
		flare = ScytheGesture.FLARE.dazzle * k,
		phase = Phase.Dazzle,
	}
end

-- Phases où la lame laisse une traînée
local TRAILING = { Strike = true, Finish = true, Follow = true }

-- Cette méthode permet de savoir si la lame laisse une traînée dans une image du geste : pendant la frappe, la fin du
-- coup touché et le début du dépassement (la lame freine : plus de traînée une fois arrêtée).
function ScytheGesture.trails(frame: Frame): boolean
	return TRAILING[frame.phase] == true and (frame.phase ~= Phase.Follow or frame.weight < 0.85)
end

-- Cette méthode permet de donner l'écart de la vue (repère de la caméra) lorsqu'une image du geste est rendue : recul
-- et rotation, sans le tremblement (lissé par le client).
function ScytheGesture.viewKick(frame: Frame): CFrame
	local k = frame.kick
	-- CFrame.Angles : un angle Y positif tourne à gauche, un angle Z positif penche à gauche
	return CFrame.new(0, 0, k.back) * CFrame.Angles(k.pitch, -k.yaw, -k.roll)
end

-- Cette méthode permet de donner le tremblement de la vue à l'horloge `t` lorsque le geste en a un (hitstop, recul de
-- l'éblouie), posé après l'écart lissé.
function ScytheGesture.viewShake(frame: Frame, t: number): CFrame
	local s = ScytheGesture.SHAKE * frame.shake
	if s <= 0 then
		return CFrame.identity
	end
	return CFrame.Angles(s * math.sin(t * 91), -s * math.sin(t * 77 + 1.3), -s * 0.6 * math.sin(t * 63 + 2.1))
end

-- Cette méthode permet de donner le déplacement complet de la vue (écart puis tremblement) lorsqu'une image du geste
-- est rendue à l'horloge `t`.
function ScytheGesture.viewOffset(frame: Frame, t: number): CFrame
	return ScytheGesture.viewKick(frame) * ScytheGesture.viewShake(frame, t)
end

return ScytheGesture
