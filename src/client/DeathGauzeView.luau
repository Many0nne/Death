-- Gaze du voile de la Mort en première personne (#142, itération 2), dessinée par Client.DeathViewmodel : la Mort voilée
-- voit à travers le voile de sa tête. Une interface locale (ScreenGui sous le HUD) couvre l'écran d'une gaze : teinte
-- sombre, trame qui se répète (fils et jours), plis étirés (plus épais aux bords et en haut), ourlet effiloché. Elle
-- est découpée en colonnes dont le bas suit l'ourlet (Shared.DeathGauze.hemAt : pincé sous les doigts de la main qui le
-- tient, côtés plus bas ou plus hauts) ; la trame et les plis restent alignés d'une colonne à l'autre. La gaze bouge
-- avec la marche (elle sautille), le souffle (elle s'épaissit et s'éclaircit lentement), le regard qui tourne (elle
-- traîne un peu) et se balance après avoir été lâchée. Tout ce qui est en 3D (bras, faux, décor) est derrière elle :
-- les doigts qui tiennent l'ourlet passent derrière le tissu, la paume devant.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathGauze = require(Shared:WaitForChild("DeathGauze"))

-- Textures (tools/blender/veil_gauze.py, assets/textures/death/veil_*.png, envoyées par Open Cloud, docs/assets.md)
local TEXTURE = table.freeze({
	weave = "rbxassetid://0",
	folds = "rbxassetid://0",
	hem = "rbxassetid://0",
})
-- Teinte du tissu (presque noir, un peu violet : la couleur de la cape) et transparences de base : fond uni, trame,
-- plis, ourlet
local COLOR = Color3.fromRGB(10, 9, 14)
local LOOK = table.freeze({ tint = 0.6, weave = 0.3, folds = 0.1, hem = 0.05 })
-- Taille d'un carreau de trame (pixels : environ 16 fils, un fil tous les 10 pixels) et de l'ourlet (hauteur, pixels ;
-- part de cette hauteur occupée par le bord roulé, le reste : effilochures sous le bord), largeur d'un motif d'ourlet
local TILE = 160
local HEM_HEIGHT = 46
local HEM_BAND = 0.38
local HEM_TILE = 420
-- Colonnes (découpage de l'ourlet), marge de la gaze de chaque côté de l'écran (part de la largeur : elle peut se
-- balancer sans montrer son bord), hauteur de la gaze (part de la hauteur de l'écran, au-dessus de l'ourlet)
local COLUMNS = 64
local MARGIN = 0.06
local SHEET = 1.35
local BELOW = 0.5
-- Mouvements (pixels, secondes) : sautillement de la marche (amplitude, pulsation), dérive lente, souffle (variation de
-- la teinte, période), traîne du regard (pixels par stud du balancement des bras), balancement après le lâcher
local MOTION = table.freeze({
	bob = 5,
	stride = 9.5,
	drift = 6,
	driftSpeed = 0.9,
	breath = 0.035,
	breathPeriod = 4.2,
	lag = 650,
	settle = 26,
	folds = 10,
})
-- Fronces sous les doigts : la teinte s'épaissit d'autant au plus près de la prise
local GATHER = 0.25

export type Column = { clip: Frame, sheet: Frame, folds: ImageLabel, hemClip: Frame, hem: ImageLabel }
export type View = { gui: ScreenGui, columns: { Column }, shown: boolean, size: Vector2? }

local DeathGauzeView = {}

-- Cette méthode permet de créer un cadre vide (sans fond ni bord) lorsque la gaze est construite.
local function frame(name: string, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

-- Cette méthode permet de créer une image de la gaze (couleur du tissu) lorsque la gaze est construite.
local function image(name: string, texture: string, transparency: number, parent: Instance): ImageLabel
	local label = Instance.new("ImageLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Image = texture
	label.ImageColor3 = COLOR
	label.ImageTransparency = transparency
	label.Parent = parent
	return label
end

-- Cette méthode permet de construire la gaze dans l'interface du joueur lorsque le viewmodel est monté (cachée).
function DeathGauzeView.new(playerGui: Instance): View
	local gui = Instance.new("ScreenGui")
	gui.Name = "DeathGauze"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	-- sous le HUD (10) et le panneau de debug (50)
	gui.DisplayOrder = 5
	gui.Enabled = false
	local columns = {}
	for k = 1, COLUMNS do
		-- la colonne coupe la gaze à l'ourlet : sa hauteur suit l'ourlet de son abscisse (tailles en pixels, posées au
		-- rendu : une échelle relative à une colonne de hauteur variable décalerait la trame)
		local clip = frame("Column" .. k, gui)
		clip.ClipsDescendants = true
		-- la gaze entière, décalée pour que trame et plis tombent au même endroit dans toutes les colonnes
		local sheet = frame("Sheet", clip)
		sheet.BackgroundColor3 = COLOR
		sheet.BackgroundTransparency = LOOK.tint
		local weave = image("Weave", TEXTURE.weave, LOOK.weave, sheet)
		weave.ScaleType = Enum.ScaleType.Tile
		weave.TileSize = UDim2.fromOffset(TILE, TILE)
		weave.Size = UDim2.fromScale(1, 1)
		local folds = image("Folds", TEXTURE.folds, LOOK.folds, sheet)
		folds.ScaleType = Enum.ScaleType.Stretch
		folds.Size = UDim2.fromScale(1, 1)
		-- l'ourlet pend sous la colonne coupée : dans son propre cadre, de la hauteur de l'écran
		local hemClip = frame("HemColumn" .. k, gui)
		hemClip.ClipsDescendants = true
		local hem = image("Hem", TEXTURE.hem, LOOK.hem, hemClip)
		hem.ScaleType = Enum.ScaleType.Tile
		hem.TileSize = UDim2.new(0, HEM_TILE, 1, 0)
		table.insert(columns, { clip = clip, sheet = sheet, folds = folds, hemClip = hemClip, hem = hem })
	end
	gui.Parent = playerGui
	return { gui = gui, columns = columns, shown = false, size = nil }
end

-- Cette méthode permet d'afficher ou de cacher la gaze lorsque la Mort entre en première personne ou en sort, ou que
-- la gaze sort du cadre (révélée).
function DeathGauzeView.show(view: View, visible: boolean)
	if view.shown ~= visible then
		view.shown = visible
		view.gui.Enabled = visible
	end
end

-- Cette méthode permet de poser la gaze lorsque l'image est rendue : ourlet de chaque colonne (`state`,
-- Shared.DeathGauze.frame), sautillement de la marche (`moving` 0 à 1), traîne du regard (`sway`, balancement des
-- bras du viewmodel), souffle et dérive (`t`, secondes).
function DeathGauzeView.render(view: View, state: DeathGauze.Frame, t: number, moving: number, sway: Vector3)
	local visible = DeathGauze.visible(state)
	DeathGauzeView.show(view, visible)
	if not visible then
		return
	end
	local size = view.gui.AbsoluteSize
	local w, h = size.X, size.Y
	if view.size ~= size then
		-- écran redimensionné : colonnes jointives au pixel près, gaze et ourlet à la largeur de l'écran plus ses marges
		view.size = size
		for k, c in view.columns do
			local x0 = math.floor((k - 1) * w / COLUMNS)
			local x1 = math.floor(k * w / COLUMNS)
			c.clip.Position = UDim2.fromOffset(x0, 0)
			c.hemClip.Position = UDim2.fromOffset(x0, 0)
			c.hemClip.Size = UDim2.fromOffset(x1 - x0, h)
			-- la gaze descend encore sous l'ourlet des doigts : les côtés qui pendent plus bas (DeathGauze.SAG) restent
			-- couverts
			c.sheet.Size = UDim2.fromOffset(w * (1 + 2 * MARGIN), h * (SHEET + BELOW))
			c.hem.Size = UDim2.fromOffset(w * (1 + 2 * MARGIN), HEM_HEIGHT)
		end
	end
	local m = MOTION
	local bob = m.bob * moving * math.sin(m.stride * t)
	local dx = m.drift * math.sin(m.driftSpeed * t) + m.settle * state.settle + m.lag * sway.X - MARGIN * w
	local breath = m.breath * math.sin(2 * math.pi * t / m.breathPeriod)
	local foldsX = m.folds * math.sin(0.6 * t + 0.4)
	for k, c in view.columns do
		local x0 = math.floor((k - 1) * w / COLUMNS)
		local x1 = math.floor(k * w / COLUMNS)
		local x = (x0 + x1) / 2 / w
		local hem = DeathGauze.hemAt(state, x)
		c.clip.Size = UDim2.fromOffset(x1 - x0, math.max(h * hem + bob, 0))
		-- trame et plis : même place à l'écran dans toutes les colonnes, la gaze descend avec l'ourlet sous les doigts
		c.sheet.Position = UDim2.fromOffset(dx - x0, h * (state.hem - SHEET) + bob)
		c.sheet.BackgroundTransparency = math.clamp(LOOK.tint - breath - GATHER * DeathGauze.gatherAt(state, x), 0, 1)
		c.folds.Position = UDim2.fromOffset(foldsX, 0)
		c.hem.Position = UDim2.fromOffset(dx - x0, h * hem + bob - HEM_HEIGHT * HEM_BAND)
	end
end

-- Cette méthode permet de retirer la gaze lorsque le viewmodel est démonté.
function DeathGauzeView.destroy(view: View)
	view.gui:Destroy()
end

return DeathGauzeView
