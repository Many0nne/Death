-- Gaze du voile de la Mort en première personne (#142), dessinée par Client.DeathViewmodel : la Mort voilée voit à
-- travers le voile de sa tête. Une interface locale (ScreenGui sous le HUD) couvre l'écran d'une gaze : teinte sombre,
-- trame qui se répète (fils et jours), plis étirés (plus épais aux bords et en haut). Elle est découpée en colonnes dont
-- le bas suit l'ourlet (Shared.DeathGauze.hemAt : pointe pincée sous les doigts de la main qui le tient, bord irrégulier
-- ailleurs), plus serrées près de la prise (DeathGauze.columns) ; la trame et les plis restent alignés d'une colonne à
-- l'autre. Itération 3 : plus de frange en brosse ni de bord roulé noir ; le bord s'épaissit un peu (bande dégradée
-- posée sur l'ourlet, encore translucide), quelques fils effilochés courts et épars pendent dessous, et 3 plis partent
-- de la pointe en éventail tant que la main tient le tissu (DeathGauze.folds). La gaze bouge avec la marche (elle
-- sautille), le souffle (elle s'épaissit et s'éclaircit lentement), le regard qui tourne (elle traîne un peu) et se
-- balance après avoir été lâchée. Tout ce qui est en 3D (bras, faux, décor) est derrière elle.
-- Itération 4 : la gaze est épaisse (#169 : un peu moins qu'à l'itération 4 ; Client.DeathSight assombrit la scène au-delà
-- de 5 studs et dessine les halos des lumières juste dessous) ; la trame est plus claire que le fond, pour se lire sur une
-- scène noire. Le bas de chaque colonne s'arrête au plus haut de ses deux bords (jamais sous l'ourlet) et la bande du
-- bord, aussi dense que la gaze à l'ourlet, trace seule la ligne de l'ourlet : plus de marches.
-- Ordre d'affichage : halos (DisplayOrder -2), gaze (-1), HUD et tout le reste (0 et plus). Les pulsations des cœurs
-- (#143) se dessineront dans une interface à 0 ou plus, donc par-dessus la gaze (docs/assets.md).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeathGauze = require(Shared:WaitForChild("DeathGauze"))

-- Textures (tools/blender/veil_gauze.py, assets/textures/death/veil_*.png, envoyées par Open Cloud, docs/assets.md)
local TEXTURE = table.freeze({
	weave = "rbxassetid://112650272428871",
	folds = "rbxassetid://116888791796769",
})
-- Teinte du tissu (presque noir, un peu violet : la couleur de la cape), du fond de la gaze (un peu plus clair : les
-- plis s'y lisent en creux) et des fils (plus clairs encore : la trame se lit sur une scène noire), et transparences de
-- base : fond uni, trame, plis
-- (itération 2, réglé dans Studio : à 0,6 / 0,3 / 0,1, la trame faisait une grille nette et la vue était trop sombre
-- pour chasser ; itération 4 : la Mort voilée ne voit presque rien, voulu)
local COLOR = Color3.fromRGB(10, 9, 14)
local SHEET_COLOR = Color3.fromRGB(20, 17, 27)
local THREAD_COLOR = Color3.fromRGB(58, 52, 72)
-- (itération 4, réglé dans Studio : à 0,3, un mur à 3 studs ne se voyait plus du tout ; #169 : à 0,42, la Mort ne
-- voyait vraiment plus rien, retour de l'utilisateur ; l'itération 3 était à 0,72)
local LOOK = table.freeze({ tint = 0.56, weave = 0.6, folds = 0.25 })
-- Taille d'un carreau de trame (pixels : 16 fils, un fil tous les 7 pixels ; plus gros, elle faisait une grille)
local TILE = 112
-- Bord épaissi (itération 3) : hauteur de la bande (part de la hauteur de l'écran) et transparence de la bande au bord
-- de l'ourlet (elle s'efface vers le haut dans la gaze) : plus dense, encore translucide, pas une ligne noire
-- ; part de la bande qui déborde sous l'ourlet
-- (itération 4 : au bord, aussi dense que la gaze, elle cache le bas en escalier des colonnes)
-- ; part dense de la bande (au-dessus de l'ourlet) qui suffit à cacher un coin de colonne
local EDGE = table.freeze({ height = 0.05, edge = 0.42, middle = 0.78, below = 0.12, dense = 0.45 })
-- Fils effilochés sous l'ourlet : place dans le tissu (part de sa largeur), longueur (part de la hauteur de l'écran,
-- 1,5 % au plus) et inclinaison (degrés) ; épais de 2 pixels, transparence au départ
local THREADS = table.freeze({
	{ u = 0.07, length = 0.011, tilt = 8 },
	{ u = 0.16, length = 0.007, tilt = -12 },
	{ u = 0.29, length = 0.014, tilt = 4 },
	{ u = 0.41, length = 0.006, tilt = -6 },
	{ u = 0.53, length = 0.012, tilt = 14 },
	{ u = 0.64, length = 0.009, tilt = -3 },
	{ u = 0.78, length = 0.015, tilt = -10 },
	{ u = 0.91, length = 0.008, tilt = 9 },
})
local THREAD = table.freeze({ width = 2, transparency = 0.5 })
-- Plis en éventail depuis la pointe : creux sombre large, cœur du creux superposé (un profil adouci), reflet pâle à
-- côté (largeurs et décalage en pixels, opacité à pleine force)
-- (réglé dans Studio : des arêtes de 2 et 3 pixels se lisaient comme des fils tendus en étoile, pas comme des plis)
local FOLD = table.freeze({
	shadow = table.freeze({ width = 40, opacity = 0.16, offset = 0, color = COLOR }),
	crease = table.freeze({ width = 14, opacity = 0.16, offset = 0, color = COLOR }),
	light = table.freeze({ width = 12, opacity = 0.08, offset = 20, color = Color3.fromRGB(122, 110, 150) }),
})
-- Colonnes (découpage de l'ourlet), marge de la gaze de chaque côté de l'écran (part de la largeur : elle peut se
-- balancer sans montrer son bord), hauteur de la gaze au-dessus de l'ourlet des doigts et en dessous (part de la
-- hauteur de l'écran : les côtés qui pendent plus bas, DeathGauze.SAG, restent couverts)
-- (réglé dans Studio : à 80 colonnes, le bord irrégulier faisait des marches de 4 pixels ; à 200, la gaze coûtait 3 ms
-- par image pendant le geste)
local COLUMNS = 128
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

-- `last` : dernières valeurs écrites (pixels, transparence arrondie), pour n'écrire que ce qui change
export type Column = { clip: Frame, sheet: Frame, folds: ImageLabel, edge: Frame, last: { [string]: number } }
export type FoldLines = { shadow: Frame, crease: Frame, light: Frame }
export type View = {
	gui: ScreenGui,
	columns: { Column },
	threads: { Frame },
	folds: { FoldLines },
	shown: boolean,
	collapsed: boolean,
	size: Vector2?,
}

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

-- Cette méthode permet de créer un trait plein dégradé sur sa longueur (bas : `bottom`, haut : `top`, transparences)
-- lorsque la gaze est construite : bande du bord, fil effiloché ou pli.
local function streak(name: string, color: Color3, top: number, bottom: number, z: number, parent: Instance): Frame
	local f = frame(name, parent)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 0
	f.ZIndex = z
	f.Visible = false
	local gradient = Instance.new("UIGradient")
	-- 90° : le dégradé va du haut (0) vers le bas (1) du cadre, tourné avec lui
	gradient.Rotation = 90
	gradient.Transparency = NumberSequence.new(top, bottom)
	gradient.Parent = f
	return f
end

-- Cette méthode permet de construire la gaze dans l'interface du joueur lorsque le viewmodel est monté (cachée).
function DeathGauzeView.new(playerGui: Instance): View
	local gui = Instance.new("ScreenGui")
	gui.Name = "DeathGauze"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- sous tout le reste de l'interface (HUD et bandeaux à 0, constaté dans Studio : à 5, la gaze couvrait le HUD)
	gui.DisplayOrder = -1
	gui.Enabled = false
	local columns = {}
	for k = 1, COLUMNS do
		-- la colonne coupe la gaze à l'ourlet : sa place et sa hauteur suivent l'ourlet (tailles en pixels, posées au
		-- rendu : une échelle relative à une colonne de hauteur variable décalerait la trame)
		local clip = frame("Column" .. k, gui)
		clip.ClipsDescendants = true
		-- la gaze entière, décalée pour que trame et plis tombent au même endroit dans toutes les colonnes
		local sheet = frame("Sheet", clip)
		sheet.BackgroundColor3 = SHEET_COLOR
		sheet.BackgroundTransparency = LOOK.tint
		local weave = image("Weave", TEXTURE.weave, LOOK.weave, sheet)
		weave.ImageColor3 = THREAD_COLOR
		weave.ScaleType = Enum.ScaleType.Tile
		weave.TileSize = UDim2.fromOffset(TILE, TILE)
		weave.Size = UDim2.fromScale(1, 1)
		local folds = image("Folds", TEXTURE.folds, LOOK.folds, sheet)
		folds.ScaleType = Enum.ScaleType.Stretch
		folds.Size = UDim2.fromScale(1, 1)
		-- bord épaissi de la colonne, incliné comme l'ourlet, posé dessus (son bas sur la ligne de l'ourlet)
		local edge = streak("Edge" .. k, COLOR, 1, EDGE.edge, 3, gui)
		-- placé par son centre : Roblox tourne un élément autour de son centre, pas de son AnchorPoint
		edge.AnchorPoint = Vector2.new(0.5, 0.5)
		local gradient = edge:FindFirstChildOfClass("UIGradient") :: UIGradient
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.55, EDGE.middle),
			NumberSequenceKeypoint.new(1, EDGE.edge),
		})
		table.insert(columns, { clip = clip, sheet = sheet, folds = folds, edge = edge, last = {} })
	end
	-- fils effilochés : ils pendent sous l'ourlet et s'effacent vers leur bout
	local threads = {}
	for k in THREADS do
		local thread = streak("Thread" .. k, COLOR, THREAD.transparency, 1, 3, gui)
		thread.AnchorPoint = Vector2.new(0.5, 0.5)
		table.insert(threads, thread)
	end
	-- plis en éventail : forts à la pointe (bas du cadre), effacés à leur bout
	local folds = {}
	for k in DeathGauze.FOLDS do
		local lines = {}
		for _, layer in { "shadow", "crease", "light" } do
			local line = streak("Fold" .. k .. layer, FOLD[layer].color, 1, 0, 2, gui)
			line.AnchorPoint = Vector2.new(0.5, 0.5)
			-- le pli est le plus marqué un peu au-dessus de la pointe, pâle à la pointe même (réglé dans Studio : forts à
			-- la pointe, les trois plis et les fronces y faisaient une tache sombre au-dessus des doigts)
			local gradient = line:FindFirstChildOfClass("UIGradient") :: UIGradient
			gradient.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.65, 0),
				NumberSequenceKeypoint.new(1, 0.75),
			})
			lines[layer] = line
		end
		table.insert(folds, lines :: any)
	end
	gui.Parent = playerGui
	return {
		gui = gui,
		columns = columns,
		threads = threads,
		folds = folds,
		shown = false,
		collapsed = false,
		size = nil,
	}
