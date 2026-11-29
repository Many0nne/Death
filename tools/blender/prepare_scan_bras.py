"""Préparation des os scannés du bras droit (BodyParts3D 3.0, CC BY-SA 2.1 JP) pour la référence anatomique (#119).

  blender -b --factory-startup --python tools/blender/prepare_scan_bras.py -- <dossier stl BodyParts3D> [<sortie>]

Pour chacun des 30 os (FMA<id>.stl, en mm, position du scan conservée) : fusion des sommets doubles, bouchage des trous,
subdivision de Catmull-Clark puis décimation à la cible (gros os ≈ 30 k triangles, métacarpiens ≈ 8 k, petits os ≈
5 k), écart moyen et maximal au maillage brut mesuré. Calcule ensuite les repères articulaires sur les surfaces réelles
(axe du coude par cercles ajustés sur trochlée et capitulum, axe de prono-supination, centre de la tête du capitatum,
centres des têtes des métacarpiens et des phalanges) et les angles articulaires de la pose du scan. Écrit
<sortie>/bras-scan.glb (m, axes glTF, extras « bras » = repères en mm dans le repère du modèle), <sortie>/bras-scan.glb.js
(le même .glb en base64, pour ouvrir la page en file://) et <sortie>/preparation.json (triangles, écarts).
Repère du modèle : X vers la gauche du sujet, Y vers le haut, Z vers l'avant, mm (Blender : x, -z, y).
"""

import base64
import json
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

FMA = {
    "humerus": 23130, "radius": 23464, "ulna": 23467,
    "scaphoid": 24435, "lunate": 24437, "triquetrum": 24439, "pisiform": 24441,
    "trapezium": 24443, "trapezoid": 23725, "capitate": 24446, "hamate": 24448,
    "mc1": 24464, "mc2": 24466, "mc3": 24468, "mc4": 24470, "mc5": 24472,
    "pp1": 24450, "pp2": 24451, "pp3": 24452, "pp4": 24453, "pp5": 24454,
    "mp2": 24455, "mp3": 24456, "mp4": 24457, "mp5": 24458,
    "dp1": 24459, "dp2": 24460, "dp3": 24461, "dp4": 24462, "dp5": 24463,
}
TARGET = {"humerus": 32000, "radius": 26000, "ulna": 28000}
for k in FMA:
    TARGET.setdefault(k, 8000 if k.startswith("mc") else 5000)


def args():
    """Cette méthode permet de lire le dossier des STL et le dossier de sortie passés après `--`."""
    argv = sys.argv[sys.argv.index("--") + 1 :]
    here = os.path.dirname(os.path.abspath(__file__))
    out = argv[1] if len(argv) > 1 else os.path.join(here, "..", "..", "docs", "reference", "bras", "scan")
    return os.path.abspath(argv[0]), os.path.abspath(out)


def to_model(v):
    """Cette méthode permet de passer des coordonnées du scan (Blender, mm, Z haut, -Y avant) au repère du modèle."""
    v = np.asarray(v, dtype=float)
    return np.stack([v[..., 0], v[..., 2], -v[..., 1]], -1)


def mesh_arrays(ob):
    """Cette méthode permet de lire sommets (mm, repère du scan), normales et triangles d'un objet."""
    me = ob.data
    me.calc_loop_triangles()
    v = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", v)
    n = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("normal", n)
    t = np.empty(len(me.loop_triangles) * 3, dtype=np.int64)
    me.loop_triangles.foreach_get("vertices", t)
    return v.reshape(-1, 3), n.reshape(-1, 3), t.reshape(-1, 3)


def bvh_of(ob):
    """Cette méthode permet de construire l'arbre de recherche des triangles d'un objet (mm)."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    t = BVHTree.FromBMesh(bm)
    bm.free()
    return t


def clean(ob):
    """Cette méthode permet de fusionner les sommets doubles, boucher les trous et réorienter les normales d'un os."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.001)
    holes = sum(1 for e in bm.edges if e.is_boundary)
    if holes:
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=64)
        bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()
    return holes


def apply_mod(ob, kind, **kw):
    """Cette méthode permet d'ajouter puis d'appliquer un modificateur à un objet."""
    bpy.context.view_layer.objects.active = ob
    m = ob.modifiers.new(kind, kind)
    for k, v in kw.items():
        setattr(m, k, v)
    bpy.ops.object.modifier_apply(modifier=m.name)


