"""Poses de test articulées de la main de la Mort (#115, itération 5 ; #110 : griffe, prise sur le manche, gros plans
filaires) : la main droite seule (os scannés allongés en spectre, déformation rigide par os), pour vérifier que les os
tournent autour des vraies articulations sans entrer dans leur voisin. Sans interface, sans construire le modèle.

  blender -b --factory-startup --python tools/blender/render_hand_poses.py -- <dossier> [--src <tools/blender>]

`--src` : lit les modules d'une autre version (dossier `tools/blender` d'un ancien commit, extrait par `git archive`)
pour rendre l'« avant » sous les mêmes caméras.

Écrit `<dossier>/pose_<nom>.png` (vue de profil côté pouce et vue du dos, côte à côte dans la scène) et
`<dossier>/wire_<nom>.png` (gros plans filaires du poing : poignet, jointures, base du pouce), et affiche, par pose,
l'interstice minimal de chaque articulation (stud, négatif : os entré dans son voisin) et les faces retournées.
Dans la vue de profil, la paume est à gauche (côté du pouce), le dos à droite.

« Main ouverte » : aucune flexion appliquée, donc la pose de repos du scan BodyParts3D, doigts un peu fléchis vers la
paume (#115, itération 6 : ligne `REPOS`, de +6 à +24° par articulation, aucune hyperextension). « Prise » : la pose de
la main droite du modèle sur le manche (solveur de anatomy.pose_hand), ramenée dans le repère de la main, le cuir de la
poignée en cylindre.
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[sys.argv.index("--src") + 1] if "--src" in sys.argv else HERE
sys.path.insert(0, os.path.abspath(SRC))
from death import anatomy, posture  # noqa: E402
from death import hand as handlib  # noqa: E402
from lib import mesh  # noqa: E402

# flexion par phalange (degrés : base, milieu, bout) ; pouce : métacarpien, phalange proximale, distale
POSES = {
    "poing": {"Index": (85, 100, 65), "Middle": (88, 102, 70), "Ring": (90, 100, 70), "Pinky": (92, 95, 65),
              "Thumb": (20, 50, 60)},
    "ouverte": {d: (0, 0, 0) for d in handlib.DIGITS},
    "prise": None,
    # griffe (#110) : jointures de base en légère extension, milieu et bout fortement pliés, pouce écarté et plié
    "griffe": {"Index": (-10, 75, 55), "Middle": (-8, 80, 58), "Ring": (-6, 82, 60), "Pinky": (-4, 85, 60),
               "Thumb": (0, 30, 45)},
    "paume_haut": {"Index": (10, 15, 10), "Middle": (12, 18, 10), "Ring": (14, 20, 12), "Pinky": (16, 22, 14),
                   "Thumb": (0, 10, 10)},
}
# rotation de la main autour de son grand axe (degrés) : paume vers le haut pour la dernière pose
ROLL = {"poing": 0.0, "ouverte": 0.0, "prise": 0.0, "griffe": 0.0, "paume_haut": 180.0}
# gros plans filaires du poing (#110) : (nom, point visé dans le repère de la main, direction de la caméra, distance)
WIRE_VIEWS = (
    ("poignet", Vector((0.0, 0.02, 0.0)), Vector((0.15, -0.35, 1.0)), 0.75),
    ("jointures", Vector((0.0, 0.3, 0.02)), Vector((0.0, 0.6, 1.0)), 0.75),
    ("pouce", Vector((-0.06, 0.1, -0.01)), Vector((-1.0, 0.2, 0.15)), 0.75),
)
# épaisseur des arêtes des vues filaires (stud)
WIRE = 0.0007


def pose_hand(h, name):
    """Cette méthode permet de poser la main pour une pose de POSES (poignet à l'origine, doigts vers +Y, dos vers +Z,
    paume tournée de ROLL autour de Y) ; renvoie les sommets posés."""
    rot = Matrix.Rotation(math.radians(ROLL[name]), 3, Vector((0, 1, 0)))
    fore = rot @ Vector((0, -1, 0))
    local = {}
    for d in handlib.DIGITS:
        for k in (1, 2, 3):
            bone = f"{d}{k}"
            h.fk(Vector(), rot, fore, local)
            local[bone] = handlib.rotation(handlib.flex_axis(h, bone), math.radians(POSES[name][d][k - 1]))
    h.fk(Vector(), rot, fore, local)
    return h.posed()


def grip_hand():
    """Cette méthode permet de poser la main droite comme dans le modèle, serrée sur le manche (solveur de la prise),
    puis de la ramener dans le repère de la main (poignet à l'origine) ; renvoie (main, sommets, axe du manche et point
    de l'axe dans ce repère, rayon du cuir)."""
    _sh, el, wr0 = posture.arm_chain(1)
    h, wr, rot, _local = anatomy.pose_hand(1, el, wr0)
    inv = rot.transposed()
    verts = [inv @ (p - wr) for p in h.posed()]
    g = anatomy.grip()
    return h, verts, inv @ g.ax, inv @ (g.c - wr), g.r


def rest_flexion(h):
    """Cette méthode permet de mesurer la flexion de repos de chaque articulation d'un doigt (degrés, positif : vers la
    paume, négatif : hyperextension vers le dos), entre les axes des os du scan, lorsqu'aucune pose n'est appliquée
    (« main ouverte » : la pose de repos du scan, #115, itération 6)."""
    arm = h.skeleton.arm
    dorsal = Vector((0, 0, 1))
    out = {}
    for d in handlib.FINGERS:
        axes = [arm.pieces[f"{d}0"].axis] + [arm.pieces[f"{d}{k}"].axis for k in (1, 2, 3)]
        row = []
        for a, b in zip(axes, axes[1:]):
            ang = math.degrees(a.angle(b))
            row.append(round(ang if (b - a).dot(dorsal) < 0 else -ang, 1))
        out[d] = row
    # pouce : autour de ses axes de flexion mesurés sur le scan (positif : vers l'auriculaire, comme hand.flex_axis)
    row = []
    for k in (2, 3):
        a, b = arm.pieces[f"Thumb{k - 1}"].axis, arm.pieces[f"Thumb{k}"].axis
        ax = arm.thumb_axes[f"Thumb{k}"]
        if (handlib.rotation(ax, 0.3) @ a).x < a.x:
            ax = -ax
        row.append(round(math.degrees(math.atan2(ax.dot(a.cross(b)), a.dot(b))), 1))
    out["Thumb"] = row
    return out


def add_mesh(name, verts, faces, rgb):
    """Cette méthode permet d'ajouter à la scène un maillage lissé d'une couleur unie."""
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    for p in me.polygons:
        p.use_smooth = True
    ob = mesh.link(bpy.data.objects.new(name, me))
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*rgb, 1)
    ob.data.materials.append(mat)
    return ob


