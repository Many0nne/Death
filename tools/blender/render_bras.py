"""Rendus, contacts et mesures du bras squelettique de référence (#119, os scannés BodyParts3D articulés).

  blender -b --factory-startup --python tools/blender/render_bras.py -- --poses <dossier glb> [--avant <glb procédural>]
          [--out docs/reference/bras/captures] [--sources docs/reference/bras/sources.md] [--no-render] [--only a,b]

- `--poses` : pose-<nom>.glb écrits par `node tools/bras-squelette/export-glb.mjs <dossier>` ;
- `--avant` : .glb de l'ancien modèle procédural (itération 2), pour les planches « avant | après » du coude et de la main.
Pour chaque pose : bras entier (vues antérieure et latérale), gros plan du coude (antérieur, postérieur), main (paume,
dos, côté radial) ; manche opaque dans la prise « manche ». Mesure, pour chaque paire d'os proches, la distance minimale
et la profondeur d'interpénétration (sommets d'un os à l'intérieur de l'autre), et les distances au manche. Le rapport
remplace le bloc « mesures » de sources.md (longueurs de l'individu à côté des moyennes publiées, préparation du scan).
"""

import json
import os
import re
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

LONG = ("humerus", "radius", "ulna")
CARPALS = ("scaphoid", "lunate", "triquetrum", "pisiform", "trapezium", "trapezoid", "capitate", "hamate")
NAMES = {
    "humerus": "Humérus", "radius": "Radius", "ulna": "Ulna", "scaphoid": "Scaphoïde", "lunate": "Lunatum",
    "triquetrum": "Triquétrum", "pisiform": "Pisiforme", "trapezium": "Trapèze", "trapezoid": "Trapézoïde",
    "capitate": "Capitatum", "hamate": "Hamatum", "manche": "Manche (Ø 35 mm)",
}
for n, f in ((1, "pouce"), (2, "index"), (3, "majeur"), (4, "annulaire"), (5, "auriculaire")):
    NAMES[f"mc{n}"] = f"Métacarpien {'I II III IV V'.split()[n - 1]}"
    NAMES[f"pp{n}"] = f"Phalange proximale ({f})"
    if n > 1:
        NAMES[f"mp{n}"] = f"Phalange moyenne ({f})"
    NAMES[f"dp{n}"] = f"Phalange distale ({f})"
HAND = [k for k in NAMES if k not in LONG and k != "manche"]
# Moyennes publiées (os longs : Mall et al. 2001, hommes ; main : Buryanov & Kotiuk 2010, sexes mêlés)
MEANS = {
    "humerus": 334, "ulna": 265, "radius": 246, "mc1": 46.22, "mc2": 68.12, "mc3": 64.6, "mc4": 58.0, "mc5": 53.69,
    "pp1": 31.57, "pp2": 39.78, "pp3": 44.63, "pp4": 41.37, "pp5": 32.74, "mp2": 22.38, "mp3": 26.33, "mp4": 25.65,
    "mp5": 18.11, "dp1": 21.67, "dp2": 15.82, "dp3": 17.4, "dp4": 17.3, "dp5": 15.96,
}
VIEWS = {  # direction de visée (caméra → os), haut de l'image ; Blender : Z haut, -Y avant, +X gauche du sujet
    "anterieure": (Vector((0, 1, 0)), Vector((0, 0, 1))),
    "laterale": (Vector((1, 0, 0)), Vector((0, 0, 1))),
    "posterieure": (Vector((0, -1, 0)), Vector((0, 0, 1))),
}


def args():
    """Cette méthode permet de lire les options passées après `--`."""
    argv = sys.argv[sys.argv.index("--") + 1 :]
    root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    o = {"out": os.path.join(root, "docs/reference/bras/captures"), "sources": os.path.join(root, "docs/reference/bras/sources.md"),
         "scan": os.path.join(root, "docs/reference/bras/scan"), "render": True, "poses": None, "avant": None, "only": None}
    k = 0
    while k < len(argv):
        a = argv[k]
        if a in ("--poses", "--out", "--sources", "--avant"):
            o[a[2:]] = os.path.abspath(argv[k + 1])
            k += 1
        elif a == "--only":
            o["only"] = argv[k + 1].split(",")
            k += 1
        elif a == "--no-render":
            o["render"] = False
        else:
            raise SystemExit(f"option inconnue : {a}")
        k += 1
    if not o["poses"]:
        raise SystemExit("--poses est obligatoire")
    return o


