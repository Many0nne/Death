# Règles de disposition des cartes (#159)

Principes des cartes d'horreur asymétrique, chiffrés en studs pour la ferme (`src/shared/FarmLayout.luau`). On applique
des principes, on ne recopie aucune carte. Les mesures viennent de `lune run tools/house-report` et des tests
(`tests/specs/FarmLayout.spec.luau`) ; elles se refont à chaque changement de la carte.

Conversion : 1 m ≈ 3,57 studs (un personnage Roblox de 5 studs ≈ 1,8 m). « Estimation » : règle déduite des sources,
pas un chiffre publié.

## Faits sourcés

Sources surtout communautaires : Behaviour (Dead by Daylight) ne publie pas de chiffres officiels.

| Fait | Valeur | Source |
|---|---|---|
| Unité de mesure des cartes DbD | 8 × 8 m (≈ 29 × 29 studs) | wiki DbD (wiki.gg, « Realms ») |
| Carte moyenne DbD | 144 unités ≈ 9 200 m² ≈ 96 m de côté (≈ 343 studs) ; plus petite ≈ 6 300 m², plus grande 1v4 ≈ 11 300 m² | idem |
| Carte de maïs (Rotten Fields) | ≈ 10 240 m² | idem |
| Vitesses DbD | survivant 4,0 m/s (14,3 studs/s), tueur 4,6 m/s (16,4 studs/s), rapport 1,15 | wiki DbD |
| Rayon de terreur | 32 m (114 studs) | wiki DbD |
| Traversée d'une carte moyenne | ≈ 24 s (diagonale ≈ 34 s) | calcul sur les chiffres ci-dessus |
| Tiles DbD | 16 × 16, 16 × 32, 32 × 32 m (57, 57 × 114, 114 × 114 studs) : boucle, colline, ou espace vide avec arbres et rochers ; tournés et réarrangés à chaque partie ; repères et remise fixes | analyses communautaires des tiles (Hens333, guides de « tile ») |
| « Dead zone » | plusieurs tiles faibles côte à côte ; à l'inverse, des tiles forts enchaînés (« god chains ») sont critiqués | idem |
| Générateurs DbD | tirage parmi des emplacements candidats, rayon d'exclusion autour des déjà posés, nouveau tirage si le dernier ne trouve pas de place | idem |
| Cartes de maïs | jugées pauvres : « rien au milieu sauf la remise et le maïs », navigation pénible en poursuite ; le maïs bloque la vue du chasseur | retours de joueurs (forums, Reddit) |
| Texas Chain Saw | critiqué faute de repères (cartes impossibles à naviguer) et pour des lignes de vue dégagées partout dehors | critiques et retours de joueurs |
| In Silence | forêt sombre et brumeuse, difficile de se repérer ; les zones éclairées sont dangereuses | idem |
| Placement naturel | disque de Poisson (Bridson 2007 : distance minimale r, grille r/√2, k = 30 essais, candidats dans [r, 2r]) ; densité variable r(x) modulée par un bruit basse fréquence ; multi-classe sans chevauchement ; zones interdites | R. Bridson, *Fast Poisson Disk Sampling in Arbitrary Dimensions*, SIGGRAPH 2007 ; littérature de génération procédurale |

## Règles retenues pour la ferme

Toutes sont des **estimations** à confirmer en jeu (sprint review). Mesures : ferme de #159, `tools/house-report`.

