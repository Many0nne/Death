# Assets : modèles 3D, production et export

Les modèles du jeu (personnages, et bientôt viewmodels et objets) sont des `.rbxm` binaires versionnés dans
`assets/rbx/<Dossier>/<Nom>.rbxm` (Git LFS) et synchronisés par Rojo : `assets/rbx/Characters` →
`ReplicatedStorage.Characters`. Un fichier = une instance racine, nommée d'après le fichier. Rien ne se garde dans
Studio : une modification non réexportée est perdue. La CI fait un checkout LFS (`rojo build` lit les `.rbxm`).

## Modèles en place

| Modèle | Fichier | Utilisé par |
|---|---|---|
| La Mort (#73, #76, #81, #89, #109) | `assets/rbx/Characters/Death.rbxm` | `Server.DeathBody` : le joueur Mort le revêt, il retrouve son avatar ensuite ; `Client.CloakAnimator` anime le voile |

**La Mort** (#81, après #76 jugé « trop simpliste, un assemblage de formes basiques » ; outillage #79 ; deuxième passe
sculptée #89) : un spectre décharné de l'archétype « détraqueur » (l'archétype, pas un personnage existant), très
grand (7,2 studs sans la faux, 7,6 avec, sous les portes de 8), sans pieds, qui flotte à 0,2 stud du sol. Suaire
d'un seul tenant tendu sur un crâne étroit : arcade, orbites, pommettes, cavité nasale, maxillaire et mâchoire
tendent le tissu, des plis de tension en tombent vers le cou ; tête penchée, dos voûté, épaules osseuses ; robe
lourde trouée sur une cage thoracique (côtes et sternum sous une chair desséchée, ventre creusé sous le rebord
costal) ; manches très larges d'où sortent des avant-bras et des mains **en os à nu** (#115 : squelette de
faucheuse en ivoire vieilli ; depuis l'itération 5, les vrais os scannés BodyParts3D de #119, CC BY-SA 2.1 JP,
`CREDITS.md`, allongés en spectre ; carpe, métacarpiens, phalanges, houppe au bout des doigts, radius et cubitus ; la
droite serre la faux, pouce par-dessus l'index et le majeur, la gauche détendue, doigts mi-pliés ; depuis #110, la
faux est tenue en bâton, coude plié et écarté, main à hauteur de poitrine) ; le bas se
défait en 40 lanières de longueurs très inégales qui plongent vers l'arrière en traîne et se relèvent au-dessus du
sol, sans reculer de plus de 2,6 studs derrière la racine (sans collision, une traîne plus longue traverserait le mur
auquel la Mort s'adosse et la trahirait dans la pièce voisine ; contrôlé par `checks.py`). Avant /
après : `docs/renders/death/v76/`, `v81/` et `docs/renders/death/` (`textured/` : textures cuites ; `silhouette/` :
silhouette du modèle seul ; un mortel voit hors faisceau la colonne d'ombre de #98).

Écrite par script Blender (`tools/blender/death_model.py` et ses modules `tools/blender/death/` : `posture`, `veil`,
`anatomy`, `hand`, `scythe`, `rig`, `checks` ; rejouable, la source est le script), puis sculptée à la brosse pour la
tête, le torse et la faux (section « Sculpt à la brosse » ; les mains ne le sont plus depuis #109), produite par
`tools/blender/pipeline.py`
(section « Produire un modèle détaillé sans crédits »), exportée en GLB, envoyée par Open Cloud (dossier d'envoi
approuvé `worktrees/.export` du checkout principal), puis remontée dans Studio par `tools/rbxm/remount.luau` sur le
rig R15 de #73 :
- **rig R15 gardé, invisible** (`Transparency = 1` : un `Highlight` ne dessine pas ces pièces, vérifié) : il porte le
  Humanoid et les déplacements. `AutomaticScalingEnabled = false` et `HipHeight = 2,65` : sinon le Humanoid recalcule
  une hauteur de hanches nulle et reste en chute libre (constaté en jeu). Ses articulations des bras (épaule, coude,
  poignet) sont recalées par le remontage sur les os du spectre (`bones.body.joints`) ;
- **pièces skinnées, à la racine du modèle** (#101, hors de leur groupe du manifeste : voir « Skinning » plus bas) :
  `Cloak` (robe drapée par simulation de tissu, groupe `Veil`, à os : 16 chaînes de 4 os `Cxx_y` sous
  `HumanoidRootPart.Root`), `Tatters` (lanières, skinnées sur les mêmes os que la robe ; vues d'un mortel hors
  faisceau, cachées avec le reste du corps sous la colonne d'ombre, #98), `Hands` (os des avant-bras et des mains,
  chaque os pondéré à 100 % sur l'os du rig qui le porte, groupe `Arm`) et `Sleeves` (manches drapées, groupe `Arm`), ces deux-là **skinnées sur
  les os du corps** (`BodyRig`, racine `Spine`, 39 os depuis #110 : bras, avant-bras, radius, main, trois phalanges par doigt ; section « Rig des bras » ; 43 depuis #111 : deux os par manche, section « Viewmodel refait »), que le remontage
  range sous les pièces du rig R15 (`bones.body.attach` : `Spine` sous `UpperTorso`, `R_UpperArm` sous
  `RightUpperArm`, etc.) : tourner un os (`Bone.Transform`) ou une articulation du rig déforme les bras et les doigts
  (mesuré, #101). Le corps de la Mort ne reprend pas le script `Animate` par défaut (`Server.DeathBody`) : la marche
  de Roblox balancerait les bras ;
- **voile** (modèle `Veil`) : `Shroud` (suaire, forme dessinée), `HemSmokeArea` (pièce invisible, fumée `HemSmoke`) ;
- **corps** (modèle `Body`) : `Torso` (cage thoracique sous la peau, visible par les trous de la robe) ;
- **faux** (modèle `Scythe`, soudée à `RightHand` : elle suit la main), une MeshPart par zone de skin : `Blade` (lame
  forgée : dos renforcé, plat, rainure, biseau ; coups de marteau, piqûres de rouille et rayures sculptés), `Edge`
  (fil, ébréchures franches qui mordent aussi le biseau), `Engraving` (fond de la rainure, acier oxydé),
  `ScytheHead` (douille à deux colliers, attelles rivetées le long du manche, gemme sertie des deux côtés, soie,
  éperon), `Gem`, `Rings`, `Shaft` (branche noueuse, moignons de branches coupées, fentes et fil du bois), `Grip`
  (lanières de cuir, un bout libre), `Pommel` ;
- toutes les pièces sont sans masse, collision, contact ni requête de rayon, soudées à `HumanoidRootPart` (sauf la
  faux) ; les pièces de #76 (`Hood`, `Void`, `Sleeve`, `BoneArm`, fumée `HoodShadow`) sont retirées par le
  remontage (`studio.remove`).

**Skinning (#101)** : un maillage skinné ne suit ses os qu'à deux conditions, constatées dans Studio (règle de la
[doc du skinning](https://roblox.github.io/avatar-evolution/skinning.html)) :
1. **même Model** : il cherche ses os dans son Model le plus proche ; un groupe `Model` (`Veil`, `Arm`, `Tatters`
   jusqu'à #101) le coupait des os rangés sur le rig ou sous la racine. Robe, lanières, mains et manches étaient
   donc **rigides en jeu** : `Client.CloakAnimator` tournait les os de la robe sans effet visible. Le
   remontage pose désormais les pièces skinnées à la racine du modèle et retire les groupes vidés ;
2. **reliée par une articulation** aux pièces qui portent ses os (ici, sa soudure à `HumanoidRootPart`). Or
   `rojo serve` perd la pièce porteuse (`Part0`) des soudures des maillages skinnés (le `.rbxm` et `rojo build` sont
   justes ; une pièce non skinnée garde la sienne) : sans soudure, le maillage reste rigide et, en jeu, la pièce non
   ancrée tombe hors du monde. `Shared.DeathWelds.repair` relie ces soudures à la racine quand le corps est revêtu
   (`Server.DeathBody`, `Server.DebugBots`) ; tout clone du modèle qui doit se déformer passe par là.

Mesuré dans Studio (os `L_Hand`/`R_Hand` tournés de 70°, `L_Index2`/`R_Index2` de 90° par `Bone.Transform`) : pointe
de l'index gauche (`L_Index3`) déplacée de **0,996 stud** ; écart entre captures (pixels changés de plus de 40/255) :
1 px avec le groupe `Model` (rigide) ![](mort/v101/edit-model-repos.jpg) ![](mort/v101/edit-model-plie.jpg), main
relevée hors Model ![](mort/v101/edit-hors-model-plie.jpg) ; robe dans un Model puis hors Model, os `C00_0` à `C07_0`
tournés de −50° ![](mort/v101/edit-robe-model-plie.jpg) ![](mort/v101/edit-robe-hors-model-plie.jpg). Sur le bot
Mort en Play (Studio, `DebugAddBot = "Death"`, vrai corps affiché, lampe locale) : **14 473 px**
![](mort/v101/bot-repos.jpg) ![](mort/v101/bot-plie.jpg) (la robe bouge aussi entre les deux : `CloakAnimator`). Sur un
clone rangé sous `workspace.CurrentCamera`, sans Humanoid : **8 350 px** une fois soudé
![](mort/v101/camera-repos.jpg) ![](mort/v101/camera-plie.jpg), 160 px (bruit) sans soudure
![](mort/v101/camera-sans-soudure-plie.jpg). Le viewmodel (#74) garde ses mains rigides (rangées dans un Model à
part, soudures retirées) : repos ![](mort/v101/viewmodel-repos.jpg), fauchage ![](mort/v101/viewmodel-fauchage.jpg).
- Couleurs et matériaux (l'import GLB les perd) : table `parts` de `tools/models/death.manifest.json`, reposés par le
  remontage ; les textures cuites (`SurfaceAppearance`) portent le détail : lin CC0 pour les tissus, os procédural
  ivoire vieilli pour `Hands` (#115, `textures.bone_material`), chair procédurale (cendre grise marbrée, veines, rides)
  pour `Torso`, bois CC0 pour `Shaft`, métal
  rouillé CC0 pour `Blade` et `ScytheHead` (avec une carte de métal uniforme, `MetalnessMap` : sans elle la
  `SurfaceAppearance` rend le fer non métallique).
- Contact de la main (#109, mesuré sur les maillages réels : un rayon part de l'axe du manche vers chaque point de
  l'os d'une phalange, touche le cuir puis la surface du doigt, peau jusqu'à #115, os nu depuis) : phalanges droites, flexion aux seules jointures ; les
  coussinets de la base et du milieu des doigts longs touchent le cuir à 0,005 stud près (la base de l'auriculaire,
  court, à 0,03), aucune phalange ne s'y enfonce de plus de 0,01 stud, et aucun doigt ne fait plus de 220° autour du
  manche (mesures dans `death.measured.json`, `checks`).

**Preuve `SurfaceAppearance` (#79, cape seule)** : modèle envoyé en asset Model 104750013155394 (#76 :
112747301669865), textures cuites de la cape en assets Image 90768318909720 (couleur), 75803274684492 (normales),
134709665699025 (rugosité), posées par le remontage sur la MeshPart skinnée `Cloak`. Mesuré dans Studio :
- mémoire des textures (`Stats:GetMemoryUsageMbForTag(GraphicsTexture)`, clone affiché à l'écran) : **+2,67 Mo** pour
  les trois cartes 1024 (99,78 → 102,45 Mo) ;
- la cape s'anime toujours (`Client.CloakAnimator`, os `C08_3` relevé à 3,39° puis 4,00° en jeu) ; mesure des os
  seulement : le maillage restait rigide (groupe `Model`), corrigé en #101 ;
- le `Highlight` de `Client.DeathView` (noir, opaque, `Occluded`) recouvrait entièrement la texture ; depuis #98, le
  vrai corps est caché sous la colonne d'ombre. La texture ne compte donc que pour la Mort elle-même et pour la lumière
  d'une lampe (faisceau).

**Spectre (#81)**, mesuré dans Studio : modèle asset 118631689439173 (faux raccourcie ; premier envoi 136242008686173),
20 images (identifiants dans la table `surface` du manifeste) ; mémoire des textures **+10,3 Mo** pour sept pièces texturées (102,45 → 112,79 Mo : trois pièces en
1024, quatre en 512) ; remontage : 15 pièces remplacées, 4 retirées, 65 os de robe, 37 os du corps rangés sur le rig,
écart d'origine 0 ; relancé sur le modèle déjà remonté (second envoi), même résultat, sans avertissement. En jeu :
sommet à 7,57 studs (faux comprise), bas de l'embout à 0,13 stud du sol.

**Spectre sculpté (#89)**, mesuré dans Studio : modèle asset 122547302892751 (envois précédents 138707365299947 puis
72062636211130, avant les côtes approfondies et la traîne plafonnée), 30 images neuves au fil des envois (suaire, lanières, mains, torse, manche ; lame et douille avec leur carte
de métal ; robe et manches inchangées au bit près, non renvoyées). Remontage : 15 pièces remplacées, 65 os de robe,
37 os du corps, écart d'origine 0, aucun avertissement ; relancé sans import, même résultat. Mémoire des textures
(clone affiché) : 114,21 Mo avec le modèle #81, 124,55 Mo après le nouveau ; le cache des textures #81 ne se libère
pas à chaud, la part nette n'est donc pas isolée (estimée à +3,3 Mo d'après le coût mesuré en #81 : la lame en 1024,
la douille en 512). En jeu, sous la lampe d'un mortel : le crâne se lit sous le suaire (orbites, cavité nasale,
mâchoire), les côtes par le trou de la robe ![](mort/mortel-tete-lampe.jpg) ![](mort/mortel-torse.jpg).

**Cape vivante** : `Shared.CloakMotion` (règles pures, testées) et `Client.CloakAnimator`, qui écrit `Bone.Transform` en
`PreSimulation`, car l'Animator du Humanoid remet ces valeurs à zéro à chaque étape d'animation. Ondulation au repos,
traîne à l'opposé du mouvement ; les lanières suivent les mêmes os. Mesuré en jeu sur le spectre (#81, os du bas
arrière `C08_3`, angle à la verticale) : 7,5° immobile en moyenne (ondulation de 0 à 14°), 27° entre 12,5 et 15
studs/s (+20°), 38° entre 17,5 et 20 studs/s (+30°, pointes à 55°). Sur le voile de #76, évasé, la mesure était de
+24° à 14,7 studs/s (40° → 65°).

(Remplacée en #142 par le trouble de la Mort voilée, section « Voilée / révélée » plus bas ; sa géométrie sert de
volume au trouble.) Pour un mortel, la Mort exposée hors faisceau était une **colonne d'ombre pleine** sans faux (#98, `Client.DeathView`,
géométrie `Shared.DeathLook.column`, réglages `DeathLook.COLUMN`) ; elle remplace l'ombre qui « épousait la
silhouette » (#80 : un `Highlight` par morceau du corps ; #90 : volutes `Beam` au bas), qui laissait voir des taches
d'ombre et des mains. Le vrai corps est caché tant qu'elle est affichée. Elle est faite de 19 ellipsoïdes locaux (pièces
dont la sphère remplit la taille) sous **un seul** `Highlight` plat et sans contour : 16 couches serrées du sol au
centre de la capuche (demi-hauteur 3 fois leur écart, d'où un flanc lisse : creux de moins de 0,05 stud, testé en
Lune), larges selon un profil lissé (`PROFILE` : évasé vers le sol, régulier, rétréci vers la capuche), centrées sur
les anneaux d'os du milieu et du bas de la robe (`Cxx_1`, `Cxx_3` : le bas ondule et traîne avec la cape) puis sur la
tête penchée (`Shroud`) ; chaque bord est déplacé par une onde lente (±3,5 % de la largeur, période 4,1 s à droite et
3,4 s à gauche, une demi-onde sur la hauteur, testée en Lune). Le pied s'arrête à 0,3 stud du sol (`LIFT`) : il se
perd dans la fumée au lieu de poser une ellipse nette sur le plancher ; dessous, une jupe basse pas plus large que la
base, et en glissant une langue étroite qui s'effile vers l'arrière (pointe à 3,7 studs derrière la racine à
9 studs/s, testée en Lune et mesurée en jeu). Itérations précédentes : 1 (couches espacées, bouffées et lobes : une pile
de boules, commit `97fb72b`) ; 2 (fumée en lames étirées qui traînaient sur les murs, cornes sur la capuche, pied en
disque, commit `f6f5f04`). Le bord bouillonne par la fumée : 4 émetteurs posés sur les flancs de la silhouette **tels
que la caméra les voit** (deux bandes de chaque côté, du pied aux épaules : rien au-dessus) lancent des bouffées presque
noires et presque rondes (`Squash` 0,1) qui naissent juste en deçà du bord et s'en écartent de 0,2 stud environ
(0,6 avec leur rayon) avant de se défaire ; **accrochées** à leur volume (`LockedToPart`), elles suivent la Mort qui
glisse au lieu de rester sur les murs. Au sol, une fumée épaisse et aplatie naît dans un disque plus large que le pied
(forme `Disc` : un `Cylinder` n'émettait que vers l'avant et l'arrière), tout autour, devant compris, et casse son
bord ; en glissant, une fumée accrochée à la langue la couvre (jamais plus loin que sa pointe). Braises claires ; la
fumée du modèle (`HemSmoke`) reste coupée tant que la colonne la remplace. **Texture de fumée** dédiée : bouffée ronde,
dense au cœur, bord vaporeux, blanche (la couleur vient de l'émetteur), écrite par `tools/blender/shadow_smoke.py`
(graine fixe, `blender -b --factory-startup --python tools/blender/shadow_smoke.py -- <sortie.png> 256 [aperçu.png]`),
source `assets/textures/death/shadow_smoke.png`, envoyée par Open Cloud (type Image, asset **105518246295498**,
modération approuvée en moins d'une minute ; la version à bords déchirés de l'itération 2 : 80745440503887) ;
`smoke_main` de Roblox est trop pâle pour se voir en sombre et `explosion01` fait des boules. Pièges mesurés en jeu :
une pièce de 1 stud agrandie par son seul maillage n'est plus dessinée au loin (la colonne disparaissait à 20 studs) ;
une pièce opaque prend le voile de l'atmosphère (bleu-gris à 20 studs, même sous le remplissage) : les pièces gardent
0,05 de transparence ; une fumée diffuse posée devant la colonne la grisait au loin, d'où des émetteurs sur les seuls
flancs vus de la caméra ; l'arc clair vu contre la capuche en itération 2 était l'horloge du mur (`LivingClock`, en
(0,6 ; 6,2 ; 22)) à demi cachée, pas un morceau du modèle. Mesuré en jeu (#98, salon éclairé) : une seule masse noire
au flanc lisse à 5,6 et 11 studs, de face et de profil, sans main ni trou ; repérable nettement à 29,4 studs en
diagonale du salon (#90 : 28,7) ; particules en vol en pleine ombre, débit × durée de vie : 72 en glissant (flancs bas
2 × 12/s × 0,75 s, flancs hauts 2 × 6/s × 0,75 s, sol 18/s × 1,15 s, langue 24/s × 0,65 s à 9 studs/s, braises
4/s × 2,1 s), 56 immobile, contre 18 en #90, et plus aucune traînée (16 `Beam` en #90). Coût par image non mesuré. Le
rendu ne dépend que des noms `Scythe` (la faux, cachée hors faisceau), `Shroud` et des os `Cxx_1`, `Cxx_3` (sans eux,
la colonne se pose d'après la boîte du corps). Rendu vu d'un mortel (salon éclairé ; positions de la racine du joueur,
caméra à la première personne tournée vers la Mort ; racine du bot posée et ancrée pour les vues fixes, son pivot
n'est pas la racine) : de face, Mort en (3,5 ; 27,5) devant la bibliothèque, joueur en (14 ; 27)
![](mort/mortel-ombre.jpg), à 5,6 studs, joueur en (8,5 ; 27,5) ![](mort/mortel-ombre-5-studs.jpg), de profil (Mort
tournée vers −Z) ![](mort/mortel-ombre-profil.jpg), de profil contre le mur beige, où la fumée des flancs se lit (Mort
en (3,5 ; 20,6), joueur en (11 ; 20,6)) ![](mort/mortel-ombre-mur.jpg), en déplacement (de z = 33 vers z = 6, joueur
en (16 ; 24)) ![](mort/mortel-ombre-mouvement.jpg), à 20,2 studs (Mort en (4,5 ; 6), joueur en (7 ; 26))
![](mort/mortel-ombre-20-studs.jpg), à 29,4 studs (joueur en (19 ; 31)) ![](mort/mortel-ombre-29-studs.jpg), dans le
faisceau ![](mort/mortel-faisceau.jpg) (#89) et de près (`DebugFlashlight = "beam"`, joueur en (9 ; 27))
![](mort/mortel-faisceau-pres.jpg). Prises en Play Solo avec un bot Mort (`DebugAddBot = "Death"`, revêtu du modèle)
et rien de sélectionné ; la Mort à la lumière (vue d'elle-même) ![](mort/v81/mort-lumiere.jpg), en déplacement
![](mort/v81/mort-deplacement.jpg) ; vue du joueur Mort ![](mort/v81/vue-mort.jpg) (#81) puis avant #91 et #74
(`docs/mort/v98/`, ci-dessous). Captures de #76 et #80 : `docs/mort/v76/` ; de #81 : `docs/mort/v81/` ; de #90 et #96
(ombre qui épouse la silhouette, volutes) : `docs/mort/v90/`.

**Vue du joueur Mort (#91)** : caméra aux yeux du spectre par `Humanoid.CameraOffset` posé par le client
(`Shared.CameraRules.DEATH_CAMERA_OFFSET`, (0 ; 0,68 ; -0,62) dans le repère de la racine) : le point visé du rig R15
sans mise à l'échelle est la racine + 2 studs, les yeux (rendu de profil `docs/renders/death/side.png`) sont 2,68 studs
au-dessus de la racine et 0,62 devant. Mesuré dans Studio, regard à l'horizontale, salon : caméra à **6,33 studs** du
sol (5,78 avant), sous les lustres (bas du plus bas à 7,75). Le corps, la faux et la fumée du modèle (`HemSmoke`) sont
cachés pour la Mort seule en première personne (`Client.DeathView`, transparence locale) ; la vue d'un mortel face à
un bot Mort est inchangée (colonne d'ombre, contrôlé dans Studio). La « bande claire » de la capture de #81 n'était
pas le modèle : la caméra, alors vers 8 studs, était dans le lustre du salon (`LivingChandelier`, bloc néon de 7,75 à
9,25, invisible de l'intérieur) ; la bande était son bras de métal `LivingChandelierArmZ` vu dans sa longueur, la
boîte au bout sa coupelle de tissu `LivingChandelierCup3` (reproduit dans Studio, caméra en (12 ; 8 ; 19,4)). Avant :
![](mort/v98/vue-mort.jpg) ![](mort/v98/vue-mort-bas.jpg) ![](mort/v98/vue-mort-haut.jpg)
![](mort/v98/vue-mort-sombre.jpg) (déjà sans corps visible en manche à 5,78 studs : la caméra de Roblox rendait le
corps transparent ; #91 le garantit et y ajoute la fumée).

**Viewmodel de la Mort** : refait en #111 (section « Viewmodel refait » plus bas) : les vrais bras du modèle, posés
os par os. Le viewmodel de #74 (deux clones rigides du maillage des mains, faux qui glissait sur son manche, manches
d'ombre en chapelets d'ellipsoïdes noirs) et ses captures restent dans l'historique : `docs/mort/vue-mort*.jpg`,
`docs/mort/v101/`, `docs/mort/v110/`.

**Refaire le modèle** (aucune retouche à la main) :
1. modifier `tools/blender/death_model.py` (ou le manifeste) ; si une base sculptée change (tête, torse, mains, faux),
   rejouer les séances de sculpt dans Blender avec interface (`tools/blender/death/sessions/run_all.py`, section
   « Sculpt à la brosse »), sinon la chaîne refuse le sculpt périmé ; puis, depuis la racine du worktree :
   `blender -b --factory-startup --python tools/blender/pipeline.py -- [--bake] --glb <worktrees/.export>/DeathVeil.glb`
   (contrôles, mesures `tools/models/death.measured.json`, textures si `--bake`) ;
2. rendre les vues avant et après (`tools/blender/render_views.py`, aussi `--textured` et `--silhouette`) et les
   comparer ;
3. sous le verrou Studio : envoyer le GLB (Open Cloud, type Model) et, si elles ont changé, les textures (type Image,
   copiées dans le dossier d'envoi approuvé) ; reporter les identifiants d'images dans la table `surface` de la pièce
   (manifeste) ;
4. insérer le modèle envoyé dans `workspace` (nom `DeathVeil`), puis
   `lune run tools/rbxm/build-remount.luau -- death DeathVeil <%TEMP%>/remount.luau` et exécuter ce fichier dans
   Studio (MCP `execute_luau`, mode Edit ; un fichier trop long pour un appel se sert sur `localhost:34990` et se lit
   par `HttpService:GetAsync` puis `loadstring`) : il retire les pièces d'un ancien modèle, recale les articulations
   des bras du rig, remplace les pièces de même nom (les pièces skinnées à la racine du modèle, #101), range les os
   (robe sous la racine, corps sous le rig), repose
   couleurs, matériaux, `SurfaceAppearance`, soudures, fumées et réglages du Humanoid, contrôle (un seul exemplaire
   par pièce, 65 os de robe, chaque os du corps une fois et à sa place, cohérence des centres) et détruit l'import.
   Relancé sans import (`""`), il ne fait que réappliquer la table ;
5. exporter (section « Exporter vers le dépôt »).

## Produire un modèle détaillé sans crédits (#79)

Les outils de génération (`generate_3d`, `generate_mesh`) ne servent plus pour les modèles du jeu : un modèle s'écrit
par script Blender (graine fixe, rejouable), avec la bibliothèque `tools/blender/lib/` :

| Module | Rôle |
|---|---|
| `mesh` | grilles paramétriques (UV et indices `grid_i`/`grid_j` gardés sur les sommets), répartition dense là où il faut (`warp_samples`), tubes, sphères, épaisseur, poids d'os recalculés d'après la grille |
| `cloth` | drapé par simulation de tissu native : forme trop ample épinglée en haut, tombe pendant un nombre d'images fixe sur un corps de substitution, puis figée ; même nombre de sommets, empreinte (`fingerprint`) pour vérifier le déterminisme ; raideur à la flexion réglable |
| `organic` | formes d'un seul tenant tirées d'un squelette de nœuds (modificateur Skin puis subdivision : mains, bras, corps de substitution), poids d'os d'après les segments (4 os au plus par sommet), zones de matière par face (`zone`), réunion de pièces |
| `detail` | version détaillée, jamais exportée : subdivision (bords et arêtes marquées gardés vifs), sculpt par script (traits additionnés puis lissés), bosses Geometry Nodes appliquées, déplacement procédural fin, faces retournées par le détail ramenées vers la surface |
| `textures` | matières CC0 sur un Principled (motif CC0 entre deux teintes choisies, saleté, rugosité, normales), chair procédurale (`flesh_material`) ; textures cuites posées pour les rendus |
| `bake` | cuisson Cycles sans interface de la version détaillée vers la version jouable : normales (espace tangent OpenGL, comme Roblox), occlusion locale (0,3 stud, la pièce seule), couleur, rugosité ; couleur finale = couleur x occlusion ; part des pixels très inclinés mesurée |
| `manifest` | comparaison au manifeste (pièces, os de la robe et du corps, poids, UV, budgets) et écriture des mesures |

**Chaîne** : `tools/blender/pipeline.py` (construction, contrôles du manifeste et du modèle, cuisson avec `--bake`,
mesures, export GLB des seules pièces du manifeste). Code 1 si un contrôle échoue. Contrôles propres à la Mort
(`tools/blender/death/checks.py`) : contact des doigts avec la poignée, mesuré sur les maillages réels (chaque phalange
touche le cuir à 0,005 stud près, enfoncement ≤ 0,02, aucun point hors de la poignée), faces des mains retournées par
l'adaptation ou la pose (aucune), skinning (aucun sommet sans os, 4 os au plus),
silhouette (le tissu ne touche pas le sol, hauteur sous 8 studs, lanières à 2,7 studs au plus derrière la racine).
Le sculpt périmé (base changée) fait aussi échouer la chaîne.

**Cuisson propre (#85)** : les taches de la carte de normales de la cape venaient pour l'essentiel des traits de sculpt
qui se croisaient dans un pli serré (2 006 pixels, 0,19 % : 553 une fois les traits additionnés puis lissés et les faces
retournées ramenées), le reste des plis de l'ourlet couchés au sol, où un rayon long touche l'autre couche du pli
(232 avec des rayons courts). Rayons courts par défaut (`cage` du manifeste : extrusion 0,05, portée 0,1) ; la cuisson
est refusée au-delà de 0,2 % de pixels très inclinés (`spikesMax` par pièce : 2 % pour `Hands`, dont les griffes
gardées vives demandent de grandes corrections voulues ; #115 : le bruit de la version détaillée est dosé à 15 % sur
la corne par l'attribut de sommet `detail_mask` (`lib/detail.py`), sinon la plaque d'ongle, plus fine que les bosses, se
retournait : 3,1 % de pixels très inclinés et taches noires sur la corne, 0,77 % avec le masque ; pièces dures de la faux, #89 : 0,8 % pour `Blade`, piqûres
profondes et parois des ébréchures, 1,5 % pour `Shaft`, moignons de branches à 8 facettes, 6 % pour `ScytheHead`,
rivets à 8 facettes, colliers et sertissures que la carte arrondit ; vérifiés au rendu texturé). Garder vives au
sculpt les arêtes anguleuses aggravait la mesure (lame 0,48 → 0,67 %, douille 4,2 → 5,4 %) : la pièce jouable est
lissée à travers elles. `Tatters` n'a pas de carte de normales (`"normal": false`) :
ses rubans fins se croisent, les rayons touchaient le voisin.

## Base anatomique des mains (#109)

> Depuis #115, itération 3, les mains sont des **os à nu** (section « Mains squelettiques », « Itération 3 ») : la peau,
> la chair et les ongles décrits ci-dessous (#109, puis #115 itérations 1 et 2) ne sont plus construits. Depuis
> l'itération 5, ce sont les os scannés BodyParts3D (CC BY-SA 2.1 JP) : l'extrait MakeHuman n'est plus lu ; restent de
> cette base les longueurs de doigts (table `skeleton.ITER4_LEN`), les noms des os et la pose.

Les avant-bras et les mains (pièce `Hands`) partent d'une **vraie main modélisée** au lieu de doigts en chapelets de
sphères (#81 à #89, jugés « ridicules ») : le maillage de base **hm08 de MakeHuman**, licence **CC0 1.0** (assets publiés
en CC0 en septembre 2020, déclaré dans l'en-tête du fichier ; pas d'attribution obligatoire), avec les articulations de
son squelette par défaut (`default.mhskel`, CC0).

**Référence de forme du squelette (#119)** : pour juger la fidélité anatomique des os du bras et de la main (plutôt que
de se fier à la base MakeHuman), comparer à `docs/reference/bras-squelette.html` : les vrais os scannés d'un adulte
(BodyParts3D), articulés, avec les poses repos, pronation, poing et prise d'un manche de 35 mm ; sources, mesures et
rendus : `docs/reference/bras/sources.md`. **Ces maillages sont sous CC BY-SA 2.1 JP (partage à l'identique)** ; depuis
#115 (itération 5, décision de l'utilisateur), **ils sont utilisés dans `Hands` sous CC BY-SA 2.1 JP, avec attribution**
(`CREDITS.md` à la racine ; `docs/reference/bras/scan/`).

| Base | Fichier | Source | Licence |
|---|---|---|---|
| Avant-bras et main droite (hm08), articulations du bras et des doigts | `assets/meshes/makehuman/hm08_arm_r.obj` (Git LFS) | [MakeHuman](https://github.com/makehumancommunity/makehuman), commit `a8bc2d5`, `makehuman/data/3dobjs/base.obj` et `rigs/default.mhskel` | CC0 1.0 |

`python -I tools/blender/fetch_makehuman.py` (sans Blender, commit figé, licence vérifiée dans les fichiers) extrait
l'avant-bras droit à partir de 45 % de sa longueur (comme avant, le reste est dans la manche) et la main, et écrit
`sources.json`. Pas de génération par IA (mains peu fiables) ; une main de squelette nue aurait manqué la peau.

**Adaptation par script** (`tools/blender/death/hand.py`, rejouable, sans interface) :
1. repère canonique (poignet à l'origine, Y vers la jointure du majeur, Z côté dos), échelle d'une paume de 0,4 stud
   (environ 4 studs par mètre, la Mort mesure 7,2 studs), paume et doigts resserrés de 10 % en largeur ; la main
   gauche est le miroir de la droite (un seul jeu de mains, partagé par le modèle et le viewmodel) ;
2. poids d'os calculés sur la forme d'origine, d'après les segments du squelette MakeHuman (avant-bras ; main = carpe
   et quatre métacarpiens ; trois phalanges par doigt, métacarpien du pouce compris), fondu aux articulations, 4 os au
   plus ; le métacarpien du pouce est pénalisé (sinon il emporte une part du dos de la main, qui se plie quand le
   pouce bouge : facettes constatées) ;
3. proportions de spectre : avant-bras allongé à 1,34 stud, phalanges allongées de 1,7 à 2 fois (pouce de 1,2 à 1,6) ;
4. chair desséchée : phalanges creusées au milieu, jointures noueuses (rayon à la jointure 1,1 à 1,46 fois celui du
   milieu de la phalange), pulpe sèche ; métacarpiens et tendons en crêtes sur le dos de la main, creux entre eux,
   jointures de base saillantes, paume creusée (champ lissé sur les voisins : un relief brusque fait des marches
   d'ombrage) ; peau qui pend : palmure lâche entre le pouce et l'index, bourrelet de peau flasque au pli du poignet ;
   avant-bras anatomique (itération 2 : chaque anneau ramené à `FOREARM_WIDTH` x `FOREARM_DEPTH`, plus large et plus
   rond vers le coude), sillon entre le radius (côté pouce) et le cubitus (côté auriculaire), arête du cubitus, bord du
   radius, styloïde au poignet, carpe resserré, bout ouvert effilé dans la manche ;
5. pose par skinning linéaire (os tournés autour de leur tête ; pronation portée par l'avant-bras, pas de torsion au
   poignet ; chaque phalange plie dans son propre plan) : main droite (itération 2) avec la rangée des jointures le long
   du manche, paume tournée jusqu'à 0,035 stud du cuir près des jointures (le poignet, loin du manche, ne permet pas
   une paume à plat), flexion de la base et du milieu de chaque doigt cherchée ensemble pour que les deux coussinets
   appuient, bout plié de 24 à 46° sans toucher (crochet), doigts en pente le long du manche (pas en rangée) ; pouce
   qui fait le tour par l'autre côté et se pose sur le bout de l'index (`hand.rest_thumb`) ; main gauche détendue,
   doigts mi-pliés, de plus en plus vers l'auriculaire ;
6. griffes (`hand.claw_rings`, itération 2) : ongle corné en tuile (dessus bombé, dessous creux), aussi large que le
   bout du doigt (0,028 à 0,03 stud) et haut de 60 % de sa largeur, qui naît sous la peau à mi-phalange distale, couvre
   le bout du doigt et le dépasse de 0,04 à 0,06 stud (un tiers de phalange distale) en se recourbant vers la paume ;
   bout ébréché irrégulier, l'annulaire droit et l'index gauche cassés court (0,02) ; rigide (poids 1 sur la phalange
   distale) ; zone de matière 1 et attributs `claw_t` / `claw_s` : corne jaune-brun sale, plus sombre vers la base et
   dans des stries en long (cuisson).

Les mains ne sont plus sculptées à la brosse : la base porte les formes, le détail fin de la version détaillée vient de
traits scriptés (`anatomy.detail_strokes` : rides profondes sur chaque jointure, tendons, veines sèches, plis de peau
flasque au poignet, stries de la corne), et le sculpt `Hands__sculpt` est retiré du fichier versionné (`sculpt.drop`).
**Cuisson en pose ouverte** (itération 2) : la pièce est cuite mains ouvertes (attribut `bake_co`, crochet
`bake_pose` de `tools/blender/pipeline.py`), puis les cartes sont posées sur la pose du modèle : l'occlusion ne noircit
plus l'espace entre des doigts serrés. Les os
gardent leurs noms (`L_/R_Forearm`, `_Hand`, `_Index1` à `_Pinky3`, `_Thumb1` à `_Thumb3`), têtes aux articulations
de la forme posée : le poids fin et les poses de test viennent avec #110.

Mesures (#109, `blender -b`, main canonique droite, studs) : paume (poignet → jointure du majeur) 0,40, large de
0,24 aux jointures ; doigts (trois phalanges) : index 0,54, majeur 0,62 (1,54 fois la paume), annulaire 0,58,
auriculaire 0,42, pouce 0,49 avec son métacarpien. Avant-bras (itération 2) : 1,34 du coude au poignet (0,74 hors de
la manche), large de 0,155 au poignet, 0,14 au carpe (plus étroit que la paume et que l'avant-bras), 0,15 à
0,15 stud du poignet, 0,17 à 0,25 et 0,19 à 0,4, puis effilé dans la manche du modèle (bout ouvert). Itération 1 :
avant-bras amaigri à un rayon de 0,043 à 0,053 pour tenir dans la manche d'ombre du viewmodel ; décision de
l'orchestrateur à l'itération 2 : avant-bras anatomique, **débord hors de la manche d'ombre accepté** jusqu'à la vraie
manche de #111 (`ViewmodelFraming.STUMP` ne contrôle plus que la forme de la manche d'ombre ; tests verts après deux
recalages : bout ouvert effilé de 60 %, sinon l'autre main d'un clone entrait dans le champ, et
`DeathViewmodelPose.PULL.hold` encore abaissé de 0,02 stud). Prise (itération 2, `checks`) : flexion base / milieu /
bout de l'index 38 / 43 / 24°, du majeur 37 / 70 / 28°, de l'annulaire 30 / 38 / 38°, de l'auriculaire 6 / 18 / 46° ;
enroulement autour du manche 184, 218, 196 et 169° ; pente des phalanges de base le long du manche +10, +2, −5 et
−14° ; paume tournée de 22° vers le manche, à 0,035 stud du cuir ; poignet cassé de 73° (85° à l'itération 1 : le
poignet, fixé par la posture et les poses calées du viewmodel, est à 0,46 stud de l'axe du manche). Ongles : base de
0,028 à 0,03 de large, 0,017 à 0,018 de haut, partie libre de 0,04 à 0,06 (0,02 pour les deux cassés), phalanges
distales de 0,15 à 0,2. Triangles de `Hands` : 8 812 (budget 12 000 ; 2 × 3 446 pour la chair, 10 ongles de 192),
total de la Mort 67 256 (budget 70 000). Aucune face retournée.

**Dans Studio (#109)** : modèle asset 110184020009722 (premier envoi 76321823574948, avant-bras anatomique large),
images des mains 115429180197039 (couleur), 131069110247508 (normales), 80545572060999 (rugosité), modération approuvée
en moins d'une minute ; remontage : 15 pièces remplacées, 65 os de robe, 37 os du corps, écart d'origine 0, aucun
avertissement ; articulations du rig inchangées (poignets en (−0,78 ; 1,2 ; −2,12) et (1,14 ; 0,4 ; −0,88)). Mémoire
des textures non mesurée (mêmes tailles de cartes qu'avant : 1024 pour les mains). Captures en Play, salon éclairé,
ancien et nouveau modèle posés tour à tour au même endroit (racine en (3,5 ; 3,65 ; 27,5)) sous les mêmes caméras :
`docs/mort/v109/avant/` et `apres/` (`main-paume`, `main-profil`, `main-faux`, `main-dos`, `mort-entiere`), viewmodel au
repos (joueur Mort en (12 ; 3,7 ; 17), regard vers le canapé, `DebugViewmodel = Rest`) : `viewmodel-repos`.

Rendus avant / après (Blender, mêmes angles, `tools/blender/render_hands.py`, vues cadrées sur les os du corps) :
`docs/renders/death/v109/avant/` et `docs/renders/death/v109/apres/` (`textured/` : textures cuites).

**Itération 2 dans Studio** : modèle asset 140425624985025, images des mains 91721249357455 (couleur), 88057963391747
(normales), 77554203196369 (rugosité), modération approuvée tout de suite ; remontage : 15 pièces remplacées, 65 os
de robe, 37 os du corps, écart d'origine 0, aucun avertissement, articulations du rig inchangées. Mémoire des
textures non mesurée (mêmes tailles de cartes). Captures en Play, salon éclairé, racine en (3,5 ; 3,65 ; 27,5), les
deux modèles sous les mêmes caméras : `docs/mort/v109/iter2/` (nouveau) et `docs/mort/v109/iter2/avant-memes-cameras/`
(itération 1, `Death.rbxm` du commit `ec7a694` chargé dans la place le temps des captures) : `main-faux`,
`main-faux-doigts`, `main-dos`, `main-profil`, `main-paume`, `mort-entiere` ; viewmodel au repos, même cadrage que
l'itération 1 (`docs/mort/v109/apres/viewmodel-repos.jpg`) : `viewmodel-repos` (l'avant-bras droit dépasse de la
manche d'ombre : accepté jusqu'à #111). Rendus Blender : `docs/renders/death/v109/iter2/` (avant : `apres/`, plus
`grip_fingers`, la prise vue du côté des doigts, cadrée sur le repère fixe de la poignée).

### Mains squelettiques : les os d'abord, la peau tendue dessus (#115)

Retour sur #109 : « quelqu'un de maigre avec une couleur bizarre », pas une main squelettique. Depuis #115, la forme part
des **os** : la peau MakeHuman (même topologie, mêmes poids, mêmes os du rig) est tendue en coque mince sur un
squelette de la main et de l'avant-bras.

**Référence anatomique** : les 29 os de la main et de l'avant-bras droits de **BodyParts3D** (© The Database Center
for Life Science, licence **CC BY-SA 2.1 Japon**), par le miroir
[Kevin-Mattheus-Moerman/BodyParts3D](https://github.com/Kevin-Mattheus-Moerman/BodyParts3D), commit `2c83c69`.
Itérations 1 à 4 : référence de forme et de proportions seulement (depuis l'itération 5, les os scannés de #119 sont
livrés dans `Hands`, CC BY-SA 2.1 JP avec attribution, voir plus bas). `python -I tools/blender/fetch_bodyparts3d.py` les télécharge dans `tools/blender/.ref/`
(ignoré par git) ; `tools/blender/measure_bone_ref.py` en tire `tools/blender/death/bone_profiles.json` : longueur et
sections de chaque os long à 11 stations (coupes par un plan), ellipsoïdes des huit os du carpe, sections du radius
et du cubitus depuis le poignet (styloïdes comprises), en millimètres de la main de référence. Aucune source CC0 de
squelette de main utilisable n'a été trouvée (Z-Anatomy est aussi en CC BY-SA).

**Os de la Mort** (`tools/blender/death/skeleton.py`) : chaque os est une chaîne d'ellipsoïdes (un tous les
0,006 stud, recouvrement de 2,6 écarts) aux sections de la table, posée sur les articulations MakeHuman allongées en
spectre (métacarpiens, trois phalanges, phalange distale sur 86 % de son articulation, la pulpe au-delà) ; carpe et
bout de l'avant-bras passés par une transformation affine ajustée sur le poignet et les métacarpiens (écart maximal
0,047 stud), carpe grossi de 30 % (ligaments) ; radius et cubitus partent du **centre** du poignet (l'articulation
MakeHuman du poignet est sur la peau du dos : le bout des deux os laissait un vide sous le carpe), à l'échelle de la
paume sur 60 mm puis étirés jusqu'au coude ; tendons extenseurs tendus de la tête des métacarpiens au dos du carpe.
Os 15 % plus grêles que la référence mise à l'échelle de la paume (`BONE_GIRTH`), avant-bras 20 % (`FOREARM_GIRTH`).
Champ de distance aux os (fondu de 0,0028 stud entre os voisins) calculé avec numpy.

**Peau tendue** (`skeleton.shrink`) : chaque sommet est rabattu sur les os jusqu'à l'épaisseur de peau de sa zone
(`SKIN` : dos 0,0022, doigts côté paume 0,0035, paume 0,0045, avant-bras 0,003 stud) plus une part de la chair
d'origine (`FLESH_KEEP` : dos 0, doigts 8 %, bout des doigts 30 % pour porter le lit de l'ongle, paume 14 %, éminence
du pouce 12 %, avant-bras de 22 % au poignet à 30 % vers le coude, caché dans la manche), en 7 passes dont le
déplacement est lissé sur les voisins (la peau reste tendue d'un os à l'autre : espaces entre les métacarpiens
creusés), puis les faces retournées sont détendues. Dans la pose du modèle, la peau du dos et des côtés qui
s'enfonce dans les os posés (têtes des métacarpiens et des phalanges aux articulations pliées) est repoussée à
0,0016 stud (`skeleton.push_out`) ; côté paume, la chair du pli se tasse (repoussée, elle entrait dans le cuir).
Ongles (`hand.claw_rings`) : plaque de corne posée dans son lit sur le dessus de la phalange distale, calculée dans le
repère de l'os distal (racine à 36 % de la phalange, glissée sous un repli de peau, bords sous la peau), qui dépasse
le bout du doigt et se prolonge en griffe recourbée vers la paume, épaissie, bout émoussé ou cassé ; plaque large de
0,022 stud au moins (plus étroite, elle se lisait comme une aiguille) ; repli de la racine, replis latéraux et lit
creusé dans la peau (`hand.nail_folds`, lissés sur les voisins). Prise : le pouce se referme par-dessus les doigts,
coussinet sur le dos de la phalange distale de l'index là où elle ressort en crochet (pli distal de l'index porté à
48°, du majeur ramené à 22° pour rester sous 220° d'enroulement) ; `checks.thumb_errors` et le test du manifeste
contrôlent qu'aucun point du pouce proche d'un doigt n'est sous ce doigt ou entre deux doigts, et qu'il se pose sur le
dos de l'index ou du majeur.

Planches (`tools/blender/render_hands.py --ref tools/blender/.ref/bodyparts3d` rend aussi les os de la Mort et la
référence posée comme la main, sous les mêmes caméras ; vues filaires `wire_*` pour #110) : `docs/renders/death/v115/`.

Mesures (#115, main canonique droite, `blender -b`) : chair entre la peau et l'os, centiles 10 / 50 / 90, de 0,0054 /
0,0125 / 0,0329 stud (MakeHuman allongée) à 0,002 / 0,0042 / 0,0079 ; dos des doigts 0,003 (médiane), côté paume 0,0046,
dos de la main 0,0026, paume 0,007 ; aucun os ne perce la peau (0,0011 stud au moins). Largeur × épaisseur depuis le
centre du poignet : 0,186 × 0,069 au poignet, 0,179 × 0,067 à 0,08 stud, 0,172 × 0,058 à 0,15, 0,17 × 0,043 à 0,25
(radius et cubitus nus), puis dans la manche ; carpe 0,207 × 0,091 à 0,04 stud côté main : jonction continue, sans
marche. Jointure / milieu de phalange (rayon de la peau autour de l'os) : 0,026 / 0,021 à l'index, 0,032 / 0,02 à
l'annulaire. Ongles : plaque de 0,027 à 0,031 de large, racine à 36 % de la phalange distale, partie libre de 0,04 à
0,06 (0,02 pour les deux cassés). Pose : 65 sommets de la main droite repoussés hors des os (0,024 stud au plus), 69 à
gauche. Prise : pouce sur le dos de la phalange distale de l'index (0,022 stud entre les os, côté dos) ; flexion base /
milieu / bout de l'index 33 / 53 / 48°, du majeur 34 / 73 / 22°, de l'annulaire 25 / 44 / 38°, de l'auriculaire
0 / 24 / 46° ; enroulement 211, 219, 202 et 172° ; enfoncement maximal 0,0047. Triangles : `Hands` 9 052 (12 000),
Mort 67 496 (70 000). Le viewmodel n'est pas refait (#111) : avant-bras de 0,17 à 0,19 de large, il déborde de la
manche d'ombre (rayon 0,075), débord déjà accepté ; `DeathViewmodelPose.PULL.hold` encore abaissé de 0,02 stud (le
poignet osseux, plus large, entrait au bord du champ du clone gauche pendant la lutte).

**Dans Studio (#115)** : modèle asset 122533259178151, images des mains 95387679440664 (couleur), 113438028318609
(normales), 95570790142281 (rugosité), modération approuvée ; remontage : 15 pièces remplacées, 65 os de robe, 37 os
du corps, écart d'origine 0, aucun avertissement, articulations du rig inchangées ; `Death.rbxm` réexporté. Mémoire
des textures non mesurée (mêmes tailles de cartes). Captures en Play, salon, racine du modèle en (3,5 ; 3,65 ; 27,5),
avant (itération 2 de #109, le modèle de la place avant le remontage) puis après, **sous les mêmes caméras** (position
→ cible, studs) : `main-faux` (5,05 ; 7,22 ; 25,45) → (4,95 ; 7,12 ; 26,35) ; `main-faux-pouce` (5,75 ; 7,3 ; 25,7) →
(4,95 ; 7,12 ; 26,3) ; `main-dos` (2,95 ; 8,75 ; 24,75) → (2,8 ; 7,7 ; 25) ; `main-paume` (2,9 ; 6,9 ; 24,2) → idem ;
`main-profil` (1,8 ; 7,85 ; 24,9) → idem ; `mort-entiere` (6 ; 6 ; 18,5) → (3,5 ; 5 ; 27,5) ; bot Mort au même endroit,
lampe (PointLight 6, portée 5, en (4,9 ; 7,6 ; 25)) : `bot-lampe` (5,4 ; 7,9 ; 23,5) → (4 ; 7,35 ; 26) et
`bot-lampe-gros-plan` (4,85 ; 7,75 ; 24,3) → (3,9 ; 7,45 ; 26,1) ; viewmodel au repos (joueur Mort en (12 ; 3,7 ; 17),
regard vers le canapé, `DebugViewmodel = Rest`), avant = capture de #109. `docs/mort/v115/avant/`, `apres/`,
`planches/`. La « racine » est le **pivot** du modèle (`Model:PivotTo`), pas `HumanoidRootPart` : poser la racine du
rig à cet endroit met les mains 3 studs plus bas, hors des caméras (constaté).

**Itération 2 (#115)** : le relief des os se lisait sur la forme, pas sur le rendu texturé (en jeu, « différences
faibles »). Désormais :
- **relief cuit dans la couleur** : attribut de sommet `relief` des mains (`skeleton.relief`, -1 creux, +1 crête),
  calculé sur la peau tendue d'après l'os sous la peau (peau à moins de `RELIEF_THIN` de son épaisseur sur l'os : crête ;
  tendue au-delà de `RELIEF_SPAN` au-dessus des os : creux) et la courbure (écart à la peau lissée), **centré sur les
  voisins** (la peau étant fine partout, le relief brut se lisait partout en crête : médiane +0,6, carte pâle et plate,
  mesuré) ; la matière de cuisson (`textures.flesh_material`) éclaircit les crêtes en peau parcheminée (`RIDGE_RGB`) et
  les rend un peu plus lisses (rugosité −0,25), assombrit les creux (`HOLLOW_RGB`), puis ajoute les creux et arêtes fins
  de la version détaillée par la courbure locale de Cycles (`Pointiness`, attribut `cavity_w`). Les deux attributs sont
  absents du torse, qui cuit à l'identique (textures inchangées au bit près). Contraste de la carte de couleur
  (luminance, centiles 10 / 50 / 90, sur 255) : 86 / 102 / 114 → **74 / 115 / 152** (écart 28 → 78) ;
- **ongle allongé en griffe** : partie libre de **0,09 à 0,12 stud** (pouce 0,095 à 0,1, index 0,11, majeur 0,12,
  annulaire 0,11, auriculaire 0,09), recourbée vers la paume de plus en plus vers la pointe (chute de 70 % de la
  longueur libre, puissance 1,5), effilée jusqu'à 16 % de sa largeur, épaisse à sa naissance ; annulaire droit (0,035)
  et index gauche (0,04) cassés court, sans s'affiner ; corne jaunie plus claire que la chair (`HORN_TIP_RGB`). Lit,
  repli et bords sertis inchangés. `checks.claw_errors` et le test du manifeste : aucune griffe de la main droite dans
  le cuir (écart minimal 0,009 stud, auriculaire) ;
- **prise en cascade** : la flexion du bout est cherchée avec la base et le milieu (`hand.curl_finger`, grille puis
  descente depuis les 8 meilleurs départs), le bout du doigt se pose quand il le peut, la griffe se couche vers le cuir
  sans y entrer, enroulement préféré décroissant de l'index à l'auriculaire (`GRIP_WRAP_BY_FINGER`), doigts en éventail
  (`GRIP_SLOPE` +0,26, +0,06, −0,18, −0,36), coussinets de la base et du milieu toujours sur le cuir (pénalité forte
  au-delà de 0,0005 de jeu). Mesuré : flexion base / milieu / bout de l'index 34 / 53 / 58°, du majeur 33 / 74 / 9°, de
  l'annulaire 26 / 43 / 27°, de l'auriculaire 6 / 7 / 57° ; enroulement **219, 212, 196 et 171°** (itération 1 : 211,
  219, 202, 172) ; bout de l'auriculaire posé (−0,003), ceux de l'index, du majeur et de l'annulaire à 0,019 à 0,035 du
  cuir ; enfoncement maximal 0,0083. Pouce toujours par-dessus l'index (écart 0,0064) ; ses phalanges ne se renversent
  plus vers le dos (`THUMB_HYPEREXT`, −10° : à −57°, la peau du bout se repliait, une face retournée). Aucune face
  retournée.
- Triangles : `Hands` 9 772 (budget 12 000), Mort 68 216 (70 000). Normales cuites de `Hands` : 0,74 %.

**Dans Studio (itération 2)** : modèle asset 88796794699767, images des mains 72990083231179 (couleur),
73839837057401 (normales), 126774850404752 (rugosité), modération approuvée ; remontage : 15 pièces remplacées,
65 os de robe, 37 os du corps, écart d'origine 0, aucun avertissement, articulations du rig inchangées ; `Death.rbxm`
réexporté. Mémoire des textures non mesurée (mêmes tailles de cartes). Avant = modèle de `main` (#109), chargé dans la
place par Rojo le temps des captures ; mêmes caméras que ci-dessus, plus deux gros plans à 1,5 stud sous une lampe
(PointLight 6, portée 5), champ de 50° : `gros-plan-faux` (6,05 ; 7,65 ; 25,85) → (4,9 ; 7,1 ; 26,4), lampe en
(6,2 ; 8 ; 25,5) ; `gros-plan-gauche` (1,75 ; 8,3 ; 24,05) → (2,8 ; 7,68 ; 24,95), lampe en (2 ; 8,6 ; 24,2).
`docs/mort/v115/iter2/` ; planches `docs/mort/v115/planches/` (avant | itération 1 | itération 2).

**Itération 3 (#115) : os à nu.** Décision de l'utilisateur : la peau collée aux os rendait bizarre (paume sans os
côté paumaire illisible, phalanges perdues sous la texture). Les avant-bras et les mains sont désormais **un squelette
de faucheuse en ivoire vieilli**, sans peau ni chair, ni tendons ni ongles. La peau tendue (`skeleton.shrink`,
`push_out`, `relief`), les ongles (`hand.claw_rings`, `nail_folds`) et les traits de sculpt des mains
(`anatomy.detail_strokes`) sont retirés du code ; l'extrait MakeHuman ne sert plus qu'à ses articulations (os du rig,
proportions) et à la longueur d'avant-bras gardée (celle de l'extrait allongé, le reste est dans la manche).
- **Os maillés par script** (`death/skeleton.py`, maillages à nous ; BodyParts3D reste une référence de forme et de
  proportions, rien n'en est repris) : chaque os long (métacarpiens, phalanges, métacarpien du pouce) est une section
  balayée le long de l'os d'après les 11 stations de la table, 8 sommets autour, fût en D (face palmaire aplatie à
  72 %), **tête en dôme centrée sur l'articulation de l'enfant** et base en cuvette basse posée au-delà de ce dôme
  (`JOINT_GAP` 0,003 stud) : un os qui tourne autour de son articulation n'entre jamais dans son voisin. Carpe en huit
  petits os distincts (ellipsoïdes de la référence, un peu bosselés), radius et cubitus avec leurs styloïdes jusqu'à la
  manche. Os 5 % plus grêles que la référence (`BONE_GIRTH` 0,95). Chaque os est pondéré **à 100 % sur l'os du rig**
  qui le porte (déformation rigide par segment), mêmes 37 os du corps, même remontage.
- **Griffe osseuse** : la phalange distale garde son fût sur 62 % de sa longueur, s'élargit en houppe, puis s'effile
  en pointe carénée recourbée vers la paume (chute de 1,1 fois la longueur libre, de plus en plus vers la pointe),
  partie libre de 0,092 à 0,118 stud au-delà du bout du doigt d'avant (annulaire droit 0,038 et index gauche 0,044,
  cassés net et ébréchés).
- **Ivoire vieilli** (`textures.bone_material`, cuisson `"shader": "bone"`) : ivoire jauni marbré de taches brunes,
  bouts articulaires salis (attribut `bone_t`), fêlures fines brunes, creux et interstices bruns et arêtes éclaircies
  (courbure de la version détaillée), occlusion cuite ; pointe des griffes brunie et plus lisse (`claw_t`). Couleur de
  repli de la pièce : (196 ; 182 ; 148).
- **Prise** refaite pour des os sans chair : coussinets de la base et du milieu prioritaires (`GRIP_PAD_COST`),
  enfoncement au-delà de 0,004 pénalisé (`GRIP_SINK_COST`), milieu et bout jamais renversés (`GRIP_HYPEREXT`), bout
  plié jusqu'à 80° pour que la griffe revienne vers le cuir au lieu de sortir du poing (pointe tirée à moins de
  0,03 stud, `GRIP_TIP_REST`), pente des doigts +0,36 / +0,14 / −0,14 / −0,36.
- Contrôles : `checks` mesure l'interstice de chaque articulation des doigts dans la pose (`hands_joint_gaps`, aucun
  os dans son voisin au-delà de 0,001 stud, test du manifeste) ; contact, pouce et griffes hors du cuir inchangés.

Mesures (itération 3, `blender -b`) : triangles `Hands` 11 136 (5 568 par main, budget 12 000), Mort 69 580 (70 000) ;
interstices des articulations dans la pose de 0,0028 à 0,0088 stud à droite, 0,0018 à 0,0088 à gauche ; flexion base /
milieu / bout de l'index 34,7 / 16,6 / 80°, du majeur 39,4 / 40,6 / 80°, de l'annulaire 27,8 / 9,1 / 80°, de
l'auriculaire 5,6 / −5 / 72,2° ; enroulement 185,7, 218,8, 188,7 et 168,3° ; contact réel des coussinets (base,
milieu) de −0,0042 à 0,0074 stud (base de l'auriculaire 0,0074, tolérée jusqu'à 0,03), enfoncement maximal 0,0073 ;
pouce par-dessus le dos de la phalange distale du majeur (côté dos, plus loin du manche) ; griffes de la main qui
serre à 0,026 stud au moins du cuir ; normales cuites 0,78 % de pixels très inclinés (2 % permis). Mémoire des
textures non mesurée (mêmes tailles de cartes).

**Dans Studio (itération 3)** : modèle asset 137849321902454, images des mains 118684662210483 (couleur),
135842007719236 (normales), 116745600880282 (rugosité), modération approuvée ; remontage : 15 pièces remplacées,
65 os de robe, 37 os du corps, écart d'origine 0, aucun avertissement, articulations du rig inchangées ; `Death.rbxm`
réexporté ; textures du torse inchangées au bit près. Mêmes caméras que ci-dessus (la fenêtre Studio du poste était en
portrait : écran de 1611 x 759 simulé par le Device Simulator le temps des captures, puis retiré) :
`docs/mort/v115/iter3/` ; planches `docs/mort/v115/planches/` (avant | itération 2 | itération 3). Rendus Blender :
`docs/renders/death/v115/iter3/` et planches `docs/renders/death/v115/planches/`.

**Itération 4 (#115) : plus de griffe.** Retour de l'utilisateur : le crochet de la phalange distale était « vraiment
moche ». La **phalange distale redevient anatomique** (`skeleton._phalanx`, `_distal_pivot`) : même section balayée que
les autres phalanges, d'après les 11 stations de la table (fût court, puis houppe arrondie et un peu élargie), bout en
dôme. D'un bout de l'os à l'autre, elle garde le **rapport distale / moyenne de la référence** (allongement « spectre »
de la phalange moyenne appliqué à la distale), mesuré sur les maillages : pouce 0,159 / 0,200 stud (0,797), index
0,128 / 0,167 (0,766), majeur 0,113 / 0,184 (0,614), annulaire 0,092 / 0,173 (0,530), auriculaire 0,077 / 0,105
(0,734) ; houppe de 0,021 à 0,027 stud de large pour un fût de 0,017 à 0,021. Plus de griffe cassée. Le reste est
inchangé (os, interstices, couleur). Retirés : la griffe (`CLAW_*`, `claw_ids`, attribut `claw_t`, pointe brunie de
`textures.bone_material`, carène de `section`) ; `checks.claw_errors` devient `tip_errors` (aucune houppe de la main
qui serre dans le cuir au-delà de 0,005 stud) et le test du manifeste contrôle le rapport distale / moyenne (à 2 %
près). La référence posée des planches prend la même longueur de distale. Nouvelle vue `tip_index` de
`render_hands.py` : bout de l'index de la main ouverte, de profil.
- **Prise** : le solveur tire maintenant la houppe vers le cuir (`GRIP_TIP_REST` 0,03 stud, poids 1 : à 0,3, le
  majeur gardait son bout plié à 34°, houppe à 0,14 du cuir, mesuré) et donne moins de poids au contact du bout
  (`GRIP_TIP_WEIGHT` 0,1). Flexion base / milieu / bout : index 34,7 / 16,9 / 80°, majeur 39,4 / 40,6 / 80°,
  annulaire 27,8 / 9,1 / 80°, auriculaire 6,9 / −5 / 66,6° ; enroulement 186,1, 218,8, 188,7 et 168°. La houppe de
  l'auriculaire se pose sur le cuir (0,0016 stud) ; celles de l'index, du majeur et de l'annulaire restent à 0,087 à
  0,098 stud (le doigt fait déjà le tour du manche, à reprendre au rig, #110). Contact réel des coussinets de
  −0,0051 à 0,0039 stud, enfoncement maximal 0,0073 ; pouce par-dessus le dos de la phalange distale du majeur.
- Mesures : triangles `Hands` 10 016 (5 008 par main), Mort 68 460 (70 000) ; interstices des articulations dans la
  pose de 0,0028 à 0,0088 stud à droite, 0,0018 à 0,0088 à gauche ; normales cuites 0,90 % (2 % permis) ; textures du
  torse inchangées.

**Dans Studio (itération 4)** : modèle asset 86871152977686, images des mains 121283289725040 (couleur),
125128858625819 (normales), 140251929591419 (rugosité), modération approuvée ; remontage : 15 pièces remplacées,
65 os de robe, 37 os du corps, écart d'origine 0, aucun avertissement ; `Death.rbxm` réexporté. Mêmes caméras
(écran de 1611 x 759 simulé par le Device Simulator, retiré ensuite) : `docs/mort/v115/iter4/` ; planches
`docs/mort/v115/planches/` (avant | itération 3 | itération 4). Rendus Blender : `docs/renders/death/v115/iter4/`.

**Itération 5 (#115) : les vrais os scannés dans le jeu.** Décision de l'utilisateur : les os codés (sections
balayées, ellipsoïdes du carpe) sont remplacés par **les os scannés BodyParts3D de #119** (`docs/reference/bras/scan/
bras-scan.glb`, repères articulaires dans ses extras, écartements articulaires du bloc `reglages` de
`docs/reference/bras-squelette.html`). **Licence acceptée par l'utilisateur** : ces maillages entrent dans la pièce `Hands`
sous **CC BY-SA 2.1 JP**, avec attribution (`CREDITS.md` à la racine) ; les os dérivés livrés restent sous cette licence.
Pas de griffe : bouts de doigts tels que le scan (houppe). `death/skeleton.py` est réécrit, `bone_profiles.json` et
`tools/blender/measure_bone_ref.py` sont retirés (plus rien ne s'en sert) ; l'extrait MakeHuman n'est plus lu (ses
longueurs d'itération 4 sont gardées en table, `skeleton.ITER4_LEN`).
- **Os** : radius, cubitus, 8 os du carpe, 5 métacarpiens, 14 phalanges du scan, écartés de leur parent comme dans la
  page de référence ; l'humérus reste dans la manche (le coude est à 1,37 à 1,42 stud du poignet, la coupe vers 0,7), il n'est
  pas livré. Correspondance avec le rig (noms et nombre d'os inchangés, 37 os du corps) : radius et cubitus →
  `Forearm` ; carpe (rigide, comme la page) et métacarpiens II à V → `Hand` ; métacarpien I → `Thumb1`, phalanges
  proximale et distale du pouce → `Thumb2`, `Thumb3` ; phalanges proximale, moyenne, distale des doigts → `<Doigt>1`,
  `2`, `3`. Chaque os pondéré à 100 % sur son os du rig.
- **Repère et taille** : rotation donnée par le scan (Y du centre de la tête du capitatum vers celui de la tête du
  troisième métacarpien, Z opposé à la normale palmaire), échelle et place ajustées par moindres carrés sur les
  articulations de la paume de l'itération 4 (`ITER4_JOINTS` : bases des quatre doigts et selle du pouce) :
  **0,004251 stud par mm**, écart maximal 0,016 stud ; largeur de la paume (jointures de l'index à l'auriculaire)
  0,233 stud (itération 4 : 0,239). Une « paume de 0,4 stud » depuis le poignet du scan aurait grossi la main de 25 %
  et raccourci les phalanges proximales : l'ancien poignet MakeHuman était sur la peau du dos, 0,085 stud en arrière.
- **Pivots du rig** recalés sur les repères du scan : poignet au centre de la tête du capitatum, jointures et
  interphalangiennes aux centres des têtes, pouce à la selle trapézo-métacarpienne. Le poignet du scan étant 0,085 stud
  en avant de l'ancien, le poignet du rig avance d'autant (`anatomy.pose_hand`) : main droite dans la rotation de la
  main (point fixe en 4 poses, écart final 0,0009 stud), main gauche le long de l'avant-bras (le long de la main, cassée
  au poignet, il relevait l'avant-bras gauche dans le champ du viewmodel). Axe de l'avant-bras : du poignet au milieu
  des fûts du radius et du cubitus (pas vers la trochlée : les os restent centrés sur l'avant-bras de la posture).
- **Proportions de spectre** (`skeleton._stretch_digits`) : chaque phalange (et le métacarpien du pouce) est allongée
  le long de son axe jusqu'à sa longueur d'articulation à articulation de l'itération 4, **jamais raccourcie** ; seul le
  fût s'allonge (base gardée rigide sur 20 % de l'os, tête sur 25 %, houppe de la distale sur 35 %, montée douce
  entre les deux) : surfaces articulaires et écartements inchangés. La phalange distale garde le rapport distale /
  moyenne du scan (d'un bout à l'autre de l'os). Métacarpiens des doigts : à l'échelle seulement (paume ajustée).
  Radius et cubitus : 60 mm du poignet à l'échelle, fût étiré jusqu'au coude, coupés à 0,64 stud du poignet de la
  posture (`FOREARM_KEEP`, même longueur visible qu'avant depuis le nouveau poignet).

| Os du rig (porté par) | Os du scan | Scan (mm) | Scan à l'échelle (stud) | Mort (stud) | Allongement |
|---|---|---:|---:|---:|---:|
| `Thumb1` | métacarpien I | 38,4 | 0,1632 | 0,1632 | 1 (0,126 à l'itération 4 : pas raccourci) |
| `Thumb2` | phalange proximale du pouce | 33,4 | 0,1422 | 0,2114 | 1,49 |
| `Thumb3` | phalange distale du pouce (bout à bout) | 24,8 | 0,1053 | 0,1598 | 1,52 |
| `Index1` / `2` / `3` | phalanges de l'index | 43,0 / 24,1 / 19,2 | 0,1826 / 0,1024 / 0,0818 | 0,1826 / 0,1736 / 0,1359 | 1 / 1,70 / 1,66 |
| `Middle1` / `2` / `3` | phalanges du majeur | 46,9 / 29,5 / 18,4 | 0,1995 / 0,1256 / 0,0784 | 0,2243 / 0,1916 / 0,1184 | 1,12 / 1,53 / 1,51 |
| `Ring1` / `2` / `3` | phalanges de l'annulaire | 44,1 / 29,2 / 15,8 | 0,1874 / 0,1242 / 0,0671 | 0,1972 / 0,1811 / 0,0970 | 1,05 / 1,46 / 1,45 |
| `Pinky1` / `2` / `3` | phalanges de l'auriculaire | 36,5 / 21,8 / 16,4 | 0,1553 / 0,0926 / 0,0697 | 0,1590 / 0,1138 / 0,0853 | 1,02 / 1,23 / 1,22 |
| `Hand` | métacarpiens II à V (base → jointure) | 64,5 / 61,7 / 54,9 / 50,7 | 0,274 / 0,263 / 0,234 / 0,215 | idem | 1 |
| `Hand` | carpe (8 os, rigide) | — | — | — | 1 |
| `Forearm` | radius, cubitus (poignet → coude) | 257,1 | 1,093 | 1,37 (droite) / 1,42 (gauche) | fût seulement |

Longueurs d'articulation à articulation (centres des têtes) pour les phalanges proximales et moyennes et les
métacarpiens, d'un bout à l'autre de l'os pour les distales (rapport distale / moyenne du scan gardé à 0,1 % près :
pouce 0,787, index 0,760, majeur 0,606, annulaire 0,527, auriculaire 0,732 ; houppe de 0,021 à 0,036 stud pour un fût
de 0,019 à 0,032).

- **Décimation** par os (`skeleton.TRIS`), d'abord ce qui se voit à la première personne : phalanges 230 / 200 / 170
  triangles (base, milieu, bout), métacarpiens 260 (pouce 240), carpe 70 (pisiforme 48), radius 580, cubitus 500 ;
  triangles dégénérés effondrés (`skeleton.clean`). **5 698 triangles par main**, `Hands` 11 396 (12 000), Mort
  69 840 (70 000). La version **pleine résolution** (os du scan allongés, 351 426 faces pour les deux mains) est la
  version détaillée de la cuisson (`anatomy.detailed_hands`, `death_model.sculpted`) : les reliefs perdus à la
  décimation passent dans la carte de normales.
- **UV et texture** : UV par Smart UV Project (`mesh.atlas_uv`), ivoire vieilli de l'itération 4 recuit
  (`textures.bone_material`, bouts articulaires salis par `bone_t`, 0 à la base et 1 au bout de chaque os long, 0,5
  pour le carpe, 0 au poignet puis 0,5 sur le fût de l'avant-bras). Normales cuites : 1,88 % de pixels très inclinés
  (2 % permis ; 0,90 % à l'itération 4 : le scan a plus de petits reliefs que la décimation ne garde).
- **Prise** : solveur relancé sur les nouveaux os. Pouce plié autour des **axes mesurés sur le scan** (normale palmaire
  rendue perpendiculaire à la phalange, comme la page de référence ; `hand.flex_axis`, `thumb_axes`) : autour de l'axe
  des doigts, sa phalange distale entrait dans la proximale dès 45°. Coussinets mesurés sur le fût de la phalange
  (`GRIP_PAD_SPAN`, comme `checks.grip_contact`) ; enfoncement pénalisé plus fort (`GRIP_SINK_COST` 40 : les tubercules
  palmaires de la base des phalanges scannées entraient de 0,015 stud) ; paume à 0,025 stud du cuir. Mesuré : flexion base / milieu / bout de l'index 25 / 55 / 60°, du majeur 16 / 84 / 3°, de l'annulaire 7 / 50 / 72°, de
  l'auriculaire −2 / 9 / 49° ; enroulement 218,9, 219, 213,2 et 153,5° ; paume tournée de 23,4° ; contact réel des
  coussinets de −0,0048 à 0,0115 stud (base de l'annulaire), enfoncement maximal 0,0048 ; pouce par-dessus le dos des
  phalanges distales de l'index et du majeur (côté dos, plus loin du manche) ; houppes de l'annulaire et de
  l'auriculaire posées sur le cuir (−0,0025 et 0,0027), celles de l'index et du pouce à 0,039 et 0,044, celle du majeur
  à 0,103 stud (bout du majeur tendu hors du poing, à reprendre au rig, #110).
  L'annulaire suit l'arche transverse des métacarpiens : jointures à 0,054 (index), 0,066 (majeur), 0,089 (annulaire)
  et 0,107 stud (auriculaire) du cuir ; la base de l'annulaire touche à 0,0115 stud près sans dépasser 220°
  d'enroulement, tolérance portée à 0,015 pour elle (`checks.GRIP_TOLERANCE_BY_BONE`, test du manifeste).
- **Poses de test articulées** (`tools/blender/render_hand_poses.py`, main droite seule) : poing, main ouverte, paume
  vers le haut ; interstice minimal 0,0014, 0,0008 et 0,0023 stud, aucune face retournée, aucun os dans son voisin.
- `grip_frame` (`hand.py`) choisit désormais le sens dont le dos regarde le plus hors du manche : à alpha = 0, les deux
  sens donnent la même main et le test strict ne tenait qu'aux arrondis (aucun sens retenu avec le poignet du scan).

**Dans Studio (itération 5)** : modèle asset 128695521649830, images des mains 139848215488597 (couleur),
72845988329460 (normales), 106750866136717 (rugosité), modération approuvée ; remontage : 15 pièces remplacées,
65 os de robe, 37 os du corps, écart d'origine 0, aucun avertissement ; articulations des poignets du rig déplacées
(poignet du scan) ; `Death.rbxm` réexporté. Mêmes caméras, en Play (fenêtre Studio de 1289 x 536, un peu plus large
que l'écran simulé de 1611 x 759 des itérations 3 et 4 ; le clone posé du modèle tient lieu du bot Mort pour
`bot-lampe` et `bot-lampe-gros-plan`) : `docs/mort/v115/iter5/` ; planches `docs/mort/v115/planches/` (itération 4 |
itération 5). Rendus Blender : `docs/renders/death/v115/iter5/` et planches `docs/renders/death/v115/planches/`.

**Itération 6 (#115) : la prise rentre tous les bouts de doigts.** Retour de l'orchestrateur : le bout du majeur filait
à l'horizontale hors du poing (houppe à 0,103 stud du cuir) et faisait une croix avec le pouce. Os, proportions, rig,
texture et poses de test inchangés ; seule la pose de la main droite change (`hand.py`).
- **Bouts de doigts sur le cuir** : la houppe est tirée bien plus fort vers le cuir (`GRIP_TIP_WEIGHT_OUT` 20 au lieu
  de 1). L'index et le majeur montent un peu plus en spirale le long du manche (`GRIP_SLOPE` 0,42 et 0,3 au lieu de
  0,36 et 0,14) : ils rentrent leur bout sans dépasser 220° d'enroulement. Mesuré : majeur à 0,14, houppe à 0,02 mais
  milieu décollé de 0,022 ; index à 0,45, base décollée de 0,0052 sur le maillage, hors tolérance ; index à 0,38,
  houppe à 0,0295. Le milieu du majeur reste décollé de 0,016 stud au solveur (0,0082 sur le maillage), toléré jusqu'à
  0,02 (`checks.GRIP_TOLERANCE_BY_BONE`, test du manifeste) : un doigt un peu décollé se voit moins qu'un doigt qui
  dépasse.
- **Pouce** : sa houppe est tirée vers le cuir (`THUMB_TIP_WEIGHT`), et il se pose plus près du bout des doigts
  (`THUMB_ON_FINGER` 0,6). Il ne peut plus se coucher le long du manche (`THUMB_ALONG_MAX` : sans ce réglage, il
  tombait à 6° de l'axe du manche, à angle droit des doigts). Il passe en biais, à 40,9° de l'axe du manche, par-dessus
  les phalanges distales de l'index et du majeur.
- Mesuré : flexion base / milieu / bout de l'index 23,4 / 51,6 / 76,4°, du majeur 17,5 / 63,8 / 80°, de l'annulaire
  6,9 / 50,3 / 71,9°, de l'auriculaire −1,9 / 9,4 / 49,1° ; enroulement 218,9, 218,7, 213,2 et 153,5°.
  Houppes au cuir : pouce 0,0293, index 0,0112, majeur 0,0193, annulaire −0,0025, auriculaire 0,0026 stud (itération 5
  : 0,044, 0,039, 0,103, −0,0025, 0,0027). Contact réel des coussinets de −0,0048 à 0,0119 stud, enfoncement maximal
  0,0048 ; interstices des articulations dans la pose de 0,0015 à 0,0072 stud à droite ; aucune face retournée.
- **Contrôles** : `checks.tip_errors` échoue aussi au-delà de 0,03 stud pour chacune des cinq houppes de la main qui
  serre (`TIP_REST_MAX`, test du manifeste) ; `checks.thumb_errors` échoue si la phalange distale du pouce est à moins de
  30° de l'axe du manche (`THUMB_SHAFT_MIN`, test du manifeste).
- **Pose « main ouverte » de `render_hand_poses.py`** : aucune flexion appliquée, donc la pose de repos du scan. Les
  doigts y sont un peu fléchis **vers la paume**, sans hyperextension. Repos mesuré (ligne `REPOS`, angle entre les axes
  des os du scan) : MCP +12,5 à +15,5°, IPP +6,1 à +18°, IPD +9,7 à +24,1° ; pouce MCP +21,1°, IP −4,2°. Sur le profil,
  la paume est à gauche (côté du pouce) : l'arc qui bombe vers la droite est la flexion de repos vue du dos.
- Triangles inchangés : `Hands` 11 396, Mort 69 840 (70 000). Normales cuites 1,84 % (2 % permis). Les UV, calculées sur
  la pose (Smart UV Project), changent avec la main droite : textures des mains recuites et renvoyées.

**Dans Studio (itération 6)** : modèle asset 95062717542100, images des mains 126206783278405 (couleur),
130801912504863 (normales), 139791404682838 (rugosité), modération approuvée. Remontage : 15 pièces remplacées, 65 os
de robe, 37 os du corps, écart d'origine 0, aucun avertissement. `Death.rbxm` réexporté.

**Captures en jeu comparables** :
- Conditions de l'itération 4 : écran de 1611 × 759 simulé par un appareil temporaire du Device Simulator (retiré
  ensuite), captures de 1920 × 904. Caméra passée à `screen_capture` (`camera_position`, `look_at_position`). Une
  caméra posée par script est réécrite par la caméra du jeu.
- Copie du modèle posée au pivot (3,5 ; 3,65 ; 27,5), ancrée. Les vues `bot-lampe*` utilisent le vrai bot Mort
  (`DebugAddBot = "Death"`) déplacé au même pivot.
- Lampe d'appoint créée **en Play**, côté serveur : part transparente sans ombre, PointLight 6, portée 5.
- **Scène sombre de l'itération 5** : ni l'heure, ni l'ambiance, ni l'exposition, ni la texture. En Play, l'ambiance
  vaut `ClockTime` 0, `Brightness` 0,4, `Ambient` (60 ; 63 ; 76), `ExposureCompensation` 0, `LightRole = Mortal`, et
  les lampes du salon sont allumées. C'est la **lampe d'appoint, qui n'éclairait pas** sur les gros plans de
  l'itération 5. Mesure de luminance moyenne sur le meuble du premier plan de `gros-plan-gauche` : itération 5
  (3 ; 2 ; 2), recapture sans lampe (3 ; 2 ; 2), avec la lampe (15 ; 7 ; 5), itération 4 (26 ; 16 ; 12). Avec le
  modèle de l'itération 5 et la lampe, la pièce s'éclaire comme à l'itération 4 :
  `docs/mort/v115/iter6/diag-lampe/`, planche `docs/mort/v115/planches/diag-lampe.png`.

Captures `docs/mort/v115/iter6/` ; planches `docs/mort/v115/planches/` (itération 4 | itération 6). Rendus Blender :
`docs/renders/death/v115/iter6/` et planches `docs/renders/death/v115/planches/` (itération 5 | itération 6 |
référence, recadrées sur la main).

### Rig des bras et tenue de la faux en bâton (#110)

**Os du corps** (`BodyRig`, racine `Spine`) : 37 → **39 os**. Par bras : `UpperArm` (épaule → coude) → `Forearm`
(coude → poignet, porte le **cubitus**) → **`Radius`** (nouveau, porte le **radius**) → `Hand` (carpe et métacarpiens
II à V, poignet au centre de la tête du capitatum) → `Thumb1` (métacarpien du pouce, selle trapézo-métacarpienne),
`Thumb2`, `Thumb3` et `<Doigt>1`, `2`, `3` pour l'index, le majeur, l'annulaire et l'auriculaire (pivots aux centres
des têtes articulaires du scan, inchangés depuis #115). Noms stables ; le remontage range `R_Radius` sous
`R_Forearm` (pièce `RightLowerArm`), la main reste sur `RightHand`.
- **Pronation** : l'os `Radius` va du centre de la tête du radius (au coude) au centre de la tête du cubitus (au
  poignet) : c'est l'axe anatomique de pronation (`skeleton._pronation_axis`, mesuré sur les os scannés). Tourner cet
  os autour de son Y fait tourner le radius autour du cubitus, qui ne bouge pas, et emporte la main ; la manche
  (pondérée sur `UpperArm` et `Forearm`) ne se tord pas. Dans Studio, son Y local est bien l'axe de pronation (produit
  scalaire 1,000) ; le maillage suit `R_Radius.Transform` (1 508 pixels changés à 80°, `docs/mort/v110/planches/edit-radius.png`).
  La main étant rangée sur `RightHand`, un geste de pronation (#111) tourne aussi l'articulation `RightWrist` du même
  angle autour du même axe (pivot : tête du radius).
- **Axes locaux propres** (rolls, `anatomy.arm_bones`) : X du bras et de l'avant-bras = axe du coude (angle positif :
  le coude plie) ; Y du radius = axe de pronation ; X de la main et des phalanges = axe de flexion (positif : vers la
  paume ; pouce : axes mesurés sur le scan, positif vers l'auriculaire), Z de la main côté dos.
- **Poids** : os à nu, chaque os pondéré à 100 % sur son os du rig (aucun écrasement possible au poignet ni aux
  jointures, seuls les interstices comptent) ; manches pondérées par segments (`veil.sleeve_skeleton`, fondu de 1,5 fois
  le rayon autour du coude), drapées dans la nouvelle pose.
- **Mesure des interstices** (`anatomy.joint_gaps`) : le signe de la face la plus proche est confirmé par la parité de
  trois rayons. Sur une arête vive d'un os décimé, la distance sautait de +0,004 à −0,022 stud entre 34° et 36° de
  flexion de l'annulaire, sans que l'os entre dans son voisin (mesuré degré par degré).

**Tenue « bâton, coude plié »** (choix de l'utilisateur) : faite **dans la pose de repos du modèle** (Blender), pas à
l'exécution : la manche est drapée par la simulation de tissu autour du coude plié (une pose posée à l'exécution ne
ferait que tordre par skinning une manche drapée bras pendant), la prise et tous les contrôles portent sur la pose vue en
jeu, rien à rejouer côté serveur (l'Animator ne peut pas l'effacer) et le joueur, les bots et Studio voient la même
chose.
- Faux forgée comme avant (même base pour le sculpt, textures et UV de la faux inchangées), puis posée par une
  transformation rigide (`scythe.placement`) : manche penché de **12°** vers l'avant (et de 3,5° vers le corps, comme
  forgé), la main droite serre le haut de la poignée de cuir (`HAND_T` 0,655 au lieu de 0,555 ; poignée allongée
  jusqu'au-dessus du poing, dans la zone sans nœud du manche), main en (1,30 ; 1,50 ; 1,36) (Blender), soit **5,0 studs
  au-dessus du sol** (4,2 avant), hauteur de poitrine.
- Poignet à 0,36 stud de l'axe du manche (0,46 avant : prise ouverte, #110), en arrière et vers l'extérieur ;
  coude par IK, écarté du corps : **abduction 37°**, recul 11°, **flexion du coude 108°** (82° avant, coude en arrière),
  avant-bras qui monte de 8° vers le poing. La manche droite est drapée autour d'un manche de substitution
  (`veil.shaft_proxy`) : elle ne traverse pas la faux.
- Prise refaite par le solveur sur la nouvelle place : flexion base / milieu / bout de l'index 70,9 / 41,6 / 72,6°,
  du majeur 56,6 / 66,6 / 80°, de l'annulaire 40 / 65 / 50,1°, de l'auriculaire 15,9 / 48,4 / 36,8° (#115 : bases de
  −1,9 à 23,4° : la main est maintenant fermée) ; écartement des doigts borné à 12° (`GRIP_SPREAD_MAX`) ; pouce
  tenu hors de l'axe du manche plus fort (`THUMB_ALONG_WEIGHT` 0,5), à **60°** de l'axe (≥ 30°), par-dessus l'index et le
  majeur. Houppes au cuir : pouce 0,0199, index 0,0295, majeur 0,0159, annulaire 0,0299, auriculaire 0,0252 stud
  (≤ 0,03, `checks.tip_errors`) ; coussinets de −0,0096 à 0,0199 stud, enfoncement maximal **0,0096** (limite 0,01 :
  marge faible, l'auriculaire) ; interstices de 0,0024 à 0,0068 stud.

**Mesures** (`blender -b`, `checks.encumbrance`, `render_rig.py`) :
- encombrement : largeur 3,90 → **3,92** studs, profondeur 5,33 (inchangée), hauteur 7,60 → **7,63** (portes de 8) ;
  bas de la faux à 0,13 → 0,33 stud du sol ; lame à **0,98 stud** de la tête (0,18 avant) ; manche à 0,82 stud de la robe,
  à 0,05 de la manche droite, sans contact ; 47 sommets des manches dans la robe (57 avant, près des épaules). Portes de 5 studs de large, couloir de l'étage de 12 : la faux reste dans la
  silhouette d'avant ;
- coude plié à 90° puis 130° (depuis 107°) : aire des triangles de la manche près du coude, centile 1 / 5 / minimum,
  0,71 / 0,86 / 0,66 puis **0,16 / 0,42 / 0,07** (avant : 0,82 / 0,87 / 0,73 et 0,30 / 0,44 / 0,13, depuis 82°) ; aucun
  sommet de la manche dans l'os du bras (3 avant) : à 130°, le tissu se tasse au pli intérieur ;
- pronation ±80° : manche du poignet inchangée (aire 1,0), cubitus contre le carpe −0,0092 à −0,0071 stud (−0,0093 au
  repos : la pronation ne l'enfonce pas) ;
- poses de test (`render_hand_poses.py`, main seule) : interstice minimal poing 0,0014, main ouverte 0,0008, prise
  0,0024, griffe 0,0027, paume vers le haut 0,0023 stud ; aucune face retournée ;
- triangles inchangés (`Hands` 11 396, Mort 69 840 / 70 000) ; normales cuites des mains **2,0 %** (limite 2 %, #123),
  manches 0,11 %. Les textures de la faux recuites diffèrent un peu (bruit de détail en coordonnées monde, la faux ayant
  bougé) : celles déjà envoyées sont gardées (mêmes UV), et leurs mesures de cuisson avec elles.

**Viewmodel** : il garde l'ancienne prise jusqu'à #111. Ses clones viennent de l'ancien maillage des mains, gardé dans
le modèle pour lui seul (`ViewmodelParts.ViewmodelHands`, maillage 124249788850592 et textures de #115, recréé par le
remontage depuis la table `studio.viewmodelParts` du manifeste, caché, retiré des corps portés par `Server.DeathBody` et
`Server.DebugBots`) ; l'ancre est fixe (`DeathViewmodelPose.ANCHOR`) et la faux a un repère de montage
(`DeathViewmodelPose.SCYTHE_MOUNT` = `scythe.placement` puis l'ancre) qui la ramène exactement à son ancienne place :
poses, règles de cadrage et points des mains (`tests/lib/DeathHandPoints.luau`, à ne régénérer qu'avec #111) sont ceux
de #115. Essai écarté : ramener la nouvelle main par un repère de montage (glissement 0,75 stud et rotation autour du
manche) ; l'avant-bras, devenu perpendiculaire au manche, sortait ailleurs et 52 règles au moins restaient en défaut
quel que soit l'angle (balayage de 0 à 360°, épaule de la manche d'ombre comprise).

**Dans Studio (#110)** : modèle asset 112762696365042, images des mains 105851306951001 (couleur), 86042374427086
(normales), 110205983333007 (rugosité), des manches 88476159572632, 97968750590661, 97696474259790, modération
approuvée ; remontage : 15 pièces remplacées, 65 os de robe, **39 os du corps**, écart d'origine 0, aucun avertissement,
`ViewmodelHands` créée ; articulations du rig recalées (épaule droite (0,7 ; 2,26 ; −0,06), coude (1,56 ; 1,15 ; 0,16),
poignet (1,46 ; 1,31 ; −1,24)) ; `Death.rbxm` réexporté. Captures en Play (fenêtre de 1611 × 670, pas l'écran simulé de
#115), mêmes caméras que `docs/mort/v115/` plus les mêmes cadrages montés de 0,9 stud sur la nouvelle prise
(`main-faux-110`, `gros-plan-faux-110`), bot Mort en marche dans le couloir de l'étage : `docs/mort/v110/apres/`,
planches `docs/mort/v110/planches/` (#115 itération 6 | #110). Rendus Blender avant / après :
`docs/renders/death/v110/` (`tools/blender/render_rig.py` sur une scène de la chaîne, `render_hand_poses.py --src`
pour l'« avant »), planches `docs/renders/death/v110/planches/`.

### Viewmodel refait (#111)

**Bras dédiés à la première personne** (`Client.DeathViewmodel`, `Shared.DeathViewmodelPose`) : un clone du modèle de
la Mort réduit aux maillages skinnés `Hands` (os à nu) et `Sleeves` (la vraie manche de la cape, même texture que vue
d'un mortel), aux pièces du rig R15 qui portent leurs os (`LowerTorso` compris : sans lui, l'articulation `Waist` ne
relie plus le haut du rig à la racine et les maillages restent rigides, constaté dans Studio) et à la faux. Toutes les
pièces sont ancrées et placées une à une, les soudures gardées (règle du skinning, #101). La racine du clone est collée
à la caméra (`DeathViewmodelKeys.VIEW`, les yeux du spectre : les bras partent des vraies épaules, sans triche de
longueur). À chaque image, `DeathViewmodelPose.pose` donne la rotation locale de chaque os, `fk` les compose en
déplacements (repère de la racine), le client écrit `Bone.Transform` (`W0⁻¹ · Dparent⁻¹ · D · W0`, `W0` relevé au
repos dans Studio : indépendant des axes des os importés) ; la faux suit l'os `R_Hand` (elle ne glisse plus). Plus de
`ViewmodelParts` (retiré au remontage, `studio.removeModels`) ni de `SCYTHE_MOUNT`.

**Poses en images clés** : `tools/blender/viewmodel_keys.py` (Blender sans interface) construit le modèle, calcule 12
poses (`Rest`, `RestCurl`, `Reach`, `Blow`, `Reap0` à `Reap2`, `PullFrom`, `PullTo`, `PullTug`), pose l'armature `BodyRig` et insère une image clé par pose (Action `Viewmodel`), rend chaque pose vue de la
caméra du joueur (`docs/renders/death/v111/`), puis écrit `src/shared/DeathViewmodelKeys.luau` (rotations locales des
os, généré, formaté par StyLua) et `tests/lib/DeathHandPoints.luau` (sommets des mains, des manches et de la faux avec
leurs poids, pour les tests de cadrage). Chaque pose est décrite par la faux (point de prise, direction du manche et de
la lame vus de la caméra) et la main gauche libre (poignet, doigts, dos de la main) ; les bras sont résolus par IK
(coude cherché autour d'un pôle pour laisser au poignet la plus petite torsion), la pronation passe par l'os `Radius`
(bornée à ±85°), la main droite garde la prise du modèle, la gauche prend le manche par le solveur de la prise
(`hand.grip_frame` accepte la main gauche), sous la droite (la Mort est droitière). Les doigts libres sont pliés
phalange par phalange (`viewmodel_keys.bend_fingers`, flexion absolue de chaque articulation, itération 3 : détendus,
recourbés, ouverts, index pointé, main en coupe) ; `hand.relaxed_pose`, gardé pour la main du modèle, prenait le dos
de la main pour sens de flexion et retournait le bout du doigt vers le dos au-delà de 90° de flexion cumulée (retour de
l'utilisateur).
- **Format** : poses lues depuis un fichier versionné, pas de `KeyframeSequence` ni d'animation envoyée : tout se
  regénère depuis le dépôt (`blender -b --factory-startup --python tools/blender/viewmodel_keys.py -- [--render
  <dossier>]`), les poses sont testées en Lune (cadrage sur les vrais sommets posés), et le jeu compose les poses à la
  volée : fondus entre états (0,35 s), armé du fauchage, frappe en temps réel, part de l'âme et saccades de la
  traction, visée de l'index (itération 3), doigts gauches qui bougent au repos (fondu `Rest` ↔
  `RestCurl`, période 4,6 s), flottement. Une animation Roblox (`Animator`) ne mélange pas ces paramètres continus.
- **Main gauche sur le manche** (fauchage) : sous la droite, recollée à chaque image par une IK à deux os
  (`DeathViewmodelPose.holdLeft`, prise relevée au repos dans `DeathViewmodelKeys.LEFT_HOLD`) : entre deux clés et
  pendant un fondu, elle ne glisse pas et reste sous la droite (contrôlé en Lune).
- **Gestes, itération 2 (retours de l'utilisateur)** :
  - repos : coude gauche plus bas, paume tournée vers la caméra ; la faux penchée à droite, lame tournée vers
    l'extérieur, hors du cadre (au repos, la lame vers l'avant pendait devant le regard, pointe près du centre ; la
    tenir derrière l'épaule tendait le bras droit à 100 %) ;
  - main tendue : l'index pointe l'objet de l'invite, les autres doigts repliés ;
  - fauchage (`Reap0` 0,15, `Reap1` 0,5, `Reap2` 0,6, `Reap3` 0,72, `Reap4` 1) : la main gauche vient sous la
    droite, la faux s'arme levée en diagonale haute droite, s'abat en diagonale vers le bas à gauche, lame vers
    l'avant (le coup dure 0,9 s sur les 4 s de l'invite), puis revient ;
  - traction de l'âme : la main gauche seule, paume vers l'avant, tend la main vers l'âme puis la ramène en la
    saisissant (part de l'âme sortie), tirée en avant par à-coups irréguliers, le bras et la main tremblent ; la faux
    reste au repos dans la main droite.
- **Gestes, itération 3 (retours de l'utilisateur)** :
  - **phalange distale à l'envers** (main gauche, tous les doigts) : cause mesurée dans `bend_fingers`, qui ajoutait
    un angle à la forme du scan et choisissait son sens par un test absolu (`(r @ fd).dot(zb) > 0`, `zb` le dos de la
    main) ; or les phalanges du scan pointent déjà vers la paume (`fd.zb` de -0,23 à -0,80 selon l'os, soit 13 à 53°),
    donc une flexion plus faible que cette inclinaison passait le test et partait vers le dos. Mesuré sur les poses
    de l'itération 2 : DIP de -13 à -25° (PIP fléchie de 40 à 97°) dans `Rest`, `RestCurl`, `Reach`, `PullFrom`,
    `PullTug`. Correction : chaque articulation (MCP, PIP, DIP) prend une flexion **absolue**, mesurée autour de l'axe
    latéral du doigt porté par la main (`finger_flex`, même mesure que le garde-fou), une phalange après l'autre ;
    pouce : flexion relative autour de `hand.flex_axis`. Main droite (prise du modèle) : toutes les articulations
    fléchies (31 à 97°), inchangée ;
  - **garde-fou** `tests/lib/FingerFlex.luau` (test de `DeathViewmodelPose.spec`, dans `check.sh`) : pour chaque doigt
    de chaque pose et des deux mains, échec si une PIP ou une DIP passe en hyperextension au-delà de -5° alors que
    l'articulation d'avant fléchit (plus de 3°), ou si la DIP plie dans le sens opposé à la PIP. Rouge sur les poses de
    l'itération 2 (27 écarts), vert après ;
  - **main gauche du modèle** (vue d'un mortel, `hand.relaxed_pose`) : DIP de l'auriculaire -18°, du majeur -5°
    (mesuré) ; non corrigée ici (elle impose de renvoyer le modèle), issue à part ;
  - main tendue : l'index vise le point regardé, au centre de l'écran à 30 studs (`AIM_DIST`, `REACH.aimDistance`) :
    la pose `Reach` est tournée autour du poignet jusqu'à aligner l'index (0° en Blender), l'épaule rattrape le
    flottement (10° au plus) ; plus de visée de l'objet de l'invite. Main basse, sur le côté, pouce en haut : l'index se
    lit de profil (au centre, vu de face, il n'était qu'un point) ;
  - souffle : quatre doigts tendus (0 à 4° par articulation), écartés, pouce sorti sur le côté ;
  - traction : main en coupe, comme pour tenir un ballon (`PullFrom` de 18 à 30° par articulation, `PullTo` de 25 à
    40°, pouce en opposition), tremblement et à-coups gardés ;
  - fauchage : pendant l'invite (4 s), la main gauche vient sous la droite (`Reap0` à 0,15), la faux s'arme en haut à
    droite (`Reap1` à 0,55) puis se tend (l'épaule droite recule de 4°, tremblement de 0,35°). À la fin de l'invite
    (`PromptTriggered` de « Faucher »), l'état `Strike` joue la frappe en temps réel, en entier même si la lutte
    commence : un seul fondu `Reap1` -> `Reap2` (bas gauche ; `Reap2` / `Reap3` / `Reap4` de l'itération 2 remplacés,
    la clé du milieu cassait le coup en deux temps), ease-in jusqu'à 88 % du chemin en 0,2 s, suivi qui freine jusqu'au
    bout en 0,12 s, tenue 0,1 s, retour au repos 0,45 s (0,87 s en tout) ; fondu d'entrée 0,04 s. Repris des coups de
    couteau de CSGO_surf_combat (Ka-Bar 1P, 60 i/s : frappe de 0,17 à 0,2 s sans anticipation, pas de clé lente au
    milieu d'un geste continu, retour long, plus de 60 % du geste) ;
  - mesures : Lune, angle de l'index (base -> bout) avec la direction du point regardé au plus 10° (vert), index à
    l'écran hors du HUD ; pointe de la lame sans demi-tour et toujours plus rapide pendant la descente (vert) ; en jeu
    (Studio, écran simulé 1609 × 759) : index à 3,0° en moyenne, 3,2° au pire (tête de `L_Index1` -> tête de `L_Index3`,
    126 images après le fondu), à l'écran en (0,41 ; 0,71) -> (0,43 ; 0,66) ; frappe : vitesse angulaire de la pointe
    autour de l'épaule qui monte de 110 à 702°/s jusqu'à 0,175 s puis retombe (descente de 0,2 s), aucun demi-tour sur
    0 à 0,32 s. Frappe déclenchée par la vraie invite : non vérifiée en jeu (invite non montrée dans ce montage),
    couverte en Lune (`choose`).
- **Doigts de la prise** : la prise du modèle est gardée (contrôles `checks.tip_errors` et `checks.thumb_errors`
  verts). L'étagement des doigts le long du manche n'est pas refait (écart, #128).
- **Faux du modèle tournée lame vers l'avant** (retour de l'utilisateur, `scythe.SHAFT_ROLL` = -85°, autour du
  manche) : la prise est refaite par le solveur sur le relief des lanières tourné avec elle ; la base de l'index touche
  le cuir à 0,0064 stud près (tolérance de ce coussinet 0,0065, `checks.GRIP_TOLERANCE_BY_BONE`, après des essais de
  -80 à -100°). La silhouette s'allonge : profondeur 7,42 studs (5,33 avant), la lame dépasse de 4,8 studs devant la
  racine ; largeur 3,47, hauteur 7,69.
- **Manche arrêtée au poignet** (retour de l'utilisateur, `veil.SLEEVE_SHORT` 0,16, `CUFF_LOW` 0,16) : on voit le
  poignet et le début de la main ; vue d'un mortel comme en première personne.

**Manche vivante** (`Shared.SleeveMotion`, mêmes réglages en première personne et vu d'un mortel) : le pan qui pend
sous l'avant-bras et l'ourlet portent deux os par manche (`<côté>_Sleeve1` sous l'avant-bras, `<côté>_Sleeve2`),
placés et pondérés par `veil.drape_bones` sur la manche drapée : le tissu à moins de 0,14 stud de l'axe suit le bras
seul, au-delà il passe sur les os de la manche (90 % au plus, du côté du pan seulement : sinon le dessus levé découvrait
l'avant-bras). Les deux points de la chaîne vivent dans le monde, rappelés vers leur place de repos dans le repère de
l'avant-bras : traîne (frottement de l'air), retard et élan sur les gestes et la caméra, pesanteur quand le bras se
lève, souffle lent ; rotations bornées à 55° par os ; un saut de plus de 1,5 stud en une image (téléport) remet la
chaîne au repos. `Client.CloakAnimator` l'applique au corps vu d'un mortel (bras immobiles), `Client.DeathViewmodel` à
la manche du viewmodel. Manches : 8 os (`skin_Sleeves`), 4 influences au plus ; triangles inchangés (69 840 / 70 000).
Itération 2 : manches raccourcies et prise refaite changent les UV (dépliés sur la forme, #124) : manches et mains
recuites seules (`pipeline.py --bake --bake-parts Hands,Sleeves`, les autres pièces gardent leurs textures et leurs
mesures de cuisson) ; normales des manches 0,36 % de pixels très inclinés (plis serrés à l'ourlet, seuil de la pièce
0,5 %), des mains 2,14 % (seuil relevé à 2,2 %, marge de #123), vérifiés au rendu texturé.

**Mesures** :
- manche (Lune, chaîne de la manche droite) : immobile, le pan ondule de 0,2 à 3,0° ; en glissade, traîne moyenne
  10,9° à 9 studs/s (Mort à la lumière) et 27,5° à 20 studs/s (dans l'ombre) ; à l'arrêt, il repasse sa place en
  0,07 s, élan maximal 0,16 et 0,31 stud à 0,18 s, puis s'amortit ; demi-tour de caméra en 0,4 s (bras à 2 studs) :
  jusqu'à 65°. En jeu (Studio, os `R_Sleeve1` du viewmodel) : rotation de caméra ±60°, 14 à 50° ; marche dans le
  salon, 2,5 à 41° ; bot Mort en glissade à 9 studs/s vu d'un mortel (demi-tours nets), 9 à 50° ;
- coût par image (Studio, client) : mouvement des deux manches d'un corps 4,4 µs ; pose de repos et composition du
  rig 17,7 µs, traction (IK de la main gauche comprise) 259 µs ; viewmodel complet (poses, manches, `Bone.Transform`,
  placement des pièces) 347 µs en moyenne sur 120 images, partie avec la Mort et 4 mortels ;
- poses (Blender, `tools/models/death.viewmodel.json`, itération 2) : coude le plus plié 97° (sous les 120° de #127 :
  la manche ne se tasse pas, #127 reste ouverte) ; pronation bornée à ±85° ; torsion restante au poignet droit 44° au
  plus (fin du coup), 0 à 19° ailleurs ;
- cadrage (Lune, écran de 1611 × 759) : règles de `tests/lib/ViewmodelFraming.luau` vertes : mains et faux hors des
  panneaux du HUD, rien coupé par le plan proche, bras jamais croisés, coudes sous 120° ; repos avec lame cachée et
  centre libre ; fauchage armé à droite, la lame balaie le centre, fin en bas à gauche, main gauche sous la droite et
  sur le manche ; traction, main gauche paume vers l'avant, faux au repos, retour vers soi et à-coups mesurés ; la
  manche, opaque, peut passer derrière le panneau du rôle.

**Dans Studio** : modèle asset 92499401018087 (os des manches ; images inchangées), remontage : 43 os du corps, 65 de
la robe, `ViewmodelParts` retiré ; `Death.rbxm` réexporté. Dans l'ombre, la manche reste opaque et sans voile noir
(mains et faux voilées) : à demi transparente, elle laissait voir les os de l'avant-bras ; voilée, ce n'était qu'une
forme noire plate. Captures (écran simulé de 1611 × 759, salon éclairé et salle d'attente dans l'ombre) :
`docs/mort/v111/apres/`, planches avant | après `docs/mort/v111/planches/` (`viewmodel-repos`, `main-tendue`,
`souffle`, `fauchage`, `traction`, `telephone` (iPhone 16:9, Device Simulator), `bot-lampe`, `gros-plan-faux`,
`bot-marche`). Rendus Blender des poses : `docs/renders/death/v111/`.
Itération 3 : modèle inchangé. Captures (écran simulé 1609 × 759, salon éclairé) : `docs/mort/v111/iter3/`, planches
itération 2 | itération 3 `docs/mort/v111/planches-iter3/` ; rendus Blender des poses (`docs/renders/death/v111/`),
gros plans de profil des mains gauches libres et vues de la main depuis l'œil (`docs/renders/death/v111/profils/`).
Itération 2 : modèle asset 112104962885090 (faux lame vers l'avant, manches au poignet), images des mains
79657423570503 (couleur), 81072304669633 (normales), 100329635162113 (rugosité), des manches 139977313387865,
96376451357589, 135367986769747, modération approuvée ; remontage 43 os, `Death.rbxm` réexporté. Captures :
`docs/mort/v111/iter2/`, planches itération 1 | itération 2 `docs/mort/v111/planches-iter2/`.

### Voilée / révélée (#142)

Les deux états de la Mort v2 (`docs/design.md`, règles `Shared.DeathRules`) et leurs passages animés, sans toucher au
modèle (`Death.rbxm` inchangé) : les gestes réutilisent le rig du corps (#110, #111), la gaze devant l'œil est une
interface faite à l'exécution. **Itération 2** (retours de l'utilisateur sur la PR #158) : en première personne, la
Mort voilée voit à travers la gaze de son voile (plus de cape devant la caméra ni de pans au bord du regard) ; vue des
mortels, elle est invisible, trahie seulement par des traces de près et un léger trouble dans un faisceau.

**Poses clés ajoutées** (`tools/blender/viewmodel_keys.py`, mêmes règles que #111 : IK, pronation par le radius,
doigts posés phalange par phalange, `DeathViewmodelKeys.luau` régénéré, poses de #111 inchangées au bit près) :
- `HoodGrab` : la main gauche monte saisir le bord de la capuche en haut du cadre (doigts repliés, dos vers la
  caméra) ; `HoodThrow` : elle le rabat en arrière par-dessus la tête, par le milieu (par la gauche, la manche passait
  sur la liste des mortels : règle de cadrage rouge) ; `ScytheRaise` : la main gauche s'ouvre sur le côté, la faux se
  dresse devant à droite, lame en haut du cadre ;
- `VeilStart` : la main gauche saisit le bord gauche de la cape ; `VeilSweep` : elle le tire devant la caméra jusqu'au
  centre, au-dessus du manche (plus bas, elle semblait saisir la faux, rendu Blender).
- Itération 2 : `GauzeLow` : la main gauche tient l'ourlet de la gaze en bas du cadre (poignet presque hors du cadre,
  paume vers la caméra, doigts repliés sur le tissu, prise vers les trois quarts de la hauteur) ; `GauzeHigh` : elle le
  tient en haut du cadre (coude dehors, l'avant-bras entre en diagonale par la gauche ; coude bas, la manche couvrait
  le milieu de l'écran). Les deux à 1,3 stud de l'œil au moins (plus près, les doigts tournés vers la caméra passaient
  sous 0,9 stud). Essais écartés (règles de cadrage) : sortir la main par le haut pour rejeter la gaze par-dessus la
  tête (`HoodThrow` et deux variantes) : l'épaule est juste à côté de l'œil, le bras levé passait sous le plan proche
  de la caméra et sa manche couvrait la moitié gauche et la liste des mortels ; la main lance donc la gaze depuis le
  haut du cadre et la gaze sort seule. `HoodGrab`, `HoodThrow`, `VeilStart`, `VeilSweep` restent pour le geste du corps.
- Mesures (Blender) : coude le plus plié 109° (`VeilStart`, sous les 120° de #127), torsion restante au poignet gauche 16° au
  plus (`HoodThrow`) ; cadrage (Lune, `tests/lib/ViewmodelFraming.luau`, 13 instants de chaque geste) : aucune main ni
  faux sur le HUD, rien coupé par le plan proche, bras jamais croisés, main gauche à plus de 0,9 stud de l'œil.

**Viewmodel** (`Shared.DeathViewmodelPose`, états `Reveal` et `Veil`, calés sur `DeathVeilAt`), itération 2 :
révélation `Rest` → `GauzeLow` (0,3 s) → `GauzeHigh` (0,6 s, tenue jusqu'à 0,68 s, le lancer) → `ScytheRaise` (1,05 s,
tenue), puis fondu vers le repos ; voile `Rest` → `GauzeHigh` (0,6 s, tenue jusqu'à 0,7 s) → `GauzeLow` (1,28 s) →
`Rest` (1,85 s). Voilée, bras et faux sont un peu assombris (voile noir à 0,65), jamais transparents : derrière la
gaze, à demi transparents, ils se perdaient.

**Gaze du voile** (`Shared.DeathGauze`, `Client.DeathGauzeView`, itération 2 ; remplace le tissu au bord du regard
de l'itération 1, `Shared.DeathDrape`, retiré) : une `ScreenGui` locale (`DisplayOrder` −1 : sous le HUD et les
bandeaux, à 0 ; à 5 elle les couvrait) couvre l'écran d'une gaze découpée en 64 colonnes jointives au pixel dont le bas
suit l'ourlet ; la trame et les plis restent alignés d'une colonne à l'autre ; l'ourlet est une ligne brisée de 64
segments inclinés posés sur le bas des colonnes (découpé en colonnes, il faisait des marches d'escalier, constaté
dans Studio). Couches : fond uni (10, 9, 14) à 0,72 de transparence, trame répétée tous les 112 pixels (16 fils, à
0,62), plis étirés (à 0,2), ourlet (46 pixels, bord roulé et effilochures). Réglé dans Studio : à 0,6 / 0,3 / 0,1 et
une trame de 160 pixels, la trame faisait une grille nette et la vue était trop sombre pour chasser. Mouvements :
sautillement de 5 pixels à la marche, dérive lente, souffle (teinte ±0,035 sur 4,2 s), traîne quand le regard tourne,
balancement amorti après le lâcher ; fronces plus denses sous les doigts.
- Ourlet sous les doigts : point de prise de la main gauche (`DeathViewmodelPose.gripPoint`, milieu du majeur)
  projeté à l'écran. Révélation : prise de 0,2 à 0,32 s, la gaze suit la main jusqu'en haut du cadre (côtés qui
  pendent 0,32 écran plus bas que les doigts), lancée de 0,6 s, sortie par le haut à 0,95 s (à 0,8 s, on ne la voyait
  pas glisser). Voile : la gaze retombe de derrière la tête de 0,25 à 0,6 s jusqu'aux doigts (à partir de 0,4 s, elle
  n'apparaissait qu'une fois la main en haut), en pointe sous les doigts (côtés relevés de 0,22), lâchée de 1,28 à
  1,5 s. Vue voilée (`Shared.DeathSight`) calée sur la gaze : nette de 0,3 à 0,8 s à la révélation, voilée de 0,7 à
  1,3 s au voile ; teinte violette allégée à (228, 220, 255) (la gaze assombrit déjà) ; flou au-delà de 15 studs
  gardé.
- **Textures** (`tools/blender/veil_gauze.py`, graine 142, `blender -b --factory-startup --python
  tools/blender/veil_gauze.py -- <dossier> [aperçu.png]`), sources `assets/textures/death/veil_weave.png` (trame,
  256 × 256), `veil_folds.png` (plis, 512 × 256), `veil_hem.png` (ourlet, 512 × 64), blanches (la couleur vient de
  l'interface), envoyées par Open Cloud (type Image) : trame **112650272428871**, plis **116888791796769**, ourlet
  **106588810470929** (modération approuvée, la trame après revue).
- Coût mesuré (Studio, client, 120 images) : viewmodel complet avec la gaze 453 µs par image (554 µs avec le tissu de
  l'itération 1, 347 µs en #111).
- **Itération 3 : ourlet pincé.** La main **pince** le tissu : l'ourlet forme une pointe tirée vers elle
  (`DeathGauze.hemAt` : profil en `1 - exp(-d / 0,075)`, pointe arrondie sur 0,01 écran ; écart 0,18 écran à la
  révélation, pointe vers le haut, 0,17 au voile, pointe vers le bas ; mesuré dans Studio : 16 % de la hauteur de
  l'écran dans les deux gestes), et 3 plis partent de la pointe en éventail vers le haut (−62°, −14°, +44° depuis la
  verticale, `DeathGauze.folds`), larges et doux (creux de 40 et 14 pixels superposés, reflet pâle de 12 pixels), les
  plus marqués un peu au-dessus de la pointe ; resserrés à 40 % quand la pointe descend vers la main (voile : les
  flancs de la pointe montent à 38° de la verticale en 16:9, un éventail large sortait du tissu, test Lune en 16:9 et
  4:3). Plis, bande du bord et fils sont placés par leur centre : Roblox tourne un élément autour de son centre, pas de
  son `AnchorPoint` (revue de code ; avant, les plis se croisaient au-dessus des doigts au lieu de partir de la pointe). Ailleurs, l'ourlet est irrégulier (3 ondes sans commune mesure, 2,5 % de
  la hauteur, effacées sous les doigts). Plus de frange en brosse ni de bord roulé noir (`veil_hem.png` n'est plus
  utilisée) : une bande dégradée de 5 % de la hauteur, posée sur l'ourlet, épaissit le bord (transparence 0,58 au bord,
  0,86 à mi-hauteur, 12 % de la bande sous l'ourlet pour couvrir les demi-marches des colonnes), et 8 fils effilochés
  de 2 pixels pendent dessous (0,6 à 1,5 % de la hauteur). Réglé dans Studio : des arêtes de plis de 2 à 3 pixels
  faisaient des fils tendus en étoile ; forts à la pointe, les plis faisaient une tache sombre au-dessus des doigts.
  Colonnes : 128, jusqu'à 7 fois plus serrées sous les doigts (`DeathGauze.columns`), coupées au milieu de leurs deux
  bords (à 80 colonnes coupées au plus haut, le bord irrégulier faisait des marches de 4 pixels ; 3,7 fois plus serrées,
  les flancs raides de la pointe en faisaient encore) ; une seule colonne au repos (`DeathGauze.resting`) et seules les
  propriétés qui changent sont écrites. Coût mesuré : à 200 colonnes, 3 ms par image pendant le geste (refusé) ; à 128
  avec ces réglages, 520 à 680 µs (repos, révélation et voile joués en boucle ; la mesure varie d'une session à
  l'autre).
- **Itération 4 : gaze presque opaque, ourlet lissé.** La Mort voilée ne voit presque rien (décision de l'utilisateur) :
  la gaze (`LOOK.tint` 0,42, fond un peu plus clair que le tissu, fils plus clairs encore pour que la trame se lise sur
  une scène noire ; à 0,3, un mur à 3 studs ne se voyait plus) remplit l'écran, et un brouillard sombre propre à son
  client (`Shared.DeathSight.fog` : `Lighting.FogStart` 1,5, `FogEnd` 5,5, couleur (8, 7, 12)) avale la scène au-delà.
  Roblox ignore `Lighting.Fog*` tant qu'une `Atmosphere` est sous `Lighting` : `Client.DeathSight` la retire localement
  le temps du voile ; sous 30 % de vue voilée, elle reste et s'épaissit (`hazeAt`, jusqu'à 0,75) pour que le passage
  de l'une à l'autre ne saute pas. Profondeur de champ nette à 1,5 stud (masses proches floues). Les lumières
  (lampes, lampadaires, lampes torche : `Client.SceneLights`) passent en **halos** : lueur colorée sous la gaze
  (interface « DeathHalos », `DisplayOrder` −2), cœur plus clair par-dessus le tissu (dans l'interface de la gaze,
  `ZIndex` 4 : sous la gaze seule, le lampadaire n'était qu'une tache brune), texture de bouffée de #98 ; taille et
  opacité selon la distance et l'éclat (`DeathSight.haloLook`), plus forts pour un faisceau tourné vers elle ; cachés
  derrière un mur (un rayon par image, à tour de rôle, vitres traversées). Silhouettes des mortels seulement de tout
  près (`silhouetteAt` : pleines à 3,5 studs, plus rien à 6). **Ourlet** : chaque colonne s'arrête au plus haut de ses
  deux bords (descendue au plus de la partie dense de la bande), et la bande du bord, aussi dense que la gaze à
  l'ourlet (transparence 0,42), trace seule la ligne : plus de marches (itération 3 : colonnes coupées au milieu, la
  moitié de la marche dépassait sous la ligne, sur la gauche où les colonnes sont larges).
  - **Ordre d'affichage** : halos (−2), gaze (−1), HUD et le reste (0 et plus). La perception des cœurs (#143) doit se
    dessiner dans une `ScreenGui` à `DisplayOrder` 0 ou plus, par projection à l'écran : un `BillboardGui` est rendu
    avec la 3D, donc sous la gaze.
  - **Mesuré dans Studio** (cour de nuit) : mur encore deviné en masse sombre à 3,1 et 3,9 studs, plus rien à 4,9 ;
    mortel (bot) visible à 4,6 studs, plus rien à 6,4 ; lampadaire en halo à 15 et à 32 studs ; lampe torche d'un
    mortel en halo blanc à 19 studs. Coût : viewmodel 244 µs par image au repos (gaze sur une colonne) ; calcul des
    halos (liste des lumières, un rayon, projections) 18 µs par image, hors écriture de l'interface.
  - **Faux dressée** (viewmodel, `DeathViewmodelPose.RAISE_KEYS`, état `Raise`) : de la faux dressée de la
    révélation (`ScytheRaise`), la main gauche rejoint le manche (`Reap0`, 0,3 s, recollée par `holdLeft`), puis la
    faux se met en garde, armée haut à droite (`Reap1`, 0,62 s), tendue à moitié en tremblant ; révélée, fondu vers le
    repos. Corps vu d'un mortel : la révélation s'achève sur la faux levée, tenue pendant la faux dressée
    (`DeathLook.RAISE_KEYS`), puis rendue au repos en 0,5 s une fois révélée (`RELEASE_KEYS`) ; tout changement d'état
    se fond en 0,3 s depuis la dernière pose montrée (`Client.CloakAnimator`).

**Corps vu d'un mortel** (`Client.CloakAnimator`, `Shared.DeathLook.veilFrame`) : le geste joue les mêmes poses clés
sur le corps (main gauche sur la capuche puis par-dessus, faux dressée ; main gauche qui referme la cape) : les bras
passent par les articulations du rig (`Motor6D.Transform` : la faux, soudée à la main droite, suit), les os sans pièce
(radius, doigts, manches) par `Bone.Transform`. La cape se déploie à la révélation (`CloakMotion.shapeRotation` : 11°
par os à plein, plus large derrière, pic vers 0,5 s) et s'enroule au voile (6° vers le corps et 8° autour par os).
Fondus (itération 2) : le vrai modèle apparaît à partir de rien de 0,2 à 0,8 s ; au voile, il se dissout de 0,6 à
1,3 s jusqu'à disparaître (plus de trouble ni de bouffée de fumée). Mesuré côté client : la faux reste à 2,1 studs
au moins du sol pendant le geste.

**Vue des mortels, voilée** (itération 2, `Client.DeathView`, `Client.DeathCues`, règles `Shared.DeathLook`) :
**rien sur le corps**, quel que soit l'éclairage (plus de trouble en verre, de remplissage, de fumée ni de braises ;
l'attribut `DeathLit` est retiré). Constaté dans Studio, cour éclairée par le lampadaire : rien à 10 ni à 20 studs, de
face comme de profil.
- **Dans un faisceau** (`DeathInBeam`, publié désormais aussi sur la Mort voilée par `Server.FlashlightService`) : la
  géométrie de la colonne de #98 (`DeathLook.column`, 19 ellipsoïdes en `Glass`, sans flancs de fumée ni volumes de
  fumée) fait onduler l'air là où elle se tient, verre à 0,9 de transparence, plein jusqu'à 12 studs du regard, plus
  rien à 18. Constaté à 10 studs : le lampadaire ondule à travers une silhouette pâle, à peine marquée. La dissipation
  par la lampe (3 s) est inchangée (#145).
- **Traces de près** (locales au mortel) : lampes de la maison et lampes torche qui vacillent sans coupure à moins de
  15 studs d'elle (baisse d'éclat jusqu'à 30 %, pleine à 3 studs) ; buée de respiration du mortel à moins de 12 studs ;
  givre à chacun de ses pas (un tous les 2,6 studs glissés, en quinconce de 0,45 stud) ; frôlement (son provisoire :
  le vent de chute de Roblox ralenti à 0,55, volume 0,12 à 0,35 selon la vitesse, coupé à 12 studs).
- **Itération 3 : givre cristallin.** Une trace par pas, tirée dans une planche de 4 (`tools/blender/frost_trace.py`,
  graine 1423, `blender -b --factory-startup --python tools/blender/frost_trace.py -- <sortie.png absolue> [aperçu.png]`
  ; un chemin relatif n'écrit rien ; source `assets/textures/death/frost_trace.png`, 1024 × 256, envoyée par Open
  Cloud, type Image, asset **126039985983776**, approuvée aussitôt) : 2 empreintes allongées (l'une en deux masses,
  avant et talon), 2 plaques irrégulières ; aiguilles de glace sur les 3 axes du givre avec branches à 60°, plus
  serrées au cœur, bord cassé par un bruit, grain fin et voile léger. Posée à plat par une `SurfaceGui` (face du dessus
  d'une pièce invisible carrée de 1,15 à 1,65 stud, `LightInfluence` 1 : éclairée comme le sol), blanc bleuté
  (214, 232, 250), tournée de ±22° autour de la marche ; transparence de 0,6 à 1 en 3,5 s (lissée, sans disparition
  sèche). Itération 2 : deux ovales blancs pleins, « des galets ». Mesuré dans Studio (cour, lampadaire) : 6 traces
  sur 16 studs glissés à 8 studs/s, côtés de 1,25 à 1,40 stud, transparence 0,60 au pas, effacées en 3,51 s ; lisibles
  à 5 et 10 studs, à peine à 20, rien dans le noir complet (230 ; 130).
- **Itération 3 : buée en bouffées.** Plus de particules devant la caméra (une tache blanche fixe au centre bas de
  l'écran) : une `ScreenGui` locale sous le HUD (`DeathBreath`, `DisplayOrder` −1) lance de petites bouffées de 3
  volutes (texture de fumée de #98, 105518246295498) qui montent du bas de l'écran (0,3 de la hauteur), grossissent et
  s'écartent en se dispersant (`DeathLook.puff` : montée rapide de l'opacité, lent effacement). Les volutes se
  partagent l'opacité de la bouffée (0,45 / 0,33 / 0,22) : même superposées, elles ne la dépassent pas. Traces :
  13 % au plus, taille 0,12 écran, toutes les 2,5 s (±15 %), 1 s ; signal : 25 % au plus, 0,17 écran, toutes les
  0,9 s pendant 3 s, 1,15 s. Mesuré dans Studio (Mort voilée à 10 studs) : bouffées à 2,2 / 2,6 / 2,3 s d'intervalle,
  durée 0,97 à 1,09 s, opacité de la volute principale 0,058.
- **Mesuré dans Studio** (lampadaire de la cour, éclat 1,5) : Mort voilée à 25 studs, éclat fixe ; à 7,7 studs, éclat
  de 1,28 à 1,42 (5 à 15 % de baisse) ; sous le lampadaire (6 studs), de 1,20 à 1,40 (7 à 20 %). Givre : 6 traces
  sur 16 studs glissés à 8 studs/s, effacées en 3,5 s. Le frôlement n'est pas mesuré (son non capté par la vidéo).
- **Signal de révélation** (`DeathLook.REVEAL_SIGNAL`, 25 studs, inchangé sauf la buée) : lampes qui vacillent fort
  (de 15 à 100 % avec 18 % d'images éteintes), bouffées de buée plus fortes que celles des traces (voir ci-dessus),
  souffle grave. En itération 2, la buée était posée sous le regard et plus diffuse (0,68, 0,6 stud) : au centre de
  l'écran, elle faisait une boule blanche qui cachait la Mort en train de se révéler (vidéo). **L'étoile blanche** de la vidéo de l'itération 1 était cette buée
  avant qu'elle reçoive sa texture de fumée (corrigé en `f0a9873`), pas l'indice `TrapCue` des pièges (#156).

**Captures de l'itération 3** (mêmes angles que l'itération 2, qui devient l'« avant ») : `docs/mort/v142/iter3/` :
viewmodel au spawn du hangar, révélation 0,3 / 0,6 s, voile 0,5 / 1,0 s ; givre derrière la Mort bot qui glisse en
(187 → 203 ; 92), mortel en (195 ; 97), (195 ; 102) et (195 ; 112) : 5, 10 et 20 studs ; dans le noir complet en
(230 ; 130) ; vidéo vue d'un mortel (`video/`, même cadrage que l'itération 2 : glissade, givre, buée, faisceau,
révélation) et sa planche (une image toutes les 0,5 s).

**Captures de l'itération 2** (Studio, ferme de #147, écran 1611 × 670) : `docs/mort/v142/iter2/` (viewmodel au
spawn du hangar (284 ; 3,65 ; 66) regard vers −Z, comme l'itération 1 ; vue d'un mortel : Mort bot figée par
`DebugBotIdle` en (195 ; 90) tournée vers +Z, à 5 studs du lampadaire de la cour ; mortel en (195 ; 100) et
(195 ; 110) de face, (185 ; 90) et (175 ; 90) de profil) ; vidéos `docs/mort/v142/iter2/video/` (révélation puis voile
vus de la Mort ; vue d'un mortel : glissade, givre, faisceau, révélation, Mort immobile au centre). L'itération 1
(`docs/mort/v142/apres/`) est l'« avant ».

**Captures de l'itération 1** (Studio, ferme de #147, écran 1611 × 670) : `docs/mort/v142/apres/` ; « avant » :
`docs/mort/v142/avant/vue-mort-repos.jpg` (même regard depuis (284 ; 6,46 ; 65,9)) et, pour la vue d'un mortel, les
captures de la colonne d'ombre de #98 (`docs/mort/v98/`, `docs/mort/mortel-ombre*.jpg`) : le bot Mort de la v1 ne se
fige pas, pas de cadrage identique possible. Vidéos : `docs/mort/v142/video/`. Rendus Blender des nouvelles poses :
`docs/renders/death/v142/`.

## Sculpt à la brosse (#89)

Les formules ont plafonné sur les détails fins (tête, torse, mains, faux) : ces pièces sont **sculptées avec les vraies
brosses de Blender** (Draw, Clay Strips, Crease, Inflate, Pinch, Smooth, Flatten…, multirésolution), dans la session
avec interface (MCP `blender`), chaque geste regardé à l'image.

- **Séances** `tools/blender/death/sessions/` (`head`, `torso`, `scythe` ; `hands` retirée en #109 : la base
  anatomique porte les formes des mains ; depuis #115, itération 3, ce sont des os maillés par script) :
  suites de traits posés en 3D sur la base construite par script (repères tirés de la posture : crâne, côtes, profil
  de la lame). `tools/blender/death/brush.py` projette chaque trait depuis une vue
  orthographique tournée vers la zone et le joue avec `bpy.ops.sculpt.brush_stroke` (rayon en studs, pression qui
  effile le trait, symétrie miroir X pour la tête et le torse). Chaque séance repart de la base : elle est rejouable.
- **Source versionnée** : `assets/sculpt/death_sculpt.blend` (Git LFS), un objet `<Pièce>__sculpt` par pièce (la base et
  sa multirésolution). `blender -b` ne peut pas rejouer les traits (pas de vue 3D pour les projeter) : la chaîne relit
  ce fichier (`tools/blender/death/sculpt.py`).
- **Pièce jouable** : même topologie que la base (poids d'os, UV, attributs gardés), sommets recalés sur le sculpt
  (« Apply Base » de la multirésolution). **Version détaillée de la cuisson** : le sculpt au niveau le plus fin, au
  lieu de la subdivision.
- **Garde-fou** : l'empreinte de la base est gardée avec le sculpt ; si le script construit une autre base, la chaîne
  échoue (« sculpt périmé »). Rejouer alors toutes les séances dans Blender avec interface, puis relancer la chaîne :

```python
p = r"<worktree>/tools/blender/death/sessions/run_all.py"
exec(open(p, encoding="utf-8").read(), {"__name__": "__main__", "__file__": p})
```

Les lanières (`Tatters`) restent écrites par script : leur base dépend du drapé de la robe.

**Manifeste** `tools/models/death.manifest.json` : noms des pièces et groupes, os, budgets, réglages de cuisson,
table de remontage (couleurs, matériaux, `SurfaceAppearance`, pièces et fumées ajoutées dans Studio, Humanoid).
`tests/specs/DeathManifest.spec.luau` (Lune, en CI) vérifie que chaque nom cherché par `Client.CloakAnimator`,
`Server.DeathBody` et `Client.DeathView` y figure, que les os sont ceux de `Shared.CloakMotion`, et que les mesures
versionnées (`death.measured.json`) tiennent dans les budgets.

**Budgets** (triangles, mesurés après épaisseur) : au plus **12 000 par pièce** (limite Roblox d'environ 20 000), total
de la Mort ≤ 70 000 (spectre de #81 : 59 000 environ ; #89 : 66 392 ; #109 : 68 696, au plus 10 560 par pièce, détail dans
`death.measured.json`). Textures : 1024 pour les grandes pièces, 512 pour les petites (spectre : 1024 pour `Cloak`,
`Shroud`, `Hands` et `Blade`, ce qu'on voit le plus, la lame longue et fine ; 512 pour `Torso`, visible seulement par
les trous de la robe, `Tatters`, rubans fins et à demi effacés dans l'ombre, `Sleeves`, `Shaft` et `ScytheHead`) ;
une pièce texturée coûte trois images (couleur, normales, rugosité), quatre pour le fer (métal, 64 px).

**Rendus de contrôle** : `blender -b --factory-startup --python tools/blender/render_views.py -- <dossier>` (8 vues :
face, 3/4, profil, dos, tête, main sur la faux, main griffue, lame ; Workbench, tissus éclaircis pour lire la forme),
`--textured` (EEVEE, textures cuites), `--silhouette` (4 vues en noir uni sur blanc : la silhouette doit se lire
seule), `--script <ancien death_model.py>` pour rendre une version antérieure (`git show main:...`).

**Matières CC0** (`assets/textures/cc0/`, Git LFS, 1k JPG ; `python -I tools/blender/fetch_cc0.py` les télécharge et
écrit `sources.json`) : toutes de [Poly Haven](https://polyhaven.com/license), licence **CC0 1.0** (domaine public,
sans attribution obligatoire) :

| Matière | Usage | Auteurs |
|---|---|---|
| [Rough Linen](https://polyhaven.com/a/rough_linen) | tissu (cape, capuche, manche) | Rico Cilliers, colormass |
| [Brown Leather](https://polyhaven.com/a/brown_leather) | cuir (poignée) | Rob Tuytel |
| [Rusty Metal 02](https://polyhaven.com/a/rusty_metal_02) | métal (lame, tête, bagues) | Rob Tuytel |
| [Dark Wood](https://polyhaven.com/a/dark_wood) | bois (manche) | Dario Barresi, Dimitrios Savva, Rico Cilliers |

Pas de matière de peau ni d'os CC0 convenable chez Poly Haven : la chair est procédurale (`textures.flesh_material`).
Textures cuites : `assets/textures/<modèle>/<Pièce>_color|normal|roughness.png` (et `_ao`, intermédiaire).

## Base générée dans Studio (rig R15, #73)

1. Générer la base dans Studio, sous le verrou Studio (`-AcquireStudio`) : `generate_avatar` pour un rig R15 (seul
   usage gardé : le rig invisible qui porte le Humanoid). Ces outils publient des assets permanents sur le compte du
   créateur de la place ; les pièces visibles se produisent par script (section précédente).
   Comparer plusieurs générations si la première trahit la direction artistique.
2. Retoucher dans Studio (mode Edit) sur une copie, puis la ranger sous `ReplicatedStorage.<Dossier>` avec un nom en
   `[A-Za-z0-9_-]`.
3. Exporter (section suivante), retirer les copies de travail de Studio, puis **reconnecter** Rojo (Release puis
   Acquire) : voir le piège ci-dessous.

## Exporter vers le dépôt

1. Depuis la racine du worktree : `lune run tools/rbxm/receive.luau` (serveur local, port 34990, le même que l'export
   de CSGO_surf_combat : un seul export à la fois, tous jeux confondus).
2. Exécuter `tools/rbxm/studio_export.luau` dans Studio (MCP `execute_luau`, contexte Edit) : il sérialise chaque
   modèle de `ReplicatedStorage.Characters` et l'envoie au serveur, qui écrit `assets/rbx/Characters/<Nom>.rbxm`,
   supprime les fichiers absents de la place, puis s'arrête.
   Le MCP refuse l'envoi tant que `localhost:34990` n'est pas dans la liste HTTP autorisée de l'Assistant
   (Studio > Assistant > Settings > MCP Permissions) ; c'est fait sur ce poste depuis #73.
3. Ajouter un dossier : l'ajouter à `FOLDERS` (`receive.luau`), à `sources` (`studio_export.luau`) et à
   `default.project.json`.

**Piège : un `MeshPart` créé par la synchronisation en direct de Rojo arrive sans mesh** (`MeshId` vide, boîte grise),
par exemple quand on ajoute un dossier au projet pendant que Studio est connecté. Rojo 7.7 ne crée correctement les
MeshParts qu'à la connexion (endpoint `/api/serialize`) : supprimer l'instance vide dans Studio, puis
`-ReleaseStudio` et `-AcquireStudio`. Constaté et corrigé ainsi pendant #73.

**Ne pas réécrire un `.rbxm` pendant que Studio est connecté à ce serveur Rojo** (règle reprise de CSGO_surf_combat :
Rojo peut remplacer un `Model` par une copie sans `PrimaryPart`) : déconnecter avant l'export ou reconnecter après.
