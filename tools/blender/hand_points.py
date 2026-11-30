"""Points du modèle de la Mort pour les tests de cadrage du viewmodel (#74, refait en #111). Sans interface.

  blender -b --factory-startup --python tools/blender/hand_points.py -- <DeathVeil.glb> [--voxel 0.04]

Lit les pièces `Hands`, `Sleeves`, `Shaft` et `Blade` du GLB exporté par pipeline.py (--glb), passe leurs sommets dans
le repère de la racine du modèle Roblox (x, z, -y de Blender, comme tools/models/death.measured.json), garde un sommet
par cube (`--voxel` stud pour les mains, deux fois plus pour les manches, quatre pour la faux) et écrit
tests/lib/DeathHandPoints.luau : chaque point des mains et des manches avec ses os et leurs poids (skinning
linéaire : les tests posent les points comme le jeu pose le maillage), les points de la faux et ses repères (prise,
pommeau, douille, pointe et plan de la lame). tools/blender/viewmodel_keys.py appelle `write` sur la scène construite.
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
    sommet le plus proche du centre de chaque cube occupé (points (position, données))."""
    cells = {}
    for p, data in points:
        key = tuple(int(c // size) for c in p)
        centre = Vector(tuple((k + 0.5) * size for k in key))
        d = (Vector(p) - centre).length
        if key not in cells or d < cells[key][0]:
            cells[key] = (d, p, data)
    return sorted(((v[1], v[2]) for v in cells.values()), key=lambda x: x[0])


def roblox(w):
    """Cette méthode permet de passer un point Blender au repère Roblox de la racine."""
    return (w.x, w.z, -w.y)


def skinned(ob, bones):
    """Cette méthode permet de relever les sommets d'une pièce (repère Roblox) et leurs poids d'os (indices dans
    `bones`, complété au fil de l'eau) ; maillage de repos (sans modificateur d'os)."""
    names = {g.index: g.name for g in ob.vertex_groups}
    out = []
    for v in ob.data.vertices:
        ws = []
        for ge in v.groups:
            if ge.weight > 1e-3 and names[ge.group] in bones["index"]:
                ws.append((bones["index"][names[ge.group]], ge.weight))
        total = sum(w for _i, w in ws) or 1.0
        ws = sorted(((i, w / total) for i, w in ws), key=lambda x: -x[1])
        out.append((roblox(ob.matrix_world @ v.co), tuple(ws)))
    return out


def plain(ob):
    """Cette méthode permet de relever les sommets d'une pièce rigide (repère Roblox)."""
    return [(roblox(ob.matrix_world @ v.co), ()) for v in ob.data.vertices]


def find(name):
    """Cette méthode permet de trouver l'objet maillage d'une pièce (nom de l'objet ou de son maillage)."""
    for ob in bpy.data.objects:
        if ob.type == "MESH" and (ob.name == name or ob.data.name == name) and not ob.name.endswith("_hi"):
            return ob
    raise SystemExit(f"pièce {name} introuvable")


def stylua(path):
    """Cette méthode permet de formater un module Luau généré avec StyLua (outil Rokit, tools/check.sh le contrôle)
    lorsqu'il vient d'être écrit ; prévient s'il manque."""
    import shutil
    import subprocess

    exe = shutil.which("stylua") or os.path.expanduser("~/.rokit/bin/stylua.exe")
    if not os.path.isfile(exe) and not shutil.which("stylua"):
        print(f"stylua introuvable : lancer bash tools/check.sh --fix ({path})")
        return
    subprocess.run([exe, path], cwd=ROOT, check=False)


def vec(p):
    """Cette méthode permet d'écrire un Vector3 Luau."""
    return f"Vector3.new({p[0]:.3f}, {p[1]:.3f}, {p[2]:.3f})"


def write(bone_names, scythe_marks, voxel=0.04, out=OUT):
    """Cette méthode permet d'écrire tests/lib/DeathHandPoints.luau depuis la scène (pièces de repos) : `bone_names`
    os du corps dans l'ordre, `scythe_marks` repères de la faux (repère Roblox) {nom: (x, y, z)}."""
    bones = {"names": list(bone_names), "index": {n: k + 1 for k, n in enumerate(bone_names)}}
    hands = voxel_points(skinned(find("Hands"), bones), voxel)
    sleeves = voxel_points(skinned(find("Sleeves"), bones), voxel * 2)
    shaft = voxel_points(plain(find("Shaft")), voxel * 4)
    blade = voxel_points(plain(find("Blade")), voxel * 4)

    def block(name, ps):
        lines = [f"Points.{name} = {{"]
        for p, ws in ps:
            extra = "".join(f", {i}, {w:.3f}" for i, w in ws)
            lines.append(f"\t{{ {p[0]:.3f}, {p[1]:.3f}, {p[2]:.3f}{extra} }},")
        lines.append("}")
        return "\n".join(lines)

    text = "\n".join(
        [
            "-- Généré par tools/blender/hand_points.py (ne pas modifier à la main) : sommets du modèle de la Mort,",
            "-- repère de la racine du modèle, un par cube (mains : " + f"{voxel} stud, manches : {voxel * 2}, faux : "
            + f"{voxel * 4}" + ").",
            "-- Mains et manches : { x, y, z, os, poids, os, poids... } (os : indice dans Points.bones) ; faux : { x, y, z }.",
            "local Points = {}",
            "",
            "Points.bones = { " + ", ".join(f'"{n}"' for n in bones["names"]) + " }",
            "",
            "Points.scythe = {",
            *[f"\t{k} = {vec(v)}," for k, v in sorted(scythe_marks.items())],
            "}",
            "",
            block("hands", hands),
            "",
            block("sleeves", sleeves),
            "",
            block("shaft", shaft),
            "",
            block("blade", blade),
            "",
            "return Points",
            "",
        ]
    )
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    stylua(out)
    print(f"OK {out} : {len(hands)} points des mains, {len(sleeves)} des manches, {len(shaft) + len(blade)} de la faux")


def main():
    """Cette méthode permet de lire un GLB exporté et d'en écrire les points (repères de la faux relus du rapport des
    poses, tools/models/death.viewmodel.json)."""
    import json

    args = sys.argv[sys.argv.index("--") + 1:]
    voxel = float(args[args.index("--voxel") + 1]) if "--voxel" in args else 0.04
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=args[0])
    with open(os.path.join(ROOT, "tools", "models", "death.viewmodel.json"), encoding="utf-8") as f:
        report = json.load(f)
    write(report["_bones"], report["_scythe"], voxel)


if __name__ == "__main__":
    main()