def refine(ob, target):
    """Cette méthode permet de lisser les facettes du scan sans arrondir les reliefs : subdivision de Catmull-Clark
    (assez de niveaux pour dépasser la cible), puis décimation par effondrement jusqu'à la cible de triangles."""
    tris = len(ob.data.polygons)
    levels = 1
    while tris * 6 ** levels < target * 1.6 and levels < 3:
        levels += 1
    apply_mod(ob, "SUBSURF", levels=levels, render_levels=levels, subdivision_type="CATMULL_CLARK", quality=3)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.quads_convert_to_tris()
    bpy.ops.object.mode_set(mode="OBJECT")
    ratio = min(1.0, target / len(ob.data.polygons))
    apply_mod(ob, "DECIMATE", decimate_type="COLLAPSE", ratio=ratio, use_collapse_triangulate=True)
    return levels


def deviation(ob, raw_bvh, raw_v):
    """Cette méthode permet de mesurer l'écart au maillage brut : moyenne et maximum, dans les deux sens (mm)."""
    v, _n, _t = mesh_arrays(ob)
    a = np.array([raw_bvh.find_nearest(Vector(q))[3] for q in v])
    nb = bvh_of(ob)
    b = np.array([nb.find_nearest(Vector(q))[3] for q in raw_v])
    return float(a.mean()), float(b.mean()), float(max(a.max(), b.max()))


# ---- Ajustements géométriques (repère du modèle, mm)
def fit_sphere(p, iters=4, keep=0.85):
    """Cette méthode permet d'ajuster une sphère aux moindres carrés sur des points, en écartant à chaque passe les
    points les plus éloignés (styloïde, rebords) ; rend centre et rayon."""
    p = np.asarray(p)
    for _ in range(iters):
        A = np.c_[2 * p, np.ones(len(p))]
        b = (p ** 2).sum(1)
        x, *_ = np.linalg.lstsq(A, b, rcond=None)
        c = x[:3]
        r = np.sqrt(x[3] + c @ c)
        e = np.abs(np.linalg.norm(p - c, axis=1) - r)
        p = p[e <= np.quantile(e, keep)]
    return c, float(r)


def fit_circle2(q):
    """Cette méthode permet d'ajuster un cercle à des points d'un plan (2D) ; rend centre, rayon et résidu moyen."""
    A = np.c_[2 * q, np.ones(len(q))]
    b = (q ** 2).sum(1)
    x, *_ = np.linalg.lstsq(A, b, rcond=None)
    c = x[:2]
    r = np.sqrt(x[2] + c @ c)
    return c, float(r), float(np.abs(np.linalg.norm(q - c, axis=1) - r).mean())


def pca_axis(p):
    """Cette méthode permet de donner le centre et l'axe principal (le plus long) d'un nuage de points."""
    c = p.mean(0)
    w, v = np.linalg.eigh(np.cov((p - c).T))
    return c, v[:, 2]


def end_points(p, axis, mm, distal=True):
    """Cette méthode permet de garder les points d'un os situés à moins de `mm` de son extrémité le long d'un axe."""
    s = p @ axis
    return p[s <= s.min() + mm] if distal else p[s >= s.max() - mm]


def elbow_axis(hv, hn):
    """Cette méthode permet de trouver l'axe de flexion du coude : dans des tranches de 2,5 mm le long de l'axe
    médio-latéral, cercle ajusté sur les surfaces articulaires (trochlée et capitulum, normales vers le bas, l'avant ou
    l'arrière), puis droite ajustée sur les centres des cercles les plus réguliers."""
    low = hv[:, 1].min()
    sel = (hv[:, 1] < low + 22) & (np.abs(hn[:, 0]) < 0.55) & (hn[:, 1] < 0.35)
    p = hv[sel]
    centers, weights = [], []
    for x0 in np.arange(p[:, 0].min(), p[:, 0].max(), 2.5):
        q = p[(p[:, 0] >= x0) & (p[:, 0] < x0 + 2.5)]
        if len(q) < 25:
            continue
        c, r, res = fit_circle2(q[:, 1:3])
        if 6 < r < 18 and res < 0.6:
            centers.append([x0 + 1.25, c[0], c[1]])
            weights.append(len(q))
    C = np.array(centers)
    w = np.array(weights, dtype=float)
    m = (C * w[:, None]).sum(0) / w.sum()
    _, _, vt = np.linalg.svd((C - m) * np.sqrt(w[:, None]))
    d = vt[0] if vt[0][0] > 0 else -vt[0]
    return m, d, C


