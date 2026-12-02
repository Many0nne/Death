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
Horreur asymétrique (1 contre 4) : la Mort, voilée et invisible, traque les mortels au bruit de leur cœur, se
révèle pour les faucher ; les mortels doivent réunir de quoi fuir la ferme avant la fin de la nuit.

## Intentions
- **Original** : la Mort de *Destination Finale* en chasseuse ; ses coups sont des accidents, pas des blessures.
- **Lisible** : deux états clairs pour la Mort (voilée / révélée), une seule ressource à gérer pour les mortels (leur
  cœur).
- **Tension** : la Mort sait *à peu près* où l'on est quand on panique ; on ne sait jamais exactement où elle est.
- **Sans gore** : le coup de faux fait trébucher, chuter, heurter ; jamais de plaie.
- **Immersif** (codé) : première personne verrouillée pour les deux rôles pendant la manche, sans dézoom. Hors manche
  (attente, résultat, spectateur), caméra libre. Champ de vision 80°. Un mortel en agonie garde la première personne. **Personne ne saute** (#170,
  `Server.JumpLock`), ni la Mort ni les mortels : on monte par les escaliers, on peut descendre d'un fenil.
- **Réalisme sobre** : matériaux réalistes, éclairage avancé, brouillard, palette désaturée.

## Manche
- 1 Mort contre 4 mortels, environ 10 minutes (sablier visible par tous, codé).
- **Mortels** : réunir les pièces d'une sortie (voir « Objectifs »), puis l'atteindre. Un mortel qui sort est sauvé.
- **Fin du sablier** (codé) : tous les mortels encore présents meurent. Pas de victoire passive en se cachant.
- **Résultat** : par mortel (sauvé ou mort), et par âme pour la Mort (voir « Âmes »).

## La Mort

