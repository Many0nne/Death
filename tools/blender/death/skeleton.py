"""Os de la main et de l'avant-bras de la Mort (#115) : un squelette nu, livré tel quel dans la pièce `Hands`.

Itération 5 (décision de l'utilisateur) : les **vrais os scannés** BodyParts3D (CC BY-SA 2.1 JP, attribution dans
CREDITS.md), préparés et articulés par #119 (`docs/reference/bras/scan/bras-scan.glb`, repères articulaires dans ses
extras, écartements articulaires dans le bloc `reglages` de `docs/reference/bras-squelette.html`). Pas de griffe : bouts
de doigts tels que le scan (houppe).

Étapes, toutes par script :
1. os du scan (mm) écartés de leur parent comme dans la page de référence (aucun os dans son voisin) ;
2. repère canonique de la main (poignet à l'origine, Y vers la jointure du majeur, Z côté dos, X côté auriculaire pour
   la main droite) : rotation donnée par les repères du scan (centre de la tête du capitatum, normale palmaire), échelle
   et place ajustées sur les articulations de la paume de l'itération 4 (ITER4_JOINTS : même taille de main) ;
3. proportions de spectre : chaque phalange (et le métacarpien du pouce) est allongée le long de son axe jusqu'à la
   longueur de l'itération 4 (ITER4_LEN), jamais raccourcie ; seul le fût s'allonge (bouts articulaires gardés tels
   quels, donc les écartements articulaires aussi) ; la phalange distale garde le rapport distale / moyenne du scan ;
4. radius et cubitus : extrémité du poignet à l'échelle de la main, fût étiré jusqu'au coude, coupés dans la manche ;
5. décimation par os (budget TRIS, ce qui se voit en vue à la première personne d'abord), la version pleine résolution
   sert de version détaillée à la cuisson (normales et couleur).
Chaque os est pondéré à 100 % sur l'os du rig qui le porte (déformation rigide par segment) ; la main gauche est le
miroir de la droite. L'humérus reste dans la manche : il n'est pas livré.

Unités : stud, repère canonique de hand.py.
"""

import functools
import json
import math
import os
import re
import struct

import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
SCAN = os.path.join(ROOT, "docs", "reference", "bras", "scan", "bras-scan.glb")
PAGE = os.path.join(ROOT, "docs", "reference", "bras-squelette.html")

FINGERS = ("Index", "Middle", "Ring", "Pinky")
DIGITS = ("Thumb",) + FINGERS
# rayon du scan (1 : pouce ... 5 : auriculaire)
RAY = {"Thumb": 1, "Index": 2, "Middle": 3, "Ring": 4, "Pinky": 5}
# os du carpe : nom de la pièce -> nœud du scan ; tous portés par l'os de la main du rig (carpe rigide, comme la page)
CARPALS = {"Scaphoid": "scaphoid", "Lunate": "lunate", "Triquetral": "triquetrum", "Pisiform": "pisiform",
           "Trapezium": "trapezium", "Trapezoid": "trapezoid", "Capitate": "capitate", "Hamate": "hamate"}

# itération 4 (articulations MakeHuman allongées, mesurées sur la version de la PR #116 avant celle-ci) : longueur
# d'articulation à articulation de chaque os de doigt (stud) et place des articulations de la paume dans le repère
# canonique ; la main de l'itération 5 garde sa taille et ses longueurs
ITER4_LEN = {"Thumb1": 0.1257, "Thumb2": 0.2114, "Index1": 0.1773, "Index2": 0.1736, "Middle1": 0.2243,
             "Middle2": 0.1916, "Ring1": 0.1972, "Ring2": 0.1811, "Pinky1": 0.159, "Pinky2": 0.1138}
ITER4_JOINTS = {"Thumb1": (-0.082, 0.138, -0.057), "Index1": (-0.092, 0.402, 0.003), "Middle1": (0.0, 0.4, 0.0),
                "Ring1": (0.071, 0.373, 0.008), "Pinky1": (0.138, 0.337, 0.003)}
