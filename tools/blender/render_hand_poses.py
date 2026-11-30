"""Poses de test articulées de la main de la Mort (#115, itération 5) : la main droite seule (os scannés allongés en
spectre, déformation rigide par os), posée en poing, main ouverte et paume vers le haut, pour vérifier que les os
tournent autour des vraies articulations sans entrer dans leur voisin. Sans interface, sans construire le modèle.

  blender -b --factory-startup --python tools/blender/render_hand_poses.py -- <dossier>

Écrit `<dossier>/pose_<nom>.png` (vue de profil côté pouce et vue du dos, côte à côte dans la scène) et affiche, par
pose, l'interstice minimal de chaque articulation (stud, négatif : os entré dans son voisin) et les faces retournées.
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from death import anatomy, posture  # noqa: E402
from death import hand as handlib  # noqa: E402
from lib import mesh  # noqa: E402

# flexion par phalange (degrés : base, milieu, bout) ; pouce : métacarpien, phalange proximale, distale
POSES = {
    "poing": {"Index": (85, 100, 65), "Middle": (88, 102, 70), "Ring": (90, 100, 70), "Pinky": (92, 95, 65),
              "Thumb": (20, 50, 60)},
    "ouverte": {d: (0, 0, 0) for d in handlib.DIGITS},
    "paume_haut": {"Index": (10, 15, 10), "Middle": (12, 18, 10), "Ring": (14, 20, 12), "Pinky": (16, 22, 14),
                   "Thumb": (0, 10, 10)},
}
# rotation de la main autour de son grand axe (degrés) : paume vers le haut pour la dernière pose
ROLL = {"poing": 0.0, "ouverte": 0.0, "paume_haut": 180.0}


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
    for name in POSES:
        for o in [o for o in bpy.data.objects if o.type == "MESH"]:
            bpy.data.objects.remove(o, do_unlink=True)
        verts = pose_hand(h, name)
        gaps = anatomy.joint_gaps(h, verts)
        flipped = h.flipped_faces(verts)
        worst = min(gaps.items(), key=lambda kv: kv[1])
        print(f"POSE {name}: interstice minimal {worst[1]} ({worst[0]}), faces retournées {flipped}")
        print(f"POSE {name} interstices: {gaps}")
        # deux exemplaires : profil côté pouce (à gauche de l'image) et dos (à droite)
        for k, turn in enumerate((Matrix.Rotation(math.radians(90), 3, "Y"), Matrix.Identity(3))):
            off = Vector((-0.45 + 0.9 * k, 0, 0))
            me = bpy.data.meshes.new(f"{name}{k}")
            me.from_pydata([turn @ v + off for v in verts], [], h.faces)
            me.update()
            for p in me.polygons:
                p.use_smooth = True
            ob = mesh.link(bpy.data.objects.new(f"{name}{k}", me))
            mat = bpy.data.materials.new("Bone")
            mat.diffuse_color = (0.86, 0.82, 0.7, 1)
            ob.data.materials.append(mat)
        cam.location = Vector((0, 0.35, 2.6))
        cam.rotation_euler = (0, 0, 0)
        sc.render.filepath = os.path.join(out, f"pose_{name}.png")
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
