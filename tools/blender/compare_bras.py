"""Comparaison du bras squelettique de référence (#119) aux maillages BodyParts3D, mesures et test d'interpénétration.

  blender -b --factory-startup --python tools/blender/compare_bras.py -- --bp3d <dossier stl> --poses <dossier glb>
          [--out docs/reference/bras/captures] [--sources docs/reference/bras/sources.md] [--no-render]

- `--bp3d` : STL de BodyParts3D (FMA<id>.stl, en mm, données non fiables : seulement lues) ;
- `--poses` : pose-<nom>.glb écrits par `node tools/bras-squelette/export-glb.mjs --poses <dossier>`.
Rend humérus, radius, ulna et main entière en vues antérieure, latérale et postérieure (modèle | scan | superposition,
scan en transparence), mêmes caméras ; mesure chaque os (longueur maximale le long de l'axe principal), aligne chaque
scan sur l'os du modèle (ICP rigide à l'échelle du modèle) et donne l'écart de surface ; pour chaque pose, distance
minimale entre os et paires qui s'interpénètrent. Le rapport remplace le bloc « mesures » de sources.md.
"""

import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

FMA = {
    "humerus": 23130, "radius": 23464, "ulna": 23467,
    "scaphoid": 24435, "lunate": 24437, "triquetrum": 24439, "pisiform": 24441,
    "trapezium": 24443, "trapezoid": 23725, "capitate": 24446, "hamate": 24448,
    "mc1": 24464, "mc2": 24466, "mc3": 24468, "mc4": 24470, "mc5": 24472,
    "pp1": 24450, "pp2": 24451, "pp3": 24452, "pp4": 24453, "pp5": 24454,
    "mp2": 24455, "mp3": 24456, "mp4": 24457, "mp5": 24458,
    "dp1": 24459, "dp2": 24460, "dp3": 24461, "dp4": 24462, "dp5": 24463,
}
LONG = ("humerus", "radius", "ulna")
HAND = [k for k in FMA if k not in LONG]
NAMES = {
    "humerus": "Humérus", "radius": "Radius", "ulna": "Ulna", "scaphoid": "Scaphoïde", "lunate": "Lunatum",
    "triquetrum": "Triquétrum", "pisiform": "Pisiforme", "trapezium": "Trapèze", "trapezoid": "Trapézoïde",
    "capitate": "Capitatum", "hamate": "Hamatum",
}
for n, f in ((1, "pouce"), (2, "index"), (3, "majeur"), (4, "annulaire"), (5, "auriculaire")):
    NAMES[f"mc{n}"] = f"Métacarpien {'I II III IV V'.split()[n - 1]}"
    NAMES[f"pp{n}"] = f"Phalange proximale ({f})"
    NAMES[f"mp{n}"] = f"Phalange moyenne ({f})"
    NAMES[f"dp{n}"] = f"Phalange distale ({f})"
NAMES["manche"] = "Manche (Ø 35 mm)"
ELBOW = Vector((0.0, -0.010, -0.318))  # centre du coude (axe de la trochlée), repère Blender, m
VIEWS = {  # direction de visée (caméra → os), axe vertical de l'image ; repère Blender : Z haut, -Y avant, +X gauche
    "anterieure": (Vector((0, 1, 0)), Vector((0, 0, 1))),
    "laterale": (Vector((1, 0, 0)), Vector((0, 0, 1))),
    "posterieure": (Vector((0, -1, 0)), Vector((0, 0, 1))),
}


def args():
    """Cette méthode permet de lire les options passées après `--`."""
    argv = sys.argv[sys.argv.index("--") + 1 :]
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    o = {"out": os.path.join(root, "docs/reference/bras/captures"), "sources": os.path.join(root, "docs/reference/bras/sources.md"),
         "render": True, "bp3d": None, "poses": None, "skip_poses": False, "skip_scan": False, "only": None}
    k = 0
    while k < len(argv):
        a = argv[k]
        if a in ("--bp3d", "--poses", "--out", "--sources", "--json", "--dump", "--before"):
            o[a[2:]] = os.path.abspath(argv[k + 1])
            k += 1
        elif a == "--no-render":
            o["render"] = False
        elif a == "--skip-poses":
            o["skip_poses"] = True
        elif a == "--skip-scan":
            o["skip_scan"] = True
        elif a == "--only":
            o["only"] = argv[k + 1].split(",")
            k += 1
        else:
            raise SystemExit(f"option inconnue : {a}")
        k += 1
    if not o["bp3d"] or not o["poses"]:
        raise SystemExit("--bp3d et --poses sont obligatoires")
    return o