end

-- Cette méthode permet d'afficher ou de cacher la gaze lorsque la Mort entre en première personne ou en sort, ou que
-- la gaze sort du cadre (révélée).
function DeathGauzeView.show(view: View, visible: boolean)
	if view.shown ~= visible then
		view.shown = visible
		view.gui.Enabled = visible
	end
end

-- Cette méthode permet de poser un pli (ou de le cacher) lorsque l'image est rendue : depuis `origin` (pixels), tourné
-- de `angle` degrés depuis la verticale, `length` pixels, force `strength` (0 à 1).
local function placeFold(lines: FoldLines, origin: Vector2?, angle: number, length: number, strength: number)
	for layer, line in lines :: any do
		local style = FOLD[layer]
		if not origin or strength <= 0.01 then
			line.Visible = false
		else
			-- centre du pli : à mi-longueur depuis la pointe, dans sa direction (le haut tourné de `angle` dans le sens
			-- horaire : Roblox tourne l'élément autour de son centre, revue de code) ; le reflet est décalé de côté,
			-- perpendiculairement au pli
			local a = math.rad(angle)
			local along = Vector2.new(math.sin(a), -math.cos(a)) * (length / 2)
			local side = Vector2.new(math.cos(a), math.sin(a)) * style.offset
			local center = origin + along + side
			line.Visible = true
			line.Position = UDim2.fromOffset(center.X, center.Y)
			line.Size = UDim2.fromOffset(style.width, length)
			line.Rotation = angle
			line.BackgroundTransparency = 1 - style.opacity * strength
		end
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
	if w <= 0 or h <= 0 then
		-- interface pas encore mesurée (première image après l'avoir montrée)
		return
	end
	if view.size ~= size then
		-- écran redimensionné : gaze à la largeur de l'écran plus ses marges
		view.size = size
		for _, c in view.columns do
			c.sheet.Size = UDim2.fromOffset(w * (1 + 2 * MARGIN), h * (SHEET + BELOW))
		end
	end
	local m = MOTION
	local bob = m.bob * moving * math.sin(m.stride * t)
	-- décalage de la gaze, borné à sa marge : sur un écran étroit, dérive, balancement et traîne cumulés ouvraient une
	-- bande sans gaze au bord (revue de code)
	local margin = MARGIN * w - 2
	local shift = m.drift * math.sin(m.driftSpeed * t) + m.settle * state.settle + m.lag * sway.X
	local dx = math.clamp(shift, -margin, margin) - MARGIN * w
	local breath = m.breath * math.sin(2 * math.pi * t / m.breathPeriod)
	local foldsX = m.folds * math.sin(0.6 * t + 0.4)
	local sheetY = h * (state.hem - SHEET) + bob
	local tint = math.clamp(LOOK.tint - breath, 0, 1)
	if DeathGauze.resting(state) then
		-- voilée au repos : l'ourlet est sous l'écran, une seule colonne couvre tout (le reste est caché une fois ; mesuré
		-- dans Studio : poser chaque image des centaines de colonnes coûtait plusieurs millisecondes)
		if not view.collapsed then
			view.collapsed = true
			for k, c in view.columns do
				c.clip.Visible = k == 1
				c.edge.Visible = false
			end
			for _, thread in view.threads do
				thread.Visible = false
			end
			view.columns[1].clip.Position = UDim2.fromOffset(0, 0)
		end
		local c = view.columns[1]
		c.clip.Size = UDim2.fromOffset(w, h)
		c.sheet.Position = UDim2.fromOffset(dx, sheetY)
		c.sheet.BackgroundTransparency = tint
		c.folds.Position = UDim2.fromOffset(foldsX, 0)
		for _, lines in view.folds do
			placeFold(lines, nil, 0, 0, 0)
		end
		return
	end
	if view.collapsed then
		view.collapsed = false
		for _, c in view.columns do
			c.clip.Visible = true
			-- la colonne 1 a été posée sans mémoire : tout réécrire
			table.clear(c.last)
		end
	end
	local bounds = DeathGauze.columns(state, COLUMNS)
	-- bas de l'écran plus la bande du bord : en dessous, rien du bord ne se voit
	local hidden = h * (1 + EDGE.height)
	-- hauteur couverte par la partie dense de la bande au-dessus de l'ourlet (pixels)
	local cover = EDGE.height * h * (1 - EDGE.below) * EDGE.dense
	-- valeurs communes arrondies (pixels, transparence au 1/200) : une propriété n'est écrite que si elle change
	-- (mesuré dans Studio : à chaque image, les écritures des colonnes faisaient l'essentiel du coût de la gaze)
	local sy = math.round(sheetY)
	local fx = math.round(foldsX)
	local x1 = math.floor(bounds[1] * w)
	local y1 = h * DeathGauze.hemAt(state, x1 / w) + bob
	for k, c in view.columns do
		-- le bord droit d'une colonne est le bord gauche de la suivante : l'ourlet n'y est calculé qu'une fois
		local x0, y0 = x1, y1
		x1 = math.floor(bounds[k + 1] * w)
		y1 = h * DeathGauze.hemAt(state, x1 / w) + bob
		local last = c.last
		-- la colonne s'arrête au plus haut de ses deux bords, jamais sous l'ourlet : le coin manquant est sous la bande du
		-- bord, qui trace seule la ligne (itération 3 : arrêtée au milieu, la moitié de la marche dépassait sous la ligne,
		-- en escalier sur la partie gauche, où les colonnes sont larges) ; sur une marche plus haute que la partie dense de
		-- la bande, elle descend d'autant (revue de code : on aurait vu à travers un coin au-dessus de l'ourlet)
		if last.x0 ~= x0 then
			last.x0 = x0
			c.clip.Position = UDim2.fromOffset(x0, 0)
		end
		local top = math.max(math.min(y0, y1), math.max(y0, y1) - cover)
		local cw, ch = x1 - x0, math.max(math.floor(top), 0)
		if last.cw ~= cw or last.ch ~= ch then
			last.cw, last.ch = cw, ch
			c.clip.Size = UDim2.fromOffset(cw, ch)
		end
		-- trame et plis : même place à l'écran dans toutes les colonnes, la gaze descend avec l'ourlet sous les doigts
		local sx = math.round(dx) - x0
		if last.sx ~= sx or last.sy ~= sy then
			last.sx, last.sy = sx, sy
			c.sheet.Position = UDim2.fromOffset(sx, sy)
		end
		local x = (x0 + x1) / 2 / w
		local tr = math.round(math.clamp(tint - GATHER * DeathGauze.gatherAt(state, x), 0, 1) * 200) / 200
		if last.tr ~= tr then
			last.tr = tr
			c.sheet.BackgroundTransparency = tr
		end
		if last.fx ~= fx then
			last.fx = fx
			c.folds.Position = UDim2.fromOffset(fx, 0)
		end
		-- bande du bord de (x0, y0) à (x1, y1), un pixel de plus de chaque côté (pas de jour entre deux bandes)
		local shown = x1 > x0 and math.max(y0, y1) > 0 and math.min(y0, y1) < hidden
		if c.edge.Visible ~= shown then
			c.edge.Visible = shown
		end
		if shown then
			-- centre de la bande : au milieu du segment, remonté le long de la normale tournée vers le tissu, son bas un
			-- peu sous l'ourlet (EDGE.below) : il couvre les demi-coins des colonnes, même là où l'ourlet est raide
			-- (réglé dans Studio : posée pile sur l'ourlet, les flancs de la pointe montraient des marches)
			local angle = math.atan2(y1 - y0, x1 - x0)
			local half = EDGE.height * h * (0.5 - EDGE.below)
			local ex = math.round((x0 + x1) / 2 + math.sin(angle) * half)
			local ey = math.round((y0 + y1) / 2 - math.cos(angle) * half)
			local el = math.round(math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)) + 2
			local er = math.round(math.deg(angle) * 2) / 2
			if last.ex ~= ex or last.ey ~= ey then
				last.ex, last.ey = ex, ey
				c.edge.Position = UDim2.fromOffset(ex, ey)
			end
			if last.el ~= el or last.eh ~= h then
				last.el, last.eh = el, h
				c.edge.Size = UDim2.fromOffset(el, EDGE.height * h)
			end
			if last.er ~= er then
				last.er = er
				c.edge.Rotation = er
			end
		end
	end
	-- fils effilochés : accrochés au tissu (ils glissent avec la trame), sous l'ourlet de leur abscisse
	local cloth = w * (1 + 2 * MARGIN)
	for k, thread in view.threads do
		local spec = THREADS[k]
		local tx = spec.u * cloth + dx
		local ty = h * DeathGauze.hemAt(state, tx / w) + bob
		thread.Visible = tx > 0 and tx < w and ty > 0 and ty < h
		-- centre du fil : à mi-longueur sous l'ourlet, penché de `tilt` (accroché par son haut)
		local length = spec.length * h
		local a = math.rad(spec.tilt)
		thread.Position = UDim2.fromOffset(tx - math.sin(a) * length / 2, ty - 1 + math.cos(a) * length / 2)
		thread.Size = UDim2.fromOffset(THREAD.width, length)
		thread.Rotation = spec.tilt
	end
	-- plis en éventail depuis la pointe, tant que la main tient le tissu
	local folds = DeathGauze.folds(state)
	for k, lines in view.folds do
		local fold = folds[k]
		if fold then
			local origin = Vector2.new(fold.origin.X * w, fold.origin.Y * h + bob)
			placeFold(lines, origin, fold.angle, fold.length * h, fold.strength)
		else
			placeFold(lines, nil, 0, 0, 0)
		end
	end
end

-- Cette méthode permet de retirer la gaze lorsque le viewmodel est démonté.
function DeathGauzeView.destroy(view: View)
	view.gui:Destroy()
end

return DeathGauzeView