def reset():
    """Cette méthode permet de vider la scène avant un nouvel import."""
    bpy.ops.wm.read_factory_settings(use_empty=True)


def load_glb(path):
    """Cette méthode permet d'importer un .glb et de rendre ses objets maillés par nom."""
    bpy.ops.import_scene.gltf(filepath=path)
    return {ob.name.split(".")[0]: ob for ob in bpy.context.scene.objects if ob.type == "MESH"}


def verts(ob):
    """Cette méthode permet de lire les sommets d'un objet en coordonnées monde (mm)."""
    a = np.empty(len(ob.data.vertices) * 3)
    ob.data.vertices.foreach_get("co", a)
    m = ob.matrix_world
    return (a.reshape(-1, 3) @ np.array(m.to_3x3()).T + np.array(m.translation)) * 1000.0


def bvh_mm(ob):
    """Cette méthode permet de construire l'arbre de recherche des triangles d'un objet (mm)."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.transform(Matrix.Scale(1000.0, 4) @ ob.matrix_world)
    t = BVHTree.FromBMesh(bm)
    bm.free()
    return t


RAYS = tuple(Vector(v).normalized() for v in ((0.31, 0.77, 0.55), (-0.62, 0.25, 0.74), (0.45, -0.83, 0.33), (-0.2, -0.4, -0.89), (0.83, 0.1, -0.55)))


def inside(tree, q):
    """Cette méthode permet de dire si un point est dans un maillage fermé : au moins 4 rayons sur 5 de parité impaire
    (un rayon qui frôle une arête peut se tromper)."""
    votes = 0
    for d in RAYS:
        hits, o = 0, q.copy()
        for _ in range(64):
            h = tree.ray_cast(o, d)
            if h[0] is None:
                break
            hits += 1
            o = h[0] + d * 1e-4
        votes += hits % 2
    return votes >= 4


def contacts(bones):
    """Cette méthode permet de mesurer, pour chaque paire d'os proches, la distance minimale entre surfaces et la
    profondeur d'interpénétration (plus grande distance d'un sommet situé à l'intérieur de l'autre os, à moins de 4 mm de
    sa surface, l'intérieur étant décidé par la parité de cinq rayons)."""
    P = {k: verts(ob) for k, ob in bones.items()}
    T = {k: bvh_mm(ob) for k, ob in bones.items()}
    box = {k: (p.min(0), p.max(0)) for k, p in P.items()}
    keys = sorted(bones)
    res = []
    for i, a in enumerate(keys):
        for b in keys[i + 1 :]:
            (la, ha), (lb, hb) = box[a], box[b]
            if np.linalg.norm(np.maximum(0, np.maximum(la - hb, lb - ha))) > 8:
                continue
            dmin, depth = 1e9, 0.0
            for x, y in ((a, b), (b, a)):
                for q in P[x]:
                    loc, _nrm, _i, d = T[y].find_nearest(Vector(q), 10.0)
                    if loc is None:
                        continue
                    if d < 4.0 and inside(T[y], Vector(q)):
                        depth = max(depth, d)
                    elif d < dmin:
                        dmin = d
            inter = len(T[a].overlap(T[b]))
            res.append({"a": a, "b": b, "dmin": 0.0 if inter else dmin, "depth": depth, "inter": inter})
    return res


