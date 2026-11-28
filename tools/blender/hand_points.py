"""Points du maillage des mains de la Mort pour les tests de cadrage du viewmodel (#74). Sans interface.

  blender -b --factory-startup --python tools/blender/hand_points.py -- <DeathVeil.glb> [--voxel 0.05]

Lit la pièce `Hands` du GLB exporté par pipeline.py (--glb), passe ses sommets dans le repère de la racine du modèle
Roblox (x, z, -y de Blender, comme tools/models/death.measured.json), les sépare en main gauche (x < 0,3) et main
droite, garde un sommet par cube de `--voxel` stud et écrit tests/lib/DeathHandPoints.luau.
"""

import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, "tests", "lib", "DeathHandPoints.luau")


def voxel_points(points, size):
    """Cette méthode permet de garder un point par cube de `size` stud lorsque le nuage de sommets est réduit : le
    sommet le plus proche du centre de chaque cube occupé."""
    cells = {}
    for p in points:
        key = tuple(int((c // size)) for c in p)
        centre = Vector(tuple((k + 0.5) * size for k in key))
        d = (Vector(p) - centre).length
        if key not in cells or d < cells[key][0]:
            cells[key] = (d, p)
    return sorted(v[1] for v in cells.values())


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    path = args[0]
    voxel = float(args[args.index("--voxel") + 1]) if "--voxel" in args else 0.05
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    hands = next(ob for ob in bpy.context.scene.objects if ob.type == "MESH" and ob.name == "Hands")
    me = hands.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    pts = []
    for v in me.vertices:
        w = hands.matrix_world @ v.co
        pts.append((w.x, w.z, -w.y))
    left = voxel_points([p for p in pts if p[0] < 0.3], voxel)
    right = voxel_points([p for p in pts if p[0] >= 0.3], voxel)

    def block(name, ps):
        lines = [f"Points.{name} = {{"]
        lines += [f"\tVector3.new({p[0]:.3f}, {p[1]:.3f}, {p[2]:.3f})," for p in ps]
        lines.append("}")
        return "\n".join(lines)

    text = "\n".join(
        [
            "-- Généré par tools/blender/hand_points.py (ne pas modifier à la main) : sommets du maillage `Hands` de la",
            f"-- Mort (DeathVeil.glb), repère de la racine du modèle, un par cube de {voxel} stud ; main gauche, main droite.",
            "local Points = {}",
            "",
            block("left", left),
            "",
            block("right", right),
            "",
            "return Points",
            "",
        ]
    )
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print(f"OK {OUT} : {len(left)} points à gauche, {len(right)} à droite (sur {len(pts)} sommets)")


main()
