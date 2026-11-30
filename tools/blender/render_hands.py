"""Rendus de contrôle des mains de la Mort (#109, #115) : gros plans cadrés sur les os du corps (`BodyRig`), donc
valables pour toute version du modèle (avant / après sous les mêmes angles).

  blender -b --factory-startup --python tools/blender/render_hands.py -- <dossier> [--script <death_model.py>]
          [--textured] [--no-drape] [--ref]

Vues (main gauche, sauf la prise) :
- hand_open_palm : main ouverte (doigts dépliés par la pose des os), vue côté paume, doigts vers le haut ;
- hand_profile : main au repos de profil, côté pouce, poignet compris ;
- hand_grip : main droite serrée sur le manche, gros plan de face (cadrage de la capture de référence) ;
- hand_back : dos de la main ouverte (métacarpiens, carpe, phalanges) ;
- tip_index (#115, itération 4) : gros plan du bout de l'index de la main ouverte, de profil (phalange distale et
  bout de la phalange moyenne), cadré sur l'os du rig `L_Index3` ;
- grip_back : main droite vue du côté du corps (dos de la main, pouce, bouts des doigts sur le manche) ;
- grip_fingers : main droite vue du côté des doigts, d'un peu sous la main (angles aux jointures, crochets) ;
- grip_thumb (#115) : la prise vue du côté du pouce, qui doit se refermer par-dessus l'index et le majeur ;
- wire_back, wire_palm, wire_profile (#115) : arêtes du maillage sur la forme (boucles du poignet, des jointures et
  des phalanges, pour le rig de #110).
Robe, suaire, lanières et torse sont cachés (ils masqueraient la main) ; manches et faux restent, sauf pour la main
ouverte (manches cachées : poignet et avant-bras visibles).

`--ref` rend aussi, sous les mêmes caméras, la référence posée comme la main (`ref/`) : les os scannés BodyParts3D de
#119 seulement mis à l'échelle (sans l'allongement de spectre), mêmes rotations des os ; jamais exportée. Depuis #115
(itération 5), la pièce des mains est faite de ces mêmes os scannés, allongés en spectre.
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import render_views  # noqa: E402

HIDDEN = ("Cloak", "Shroud", "Tatters", "Torso")
FINGERS = ("Index", "Middle", "Ring", "Pinky", "Thumb")
# épaisseur des arêtes des vues filaires (stud)
WIRE = 0.0007
# vue de la prise côté pouce : angle autour du manche depuis la direction du poignet (degrés)
GRIP_THUMB_TURN = -110.0
# gros plan du bout de l'index : centre de l'image le long de l'os du rig `L_Index3` (0 : jointure, 1 : queue) et
# distance de la caméra (stud, objectif de 50 mm : environ 0,4 stud de champ), hauteur de la caméra au-dessus du plan
# de la main (part du dos face au côté index : les doigts voisins passent sous l'index au lieu de se superposer)
TIP_FRAME = 0.15
TIP_DIST = 0.55
TIP_RISE = 0.7


def args():
    """Cette méthode permet de lire le dossier de sortie et les options passés après `--`."""
    argv = sys.argv[sys.argv.index("--") + 1 :]
    opts = {"out": os.path.abspath(argv[0]), "model": "death", "script": None, "textured": False, "drape": True,
            "silhouette": False, "ref": None}
    k = 1
    while k < len(argv):
        a = argv[k]
        if a == "--script":
            opts["script"] = argv[k + 1]
            k += 1
        elif a == "--ref":
            opts["ref"] = True
        elif a == "--textured":
            opts["textured"] = True
        elif a == "--no-drape":
            opts["drape"] = False
        else:
            raise SystemExit(f"option inconnue : {a}")
        k += 1
    return opts


def hand_frame(rig, p):
    """Cette méthode permet de donner le repère d'une main d'après les os posés (préfixe `p`) : poignet, axe de la main,
    côté dos, côté index, centre de la main."""
    pb = rig.pose.bones
    mw = rig.matrix_world
    wrist = mw @ pb[p + "Hand"].head
    knuckles = mw @ pb[p + "Hand"].tail
    lat = (mw @ pb[p + "Index1"].head) - (mw @ pb[p + "Pinky1"].head)
    axis = (knuckles - wrist).normalized()
    lat = (lat - axis * lat.dot(axis)).normalized()
    dorsal = lat.cross(axis) if p == "L_" else axis.cross(lat)
    centre = (wrist + (mw @ pb[p + "Middle3"].tail)) / 2
    return wrist, axis, dorsal, lat, centre


def straighten(rig, p):
    """Cette méthode permet de déplier les doigts d'une main par la pose des os (jointures de base ramenées dans le
    plan de la paume, phalanges suivantes dans le prolongement) lorsqu'on rend la main ouverte."""
    bpy.context.view_layer.update()
    _w, axis, dorsal, _lat, _c = hand_frame(rig, p)
    mw = rig.matrix_world
    for f in FINGERS:
        for k in (1, 2, 3):
            pb = rig.pose.bones[f"{p}{f}{k}"]
            head = mw @ pb.head
            cur = (mw @ pb.tail) - head
            if k == 1:
                want = cur - dorsal * cur.dot(dorsal) * (0.0 if f == "Thumb" else 1.0)
                if f != "Thumb":
                    want = (want.normalized() + axis * 0.15).normalized() * cur.length
            else:
                parent = rig.pose.bones[f"{p}{f}{k - 1}"]
                want = ((mw @ parent.tail) - (mw @ parent.head)).normalized() * cur.length
            rot = cur.rotation_difference(want).to_matrix().to_4x4()
            m = mw @ pb.matrix
            t = Matrix.Translation(head)
            pb.matrix = mw.inverted() @ (t @ rot @ t.inverted() @ m)
            bpy.context.view_layer.update()


