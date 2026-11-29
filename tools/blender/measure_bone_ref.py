"""Mesure la référence anatomique BodyParts3D (#115, tools/blender/fetch_bodyparts3d.py) et écrit la table de
proportions des os de la Mort, tools/blender/death/bone_profiles.json.

  blender -b --factory-startup --python tools/blender/measure_bone_ref.py -- [<dossier des STL>]

La table ne garde que des proportions (millimètres de la main de référence, dans le repère canonique de hand.py :
origine au poignet, Y vers la tête du 3e métacarpien, Z côté dos, X côté auriculaire) :
- os longs (métacarpiens, phalanges) : extrémités et sections à 11 stations le long de l'os (centre et demi-largeurs,
  côté auriculaire et côté dos) ;
- os du carpe : ellipsoïdes (centre, axes, demi-axes) ;
- radius et cubitus : sections le long de l'avant-bras depuis le poignet.
death/skeleton.py en tire les os de la Mort (placés sur les articulations de la base MakeHuman, doigts allongés), sur
lesquels la peau est tendue. Le module sert aussi aux planches de comparaison (render_hands.py --ref).
"""

import json
import os
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "death", "bone_profiles.json")
DEFAULT_DIR = os.path.join(HERE, ".ref", "bodyparts3d")
# os longs : nom de la Mort (os du rig, ou `<doigt>0` pour un métacarpien porté par l'os de la main) -> FMA
LONG = {
    "Thumb1": "FMA24464", "Thumb2": "FMA24450", "Thumb3": "FMA24459",
    "Index0": "FMA24466", "Index1": "FMA24451", "Index2": "FMA24455", "Index3": "FMA24460",
    "Middle0": "FMA24468", "Middle1": "FMA24452", "Middle2": "FMA24456", "Middle3": "FMA24461",
    "Ring0": "FMA24470", "Ring1": "FMA24453", "Ring2": "FMA24457", "Ring3": "FMA24462",
    "Pinky0": "FMA24472", "Pinky1": "FMA24454", "Pinky2": "FMA24458", "Pinky3": "FMA24463",
}
CARPALS = {
    "Scaphoid": "FMA24435", "Lunate": "FMA24437", "Triquetral": "FMA24439", "Pisiform": "FMA24441",
    "Trapezium": "FMA24443", "Trapezoid": "FMA23725", "Capitate": "FMA24446", "Hamate": "FMA24448",
}
FOREARM = {"Radius": "FMA23464", "Ulna": "FMA23467"}
# stations le long d'un os long (part de sa longueur), mesurées par des coupes
STATIONS = (0.03, 0.08, 0.15, 0.25, 0.38, 0.5, 0.62, 0.75, 0.85, 0.92, 0.97)
# stations le long de l'avant-bras (mm depuis le poignet, vers le coude)
FOREARM_STATIONS = (-4, 0, 3, 6, 10, 15, 20, 26, 33, 42, 52, 65, 80, 100, 125, 150, 180, 210)


def load_stl(path):
    """Cette méthode permet de lire un STL binaire : sommets des triangles (n x 3 x 3, millimètres)."""
    with open(path, "rb") as f:
        data = f.read()
    n = struct.unpack("<I", data[80:84])[0]
    rec = np.dtype([("n", "<3f4"), ("v", "<3f4", (3,)), ("a", "<u2")])
    return np.frombuffer(data[84 : 84 + n * 50], dtype=rec)["v"].astype(np.float64)


def load_parts(folder):
    """Cette méthode permet de charger les os de la référence ({nom: triangles}) lorsqu'on mesure ou qu'on pose la
    référence pour une planche."""
    out = {}
    for name, fma in {**LONG, **CARPALS, **FOREARM}.items():
        path = os.path.join(folder, f"{fma}.stl")
        if not os.path.isfile(path):
            raise SystemExit(f"référence absente ({path}) : lancer python -I tools/blender/fetch_bodyparts3d.py")
        out[name] = load_stl(path)
    return out


def long_ends(v, wrist):
    """Cette méthode permet de donner la base (côté poignet) et la tête d'un os long : centres des 8 % extrêmes de ses
    points le long de son axe principal."""
    c = v.mean(0)
    _w, e = np.linalg.eigh(np.cov((v - c).T))
    ax = e[:, -1]
    if np.dot(wrist - c, ax) > 0:
        ax = -ax
    pr = (v - c) @ ax
    lo, hi = pr.min(), pr.max()
    span = hi - lo
    return v[pr < lo + 0.08 * span].mean(0), v[pr > hi - 0.08 * span].mean(0)


def frame(parts):
    """Cette méthode permet de donner le repère canonique de la main de référence (origine au poignet, entre le bout
    du radius et le lunatum ; lignes X auriculaire, Y doigts, Z dos) et les extrémités des os longs, en mm."""
    pts = {k: v.reshape(-1, 3) for k, v in parts.items()}
    lunate = pts["Lunate"].mean(0)
    ends = {k: long_ends(pts[k], lunate) for k in LONG}
    r = pts["Radius"]
    # la référence est debout (Z vers le haut, main en bas) : le bout du radius est son point le plus bas
    wrist = (r[r[:, 2] < r[:, 2].min() + 8].mean(0) + lunate) / 2
    y = ends["Middle0"][1] - wrist
    palm = float(np.linalg.norm(y))
    y /= palm
    lat = ends["Index0"][1] - ends["Pinky0"][1]
    lat -= y * lat.dot(y)
    lat /= np.linalg.norm(lat)
    z = np.cross(y, lat)
    x = np.cross(y, z)
    rot = np.array([x, y, z])
    return wrist, rot, palm, ends


