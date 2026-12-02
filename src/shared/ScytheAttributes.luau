-- Noms des attributs, de l'événement et des commandes de debug de la faux en deux coups (#144), seule source de vérité
-- pour le serveur (écriture : Server.DeathController pour le coup, Server.ScytheService pour la marque et la relève) et
-- les clients (lecture : HUD, viewmodel, corps de la Mort, écran du marqué ; #143 et #150 s'y branchent). Règles :
-- Shared.Scythe.
return table.freeze({
	-- Sur le Player qui joue la Mort (pour un faux joueur Mort de debug, sur son mannequin), publics :
	-- phase du coup en cours (Scythe.Phase : "WindUp" armé, "Recover" récupération après un raté, "Wipe" essuie après
	-- un touché), nil quand elle peut frapper (ou n'est pas révélée) ;
	Swing = "DeathSwing",
	-- début du dernier coup (horloge du serveur, workspace:GetServerTimeNow) : la frappe tranche à DeathSwingAt +
	-- Scythe.WINDUP ; gardé après le coup (l'âge du geste se lit dessus), remplacé au coup suivant, nil après un coup
	-- annulé pendant l'armé (dissipée, lutte pour une âme) ;
	SwingAt = "DeathSwingAt",
	-- le dernier coup a touché (true) ou raté (false), écrit quand la frappe tranche ; nil pendant l'armé
	SwingHit = "DeathSwingHit",

	-- Sur chaque mortel (Player, ou mannequin d'un faux mortel), publics :
	-- true tant qu'il est marqué (1er coup, mort par Roblox, ou ranimé), nil sinon ; #143 (cœur) le lit
	Marked = "DeathMarked",
	-- instant (horloge du serveur) où il a été marqué
	MarkedAt = "DeathMarkedAt",
	-- dernier coup de faux reçu : issue (Scythe.Outcome : "Mark" trébuche, "Down" chute en agonie) et instant (horloge
	-- du serveur), pour l'écran du mortel touché (Client.MarkView) ; nil s'il n'a jamais été frappé
	Hit = "DeathHit",
	HitAt = "DeathHitAt",

	-- RemoteEvent (enfant de ReplicatedStorage) : le client de la Mort demande un coup de faux (le serveur décide)
	StrikeEvent = "DeathStrike",
	-- Nom de l'invite « Relever » (mortels), posée sur la racine d'un mortel marqué, filtrée par Client.LightPrompts
	HelpPromptName = "ScytheHelpPrompt",

	-- Debug, en contexte serveur, Studio seulement, remis à nil une fois lu (les règles s'appliquent) :
	-- true sur le Player Mort ou le mannequin d'un bot Mort : lance un coup (révélée seulement)
	DebugStrike = "DebugStrike",
	-- true sur un mortel ou le mannequin d'un faux mortel : le marque (comme un 1er coup) ; false : le relève
	DebugMark = "DebugMark",
})
