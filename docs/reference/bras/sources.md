# Bras squelettique de référence : sources, mesures et comparaison (#119)

Référence anatomique **neutre** (adulte, pas de stylisation « Mort ») du bras droit, de l'humérus au bout des doigts, pour
juger les bras et mains de la Mort (#110, #115, #111). Ce n'est pas un asset du jeu : rien ne part dans Studio.

| Fichier | Rôle |
|---|---|
| `docs/reference/bras-squelette.html` | Modèle écrit en code (champs de distance maillés en « surface nets »), curseurs d'articulations, préréglages, noms au survol, export `.glb` de la pose courante. S'ouvre directement dans un navigateur. |
| `docs/reference/bras/bras-squelette.glb` | Les 30 os en position anatomique (mètres, un nœud par os ; `extras` : nom, longueur mesurée, cote source). |
| `tools/bras-squelette/export-glb.mjs` | Écrit le `.glb` sans navigateur (relit le bloc `modele` de la page) et, avec `--poses <dossier>`, un `.glb` par préréglage. |
| `tools/blender/compare_bras.py` | Compare au scan, mesure, teste les interpénétrations, rend `captures/` et réécrit le bloc « mesures » ci-dessous. |
| `tools/bras-squelette/fit-sections.mjs` | Ajuste les sections des diaphyses (humérus, ulna, radius) sur le scan aligné et réécrit le bloc `sections` de la page. |
| `tools/bras-squelette/fit-grip.mjs` | Place le manche de 35 mm et cherche les angles des doigts et du pouce de la prise « manche ». |
| `docs/reference/bras/captures/` | Rendus : `scan-<os>-<vue>.png` (modèle, scan, superposition), `scan-coude-*.png` (gros plan du coude assemblé), `pose-<pose>-<vue>.png` (la prise « manche » avec son cylindre). |

Repère : X vers la gauche du sujet (médial pour ce bras droit), Y vers le haut, Z vers l'avant ; mm dans la page, m dans
les `.glb` (axes glTF : le sujet regarde +Z). Position anatomique : coude tendu, avant-bras en supination, paume en avant.

## Cotes anthropométriques (sources des longueurs)

**Os longs** : Mall G., Hubig M., Büttner A., Kuznik J., Penning R., Graw M. *Sex determination and estimation of stature
from the long bones of the arm.* Forensic Science International 2001 ; 117(1-2) : 23-30.
[doi:10.1016/S0379-0738(00)00445-X](https://doi.org/10.1016/S0379-0738(00)00445-X), PMID 11230943. Os secs des instituts
d'anatomie de Munich et Cologne (1994-1998), 143 adultes (64 hommes, 79 femmes), âge moyen 79 ans, Allemagne. Valeurs
**hommes** retenues (moyennes du résumé) :

| Mesure | Hommes | Femmes | Modèle |
|---|---:|---:|---|
| Longueur maximale de l'humérus | 334 mm | 307 mm | cote de longueur |
| Diamètre vertical de la tête humérale | 50 mm | 44 mm | sphère de 24,5 mm de rayon, calotte de ≈ 150° |
| Largeur bi-épicondylienne | 66 mm | 58 mm | 68,0 mm mesurés (scan mis à l'échelle : 68,6) |
| Longueur maximale de l'ulna | 265 mm | 238 mm | cote de longueur |
| Largeur proximale / distale de l'ulna | 34 / 22 mm | 29 / 18 mm | forme (non mesurée sur le modèle) |
| Longueur maximale du radius | 246 mm | 220 mm | cote de longueur |
| Diamètre de la tête radiale | 26 mm | 22 mm | disque de 25 mm |
| Largeur distale du radius | 36 mm | 32 mm | 35,0 mm mesurés, styloïde comprise (scan mis à l'échelle : 33,2) |

**Main** : Buryanov A., Kotiuk V. *Proportions of hand segments.* International Journal of Morphology 2010 ; 28(3) :
755-758. [doi:10.4067/S0717-95022010000300015](https://doi.org/10.4067/S0717-95022010000300015). Radiographies de face
des mains de 66 adultes de 19 à 78 ans sans pathologie osseuse (Kiev, Ukraine), **sexes non séparés**, longueurs
interarticulaires, moyennes de la main droite (tableau I) :

| Rayon | Métacarpien | Phalange proximale | Phalange moyenne | Phalange distale |
|---|---:|---:|---:|---:|
| I (pouce) | 46,22 ± 3,94 | 31,57 ± 3,13 | — | 21,67 ± 1,60 |
| II (index) | 68,12 ± 6,27 | 39,78 ± 4,94 | 22,38 ± 2,51 | 15,82 ± 2,26 |
| III (majeur) | 64,60 ± 5,38 | 44,63 ± 3,81 | 26,33 ± 3,00 | 17,40 ± 1,85 |
| IV (annulaire) | 58,00 ± 5,06 | 41,37 ± 3,87 | 25,65 ± 3,29 | 17,30 ± 2,22 |
| V (auriculaire) | 53,69 ± 4,36 | 32,74 ± 2,77 | 18,11 ± 2,54 | 15,96 ± 2,45 |

Le tableau I est mal découpé à l'extraction du PDF ; l'attribution des colonnes a été vérifiée par le tableau II
(rapports aux phalanges distales : II = 1 / 1,4 / 2,5 / 4,3, III = 1 / 1,5 / 2,6 / 3,7, etc.).

**Main masculine (itération 2)** : os longs et main doivent venir de la même population (adulte masculin). Aucune série
masculine complète et fiable par rayon n'a été trouvée (métacarpiens et phalanges, cinq rayons) : Case & Ross 2007
(collection Terry, doi:10.1111/j.1556-4029.2006.00365.x) ne publie que des fonctions discriminantes dans son résumé,
Osnaya-Moreno et al. 2025 (Cureus, doi:10.7759/cureus.82659, Mexique) ne donne que les métacarpiens et ses tableaux sont
incohérents (colonnes recopiées, sexes inversés), Santoso et al. 2026 (J Musculoskelet Surg Res, doi:10.25259/JMSR_36_2026,
Indonésie) une population plus petite. Repli : les longueurs de Buryanov sont mises à l'échelle du rapport 3e métacarpien /
radius du scan BodyParts3D (homme), **HS = 68,55 / 238,28 × 246 / 64,6 = 1,095** ; toute la main (os, carpe, pivots) est
agrandie de HS autour du poignet. La colonne « Source » du tableau des mesures donne donc Buryanov × 1,095. Pour
mémoire, le rapport hommes / moyenne des deux sexes du radius chez Mall (246 / 233) vaudrait 1,056.

**Carpe et dimensions transverses** (largeurs des bases, diaphyses, têtes) : pas de source chiffrée. Largeurs des os de
la main réglées sur le scan aligné (rapports tête / diaphyse / base mesurés sur MC II, MC III, MC V, P1 II et III,
P2 II et III, P3 III) et sur les planches de Gray ; les os du carpe n'entrent pas dans le critère des 5 %.

**Diaphyses (itération 2)** : les sections de l'humérus, de l'ulna et du radius suivent le scan aligné (15 à 18 coupes
par os, rayon en série de Fourier d'ordre 3 autour du centre de la coupe : ellipse et part triangulaire). Les épiphyses,
les tubérosités et les surfaces articulaires restent des formes posées à la main.

**Coude, cotes mesurées sur le modèle** (scan aligné et mis à l'échelle entre parenthèses) : épicondyle médial au-delà de
la trochlée 12,9 mm (14,5) ; bas de la trochlée sous l'épicondyle médial 12,1 mm (12,1), sous le latéral 11,2 mm (9,0) ;
cloison entre fosses coronoïdienne et olécranienne 5,6 mm au plus mince ; profondeur de la fosse coronoïdienne ≈ 4 à
5 mm et de la fosse olécranienne ≈ 12 mm sous la surface de la palette ; styloïde radiale large de 11,5 mm à 6 mm de sa
pointe (18,0).

## Maillages de comparaison (scan, jamais versionnés)

**BodyParts3D**, version 3.0 (2013-04-11), Database Center for Life Science (DBCLS, Japon), licence **CC BY-SA 2.1 JP**
(« BodyParts3D, Copyright © 2008 Life Science Integrated Database Center licensed by CC Display-Inheritance 2.1 Japan »).
Mitsuhashi N. et al., *BodyParts3D: 3D structure database for anatomical concepts*, Nucleic Acids Research 2009 ; 37 :
D782-D785. Récupérés depuis le miroir GitHub `Kevin-Mattheus-Moerman/BodyParts3D` (commit
`2c83c698788cff57f6317bddcf712e7acfbea7d8`, `assets/BodyParts3D_data/stl/FMA<id>.stl`, un os par fichier, en mm), dans
`%TEMP%\dth119-bp3d\stl` (hors dépôt, données non fiables : seulement lues par Blender). Os droits : humérus FMA23130,
radius FMA23464, ulna FMA23467, scaphoïde 24435, lunatum 24437, triquétrum 24439, pisiforme 24441, trapèze 24443,
trapézoïde 23725, capitatum 24446, hamatum 24448, métacarpiens 24464/24466/24468/24470/24472, phalanges proximales
24450 à 24454, moyennes 24455 à 24458, distales 24459 à 24463. Z-Anatomy n'a pas été utilisé (ses os dérivent en partie
de BodyParts3D).

Le scan sert à comparer et, depuis l'itération 2, à régler les sections des diaphyses et les largeurs des os de la main
(demande de l'orchestrateur) ; aucun maillage n'en est copié. Il vient d'un seul sujet ; ses longueurs (colonne « Scan »
ci-dessous) diffèrent des moyennes citées, d'où la mise à l'échelle avant superposition.

## Planches de reliefs

Gray's Anatomy (1918, domaine public, Wikimedia Commons) : Gray207 et 208 (humérus, faces antérieure et postérieure),
Gray212 (ulna proximale, face latérale), Gray213 et 214 (avant-bras, faces antérieure et postérieure), Gray219 et 220
(main, faces palmaire et dorsale). Copies et apport de chacune : `worktrees/.briefs/119-refs/README.md` (hors dépôt).

## Rejouer

```bash
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
node tools/bras-squelette/export-glb.mjs --poses "$TEMP/dth119-poses"
# Sections des diaphyses (deux passes : l'alignement du scan dépend du modèle)
"$B" -b --factory-startup --python tools/blender/compare_bras.py -- --bp3d "$TEMP/dth119-bp3d/stl" \
  --poses "$TEMP/dth119-poses" --skip-poses --no-render --dump "$TEMP/dth119-aligned"
node tools/bras-squelette/fit-sections.mjs "$TEMP/dth119-aligned"
# Prise « manche » : affiche le manche retenu et le préréglage à reporter dans la page
node tools/bras-squelette/fit-grip.mjs
# Rendus, mesures et bloc ci-dessous (--before : mesures d'une version précédente, pour le tableau avant / après)
node tools/bras-squelette/export-glb.mjs --poses "$TEMP/dth119-poses"
"$B" -b --factory-startup --python tools/blender/compare_bras.py -- --bp3d "$TEMP/dth119-bp3d/stl" \
  --poses "$TEMP/dth119-poses" [--before avant.json] [--json apres.json]
```

## Mesures

<!-- mesures:debut (écrit par tools/blender/compare_bras.py, ne pas modifier à la main) -->

| Os | Modèle (mm) | Source (mm) | Écart | Scan BP3D (mm) | Écart moyen scan→modèle / modèle→scan (mm) | 95e centile (mm) | Maximum (mm) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Humérus | 333.6 | 334 | -0.1 % | 309.8 | 1.56 / 1.35 | 4.89 | 9.84 |
| Radius | 246.8 | 246 | +0.3 % | 238.3 | 0.93 / 0.90 | 3.38 | 6.42 |
| Ulna | 264.8 | 265 | -0.1 % | 255.7 | 1.42 / 1.08 | 4.82 | 13.53 |
| Scaphoïde | 27.0 | — | — | 25.3 | 0.84 / 1.01 | 3.07 | 4.53 |
| Lunatum | 24.4 | — | — | 17.5 | 1.24 / 1.42 | 3.43 | 4.42 |
| Triquétrum | 18.3 | — | — | 16.9 | 0.79 / 1.54 | 3.92 | 5.41 |
| Pisiforme | 11.8 | — | — | 12.1 | 0.28 / 0.28 | 0.88 | 1.14 |
| Trapèze | 24.5 | — | — | 22.7 | 1.01 / 2.11 | 5.52 | 7.07 |
| Trapézoïde | 19.2 | — | — | 17.2 | 0.88 / 1.89 | 5.05 | 6.88 |
| Capitatum | 28.2 | — | — | 23.8 | 1.53 / 2.23 | 6.03 | 8.37 |
| Hamatum | 33.5 | — | — | 23.0 | 2.15 / 1.44 | 6.92 | 8.63 |
| Métacarpien I | 50.6 | 50.61 | -0.0 % | 47.9 | 0.75 / 0.82 | 2.01 | 2.90 |
| Métacarpien II | 72.2 | 74.59 | -3.2 % | 71.6 | 0.94 / 1.15 | 2.95 | 4.59 |
| Métacarpien III | 68.2 | 70.74 | -3.5 % | 68.5 | 1.02 / 1.24 | 2.91 | 6.02 |
| Métacarpien IV | 61.8 | 63.51 | -2.7 % | 61.3 | 0.94 / 1.11 | 2.67 | 3.39 |
| Métacarpien V | 59.2 | 58.79 | +0.6 % | 56.7 | 0.73 / 0.86 | 2.19 | 4.49 |
| Phalange proximale (pouce) | 34.5 | 34.57 | -0.1 % | 31.2 | 0.55 / 0.58 | 1.66 | 3.53 |
| Phalange proximale (index) | 43.8 | 43.56 | +0.6 % | 40.5 | 0.59 / 0.77 | 1.82 | 2.47 |
| Phalange proximale (majeur) | 49.3 | 48.87 | +1.0 % | 45.0 | 0.71 / 0.90 | 2.24 | 2.72 |
| Phalange proximale (annulaire) | 45.6 | 45.3 | +0.6 % | 42.1 | 0.61 / 0.87 | 2.13 | 2.61 |
| Phalange proximale (auriculaire) | 35.6 | 35.85 | -0.6 % | 34.5 | 0.46 / 0.60 | 1.51 | 2.19 |
| Phalange moyenne (index) | 24.6 | 24.51 | +0.2 % | 25.5 | 0.67 / 1.01 | 2.26 | 3.31 |
| Phalange moyenne (majeur) | 29.1 | 28.83 | +0.9 % | 30.6 | 0.66 / 1.15 | 3.90 | 4.66 |
| Phalange moyenne (annulaire) | 28.3 | 28.09 | +0.6 % | 30.1 | 0.68 / 1.01 | 2.20 | 2.65 |
| Phalange moyenne (auriculaire) | 19.5 | 19.83 | -1.5 % | 22.5 | 0.75 / 1.51 | 3.44 | 4.35 |
| Phalange distale (pouce) | 23.8 | 23.73 | +0.4 % | 24.9 | 0.42 / 0.51 | 1.39 | 2.01 |
| Phalange distale (index) | 17.3 | 17.32 | -0.2 % | 19.4 | 0.37 / 0.65 | 1.97 | 2.62 |
| Phalange distale (majeur) | 19.1 | 19.05 | +0.2 % | 18.6 | 0.32 / 0.38 | 1.26 | 1.79 |
| Phalange distale (annulaire) | 18.9 | 18.94 | -0.4 % | 15.8 | 0.30 / 0.33 | 0.98 | 1.58 |
| Phalange distale (auriculaire) | 17.3 | 17.48 | -0.8 % | 16.8 | 0.27 / 0.47 | 1.16 | 1.52 |

Écart maximal aux sources : **3.5 %**. Longueur mesurée : étendue maximale des sommets le long de l'axe principal (ACP) de chaque os. Écart de surface : distance moyenne d'un point du scan, aligné (ICP rigide, mis à l'échelle de la longueur du modèle), à la surface du modèle, et inversement ; 95e centile et maximum : le plus grand des deux sens.
Main entière : scans replacés par similitude sur les centres des 27 os (échelle 1.106).

| Pose | Distance minimale entre os | Paire | Paires sécantes | Radius–ulna (min) |
|---|---:|---|---:|---:|
| manche | 0.53 mm | Humérus – Ulna | 0 | 0.91 mm |
| poing | 0.29 mm | Humérus – Ulna | 0 | 0.89 mm |
| pronation | 0.29 mm | Humérus – Ulna | 0 | 0.91 mm |
| repos | 0.29 mm | Humérus – Ulna | 0 | 0.89 mm |

Prise « manche » : distance de chaque os au manche (Ø 35 mm), aucun contact si > 0.

| Os | Distance au manche | Triangles sécants |
|---|---:|---:|
| Métacarpien II | 6.34 mm | 0 |
| Métacarpien III | > 8 mm | 0 |
| Métacarpien IV | 6.90 mm | 0 |
| Métacarpien V | 3.06 mm | 0 |
| Phalange distale (annulaire) | 2.12 mm | 0 |
| Phalange distale (auriculaire) | 1.83 mm | 0 |
| Phalange distale (index) | 1.92 mm | 0 |
| Phalange distale (majeur) | 1.81 mm | 0 |
| Phalange distale (pouce) | 4.43 mm | 0 |
| Phalange moyenne (annulaire) | 1.67 mm | 0 |
| Phalange moyenne (auriculaire) | 2.84 mm | 0 |
| Phalange moyenne (index) | 1.12 mm | 0 |
| Phalange moyenne (majeur) | 2.36 mm | 0 |
| Phalange proximale (annulaire) | 1.91 mm | 0 |
| Phalange proximale (auriculaire) | 1.67 mm | 0 |
| Phalange proximale (index) | 1.75 mm | 0 |
| Phalange proximale (majeur) | 1.91 mm | 0 |
| Phalange proximale (pouce) | 2.03 mm | 0 |

Os longs, écart au scan aligné avant / après l'itération 2 (95e centile et maximum : le plus grand des deux sens) :

| Os | Moyenne avant | Moyenne après | 95e centile avant | 95e centile après | Maximum avant | Maximum après |
|---|---:|---:|---:|---:|---:|---:|
| Humérus | 2.04 | 1.46 | 6.14 | 4.89 | 9.58 | 9.84 |
| Radius | 1.97 | 0.91 | 5.90 | 3.38 | 7.59 | 6.42 |
| Ulna | 2.44 | 1.25 | 7.25 | 4.82 | 12.63 | 13.53 |

<!-- mesures:fin -->

## Articulations

| Articulation | Axe | Plage du curseur |
|---|---|---|
| Coude (flexion) | axe de la trochlée, incliné de 6° (angle de port 12° en extension) | 0 à 140° (butée : coronoïde et tête radiale dans leurs fosses) |
| Prono-supination | centre du capitulum → centre de la tête ulnaire ; le radius (et la main) tourne autour de l'ulna | −80° (supination, repos anatomique) à +80° |
| Poignet | centre de la tête du capitatum : flexion/extension, inclinaison radiale/ulnaire | −70 à +80°, −20 à +35° |
| Métacarpo-phalangiennes II-V | centre de la tête du métacarpien : flexion, écartement | −20 à 90°, −15 à 20° |
| Interphalangiennes | axe des condyles de la tête | IPP 0 à 110°, IPD 0 à 80° |
| Pouce | trapézo-métacarpienne (selle) : abduction palmaire, flexion, opposition (abduction + flexion + rotation axiale) ; MCP et IP | voir la page |

Surfaces articulaires congruentes par construction : chaque base est creusée par la tête voisine (sphère ou surface de
révolution centrée sur le pivot) avec un interligne de 1,2 mm, ce qui garde l'écart constant quand l'articulation tourne.
Les formes qui ne sont pas de révolution sont creusées par **balayage** : l'ulna par la palette humérale sur toute la
flexion (pas de 7°) et par le radius proximal sur toute la prono-supination (pas de 16°), la palette humérale par la tête
radiale sur toute la flexion, la base de chaque phalange par le col de la tête voisine sur toute sa flexion (pas de 10°).

## Limites

- Os secs idéalisés : pas de cartilage (interligne vide de 1,2 mm), pas de sésamoïdes, carpe rigide (le poignet tourne
  d'un bloc autour de la tête du capitatum, sans glissement entre les rangées).
- Selle trapézo-métacarpienne approchée par une calotte sphérique (articulation à deux axes, facette non hyperbolique).
- Reliefs fins (insertions musculaires, foramens nourriciers, gouttières des extenseurs) absents ou très atténués.
- Transverses non sourcées pour la main et le carpe (planches et scan seulement).
- Écart au scan des épiphyses : au 95e centile, l'humérus et l'ulna restent au-dessus de 3 mm (voir le tableau avant /
  après) ; les écarts restants sont à la palette humérale (le scan est plus large de 6 à 8 mm au niveau de la trochlée et
  du capitulum) et à l'olécrane et au coronoïde. Le scan est un seul sujet mis à l'échelle de la longueur du modèle.
- Main mise à l'échelle masculine par le rapport d'un seul scan, faute de série masculine publiée par rayon.
