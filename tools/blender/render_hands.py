"""Rendus de contrôle des mains de la Mort (#109) : gros plans cadrés sur les os du corps (`BodyRig`), donc valables
pour toute version du modèle (avant / après sous les mêmes angles).

  blender -b --factory-startup --python tools/blender/render_hands.py -- <dossier> [--script <death_model.py>]
          [--textured] [--no-drape]

Vues (main gauche, sauf la prise) :
- hand_open_palm : main ouverte (doigts dépliés par la pose des os), vue côté paume, doigts vers le haut ;
- hand_profile : main au repos de profil, côté pouce, poignet compris ;
- hand_grip : main droite serrée sur le manche, gros plan de face (cadrage de la capture de référence) ;
- hand_back : dos de la main ouverte (tendons, jointures, ongles) ;
- grip_back : main droite vue du côté du corps (dos de la main, pouce, bouts des doigts sur le manche) ;
- grip_fingers : main droite vue du côté des doigts, d'un peu sous la main (angles aux jointures, crochets).
Robe, suaire, lanières et torse sont cachés (ils masqueraient la main) ; manches et faux restent, sauf pour la main
ouverte (manches cachées : poignet et avant-bras visibles).
"""

import os
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import render_views  # noqa: E402

HIDDEN = ("Cloak", "Shroud", "Tatters", "Torso")
FINGERS = ("Index", "Middle", "Ring", "Pinky", "Thumb")


def args():
    """Cette méthode permet de lire le dossier de sortie et les options passés après `--`."""
    argv = sys.argv[sys.argv.index("--") + 1 :]
    opts = {"out": os.path.abspath(argv[0]), "model": "death", "script": None, "textured": False, "drape": True,
            "silhouette": False}
    k = 1
    while k < len(argv):
        a = argv[k]
        if a == "--script":
            opts["script"] = argv[k + 1]
            k += 1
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


def shot_frame(sc, cam, out, name, target, view_dir, up, dist, lens=50):
    """Cette méthode permet de rendre une vue cadrée sur `target`, caméra du côté `view_dir`, `up` vers le haut de
    l'image."""
    cam.location = target + view_dir.normalized() * dist
    fwd = (target - cam.location).normalized()
    up = (up - fwd * up.dot(fwd)).normalized()
    right = fwd.cross(up)
    rot = Matrix((right, up, -fwd)).transposed()
    cam.rotation_euler = rot.to_euler()
    cam.data.lens = lens
    sc.render.filepath = os.path.join(out, f"{name}.png")
    bpy.ops.render.render(write_still=True)


def main():
    """Cette méthode permet de construire le modèle puis de rendre les gros plans des mains."""
    opts = args()
    render_views.build(opts)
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
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    os.makedirs(opts["out"], exist_ok=True)
    bpy.context.view_layer.update()
    # main gauche au repos, de profil (côté pouce), poignet compris
    wrist, axis, dorsal, lat, centre = hand_frame(rig, "L_")
    shot_frame(sc, cam, opts["out"], "hand_profile", centre - axis * 0.1, lat + dorsal * 0.15, dorsal, 2.0)
    # main droite sur le manche : de face (cadrage de la référence), puis côté du corps
    import death.scythe as scythe

    g = scythe.shaft_point(scythe.GRIP_T)
    sax = scythe.shaft_axis(scythe.GRIP_T)
    shot_frame(sc, cam, opts["out"], "hand_grip", g + sax * 0.05, Vector((0.25, 1.0, 0.1)), sax, 1.7)
    shot_frame(sc, cam, opts["out"], "grip_back", g + sax * 0.05, Vector((-0.9, 0.5, 0.0)), sax, 1.7)
    # prise vue du côté des doigts, d'un peu sous la main (le long du manche) : angles aux jointures, crochets du bout
    # des doigts
    # repère fixe de la poignée (le même pour toutes les versions du modèle) : à l'opposé du côté paume
    _g, _ax, palm, side = scythe.hand_frame()
    fing = -palm
    shot_frame(sc, cam, opts["out"], "grip_fingers", g - sax * 0.06, fing * 0.8 - sax * 0.6 + side * 0.2, sax, 1.6)
    # main gauche ouverte (doigts dépliés), sans les manches : paume puis dos (tendons, jointures, ongles)
    for o in bpy.data.objects:
        if o.type == "MESH" and o.data.name.split(".")[0] == "Sleeves":
            o.hide_render = True
    straighten(rig, "L_")
    wrist, axis, dorsal, lat, centre = hand_frame(rig, "L_")
    centre = (wrist + (rig.matrix_world @ rig.pose.bones["L_Middle3"].tail)) / 2
    shot_frame(sc, cam, opts["out"], "hand_open_palm", centre - axis * 0.15, -dorsal, axis, 2.2)
    shot_frame(sc, cam, opts["out"], "hand_back", centre, dorsal, axis, 1.6)


if __name__ == "__main__":
    main()
