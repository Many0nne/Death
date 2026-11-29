# Bras squelettique de référence : sources, mesures et comparaison (#119)

Référence anatomique **neutre** (adulte, pas de stylisation « Mort ») du bras droit, de l'humérus au bout des doigts, pour
juger les bras et mains de la Mort (#110, #115, #111). Ce n'est pas un asset du jeu : rien ne part dans Studio.

| Fichier | Rôle |
|---|---|
| `docs/reference/bras-squelette.html` | Modèle écrit en code (champs de distance maillés en « surface nets »), curseurs d'articulations, préréglages, noms au survol, export `.glb` de la pose courante. S'ouvre directement dans un navigateur. |
| `docs/reference/bras/bras-squelette.glb` | Les 30 os en position anatomique (mètres, un nœud par os ; `extras` : nom, longueur mesurée, cote source). |
| `tools/bras-squelette/export-glb.mjs` | Écrit le `.glb` sans navigateur (relit le bloc `modele` de la page) et, avec `--poses <dossier>`, un `.glb` par préréglage. |
| `tools/blender/compare_bras.py` | Compare au scan, mesure, teste les interpénétrations, rend `captures/` et réécrit le bloc « mesures » ci-dessous. |
| `docs/reference/bras/captures/` | Rendus : `scan-<os>-<vue>.png` (modèle, scan, superposition) et `pose-<pose>-<vue>.png`. |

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
| Largeur bi-épicondylienne | 66 mm | 58 mm | épicondyles à +39 / −27,5 mm de l'axe : 66,5 mm |
| Longueur maximale de l'ulna | 265 mm | 238 mm | cote de longueur |
| Largeur proximale / distale de l'ulna | 34 / 22 mm | 29 / 18 mm | forme (non mesurée sur le modèle) |
| Longueur maximale du radius | 246 mm | 220 mm | cote de longueur |
| Diamètre de la tête radiale | 26 mm | 22 mm | disque de 25 mm |
| Largeur distale du radius | 36 mm | 32 mm | ≈ 35 mm, styloïde comprise |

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

**Carpe et dimensions transverses** (largeurs des bases, diaphyses, têtes) : pas de source chiffrée dans ces deux
articles. Elles sont posées d'après les planches de Gray (ci-dessous) et vérifiées par l'écart de surface au scan ; les
os du carpe n'entrent pas dans le critère des 5 %.

**Mélange des sources** : bras d'hommes (Mall) et main de sexes mêlés (Buryanov). La main est donc un peu petite pour ce
bras : 3e métacarpien / radius = 0,26 contre ≈ 0,29 sur le scan BodyParts3D (homme). Choix assumé : chaque os suit sa
source citée.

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

Le scan sert **seulement à comparer** : aucune géométrie n'en est tirée. Il vient d'un seul sujet ; ses longueurs
(colonne « Scan » ci-dessous) diffèrent des moyennes citées, d'où la mise à l'échelle avant superposition.

## Planches de reliefs

Gray's Anatomy (1918, domaine public, Wikimedia Commons) : Gray207 et 208 (humérus, faces antérieure et postérieure),
Gray212 (ulna proximale, face latérale), Gray213 et 214 (avant-bras, faces antérieure et postérieure), Gray219 et 220
(main, faces palmaire et dorsale). Copies et apport de chacune : `worktrees/.briefs/119-refs/README.md` (hors dépôt).

## Rejouer

```bash
node tools/bras-squelette/export-glb.mjs --poses "$TEMP/dth119-poses"
"/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup --python tools/blender/compare_bras.py -- \
  --bp3d "$TEMP/dth119-bp3d/stl" --poses "$TEMP/dth119-poses"
```

## Mesures

<!-- mesures:debut (écrit par tools/blender/compare_bras.py, ne pas modifier à la main) -->

| Os | Modèle (mm) | Source (mm) | Écart | Scan BP3D (mm) | Écart de surface scan→modèle / modèle→scan (mm) |
|---|---:|---:|---:|---:|---:|
| Humérus | 333.7 | 334 | -0.1 % | 309.8 | 2.05 / 2.97 |
| Radius | 247.3 | 246 | +0.5 % | 238.3 | 1.68 / 3.38 |
| Ulna | 263.9 | 265 | -0.4 % | 255.7 | 2.41 / 3.53 |
| Scaphoïde | 25.3 | — | — | 25.3 | 0.81 / 1.27 |
| Lunatum | 22.0 | — | — | 17.5 | 1.41 / 1.68 |
| Triquétrum | 16.0 | — | — | 16.9 | 0.69 / 1.26 |
| Pisiforme | 11.0 | — | — | 12.1 | 0.36 / 0.72 |
| Trapèze | 21.6 | — | — | 22.7 | 1.00 / 1.85 |
| Trapézoïde | 16.2 | — | — | 17.2 | 0.77 / 1.75 |
| Capitatum | 24.9 | — | — | 23.8 | 1.12 / 1.69 |
| Hamatum | 26.8 | — | — | 23.0 | 1.50 / 1.67 |
| Métacarpien I | 46.3 | 46.22 | +0.1 % | 47.9 | 0.89 / 1.51 |
| Métacarpien II | 67.1 | 68.12 | -1.5 % | 71.6 | 0.93 / 1.48 |
| Métacarpien III | 64.7 | 64.6 | +0.1 % | 68.5 | 1.14 / 1.62 |
| Métacarpien IV | 57.0 | 58 | -1.7 % | 61.3 | 1.01 / 1.55 |
| Métacarpien V | 54.0 | 53.69 | +0.6 % | 56.7 | 0.85 / 1.53 |
| Phalange proximale (pouce) | 31.0 | 31.57 | -1.7 % | 31.2 | 0.69 / 1.37 |
| Phalange proximale (index) | 39.0 | 39.78 | -1.9 % | 40.5 | 0.62 / 1.14 |
| Phalange proximale (majeur) | 43.9 | 44.63 | -1.6 % | 45.0 | 0.67 / 1.17 |
| Phalange proximale (annulaire) | 40.6 | 41.37 | -1.8 % | 42.1 | 0.65 / 1.23 |
| Phalange proximale (auriculaire) | 31.8 | 32.74 | -2.7 % | 34.5 | 0.61 / 1.19 |
| Phalange moyenne (index) | 22.4 | 22.38 | +0.0 % | 25.5 | 0.76 / 1.76 |
| Phalange moyenne (majeur) | 26.4 | 26.33 | +0.1 % | 30.6 | 0.83 / 1.75 |
| Phalange moyenne (annulaire) | 25.7 | 25.65 | +0.0 % | 30.1 | 0.77 / 1.89 |
| Phalange moyenne (auriculaire) | 18.1 | 18.11 | -0.1 % | 22.5 | 0.82 / 1.98 |
| Phalange distale (pouce) | 21.4 | 21.67 | -1.2 % | 24.9 | 0.55 / 1.03 |
| Phalange distale (index) | 15.7 | 15.82 | -0.9 % | 19.4 | 0.52 / 1.23 |
| Phalange distale (majeur) | 17.3 | 17.4 | -0.8 % | 18.6 | 0.52 / 1.05 |
| Phalange distale (annulaire) | 17.1 | 17.3 | -0.9 % | 15.8 | 0.43 / 0.96 |
| Phalange distale (auriculaire) | 15.8 | 15.96 | -1.0 % | 16.8 | 0.50 / 1.06 |

Écart maximal aux sources : **2.7 %**. Longueur mesurée : étendue maximale des sommets le long de l'axe principal (ACP) de chaque os. Écart de surface : distance moyenne d'un point du scan, aligné (ICP rigide, mis à l'échelle de la longueur du modèle), à la surface du modèle, et inversement.
Main entière : scans replacés par similitude sur les centres des 27 os (échelle 0.997).

| Pose | Distance minimale entre os | Paire | Paires sécantes | Radius–ulna (min) |
|---|---:|---|---:|---:|
| manche | 0.27 mm | Phalange moyenne (annulaire) – Phalange proximale (annulaire) | 0 | 1.04 mm |
| poing | 0.20 mm | Phalange moyenne (majeur) – Phalange proximale (majeur) | 0 | 0.80 mm |
| pronation | 0.63 mm | Humérus – Ulna | 0 | 0.80 mm |
| repos | 0.63 mm | Humérus – Ulna | 0 | 0.80 mm |

<!-- mesures:fin -->

## Articulations

| Articulation | Axe | Plage du curseur |
|---|---|---|
| Coude (flexion) | axe de la trochlée, incliné de 6° (angle de port 12° en extension) | 0 à 145° |
| Prono-supination | centre du capitulum → centre de la tête ulnaire ; le radius (et la main) tourne autour de l'ulna | −80° (supination, repos anatomique) à +80° |
| Poignet | centre de la tête du capitatum : flexion/extension, inclinaison radiale/ulnaire | −70 à +80°, −20 à +35° |
| Métacarpo-phalangiennes II-V | centre de la tête du métacarpien : flexion, écartement | −20 à 90°, −15 à 20° |
| Interphalangiennes | axe des condyles de la tête | IPP 0 à 110°, IPD 0 à 80° |
| Pouce | trapézo-métacarpienne (selle) : abduction palmaire, flexion, opposition (abduction + flexion + rotation axiale) ; MCP et IP | voir la page |

Surfaces articulaires congruentes par construction : chaque base est creusée par la tête voisine (sphère ou surface de
révolution centrée sur le pivot) avec un interligne de 1,2 mm, ce qui garde l'écart constant quand l'articulation tourne.

## Limites

- Os secs idéalisés : pas de cartilage (interligne vide de 1,2 mm), pas de sésamoïdes, carpe rigide (le poignet tourne
  d'un bloc autour de la tête du capitatum, sans glissement entre les rangées).
- Selle trapézo-métacarpienne approchée par une calotte sphérique (articulation à deux axes, facette non hyperbolique).
- Reliefs fins (insertions musculaires, foramens nourriciers, gouttières des extenseurs) absents ou très atténués.
- Transverses non sourcées pour la main et le carpe (planches et scan seulement).
