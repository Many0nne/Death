"""Captures et mesures du rig des bras de la Mort (#110), sur une scène construite par la chaîne :

  blender -b --factory-startup --python tools/blender/pipeline.py -- --no-write --blend <scène.blend>
  blender -b --factory-startup <scène.blend> --python tools/blender/render_rig.py -- <dossier>

Le script ne lit que la scène (armature `BodyRig`, pièces `Hands`, `Sleeves`, faux) : il rend de la même façon une
version antérieure du modèle (avant / après sous les mêmes angles). Bras droit :
- `model_front`, `model_three_quarter`, `model_side` : modèle entier dans sa pose de repos (forme, Workbench) ;
- `grip_front` : la main droite sur le manche, de face, cadrée sur l'os de la main ;
- `pronation_<angle>_dos|profil` : avant-bras tourné de -80, 0 et +80° (pronation / supination), vu du dos de la main
  et du côté du pouce au repos, manche cachée (os du radius et du cubitus visibles) ; depuis #110, l'os
  `R_Radius` tourne autour de l'axe de pronation (le radius autour du cubitus, la main avec lui) ; avant, l'os
  `R_Forearm` tournait sur lui-même (tout l'avant-bras et la manche) ;
- `elbow_<angle>_profil|trois_quarts` : coude plié à 90 et 130° (angle entre le bras et l'avant-bras), avec la manche.
Mesures affichées (lignes `RIG`) : aire des triangles de la manche près du coude et du poignet (rapport à la pose de
repos : centiles 1 et 5, minimum), sommets de la manche entrés dans l'os (à moins de ARM_RADIUS de l'axe du bras),
os du cubitus entrés dans le carpe pendant la pronation.
"""

import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import render_views  # noqa: E402

HIDDEN = ("Cloak", "Shroud", "Tatters", "Torso")
SCYTHE = ("Blade", "Edge", "Engraving", "ScytheHead", "Gem", "Rings", "Shaft", "Grip", "Pommel")
# rayon de l'os du bras (stud) : un sommet de la manche plus près de l'axe du bras est entré dans le bras
ARM_RADIUS = 0.06
# zone mesurée autour d'une articulation (stud)
ZONE = 0.45
PRONATION = (-80, 0, 80)
ELBOW = (90, 130)
MODEL_VIEWS = ("front", "three_quarter", "side")
# vues du modèle entier : positions de render_views, cadrage plus serré (le modèle remplit l'image)
MODEL_TARGET = Vector((0.3, 0.4, 0.1))
MODEL_LENS = 62
# vues de la main droite sur le manche (directions fixes du repère du modèle) : de face (comme la capture de
# référence), de l'extérieur, d'au-dessus côté pouce, du côté du corps
GRIP_VIEWS = {"grip_front": Vector((0.25, 1.0, 0.1)), "grip_outside": Vector((1.0, 0.15, 0.1)),
              "grip_top": Vector((0.3, 0.5, 1.0)), "grip_body": Vector((-0.9, 0.5, 0.0))}


def part(name):
    """Cette méthode permet de donner l'objet d'une pièce par le nom de son maillage."""
    return next(o for o in bpy.data.objects if o.type == "MESH" and o.data.name.split(".")[0] == name)


def world_bone(rig, name):
    """Cette méthode permet de donner (tête, queue) monde d'un os posé."""
    pb = rig.pose.bones[name]
    return rig.matrix_world @ pb.head, rig.matrix_world @ pb.tail


def rotate_bone(rig, name, axis, pivot, angle):
    """Cette méthode permet de tourner un os posé (et ses enfants) de `angle` degrés autour d'un axe monde passant par
    `pivot`."""
    pb = rig.pose.bones[name]
    mw = rig.matrix_world
    r = Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(angle), 4, axis.normalized()) @ Matrix.Translation(-pivot)
    pb.matrix = mw.inverted() @ (r @ (mw @ pb.matrix))
    bpy.context.view_layer.update()


def reset(rig):
    """Cette méthode permet de remettre l'armature dans sa pose de repos."""
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()


def evaluated(ob):
    """Cette méthode permet de lire les sommets et triangles d'une pièce déformée par l'armature."""
    deps = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(deps)
    me = ev.to_mesh()
    me.calc_loop_triangles()
    verts = [ob.matrix_world @ v.co for v in me.vertices]
    tris = [tuple(t.vertices) for t in me.loop_triangles]
    ev.to_mesh_clear()
    return verts, tris


def tri_area(v, t):
    """Cette méthode permet de donner l'aire d'un triangle."""
    return (v[t[1]] - v[t[0]]).cross(v[t[2]] - v[t[0]]).length / 2