def objects(prefix):
    """Cette méthode permet de lister les objets maillés dont le nom commence par `prefix`."""
    return [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith(prefix)]


def hands_objects():
    """Cette méthode permet de donner la pièce des mains (avant comme après le remontage par la chaîne)."""
    return [o for o in bpy.data.objects if o.type == "MESH" and o.data.name.split(".")[0] == "Hands"]


def skin_debug(rig):
    """Cette méthode permet de faire suivre la pose des rendus (main ouverte) à la référence posée (objets de débogage) :
    modificateur d'armature sur le rig du corps."""
    for o in objects("DebugRef"):
        mod = o.modifiers.new("Armature", "ARMATURE")
        mod.object = rig


def wire_copy(src):
    """Cette méthode permet de créer, caché, un double filaire de la pièce des mains (mêmes modificateurs, puis
    arêtes en fil sombre) pour les vues filaires."""
    ob = src.copy()
    ob.data = src.data.copy()
    ob.name = "HandsWire"
    bpy.context.scene.collection.objects.link(ob)
    mod = ob.modifiers.new("Wire", "WIREFRAME")
    mod.thickness = WIRE
    mod.use_replace = True
    mod.use_even_offset = True
    mat = bpy.data.materials.new("Wire")
    mat.diffuse_color = (0.05, 0.05, 0.06, 1)
    ob.data.materials.clear()
    ob.data.materials.append(mat)
    ob.hide_render = True
    return ob


class Shots:
    """Rendus d'une série de vues, avec la référence posée sous la même caméra."""

    def __init__(self, sc, cam, opts):
        """Cette méthode permet de préparer les rendus (scène, caméra, options)."""
        self.sc, self.cam, self.opts = sc, cam, opts
        self.skin = hands_objects()
        self.ref = objects("DebugRef")
        if self.ref:
            os.makedirs(os.path.join(opts["out"], "ref"), exist_ok=True)

    def place(self, target, view_dir, up, dist, lens):
        """Cette méthode permet de poser la caméra du côté `view_dir` de `target`, `up` vers le haut de l'image."""
        cam = self.cam
        cam.location = target + view_dir.normalized() * dist
        fwd = (target - cam.location).normalized()
        up = (up - fwd * up.dot(fwd)).normalized()
        right = fwd.cross(up)
        cam.rotation_euler = Matrix((right, up, -fwd)).transposed().to_euler()
        cam.data.lens = lens

    def render(self, path):
        """Cette méthode permet de rendre l'image courante dans `path`."""
        self.sc.render.filepath = path
        bpy.ops.render.render(write_still=True)

    def shot(self, name, target, view_dir, up, dist, lens=50):
        """Cette méthode permet de rendre une vue des mains, puis, si elle existe, de la référence posée, sous la même
        caméra."""
        self.place(target, view_dir, up, dist, lens)
        out = self.opts["out"]
        self.render(os.path.join(out, f"{name}.png"))
        for sub, obs in (("ref", self.ref),):
            if not obs:
                continue
            for o in self.skin:
                o.hide_render = True
            for o in obs:
                o.hide_render = False
            self.render(os.path.join(out, sub, f"{name}.png"))
            for o in obs:
                o.hide_render = True
            for o in self.skin:
                o.hide_render = False

    def wire(self, name, target, view_dir, up, dist, lens=50):
        """Cette méthode permet de rendre une vue filaire : la forme, avec ses arêtes en fil sombre par-dessus."""
        wires = [wire_copy(o) for o in self.skin]
        for o in wires:
            o.hide_render = False
        self.place(target, view_dir, up, dist, lens)
        self.render(os.path.join(self.opts["out"], f"{name}.png"))
        for o in wires:
            bpy.data.objects.remove(o, do_unlink=True)


