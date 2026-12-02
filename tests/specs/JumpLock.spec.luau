-- Pas de saut (#170) : tout personnage apparu perd son saut, et le garde perdu si un module le lui rend.
return function(T, Loader)
	local loader = Loader.new()
	local Signal = loader:require("src/shared/Signal")
	local JumpLock = loader:require("src/server/JumpLock")

	-- Cette méthode permet de simuler un Humanoid lorsque le test réécrit son saut (signal à chaque changement).
	local function fakeHumanoid(height: number, power: number)
		local values = { JumpHeight = height, JumpPower = power }
		local signals = { JumpHeight = Signal.new(), JumpPower = Signal.new() }
		local humanoid = {}
		function humanoid.GetPropertyChangedSignal(_, name: string)
			return signals[name]
		end
		function humanoid.IsA(_, class: string)
			return class == "Humanoid"
		end
		return setmetatable(humanoid, {
			__index = values,
			__newindex = function(_, key, value)
				local changed = values[key] ~= value
				values[key] = value
				if changed and signals[key] then
					signals[key]:Fire()
				end
			end,
		})
	end

	-- Cette méthode permet de simuler un personnage lorsque son Humanoid est là ou arrive après lui.
	local function fakeCharacter(humanoid)
		local character = { ChildAdded = Signal.new(), humanoid = humanoid }
		function character.FindFirstChildOfClass(self)
			return self.humanoid
		end
		return character
	end

	T.describe("JumpLock", function()
		T.it("coupe le saut et le garde coupé quand un module le rend", function()
			local humanoid = fakeHumanoid(7.2, 50)
			JumpLock.lock(humanoid)
			T.expectEqual(humanoid.JumpHeight, 0)
			T.expectEqual(humanoid.JumpPower, 0)
			-- restauration d'une sauvegarde (agonie, faux qui tire une âme)
			humanoid.JumpHeight = 7.2
			humanoid.JumpPower = 50
			T.expectEqual(humanoid.JumpHeight, 0)
			T.expectEqual(humanoid.JumpPower, 0)
		end)

		T.it("suit les joueurs présents, ceux qui arrivent et chaque nouveau personnage", function()
			local first = fakeHumanoid(7.2, 50)
			local present = { Character = fakeCharacter(first), CharacterAdded = Signal.new() }
			local players = { PlayerAdded = Signal.new() }
			function players.GetPlayers()
				return { present }
			end
			JumpLock.start(players)
			T.expectEqual(first.JumpHeight, 0)

			-- réapparition (ou corps de la Mort qui remplace le personnage) dont l'Humanoid arrive après le modèle
			local late = fakeHumanoid(7.2, 50)
			local character = fakeCharacter(nil)
			present.CharacterAdded:Fire(character)
			T.expectEqual(late.JumpHeight, 7.2)
			character.ChildAdded:Fire(late)
			T.expectEqual(late.JumpHeight, 0)
			T.expectEqual(late.JumpPower, 0)

			local newcomer = { CharacterAdded = Signal.new() }
			players.PlayerAdded:Fire(newcomer)
			local third = fakeHumanoid(7.2, 50)
			newcomer.CharacterAdded:Fire(fakeCharacter(third))
			T.expectEqual(third.JumpHeight, 0)
		end)
	end)
end
