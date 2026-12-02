-- Pas de saut (#170) : ni la Mort ni les mortels ne sautent, en manche comme dans la salle d'attente. StarterPlayer
-- (default.project.json) démarre chaque personnage sans saut ; ce module le garde côté serveur sur tout personnage qui
-- apparaît, corps de la Mort compris (Server.DeathBody le remplace par un modèle qui a son propre Humanoid), et remet
-- le saut à zéro si un autre module le rend (sauvegardes de Server.AgonyService et Server.DeathController). Sans saut,
-- Roblox masque aussi le bouton de saut tactile.
local JumpLock = {}

-- Cette méthode permet de couper le saut d'un Humanoid et de le garder coupé lorsqu'un script le réécrit.
function JumpLock.lock(humanoid)
	-- Cette méthode permet de remettre le saut à zéro lorsqu'il ne l'est plus.
	local function clamp()
		if humanoid.JumpHeight ~= 0 then
			humanoid.JumpHeight = 0
		end
		if humanoid.JumpPower ~= 0 then
			humanoid.JumpPower = 0
		end
	end
	clamp()
	humanoid:GetPropertyChangedSignal("JumpHeight"):Connect(clamp)
	humanoid:GetPropertyChangedSignal("JumpPower"):Connect(clamp)
end

-- Cette méthode permet de couper le saut du personnage d'un joueur lorsqu'il apparaît (Humanoid présent ou à venir).
local function watchCharacter(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		JumpLock.lock(humanoid)
		return
	end
	local connection
	connection = character.ChildAdded:Connect(function(child)
		if child:IsA("Humanoid") then
			connection:Disconnect()
			JumpLock.lock(child)
		end
	end)
end

-- Cette méthode permet de suivre chaque joueur (présent ou à venir) lorsque le serveur démarre.
function JumpLock.start(players)
	-- Cette méthode permet de suivre les personnages d'un joueur lorsqu'il rejoint le serveur.
	local function watchPlayer(player)
		if player.Character then
			watchCharacter(player.Character)
		end
		player.CharacterAdded:Connect(watchCharacter)
	end
	for _, player in players:GetPlayers() do
		watchPlayer(player)
	end
	players.PlayerAdded:Connect(watchPlayer)
end

return JumpLock
