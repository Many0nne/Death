-- Soudures du corps de la Mort (#101) : une soudure sans pièce porteuse (perdue par `rojo serve`) est reliée à la
-- racine ; les soudures intactes ne bougent pas.
return function(T, Loader)
	local loader = Loader.new()
	local DeathWelds = loader:require("src/shared/DeathWelds")

	-- Cette méthode permet de construire un corps minimal (racine, main, maillage soudé) lorsqu'un test démarre ;
	-- `lost` retire la pièce porteuse de la soudure du maillage.
	local function body(lost: boolean)
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Parent = model
		local hand = Instance.new("Part")
		hand.Name = "RightHand"
		hand.Parent = model
		local mesh = Instance.new("MeshPart")
		mesh.Name = "Hands"
		mesh.Parent = model
		local weld = Instance.new("WeldConstraint")
		if not lost then
			weld.Part0 = root
		end
		weld.Part1 = mesh
		weld.Parent = mesh
		local blade = Instance.new("Part")
		blade.Name = "Blade"
		blade.Parent = model
		local scythe = Instance.new("WeldConstraint")
		scythe.Part0 = hand
		scythe.Part1 = blade
		scythe.Parent = blade
		return model, root, weld, scythe, hand
	end

	T.describe("DeathWelds.repair", function()
		T.it("relie à la racine une soudure sans pièce porteuse", function()
			local model, root, weld = body(true)
			T.expectEqual(DeathWelds.repair(model), 1)
			T.expect(weld.Part0 == root, "Part0 doit être la racine")
		end)

		T.it("ne touche pas aux soudures intactes (faux soudée à la main)", function()
			local model, root, weld, scythe, hand = body(false)
			T.expectEqual(DeathWelds.repair(model), 0)
			T.expect(weld.Part0 == root, "soudure du maillage inchangée")
			T.expect(scythe.Part0 == hand, "soudure de la faux inchangée")
		end)

		T.it("sans racine, ne fait rien", function()
			local model, root, weld = body(true)
			root:Destroy()
			T.expectEqual(DeathWelds.repair(model), 0)
			T.expect(weld.Part0 == nil, "rien à relier sans racine")
		end)
	end)
end
