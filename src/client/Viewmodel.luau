-- Montage d'un viewmodel (#74) : un modèle local collé à la caméra, visible du seul joueur local, découpé en groupes
-- qui suivent chacun une pose (espace caméra, Shared.ViewmodelMotion). Générique : la Mort y monte ses mains et sa
-- faux (Client.DeathViewmodel), la lampe torche des mortels (#67) y montera la sienne.
-- Un groupe mène des pièces, posées une à une à chaque image (workspace:BulkMoveTo), ancrées et inertes (ni collision,
-- ni rayon, ni contact, ni ombre portée). Un maillage skinné rangé dans un Model qui n'a pas ses os y est rigide (un
-- maillage skinné ne cherche ses os que dans son Model le plus proche, #101) ; il se pose comme une pièce.
-- Des pièces libres (manches d'ombre de la Mort) peuvent s'y ajouter : posées et dimensionnées à chaque image en
-- espace caméra, dans un modèle à part, hors du voile, avec leur propre transparence selon la lumière.
local ViewmodelMotion =
	require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("ViewmodelMotion"))

local Viewmodel = {}
Viewmodel.__index = Viewmodel

export type Group = {
	anchor: CFrame, -- repère de l'ancre au repos (modèle d'origine) : la pose du groupe le mène
	parts: { BasePart },
}

-- Pose d'une pièce libre (espace caméra) et sa taille
export type Loose = { frame: CFrame, size: Vector3 }

-- Cette méthode permet de retirer d'un modèle ce qui n'a pas sa place dans un viewmodel lorsqu'il est monté :
-- Humanoid, scripts, soudures et articulations (les pièces sont placées une à une), sons.
local function strip(model: Model)
	for _, d in model:GetDescendants() do
		if
			d:IsA("Humanoid")
			or d:IsA("BaseScript")
			or d:IsA("JointInstance")
			or d:IsA("WeldConstraint")
			or d:IsA("NoCollisionConstraint")
			or d:IsA("Sound")
		then
			d:Destroy()
		end
	end
end

-- Cette méthode permet de rendre une pièce inerte lorsqu'elle entre dans un viewmodel : ancrée, sans collision, ni
-- rayon, ni contact, ni ombre portée.
local function inert(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
end

-- Cette méthode permet de monter un viewmodel lorsque son modèle est prêt (un clone dédié, qu'il garde) : pièces
-- relevées au repos et rendues inertes, voile (Highlight) posé, pièces libres (`loose`) rangées à part ; rien
-- d'affiché avant `show`.
function Viewmodel.new(model: Model, groups: { [string]: Group }, loose: { BasePart }?)
	strip(model)
	local self = setmetatable({}, Viewmodel)
	self.model = model
	self.parts = {} :: { BasePart }
	self.entries = {} :: { { group: string, anchor: CFrame, rest: CFrame } }
	-- transparence d'origine des pièces dessinées (les pièces du rig, invisibles, le restent)
	self.base = {} :: { [BasePart]: number }
	for name, group in groups do
		for _, part in group.parts do
			inert(part)
			table.insert(self.parts, part)
			table.insert(self.entries, { group = name, anchor = group.anchor, rest = part.CFrame })
			if part.Transparency < 1 then
				self.base[part] = part.Transparency
			end
		end
	end
	self.frames = table.create(#self.parts)
	local highlight = Instance.new("Highlight")
	highlight.Name = "ViewmodelVeil"
	highlight.FillColor = Color3.new(0, 0, 0)
	highlight.OutlineTransparency = 1
	highlight.FillTransparency = 1
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Enabled = false
	highlight.Adornee = model
	highlight.Parent = model
	self.highlight = highlight
	-- pièces libres : modèle à part (le voile ne les couvre pas)
	self.loose = loose or {}
	self.looseBase = {} :: { [BasePart]: number }
	self.looseFrames = table.create(#self.loose)
	self.looseModel = Instance.new("Model")
	self.looseModel.Name = model.Name .. "Loose"
	for _, part in self.loose do
		inert(part)
		self.looseBase[part] = part.Transparency
		part.Parent = self.looseModel
	end
	self.shown = false
	return self
end

-- Cette méthode permet d'afficher ou de cacher le viewmodel lorsque le joueur entre dans l'état qui le montre ou en
-- sort (les modèles quittent le monde quand il est caché : rien n'est dessiné ni déplacé).
function Viewmodel:show(visible: boolean)
	if self.shown == visible then
		return
	end
	self.shown = visible
	local parent = if visible then workspace.CurrentCamera else nil
	self.model.Parent = parent
	self.looseModel.Parent = parent
end

-- Cette méthode permet de placer les pièces lorsque l'image est rendue : chaque groupe suit sa pose (espace caméra),
-- un groupe sans pose garde la dernière ; chaque pièce libre prend sa pose et sa taille (`loose`, dans l'ordre).
function Viewmodel:render(camera: CFrame, poses: { [string]: CFrame }, loose: { Loose }?)
	if not self.shown then
		return
	end
	for k, entry in self.entries do
		local pose = poses[entry.group]
		if pose then
			self.frames[k] = ViewmodelMotion.partFrame(camera, pose, entry.anchor, entry.rest)
		elseif not self.frames[k] then
			self.frames[k] = self.parts[k].CFrame
		end
	end
	workspace:BulkMoveTo(self.parts, self.frames, Enum.BulkMoveMode.FireCFrameChanged)
	if loose and #self.loose > 0 then
		for k, part in self.loose do
			local spec = loose[k]
			if spec then
				self.looseFrames[k] = camera * spec.frame
				-- taille changée seulement au-delà d'un centième de stud (la courbe de la manche bouge sans cesse)
				if (part.Size - spec.size).Magnitude > 0.01 then
					part.Size = spec.size
				end
			else
				self.looseFrames[k] = part.CFrame
			end
		end
		workspace:BulkMoveTo(self.loose, self.looseFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- Cette méthode permet de régler l'aspect du viewmodel lorsque la lumière change : transparence ajoutée aux pièces
-- dessinées, transparence du voile noir (1 : pas de voile) et transparence ajoutée aux pièces libres.
function Viewmodel:setLook(transparency: number, fill: number, looseTransparency: number?)
	local extra = looseTransparency or transparency
	local key = transparency * 1e6 + fill * 1e3 + extra
	if self.look == key then
		return
	end
	self.look = key
	for part, base in self.base do
		part.Transparency = base + (1 - base) * transparency
	end
	for part, base in self.looseBase do
		part.Transparency = base + (1 - base) * extra
	end
	self.highlight.Enabled = fill < 1
	self.highlight.FillTransparency = fill
end

-- Cette méthode permet de détruire le viewmodel lorsqu'il ne servira plus (fin de rôle, client arrêté).
function Viewmodel:destroy()
	self.model:Destroy()
	self.looseModel:Destroy()
end

return Viewmodel
