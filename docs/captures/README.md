# Captures de la carte

Rendu réel de la ferme dans Studio, depuis des points de vue fixes (`tools/captures.luau`), pour suivre l'évolution de
la carte d'une PR à l'autre. L'historique git de chaque image montre les versions successives (avant #147 : la maison
v1). Plan sans Studio : `docs/plan/`.

| Vue | Capture |
|---|---|
| Ensemble côté portail (jour) | ![](ensemble-portail.jpg) |
| Ensemble côté lisière (jour) | ![](ensemble-lisiere.jpg) |
| Ferme vue de dessus, toits retirés (jour) | ![](dessus.jpg) |
| Corps de ferme, rez-de-chaussée en coupe (jour) | ![](corps-de-ferme-rdc.jpg) |
| Corps de ferme, étage en coupe (jour) | ![](corps-de-ferme-etage.jpg) |
| Grange et mezzanine en coupe (jour) | ![](grange.jpg) |
| Cour, porche et grange, éclairage du jeu (nuit) | ![](nuit-cour.jpg) |
| Ponton et lanterne de l'étang, éclairage du jeu (nuit) | ![](nuit-etang.jpg) |
| Vue aérienne oblique (nuit, jour) | ![](oblique-nuit.jpg) ![](oblique-jour.jpg) |
| Aux yeux (6 studs), apparition des mortels (nuit, jour) | ![](yeux-apparition-nuit.jpg) ![](yeux-apparition-jour.jpg) |
| Aux yeux, dans la cour (nuit, jour) | ![](yeux-cour-nuit.jpg) ![](yeux-cour-jour.jpg) |
| Aux yeux, lisière nord-est (nuit, jour) | ![](yeux-lisiere-nuit.jpg) ![](yeux-lisiere-jour.jpg) |
| Aux yeux, bord du champ de maïs (nuit, jour) | ![](yeux-champ-nuit.jpg) ![](yeux-champ-jour.jpg) |
| Le silo vu du pré du sud, à l'autre bout de la carte (jour, nuit) | ![](repere-jour.jpg) ![](repere-nuit.jpg) |
| Gros plan : corps de ferme et son porche (jour, nuit) | ![](gros-plan-corps-de-ferme.jpg) ![](gros-plan-corps-de-ferme-nuit.jpg) |
| Gros plan : grange, grande porte côté cour (jour, nuit) | ![](gros-plan-grange.jpg) ![](gros-plan-grange-nuit.jpg) |
| Gros plan : silo et bas-côté de la grange, moulin sur sa butte (jour) | ![](gros-plan-silo.jpg) ![](gros-plan-moulin.jpg) |

Comparaison avant / après la disposition de #159 (mêmes angles) : [v159/README.md](v159/README.md) ; avant / après
l'habillage de #165 et planche de références : [v165/README.md](v165/README.md).

Vues de dessus : le haut de l'image est le côté portail (sud). Les vues « jour » remplacent l'éclairage de nuit pour
lire le décor ; seules les vues « nuit » montrent la carte telle qu'en manche.

## Pièces

