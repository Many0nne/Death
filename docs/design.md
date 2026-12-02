# Faucheuse — document de conception

Titre provisoire. **Statut : concept v2 (#140, 2026-12-01), avant prototype v2.** Toutes les durées, vitesses et
distances sont des réglages de départ, à ajuster en test. Les mécaniques déjà codées en v1 et gardées sont signalées
« (codé) » ; le reste est à faire.

## Pourquoi une v2
Le test du prototype v1 (manche solo, #66) a montré que le cœur ne tenait pas :
- **Le piège comme moyen de tuer** : la Mort arme sans savoir où sont les mortels, attend sans retour, et un mortel
  loin de tout piège ne peut pas être tué. Une carte assez piégée partout est irréalisable, et ce n'est pas satisfaisant.
- **La lumière se contredisait** : près des mortels, c'est éclairé, donc la Mort y était vue, ralentie et sans pouvoir.
- **La maison était trop fermée** : murs et pièces coupaient la vue dans les deux sens.

La v2 fait de la Mort une **chasseuse** : elle trouve les mortels (cœurs), les approche sans être vue (voile), se révèle
pour frapper (faux). Les pièges deviennent un outil pour couper la route. La carte s'ouvre : une ferme isolée, moitié
dehors, moitié bâtiments.

## Le jeu en une phrase
Horreur asymétrique (1 contre 4) : la Mort, voilée et presque invisible, traque les mortels au bruit de leur cœur, se
révèle pour les faucher ; les mortels doivent réunir de quoi fuir la ferme avant la fin de la nuit.

## Intentions
- **Original** : la Mort de *Destination Finale* en chasseuse ; ses coups sont des accidents, pas des blessures.
- **Lisible** : deux états clairs pour la Mort (voilée / révélée), une seule ressource à gérer pour les mortels (leur
  cœur).
- **Tension** : la Mort sait *à peu près* où l'on est quand on panique ; on ne sait jamais exactement où elle est.
- **Sans gore** : le coup de faux fait trébucher, chuter, heurter ; jamais de plaie.
- **Immersif** (codé) : première personne verrouillée pour les deux rôles pendant la manche, sans dézoom. Hors manche
  (attente, résultat, spectateur), caméra libre. Champ de vision 80°. Un mortel en agonie garde la première personne.
- **Réalisme sobre** : matériaux réalistes, éclairage avancé, brouillard, palette désaturée.

## Manche
- 1 Mort contre 4 mortels, environ 10 minutes (sablier visible par tous, codé).
- **Mortels** : réunir les pièces d'une sortie (voir « Objectifs »), puis l'atteindre. Un mortel qui sort est sauvé.
- **Fin du sablier** (codé) : tous les mortels encore présents meurent. Pas de victoire passive en se cachant.
- **Résultat** : par mortel (sauvé ou mort), et par âme pour la Mort (voir « Âmes »).

## La Mort

### Voilée / révélée (cœur de la v2)
| | Voilée | Révélée |
|---|---|---|
| Vue des mortels | un **trouble** dans l'air (l'air ondule, un filet de fumée au ras du sol) ; dans le noir presque rien, à la lumière lisible de près | le vrai modèle et la faux, pleinement visibles |
| Vitesse | 22 studs/s | 18,5 studs/s (un peu plus qu'un mortel qui court) |
| Frapper | non | oui (faux) |
| Ce qu'elle voit | vue voilée : nette à 15 studs, brouillée au-delà ; **perçoit les cœurs** à travers les murs | vue normale ; ne perçoit plus les cœurs |
| Souffle (pièges) | oui | non |

- **Se révéler** : elle **rabat sa capuche** et la cape se déploie, en **1,2 s**, sans pouvoir frapper pendant ce
  temps (elle avance au pas). Signal pour les mortels proches (25 studs) : l'air se glace (buée de respiration), les
  lumières vacillent, un souffle grave. Un mortel attentif a le temps de partir.
- **Se voiler** : **2 s** immobile, la cape se referme et se dissout. Recharge de 4 s avant de pouvoir se révéler à
  nouveau.
- **Faisceau de lampe sur la Mort révélée** : 2 s cumulées l'**éblouissent** (1,5 s immobile, faux baissée), puis la
  forcent à se voiler (recharge de révélation portée à 10 s). Sur la Mort voilée, le faisceau rend le trouble net, sans
  la gêner : c'est ainsi qu'un mortel la repère.

### Perception des cœurs
- Chaque mortel a un **rythme cardiaque**, de 60 (calme) à 150 battements par minute.
- **Ce qui l'accélère** : courir, réparer ou fouiller un objectif bruyant, voir la Mort révélée ou subir sa révélation
  de près, être marqué (le cœur reste au-dessus du seuil 20 s), voir un mortel tomber.
- **Ce qui le calme** : marcher, rester accroupi, rester immobile dans le noir (retour vers 60 en environ 15 s).
- **Ce que perçoit la Mort voilée** : au-dessus de **100 bpm**, le cœur d'un mortel émet une **pulsation visible** à
  travers les murs (un anneau pâle qui s'étend depuis lui à chaque battement), jusqu'à 120 studs ; le battement
  s'entend aussi, plus fort quand on est près. Sous le seuil, rien.
  Choix : **visuel en plus du son**, parce que la spatialisation du son n'est pas fiable (casque ou pas, mobile) ;
  le visuel donne la direction, le son l'ambiance et la proximité.
- **Ce que sent le mortel** : son propre cœur s'entend et se voit (bords d'écran qui pulsent au-dessus du seuil). Il
  sait donc quand il est « audible » par la Mort.

### Frapper : la faux en deux coups
- **Coup de faux** : portée 7 studs, cône étroit devant elle, 0,4 s d'armé visible. Raté : 1,5 s de récupération.
- **1er coup : marqué.** Le mortel trébuche (pas de chute), gagne une brève poussée de vitesse (2 s) pour fuir ; son
  écran se teinte de gris et son cœur s'emballe. La Mort touchée s'arrête 2 s (essuie la faux).
- **2e coup : agonie.** Présenté comme un **accident** : le mortel chute, se cogne contre ce qui est là (meuble, mur,
  sol). Puis l'agonie actuelle (voir « Agonie »).
- **Soigner une marque** : un autre mortel le **relève** en 8 s, à côté de lui (interrompu si l'un bouge). Seul, on
  reste marqué.

### Pièges : couper la route (secondaire)
- **Souffle** (codé : 3 charges, une rendue toutes les 45 s, portée 24 studs) : seulement voilée. Il actionne un
  **point de bascule** du décor, signalé par un léger grincement juste avant (0,6 s).
- **Points de bascule** (une quarantaine sur la carte, sur les passages) :
  - porte qui claque et se bloque 8 s ;
  - étagère, palette, échelle ou branche qui tombe en travers d'un passage (un mortel la dégage en 3 s, la Mort voilée
    passe au travers) ;
  - outil du hangar ou de l'atelier qui fait tomber : un mortel pris dedans est **ralenti** 3 s, jamais mis à terre ;
  - sur un objectif : fait tomber la pièce posée, qu'il faut ramasser à nouveau.
- Plus de préparation, plus de limite de 4 pièges armés, plus de pièges posés à l'avance (v1 abandonnée).

### Apparence et vue (codé, gardé de la v1)
- **Le modèle** (#73, #76) : un voile, pas un corps. Robe et pèlerine en lambeaux jusqu'au sol, capuche vide, aucun
  pied ; seuls dépassent le bras squelette et la main qui tiennent la faux. Elle **glisse** ; la cape ondule, traîne
  et fume. Le joueur Mort revêt ce modèle pendant la manche (`docs/assets.md`).
- **Vue** (#91) : première personne verrouillée aux yeux du spectre (6,3 studs). Son corps lui est caché.
- **Bras, mains et faux en première personne** (#74, #111, `Shared.DeathViewmodelPose`, `Client.DeathViewmodel`) :
  états repos, main tendue, souffle, fauchage, traction gardés ; à ajouter : **rabattre la capuche** (révélation),
  **refermer la cape** (voile), **coup de faux** et **éblouie**.
- **Vue dans l'ombre** (#69, `Shared.DeathSight`) : la teinte violette devient la **vue voilée** (nette de près,
  brouillée au-delà) ; la teinte « brûlée » sert à l'éblouissement.
- **Ce que voit un mortel** (#80, `Shared.DeathLook`, `Client.DeathView`) : la colonne d'ombre de la v1 est remplacée
  par le **trouble** de la Mort voilée (on en garde la fumée au ras du sol et les braises) ; révélée, le vrai modèle.

## Lumière
La lumière ne bloque plus la Mort : elle **aide à la voir**.
- **Voilée** : dans le noir, son trouble est presque invisible ; dans une zone éclairée, il se lit à 15 studs.
- **Lampe torche** (codé, #8) : batterie 40 s, piles cachées sur la carte, faisceau arrêté par les murs. Elle rend le
  trouble net et éblouit la Mort révélée (voir plus haut).
- Les lumières de la carte (porche, lampadaires, lampes de la grange) sont des **zones plus sûres** sans être des
  abris. Pas de disjoncteur ni d'ampoule à griller dans la v2 (à reconsidérer après test).

## Objectifs (ce qui force à bouger)
- Deux sorties, la plus rapide choisie par les mortels selon ce qu'ils trouvent :
  - **la camionnette** (cour) : clés + bidon d'essence + batterie ;
  - **la barque** (étang) : rame + bouchon de coque, puis traverser l'étang.
- Les pièces sont tirées au hasard parmi une vingtaine d'emplacements, répartis entre bâtiments et dehors. Fouiller
  (3 s) ou poser une pièce (6 s, bruyant) accélère le cœur : le travail sur un objectif expose.
- Sablier : pas de victoire passive.

## Agonie, fauchage, réanimation (codé, gardé)
- **Agonie** : le mortel rampe, son cœur s'entend à distance ; 45 s avant de mourir seul.
- **Fauchage** : 4 s, la Mort doit être révélée.
- **Massage cardiaque** : jeu de rythme (100 à 120 par minute), environ 8 s.
- **Lutte pour l'âme** : fauchage pendant un massage, la qualité du rythme décide.
- **Mortel ranimé** : il reste **marqué** ; un coup de plus le tue sans agonie. La Mort le perçoit à travers les murs
  20 s.
- Réglages et sources : `src/shared/GameConfig.luau`, `src/shared/Agony.luau` (reptation 4 studs/s, cœur de 90 à 40
  bpm, « Faucher » F 4 s à 8 studs, 16 compressions au rythme parfait, lutte gagnée à environ 55 % de qualité).
- **Mort par Roblox pendant la manche (#48)** : compte comme un coup de faux (marque, ou agonie si déjà marqué).

## Âmes (validé dans le principe, inchangé)
- **Âme fauchée** : la Mort la récolte. Dans la manche, elle recharge entièrement son souffle. Hors manche, c'est la
  monnaie de progression de la Mort.
- **Âme non fauchée** (mort seul en 45 s, coup sur un ranimé, fin du sablier) : son âme **s'échappe**.
- **Âme errante (v2+)** : le joueur mort incarne un feu follet qui peut, une ou deux fois, signaler à ses alliés où se
  trouve la Mort voilée (une zone, pas un point exact).
- **Bilan de la Mort** : 0 âme = échec, moitié des âmes = moisson, toutes = moisson parfaite.
- **Dépense** : uniquement cosmétique. Pas d'avantage payant.

## Parcours joueur, lobby et interface
Détaillés dans [parcours-joueur.md](parcours-joueur.md).

## Méta : les Limbes (après validation du cœur)
Lobby explorable, brumeux : la Mort y dépose ses âmes, essaie ses capes et ses faux, croise d'autres joueurs.

## Première carte v2 : la ferme isolée, la nuit
Codée (#147), disposition refaite en #159 selon les règles des cartes du genre
([carte-regles.md](carte-regles.md) : règles chiffrées, sources, mesures) : `src/shared/FarmLayout.luau`, construite
par `Server.HouseBuilder` en **blocs gris** (aucun habillage), relief en Terrain. Elle remplace la maison de la v1,
gardée comme banc d'essai des tests (`tests/fixtures/HouseLayout.luau`). Plan sans Studio : `docs/plan/plan.svg` et
`docs/plan/ferme-3d.html` (`lune run tools/house-map`) ; mesures : `lune run tools/house-report` ; captures :
`docs/captures/` (comparaison avant / après #159 : `docs/captures/v159/`).
- **Taille** : 340 × 340 studs dans la clôture, forêt dense au-delà (décor). **Décision (#153)** : on garde la taille
  (dans la moyenne du genre) et on vise **~70 % dehors** en ajoutant des bâtiments. Mesuré : 33 056 studs² de sols
  dans les bâtiments (chaque sol compté une fois), 87 884 dehors dont 2 640 d'eau et 3 552 de maïs : **72 % dehors**
  (68 % selon la mesure de #147, qui comptait une nef à chaque niveau).
- **Bâtiments** (chacun a au moins deux issues, et on en fait le tour dehors ; trois à l'intérieur sérieux) :
  - **corps de ferme** (64 × 48, deux niveaux : salle commune, séjour, couloir, cellier, arrière-cuisine, escalier ; à
    l'étage palier, deux chambres, réserve à grain), huit portes vers le dehors ;
  - **grange** (100 × 60) : nef sur deux niveaux, deux grandes portes (cour, lisière), remise sous une **mezzanine**
    ouverte sur la nef (on saute 12 studs), sellerie, escalier ;
  - **étable** (36 × 104) : salle haute, cases sous un **fenil** ouvert sur la salle (on saute), laiterie, escalier ;
  - **maison du commis** dans la cour (cuisine, dortoir, lavoir), **hangar** ouvert sur la cour, **atelier** et sa
    remise, **charretterie** ouverte, **bergerie**, **grenier**, **porcherie**, **poulailler**, **cabane** de l'étang.
- **Dehors** : douze régions nommées (cour, pré du sud, potager, entrée, abords de la bergerie, devant de la ferme,
  chemin de la charretterie, champ de maïs, abords du hangar, butte du moulin, lisière nord, étang), découpées
  automatiquement en zones autour des bâtiments, toutes reliées en boucles. Bois et bosquets posés par un **disque de
  Poisson** à densité variable (`Shared.Scatter`, graine fixe) : 89 arbres, 199 buissons (traversables, ils cachent la
  vue), 20 rochers, 20 souches, clairières sur 28 % des bois ; verger planté en rangs, haies bocagères. Buissons
  supplémentaires là où la vue portait au-delà de 115 studs (`lune run tools/house-haies`).
- **Structures de poursuite** (règle 3) : bâtiments, silo, moulin, meules, tas de bois, carcasse de moissonneuse,
  fumier, charrette de foin, abri de l'étang : une structure dans 67 % des cellules de 57 studs.
- **Relief** : deux buttes en Terrain (11 studs sur 76 de large au moulin, 8 sur 60 au pré, pentes de 23 à 24°),
  flancs couverts de fourrés, sommets dégagés.
- **Repères** : **silo** (60 studs, feu au sommet) près de la grange, **moulin à vent** (41 studs) au sommet de sa
  butte ; repères locaux : arbre mort géant, tilleul de la cour, épouvantail du maïs, calvaire, ponton de l'étang.
- **Maïs** : deux bandes de 48 × 38 et 48 × 36 studs, 8 de haut (on le traverse, il cache la vue et arrête la lampe
  torche).
- **Lumières** (une par grande zone) : porche, lampadaire de la cour, lampe de la grange, lanterne du ponton,
  lampadaire du chemin, lanterne du moulin, lanterne du calvaire, plus le lustre de la salle commune (gardé comme
  piège) ; le feu au sommet du silo n'éclaire pas le sol (repère de nuit, hors disjoncteur) ; le reste dans le noir.
- **Contraintes** (vérifiées par `tests/specs/FarmLayout.spec.luau`) : aucun cul-de-sac, aucun passage obligé dehors,
  le tour de chaque bâtiment se fait dehors, aucun point dehors à plus de 41 studs d'un obstacle de vue de 8 studs,
  0,2 % des lignes de vue au-delà de 115 studs, chaque sortie à plus de 150 studs des apparitions des mortels.
- **Emplacements tagués** (`Shared.MapTags`) : 5 apparitions de mortels à la lisière nord, à **374 à 387 studs de
  marche** de la sortie (portail au sud-est, environ 24 s à 16 studs/s) ; 3 apparitions de la Mort (abords de la
  bergerie, chemin, hangar), la plus proche à 179 studs d'un mortel ; **14 emplacements d'objectif** en quatre poches
  (bergerie, atelier, silo, pied du moulin), tous à plus de 120 studs de la camionnette et 60 du bord ; une manche en
  tire 3 à au moins 150 studs l'une de l'autre (`Shared.Escape.drawObjectiveSpots`) ; **49 points de bascule** tagués
  `TippingPoint` (35 portes, 10 chutes en travers, 4 outils), pas encore codés (#146).
- **Pièges v1** réduits au corps de ferme : lustre, deux étagères, deux carrelages mouillés.
- **Budget** : 2 433 Parts (dont 756 pour la forêt hors carte).

## Prototype v2 (objectif : savoir si la chasse est amusante)
- Ferme en **blocs gris** (bâtiments, champ, étang), sans habillage.
- Mort : voilée / révélée, perception des cœurs, faux en deux coups, souffle sur 3 types de points de bascule.
- Mortels : course et marche, rythme cardiaque, lampe torche, relever un marqué.
- Agonie, fauchage, massage, lutte pour l'âme (codés, branchés sur le coup de faux).
- Une sortie (camionnette) avec 3 pièces, sablier, fin de manche.
- Bots adaptés (une Mort bot qui chasse aux cœurs, des mortels bots qui fuient) pour la manche solo du panneau de debug.

## Décisions ouvertes
- **Endurance** des mortels : course illimitée, ou jauge d'endurance ? (Recommandé : illimitée au prototype, le cœur
  sert déjà de coût à la course.)
- **Cachettes** (#35) : se cacher dans un meuble, une balle de foin ou le maïs ? À décider après le prototype.
- **Âme errante** : après le prototype v2.