# coupe de l'avant-bras de l'itération 4 (point du repère canonique, dans la manche) : la coupe reste au même endroit ;
# dans le modèle, la coupe est donnée en stud depuis le poignet de la posture (anatomy.pose_hand), le long de
# l'avant-bras : 0,7246 à l'itération 4 ; 0,64 ici, soit la même longueur visible qu'avant depuis le nouveau poignet
# (0,085 plus loin). Au-delà de 0,64, le dessus du radius et du cubitus scannés, plus épais, entrait dans le champ du
# viewmodel pendant la traction (main gauche du clone droit : fuite 0,002 à 0,67, aucune à 0,64, mesuré sur
# tests/lib/DeathHandPoints.luau)
ITER4_FOREARM_CUT = (-0.033, -0.702, -0.177)
FOREARM_KEEP = 0.64
# os du rig qui portent l'avant-bras (#110 : cubitus sur `Forearm`, radius sur `Radius`)
FOREARM_BONES = ("Forearm", "Radius")
# axe de pronation (#110), en mm du scan : tête du radius = ses derniers PRONATION_HEAD mm côté coude ; tête du cubitus
# = ses sommets entre PRONATION_STYLOID et PRONATION_HEAD mm de son bout (la styloïde, plus loin, est écartée)
PRONATION_HEAD = 12.0
PRONATION_STYLOID = 4.0

# fût allongé (proportions de spectre) : part de l'étendue de l'os gardée rigide à la base et au bout (surfaces
# articulaires, houppe), et part de la zone allongée sur laquelle l'allongement monte et descend en douceur
STRETCH_BASE = 0.2
STRETCH_HEAD = 0.25
STRETCH_HEAD_DISTAL = 0.35
STRETCH_SOFT = 0.3
# avant-bras : extrémité du poignet gardée à l'échelle de la main (mm du scan), le reste étiré jusqu'au coude
FOREARM_NEAR_MM = 60.0

# triangles par os d'une main (budget de la pièce `Hands` : 12 000 pour les deux) : phalanges et métacarpiens d'abord
# (vue à la première personne, gros plans), carpe ensuite (petit, en partie caché par la manche et le dos de la main)
TRIS = {"pp": 230, "mp": 200, "dp": 170, "mc": 260, "mc1": 240, "Radius": 580, "Ulna": 500, "carpal": 70,
        "Pisiform": 48}
# arête plus courte que cette longueur après la décimation (stud) : effondrée (triangle dégénéré)
DEGENERATE = 2e-4


# ---------------------------------------------------------------- lecture du scan et de la page de référence
@functools.lru_cache(maxsize=1)
def read_glb(path=SCAN):
    """Cette méthode permet de lire les os du scan (sommets en mm, triangles) et ses repères articulaires (extras de la
    scène) dans le `.glb` de #119."""
    with open(path, "rb") as f:
        data = f.read()
    n_json = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20:20 + n_json])
    off = 20 + n_json
    n_bin = struct.unpack("<I", data[off:off + 4])[0]
    blob = data[off + 8:off + 8 + n_bin]

    def accessor(i):
        """Cette méthode permet de lire un accesseur glTF (positions ou indices) en tableau numpy."""
        acc = doc["accessors"][i]
        view = doc["bufferViews"][acc["bufferView"]]
        start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        dtype = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[acc["componentType"]]
        width = {"VEC3": 3, "SCALAR": 1}[acc["type"]]
        arr = np.frombuffer(blob, dtype=dtype, count=acc["count"] * width, offset=start)
        return arr.reshape(-1, width) if width > 1 else arr

    bones = {}
    for node in doc["nodes"]:
        prim = doc["meshes"][node["mesh"]]["primitives"][0]
        pos = accessor(prim["attributes"]["POSITION"]).astype(np.float64) * 1000.0
        idx = accessor(prim["indices"]).astype(np.int64).reshape(-1, 3)
        bones[node["name"]] = _weld_np(pos, idx)
    marks = json.loads(doc["scenes"][doc.get("scene", 0)]["extras"]["bras"])
    return bones, marks


def _weld_np(pos, idx):
    """Cette méthode permet de fusionner les sommets doublés par l'export (normales séparées) d'un os du scan."""
    key = np.round(pos, 5)
    _u, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    tris = inv.reshape(-1)[idx]
    keep = (tris[:, 0] != tris[:, 1]) & (tris[:, 1] != tris[:, 2]) & (tris[:, 0] != tris[:, 2])
    return pos[first], tris[keep]


