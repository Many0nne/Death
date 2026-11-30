# Os scannés du bras droit (BodyParts3D, modifiés)

Ces maillages sont sous licence **CC BY-SA 2.1 JP** (partage à l'identique). Ils servent de référence pour juger les bras
et mains de la Mort, et, depuis #115 (itération 5, décision de l'utilisateur), **ils sont utilisés dans la pièce `Hands`
du modèle de la Mort** (os allongés en spectre, décimés : `tools/blender/death/skeleton.py`), sous CC BY-SA 2.1 JP, avec
attribution (`CREDITS.md` à la racine du dépôt). Les maillages d'os dérivés livrés restent sous cette licence.

## Source

- **BodyParts3D**, version 3.0 (archive `BodyParts3D_3.0_obj_95.zip`, réduction de polygones 95 %), Database Center for
  Life Science (DBCLS, Japon) : <https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html>. Copie utilisée : miroir
  GitHub `Kevin-Mattheus-Moerman/BodyParts3D`, commit `2c83c698788cff57f6317bddcf712e7acfbea7d8`,
  `assets/BodyParts3D_data/stl/FMA<id>.stl` (conversion STL des OBJ de l'archive, mm).
- Article : Mitsuhashi N. et al., *BodyParts3D: 3D structure database for anatomical concepts*, Nucleic Acids Research
  2009 ; 37 : D782-D785.
- Un seul individu adulte (homme), position anatomique debout, coude légèrement fléchi.

## Licence et attribution

« BodyParts3D, Copyright © 2008 Life Science Integrated Database Center licensed by CC Display-Inheritance 2.1 Japan »
(<https://creativecommons.org/licenses/by-sa/2.1/jp/deed.en>). Texte complet : `LICENSE`. L'attribution est affichée dans
`docs/reference/bras-squelette.html` et dans `CREDITS.md` (asset du jeu). Les fichiers modifiés ci-dessous, et les os
dérivés de la pièce `Hands`, sont distribués sous la même licence.

## Fichiers

| Fichier | Contenu |
|---|---|
| `bras-scan.glb` | Les 30 os (humérus, radius, ulna, 8 os du carpe, 5 métacarpiens, 14 phalanges), un nœud par os, en mètres (axes glTF), dans la position du scan ; extras de scène `bras` : repères articulaires (mm). |
| `bras-scan.glb.js` | Le même `.glb` en base64 (`window.BRAS_SCAN_GLB`), pour ouvrir la page en `file://`. |
| `preparation.json` | Par os : triangles avant / après, écart au maillage brut ; repères articulaires et angles de la pose du scan. |

## Modifications apportées aux maillages d'origine

1. Fusion des sommets doubles, bouchage des trous (un seul os en avait : la phalange distale de l'auriculaire).
2. Densification : subdivision de Catmull-Clark puis décimation par effondrement (≈ 30 k triangles pour les os longs,
   8 k pour les métacarpiens, 5 k pour les autres os) ; écart moyen au maillage d'origine 0,02 à 0,05 mm (voir
   `preparation.json`).
3. Aucune mise à l'échelle : longueurs de l'individu conservées. Coordonnées converties du repère du scan au repère du
   modèle (X à gauche du sujet, Y en haut, Z en avant), sans déplacement.

Les surfaces ne sont pas retouchées aux articulations. Le scan d'origine fait se chevaucher légèrement les os (pas de
cartilage séparé) : la page les écarte de quelques dixièmes de millimètre le long de chaque articulation (bloc
`reglages` de `docs/reference/bras-squelette.html`, calculé par `tools/bras-squelette/fit-joints.mjs`).

## Rejouer

```bash
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
"$B" -b --factory-startup --python tools/blender/prepare_scan_bras.py -- "<dossier des STL BodyParts3D>"
node tools/bras-squelette/fit-joints.mjs
```