def area_ratios(rest, posed, tris, centre):
    """Cette méthode permet de mesurer l'écrasement de la manche près d'une articulation : rapport de l'aire de chaque
    triangle posé à son aire au repos (centiles 1 et 5, minimum)."""
    out = []
    for t in tris:
        c = (rest[t[0]] + rest[t[1]] + rest[t[2]]) / 3
        if (c - centre).length > ZONE:
            continue
        a0 = tri_area(rest, t)
        if a0 > 1e-7:
            out.append(tri_area(posed, t) / a0)
    out.sort()
    if not out:
        return {}
    return {"p1": round(out[len(out) // 100], 3), "p5": round(out[len(out) // 20], 3), "min": round(out[0], 3),
            "n": len(out)}


def inside_arm(posed, segs):
    """Cette méthode permet de compter les sommets de la manche entrés dans l'os du bras (à moins de ARM_RADIUS de l'axe
    du bras ou de l'avant-bras posés)."""
    n = 0
    for p in posed:
        for a, b in segs:
            ab = b - a
            t = max(0.0, min(1.0, (p - a).dot(ab) / ab.length_squared))
            if (p - (a + ab * t)).length < ARM_RADIUS:
                n += 1
                break
    return n


def owner_ranges(hands):
    """Cette méthode permet de séparer les sommets de la pièce des mains par os principal (groupe de sommets)."""
    names = {g.index: g.name for g in hands.vertex_groups}
    by = {}
    for v in hands.data.vertices:
        if v.groups:
            g = max(v.groups, key=lambda x: x.weight)
            by.setdefault(names[g.group], []).append(v.index)
    return by


def ulna_in_carpus(rig, hands, by):
    """Cette méthode permet de mesurer, dans la pose courante, l'enfoncement du cubitus dans les os de la main
    (carpe) : distance signée minimale (stud, négative : entré) des sommets du cubitus à la surface du carpe ; sans os
    `R_Radius` (avant #110), le cubitus tourne avec la main : rien à mesurer."""
    if "R_Radius" not in rig.pose.bones:
        return None
    verts, _t = evaluated(hands)
    me = hands.data
    carp = set(by.get("R_Hand", []))
    faces = [list(p.vertices) for p in me.polygons if all(i in carp for i in p.vertices)]
    if not faces:
        return None
    tree = BVHTree.FromPolygons(verts, faces)
    wrist = world_bone(rig, "R_Hand")[0]
    best = 1.0
    for i in by.get("R_Forearm", []):
        p = verts[i]
        if (p - wrist).length > 0.2:
            continue
        hit = tree.find_nearest(p)
        if hit[0] is None:
            continue
        d = (p - hit[0]).length
        if (p - hit[0]).dot(hit[1]) < 0:
            d = -d
        best = min(best, d)
    return round(best, 4)


class Camera:
    """Caméra des rendus (Workbench, forme)."""

    def __init__(self, sc, out):
        """Cette méthode permet de préparer la caméra et le dossier de sortie."""
        self.sc, self.out = sc, out
        self.cam = bpy.data.objects.new("RigCam", bpy.data.cameras.new("RigCam"))
        sc.collection.objects.link(self.cam)
        sc.camera = self.cam
        os.makedirs(out, exist_ok=True)

    def shot(self, name, target, view_dir, up, dist, lens=50):
        """Cette méthode permet de rendre une vue du côté `view_dir` de `target`, `up` vers le haut de l'image."""
        cam = self.cam
        cam.location = target + view_dir.normalized() * dist
        fwd = (target - cam.location).normalized()
        up = (up - fwd * up.dot(fwd)).normalized()
        cam.rotation_euler = Matrix((fwd.cross(up), up, -fwd)).transposed().to_euler()
        cam.data.lens = lens
        self.sc.render.filepath = os.path.join(self.out, f"{name}.png")
        bpy.ops.render.render(write_still=True)


def hide(names, state=True):
    """Cette méthode permet de cacher (ou montrer) au rendu les pièces nommées."""
    for o in bpy.data.objects:
        if o.type == "MESH" and o.data.name.split(".")[0] in names:
            o.hide_render = state


def main():
    """Cette méthode permet de rendre les vues du rig et d'afficher ses mesures."""
    out = os.path.abspath(sys.argv[sys.argv.index("--") + 1])
    sc = bpy.context.scene
    render_views.setup_form(sc)
    sc.render.resolution_x, sc.render.resolution_y = 800, 1000
    for o in bpy.data.objects:
        if o.type == "ARMATURE":
            o.hide_render = True
    rig = bpy.data.objects["BodyRig"]
    reset(rig)
    cam = Camera(sc, out)
    report = {"bones": len(rig.data.bones), "names": [b.name for b in rig.data.bones]}
    for name in MODEL_VIEWS:
        pos, target, _lens = render_views.VIEWS[name]
        cam.cam.location = Vector(pos)
        cam.cam.rotation_euler = (MODEL_TARGET - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
        cam.cam.data.lens = MODEL_LENS
        sc.render.filepath = os.path.join(out, f"model_{name}.png")
        bpy.ops.render.render(write_still=True)
    sc.render.resolution_x, sc.render.resolution_y = 900, 900
    hide(HIDDEN)
    # repère du bras droit au repos (fixe pour toutes les poses) : coude, poignet, dos de la main, axe du coude
    sh = world_bone(rig, "R_UpperArm")[0]
    el, wr = world_bone(rig, "R_Forearm")
    hw, ht = world_bone(rig, "R_Hand")
    fore = (wr - el).normalized()
    hinge = (el - sh).cross(wr - el).normalized()
    if hinge.x < 0:  # vues du côté extérieur du bras droit (le bras gauche reste derrière)
        hinge = -hinge
    lat = (world_bone(rig, "R_Index1")[0] - world_bone(rig, "R_Pinky1")[0])
    hax = (ht - hw).normalized()
    dorsal = hax.cross((lat - hax * lat.dot(hax)).normalized())
    if dorsal.dot((ht + hw) / 2 - shaft_centre()) < 0:
        dorsal = -dorsal
    gc = (hw + ht) / 2
    for name, view in GRIP_VIEWS.items():
        cam.shot(name, gc, view, Vector((0, 0, 1)), 1.7)
    hands, sleeves = part("Hands"), part("Sleeves")
    by = owner_ranges(hands)
    rest_s, tris_s = evaluated(sleeves)
    # pronation / supination : l'avant-bras vu de dos (côté dos de la main) et de profil (axe du coude)
    hide(SCYTHE)
    has_radius = "R_Radius" in rig.pose.bones
    # avant-bras visible (hors de la manche) et main : radius et cubitus autour du poignet
    centre = wr + (ht - hw) * 0.3 - fore * 0.25
    radial = (lat - hax * lat.dot(hax)).normalized()
    for ang in PRONATION:
        reset(rig)
        if has_radius:
            rh, uh = world_bone(rig, "R_Radius")
            rotate_bone(rig, "R_Radius", uh - rh, rh, ang)
        else:
            rotate_bone(rig, "R_Forearm", wr - el, el, ang)
        posed, _t = evaluated(sleeves)
        report[f"pronation_{ang}"] = {"sleeve_wrist": area_ratios(rest_s, posed, tris_s, wr),
                                      "ulna_in_carpus": ulna_in_carpus(rig, hands, by)}
        hide(("Sleeves",))
        cam.shot(f"pronation_{ang:+d}_dos", centre, dorsal, fore, 1.5)
        cam.shot(f"pronation_{ang:+d}_profil", centre, radial, fore, 1.5)
        hide(("Sleeves",), False)
    # coude plié à 90 et 130° (angle entre le bras et l'avant-bras), manche comprise
    for flex in ELBOW:
        reset(rig)
        now = math.degrees((el - sh).angle(wr - el))
        sign = 1.0 if (el - sh).cross(wr - el).dot(hinge) > 0 else -1.0
        rotate_bone(rig, "R_Forearm", hinge * sign, el, flex - now)
        e2, w2 = world_bone(rig, "R_Forearm")
        posed, _t = evaluated(sleeves)
        segs = [(sh, e2), (e2, w2)]
        report[f"elbow_{flex}"] = {"from": round(now, 1), "measured": round(math.degrees((el - sh).angle(w2 - e2)), 1),
                                   "sleeve_elbow": area_ratios(rest_s, posed, tris_s, el),
                                   "sleeve_in_arm": inside_arm(posed, segs)}
        mid = (sh + e2 + w2) / 3
        cam.shot(f"elbow_{flex}_profil", mid, hinge, Vector((0, 0, 1)), 4.2)
        cam.shot(f"elbow_{flex}_trois_quarts", mid, hinge + Vector((0, 1.2, 0.3)), Vector((0, 0, 1)), 4.2)
    reset(rig)
    report["rest_sleeve_in_arm"] = inside_arm(rest_s, [(sh, el), (el, wr)])
    with open(os.path.join(out, "rig.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=1)
    for k, v in report.items():
        print(f"RIG {k}: {v}")


def shaft_centre():
    """Cette méthode permet de donner le centre de la poignée de cuir (la main droite serre le manche autour), pour
    orienter le dos de la main hors du manche."""
    g = part("Grip")
    pts = [g.matrix_world @ v.co for v in g.data.vertices]
    return sum(pts, Vector()) / len(pts)


if __name__ == "__main__":
    main()