def reset():
    """Cette méthode permet de vider la scène (objets, maillages, matériaux) avant un nouvel import."""
    bpy.ops.wm.read_factory_settings(use_empty=True)


def verts(ob):
    """Cette méthode permet de lire les sommets d'un objet en coordonnées monde (mm) dans un tableau numpy."""
    m = ob.matrix_world
    a = np.empty(len(ob.data.vertices) * 3)
    ob.data.vertices.foreach_get("co", a)
    a = a.reshape(-1, 3)
    R = np.array(m.to_3x3())
    return (a @ R.T + np.array(m.translation)) * 1000.0


def load_glb(path):
    """Cette méthode permet d'importer un .glb du modèle et de rendre ses os par identifiant (objets maillages)."""
    bpy.ops.import_scene.gltf(filepath=path)
    out = {}
    for ob in bpy.context.scene.objects:
        if ob.type == "MESH":
            out[ob.name.split(".")[0]] = ob
    return out


def load_scan(folder, key):
    """Cette méthode permet d'importer le STL BodyParts3D d'un os (mm → m) lorsqu'on le compare au modèle."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.wm.stl_import(filepath=os.path.join(folder, f"FMA{FMA[key]}.stl"))
    ob = bpy.context.selected_objects[0]
    ob.name = "scan_" + key
    ob.scale = (0.001, 0.001, 0.001)
    bpy.context.view_layer.update()
    return ob


def pca(p):
    """Cette méthode permet de donner le centre, les axes principaux (colonnes, le premier le plus long) et la longueur
    maximale le long de l'axe principal d'un nuage de points."""
    c = p.mean(0)
    w, v = np.linalg.eigh(np.cov((p - c).T))
    v = v[:, ::-1]
    if np.linalg.det(v) < 0:
        v[:, 2] *= -1
    s = (p - c) @ v[:, 0]
    return c, v, float(s.max() - s.min())


def umeyama(a, b, scale=None):
    """Cette méthode permet de trouver la rotation, la translation (et l'échelle si scale est None) qui amènent les
    points a sur les points b au sens des moindres carrés."""
    ca, cb = a.mean(0), b.mean(0)
    A, B = a - ca, b - cb
    U, S, Vt = np.linalg.svd(B.T @ A / len(a))
    D = np.eye(3)
    if np.linalg.det(U @ Vt) < 0:
        D[2, 2] = -1
    R = U @ D @ Vt
    s = scale if scale is not None else float(np.trace(np.diag(S) @ D) / (A ** 2).sum() * len(a))
    return s, R, cb - s * R @ ca


def tree(p):
    """Cette méthode permet de construire un arbre de recherche des plus proches voisins sur des points (mm)."""
    t = KDTree(len(p))
    for i, q in enumerate(p):
        t.insert(q, i)
    t.balance()
    return t


def nearest(t, pts):
    """Cette méthode permet de donner, pour chaque point, son plus proche voisin dans l'arbre et la distance."""
    near = np.empty_like(pts)
    dist = np.empty(len(pts))
    for i, q in enumerate(pts):
        co, _i, d = t.find(q)
        near[i] = co
        dist[i] = d
    return near, dist


def align(scan, model, it=40):
    """Cette méthode permet d'aligner un scan sur l'os du modèle : mise à l'échelle par la longueur, axes principaux
    (quatre orientations essayées), puis ICP rigide ; rend (s, R, t, écart moyen scan→modèle, modèle→scan) en mm."""
    cs, vs, ls = pca(scan)
    cm, vm, lm = pca(model)
    s = lm / ls
    tm = tree(model)
    rng = np.random.default_rng(0)
    sub = scan[rng.choice(len(scan), min(len(scan), 2500), replace=False)]
    best = None
    for f in ((1, 1, 1), (1, -1, -1), (-1, 1, -1), (-1, -1, 1)):
        R = vm @ np.diag(f) @ vs.T
        t = cm - s * R @ cs
        for _ in range(it):
            x = (s * (R @ sub.T)).T + t
            near, d = nearest(tm, x)
            keep = d <= np.quantile(d, 0.9)
            _s, R, t = umeyama(sub[keep], near[keep], scale=s)
        x = (s * (R @ sub.T)).T + t
        e = float(nearest(tm, x)[1].mean())
        if best is None or e < best[3]:
            best = (s, R, t, e)
    s, R, t, e = best
    x = (s * (R @ scan.T)).T + t
    back = float(nearest(tree(x), model[rng.choice(len(model), min(len(model), 2500), replace=False)])[1].mean())
    return s, R, t, e, back


def bvh_mm(ob):
    """Cette méthode permet de construire l'arbre de recherche des triangles d'un objet en coordonnées monde (mm)."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.transform(Matrix.Scale(1000.0, 4) @ ob.matrix_world)
    t = BVHTree.FromBMesh(bm)
    bm.free()
    return t


def surface_stats(pts, bvh):
    """Cette méthode permet de donner la moyenne, le 95e centile et le maximum des distances de points (mm) à une
    surface lorsqu'on chiffre l'écart entre le modèle et le scan aligné."""
    d = np.array([bvh.find_nearest(Vector(q))[3] for q in pts])
    return float(d.mean()), float(np.percentile(d, 95)), float(d.max())


def set_matrix(ob, s, R, t):
    """Cette méthode permet de poser sur un objet scan (sommets en mm × 0,001) la transformation trouvée en mm."""
    M = Matrix(((R[0][0], R[0][1], R[0][2], 0), (R[1][0], R[1][1], R[1][2], 0), (R[2][0], R[2][1], R[2][2], 0), (0, 0, 0, 1)))
    ob.matrix_world = Matrix.Translation(Vector(t) / 1000.0) @ M @ Matrix.Scale(s / 1000.0, 4)


def material(name, rgb, alpha=1.0):
    """Cette méthode permet de créer une matière mate (os ou scan), transparente si alpha < 1."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Roughness"].default_value = 0.9
    if alpha < 1:
        bsdf.inputs["Alpha"].default_value = alpha
        if hasattr(m, "surface_render_method"):
            m.surface_render_method = "BLENDED"
        else:
            m.blend_method = "BLEND"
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
    sc.render.film_transparent = False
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


