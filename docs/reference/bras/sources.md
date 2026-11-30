# Bras squelettique de référence : sources, mesures et rendus (#119)

Référence anatomique **neutre** (adulte réel, pas de stylisation « Mort ») du bras droit, de l'humérus au bout des
doigts, pour juger les bras et mains de la Mort (#110, #115, #111). La page elle-même ne part pas dans Studio, mais
**ses os scannés sont, depuis #115 (itération 5), ceux de la pièce `Hands` de la Mort** (allongés en spectre, décimés,
`tools/blender/death/skeleton.py`). **Depuis l'itération 3, ce sont les vrais os scannés de BodyParts3D, articulés** (la géométrie écrite en code des
itérations 1 et 2 a été retirée ; elle reste dans l'historique de la PR #120).

| Fichier | Rôle |
|---|---|
| `docs/reference/bras-squelette.html` | Page autonome : les 30 os scannés, curseurs d'articulations, préréglages, nom et longueur au survol, export `.glb` de la pose. S'ouvre directement dans un navigateur (scan embarqué en base64). |
| `docs/reference/bras/scan/` | Os scannés préparés (`bras-scan.glb`, `bras-scan.glb.js`), licence CC BY-SA 2.1 JP (`LICENSE`), source et modifications (`README.md`), statistiques et repères (`preparation.json`). |
| `tools/blender/prepare_scan_bras.py` | Répare, densifie et mesure les os BodyParts3D ; calcule les repères articulaires et les angles de la pose du scan. |
| `tools/bras-squelette/fit-joints.mjs` | Écarte chaque os de son voisin le long de l'articulation (bloc `reglages` de la page) pour supprimer les chevauchements du scan sur toute la plage des curseurs. |
| `tools/bras-squelette/fit-grip.mjs` | Place le manche de 35 mm et cherche les angles des doigts et du pouce de la prise « manche ». |
| `tools/bras-squelette/export-glb.mjs`, `contacts.mjs` | `.glb` d'une pose par préréglage, sans navigateur ; distance signée entre os (parité de rayons). |
| `tools/blender/render_bras.py` | Rendus (`captures/`), contacts par pose, distances au manche, planches avant / après ; réécrit le bloc « mesures » ci-dessous. |

Repère : X vers la gauche du sujet (médial pour ce bras droit), Y vers le haut, Z vers l'avant ; mm dans la page, m dans
les `.glb` (axes glTF). Les os restent à leur place dans le corps scanné.

**Licence** : les os sont dérivés de BodyParts3D (© 2008 Life Science Integrated Database Center, DBCLS), sous **CC
BY-SA 2.1 JP** (partage à l'identique). Ils sont utilisés dans la pièce `Hands` sous CC BY-SA 2.1 JP, avec
attribution (`CREDITS.md` à la racine du dépôt) ; les os dérivés livrés restent sous cette licence. Détails :
`scan/README.md` et `scan/LICENSE`.

## Os scannés

**BodyParts3D**, version 3.0 (archive « réduction de polygones 95 % », la plus dense publiée pour ces os ; la version
4.3 dite « pleine résolution » du dépôt `olivercase/body_parts_3d_api` est plus grossière, 672 faces pour le radius),
Database Center for Life Science (DBCLS, Japon). Mitsuhashi N. et al., *BodyParts3D: 3D structure database for anatomical
concepts*, Nucleic Acids Research 2009 ; 37 : D782-D785. Fichiers : miroir GitHub `Kevin-Mattheus-Moerman/BodyParts3D`,
commit `2c83c698788cff57f6317bddcf712e7acfbea7d8`, `assets/BodyParts3D_data/stl/FMA<id>.stl` (mm) : humérus FMA23130,
radius 23464, ulna 23467, scaphoïde 24435, lunatum 24437, triquétrum 24439, pisiforme 24441, trapèze 24443, trapézoïde
23725, capitatum 24446, hamatum 24448, métacarpiens 24464/24466/24468/24470/24472, phalanges proximales 24450 à 24454,
moyennes 24455 à 24458, distales 24459 à 24463. Un seul individu adulte (homme), debout, coude fléchi de ≈ 15°.

**Préparation** (`tools/blender/prepare_scan_bras.py`) : fusion des sommets doubles, bouchage d'un trou (phalange
distale de l'auriculaire), subdivision de Catmull-Clark puis décimation (≈ 30 k triangles pour les os longs, 8 k pour
les métacarpiens, 5 k pour les autres) : 236 k triangles en tout, `.glb` de 4,3 Mo. Écart au maillage d'origine mesuré
os par os (tableau ci-dessous) : 0,02 à 0,05 mm en moyenne, 0,41 mm au plus. Aucune mise à l'échelle.