def page_offsets(path=PAGE):
    """Cette méthode permet de lire les écartements articulaires de la page de référence (bloc `reglages`, mm par os,
    calculés par tools/bras-squelette/fit-joints.mjs)."""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    block = re.search(r"const OFFSETS = (\{.*?\});", text, re.S).group(1)
    return json.loads(re.sub(r",\s*\}", "}", block))


# parent de chaque os pour le cumul des écartements (comme la page : « hand » porte le carpe et les métacarpiens)
OFFSET_PARENT = {"ulna": "humerus", "radius": "ulna", "hand": "radius", "mc1": "hand", "pp1": "mc1", "dp1": "pp1"}
OFFSET_PARENT.update({c: "hand" for c in CARPALS.values()})
for _n in (2, 3, 4, 5):
    OFFSET_PARENT.update({f"mc{_n}": "hand", f"pp{_n}": f"mc{_n}", f"mp{_n}": f"pp{_n}", f"dp{_n}": f"mp{_n}"})


def offset_of(offsets, node):
    """Cette méthode permet de donner l'écartement cumulé d'un os du scan (le sien et ceux de ses parents, mm)."""
    o = np.zeros(3)
    k = node
    while k:
        if k in offsets:
            o = o + np.array(offsets[k])
        k = OFFSET_PARENT.get(k)
    return o


def _nodes(d):
    """Cette méthode permet de donner les nœuds du scan d'un doigt, du métacarpien à la phalange distale."""
    n = RAY[d]
    return [f"mc{n}", f"pp{n}", f"dp{n}"] if d == "Thumb" else [f"mc{n}", f"pp{n}", f"mp{n}", f"dp{n}"]


def _smooth(x):
    """Cette méthode permet de donner un passage doux de 0 à 1 lorsque x va de 0 à 1."""
    t = min(1.0, max(0.0, x))
    return t * t * (3 - 2 * t)


def shaft_ramp(s, s_min, s_max, head_part):
    """Cette méthode permet de donner, pour des positions `s` le long d'un os, la part (0 à 1) de son allongement
    appliquée : 0 sur la base gardée rigide, 1 sur le bout gardé rigide, montée douce sur le fût (dérivée en plateau
    aux bords adoucis) ; le fût s'allonge, les surfaces articulaires ne changent pas."""
    ext = s_max - s_min
    return ramp_between(s, s_min + STRETCH_BASE * ext, s_max - head_part * ext)


def ramp_between(s, a0, a1):
    """Cette méthode permet de donner la part d'allongement (0 avant a0, 1 après a1) aux positions `s`, montée douce
    entre les deux (dérivée en plateau aux bords adoucis : le fût s'allonge à peu près uniformément)."""
    soft = STRETCH_SOFT * (a1 - a0)
    grid = np.linspace(a0, a1, 257)
    w = np.array([_smooth((g - a0) / soft) * _smooth((a1 - g) / soft) for g in grid])
    acc = np.concatenate([[0.0], np.cumsum((w[1:] + w[:-1]) / 2 * np.diff(grid))])
    acc /= acc[-1]
    return np.interp(s, grid, acc)


# ---------------------------------------------------------------- bras canonique (main droite)
class Piece:
    """Un os du scan dans le repère canonique : sommets (stud), triangles, os du rig qui le porte, coordonnée le long de
    l'os par sommet (0 base, 1 bout : bouts articulaires salis par la texture)."""

    def __init__(self, name, node, bone, verts, tris):
        """Cette méthode permet de décrire un os du scan lorsqu'on construit le bras canonique."""
        self.name, self.node, self.bone = name, node, bone
        self.verts, self.tris = verts, tris
        self.axis = None  # axe de l'os (os longs) ; None : carpe
        self.head = None  # articulation de base sur l'axe (os longs)
        self.bone_t = None
        self.scan_len = 0.0  # étendue le long de l'axe dans le scan (stud, avant allongement)


