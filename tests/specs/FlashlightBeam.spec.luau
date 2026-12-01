-- FlashlightBeam (#68) : source de l'orientation d'un faisceau affiché, repère et origine de la lampe du porteur local,
-- interpolation du faisceau des autres entre deux regards reçus.
return function(T, Loader)
	local loader = Loader.new()
	local FlashlightBeam = loader:require("src/shared/FlashlightBeam")
	local Flashlight = loader:require("src/shared/Flashlight")

	local Source = FlashlightBeam.Source

	-- Cette méthode permet de mesurer l'angle (degrés) entre deux directions lorsqu'un test compare des faisceaux.
	local function angle(a: Vector3, b: Vector3): number
		return math.deg(math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1)))
	end

	-- Cette méthode permet de dire que le chemin est toujours dégagé lorsqu'un test ne regarde pas les murs.
	local function open()
		return true
	end

	T.describe("FlashlightBeam.sourceFor", function()
		T.it("le porteur local suit sa caméra, même sans regard publié", function()
			T.expectEqual(FlashlightBeam.sourceFor(true, nil), Source.Camera)
			T.expectEqual(FlashlightBeam.sourceFor(true, Vector3.new(1, 0, 0)), Source.Camera)
		end)

		T.it("un autre suit son regard publié, sa tête sinon", function()
			T.expectEqual(FlashlightBeam.sourceFor(false, Vector3.new(1, 0, 0)), Source.Aim)
			T.expectEqual(FlashlightBeam.sourceFor(false, nil), Source.Head)
		end)
	end)

	T.describe("FlashlightBeam.holdFrame et origin", function()
		T.it(
			"première personne : la lampe est tenue depuis l'œil, tournée comme la caméra à l'horizontale",
			function()
				local eye = Vector3.new(10, 5, -3)
				local yaw = math.rad(70)
				local yawOnly = CFrame.Angles(0, yaw, 0)
				-- Tête animée (penchée, décalée) : n'entre pas en compte
				local head = CFrame.new(eye + Vector3.new(0.3, -0.2, 0.1)) * CFrame.Angles(0.2, -0.4, 0.15)
				for _, pitch in { 0, math.rad(-60), math.rad(85), math.rad(-89.9) } do
					local camera = CFrame.new(eye) * yawOnly * CFrame.Angles(pitch, 0, 0)
					local frame = FlashlightBeam.holdFrame(camera, head)
					T.expect((frame.Position - eye).Magnitude < 1e-6, "à l'œil")
					T.expect(angle(frame.LookVector, yawOnly.LookVector) < 0.01, "lacet de la caméra, sans tangage")
					local origin = FlashlightBeam.origin(frame, Flashlight.HOLD_OFFSET, open)
					local expected = (CFrame.new(eye) * yawOnly * Flashlight.HOLD_OFFSET).Position
					T.expect((origin - expected).Magnitude < 1e-4, "lampe devant le visage, à droite")
				end
			end
		)

		T.it("caméra loin de la tête : repère de la tête", function()
			local head = CFrame.new(0, 5, 0) * CFrame.Angles(0, 1, 0)
			local camera = CFrame.new(0, 8, 10)
			T.expectEqual(FlashlightBeam.holdFrame(camera, head), head)
		end)

		T.it("nez contre un mur : le faisceau part du centre du repère", function()
			local frame = CFrame.new(1, 2, 3)
			-- Cette méthode permet de dire que le chemin est toujours bouché lorsque le test simule un mur.
			local blocked = function()
				return false
			end
			T.expectEqual(FlashlightBeam.origin(frame, Flashlight.HOLD_OFFSET, blocked), frame.Position)
			T.expect((FlashlightBeam.origin(frame, Flashlight.HOLD_OFFSET, open) - frame.Position).Magnitude > 1)
		end)
	end)

	T.describe("FlashlightBeam.slerp", function()
		T.it("suit l'arc à vitesse angulaire constante", function()
			local a = Vector3.new(1, 0, 0)
			local b = Vector3.new(0, 0, -1)
			T.expect(angle(FlashlightBeam.slerp(a, b, 0), a) < 1e-3)
			T.expect(angle(FlashlightBeam.slerp(a, b, 1), b) < 1e-3)
			for _, t in { 0.25, 0.5, 0.8 } do
				local v = FlashlightBeam.slerp(a, b, t)
				T.expectNear(v.Magnitude, 1, 1e-6)
				T.expectNear(angle(a, v), 90 * t, 1e-3)
			end
		end)

		T.it("demi-tour et directions confondues restent unitaires et sans NaN", function()
			local a = Vector3.new(0, 0, -1)
			local half = FlashlightBeam.slerp(a, -a, 0.5)
			T.expectNear(half.Magnitude, 1, 1e-6)
			T.expectNear(angle(a, half), 90, 1e-3)
			local up = Vector3.new(0, 1, 0)
			T.expectNear(FlashlightBeam.slerp(up, -up, 0.5).Magnitude, 1, 1e-6)
			T.expectEqual(FlashlightBeam.slerp(a, a, 0.5), a)
		end)
	end)

	T.describe("FlashlightBeam : faisceau des autres interpolé", function()
		T.it("rejoint un regard reçu en INTERP_TIME, sans saut", function()
			local start = Vector3.new(0, 0, -1)
			local target = Vector3.new(1, 0, 0)
			local s = FlashlightBeam.newSmoother(start)
			T.expectEqual(FlashlightBeam.advance(s, 1 / 60), start)
			FlashlightBeam.retarget(s, target)
			local dt = 1 / 60
			local previous = start
			local maxStep = 0
			for _ = 1, math.ceil(FlashlightBeam.INTERP_TIME / dt) do
				local v = FlashlightBeam.advance(s, dt)
				maxStep = math.max(maxStep, angle(previous, v))
				previous = v
			end
			T.expect(angle(previous, target) < 1e-3, "arrivé")
			-- 90° en 0,1 s à 60 images/s : 15° par image au plus, pas de saut du tout au tout
			T.expect(maxStep <= 90 / (FlashlightBeam.INTERP_TIME / dt) + 1e-3, "pas régulier : " .. maxStep)
		end)

		T.it("un nouveau regard en cours de route repart d'où le faisceau est affiché", function()
			local s = FlashlightBeam.newSmoother(Vector3.new(0, 0, -1))
			FlashlightBeam.retarget(s, Vector3.new(1, 0, 0))
			local shown = FlashlightBeam.advance(s, FlashlightBeam.INTERP_TIME / 2)
			local target = Vector3.new(0, 0, 1)
			FlashlightBeam.retarget(s, target)
			T.expectEqual(s.from, shown)
			-- Juste après le nouveau regard : le faisceau avance d'une image sur l'arc restant, il ne saute pas au regard
			local dt = 1 / 60
			local next = FlashlightBeam.advance(s, dt)
			local expected = angle(shown, target) * dt / FlashlightBeam.INTERP_TIME
			T.expectNear(angle(shown, next), expected, 1e-3, "continu")
		end)

		T.it("rotation régulière reçue à 15 Hz : faisceau affiché à chaque image sans à-coup", function()
			-- Regard qui tourne à 180°/s, reçu toutes les 1/15 s ; affichage à 60 images/s
			local speed = math.rad(180)
			local dt = 1 / 60
			local s = FlashlightBeam.newSmoother(Vector3.new(0, 0, -1))
			local previous = s.current
			local steps = {}
			for frame = 1, 120 do
				local t = frame * dt
				if frame % 4 == 0 then
					FlashlightBeam.retarget(s, (CFrame.Angles(0, speed * t, 0)).LookVector)
				end
				local v = FlashlightBeam.advance(s, dt)
				if frame > 20 then
					table.insert(steps, angle(previous, v))
				end
				previous = v
			end
			local maxStep = 0
			for _, a in steps do
				maxStep = math.max(maxStep, a)
			end
			-- 3° par image en moyenne ; sans interpolation, 12° d'un coup puis rien pendant 3 images
			T.expect(maxStep < 6, "plus grand pas par image : " .. maxStep)
		end)

		T.it("un regard identique, relu à chaque image, ne relance pas l'interpolation", function()
			-- Direction quelconque (pas un axe) : sa version normalisée peut différer dans les derniers bits
			for _, look in { Vector3.new(1, 0, 0), Vector3.new(0.6, 0.1, -0.79).Unit, Vector3.new(0.3, -0.7, 0.2) } do
				local s = FlashlightBeam.newSmoother(Vector3.new(0, 0, -1))
				for _ = 1, 6 do
					FlashlightBeam.retarget(s, look)
					FlashlightBeam.advance(s, 1 / 60)
				end
				T.expectNear(s.elapsed, 0.1, 1e-9, "arrivé en INTERP_TIME")
				T.expect(angle(s.current, look) < 1e-3, "sur le regard")
			end
		end)
	end)
end