def shot(path, obs, view, cam, sun, fill, margin=1.12, frame_pts=None):
    """Cette méthode permet de cadrer des objets dans une vue (caméra orthographique) avec la lumière rasante venant du
    haut et d'un côté de l'image, puis d'écrire le rendu."""
    d, up = VIEWS[view] if isinstance(view, str) else view
    right = d.cross(up).normalized()
    up = right.cross(d).normalized()
    pts = frame_pts or [ob.matrix_world @ Vector(c) for ob in obs for c in ob.bound_box]
    rs, us, ds = [p.dot(right) for p in pts], [p.dot(up) for p in pts], [p.dot(d) for p in pts]
    c = right * (min(rs) + max(rs)) / 2 + up * (min(us) + max(us)) / 2 + d * (min(ds) + max(ds)) / 2
    w, h = max(rs) - min(rs), max(us) - min(us)
    sc = bpy.context.scene
    aspect = sc.render.resolution_x / sc.render.resolution_y
    cam.data.ortho_scale = max(w, h * aspect) * margin
    cam.location = c - d * 2.0
    cam.rotation_euler = (Matrix((right, up, -d)).transposed().to_4x4()).to_euler()
    cam.data.clip_end = 10
    key = (-d * 0.35 + right * -0.9 + up * 0.45).normalized()
    sun.rotation_euler = (-key).to_track_quat("-Z", "Y").to_euler()
    fill.rotation_euler = (-(-d + right * 0.6 - up * 0.3).normalized()).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def compare(o, report):
    """Cette méthode permet d'aligner chaque scan sur son os, de mesurer les écarts et de rendre les planches de
    comparaison (modèle | scan | superposition) des os longs et de la main."""
    reset()
    model = load_glb(os.path.join(o["poses"], "pose-repos.glb"))
    rows = []
    scans = {}
    for k in FMA:
        sc_ob = load_scan(o["bp3d"], k)
        mv, sv = verts(model[k]), verts(sc_ob)
        lm, ls = pca(mv)[2], pca(sv)[2]
        s, R, t, _e, _back = align(sv, mv)
        set_matrix(sc_ob, s, R, t)
        bpy.context.view_layer.update()
        scans[k] = sc_ob
        src = model[k].get("source_mm")
        a = surface_stats(verts(sc_ob), bvh_mm(model[k]))
        b = surface_stats(mv, bvh_mm(sc_ob))
        rows.append((k, lm, src, ls, a, b))
        print(f"{k:10s} modèle {lm:6.1f}  source {src}  scan {ls:6.1f}  scan→modèle moy {a[0]:.2f} p95 {a[1]:.2f} max {a[2]:.2f}"
              f"  modèle→scan moy {b[0]:.2f} p95 {b[1]:.2f} max {b[2]:.2f} mm", flush=True)
    report["rows"] = rows
    if o.get("dump"):
        import json

        os.makedirs(o["dump"], exist_ok=True)
        for k, ob in scans.items():
            v = verts(ob)
            with open(os.path.join(o["dump"], f"scan-{k}.json"), "w", encoding="utf-8") as fh:
                json.dump(np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1).round(2).tolist(), fh)
    if o.get("json"):
        import json

        with open(o["json"], "w", encoding="utf-8") as fh:
            json.dump(rows, fh)
    if not o["render"]:
        return
    os.makedirs(o["out"], exist_ok=True)
    cam, sun, fill = setup_render()
    bone_m = material("Os", (0.86, 0.8, 0.68))
    scan_m = material("Scan", (0.45, 0.62, 0.86))
    ghost_m = material("ScanTransparent", (0.25, 0.55, 1.0), 0.38)
    for ob in scans.values():
        ob.data.materials.append(scan_m)
    # Main entière : scans replacés ensemble (similitude sur les centres des 27 os) plutôt qu'os par os
    hand_scan = {}
    for k in HAND:
        ob = bpy.data.objects.new("handscan_" + k, scans[k].data)
        bpy.context.scene.collection.objects.link(ob)
        ob.scale = (0.001, 0.001, 0.001)
        hand_scan[k] = ob
    bpy.context.view_layer.update()
    A = np.array([verts(hand_scan[k]).mean(0) for k in HAND])
    B = np.array([verts(model[k]).mean(0) for k in HAND])
    s, R, t = umeyama(A, B)
    for k in HAND:
        set_matrix(hand_scan[k], s, R, t)
    report["hand_scale"] = s
    groups = {"humerus": (["humerus"], {"humerus": scans["humerus"]}), "radius": (["radius"], {"radius": scans["radius"]}),
              "ulna": (["ulna"], {"ulna": scans["ulna"]}), "main": (HAND, hand_scan),
              "coude": (list(LONG), {k: scans[k] for k in LONG})}
    every = list(model.values()) + list(scans.values()) + list(hand_scan.values())
    for g, (keys, scan_set) in groups.items():
        if o["only"] and g not in o["only"]:
            continue
        for view in VIEWS:
            if g == "coude" and view == "laterale":
                continue
            d, up = VIEWS[view]
            right = d.cross(up).normalized()
            mods = [model[k] for k in keys]
            scs = [scan_set[k] for k in keys]
            # Gros plan du coude : humérus, ulna et radius assemblés (scans alignés os par os), cadre de 11 cm
            box = [ELBOW + Vector((x, y, z)) * 0.055 for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)] if g == "coude" else None
            pts = box or [ob.matrix_world @ Vector(c) for ob in mods for c in ob.bound_box]
            width = max(p.dot(right) for p in pts) - min(p.dot(right) for p in pts)
            step = right * width * 1.25
            dups = []
            # trois exemplaires : modèle (gauche), scan (centre), superposition (droite)
            for ob in every:
                ob.hide_render = True
            for ob in mods:
                ob.hide_render = False
                paint([ob], bone_m)
            for i, (ob, k) in enumerate(zip(scs, keys)):
                c1 = ob.copy()
                c1.matrix_world = Matrix.Translation(step) @ ob.matrix_world
                c1.data = ob.data
                c2 = ob.copy()
                c2.matrix_world = Matrix.Translation(step * 2) @ ob.matrix_world
                m2 = model[k].copy()
                m2.matrix_world = Matrix.Translation(step * 2) @ model[k].matrix_world
                for c in (c1, c2, m2):
                    bpy.context.scene.collection.objects.link(c)
                    c.hide_render = False
                    dups.append(c)
                c2.material_slots[0].link = "OBJECT"
                c2.material_slots[0].material = ghost_m
            bpy.context.view_layer.update()
            frame = [p + step * i for p in box for i in range(3)] if box else None
            shot(os.path.join(o["out"], f"scan-{g}-{view}.png"), mods + dups, view, cam, sun, fill, frame_pts=frame)
            for c in dups:
                bpy.data.objects.remove(c)


