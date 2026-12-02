-- Noms des attributs et tags de la lumière et de la Mort (#4), seule source de vérité pour le serveur (écriture) et
-- les clients (lecture). Les rôles valent DeathRules.Role.
return table.freeze({
	-- Sur chaque Player : rôle effectif pour la lumière ("Death", "Mortal" ou nil), écrit par DeathController
	LightRole = "LightRole",
	-- Voilée / révélée (#142, Shared.DeathRules.Veil), sur le Player qui joue la Mort (pour un faux joueur Mort de
	-- debug, sur son mannequin), écrits par Server.DeathController : état ("Veiled", "Revealing", "Revealed",
	-- "Veiling"), instant où il a commencé (horloge du serveur, workspace:GetServerTimeNow : les clients calent les
	-- animations dessus), instant où la révélation suivante sera possible (recharge, pour le HUD) et avancée figée d'une
	-- transition (debug, captures ; nil sinon)
	Veil = "DeathVeil",
	VeilAt = "DeathVeilAt",
	VeilReadyAt = "DeathVeilReadyAt",
	VeilHold = "DeathVeilHold",
	-- Sur une lumière, local au client d'un mortel : son éclat d'origine pendant que Client.DeathCues la fait vaciller
	-- (Client.DeathSight le relit s'il prend la lumière en main à ce moment-là : passage direct de mortel à Mort)
	CueBase = "DeathCueBase",
	-- RemoteEvent (enfant de ReplicatedStorage) : le client de la Mort demande la bascule voilée / révélée
	VeilEvent = "DeathVeilToggle",
	-- Sur le Player qui joue la Mort, public : true quand un faisceau de lampe la touche, voilée comprise, nil sinon.
	-- Écrit par FlashlightService ; la progression de la dissipation reste privée (DispelProgress). Pour un faux joueur
	-- Mort de debug, sur son mannequin. Voilée, un mortel voit alors un léger trouble là où elle se tient, de près
	-- (Client.DeathView, Shared.DeathLook.beamSight, #142).
	InBeam = "DeathInBeam",

	-- Sur chaque lampe (MapTags.Lamp) : false quand elle est éteinte (aile coupée ou ampoule grillée)
	LampOn = "LampOn",
	-- Sur le disjoncteur (MapTags.Breaker) : aile coupée (WingId) ou nil
	CutWing = "CutWing",

	-- Invites d'action (ProximityPrompt) filtrées par le client (Client.LightPrompts : lumière, fuite, pièges) : tag,
	-- rôle qui peut s'en servir, état de mortel requis (optionnel), action possible maintenant (Shared.PromptVisibility).
	-- Le serveur crée l'invite avec Enabled = false puis ne le touche plus : chaque client l'ajuste pour son joueur.
	PromptTag = "LightPrompt",
	PromptRole = "PromptRole",
	PromptState = "PromptState", -- Match.MortalState requis (ex. "Alive"), nil : aucun
	PromptAvailable = "PromptAvailable",
	-- true : l'invite n'apparaît que si rien ne cache sa cible depuis le personnage (Shared.LineOfSight)
	PromptSight = "PromptSight",
	-- État de voile requis de la Mort (#142, Shared.DeathRules.Veil : "Veiled" pour souffler, "Revealed" pour faucher),
	-- nil : aucun
	PromptVeil = "PromptVeil",

	-- Lampe torche (#8, Server.FlashlightService, règles Shared.Flashlight). Sur chaque mortel (LightRole "Mortal") :
	-- batterie de 0 à 1 (1 = Flashlight.BATTERY_DURATION secondes d'usage), au centième près, pour le HUD (#9), et
	-- lampe allumée (true / false). Nil pour la Mort et hors rôle.
	FlashlightBattery = "FlashlightBattery",
	FlashlightOn = "FlashlightOn",
	-- Sur chaque mortel lampe allumée : dernier regard reçu (Vector3 unitaire), republié par le serveur au plus
	-- Flashlight.AIM_RATE fois par seconde quand il bouge ; nil lampe éteinte ou regard pas encore reçu. Chaque client
	-- oriente dessus le faisceau des autres, interpolé (Shared.FlashlightBeam, #68). Pour un faux mortel, sur son mannequin.
	FlashlightLook = "FlashlightLook",
	-- Dans le conteneur privé de la Mort (Shared.TrapAttributes.PrivateName, #49), pas sur son Player : part de la
	-- dissipation déjà tenue par un faisceau, de 0 à 1 (nil à 0)
	DispelProgress = "DispelProgress",
	-- RemoteEvent (enfant de ReplicatedStorage) : le client demande d'allumer / éteindre (argument "toggle")
	FlashlightEvent = "FlashlightToggle",
	-- UnreliableRemoteEvent (enfant de ReplicatedStorage) : direction du regard (Vector3) envoyée par le client lampe
	-- allumée, pour orienter le faisceau vu des autres et le contrôle serveur
	FlashlightAimEvent = "FlashlightAim",
	-- Pile posée dans la maison (Part) : attribut AnchorId de l'emplacement ; nom des parts
	BatteryName = "Battery",

	-- Debug, sur un Player, en contexte serveur, Studio seulement
	DebugDeath = "DebugDeath", -- true : ce joueur joue la Mort hors manche (téléporté à une apparition de la Mort)
	-- Impose l'état de voile de la Mort (#142), remis à nil une fois lu : "Veiled", "Revealed", "Revealing" ou "Veiling"
	-- (transition depuis maintenant), suivi de ":<avancée 0..1>" pour figer la transition (captures). Sur le Player Mort,
	-- ou sur le mannequin d'un faux joueur Mort.
	DebugDeathVeil = "DebugDeathVeil",
	-- Commande de lumière, remise à nil une fois lue : "cut:<WingId>", "restore", "burn:<RoomId>" ou "reset". Les
	-- recharges s'appliquent, pas les contrôles de rôle ni de distance.
	DebugLight = "DebugLight",
	-- Commande de lampe torche, remise à nil une fois lue : "on", "off", "battery:<0..1>" sur un mortel ;
	-- "beam" sur la Mort (faisceau factice de 4 s, pointé sur elle depuis 12 studs devant, ligne de vue comprise) ;
	-- "dispel" sur la Mort (dissipation immédiate). Les règles s'appliquent, pas le contrôle de rôle.
	DebugFlashlight = "DebugFlashlight",
})