def shaft_mesh(axis, point, radius, turn, off):
    """Cette méthode permet de construire le cuir de la poignée en cylindre (prise), tourné et décalé comme la main."""
    ref = Vector((1, 0, 0)) if abs(axis.x) < 0.9 else Vector((0, 1, 0))
    e1 = axis.cross(ref).normalized()
    e2 = axis.cross(e1)
    verts, faces, n = [], [], 24
    for s in (-0.35, 0.35):
        for k in range(n):
            a = 2 * math.pi * k / n
            verts.append(turn @ (point + axis * s + (e1 * math.cos(a) + e2 * math.sin(a)) * radius) + off)
    for k in range(n):
        faces.append([k, (k + 1) % n, n + (k + 1) % n, n + k])
    return verts, faces


def place_camera(cam, target, view, dist, up=Vector((0, 1, 0))):
    """Cette méthode permet de poser la caméra du côté `view` de `target`, `up` vers le haut de l'image."""
    cam.location = target + view.normalized() * dist
    fwd = (target - cam.location).normalized()
    up = (up - fwd * up.dot(fwd)).normalized()
    cam.rotation_euler = Matrix((fwd.cross(up), up, -fwd)).transposed().to_euler()


def main():
    """Cette méthode permet de poser la main, de mesurer ses articulations et de rendre chaque pose."""
    out = os.path.abspath(sys.argv[sys.argv.index("--") + 1])
    os.makedirs(out, exist_ok=True)
    mesh.clear_scene()
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"
    sc.display.shading.show_cavity = True
    sc.display.shading.show_shadows = True
    sc.render.resolution_x, sc.render.resolution_y = 1200, 700
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = 50
    h = handlib.Hand(1)
    h.reshape(posture.FOREARM)
    # repos du scan, flexion par articulation (doigts : MCP, IPP, IPD ; pouce : MCP, IP)
    print(f"REPOS flexion (degrés, + vers la paume) : {rest_flexion(h)}")
    for name in POSES:
        for o in [o for o in bpy.data.objects if o.type == "MESH"]:
            bpy.data.objects.remove(o, do_unlink=True)
        shaft = None
        if name == "prise":
            hp, verts, sax, spt, srad = grip_hand()
            shaft = (sax, spt, srad)
        else:
            hp = h
            verts = pose_hand(h, name)
        gaps = anatomy.joint_gaps(hp, hp.posed() if name == "prise" else verts)
        flipped = hp.flipped_faces(hp.posed() if name == "prise" else verts)
        worst = min(gaps.items(), key=lambda kv: kv[1])
        print(f"POSE {name}: interstice minimal {worst[1]} ({worst[0]}), faces retournées {flipped}")
        print(f"POSE {name} interstices: {gaps}")
        # deux exemplaires : profil côté pouce (à gauche de l'image) et dos (à droite)
        for k, turn in enumerate((Matrix.Rotation(math.radians(90), 3, "Y"), Matrix.Identity(3))):
            off = Vector((-0.45 + 0.9 * k, 0, 0))
            add_mesh(f"{name}{k}", [turn @ v + off for v in verts], hp.faces, (0.86, 0.82, 0.7))
            if shaft:
                sv, sf = shaft_mesh(*shaft, turn, off)
                add_mesh(f"{name}Shaft{k}", sv, sf, (0.12, 0.07, 0.05))
        cam.location = Vector((0, 0.35, 2.6))
        cam.rotation_euler = (0, 0, 0)
        cam.data.lens = 50
        sc.render.filepath = os.path.join(out, f"pose_{name}.png")
        bpy.ops.render.render(write_still=True)
        if name != "poing":
            continue
        # gros plans filaires du poing (#110) : poignet, jointures, base du pouce ; arêtes en fil sombre sur la forme
        for o in [o for o in bpy.data.objects if o.type == "MESH"]:
            bpy.data.objects.remove(o, do_unlink=True)
        add_mesh("poing", verts, h.faces, (0.86, 0.82, 0.7))
        wire = add_mesh("poingWire", verts, h.faces, (0.05, 0.05, 0.06))
        mod = wire.modifiers.new("Wire", "WIREFRAME")
        mod.thickness = WIRE
        mod.use_replace = True
        sc.render.resolution_x, sc.render.resolution_y = 900, 900
        for view, target, direction, dist in WIRE_VIEWS:
            place_camera(cam, target, direction, dist)
            sc.render.filepath = os.path.join(out, f"wire_{view}.png")
            bpy.ops.render.render(write_still=True)
        sc.render.resolution_x, sc.render.resolution_y = 1200, 700


if __name__ == "__main__":
    main()
