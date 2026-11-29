# Rendus des mains de la Mort, #115 (mains squelettiques)

Rendus de `tools/blender/render_hands.py`, mêmes caméras pour toutes les versions (cadrées sur les os du corps et le
repère fixe de la poignée) :

- `avant/` : état de `main` avant #115 (itération 2 de #109), rendu depuis une copie figée de ses outils et assets ;
  `avant/textured/` : textures cuites.
- `apres/` : #115, itération 1, forme (Workbench) ; `apres/textured/` : textures cuites ; `apres/bones/` : les os de la
  Mort seuls (`death/skeleton.py`) ; `apres/ref/` : la référence anatomique posée comme la main.
- `iter2/` : #115, itération 2 (relief des os cuit dans la couleur, ongles allongés en griffe, prise en cascade), mêmes
  sous-dossiers.
- `iter3/` : #115, itération 3 (os à nu, griffes osseuses, ivoire vieilli) : forme, `textured/`, `ref/`.
- `iter4/` : #115, itération 4 (plus de griffe : phalange distale anatomique, finie en houppe) : forme, `textured/`,
  `ref/` ; vue en plus `tip_index` (bout de l'index de profil, aussi rendue pour `avant/textured/` et
  `iter3/textured/` depuis des copies figées de leurs outils).
- `planches/` : par vue, avant | itération 3 texturé | itération 4 texturé | itération 4 forme | référence posée ;
  `tip_index.png` : même ordre, recadré ; `filaire.png` : arêtes du maillage (dos, paume, profil), itérations 3 et 4.

Les images de `apres/ref/`, `iter2/ref/`, `iter3/ref/`, `iter4/ref/` et la dernière colonne des planches montrent les os de **BodyParts3D**, © The
Database Center for Life Science, licence CC BY-SA 2.1 Japon (https://creativecommons.org/licenses/by-sa/2.1/jp/) : ces
images de comparaison sont sous la même licence. Aucun maillage de BodyParts3D n'est livré dans le jeu
(`docs/assets.md`, section « Mains squelettiques »).