| # | Règle | Valeur en studs | Mesuré (#159) | Avant (#147) |
|---|---|---|---|---|
| 1 | Taille : dans la moyenne du genre (la Mort voilée est 1,35× plus rapide qu'un mortel : rapetisser l'avantagerait) | ~340 × 340 | 340 × 340 | 340 × 340 |
| 2 | Raisonner la densité par cellules | ~57 × 57 (36 cellules) | 6 × 6 cellules | idem |
| 3 | Part des cellules jouables avec une structure de poursuite (bâtiment, meule, tas de bois, carcasse, silo, moulin…) | ~60 % | 67 % (24 sur 36) | 20 % |
| 4 | Pas de zone morte : distance maximale d'un point dehors au plus proche obstacle qui coupe la vue (au moins 8 studs de haut) | ≤ ~115 | 41 | 56 |
| 5 | Pas deux structures fortes collées : un espace faible entre elles | écart ≥ 15 | 16 (bergerie, étable) | 50 |
| 6 | Dedans / dehors : ~70 % dehors, au moins 3 bâtiments praticables à l'intérieur sérieux | ~70 % | 72,1 % (chaque sol compté une fois ; 68,4 % selon la mesure de #147) | 88,3 % (85,8 %) |
| 7 | Pièces d'objectif : rayon d'exclusion entre deux pièces d'une manche, loin du bord, tirage à la DbD | ≥ 150 entre pièces, ≥ 60 du bord | 154 à 284 entre pièces (200 tirages, tous complets) ; 60 au plus près du bord | non tenu |
| 8 | Camionnette au centre ou près d'un axe, loin de chaque pièce | ≥ 120 | 120 au plus près ; à 21 studs du centre | 55 |
| 9 | Aucune ligne de vue dégagée trop longue ; obstacles de vue d'au moins 8 studs | ≤ ~115 | 0,17 % des rayons au-delà (la plus longue : 262, vers le flanc d'une butte) | 22,4 % (449) |
| 10 | Repères : un ou deux éléments hauts visibles de loin ; 3 à 4 repères locaux ; une lumière par grande zone | ≥ 40 de haut | silo 60 (+ feu au sommet), moulin 41 sur une butte de 11 ; vus de 37 % des points dehors (44 % avant les toits à pans de #165) ; repères locaux : arbre mort, tilleul, épouvantail, calvaire, ponton ; 8 lampes dehors, une par quart au moins | aucun |
| 11 | Arbres : disque de Poisson à rayon variable, bosquets et clairières, plus de grille | 12 à 14 en bosquet, 25 à 40 en lisière ; clairières ~25 à 30 % des bois | 12 à 36 ; clairières 28 % ; graine fixe | grille |
| 12 | Dégager devant chaque porte et autour de chaque structure ; arbres, rochers, buissons sans chevauchement | 15 | 15 (zones interdites du placement) | — |
| 13 | Relief : 2 à 3 buttes là où la vue porterait trop loin, pentes franchissables | 8 à 12 de haut, 60 à 100 de large | 2 buttes : 11 sur 76 (pente 24°), 8 sur 60 (23°) | aucune |
| 14 | Maïs : bandes, jamais la majorité de la carte | 6 à 8 de haut, 30 à 60 de large | 2 bandes de 48 × 38 et 48 × 36, 8 de haut | 4 carrés |
| 15 | Tout se vérifie par mesure : traversée, distance aux structures, lignes de vue | — | apparitions → sortie 374 à 387 studs (23,4 à 24,2 s à 16 studs/s) ; diagonale 500 studs (31,3 s) | 358 à 374 (22,3 à 23,4 s) |

## Comment c'est mesuré

- **Part dehors** (`MapMetrics.outdoorShare`) : surface des zones extérieures moins l'eau, sur la somme avec les sols des
  bâtiments, chaque sol compté une fois (une nef sur deux niveaux n'a qu'un sol). La mesure de #147 comptait une pièce à
  chaque niveau qu'elle traverse ; les deux sont dans le rapport.
- **Raster au sol** (`MapMetrics.raster`) : un stud de côté ; relief, sommet des obstacles posés au sol (murs,
  clôtures, troncs, meubles, rochers, buissons, maïs, repères ; un bâtiment vu du dehors est opaque jusqu'au toit),
  houppiers (bas et haut), obstacles au passage.
- **Lignes de vue** (`MapMetrics.castRay`) : depuis chaque point dehors d'une grille de 4 studs, 64 directions, yeux à
  5 studs au-dessus du sol. Une cible debout est vue si la droite des yeux aux yeux passe au-dessus de tout ce qui
  précède (balayage d'horizon) et ne traverse aucun feuillage.
- **Zones mortes** (`MapMetrics.deadZone`) : transformée de distance depuis les obstacles d'au moins 8 studs.
- **Cellules** (`MapMetrics.cells`) : une cellule contient une structure si le centre d'une structure y tombe ou si un
  bâtiment en couvre au moins un quart. Structures : bâtiments, silo, moulin, meubles extérieurs marqués `structure`.
- **Traversée** (`MapMetrics.walkDistance`) : plus court chemin au sol sur une grille de 2 studs, gabarit des bots
  (1,5 stud de rayon).
- **Objectifs** : `Shared.Escape.drawObjectiveSpots` (tirage), `GameConfig.OBJECTIVE_*` (distances).

## Outils

- `lune run tools/house-report` : toutes les mesures ci-dessus.
- `lune run tools/house-haies` : propose les buissons qui cassent les lignes de vue restantes (couverture gloutonne
  des rayons trop longs), à recopier dans `FarmLayout.BREAKERS` après un changement de la carte.
- `lune run tools/house-map` : plan (`docs/plan/plan.svg`, cellules de 57 studs, structures, buttes) et vue 3D.

## Limites connues

- Les dernières vues longues (0,17 % des rayons) visent les flancs des buttes : une cible en hauteur se voit par-dessus
  buissons et maïs. Les fourrés en couronne autour des sommets en coupent la plupart.
- Les repères hauts se voient depuis 37 % des points dehors (44 % avec des toits plats, avant #165) : bois, bâtiments
  et buissons les cachent de près ; les toits à pans de l'habillage en cachent un peu plus (pentes douces sur les
  bâtiments bas pour rester au-dessus du seuil de 35 % des tests). Le feu au sommet du silo aide la nuit.
- Le nombre de cellules avec structure compte une structure par centre : un grand bâtiment qui chevauche deux cellules
  ne compte dans la seconde que s'il en couvre un quart.