### Voilée / révélée (cœur de la v2, codé #142 sauf cœurs et faisceau)
| | Voilée | Révélée |
|---|---|---|
| Vue des mortels | **invisible**, quel que soit l'éclairage ; seules des **traces discrètes, de près**, la trahissent (voir sous le tableau), et un léger trouble dans le faisceau d'une lampe torche | le vrai modèle et la faux, pleinement visibles |
| Vitesse | 22 studs/s | 18,5 studs/s (un peu plus qu'un mortel qui court) |
| Frapper | non | oui (faux), 2 s après le début de la révélation (faux dressée) |
| Ce qu'elle voit | peu de chose à travers la **gaze** de son voile : plus rien au-delà d'une vingtaine de studs, des masses sombres et floues en deçà (un mur éclairé se lit à une douzaine de studs) ; les **lumières en halos** à toute distance (sauf derrière un mur) ; **perçoit les cœurs** à travers les murs, dessinés par-dessus la gaze | vue normale ; ne perçoit plus les cœurs |
| Souffle (pièges) | oui | non |

- **Traces de la Mort voilée** (#142, itération 2 ; valeurs de départ, `Shared.DeathLook.TRACES`) : lampes et lampes
  torche qui **vacillent faiblement** à moins de 15 studs d'elle (baisse d'éclat jusqu'à 30 %, plus forte de près, sans
  coupure) ; **buée de respiration** du mortel à moins de 12 studs (une petite bouffée brève qui monte du bas de l'écran
  toutes les 2,5 s environ, 13 % d'opacité au plus) ; **givre au sol** à chacun de ses pas (un tous les 2,6 studs
  glissés : trace cristalline pâle, 40 % d'opacité au plus, invisible dans le noir), qui s'efface en 3,5 s ; **frôlement** de tissu très bas
  (son provisoire) qui porte à 12 studs. Toutes nettement plus faibles que le signal de révélation, qui reste le moment
  fort. Dans le **faisceau d'une lampe torche**, l'air ondule légèrement là où elle se tient (pleinement jusqu'à 12 studs
  du regard, plus rien au-delà de 18) :
  l'outil des mortels pour la chercher ; il disparaît hors du faisceau.
- **Se révéler** : elle **retire le voile de son visage** (vue de la Mort : la main gauche soulève la gaze et la rejette
  par-dessus la tête) ; son vrai modèle apparaît à partir de rien, la capuche rabattue et la cape déployée, en
  **1,2 s**, sans pouvoir frapper pendant ce temps (elle avance au pas). Suit la **faux dressée** (itération 4,
  **0,8 s**) : révélée et pleinement visible, elle avance toujours au pas (6 studs/s) et ne peut pas frapper ; la faux
  se lève et se met en garde (la menace visible). Ensuite seulement, 18,5 studs/s et la faux : **premier coup possible
  au bout de 2 s**. Signal pour les mortels proches (25 studs) : l'air se glace (bouffées de buée plus fortes et plus
  serrées), les lumières vacillent fort avec des coupures, un souffle grave. Un mortel attentif a le temps de partir :
  en fuyant dès le signal (16 studs/s), il gagne environ 20 studs sur elle.
- **Se voiler** : **2 s** immobile, elle remet le voile sur son visage (vue de la Mort : la main reprend la gaze
  au-dessus de la tête et la ramène) ; vue d'un mortel, la cape s'enroule et le corps se dissout jusqu'à disparaître.
  Recharge de 4 s avant de pouvoir se révéler à nouveau.
- **Touche** (#142) : une seule bascule, **V** au clavier, **L1** à la manette, bouton « Voile » à l'écran tactile ; le
  HUD dit l'état (« Se révèle… », « Faux dressée… », puis « Faux prête » quand elle peut frapper), la recharge et la
  touche. La Mort commence la manche voilée.
- **Codé (#142)** : `Shared.DeathRules` (état, durées, vitesses, droits), `Server.DeathController` (attributs
  `DeathVeil` : `Veiled`, `Revealing`, `Raised` (faux dressée), `Revealed`, `Veiling` ; `DeathVeilAt`,
  `DeathVeilReadyAt`), gestes et rendu côté client (`Client.DeathView`,
  `Client.CloakAnimator`, `Client.DeathViewmodel`, `Shared.DeathGauze`, `Client.DeathGauzeView`, `Client.DeathSight`),
  traces et signal aux mortels (`Client.DeathCues`, sons provisoires), faisceau sur la Mort voilée (`DeathInBeam`,
  `Server.FlashlightService`). La lumière ne ralentit plus la Mort et ne lui retire plus rien.
- **Faisceau de lampe sur la Mort révélée** : 2 s cumulées l'**éblouissent** (1,5 s immobile, faux baissée), puis la
  forcent à se voiler (recharge de révélation portée à 10 s). Sur la Mort voilée, le faisceau montre un léger trouble
  de près, sans la gêner : c'est ainsi qu'un mortel la repère (codé #142).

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
- **Codé (#144)** : règles `Shared.Scythe` (valeurs ci-dessous), coup tenu par `Server.DeathController`, touché,
  marque et relève par `Server.ScytheService` ; le serveur décide de tout, jamais le client.
  - **Coup** : clic gauche, **R2** à la manette, bouton « Faux » à l'écran tactile (affiché seulement quand le coup est
    possible, `Client.ScytheControl`) ; le HUD dit « Clic : frapper », « Armé… », « Raté · récupération 1,2 s »,
    « Touché · essuie la faux 1,8 s ». Touché : portée **7 studs** (distance horizontale entre les racines), cône de
    **25°** de demi-angle devant elle, élargi de près par le gabarit de la cible (1,5 stud), même étage (5 studs de
    haut), sans mur entre la faux et le mortel (`Shared.LineOfSight`, `SightBlocker` compris) ; le plus proche dans le
    cône. Elle garde sa vitesse pendant l'armé ; pas de voile pendant l'armé ni l'essuie ; dissipée pendant l'armé, le
    coup est annulé.
  - **Marqué** : poussée à **22 studs/s** pendant 2 s, la vue trébuche (plonge et penche 0,7 s, `Shared.MarkLook`),
    l'écran se teinte de gris tant qu'il l'est (`Client.MarkView`), son massage en cours s'arrête ; la liste des
    mortels du HUD dit « Vivant · marqué » à tous. **2e coup** : `MatchService:accident` (agonie, ou mort sans agonie
    pour un ranimé), la vue chute. Un **ranimé** est marqué (sans geste) ; mort ou sauvé, la marque tombe.
  - **Relever** : invite « Relever » (E, manette X) sur le marqué debout, 8 s de maintien à 6 studs au plus ; le
    serveur relève les positions des deux au début et lâche le maintien si l'un dérive de plus de 1,5 stud (invite
    cachée 0,6 s). On ne voit jamais l'invite posée sur soi.
  - **Mort par Roblox (#48)** : un mortel vivant tué par Roblox prend un coup sans geste (marqué, ou agonie s'il
    l'était) et réapparaît là où il est mort.
  - **Contrat pour l'animation définitive (#150) et le cœur (#143)**, attributs publics (`Shared.ScytheAttributes`) :
    sur la Mort (Player, ou mannequin d'un bot Mort), `DeathSwing` (`"WindUp"` armé, `"Recover"` récupération,
    `"Wipe"` essuie ; nil : prête), `DeathSwingAt` (début du dernier coup, horloge du serveur ; la frappe tranche à
    `DeathSwingAt + 0,4 s`, gardé après le coup, effacé si le coup est annulé pendant l'armé), `DeathSwingHit` (touché ou raté, écrit quand la frappe tranche) ;
    sur chaque mortel, `DeathMarked` (true tant qu'il est marqué, ce que #143 lit pour emballer le cœur),
    `DeathMarkedAt`, `DeathHit` (`"Mark"` ou `"Down"`) et `DeathHitAt` (dernier coup reçu, pour le geste du touché).
    Sifflement provisoire (`swordslash` du client Roblox) quand la frappe tranche.
  - **Geste du coup (#150)**, une seule chronologie (`Shared.ScytheGesture`) pour le viewmodel (`Shared.DeathViewmodelPose`
    état `Swing`, `Client.DeathViewmodel`) et le corps vu des mortels (`Shared.DeathLook.swingFrame`,
    `Client.CloakAnimator`) : **armé** 0,4 s (la main gauche rejoint le manche à 0,12 s, les deux mains ramènent la faux
    par-dessus l'épaule droite à 0,34 s, puis tendue ; la vue recule de 0,18 stud et tourne de 5°, le buste tourne de
    30°) ; **frappe** 0,12 s en diagonale, de haut-droite au contact puis en bas à gauche, la lame en tête ; **touché** :
    arrêt net 80 ms (hitstop, la vue tremble), fin du coup en 80 ms, puis l'**essuie** jusqu'à 2 s après la frappe (faux
    baissée en travers, la main gauche pince la lame au talon et descend le long, retour en garde) ; **raté** : la lame
    dépasse vers la gauche en 0,25 s (la vue suit de 10°, le buste tourne de 32°), puis la **récupération** jusqu'à
    1,5 s après la frappe (remise lourde sur le manche, retour en garde en 1 s, plus lent que l'armé). Le joueur Mort
    voit l'armé partir dès son clic (`Client.ScytheControl.pressedAt`), tenu armé jusqu'au coup publié par le serveur ;
    sans coup publié en 0,6 s, le geste revient en garde sans frappe. La cape se déploie pendant la frappe ; la lame
    laisse une traînée pâle (`Client.ScytheTrail`, 0,14 s de vie) pendant la frappe, la fin du coup touché et le
    dépassement.
    - Viewmodel (itération 2) : au bout de l'armé, la pointe de la lame entre déjà dans le coin haut droit de l'écran ;
      la frappe accélère (2 u^2,5 du chemin, contact à 0,091 s) et la lame reste à l'écran d'un bout à l'autre (à
      mi-frappe, sa pointe est encore dans le quart haut droit).
    - Corps vu des mortels (itération 2) : ses propres poses (`Shared.DeathLook.BODY_KEYS`, les poses du viewmodel
      jouaient tout à hauteur de tête) : armé, la main droite levée au-dessus de l'épaule droite, la lame en l'air
      au-dessus et devant la tête, de plat vers le mortel, hors de la silhouette (pointe 1,75 stud au-dessus du capuchon,
      2,1 studs hors de la silhouette) ; frappe à vitesse constante
      (contact à 0,06 s), la lame balaie de la droite vers la gauche devant la Mort, à 4,1 studs du sol (torse d'un
      mortel) et 5 studs devant au contact ; essuie, la faux en travers devant elle, lame vers le sol. Mains à moins
      de 0,4 stud du manche (ou de la lame pendant l'essuie, où la main gauche glisse le long de la faux pour passer de
      l'un à l'autre) ; mesuré : 0,19 stud au plus ; règles chiffrées : `tests/lib/BodyFraming.luau`.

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
  états repos, main tendue, souffle, fauchage, traction gardés ; **retirer le voile** (révélation : la main gauche
  saisit l'ourlet de la gaze en bas du cadre, la soulève, la rejette par-dessus la tête, la faux se dresse ; faux
  dressée : la main gauche rejoint le manche, la faux se met en garde, armée haut à droite, et tremble) et
  **remettre le voile** (voile : la main reprend la gaze au-dessus de la tête et la ramène sur le visage, la gaze tombe
  et se balance) faits en #142 ; **coup de faux** (#150 : armé, frappe, essuie ou dépassement et récupération,
  « Geste du coup » plus haut) ; **éblouie** (#150, pour #145 : l'avant-bras gauche levé en travers devant les yeux, du
  bas gauche vers le centre, dos de la main vers la caméra, il cache le quart de la moitié haute de l'écran, centre
  compris ; la vue recule de 0,35 stud et se détourne de 13° vers la gauche, la faux baissée, 1,5 s ; branché par #145,
  debug seulement pour l'instant).
- **Gaze du voile** (#142, `Shared.DeathGauze`, `Client.DeathGauzeView`) : voilée, la Mort voit à travers le voile de
  sa tête, une gaze **épaisse** sur tout l'écran (itération 4, rouverte un peu par #169 : on voit d'abord le tissu, la scène
  derrière ; trame visible, plus épaisse et plus sombre aux bords et dans les plis, qui bouge avec la marche et le
  souffle). L'ourlet suit les doigts de la main qui le tient.
- **Vue voilée** (#69, #142, `Shared.DeathSight`, `Client.DeathSight`) : elle voit peu (#169 : un peu plus qu'à l'itération 4,
  où elle ne voyait plus rien). Un brouillard sombre propre à son client (de 5 à 24 studs) avale tout au-delà ; en deçà,
  murs, sol et obstacles sont des masses sombres et floues, un mur éclairé se lit à une douzaine de studs, un mortel en
  silhouette pâle jusqu'à 6 studs (plus rien à 10) : de quoi se déplacer, pas
  de quoi chasser à vue. Les lumières (lampes, lampadaires, lampes torche) passent à
  travers le tissu en **halos** flous, à toute distance, sauf derrière un mur : ce sont ses repères. Le tout est calé
  sur la gaze qui se lève ou retombe ; révélée, vue normale (sans teinte, brouillard ni halo) ; la teinte « brûlée »
  est gardée pour l'éblouissement (#145). La perception des cœurs (#143) se dessinera **par-dessus** la gaze.
- **Ce que voit un mortel** (#80, #142, `Shared.DeathLook`, `Client.DeathView`, `Client.DeathCues`) : la colonne
  d'ombre de la v1 est retirée ; voilée, **rien** (itération 2 de #142 : le trouble en verre, la fumée et les braises
  de l'itération 1 restaient trop visibles), seulement les traces et, dans un faisceau, un léger trouble (volumes en
  verre qui font onduler l'air dans sa silhouette) ; révélée, le vrai modèle. Révélation vue d'un mortel : la main
  gauche passe sur la capuche et la rabat, la cape se déploie, le vrai modèle apparaît à partir de rien ; voile : la
  cape s'enroule et le corps se dissout jusqu'à disparaître.

## Lumière
La lumière ne bloque plus la Mort : elle **aide à la voir**.
- **Voilée** : invisible, dans le noir comme dans une zone éclairée ; les lampes proches d'elle vacillent faiblement.
- **Lampe torche** (codé, #8) : batterie 40 s, piles cachées sur la carte, faisceau arrêté par les murs. Elle montre
  un léger trouble là où se tient la Mort voilée, de près (codé #142), et éblouira la Mort révélée (#145).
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
- **Mort par Roblox pendant la manche (#48)** : compte comme un coup de faux (marque, ou agonie si déjà marqué) ; codé
  en #144.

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
par `Server.HouseBuilder`, habillée en #165 (voir « Habillage » ci-dessous), relief en Terrain. Elle remplace la maison de la v1,
gardée comme banc d'essai des tests (`tests/fixtures/HouseLayout.luau`). Plan sans Studio : `docs/plan/plan.svg` et
`docs/plan/ferme-3d.html` (`lune run tools/house-map`) ; mesures : `lune run tools/house-report` ; captures :
`docs/captures/` (comparaison avant / après #159 : `docs/captures/v159/` ; habillage de #165 et planche de
références : `docs/captures/v165/`).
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
  vue), 16 rochers, 17 souches, clairières sur 28 % des bois ; verger planté en rangs, haies bocagères. Buissons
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
- **Habillage (#165)** : ferme isolée, ancienne, mal entretenue (planche : `docs/captures/v165/references/`).
  `Shared.FarmStyle` (palette vieillie, familles de bâtiments, habillage des meubles) et `Shared.Envelope` (toits,
  pignons, encadrements, portes de grange, barrière) ; les données d'apparence de `FarmLayout` (`family`, `roofs`,
  `dress`) ne déplacent rien. Familles : corps de ferme en chaux sale sur soubassement de pierre, volets verts, ardoise,
  cheminée ; grange rouge délavé à toit brisé de tôle rouillée, lanterneau, portes coulissantes ; étable en bois gris
  argenté, bardeaux ; maison du commis en planches claires ; hangar en tôle ; atelier en brique et sa remise en bois
  goudronné ; bergerie et porcherie en pierre sèche ; appentis (charretterie, porcherie, poulailler). Silo en béton
  cerclé avec échelle, moulin à ailes en lattes, houppiers et buissons irréguliers, clôture doublée d'une barrière.
  **Rien de l'habillage n'arrête le joueur** : toits, pignons et rehausses arrêtent la vue et la lumière, pas le
  passage (aucun toit ne sert de marchepied) ; encadrements et barrière ne gênent rien ; chaque meuble garde son
  volume plein invisible, qui arrête le joueur et les rayons de vue (attribut `SightBlocker`, lu par
  `Shared.LineOfSight` et `Client.DeathSight`) ; ses blocs visibles ne gênent rien. Raster de `MapMetrics` inchangé au sol (test `FarmStyle.spec`).
- **Budget** : 4 442 Parts après l'habillage (2 426 en blocs gris, × 1,83 ; dont 1 132 pour la forêt hors carte).

## Prototype v2 (objectif : savoir si la chasse est amusante)
- Ferme en blocs gris (#147, #159), puis première passe d'habillage (#165).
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