def material(name, rgb):
    """Cette méthode permet de créer une matière mate opaque."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Roughness"].default_value = 0.85
    return m


def paint(obs, mat):
    """Cette méthode permet de poser une matière sur des objets."""
    for ob in obs:
        ob.data.materials.clear()
        ob.data.materials.append(mat)


def setup_render():
    """Cette méthode permet de régler EEVEE, un fond gris neutre et une lumière rasante qui lit les reliefs."""
    sc = bpy.context.scene
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = engine
            break
        except TypeError:
            continue
    sc.render.resolution_x, sc.render.resolution_y = 1500, 1000
    if hasattr(sc, "eevee"):
        sc.eevee.taa_render_samples = 16
    sc.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("Fond")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.16, 0.16, 0.17, 1)
    bg.inputs["Strength"].default_value = 0.6
    sc.world = world
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.type = "ORTHO"
    sc.collection.objects.link(cam)
    sc.camera = cam
    sun = bpy.data.objects.new("Rasante", bpy.data.lights.new("Rasante", "SUN"))
    sun.data.energy = 3.2
    sc.collection.objects.link(sun)
    fill = bpy.data.objects.new("Appoint", bpy.data.lights.new("Appoint", "SUN"))
    fill.data.energy = 0.5
    sc.collection.objects.link(fill)
    return cam, sun, fill


def shot(path, obs, view, rig, margin=1.1, frame_pts=None):
    """Cette méthode permet de cadrer des objets (ou des points) dans une vue orthographique, lumière rasante venant du
    haut et d'un côté de l'image, puis d'écrire le rendu."""
    cam, sun, fill = rig
    d, up = VIEWS[view] if isinstance(view, str) else view
    d = d.normalized()
    right = d.cross(up).normalized()
    up = right.cross(d).normalized()
    pts = frame_pts or [ob.matrix_world @ Vector(c) for ob in obs for c in ob.bound_box]
    rs, us, ds = [p.dot(right) for p in pts], [p.dot(up) for p in pts], [p.dot(d) for p in pts]
    c = right * (min(rs) + max(rs)) / 2 + up * (min(us) + max(us)) / 2 + d * (min(ds) + max(ds)) / 2
    sc = bpy.context.scene
    aspect = sc.render.resolution_x / sc.render.resolution_y
    cam.data.ortho_scale = max(max(rs) - min(rs), (max(us) - min(us)) * aspect) * margin
    cam.location = c - d * 2.0
    cam.rotation_euler = Matrix((right, up, -d)).transposed().to_4x4().to_euler()
    cam.data.clip_end = 10
    key = (-d * 0.35 + right * -0.9 + up * 0.45).normalized()
    sun.rotation_euler = (-key).to_track_quat("-Z", "Y").to_euler()
    fill.rotation_euler = (-(-d + right * 0.6 - up * 0.3).normalized()).to_track_quat("-Z", "Y").to_euler()
    for ob in bpy.context.scene.objects:
        if ob.type == "MESH":
            ob.hide_render = ob not in obs
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def elbow_box(bones, half=0.05):
    """Cette méthode permet de donner le cadre d'un gros plan du coude : cube centré sous le bas de l'humérus."""
    v = verts(bones["humerus"]) / 1000.0
    low = v[np.argmin(v[:, 2])]
    c = Vector((v[v[:, 2] < low[2] + 0.03].mean(0)))
    return [c + Vector((x, y, z)) * half for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]


