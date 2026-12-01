-- Ombres du corps de la Mort (#86) : l'origine mémorisée survit aux cycles caché / visible.
return function(T, Loader)
	local loader = Loader.new()
	local ShadowMemory = loader:require("src/shared/ShadowMemory")

	-- Cette méthode permet de jouer une pièce à travers cacher, montrer, cacher lorsqu'un test démarre ; renvoie les
	-- trois CastShadow appliqués.
	local function cycle(origin: boolean)
		local memory = {}
		local part = {}
		local applied = {}
		for _, transparency in { 1, 0, 1 } do
			local kept = ShadowMemory.remember(memory, part, origin)
			table.insert(applied, ShadowMemory.resolve(kept, transparency))
		end
		return applied
	end

	T.describe("ShadowMemory", function()
		T.it("rétablit l'ombre d'une pièce qui en projetait", function()
			local applied = cycle(true)
			T.expectEqual(applied[1], false)
			T.expectEqual(applied[2], true)
			T.expectEqual(applied[3], false)
		end)

		T.it("garde sans ombre une pièce d'origine false", function()
			for _, value in cycle(false) do
				T.expectEqual(value, false)
			end
		end)

		T.it("ne relève l'origine qu'une fois (la valeur forcée ne la remplace pas)", function()
			local memory, part = {}, {}
			ShadowMemory.remember(memory, part, true)
			T.expectEqual(ShadowMemory.remember(memory, part, false), true)
		end)
	end)
end
