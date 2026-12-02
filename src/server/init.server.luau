-- Point d'entrée serveur : démarre les services du prototype v0 (chaque service vit dans son module).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

require(script.NightAmbience).apply(game:GetService("Lighting"))
local house = require(script.HouseBuilder).build(workspace)
require(script.WaitingZone).build(workspace)
-- Pas de saut (#170), pour la Mort comme pour les mortels
require(script.JumpLock).start(game:GetService("Players"))

-- Les modules de manche s'abonnent aux événements avant le démarrage du service
local matchService = require(script.MatchService).get()
require(script.MatchSpawner).start(matchService, house)
local escape = require(script.EscapeService).start(matchService, house)
require(script.LightService).get():start()
require(script.DeathController).get():start()
require(script.TrapService).get():start()
require(script.AgonyService).get():start()
-- Coups de faux reçus (#144) : marque, agonie au 2e coup, relever ; après AgonyService (massage interrompu)
require(script.ScytheService).get():start()
-- La frappe d'une Mort qui tranche : ScytheService décide du touché (branché ici, les deux modules ne se requièrent pas)
require(script.DeathController).get():setStrikeResolver(function(player)
	return require(script.ScytheService).get():strike(player)
end)
-- Après EscapeService (piles posées sur les emplacements laissés libres par les clés) et LightService (source mobile)
require(script.FlashlightService).get():start()
-- Mort dissipée par un faisceau : elle se reforme ailleurs voilée (#142), son vrai corps n'y apparaît pas
require(script.FlashlightService).get().Dispelled:Connect(function(event)
	require(script.DeathController).get():veilNow(event.player)
end)
-- Studio seulement (#66) : bots qui jouent et panneau de debug ; une erreur de cet outillage n'empêche pas les manches
for name, startTool in
	{
		BotDriver = function()
			require(script.BotDriver).start({
				match = matchService,
				traps = require(script.TrapService).get(),
				agony = require(script.AgonyService).get(),
				flashlight = require(script.FlashlightService).get(),
				lights = require(script.LightService).get(),
				escape = escape,
				house = house,
				death = require(script.DeathController).get(),
				scythe = require(script.ScytheService).get(),
			})
		end,
		DebugPanelService = function()
			require(script.DebugPanelService).start(matchService)
		end,
	}
do
	local ok, err = pcall(startTool)
	if not ok then
		warn(string.format("Death : %s indisponible : %s", name, tostring(err)))
	end
end
matchService:start()

print(string.format("Death : serveur prêt (%d mortels par manche)", GameConfig.MORTALS_PER_MATCH))