## Repères articulaires (ajustés sur les surfaces du scan)

| Articulation | Repère | Méthode |
|---|---|---|
| Coude (flexion) | axe de la trochlée et du capitulum | dans des tranches de 2,5 mm le long de l'axe médio-latéral, cercle ajusté sur les surfaces articulaires (normales vers le bas, l'avant ou l'arrière) ; droite ajustée sur les 18 centres retenus. Axe incliné de ≈ 10° (bord médial plus bas). |
| Prono-supination | centre de la tête radiale → centre de la tête ulnaire | cercle ajusté sur la périphérie de la tête radiale (tranche de 3 à 8 mm sous son sommet, rayon 10,4 mm) ; sphère ajustée sur la tête ulnaire (14 mm distaux, points aberrants écartés, rayon 8,6 mm). |
| Poignet (flexion, inclinaison) | centre de la tête du capitatum | sphère ajustée sur les 9 mm proximaux du capitatum (rayon 6,6 mm) ; plan de la main par les têtes des métacarpiens II et V. Carpe rigide. |
| Métacarpo-phalangiennes, interphalangiennes | centres des têtes | sphère ajustée sur l'extrémité distale de l'os parent (9 mm pour les métacarpiens, 6 mm pour les phalanges) ; axe de flexion perpendiculaire à l'os et à la normale palmaire. |
| Pouce (trapézo-métacarpienne) | centre de la selle | sphère ajustée sur la base concave du 1er métacarpien ; abduction palmaire, flexion et rotation axiale (opposition = les trois). |

Les curseurs partent des angles mesurés sur le scan (coude 15°, doigts 4 à 24°) : « Repos » est la pose du scan ;
pronation de −80° (supination, pose du scan) à +80°.

**Interlignes** : le scan ne sépare pas le cartilage et ses os se chevauchent un peu aux articulations (jusqu'à 1,1 mm
au repos, 1er métacarpien sur le trapèze). Les surfaces ne sont pas retouchées. `fit-joints.mjs` (bloc `reglages` de la
page) :
- recale les centres de l'axe de prono-supination (tête radiale de 2,1 mm, tête ulnaire de 1,5 mm, dans le plan
  perpendiculaire à l'axe) : le radius garde ≥ 2 mm de jeu avec l'ulna sur toute la pronation ;
- écarte chaque os de son parent, le long de l'articulation, du plus petit déplacement qui laisse au moins 0,1 mm sur
  toute la plage de ses curseurs : carpe 1,0 mm (sur le radius), 1er métacarpien 2,5 mm, phalanges du pouce 2,0 et
  1,5 mm, doigts 0,2 à 1,5 mm. Le coude n'est pas écarté (l'incisure trochléaire embrasse la trochlée).

**Butées osseuses** (contact > 0,5 mm au-delà, mesuré avec ces os) : flexion du coude 138° (coronoïde dans sa fosse ;
140° demandés), flexion du poignet 50°, inclinaison ulnaire 15° (carpe rigide : le poignet réel répartit le mouvement
entre ses deux rangées), abduction trapézo-métacarpienne 35°, opposition 80 %, flexion trapézo-métacarpienne −20°.
Les plages des curseurs s'y arrêtent.

## Moyennes publiées (comparaison seulement)

L'individu scanné garde ses dimensions ; les moyennes servent à le situer.