def to_canon(wrist, rot, p):
    """Cette méthode permet de passer des points de la référence (mm) dans son repère canonique."""
    return (np.asarray(p) - wrist) @ rot.T


def cut(tris, origin, normal):
    """Cette méthode permet de couper des triangles (n x 3 x 3) par un plan : points où leurs arêtes le traversent."""
    d = (tris - origin) @ normal
    pts = []
    for i, j in ((0, 1), (1, 2), (2, 0)):
        a, b = d[:, i], d[:, j]
        m = (a * b) < 0
        if m.any():
            t = a[m] / (a[m] - b[m])
            pts.append(tris[m, i] + (tris[m, j] - tris[m, i]) * t[:, None])
    return np.vstack(pts) if pts else np.zeros((0, 3))


def section(tris, origin, ax, pin, dor):
    """Cette méthode permet de mesurer la coupe d'un os par le plan normal à `ax` en `origin` : (décalage côté
    auriculaire, décalage côté dos, demi-largeur, demi-épaisseur) en mm, ou None si le plan ne coupe pas l'os."""
    s = cut(tris, origin, ax)
    if len(s) < 6:
        return None
    a, b = (s - origin) @ pin, (s - origin) @ dor
    return [(a.max() + a.min()) / 2, (b.max() + b.min()) / 2, (a.max() - a.min()) / 2, (b.max() - b.min()) / 2]


def sections(tris, base, head, stations):
    """Cette méthode permet de mesurer un os long à ses stations par des coupes : (t, décalage côté auriculaire,
    décalage côté dos, demi-largeur, demi-épaisseur) en mm, dans le repère de l'os (axe base -> tête, dos et auriculaire
    de la main)."""
    ax = head - base
    length = float(np.linalg.norm(ax))
    ax /= length
    z = np.array([0.0, 0.0, 1.0])
    dor = z - ax * z.dot(ax)
    dor /= np.linalg.norm(dor)
    pin = np.cross(ax, dor)
    out = []
    for t in stations:
        s = section(tris, base + ax * (t * length), ax, pin, dor)
        if s is not None:
            out.append([t] + s)
    return length, out


def measure(folder):
    """Cette méthode permet de mesurer toute la référence et de rendre la table de proportions."""
    parts = load_parts(folder)
    wrist, rot, palm, ends = frame(parts)
    canon = {k: to_canon(wrist, rot, v.reshape(-1, 3)) for k, v in parts.items()}
    tris = {k: v.reshape(-1, 3, 3) for k, v in canon.items()}
    table = {
        "source": {"name": "BodyParts3D", "licence": "CC BY-SA 2.1 JP",
                   "credit": "BodyParts3D, (c) The Database Center for Life Science, licensed under CC Attribution-"
                             "Share Alike 2.1 Japan",
                   "mirror": "https://github.com/Kevin-Mattheus-Moerman/BodyParts3D",
                   "usage": "référence de forme et de proportions ; aucun maillage livré"},
        "palm_mm": round(palm, 2),
        "long": {},
        "carpals": {},
        "forearm": {},
    }
    for k in LONG:
        b, h = (to_canon(wrist, rot, p) for p in ends[k])
        length, st = sections(tris[k], b, h, STATIONS)
        table["long"][k] = {"base": np.round(b, 2).tolist(), "head": np.round(h, 2).tolist(),
                            "len": round(length, 2), "stations": np.round(st, 2).tolist()}
    for k in CARPALS:
        v = canon[k]
        c = v.mean(0)
        _w, e = np.linalg.eigh(np.cov((v - c).T))
        axes = e.T[::-1]
        r = [float(np.abs((v - c) @ a).max()) for a in axes]
        table["carpals"][k] = {"c": np.round(c, 2).tolist(), "axes": np.round(axes, 4).tolist(),
                               "r": np.round(r, 2).tolist()}
    both = np.vstack([canon["Radius"], canon["Ulna"]])
    c = both.mean(0)
    _w, e = np.linalg.eigh(np.cov((both - c).T))
    fax = e[:, -1] if e[1, -1] < 0 else -e[:, -1]  # vers le coude (Y négatif)
    table["forearm"]["axis"] = np.round(fax, 4).tolist()
    for k in FOREARM:
        v = canon[k]
        z = np.array([0.0, 0.0, 1.0])
        dor = z - fax * z.dot(fax)
        dor /= np.linalg.norm(dor)
        pin = np.cross(dor, fax)  # côté auriculaire (main droite)
        along = v @ fax
        st = []
        for d in FOREARM_STATIONS:
            s = section(tris[k], fax * d, fax, pin, dor)
            if s is not None:
                st.append([d] + s)
        table["forearm"][k] = np.round(st, 2).tolist()
        table["forearm"][k + "_len"] = round(float(along.max() - along.min()), 2)
    return table


def main():
    """Cette méthode permet de mesurer la référence et d'écrire la table de proportions."""
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    folder = argv[0] if argv else DEFAULT_DIR
    table = measure(folder)
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(table, f, indent=1, ensure_ascii=False)
        f.write("\n")
    print(f"table de proportions écrite : {OUT} (paume de référence {table['palm_mm']} mm)")


if __name__ == "__main__":
    main()
