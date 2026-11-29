# Rendus des mains de la Mort, #115 (mains squelettiques)

Rendus de `tools/blender/render_hands.py`, mêmes caméras pour toutes les versions (cadrées sur les os du corps et le
repère fixe de la poignée) :

- `avant/` : état de `main` avant #115 (itération 2 de #109), rendu depuis une copie figée de ses outils et assets ;
  `avant/textured/` : textures cuites.
- `apres/` : #115, itération 1, forme (Workbench) ; `apres/textured/` : textures cuites ; `apres/bones/` : les os de la
  Mort seuls (`death/skeleton.py`) ; `apres/ref/` : la référence anatomique posée comme la main.
- `iter2/` : #115, itération 2 (relief des os cuit dans la couleur, ongles allongés en griffe, prise en cascade), mêmes
  sous-dossiers.
- `planches/` : par vue, avant | itération 1 texturé | itération 2 texturé | itération 2 forme | os de la Mort |
  référence posée ; `filaire.png` : arêtes du maillage (dos, paume, profil), avant et itération 2 (boucles du poignet,
  des jointures et des phalanges, pour #110).

Les images de `apres/ref/`, `iter2/ref/` et la dernière colonne des planches montrent les os de **BodyParts3D**, © The
Database Center for Life Science, licence CC BY-SA 2.1 Japon (https://creativecommons.org/licenses/by-sa/2.1/jp/) : ces
images de comparaison sont sous la même licence. Aucun maillage de BodyParts3D n'est livré dans le jeu
(`docs/assets.md`, section « Mains squelettiques »).
