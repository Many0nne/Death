-- Disposition des panneaux du HUD qui bordent l'écran, en points d'interface : panneau du rôle en bas à droite (voilée /
-- révélée, souffle, pièges armés de la Mort ; batterie du mortel), liste des mortels en haut à gauche. Partagée par
-- Client.Hud, qui les construit, et par les contrôles de cadrage du viewmodel (Shared.DeathViewmodelPose, tests Lune),
-- qui doivent les laisser dégagés.
local HudLayout = {}

HudLayout.ROLE_PANEL = table.freeze({
	margin = 12, -- écart aux bords droit et bas de l'écran
	width = 330,
	padding = 6, -- marge intérieure haute et basse (10 à gauche et à droite)
	spacing = 2, -- écart entre deux lignes
	lineExtra = 6, -- hauteur d'une ligne : taille du texte + lineExtra
})

-- Tailles de texte des lignes du panneau de la Mort, dans l'ordre (voilée / révélée, souffle, pièges armés)
HudLayout.DEATH_LINES = table.freeze({ 17, 16, 16 })

-- Liste des mortels, en haut à gauche (sous la barre de Roblox) : écart aux bords gauche et haut, largeur, taille du
-- texte de la ligne du rôle puis de chaque ligne de mortel (mêmes marges intérieures que le panneau du rôle)
HudLayout.ROSTER = table.freeze({
	x = 12,
	y = 10,
	width = 250,
	roleText = 18,
	mortalText = 16,
})

-- Cette méthode permet de donner la hauteur d'un panneau en points lorsque ses lignes sont connues (tailles de texte).
local function panelHeight(lines: { number }): number
	local p = HudLayout.ROLE_PANEL
	local height = 2 * p.padding + p.spacing * math.max(#lines - 1, 0)
	for _, size in lines do
		height += size + p.lineExtra
	end
	return height
end

-- Cette méthode permet de donner le rectangle du panneau du rôle en fraction de l'écran ((0 ; 0) en haut à gauche)
-- lorsque le cadrage d'un viewmodel est contrôlé, pour un écran de `viewport` points et les tailles de texte `lines`.
function HudLayout.rolePanel(viewport: Vector2, lines: { number }): (Vector2, Vector2)
	local p = HudLayout.ROLE_PANEL
	local right, bottom = viewport.X - p.margin, viewport.Y - p.margin
	return Vector2.new((right - p.width) / viewport.X, (bottom - panelHeight(lines)) / viewport.Y),
		Vector2.new(right / viewport.X, bottom / viewport.Y)
end

-- Cette méthode permet de donner le rectangle de la liste des mortels en fraction de l'écran lorsque le cadrage d'un
-- viewmodel est contrôlé : écran de `viewport` points, `mortals` lignes de mortels, `inset` points de barre de Roblox
-- en haut (l'interface commence dessous).
function HudLayout.rosterPanel(viewport: Vector2, mortals: number, inset: number): (Vector2, Vector2)
	local r = HudLayout.ROSTER
	local lines = { r.roleText }
	for _ = 1, mortals do
		table.insert(lines, r.mortalText)
	end
	local top = inset + r.y
	return Vector2.new(r.x / viewport.X, top / viewport.Y),
		Vector2.new((r.x + r.width) / viewport.X, (top + panelHeight(lines)) / viewport.Y)
end

return HudLayout
