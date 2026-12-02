-- Noms des attributs de la manche, seule source de vérité pour le serveur (écriture) et le HUD (#9, lecture).
-- Valeurs possibles : constantes de `Match` (Phase, Role, MortalState, SoulFate, EndReason).
return table.freeze({
	-- Sur ReplicatedStorage (état de la manche)
	Phase = "MatchPhase", -- Match.Phase
	-- secondes restantes au sablier, entier arrondi au-dessus ; figé pendant Ended, nil en Waiting
	TimeLeft = "MatchTimeLeft",
	Duration = "MatchDuration", -- durée totale du sablier en secondes ; gardée pendant Ended, nil en Waiting
	EndReason = "MatchEndReason", -- Match.EndReason, pendant la phase Ended
	-- Résultat JSON de la dernière manche (HttpService:JSONDecode) : { reason, death = { userId, name },
	-- mortals = { { userId, name, state, soul?, cause? } }, saved, reaped, escaped }. `name` est le DisplayName du
	-- joueur (Name pour un faux joueur), pris au démarrage de la manche (comme la liste des mortels du HUD). Gardé jusqu'à la manche suivante.
	Result = "MatchResult",
	-- Objectif de fuite (#7), gardé pendant Ended, nil en Waiting : clés trouvées / à trouver, voiture démarrée (sortie ouverte)
	KeysFound = "EscapeKeysFound",
	KeysNeeded = "EscapeKeysNeeded",
	CarStarted = "EscapeCarStarted",

	-- Sur chaque Player de la manche (nil pour un joueur hors manche)
	Role = "Role", -- Match.Role
	MortalState = "MortalState", -- Match.MortalState (mortels seulement)
	SoulFate = "SoulFate", -- Match.SoulFate (mortels morts seulement)

	-- Debug, sur un Player, en contexte serveur, Studio seulement (lus par MatchService). Une commande par attribut et
	-- par frame : les signaux différés de Roblox ne livrent que la dernière valeur écrite dans la même frame.
	DebugStart = "DebugStartMatch", -- true : démarre une manche en mode test avec les joueurs présents
	DebugStop = "DebugStopMatch", -- true : annule la manche en cours, retour à l'attente sans résultat
	DebugRole = "DebugRole", -- "Death" ou "Mortal" : rôle imposé aux manches suivantes (nil pour le tirage)
	DebugState = "DebugSetState", -- "Agony", "Accident", "Alive", "Dead", "Reaped" ou "Saved" : change l'état
	-- de ce mortel ("Accident" : agonie, ou mort sans agonie s'il a déjà été ranimé)
	DebugTimeScale = "DebugTimeScale", -- multiplicateur du sablier (ex. 10), gardé jusqu'au retrait (nil = x1)
	DebugTimeLeft = "DebugTimeLeft", -- secondes : règle le temps restant du sablier
	-- "Death" ou "Mortal" : ajoute un faux participant (mannequin) compté par les manches de test (#12). Ses attributs
	-- Debug* (DebugSetState...) se posent sur son mannequin, workspace["Bot Mortel 1"].
	DebugAddBot = "DebugAddBot",
	DebugClearBots = "DebugClearBots", -- true : retire tous les faux participants (comme un départ de joueur)
	-- true, sur le mannequin d'un bot : Server.BotDriver ne le fait plus jouer (il reste immobile, sans rien décider :
	-- captures, vidéos ; ses états se pilotent par les autres attributs Debug*) ; nil le rend au pilote
	DebugBotIdle = "DebugBotIdle",
	-- Tag CollectionService du mannequin d'un faux participant : traversé par les rayons comme un personnage (LineOfSight)
	BotTag = "DebugBot",
	-- UserId (négatif) d'un faux participant, posé sur son mannequin : un client retrouve le bot qu'un message désigne
	-- par son UserId (massage d'un bot agonisant, Client.AgonyClient)
	BotUserId = "BotUserId",
	-- "Key" : ramasse une clé restante comme ce joueur ; "Car" : démarre la voiture comme ce joueur (lu par
	-- Server.EscapeService, mêmes règles que les actions en jeu)
	DebugEscape = "DebugEscape",
})