def poses(o, report):
    """Cette méthode permet, pour chaque pose exportée, de mesurer les contacts et de rendre les vues demandées."""
    out = {}
    for f in sorted(os.listdir(o["poses"])):
        if not (f.startswith("pose-") and f.endswith(".glb")):
            continue
        pose = f[5:-4]
        if o["only"] and pose not in o["only"]:
            continue
        reset()
        bones = load_glb(os.path.join(o["poses"], f))
        sc = bpy.context.scene
        hx, hy, hz = (Vector(sc.get("hand_" + k, (0, 0, 0))) for k in "xyz")
        res = contacts(bones)
        out[pose] = res
        worst = max(res, key=lambda r: r["depth"])
        print(f"pose {pose}: interpénétration max {worst['depth']:.2f} mm ({worst['a']}-{worst['b']}), "
              f"paires > 0,5 mm : {sum(1 for r in res if r['depth'] > 0.5)}", flush=True)
        if not o["render"]:
            continue
        rig = setup_render()
        bone_obs = [ob for k, ob in bones.items() if k != "manche"]
        paint(bone_obs, material("Os", (0.86, 0.8, 0.68)))
        if "manche" in bones:
            paint([bones["manche"]], material("Manche", (0.72, 0.36, 0.12)))
        everything = list(bones.values())
        hand = [bones[k] for k in HAND] + ([bones["manche"]] if "manche" in bones else [])
        arm = [bones[k] for k in LONG]
        shot(os.path.join(o["out"], f"pose-{pose}-anterieure.png"), everything, "anterieure", rig, 1.05)
        shot(os.path.join(o["out"], f"pose-{pose}-laterale.png"), everything, "laterale", rig, 1.05)
        box = elbow_box(bones)
        shot(os.path.join(o["out"], f"pose-{pose}-coude-anterieure.png"), arm, "anterieure", rig, 1.0, box)
        shot(os.path.join(o["out"], f"pose-{pose}-coude-posterieure.png"), arm, "posterieure", rig, 1.0, box)
        if hz.length > 0.5:
            shot(os.path.join(o["out"], f"pose-{pose}-main-paume.png"), hand, (-hz, hy), rig)
            shot(os.path.join(o["out"], f"pose-{pose}-main-dos.png"), hand, (hz, hy), rig)
            shot(os.path.join(o["out"], f"pose-{pose}-main-radiale.png"), hand, (hx, hy), rig)
    report["poses"] = out


def before_after(o):
    """Cette méthode permet de rendre les planches « avant (procédural, itération 2) | après (scan) » du coude et de la
    main en position de repos, mêmes vues, les deux modèles recalés sur la même région."""
    reset()
    new = load_glb(os.path.join(o["poses"], "pose-repos.glb"))
    for k, ob in new.items():
        ob.name = "new_" + k
    bpy.ops.import_scene.gltf(filepath=o["avant"])
    old = {ob.name.split(".")[0]: ob for ob in bpy.context.scene.objects if ob.type == "MESH" and not ob.name.startswith("new_")}
    rig = setup_render()
    paint(list(new.values()) + list(old.values()), material("Os", (0.86, 0.8, 0.68)))

    def region(bs, keys, low_of=None):
        p = np.concatenate([verts(bs[k]) for k in keys]) / 1000.0
        if low_of:
            v = verts(bs[low_of]) / 1000.0
            return Vector(v[v[:, 2] < v[:, 2].min() + 0.03].mean(0))
        return Vector(p.mean(0))

    for name, keys, low, half in (("coude", list(LONG), "humerus", 0.06), ("main", HAND, None, 0.11)):
        for ob in old.values():
            ob.matrix_world = Matrix.Identity(4)  # l'ancien modèle est recalé depuis sa place d'origine
        bpy.context.view_layer.update()
        cn, co = region(new, keys, low), region(old, keys, low)
        for view in ("anterieure", "posterieure") if name == "coude" else ("anterieure", "laterale"):
            d, up = VIEWS[view]
            right = d.cross(up).normalized()
            shift = right * half * 2.3
            for ob in old.values():
                ob.matrix_world = Matrix.Translation(cn - co - shift) @ Matrix.Identity(4)
            bpy.context.view_layer.update()
            box = [cn + Vector((x, y, z)) * half + s for x in (-1, 1) for y in (-1, 1) for z in (-1, 1) for s in (Vector(), -shift)]
            obs = [old[k] for k in keys if k in old] + [new[k] for k in keys]
            shot(os.path.join(o["out"], f"avant-apres-{name}-{view}.png"), obs, view, rig, 1.05, box)