class ScanArm:
    """Bras droit canonique tiré du scan : os (pièces), articulations du rig (tête et queue de chaque os), mesures ;
    `spectre` False : le scan seulement mis à l'échelle (référence des planches, même pose)."""

    def __init__(self, forearm_len, spectre=True, cut=None):
        """Cette méthode permet de construire le bras canonique (écartements, repère, allongement de spectre, coupe de
        l'avant-bras à `cut` stud du poignet, ou au point de l'itération 4) lorsqu'on prépare les mains de la Mort."""
        bones, marks = read_glb()
        offsets = page_offsets()
        self.spectre = spectre
        self.marks = marks
        fingers = marks["fingers"]

        def at(p, node):
            """Cette méthode permet de donner un repère du scan porté par l'os `node` (écartements compris, mm)."""
            return np.array(p) + offset_of(offsets, node)

        wrist = at(marks["wrist"]["p"], "hand")
        joints_mm = {"wrist": wrist, "elbow": np.array(marks["elbow"]["p"])}
        joints_mm["Thumb1"] = at(fingers["1"]["cmc"], "hand")
        joints_mm["Thumb2"] = at(fingers["1"]["pivots"][0], "mc1")
        joints_mm["Thumb3"] = at(fingers["1"]["pivots"][1], "pp1")
        for d in FINGERS:
            f = fingers[str(RAY[d])]
            n = RAY[d]
            joints_mm[f"{d}1"] = at(f["pivots"][0], f"mc{n}")
            joints_mm[f"{d}2"] = at(f["pivots"][1], f"pp{n}")
            joints_mm[f"{d}3"] = at(f["pivots"][2], f"mp{n}")
        # repère : Y vers la jointure du majeur, Z côté dos (opposé à la normale palmaire du scan), X côté auriculaire
        y = joints_mm["Middle1"] - wrist
        y /= np.linalg.norm(y)
        z = -np.array(marks["palm"], dtype=float)
        z -= y * z.dot(y)
        z /= np.linalg.norm(z)
        x = np.cross(y, z)
        if x.dot(joints_mm["Pinky1"] - joints_mm["Index1"]) < 0:
            raise RuntimeError("repère de la main du scan : X n'est pas du côté de l'auriculaire")
        rot = np.array([x, y, z])
        # échelle et place : moindres carrés sur les articulations de la paume de l'itération 4 (q * s + t = cible)
        names = list(ITER4_JOINTS)
        q = np.array([rot @ (joints_mm[n] - wrist) for n in names])
        tgt = np.array([ITER4_JOINTS[n] for n in names])
        qc, tc = q - q.mean(0), tgt - tgt.mean(0)
        self.scale = float((qc * tc).sum() / (qc * qc).sum())  # stud par mm
        trans = tgt.mean(0) - self.scale * q.mean(0)
        self.fit_error = float(np.linalg.norm(q * self.scale + trans - tgt, axis=1).max())
        # le poignet du scan (centre de la tête du capitatum) devient l'origine : la coupe de l'avant-bras de
        # l'itération 4 est ramenée dans ce repère
        self.wrist_shift = Vector(tuple(trans))
        cut_point = Vector(ITER4_FOREARM_CUT) - self.wrist_shift
        s = self.scale

        def canon(p):
            """Cette méthode permet de passer un point du scan (mm) dans le repère canonique (stud, poignet à 0)."""
            return (np.asarray(p) - wrist) @ rot.T * s

        self._canon = canon
        self.joints = {k: Vector(tuple(canon(v))) for k, v in joints_mm.items()}
        self.dirs = {}
        for d in DIGITS:
            f = fingers[str(RAY[d])]
            self.dirs[d] = [Vector(tuple(rot @ np.array(v))).normalized() for v in f["dirs"]]
        # axes de flexion du pouce mesurés sur le scan (comme la page de référence) : la normale palmaire rendue
        # perpendiculaire à l'os ; le pouce, tourné d'un quart de tour, plie dans le plan de la paume vers l'auriculaire
        palm = Vector(tuple(rot @ np.array(marks["palm"], dtype=float))).normalized()
        self.thumb_axes = {}
        for name, k in (("Thumb2", 1), ("Thumb3", 2)):
            dv = self.dirs["Thumb"][k]
            self.thumb_axes[name] = (palm - dv * palm.dot(dv)).normalized()
        self.pieces = {}
        for name, node in CARPALS.items():
            self._piece(name, node, "Hand", bones, offsets)
        for d in FINGERS:
            self._piece(f"{d}0", f"mc{RAY[d]}", "Hand", bones, offsets)
        for d in DIGITS:
            for k, node in enumerate(_nodes(d)[1:] if d != "Thumb" else _nodes(d), start=1):
                self._piece(f"{d}{k}", node, f"{d}{k}", bones, offsets)
        # #110 : le radius a son os (pronation : il tourne autour du cubitus et emporte la main), le cubitus reste sur
        # l'avant-bras (flexion du coude)
        for name, node, bone in (("Radius", "radius", "Radius"), ("Ulna", "ulna", "Forearm")):
            self._piece(name, node, bone, bones, offsets)
        self._long_axes()
        self.lengths = {}  # os -> (longueur du scan à l'échelle, longueur de la Mort) d'articulation à articulation
        self._stretch_digits()
        self._forearm(forearm_len, cut_point, cut)

    # ------------------------------------------------------------ pièces
    def _piece(self, name, node, bone, bones, offsets):
        """Cette méthode permet de passer un os du scan (écarté de son parent) dans le repère canonique."""
        v, t = bones[node]
        verts = self._canon(v + offset_of(offsets, node))
        self.pieces[name] = Piece(name, node, bone, verts, t.copy())

    def _long_axes(self):
        """Cette méthode permet de donner à chaque os long son articulation de base et son axe (vers l'articulation de
        l'os suivant ; pour la phalange distale, la direction mesurée sur le scan ; pour un métacarpien, de son
        extrémité proximale à la tête)."""
        j = self.joints
        for d in DIGITS:
            ks = (1, 2, 3)
            for k in ks:
                pc = self.pieces[f"{d}{k}"]
                pc.head = j[f"{d}{k}"].copy()
                if k < 3:
                    pc.axis = (j[f"{d}{k + 1}"] - pc.head).normalized()
                else:
                    pc.axis = self.dirs[d][-1]
            if d != "Thumb":
                pc = self.pieces[f"{d}0"]
                pc.axis = self.dirs[d][0]
                s = (pc.verts - np.array(j[f"{d}1"])) @ np.array(pc.axis)
                pc.head = j[f"{d}1"] + pc.axis * float(s.min())
        for pc in self.pieces.values():
            if pc.axis is not None:
                s = (pc.verts - np.array(pc.head)) @ np.array(pc.axis)
                pc.scan_len = float(s.max() - s.min())

    def _extent(self, pc):
        """Cette méthode permet de donner l'étendue (début, bout) d'un os long le long de son axe, depuis sa base."""
        s = (pc.verts - np.array(pc.head)) @ np.array(pc.axis)
        return float(s.min()), float(s.max())

    def _stretch(self, pc, extra, head_part):
        """Cette méthode permet d'allonger le fût d'un os long de `extra` (stud) le long de son axe, base fixe, bout
        déplacé d'autant (bouts articulaires rigides)."""
        ax = np.array(pc.axis)
        s = (pc.verts - np.array(pc.head)) @ ax
        if extra > 1e-9:
            pc.verts = pc.verts + np.outer(shaft_ramp(s, s.min(), s.max(), head_part) * extra, ax)

    def _stretch_digits(self):
        """Cette méthode permet d'allonger les phalanges jusqu'aux longueurs de l'itération 4 (jamais raccourcies), la
        phalange distale au rapport distale / moyenne du scan ; chaque allongement déplace la suite du doigt."""
        j = self.joints
        self.tips = {}
        for d in DIGITS:
            shift = Vector()
            mid_ext = None
            scan_mid = None
            for k in (1, 2, 3):
                name = f"{d}{k}"
                pc = self.pieces[name]
                pc.verts = pc.verts + np.array(shift)
                pc.head = pc.head + shift
                j[name] = pc.head.copy()
                lo, hi = self._extent(pc)
                if k < 3:
                    nxt = j[f"{d}{k + 1}"] + shift
                    length = (nxt - pc.head).length
                    want = ITER4_LEN.get(name, length) if self.spectre else length
                    extra = max(0.0, want - length)
                    self.lengths[name] = (round(length, 4), round(length + extra, 4))
                    self._stretch(pc, extra, STRETCH_HEAD)
                    shift = shift + pc.axis * extra
                    if k == 2 or d == "Thumb":
                        scan_mid, mid_ext = hi - lo, hi - lo + extra
                else:
                    # phalange distale : même rapport distale / moyenne (d'un bout à l'autre de l'os) que le scan
                    ext = hi - lo
                    extra = mid_ext * ext / scan_mid - ext
                    self.lengths[name] = (round(ext, 4), round(ext + extra, 4))
                    self._stretch(pc, extra, STRETCH_HEAD_DISTAL)
                    self.tips[d] = {"ref_ratio": round(ext / scan_mid, 3)}
        # pouce : Thumb1 est son métacarpien, Thumb2 sa phalange proximale (la « moyenne » du rapport), Thumb3 la distale
        for d in FINGERS:
            pc = self.pieces[f"{d}0"]
            self.lengths[f"{d}0"] = (round((j[f"{d}1"] - pc.head).length, 4),) * 2

    def _forearm(self, forearm_len, cut_point, cut=None):
        """Cette méthode permet de placer le radius et le cubitus : extrémité du poignet à l'échelle de la main, fût
        étiré pour que le coude tombe à `forearm_len`, puis coupés là où la manche les cache (coupe de l'itération 4)."""
        j = self.joints
        # axe de l'avant-bras : du poignet au milieu des fûts du radius et du cubitus (de 30 à 70 % de la longueur), pas
        # vers la trochlée de l'humérus : les deux os restent centrés sur l'avant-bras de la posture (vers le coude, ils
        # passaient jusqu'à 0,08 stud au-dessus de ceux de l'itération 4 et entraient dans le champ du viewmodel, mesuré)
        ax0 = (j["elbow"] - j["wrist"]).normalized()
        elbow = (j["elbow"] - j["wrist"]).length
        both = np.vstack([self.pieces["Radius"].verts, self.pieces["Ulna"].verts])
        s0 = both @ np.array(ax0)
        mid = both[(s0 > 0.3 * elbow) & (s0 < 0.7 * elbow)].mean(0)
        ax = Vector(tuple(mid)).normalized()
        self.forearm_axis = ax
        self.forearm_tilt = math.degrees(ax.angle(ax0))
        elbow = (j["elbow"] - j["wrist"]).dot(ax)
        near = FOREARM_NEAR_MM * self.scale
        extra = (forearm_len - elbow) if self.spectre else 0.0
        self.forearm_cut = float(cut_point.dot(ax)) if cut is None else cut
        for name in ("Radius", "Ulna"):
            pc = self.pieces[name]
            pc.axis, pc.head = ax, j["wrist"].copy()
            s = pc.verts @ np.array(ax)
            if extra > 0:
                pc.verts = pc.verts + np.outer(ramp_between(s, near, elbow) * extra, np.array(ax))
            pc.scan_len = float(s.max() - s.min())
        self.lengths["Forearm"] = (round(elbow, 4), round(elbow + extra, 4))
        self.pronation = self._pronation_axis()

    def _pronation_axis(self):
        """Cette méthode permet de placer l'axe de pronation (#110) lorsque le radius doit tourner autour du cubitus :
        du centre de la tête du radius (au coude, après allongement) au centre de la tête du cubitus (au poignet),
        comme l'axe anatomique ; renvoie (tête du radius, tête du cubitus)."""
        ax = np.array(self.forearm_axis)
        rad = self.pieces["Radius"].verts
        s = rad @ ax
        head_r = rad[s > s.max() - PRONATION_HEAD * self.scale].mean(0)
        uln = self.pieces["Ulna"].verts
        s = uln @ ax
        lo = s.min()
        head_u = uln[(s > lo + PRONATION_STYLOID * self.scale) & (s < lo + PRONATION_HEAD * self.scale)].mean(0)
        return Vector(tuple(head_r)), Vector(tuple(head_u))

    # ------------------------------------------------------------ coordonnée le long de l'os
    def bone_t(self, pc, verts):
        """Cette méthode permet de donner, pour les sommets d'une pièce, la coordonnée le long de l'os (0 base, 1 bout ;
        carpe 0,5 ; radius et cubitus 0 au poignet, 0,5 dès le fût)."""
        if pc.axis is None:
            return np.full(len(verts), 0.5)
        s = (verts - np.array(pc.head)) @ np.array(pc.axis)
        if pc.bone in FOREARM_BONES:
            return np.clip((s - s.min()) / (2 * FOREARM_NEAR_MM * self.scale), 0.0, 0.5)
        return np.clip((s - s.min()) / max(s.max() - s.min(), 1e-9), 0.0, 1.0)