def main():
    """Cette méthode permet de préparer les 30 os, de calculer les repères et d'écrire les fichiers de sortie."""
    src, out = args()
    os.makedirs(out, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    stats, obs, raw = {}, {}, {}
    for k, fma in FMA.items():
        bpy.ops.object.select_all(action="DESELECT")
        bpy.ops.wm.stl_import(filepath=os.path.join(src, f"FMA{fma}.stl"))
        ob = bpy.context.selected_objects[0]
        ob.name = k
        holes = clean(ob)
        rv, _rn, rt = mesh_arrays(ob)
        raw[k] = rv
        rbvh = bvh_of(ob)
        tris0 = len(rt)
        levels = refine(ob, TARGET[k])
        bmesh_ob = ob.data
        bmesh_ob.shade_smooth() if hasattr(bmesh_ob, "shade_smooth") else None
        dev = deviation(ob, rbvh, rv)
        tris = len(ob.data.polygons)
        stats[k] = {"fma": fma, "triangles_bruts": tris0, "trous_bouches": holes, "subdivision": levels, "triangles": tris,
                    "ecart_moyen_mm": round((dev[0] + dev[1]) / 2, 3), "ecart_max_mm": round(dev[2], 3)}
        print(f"PREP {k:10s} {tris0:6d} → {tris:6d} triangles, écart moyen {stats[k]['ecart_moyen_mm']} mm, max {stats[k]['ecart_max_mm']} mm, trous {holes}", flush=True)
        obs[k] = ob

    # ---- Repères articulaires (repère du modèle, mm)
    V, N = {}, {}
    for k, ob in obs.items():
        v, n, _t = mesh_arrays(ob)
        V[k], N[k] = to_model(v), to_model(n)
    L = {}
    hv, hn = V["humerus"], N["humerus"]
    m, d, C = elbow_axis(hv, hn)
    L["elbow"] = {"p": m.tolist(), "axis": d.tolist(), "centers": C.round(2).tolist()}
    # Prono-supination : centre de la tête radiale (cercle dans une tranche sous le sommet) → centre de la tête ulnaire
    rc, rax = pca_axis(V["radius"])
    rax = rax if rax[1] > 0 else -rax  # vers le haut
    top = end_points(V["radius"], rax, 9, distal=False)
    s = top @ rax
    ring = top[(s < s.max() - 3) & (s > s.max() - 8)]
    u = np.cross(rax, [0, 0, 1.0])
    u /= np.linalg.norm(u)
    w = np.cross(rax, u)
    c2, rr, _res = fit_circle2(np.c_[ring @ u, ring @ w])
    s0 = (ring @ rax).mean()
    rhead = c2[0] * u + c2[1] * w + s0 * rax
    uc, uax = pca_axis(V["ulna"])
    uax = uax if uax[1] > 0 else -uax
    ubot = end_points(V["ulna"], uax, 14, distal=True)
    uhead, ur = fit_sphere(ubot, iters=5, keep=0.8)
    L["pronosup"] = {"p": rhead.tolist(), "q": uhead.tolist(), "radial_head_r": rr, "ulnar_head_r": ur}
    # Poignet : centre de la tête du capitatum (extrémité proximale)
    cc, cax = pca_axis(V["capitate"])
    cax = cax if cax[1] > 0 else -cax
    chead, cr = fit_sphere(end_points(V["capitate"], cax, 9, distal=False))
    L["wrist"] = {"p": chead.tolist(), "r": cr}
    # Plan de la main : normale palmaire (têtes des métacarpiens II et V, tête du capitatum), orientée vers l'avant
    heads = {}
    for n in range(1, 6):
        mc = V[f"mc{n}"]
        _c, ax = pca_axis(mc)
        ax = ax if ax[1] > 0 else -ax
        heads[n], _r = fit_sphere(end_points(mc, ax, 9, distal=True))
    palm = np.cross(heads[2] - chead, heads[5] - chead)
    palm = palm / np.linalg.norm(palm) * (1 if palm[2] > 0 else -1)
    L["palm"] = palm.tolist()
    # Doigts : pivots MCP (tête du métacarpien), IPP et IPD (têtes des phalanges), axes des os
    fingers = {}
    for n in range(1, 6):
        chain = [f"mc{n}", f"pp{n}"] + ([f"mp{n}"] if n > 1 else []) + [f"dp{n}"]
        piv, axes = [], []
        for i, k in enumerate(chain):
            p = V[k]
            _c, ax = pca_axis(p)
            ax = ax if ax[1] > 0 else -ax
            axes.append((-ax).tolist())  # vers le bout du doigt
            if i < len(chain) - 1:
                piv.append(fit_sphere(end_points(p, ax, 6 if i else 9, distal=True))[0].tolist())
        fingers[n] = {"bones": chain, "pivots": piv, "dirs": axes}
    # Pouce : centre de la selle trapézo-métacarpienne (base concave du 1er métacarpien)
    mc1 = V["mc1"]
    _c, ax1 = pca_axis(mc1)
    ax1 = ax1 if ax1[1] > 0 else -ax1
    fingers[1]["cmc"] = fit_sphere(end_points(mc1, ax1, 6, distal=False))[0].tolist()
    L["fingers"] = fingers
    # Angles de la pose du scan (degrés) : coude, flexions des doigts
    hc, hax = pca_axis(hv)
    hax = hax if hax[1] > 0 else -hax
    ea = np.array(L["elbow"]["axis"])
    proj = lambda v: (v - ea * (v @ ea)) / np.linalg.norm(v - ea * (v @ ea))
    L["scan_angles"] = {"coude": float(np.degrees(np.arccos(np.clip(proj(-hax) @ proj(-uax), -1, 1))))}
    for n, f in fingers.items():
        names = ["mcp", "ipp", "ipd"] if n > 1 else ["mcp1", "ip1"]
        for i in range(len(f["dirs"]) - 1):
            a, b = np.array(f["dirs"][i]), np.array(f["dirs"][i + 1])
            key = names[i] + (str(n) if n > 1 else "")
            L["scan_angles"][key] = float(np.degrees(np.arccos(np.clip(a @ b, -1, 1))))
    # Longueurs (étendue maximale le long de l'axe principal)
    L["lengths"] = {}
    for k, p in V.items():
        c, ax = pca_axis(p)
        s = (p - c) @ ax
        L["lengths"][k] = float(s.max() - s.min())
    print("ANGLES", json.dumps({k: round(v, 1) for k, v in L["scan_angles"].items()}))

    # ---- Export : mm → m, glTF (Y haut), extras « bras »
    for ob in obs.values():
        ob.scale = (0.001, 0.001, 0.001)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mat = bpy.data.materials.new("Os")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.89, 0.85, 0.77, 1)
    bsdf.inputs["Roughness"].default_value = 0.88
    for ob in obs.values():
        ob.data.materials.clear()
        ob.data.materials.append(mat)
        for poly in ob.data.polygons:
            poly.use_smooth = True
    bpy.context.scene["bras"] = json.dumps(L)
    glb = os.path.join(out, "bras-scan.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", export_extras=True, export_apply=True,
                              export_yup=True, export_materials="EXPORT", export_normals=True, export_texcoords=False)
    data = open(glb, "rb").read()
    with open(os.path.join(out, "bras-scan.glb.js"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("// BodyParts3D 3.0 (DBCLS, CC BY-SA 2.1 JP), modifié : voir README.md. Généré par tools/blender/prepare_scan_bras.py.\n")
        fh.write("window.BRAS_SCAN_GLB = \"" + base64.b64encode(data).decode("ascii") + "\";\n")
    with open(os.path.join(out, "preparation.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump({"os": stats, "reperes": L}, fh, ensure_ascii=False, indent=1)
    total = sum(s["triangles"] for s in stats.values())
    print(f"PREP total {total} triangles, glb {len(data) / 1e6:.1f} Mo → {glb}")


main()