def write_report(o, report):
    """Cette méthode permet d'écrire dans le bloc « mesures » de sources.md : longueurs de l'individu et moyennes,
    préparation du scan, contacts par pose et distances au manche."""
    prep = json.load(open(os.path.join(o["scan"], "preparation.json"), encoding="utf-8"))
    html = open(os.path.join(os.path.dirname(o["scan"]), "..", "bras-squelette.html"), encoding="utf-8").read()
    i = html.index("const OFFSETS = ")
    offs = json.loads(re.sub(r",\s*}", "}", html[i + len("const OFFSETS = ") : html.index(";", i)]))
    lengths = prep["reperes"]["lengths"]
    L = ["<!-- mesures:debut (écrit par tools/blender/render_bras.py, ne pas modifier à la main) -->", ""]
    L.append("| Os | Longueur de l'individu scanné (mm) | Moyenne publiée (mm) | Écart | Triangles bruts → page | Écart moyen / max au brut (mm) | Écartement articulaire (mm) |")
    L.append("|---|---:|---:|---:|---:|---:|---:|")
    for k in NAMES:
        if k == "manche":
            continue
        s = prep["os"][k]
        off = float(np.linalg.norm(offs[k])) if k in offs else 0.0
        mean = MEANS.get(k)
        ec = f"{(lengths[k] - mean) / mean * 100:+.1f} %" if mean else "—"
        L.append(f"| {NAMES[k]} | {lengths[k]:.1f} | {mean if mean else '—'} | {ec} | {s['triangles_bruts']} → {s['triangles']} | "
                 f"{s['ecart_moyen_mm']:.2f} / {s['ecart_max_mm']:.2f} | {off:.1f} |")
    L.append("")
    L.append("Longueur : étendue maximale le long de l'axe principal (ACP). Écart au brut : distance moyenne entre le "
             "maillage densifié et le maillage BodyParts3D d'origine, dans les deux sens. Écartement : déplacement de l'os "
             "par rapport à son parent le long de l'articulation (bloc reglages de la page), le carpe et les métacarpiens "
             f"suivent en plus le carpe ({float(np.linalg.norm(offs.get('hand', [0, 0, 0]))):.1f} mm).")
    L.append("")
    if report.get("poses"):
        L.append("| Pose | Interpénétration max | Paire | Paires > 0,5 mm | Distance min. hors contact |")
        L.append("|---|---:|---|---:|---:|")
        for pose, res in report["poses"].items():
            w = max(res, key=lambda r: r["depth"])
            dm = min((r["dmin"] for r in res if r["depth"] == 0 and r["dmin"] < 1e8), default=float("nan"))
            L.append(f"| {pose} | {w['depth']:.2f} mm | {NAMES[w['a']]} – {NAMES[w['b']]} | {sum(1 for r in res if r['depth'] > 0.5)} | {dm:.2f} mm |")
        L.append("")
        grip = report["poses"].get("manche", [])
        rows = sorted((r for r in grip if "manche" in (r["a"], r["b"])), key=lambda r: NAMES[r["b"] if r["a"] == "manche" else r["a"]])
        if rows:
            L.append("Prise « manche » : distance de chaque os au manche (Ø 35 mm) ; interpénétration si la profondeur est > 0.")
            L.append("")
            L.append("| Os | Distance au manche | Interpénétration |")
            L.append("|---|---:|---:|")
            for r in rows:
                k = r["b"] if r["a"] == "manche" else r["a"]
                d = f"{r['dmin']:.2f} mm" if r["dmin"] < 1e8 else "> 10 mm"
                L.append(f"| {NAMES[k]} | {d} | {r['depth']:.2f} mm |")
            L.append("")
    L.append("<!-- mesures:fin -->")
    block = "\n".join(L)
    text = open(o["sources"], encoding="utf-8").read() if os.path.exists(o["sources"]) else ""
    a, b = text.find("<!-- mesures:debut"), text.find("<!-- mesures:fin -->")
    text = text[:a] + block + text[b + len("<!-- mesures:fin -->") :] if a >= 0 and b >= 0 else text + "\n" + block + "\n"
    with open(o["sources"], "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    print("rapport écrit dans " + o["sources"])


def main():
    """Cette méthode permet d'enchaîner poses (contacts et rendus), planches avant / après et rapport."""
    o = args()
    os.makedirs(o["out"], exist_ok=True)
    report = {}
    poses(o, report)
    if o["avant"] and o["render"]:
        before_after(o)
    if not o["only"]:
        write_report(o, report)


main()