# ---------------------------------------------------------------- maillage (bpy) : coupe, décimation
def _bpy_mesh(name, verts, tris):
    """Cette méthode permet de créer un objet Blender temporaire d'un os (pour la coupe et la décimation)."""
    import bpy

    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], [tuple(int(i) for i in t) for t in tris])
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def _read_mesh(ob, evaluated=True):
    """Cette méthode permet de relire les sommets et triangles d'un objet (modificateurs appliqués), puis de le
    supprimer."""
    import bpy

    deps = bpy.context.evaluated_depsgraph_get()
    src = ob.evaluated_get(deps) if evaluated else ob
    me = src.to_mesh()
    me.calc_loop_triangles()
    verts = np.array([tuple(v.co) for v in me.vertices])
    tris = np.array([tuple(t.vertices) for t in me.loop_triangles], dtype=np.int64)
    src.to_mesh_clear()
    data = ob.data
    bpy.data.objects.remove(ob, do_unlink=True)
    bpy.data.meshes.remove(data)
    return verts, tris


def cut_forearm(verts, tris, axis, dist):
    """Cette méthode permet de couper un os de l'avant-bras au plan perpendiculaire à l'avant-bras à `dist` du
    poignet (stud) et de boucher la coupe (dans la manche)."""
    import bmesh

    ob = _bpy_mesh("cut", verts, tris)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    res = bmesh.ops.bisect_plane(bm, geom=geom, plane_co=tuple(Vector(axis) * dist), plane_no=tuple(axis),
                                 clear_outer=True)
    cut_edges = [e for e in res["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]
    if cut_edges:
        bmesh.ops.holes_fill(bm, edges=cut_edges, sides=0)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(ob.data)
    bm.free()
    return _read_mesh(ob, evaluated=False)


def decimate(verts, tris, target):
    """Cette méthode permet de réduire un os à environ `target` triangles (effondrement d'arêtes, forme gardée)."""
    if len(tris) <= target:
        return verts, tris
    ob = _bpy_mesh("dec", verts, tris)
    mod = ob.modifiers.new("Decimate", "DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = target / len(tris)
    mod.use_collapse_triangulate = True
    verts, tris = _read_mesh(ob)
    return clean(verts, tris)


def clean(verts, tris, dist=DEGENERATE):
    """Cette méthode permet de retirer les triangles dégénérés (aiguilles laissées par la décimation, dont la normale
    ne veut rien dire) en effondrant leurs arêtes trop courtes ou en les dissolvant."""
    import bmesh

    ob = _bpy_mesh("clean", verts, tris)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.dissolve_degenerate(bm, dist=dist, edges=bm.edges[:])
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(ob.data)
    bm.free()
    return _read_mesh(ob, evaluated=False)


def tris_budget(name):
    """Cette méthode permet de donner le budget de triangles d'un os d'une main (TRIS)."""
    if name in CARPALS:
        return TRIS.get(name, TRIS["carpal"])
    if name in ("Radius", "Ulna"):
        return TRIS[name]
    d, k = name[:-1], int(name[-1])
    if k == 0:
        return TRIS["mc"]
    if d == "Thumb":
        return (TRIS["mc1"], TRIS["pp"], TRIS["dp"])[k - 1]
    return (TRIS["pp"], TRIS["mp"], TRIS["dp"])[k - 1]


# bras canoniques déjà construits (clé : longueur d'avant-bras, spectre) : pièces pleine résolution et jouables
_CACHE = {}


def build_arm(forearm_len, spectre=True, cut=None):
    """Cette méthode permet de construire (une fois) le bras canonique droit : pièces pleine résolution (version
    détaillée de la cuisson) et décimées (version jouable), avant-bras coupé dans la manche."""
    key = (round(forearm_len, 6), spectre, None if cut is None else round(cut, 6))
    if key in _CACHE:
        return _CACHE[key]
    arm = ScanArm(forearm_len, spectre, cut)
    full, low = {}, {}
    for name, pc in arm.pieces.items():
        v, t = pc.verts, pc.tris
        if pc.bone in FOREARM_BONES:
            v, t = cut_forearm(v, t, arm.forearm_axis, arm.forearm_cut)
        full[name] = (v, t)
        low[name] = decimate(v, t, tris_budget(name))
    _CACHE[key] = (arm, full, low)
    return _CACHE[key]


def wrist_shift():
    """Cette méthode permet de donner la place du poignet du scan (centre de la tête du capitatum) dans le repère
    canonique de l'itération 4 (main droite, stud) : environ 0,085 stud vers les jointures ; le poignet du rig s'y
    place pour que la main reste où elle était."""
    return ScanArm(1.0, False).wrist_shift.copy()


ORDER = tuple(CARPALS) + tuple(f"{d}0" for d in FINGERS) + tuple(f"{d}{k}" for d in DIGITS for k in (1, 2, 3)) + (
    "Radius", "Ulna")


class Skeleton:
    """Os d'une main canonique (côté `side`), maillés : maillage réuni (sommets, faces, poids, coordonnée le long de
    l'os), pages de sommets par os, mesures des phalanges distales."""

    def __init__(self, side, forearm_len, spectre=True, detailed=False, cut=None):
        """Cette méthode permet de réunir les os de la main de ce côté (la gauche en miroir) lorsqu'on livre la main en
        squelette nu ; `detailed` : la version pleine résolution (cuisson)."""
        arm, full, low = build_arm(forearm_len, spectre, cut)
        self.arm, self.side = arm, side
        src = full if detailed else low
        mirror = np.array([side, 1.0, 1.0])
        verts, faces, weights, bone_t, owner = [], [], [], [], []
        self.ranges = {}
        for name in ORDER:
            pc = arm.pieces[name]
            v, t = src[name]
            base = len(verts)
            bt = arm.bone_t(pc, v)
            vm = v * mirror
            verts += [Vector(tuple(p)) for p in vm]
            tri = t + base
            faces += [list(f) for f in (tri if side > 0 else tri[:, ::-1])]
            weights += [{pc.bone: 1.0}] * len(v)
            bone_t += [float(x) for x in bt]
            owner += [name] * len(v)
            self.ranges[name] = (base, len(verts))
        self.verts, self.faces, self.weights = verts, faces, weights
        self.bone_t, self.owner = bone_t, owner
        self.tips = self._tips(full)
        self.extent = {}
        for d in DIGITS:
            for k in (1, 2, 3):
                pc = arm.pieces[f"{d}{k}"]
                s = (src[f"{d}{k}"][0] - np.array(pc.head)) @ np.array(pc.axis)
                self.extent[f"{d}{k}"] = (float(s.min()), float(s.max()))

    def _tips(self, src):
        """Cette méthode permet de mesurer chaque phalange distale : longueur d'un bout à l'autre, celle de la phalange
        moyenne (proximale pour le pouce), rapport et rapport du scan, largeur de la houppe et du fût, bout le long de
        l'os depuis l'articulation."""
        out = {}
        for d in DIGITS:
            pc = self.arm.pieces[f"{d}3"]
            mid = self.arm.pieces[f"{d}2"]
            ax, head = np.array(pc.axis), np.array(pc.head)
            v = src[f"{d}3"][0]
            s = (v - head) @ ax
            lo, hi = s.min(), s.max()
            sm = (src[f"{d}2"][0] - np.array(mid.head)) @ np.array(mid.axis)
            perp = (v - head) - np.outer(s, ax)
            widths = []
            for b in range(10):
                sel = (s >= lo + (hi - lo) * b / 10) & (s <= lo + (hi - lo) * (b + 1) / 10)
                if sel.any():
                    c = perp[sel].mean(0)
                    widths.append(2 * float(np.linalg.norm(perp[sel] - c, axis=1).max()))
                else:
                    widths.append(0.0)
            info = dict(self.arm.tips[d])
            info.update({"length": round(float(hi - lo), 4), "middle": round(float(sm.max() - sm.min()), 4),
                         "tuft": round(max(widths[7:]), 4), "waist": round(min(widths[3:6]), 4),
                         "end": round(float(hi), 4)})
            info["ratio"] = round(info["length"] / info["middle"], 3)
            out[d] = info
        return out

    def tip_ids(self, d):
        """Cette méthode permet de lister les sommets de la houppe d'un doigt (dernier quart de sa phalange distale)
        lorsqu'on contrôle le bout du doigt sur le manche."""
        lo, hi = self.ranges[f"{d}3"]
        return [i for i in range(lo, hi) if self.bone_t[i] >= 0.75]