def collisions(o, report):
    """Cette méthode permet, pour chaque pose exportée, de mesurer la distance minimale entre os (sommets d'un os contre
    la surface de l'autre) et de compter les paires qui s'interpénètrent, puis de rendre la pose."""
    out = {}
    for f in sorted(os.listdir(o["poses"])):
        if not (f.startswith("pose-") and f.endswith(".glb")):
            continue
        pose = f[5:-4]
        if o["only"] and pose not in o["only"]:
            continue
        reset()
        bones = load_glb(os.path.join(o["poses"], f))
        P = {k: verts(ob) for k, ob in bones.items()}
        bvh = {}
        for k, ob in bones.items():
            bm = bmesh.new()
            bm.from_mesh(ob.data)
            bm.transform(Matrix.Scale(1000.0, 4) @ ob.matrix_world)
            bvh[k] = BVHTree.FromBMesh(bm)
            bm.free()
        box = {k: (p.min(0), p.max(0)) for k, p in P.items()}
        res = []
        keys = sorted(bones)
        for i, a in enumerate(keys):
            for b in keys[i + 1 :]:
                (la, ha), (lb, hb) = box[a], box[b]
                gapb = np.maximum(0, np.maximum(la - hb, lb - ha))
                if np.linalg.norm(gapb) > 8:
                    continue
                inter = len(bvh[a].overlap(bvh[b]))
                dmin = 1e9
                for x, y in ((a, b), (b, a)):
                    for q in P[x]:
                        hit = bvh[y].find_nearest(Vector(q), 8.0)
                        if hit[0] is not None and hit[3] < dmin:
                            dmin = hit[3]
                res.append((dmin, a, b, inter))
        res.sort()
        out[pose] = res
        print(f"pose {pose}: min {res[0][0]:.2f} mm ({res[0][1]}-{res[0][2]}), paires sécantes {sum(1 for r in res if r[3])}", flush=True)
        for r in res:
            if r[3] or r[0] < 0.8:
                print(f"    {r[1]}-{r[2]}: {r[0]:.2f} mm, {r[3]} triangles sécants", flush=True)
        if o["render"]:
            cam, sun, fill = setup_render()
            paint(bones.values(), material("Os", (0.86, 0.8, 0.68)))
            if "manche" in bones:
                paint([bones["manche"]], material("Manche", (0.45, 0.33, 0.22), 0.55))
            obs = list(bones.values())
            hand = [bones[k] for k in HAND] + ([bones["manche"]] if "manche" in bones else [])
            fore = [bones[k] for k in ("radius", "ulna")]
            shot(os.path.join(o["out"], f"pose-{pose}-anterieure.png"), obs, "anterieure", cam, sun, fill, 1.05)
            shot(os.path.join(o["out"], f"pose-{pose}-laterale.png"), obs, "laterale", cam, sun, fill, 1.05)
            sc = bpy.context.scene
            hx, hy, hz = (Vector(sc.get("hand_" + k, (0, 0, 0))) for k in "xyz")
            if hz.length > 0.5:
                shot(os.path.join(o["out"], f"pose-{pose}-main-paume.png"), hand, (-hz, hy), cam, sun, fill)
                shot(os.path.join(o["out"], f"pose-{pose}-main-radiale.png"), hand, (hx, hy), cam, sun, fill)
                shot(os.path.join(o["out"], f"pose-{pose}-main-dos.png"), hand, (hz, hy), cam, sun, fill)
            if pose == "pronation":
                shot(os.path.join(o["out"], f"pose-{pose}-avant-bras-posterieure.png"), fore, "posterieure", cam, sun, fill)
    report["poses"] = out