def main():
    """Cette méthode permet de construire le modèle puis de rendre les gros plans des mains."""
    opts = args()
    if opts["ref"]:
        os.environ["DTH_HAND_REF"] = "1"
    render_views.build(opts)
    try:  # mesures des mains de la version construite (absentes des anciennes versions)
        import death.anatomy as anatomy
        import death.hand as handlib

        print("HANDS joints", getattr(anatomy, "JOINT_GAPS", None), "flipped", anatomy.FLIPPED)
        print("HANDS thumb", {k: v for k, v in handlib.GRIP_REPORT.items() if k.startswith("thumb")})
    except (ImportError, AttributeError):
        pass
    sc = bpy.context.scene
    sc.render.resolution_x, sc.render.resolution_y = 900, 900
    if opts["textured"]:
        render_views.setup_textured(sc, opts["model"])
    else:
        render_views.setup_form(sc)
    for o in bpy.data.objects:
        if o.type == "ARMATURE" or (o.type == "MESH" and o.data.name.split(".")[0] in HIDDEN):
            o.hide_render = True
    rig = bpy.data.objects["BodyRig"]
    skin_debug(rig)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    os.makedirs(opts["out"], exist_ok=True)
    bpy.context.view_layer.update()
    shots = Shots(sc, cam, opts)
    # main gauche au repos, de profil (côté pouce), poignet compris
    wrist, axis, dorsal, lat, centre = hand_frame(rig, "L_")
    shots.shot("hand_profile", centre - axis * 0.1, lat + dorsal * 0.15, dorsal, 2.0)
    if not opts["textured"]:
        shots.wire("wire_profile", centre - axis * 0.1, lat + dorsal * 0.15, dorsal, 1.6)
    # main droite sur le manche : de face (cadrage de la référence), puis côté du corps
    import death.scythe as scythe

    g = scythe.shaft_point(scythe.GRIP_T)
    sax = scythe.shaft_axis(scythe.GRIP_T)
    shots.shot("hand_grip", g + sax * 0.05, Vector((0.25, 1.0, 0.1)), sax, 1.7)
    shots.shot("grip_back", g + sax * 0.05, Vector((-0.9, 0.5, 0.0)), sax, 1.7)
    # prise vue du côté des doigts, d'un peu sous la main (le long du manche) : angles aux jointures, crochets du bout
    # des doigts ; repère fixe de la poignée (le même pour toutes les versions du modèle) : à l'opposé du côté paume
    _g, _ax, palm, side = scythe.hand_frame()
    fing = -palm
    shots.shot("grip_fingers", g - sax * 0.06, fing * 0.8 - sax * 0.6 + side * 0.2, sax, 1.6)
    # prise vue du côté du pouce (#115) : caméra hors du manche, du côté où le pouce fait le tour, un peu au-dessus ;
    # repère fixe (direction du poignet, fixé par la posture, tournée de GRIP_THUMB_TURN autour du manche), le même
    # pour toutes les versions du modèle
    mw = rig.matrix_world
    q = (mw @ rig.pose.bones["R_Hand"].head) - g
    radial = (q - sax * q.dot(sax)).normalized()
    view = Matrix.Rotation(math.radians(GRIP_THUMB_TURN), 3, sax) @ radial
    shots.shot("grip_thumb", g - sax * 0.13, view + sax * 0.35, sax, 1.5)
    # main gauche ouverte (doigts dépliés), sans les manches : paume puis dos (tendons, jointures, ongles)
    for o in bpy.data.objects:
        if o.type == "MESH" and o.data.name.split(".")[0] == "Sleeves":
            o.hide_render = True
    straighten(rig, "L_")
    wrist, axis, dorsal, lat, centre = hand_frame(rig, "L_")
    centre = (wrist + (mw @ rig.pose.bones["L_Middle3"].tail)) / 2
    shots.shot("hand_open_palm", centre - axis * 0.15, -dorsal, axis, 2.2)
    shots.shot("hand_back", centre, dorsal, axis, 1.6)
    # bout de l'index de profil (#115, itération 4) : côté index de la main, un peu au-dessus, l'axe du doigt à
    # l'horizontale de l'image
    head = mw @ rig.pose.bones["L_Index3"].head
    tail = mw @ rig.pose.bones["L_Index3"].tail
    shots.shot("tip_index", head.lerp(tail, TIP_FRAME), lat + dorsal * TIP_RISE, dorsal, TIP_DIST)
    if not opts["textured"]:
        shots.wire("wire_palm", centre - axis * 0.1, -dorsal, axis, 1.7)
        shots.wire("wire_back", centre - axis * 0.1, dorsal, axis, 1.7)


if __name__ == "__main__":
    main()