**Os longs** : Mall G., Hubig M., Büttner A., Kuznik J., Penning R., Graw M. *Sex determination and estimation of stature
from the long bones of the arm.* Forensic Science International 2001 ; 117(1-2) : 23-30.
[doi:10.1016/S0379-0738(00)00445-X](https://doi.org/10.1016/S0379-0738(00)00445-X). Os secs de Munich et Cologne, 64 hommes
et 79 femmes : humérus 334 / 307 mm, ulna 265 / 238 mm, radius 246 / 220 mm (hommes / femmes) ; diamètre vertical de la
tête humérale 50 / 44 mm ; largeur bi-épicondylienne 66 / 58 mm.

**Main** : Buryanov A., Kotiuk V. *Proportions of hand segments.* International Journal of Morphology 2010 ; 28(3) :
755-758. [doi:10.4067/S0717-95022010000300015](https://doi.org/10.4067/S0717-95022010000300015). Radiographies de 66
adultes (Kiev), sexes non séparés, longueurs interarticulaires (tableau I ; colonnes vérifiées par le tableau II).
Aucune série masculine complète et fiable par rayon n'a été trouvée (Case & Ross 2007, Osnaya-Moreno et al. 2025,
Santoso et al. 2026 : résumé seul, tableaux incohérents ou autre population).

## Planches de reliefs

Gray's Anatomy (1918, domaine public, Wikimedia Commons) : Gray207/208 (humérus), 212 (ulna proximale), 213/214
(avant-bras), 219/220 (main). Copies et apport de chacune : `worktrees/.briefs/119-refs/README.md` (hors dépôt).

## Rejouer

```bash
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
"$B" -b --factory-startup --python tools/blender/prepare_scan_bras.py -- "<dossier des STL BodyParts3D>"
node tools/bras-squelette/fit-joints.mjs          # écartements articulaires (bloc reglages de la page)
node tools/bras-squelette/fit-grip.mjs            # manche et préréglage « manche » à reporter dans la page
node tools/bras-squelette/export-glb.mjs "$TEMP/dth119-poses"
"$B" -b --factory-startup --python tools/blender/render_bras.py -- --poses "$TEMP/dth119-poses" [--avant <glb procédural>]
```

## Mesures

<!-- mesures:debut (écrit par tools/blender/render_bras.py, ne pas modifier à la main) -->

| Os | Longueur de l'individu scanné (mm) | Moyenne publiée (mm) | Écart | Triangles bruts → page | Écart moyen / max au brut (mm) | Écartement articulaire (mm) |
|---|---:|---:|---:|---:|---:|---:|
| Humérus | 309.7 | 334 | -7.3 % | 16268 → 31998 | 0.02 / 0.31 | 0.0 |
| Radius | 238.2 | 246 | -3.2 % | 2804 → 26000 | 0.05 / 0.35 | 0.0 |
| Ulna | 255.6 | 265 | -3.5 % | 3592 → 28000 | 0.04 / 0.31 | 0.0 |
| Scaphoïde | 25.2 | — | — | 1074 → 5000 | 0.04 / 0.24 | 0.0 |
| Lunatum | 17.4 | — | — | 864 → 5000 | 0.04 / 0.20 | 0.0 |
| Triquétrum | 17.0 | — | — | 704 → 5000 | 0.05 / 0.41 | 0.0 |
| Pisiforme | 12.0 | — | — | 396 → 5000 | 0.05 / 0.22 | 0.0 |
| Trapèze | 22.7 | — | — | 1026 → 5000 | 0.04 / 0.19 | 0.0 |
| Trapézoïde | 17.1 | — | — | 616 → 5000 | 0.05 / 0.24 | 0.0 |
| Capitatum | 23.8 | — | — | 1284 → 5000 | 0.04 / 0.24 | 0.0 |
| Hamatum | 23.0 | — | — | 1150 → 5000 | 0.04 / 0.25 | 0.0 |
| Métacarpien I | 47.8 | 46.22 | +3.4 % | 2434 → 8000 | 0.02 / 0.20 | 2.5 |
| Phalange proximale (pouce) | 31.2 | 31.57 | -1.2 % | 1368 → 5000 | 0.03 / 0.19 | 2.0 |
| Phalange distale (pouce) | 24.8 | 21.67 | +14.3 % | 1040 → 5000 | 0.03 / 0.32 | 1.5 |
| Métacarpien II | 71.5 | 68.12 | +4.9 % | 3218 → 8000 | 0.03 / 0.16 | 0.0 |
| Phalange proximale (index) | 40.3 | 39.78 | +1.3 % | 1664 → 5000 | 0.03 / 0.17 | 1.5 |
| Phalange moyenne (index) | 25.4 | 22.38 | +13.5 % | 1140 → 5000 | 0.03 / 0.18 | 0.5 |
| Phalange distale (index) | 19.3 | 15.82 | +21.7 % | 656 → 5000 | 0.04 / 0.20 | 0.5 |
| Métacarpien III | 68.5 | 64.6 | +6.0 % | 3018 → 8000 | 0.03 / 0.18 | 0.0 |
| Phalange proximale (majeur) | 45.0 | 44.63 | +0.7 % | 1968 → 5000 | 0.03 / 0.19 | 1.1 |
| Phalange moyenne (majeur) | 30.5 | 26.33 | +15.8 % | 1476 → 5000 | 0.03 / 0.17 | 0.5 |
| Phalange distale (majeur) | 18.4 | 17.4 | +5.9 % | 640 → 5000 | 0.04 / 0.23 | 0.4 |
| Métacarpien IV | 61.2 | 58.0 | +5.5 % | 2306 → 7998 | 0.03 / 0.18 | 0.0 |
| Phalange proximale (annulaire) | 42.0 | 41.37 | +1.6 % | 1620 → 5000 | 0.03 / 0.18 | 0.7 |
| Phalange moyenne (annulaire) | 30.0 | 25.65 | +17.1 % | 1350 → 5000 | 0.03 / 0.15 | 0.5 |
| Phalange distale (annulaire) | 15.8 | 17.3 | -8.8 % | 452 → 5000 | 0.04 / 0.24 | 0.6 |
| Métacarpien V | 56.6 | 53.69 | +5.5 % | 2178 → 8000 | 0.03 / 0.20 | 0.0 |
| Phalange proximale (auriculaire) | 34.4 | 32.74 | +5.1 % | 1208 → 5000 | 0.03 / 0.20 | 0.7 |
| Phalange moyenne (auriculaire) | 22.4 | 18.11 | +23.5 % | 900 → 5000 | 0.03 / 0.41 | 0.2 |
| Phalange distale (auriculaire) | 16.4 | 15.96 | +2.8 % | 465 → 5000 | 0.04 / 0.38 | 0.4 |

Longueur : étendue maximale le long de l'axe principal (ACP). Écart au brut : distance moyenne entre le maillage densifié et le maillage BodyParts3D d'origine, dans les deux sens. Écartement : déplacement de l'os par rapport à son parent le long de l'articulation (bloc reglages de la page), le carpe et les métacarpiens suivent en plus le carpe (1.0 mm).

| Pose | Interpénétration max | Paire | Paires > 0,5 mm | Distance min. hors contact |
|---|---:|---|---:|---:|
| manche | 0.46 mm | Métacarpien III – Trapézoïde | 0 | 0.01 mm |
| poing | 0.46 mm | Métacarpien III – Trapézoïde | 0 | 0.01 mm |
| pronation | 0.46 mm | Métacarpien III – Trapézoïde | 0 | 0.01 mm |
| repos | 0.46 mm | Métacarpien III – Trapézoïde | 0 | 0.01 mm |

Prise « manche » : distance de chaque os au manche (Ø 35 mm) ; interpénétration si la profondeur est > 0.

| Os | Distance au manche | Interpénétration |
|---|---:|---:|
| Capitatum | > 10 mm | 0.00 mm |
| Hamatum | > 10 mm | 0.00 mm |
| Lunatum | > 10 mm | 0.00 mm |
| Métacarpien I | > 10 mm | 0.00 mm |
| Métacarpien II | 5.43 mm | 0.00 mm |
| Métacarpien III | 8.59 mm | 0.00 mm |
| Métacarpien IV | > 10 mm | 0.00 mm |
| Métacarpien V | > 10 mm | 0.00 mm |
| Phalange distale (annulaire) | 2.27 mm | 0.00 mm |
| Phalange distale (auriculaire) | 2.32 mm | 0.00 mm |
| Phalange distale (index) | 1.93 mm | 0.00 mm |
| Phalange distale (majeur) | 1.84 mm | 0.00 mm |
| Phalange distale (pouce) | 1.35 mm | 0.00 mm |
| Phalange moyenne (annulaire) | 1.95 mm | 0.00 mm |
| Phalange moyenne (auriculaire) | 1.77 mm | 0.00 mm |
| Phalange moyenne (index) | 2.11 mm | 0.00 mm |
| Phalange moyenne (majeur) | 1.58 mm | 0.00 mm |
| Phalange proximale (annulaire) | 2.54 mm | 0.00 mm |
| Phalange proximale (auriculaire) | 3.45 mm | 0.00 mm |
| Phalange proximale (index) | 1.17 mm | 0.00 mm |
| Phalange proximale (majeur) | 3.28 mm | 0.00 mm |
| Phalange proximale (pouce) | 2.21 mm | 0.00 mm |
| Pisiforme | > 10 mm | 0.00 mm |
| Radius | > 10 mm | 0.00 mm |
| Scaphoïde | > 10 mm | 0.00 mm |
| Trapèze | > 10 mm | 0.00 mm |
| Trapézoïde | > 10 mm | 0.00 mm |
| Triquétrum | > 10 mm | 0.00 mm |
| Ulna | > 10 mm | 0.00 mm |

<!-- mesures:fin -->

## Limites

- Un seul individu : ses proportions sont les siennes (voir les écarts aux moyennes publiées).
- Pas de cartilage : les interlignes sont des écartements de quelques dixièmes de millimètre, pas des surfaces modelées.
- Carpe rigide (le poignet tourne d'un bloc autour de la tête du capitatum) ; la trapézo-métacarpienne est pilotée par
  trois rotations autour d'un même centre, pas par une vraie selle à deux axes décalés.
- Résolution limitée par BodyParts3D (version 95 %) : petits reliefs (insertions, foramens) peu marqués, densification
  par subdivision sans détail ajouté.