def write_report(o, report):
    """Cette méthode permet d'écrire le tableau des longueurs, les écarts au scan et les distances par pose dans le bloc
    « mesures » de sources.md."""
    L = ["<!-- mesures:debut (écrit par tools/blender/compare_bras.py, ne pas modifier à la main) -->", ""]
    L.append("| Os | Modèle (mm) | Source (mm) | Écart | Scan BP3D (mm) | Écart moyen scan→modèle / modèle→scan (mm) | 95e centile (mm) | Maximum (mm) |")
    L.append("|---|---:|---:|---:|---:|---:|---:|---:|")
    worst = 0.0
    for k, lm, src, ls, a, b in report.get("rows", []):
        if src:
            ec = (lm - src) / src * 100
            worst = max(worst, abs(ec))
            ecs = f"{ec:+.1f} %"
        else:
            ecs = "—"
        L.append(f"| {NAMES[k]} | {lm:.1f} | {src if src else '—'} | {ecs} | {ls:.1f} | {a[0]:.2f} / {b[0]:.2f} | {max(a[1], b[1]):.2f} | {max(a[2], b[2]):.2f} |")
    L.append("")
    L.append(f"Écart maximal aux sources : **{worst:.1f} %**. Longueur mesurée : étendue maximale des sommets le long de "
             "l'axe principal (ACP) de chaque os. Écart de surface : distance moyenne d'un point du scan, aligné (ICP "
             "rigide, mis à l'échelle de la longueur du modèle), à la surface du modèle, et inversement ; 95e centile et maximum : "
             "le plus grand des deux sens.")
    if "hand_scale" in report:
        L.append(f"Main entière : scans replacés par similitude sur les centres des 27 os (échelle {report['hand_scale']:.3f}).")
    L.append("")
    if report.get("poses"):
        L.append("| Pose | Distance minimale entre os | Paire | Paires sécantes | Radius–ulna (min) |")
        L.append("|---|---:|---|---:|---:|")
        for pose, res in report["poses"].items():
            d, a, b, _i = res[0]
            ru = next((r[0] for r in res if {r[1], r[2]} == {"radius", "ulna"}), None)
            n = sum(1 for r in res if r[3])
            L.append(f"| {pose} | {d:.2f} mm | {NAMES[a]} – {NAMES[b]} | {n} | {ru:.2f} mm |" if ru is not None else f"| {pose} | {d:.2f} mm | {NAMES[a]} – {NAMES[b]} | {n} | — |")
        L.append("")
    grip = report.get("poses", {}).get("manche", [])
    rows = sorted((r for r in grip if "manche" in (r[1], r[2])), key=lambda r: NAMES[r[2] if r[1] == "manche" else r[1]])
    if rows:
        L.append("Prise « manche » : distance de chaque os au manche (Ø 35 mm), aucun contact si > 0.")
        L.append("")
        L.append("| Os | Distance au manche | Triangles sécants |")
        L.append("|---|---:|---:|")
        for d, a, b, inter in rows:
            L.append(f"| {NAMES[b if a == 'manche' else a]} | {f'{d:.2f} mm' if d < 1e8 else '> 8 mm'} | {inter} |")
        L.append("")
    if report.get("before"):
        before = {r[0]: r for r in report["before"]}
        L.append("Os longs, écart au scan aligné avant / après l'itération 2 (95e centile et maximum : le plus grand des deux sens) :")
        L.append("")
        L.append("| Os | Moyenne avant | Moyenne après | 95e centile avant | 95e centile après | Maximum avant | Maximum après |")
        L.append("|---|---:|---:|---:|---:|---:|---:|")
        for k, lm, src, ls, a, b in report.get("rows", []):
            if k not in LONG or k not in before:
                continue
            _k, _lm, _src, _ls, a0, b0 = before[k]
            L.append(f"| {NAMES[k]} | {(a0[0] + b0[0]) / 2:.2f} | {(a[0] + b[0]) / 2:.2f} | {max(a0[1], b0[1]):.2f} | {max(a[1], b[1]):.2f} | {max(a0[2], b0[2]):.2f} | {max(a[2], b[2]):.2f} |")
        L.append("")
    L.append("<!-- mesures:fin -->")
    block = "\n".join(L)
    text = open(o["sources"], encoding="utf-8").read() if os.path.exists(o["sources"]) else ""
    a, b = text.find("<!-- mesures:debut"), text.find("<!-- mesures:fin -->")
    if a >= 0 and b >= 0:
        text = text[:a] + block + text[b + len("<!-- mesures:fin -->") :]
    else:
        text = text + "\n" + block + "\n"
    with open(o["sources"], "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    print("rapport écrit dans " + o["sources"])


def main():
    """Cette méthode permet d'enchaîner comparaison au scan, test des poses et rapport."""
    o = args()
    report = {}
    if o.get("before"):
        import json

        report["before"] = json.load(open(o["before"], encoding="utf-8"))
    if not o["skip_scan"]:
        compare(o, report)
    if not o["skip_poses"]:
        collisions(o, report)
    if not (o["skip_scan"] or o["skip_poses"]):
        write_report(o, report)


main()
