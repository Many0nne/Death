-- Soudures du corps de la Mort (#101) : `rojo serve` perd la pièce porteuse (`Part0`) des soudures des maillages
-- skinnés (robe, lanières, mains, manches : constaté dans Studio après synchronisation, alors que le .rbxm et
-- `rojo build` sont justes). Sans soudure, ces pièces non ancrées tombent hors du monde dès que le corps entre en jeu.
-- Le manifeste soude toutes les pièces skinnées à la racine (tools/models/death.manifest.json, `studio.weldTo`) :
-- une soudure dont la pièce porteuse manque est reliée à la racine du corps, au moment de le revêtir.
local DeathWelds = {}

-- Cette méthode permet de relier à la racine du corps chaque soudure sans pièce porteuse lorsqu'un clone du modèle de
-- la Mort va entrer en jeu (joueur ou faux joueur) ; renvoie le nombre de soudures reliées (0 si rien ne manquait).
function DeathWelds.repair(body: Instance): number
	local root = body:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return 0
	end
	local count = 0
	for _, d in body:GetDescendants() do
		if d:IsA("WeldConstraint") and d.Part0 == nil and d.Part1 ~= nil and d.Part1 ~= root then
			d.Part0 = root
			count += 1
		end
	end
	return count
end

return DeathWelds