Une vue par pièce intérieure, calculée depuis `Shared.FarmLayout` : plongée depuis le sud (bas de l'image),
niveaux supérieurs masqués, pièces voisines visibles autour. Une pièce ajoutée au plan a sa vue sans retouche de
l'outil ; la galerie ci-dessous est réécrite par `stamp`. Les zones extérieures sont dans les vues d'ensemble.

<!-- pieces:debut (généré par lune run tools/captures -- stamp) -->

| Pièce | Niveau | Capture |
|---|---|---|
| Salle commune | Rez-de-chaussée | ![](pieces/common.jpg) |
| Séjour | Rez-de-chaussée | ![](pieces/parlour.jpg) |
| Couloir | Rez-de-chaussée | ![](pieces/hall.jpg) |
| Cellier | Rez-de-chaussée | ![](pieces/pantry.jpg) |
| Escalier | Rez-de-chaussée | ![](pieces/stairs.jpg) |
| Arrière-cuisine | Rez-de-chaussée | ![](pieces/scullery.jpg) |
| Palier | Étage | ![](pieces/landing.jpg) |
| Chambre sud | Étage | ![](pieces/bedroomsouth.jpg) |
| Chambre nord | Étage | ![](pieces/bedroomnorth.jpg) |
| Réserve à grain | Étage | ![](pieces/storeroom.jpg) |
| Grange | Rez-de-chaussée | ![](pieces/nave.jpg) |
| Remise à foin | Rez-de-chaussée | ![](pieces/bays.jpg) |
| Mezzanine | Étage | ![](pieces/mezzanine.jpg) |
| Sellerie | Rez-de-chaussée | ![](pieces/tack.jpg) |
| Escalier de la grange | Rez-de-chaussée | ![](pieces/barnstairs.jpg) |
| Étable | Rez-de-chaussée | ![](pieces/stablehall.jpg) |
| Cases de l'étable | Rez-de-chaussée | ![](pieces/stalls.jpg) |
| Fenil | Étage | ![](pieces/loft.jpg) |
| Escalier du fenil | Rez-de-chaussée | ![](pieces/stablestairs.jpg) |
| Laiterie | Rez-de-chaussée | ![](pieces/dairy.jpg) |
| Cuisine du commis | Rez-de-chaussée | ![](pieces/bunkkitchen.jpg) |
| Dortoir | Rez-de-chaussée | ![](pieces/bunkroom.jpg) |
| Lavoir | Rez-de-chaussée | ![](pieces/washroom.jpg) |
| Hangar | Rez-de-chaussée | ![](pieces/hangar.jpg) |
| Atelier | Rez-de-chaussée | ![](pieces/workshop.jpg) |
| Remise à outils | Rez-de-chaussée | ![](pieces/toolshed.jpg) |
| Charretterie | Rez-de-chaussée | ![](pieces/cartshed.jpg) |
| Bergerie | Rez-de-chaussée | ![](pieces/sheepfold.jpg) |
| Grenier | Rez-de-chaussée | ![](pieces/granary.jpg) |
| Porcherie | Rez-de-chaussée | ![](pieces/pigsty.jpg) |
| Poulailler | Rez-de-chaussée | ![](pieces/henhouse.jpg) |
| Cabane | Rez-de-chaussée | ![](pieces/cabin.jpg) |

<!-- pieces:fin -->

## Quand les reprendre

`tools/check.sh` (étape `captures`, aussi en CI) échoue dès qu'une source de la carte a changé depuis la dernière prise
(`sources.sha256` : FarmLayout, HouseGeometry, HouseStyle, FarmStyle, Envelope, NightLighting, HouseBuilder,
NightAmbience), ou qu'une vue
n'a pas d'image (pièce ajoutée). La PR qui change la carte reprend donc les captures avant de merger.

## Procédure (Studio via le MCP, sous le verrou)

1. `.\scripts\dth-worktree.ps1 <branche> -AcquireStudio`, puis lancer le Play (`start_stop_play`).
2. `lune run tools/captures -- install` imprime la mise en scène : l'exécuter une fois avec `execute_luau`, contexte
   `Server` (elle installe `_G.DeathCapture`, gardé jusqu'à l'arrêt du Play).
3. `lune run tools/captures -- list` : les vues groupées par scène. Pour chaque groupe, exécuter sa ligne `scène`
   (`execute_luau`, `Server`), puis pour chaque vue `screen_capture` avec ses `camera_position` et
   `look_at_position` ; le MCP enregistre un jpg et donne son chemin.
4. Arrêter le Play, `-ReleaseStudio`.
5. `lune run tools/captures -- save <vue> <jpg> [<vue> <jpg> ...]`, puis `lune run tools/captures -- stamp`, et
   regarder les images avant de commiter (cadrage, éléments masqués).

Images en Git LFS (`.gitattributes`). Un nouveau point de vue fixe s'ajoute dans `VIEWS` (`tools/captures.luau`) et
dans le premier tableau.
