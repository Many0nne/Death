# Ferme : avant / après l'habillage de #165

Comparaison figée : la ferme en blocs gris de #159 (`avant/`) et sa première passe d'habillage (`apres/`), mêmes
points de vue, prises dans Studio (`tools/captures.luau`). Planche de références : [references/README.md](references/README.md).
Captures à jour de la carte : [../README.md](../README.md).

Les vues « jour » remplacent l'éclairage du jeu pour lire le décor ; seules les vues « nuit » montrent la carte telle
qu'en manche.

## Gros plans

| Vue | Avant (#159) | Après (#165) |
|---|---|---|
| Corps de ferme et son porche, jour | ![](avant/gros-plan-corps-de-ferme.jpg) | ![](apres/gros-plan-corps-de-ferme.jpg) |
| Corps de ferme et son porche, nuit | ![](avant/gros-plan-corps-de-ferme-nuit.jpg) | ![](apres/gros-plan-corps-de-ferme-nuit.jpg) |
| Grange, grande porte côté cour, jour | ![](avant/gros-plan-grange.jpg) | ![](apres/gros-plan-grange.jpg) |
| Grange, grande porte côté cour, nuit | ![](avant/gros-plan-grange-nuit.jpg) | ![](apres/gros-plan-grange-nuit.jpg) |
| Silo et bas-côté de la grange, jour | ![](avant/gros-plan-silo.jpg) | ![](apres/gros-plan-silo.jpg) |
| Moulin sur sa butte, jour | ![](avant/gros-plan-moulin.jpg) | ![](apres/gros-plan-moulin.jpg) |

## Vues de #159

| Vue | Avant (#159) | Après (#165) |
|---|---|---|
| Aérienne oblique, nuit | ![](avant/oblique-nuit.jpg) | ![](apres/oblique-nuit.jpg) |
| Aérienne oblique, jour | ![](avant/oblique-jour.jpg) | ![](apres/oblique-jour.jpg) |
| Aux yeux, apparition des mortels, nuit | ![](avant/yeux-apparition-nuit.jpg) | ![](apres/yeux-apparition-nuit.jpg) |
| Aux yeux, apparition des mortels, jour | ![](avant/yeux-apparition-jour.jpg) | ![](apres/yeux-apparition-jour.jpg) |
| Aux yeux, dans la cour, nuit | ![](avant/yeux-cour-nuit.jpg) | ![](apres/yeux-cour-nuit.jpg) |
| Aux yeux, dans la cour, jour | ![](avant/yeux-cour-jour.jpg) | ![](apres/yeux-cour-jour.jpg) |
| Aux yeux, lisière nord-est, nuit | ![](avant/yeux-lisiere-nuit.jpg) | ![](apres/yeux-lisiere-nuit.jpg) |
| Aux yeux, lisière nord-est, jour | ![](avant/yeux-lisiere-jour.jpg) | ![](apres/yeux-lisiere-jour.jpg) |
| Aux yeux, bord du champ de maïs, nuit | ![](avant/yeux-champ-nuit.jpg) | ![](apres/yeux-champ-nuit.jpg) |
| Aux yeux, bord du champ de maïs, jour | ![](avant/yeux-champ-jour.jpg) | ![](apres/yeux-champ-jour.jpg) |
| Le silo vu du pré du sud-ouest, jour | ![](avant/repere-jour.jpg) | ![](apres/repere-jour.jpg) |
| Le silo vu du pré du sud-ouest, nuit | ![](avant/repere-nuit.jpg) | ![](apres/repere-nuit.jpg) |

## Mesures (`lune run tools/house-report`)

| Mesure | Avant (#159) | Après (#165) |
|---|---|---|
| Cellules de 57 studs avec structure | 24 / 36 (67 %) | 24 / 36 (67 %) |
| Structures, écart minimal entre deux fortes | 15 fortes, 8 faibles ; 16 studs | inchangé |
| Plus grande distance à un obstacle de vue de 8 studs | 41 studs | 41 studs |
| Lignes de vue au-delà de 115 studs | 0,17 % ; plus longue 262 studs | inchangé |
| Traversée apparitions → sortie | 374 à 387 studs (23,4 à 24,2 s) | inchangé |
| Repères hauts vus depuis les points dehors | 44 % | **37 %** (toits à pans, seuil des tests : 35 %) |
| Parts | 2 426 | 4 461 (× 1,84) |
| Parts qui arrêtent le joueur | 1 422 | 1 507 (+85 : soubassements, découpés dans l'épaisseur des façades existantes) |
| FPS en Play Solo (Studio, fenêtre sans focus) | 15 | 36 (non comparable : fenêtre et charge du poste différentes) |

Le raster de `MapMetrics` (cases praticables, obstacles de vue au sol) est identique avec et sans habillage
(`tests/specs/FarmStyle.spec.luau`) : la carte se joue comme en blocs gris.
