"""Os de la main et de l'avant-bras de la Mort (#115) : un squelette nu, livré tel quel dans la pièce `Hands`.

Itération 3 (décision de l'utilisateur) : plus de peau ni de chair, les mains et les avant-bras sont des os à nu.
Chaque os est un maillage fermé, à nous (aucun maillage de la référence n'est repris) :
- os longs (métacarpiens, phalanges, métacarpien du pouce) : section balayée le long de l'os, d'après la table de
  proportions `bone_profiles.json` (mesurée sur la référence anatomique BodyParts3D par
  tools/blender/measure_bone_ref.py : sections de chaque os long à 11 stations) ; fût en D (dos rond, face palmaire
  aplatie), tête articulaire en dôme centré sur l'articulation du rig, base en cuvette peu profonde posée juste
  au-delà de la tête du parent (interstice JOINT_GAP : l'os tourne autour de l'articulation sans entrer dans son
  voisin) ;
- phalange distale prolongée en griffe osseuse : la houppe s'effile en pointe recourbée vers la paume, carénée sur le
  dessus, longue de CLAW_FREE_LEN au-delà du bout du doigt d'avant ;
- carpe : huit petits os distincts (ellipsoïdes de la référence passés par l'affine ajustée) ;
- radius et cubitus avec leurs styloïdes, de leur bout au poignet jusqu'à la manche.
Chaque os est pondéré à 100 % sur l'os du rig qui le porte (déformation rigide par segment).

Unités : stud, repère canonique de hand.py (poignet à l'origine, Y vers les doigts, Z côté dos ; X côté auriculaire
pour la main droite, miroir pour la gauche).
"""

import json
import math
import os
import random

import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
PROFILES = os.path.join(HERE, "bone_profiles.json")

FINGERS = ("Index", "Middle", "Ring", "Pinky")
DIGITS = ("Thumb",) + FINGERS
# métacarpien MakeHuman (metacarpal<k>) de chaque doigt long
MH_METACARPAL = {"Index": 1, "Middle": 2, "Ring": 3, "Pinky": 4}
# os du carpe (référence), tous portés par l'os de la main du rig
CARPALS = ("Scaphoid", "Lunate", "Triquetral", "Pisiform", "Trapezium", "Trapezoid", "Capitate", "Hamate")

# épaisseur des os par rapport à la référence mise à l'échelle de la paume : la Mort est plus grêle qu'un humain
BONE_GIRTH = 0.95
# part de l'articulation à la pointe occupée par l'os de la phalange distale dans la référence posée (planches)
DISTAL_BONE = 0.86
# os du carpe : taille gardée (1 : la référence ; ils se touchent sans se fondre, interstices lisibles)
CARPAL_PAD = 1.0
# avant-bras : radius et cubitus à l'échelle de la paume sur les 60 premiers millimètres (poignet), puis étirés
# jusqu'au coude ; un peu plus grêles que les os de la main
FOREARM_NEAR_MM = 60.0
FOREARM_GIRTH = 0.8

# maillage : sommets autour d'un os long, du radius et du cubitus, d'un os du carpe ; anneaux du fût
SEGS = 8
FOREARM_SEGS = 10
CARPAL_SEGS, CARPAL_ROWS = 8, 5
BODY_RINGS = 9
FOREARM_RINGS = 18
# interstice entre deux os d'un doigt (stud) et profondeur de la cuvette de la base (part de son demi-axe dorsal)
JOINT_GAP = 0.003
BASE_DOME = 0.35
# départ des métacarpiens au-delà de leur articulation MakeHuman (stud) : un jour entre eux et le carpe
METACARPAL_GAP = 0.004
# fût en D : face palmaire aplatie (part du demi-axe dorsal gardée côté paume, au milieu de l'os)
PALMAR_FLAT = 0.72
# os du carpe un peu bosselés (écart relatif au rayon, graine fixe) : des cailloux lisses se lisaient comme des perles
CARPAL_LUMPS = 0.08

# Griffe osseuse (phalange distale) : fût de la phalange jusqu'à CLAW_START de sa longueur, puis houppe élargie de
# CLAW_TUFT, effilée jusqu'à la pointe (CLAW_TIP_WIDTH de la largeur de la houppe), recourbée vers la paume (chute de
# CLAW_CURL fois la longueur libre, de plus en plus vers la pointe), carénée sur le dessus (CLAW_KEEL)
CLAW_START = 0.62
CLAW_RINGS = 9
CLAW_TUFT = 1.12
CLAW_TIP_WIDTH = 0.08
CLAW_CURL = 1.1
CLAW_CURL_POW = 1.7
CLAW_TAPER_POW = 1.2
CLAW_KEEL = 0.35
# une griffe plus courte que CLAW_BROKEN (stud) est cassée : elle garde sa largeur et finit net, ébréchée
CLAW_BROKEN = 0.05
# partie libre au-delà du bout du doigt d'avant (stud) et ébréchure du bout (amplitude, stud), par côté et par doigt
# (même ordre que les griffes de corne de l'itération 2) ; l'annulaire droit et l'index gauche cassés court
CLAW_FREE_LEN = {
    1: {"Thumb": (0.095, 0.0015), "Index": (0.11, 0.0015), "Middle": (0.116, 0.0015), "Ring": (0.035, 0.008),
        "Pinky": (0.09, 0.0015)},
    -1: {"Thumb": (0.1, 0.0015), "Index": (0.04, 0.008), "Middle": (0.116, 0.0015), "Ring": (0.11, 0.0015),
         "Pinky": (0.092, 0.0015)},
}


def load_profiles():
    """Cette méthode permet de lire la table de proportions mesurée sur la référence anatomique."""
    with open(PROFILES, encoding="utf-8") as f:
        return json.load(f)


def _ortho(ax, ref):
    """Cette méthode permet de donner la direction `ref` rendue perpendiculaire à `ax` (normée)."""
    v = ref - ax * ref.dot(ax)
    return v.normalized()


def _interp(stations, t):
    """Cette méthode permet d'interpoler une section (décalages et demi-largeurs) à la position t d'un os."""
    if t <= stations[0][0]:
        return stations[0][1:]
    for a, b in zip(stations, stations[1:]):
        if t <= b[0]:
            k = (t - a[0]) / (b[0] - a[0])
            return [x + (y - x) * k for x, y in zip(a[1:], b[1:])]
    return stations[-1][1:]


def _smooth(e0, e1, x):
    """Cette méthode permet de donner un passage doux de 0 à 1 entre e0 et e1."""
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def section(c, lat, dor, rl, rd, segs, flat=1.0, keel=0.0):
    """Cette méthode permet de dessiner une section d'os autour de `c` : ellipse de demi-axes `rl` (côté) et `rd`
    (dos), face palmaire aplatie par `flat`, dessus caréné par `keel` (griffe) ; sommets dans le sens direct autour
    de l'axe lat x dor."""
    ring = []
    for i in range(segs):
        th = 2 * math.pi * i / segs
        x, y = math.cos(th), math.sin(th)
        ry = rd * (1 + keel * y ** 3) if y >= 0 else rd * flat
        ring.append(c + lat * (rl * x * (1 - 0.25 * keel * max(0.0, y))) + dor * (ry * y))
    return ring


class Piece:
    """Un os maillé : anneaux du fût (sommets), bouchons, os du rig qui le porte, coordonnée le long de l'os par
    anneau (0 base, 1 bout) et part de griffe par anneau."""

    def __init__(self, name, bone, rings, ts, claw=None, start=None, end=None):
        """Cette méthode permet de décrire un os maillé lorsqu'on construit le squelette."""
        self.name, self.bone, self.rings, self.ts = name, bone, rings, ts
        self.claw = claw or [0.0] * len(rings)
        self.start, self.end = start, end  # sommets des bouchons (None : centre de l'anneau extrême)


class Skeleton:
    """Os d'une main canonique, maillés : pièces (une par os), puis maillage réuni (sommets, faces, poids)."""

    def __init__(self, hand, forearm_end):
        """Cette méthode permet de construire les os d'une main canonique (après l'allongement des os de hand.py)
        lorsqu'on livre la main en squelette nu ; `forearm_end` : longueur de l'avant-bras gardée (stud)."""
        self.hand = hand
        self.side = hand.side
        self.prof = load_profiles()
        self.scale = 0.4 / self.prof["palm_mm"]  # stud par mm (paume de hand.PALM_LEN)
        self.affine = self._fit_affine()
        self.wrist_centre = self._map([0.0, 0.0, 0.0])
        self.forearm_end = forearm_end
        self.pieces = []
        self.head_cap = {}  # os -> rayon du dôme de sa tête (au-delà de l'articulation de son enfant)
        self.claws = {}
        for d in FINGERS:
            self._metacarpal(d)
        for d in DIGITS:
            for k in (1, 2, 3):
                self._phalanx(d, k)
        self._carpus()
        self._forearm()
        self._weld()

    # ------------------------------------------------------------ placement
    def _fit_affine(self):
        """Cette méthode permet d'ajuster la transformation affine qui envoie la main de référence (mm) sur la main
        MakeHuman canonique : poignet, bases et têtes des métacarpiens (moindres carrés)."""
        j = self.hand.j
        src, dst = [[0.0, 0.0, 0.0]], [[0.0, 0.0, 0.0]]
        for d in FINGERS:
            m = MH_METACARPAL[d]
            ref = self.prof["long"][f"{d}0"]
            src += [ref["base"], ref["head"]]
            dst += [list(j(f"metacarpal{m}.head")), list(j(f"metacarpal{m}.tail"))]
        ref = self.prof["long"]["Thumb1"]
        src += [ref["base"], ref["head"]]
        dst += [list(j("finger1-1.head")), list(j("finger1-1.tail"))]
        a = np.hstack([np.array(src), np.ones((len(src), 1))])
        m, *_ = np.linalg.lstsq(a, np.array(dst), rcond=None)
        self.fit_error = float(np.abs(a @ m - np.array(dst)).max())
        return m  # 4 x 3 : [x y z 1] @ m

    def _map(self, p):
        """Cette méthode permet de passer un point de la référence (mm) dans la main canonique (affine ajustée)."""
        return Vector(tuple(np.array(list(p) + [1.0]) @ self.affine))

    def _lin(self, v):
        """Cette méthode permet de passer une direction de la référence (mm) dans la main canonique."""
        return Vector(tuple(np.array(list(v)) @ self.affine[:3]))

    # ------------------------------------------------------------ os longs
    def _long(self, name, bone, head, pivot, ref, parent_cap, start_gap=None):
        """Cette méthode permet de mailler un os long de `head` (son articulation de base) à `pivot` (articulation de
        son enfant) : fût d'après les sections de la table, base en cuvette au-delà du dôme du parent, tête en dôme
        centré sur `pivot` ; renvoie (pièce, repère de l'os, section au bout) pour une griffe éventuelle."""
        ax = (pivot - head).normalized()
        length = (pivot - head).length
        dor = _ortho(ax, Vector((0, 0, 1)))
        lat = ax.cross(dor)
        pin = lat * self.side  # côté auriculaire (décalage cx de la table)
        s = self.scale * BONE_GIRTH
        st = ref["stations"]
        _cx, _cz, _hw, hd0 = _interp(st, 0.0)
        a0 = start_gap if start_gap is not None else parent_cap + JOINT_GAP + BASE_DOME * hd0 * s
        rings, ts, secs = [], [], []
        for i in range(BODY_RINGS):
            u = i / (BODY_RINGS - 1)
            t = 0.03 + 0.94 * u
            cx, cz, hw, hd = _interp(st, t)
            a = a0 + (length - a0) * u
            c = head + ax * a + pin * (cx * s) + dor * (cz * s)
            # face palmaire aplatie au milieu du fût, ronde aux bouts (surfaces articulaires)
            flat = 1 - (1 - PALMAR_FLAT) * _smooth(0.1, 0.35, u) * _smooth(0.92, 0.7, u)
            secs.append((c, hw * s, hd * s, flat, a))
            rings.append(section(c, lat, dor, hw * s, hd * s, SEGS, flat))
            ts.append(u)
        return rings, ts, secs, (ax, dor, lat, length)

    def _caps(self, rings, ts, secs, frame, base=True, head=True):
        """Cette méthode permet d'ajouter les dômes des bouts d'un os long : cuvette basse à la base, tête articulaire
        en demi-sphère centrée sur l'articulation de l'enfant ; renvoie le rayon du dôme de la tête."""
        ax, dor, lat, length = frame
        cap = 0.0
        if head:
            c, rl, rd, _flat, _a = secs[-1]
            cap = rd
            for phi in (math.radians(35), math.radians(65)):
                rings.append(section(c + ax * (cap * math.sin(phi)), lat, dor, rl * math.cos(phi), rd * math.cos(phi),
                                     SEGS))
                ts.append(1.0)
            end = c + ax * cap
        else:
            end = None
        if base:
            c, rl, rd, _flat, _a = secs[0]
            depth = BASE_DOME * rd
            rings.insert(0, section(c - ax * (depth * 0.7), lat, dor, rl * 0.72, rd * 0.72, SEGS))
            ts.insert(0, 0.0)
            start = c - ax * depth
        else:
            start = None
        return cap, start, end

    def _metacarpal(self, d):
        """Cette méthode permet de mailler le métacarpien d'un doigt long (porté par l'os de la main), de sa base
        sur le carpe à l'articulation de la phalange de base."""
        m = MH_METACARPAL[d]
        head = self.hand.j(f"metacarpal{m}.head")
        pivot = self.hand.bones[f"{d}1"].head
        ref = self.prof["long"][f"{d}0"]
        rings, ts, secs, frame = self._long(f"{d}0", "Hand", head, pivot, ref, 0.0, start_gap=METACARPAL_GAP)
        cap, start, end = self._caps(rings, ts, secs, frame)
        self.head_cap[f"{d}0"] = cap
        self.pieces.append(Piece(f"{d}0", "Hand", rings, ts, start=start, end=end))

    def _phalanx(self, d, k):
        """Cette méthode permet de mailler une phalange (ou le métacarpien du pouce, `Thumb1`), la phalange distale
        prolongée en griffe osseuse."""
        b = self.hand.bones[f"{d}{k}"]
        ref = self.prof["long"][f"{d}{k}"]
        if d == "Thumb" and k == 1:
            parent_cap, gap = 0.0, METACARPAL_GAP
        else:
            parent_cap = self.head_cap[f"{d}{k - 1}" if k > 1 else f"{d}0"]
            gap = None
        if k < 3:
            rings, ts, secs, frame = self._long(f"{d}{k}", f"{d}{k}", b.head, b.tail, ref, parent_cap, gap)
            cap, start, end = self._caps(rings, ts, secs, frame)
            self.head_cap[f"{d}{k}"] = cap
            self.pieces.append(Piece(f"{d}{k}", f"{d}{k}", rings, ts, start=start, end=end))
            return
        self._distal(d, b, ref, parent_cap)

    def _distal(self, d, b, ref, parent_cap):
        """Cette méthode permet de mailler la phalange distale en griffe : fût de la phalange jusqu'à CLAW_START de
        sa longueur, houppe élargie, puis pointe osseuse effilée et recourbée vers la paume, au-delà du bout du doigt
        d'avant de la longueur libre du doigt (cassée net pour les griffes courtes)."""
        free, jag = CLAW_FREE_LEN[1 if self.side > 0 else -1][d]
        length = b.length
        pivot = b.head + b.axis * (length * CLAW_START)
        rings, ts, secs, frame = self._long(f"{d}3", f"{d}3", b.head, pivot, ref, parent_cap)
        ax, dor, lat, _l = frame
        # le fût suit la table jusqu'à t = 0,97 ; on n'en garde que les anneaux jusqu'au début de la houppe
        c0, rl0, rd0, _flat, a_start = secs[-1]
        ts[:] = [t * CLAW_START for t in ts]
        claw = [0.0] * len(rings)
        broken = free < CLAW_BROKEN
        ext = length - a_start + free  # du début de la houppe à la pointe, le long de l'os
        rnd = random.Random(f"{self.side}{d}")
        for m in range(1, CLAW_RINGS + 1):
            u = m / CLAW_RINGS
            along = ext * u
            beyond = max(0.0, along - (length - a_start)) / max(free, 1e-6)  # part de la longueur libre
            c = c0 + ax * along - dor * (CLAW_CURL * free * beyond ** CLAW_CURL_POW)
            tuft = 1 + (CLAW_TUFT - 1) * math.sin(math.pi * min(1.0, along / (length - a_start + 1e-6)) * 0.5) * (
                1 - _smooth(0.0, 0.5, beyond))
            if broken:
                narrow = 1 - 0.3 * u ** 1.6
            else:
                narrow = 1 - (1 - CLAW_TIP_WIDTH) * _smooth(0.0, 1.0, beyond) ** CLAW_TAPER_POW
            # direction locale de la griffe (le dôme se recourbe) : la section suit la tangente
            nxt = c0 + ax * (along + 1e-3) - dor * (CLAW_CURL * free * (
                max(0.0, along + 1e-3 - (length - a_start)) / max(free, 1e-6)) ** CLAW_CURL_POW)
            tan = (nxt - c).normalized()
            dd = _ortho(tan, dor)
            ll = tan.cross(dd)
            keel = CLAW_KEEL * _smooth(0.0, 0.4, beyond)
            ring = section(c, ll, dd, rl0 * tuft * narrow, rd0 * tuft * narrow, SEGS, PALMAR_FLAT, keel)
            if m == CLAW_RINGS and broken:  # bout cassé : chaque sommet du bord recule d'une quantité irrégulière
                ring = [q - tan * (jag * rnd.random()) for q in ring]
            rings.append(ring)
            ts.append(CLAW_START + (1 - CLAW_START) * u)
            claw.append(beyond)
        # pointe : un sommet un peu au-delà du dernier anneau (griffe effilée) ; cassée, le bout reste plat
        end = None if broken else sum(rings[-1], Vector()) / SEGS + tan * 0.004
        _cap, start, _end = self._caps(rings, ts, secs, frame, head=False)
        claw.insert(0, 0.0)
        piece = Piece(f"{d}3", f"{d}3", rings, ts, claw=claw, start=start, end=end)
        self.pieces.append(piece)
        w = (rl0 * CLAW_TUFT) * 2
        self.claws[d] = {"free": free, "width": round(w, 4), "distal": round(length, 3), "piece": piece,
                         "end": length}

    # ------------------------------------------------------------ carpe et avant-bras
    def _carpus(self):
        """Cette méthode permet de mailler les huit os du carpe (ellipsoïdes de la référence passés par l'affine),
        un peu bosselés (graine fixe)."""
        for name in CARPALS:
            c = self.prof["carpals"][name]
            vecs = [self._lin([a * c["r"][i] * BONE_GIRTH * CARPAL_PAD for a in c["axes"][i]]) for i in range(3)]
            a0 = vecs[0].normalized()
            a1 = _ortho(a0, vecs[1])
            a2 = a0.cross(a1)
            radii = (vecs[0].length, vecs[1].length, abs(vecs[2].dot(a2)) or vecs[2].length)
            centre = self._map(c["c"])
            rnd = random.Random(f"{self.side}{name}")
            rings, ts = [], []
            for j in range(1, CARPAL_ROWS + 1):
                ph = math.pi * j / (CARPAL_ROWS + 1)
                ring = []
                for i in range(CARPAL_SEGS):
                    th = 2 * math.pi * i / CARPAL_SEGS
                    k = 1 + CARPAL_LUMPS * (rnd.random() - 0.5) * 2
                    ring.append(centre + (a0 * (radii[0] * math.cos(ph)) + a1 * (radii[1] * math.sin(ph) * math.cos(th))
                                          + a2 * (radii[2] * math.sin(ph) * math.sin(th))) * k)
                rings.append(ring)
                ts.append(0.5)
            # les anneaux vont du côté +a0 au côté -a0 : bouchons dans le même ordre
            self.pieces.append(Piece(name, "Hand", rings, ts, start=centre + a0 * radii[0],
                                     end=centre - a0 * radii[0]))

    def _forearm(self):
        """Cette méthode permet de mailler le radius et le cubitus le long de l'avant-bras : extrémités du poignet à
        l'échelle de la paume (styloïdes comprises), diaphyses étirées vers le coude, coupées où la manche les cache."""
        fore = self.hand.bones["Forearm"]
        ax = fore.axis  # poignet -> coude
        origin = self.wrist_centre
        fa = self.prof["forearm"]
        fax = Vector(fa["axis"])
        z = Vector((0, 0, 1))
        dor_ref = _ortho(fax, z)
        pin_ref = dor_ref.cross(fax)
        near = FOREARM_NEAR_MM * self.scale
        lat_dir = _ortho(ax, self._lin(pin_ref))
        dor_dir = ax.cross(lat_dir).normalized()
        if dor_dir.dot(z) < 0:
            dor_dir = -dor_dir
        lat = dor_dir.cross(ax).normalized()
        for name in ("Radius", "Ulna"):
            st = fa[name]
            ref_len = fa[name + "_len"]
            stretch = (fore.length - near) / max((ref_len - FOREARM_NEAR_MM) * self.scale, 1e-6)

            def along(dmm, stretch=stretch):
                """Cette méthode permet de donner la distance au poignet (stud) d'une station de la référence (mm)."""
                return dmm * self.scale if dmm <= FOREARM_NEAR_MM else near + (dmm - FOREARM_NEAR_MM) * self.scale * stretch

            def unalong(dist, stretch=stretch):
                """Cette méthode permet de retrouver la station de la référence (mm) à une distance au poignet."""
                return dist / self.scale if dist <= near else FOREARM_NEAR_MM + (dist - near) / (self.scale * stretch)

            dmm0, dmm1 = st[0][0], min(st[-1][0], unalong(self.forearm_end))
            rings, ts = [], []
            for i in range(FOREARM_RINGS):
                dmm = dmm0 + (dmm1 - dmm0) * (i / (FOREARM_RINGS - 1)) ** 1.8  # plus serré au poignet (styloïdes)
                k = 0
                while k < len(st) - 2 and st[k + 1][0] < dmm:
                    k += 1
                a, b = st[k], st[k + 1]
                u = min(1.0, max(0.0, (dmm - a[0]) / (b[0] - a[0])))
                cx, cz, hw, hd = [x + (y - x) * u for x, y in zip(a[1:], b[1:])]
                off = self._lin(pin_ref * cx + dor_ref * cz)
                off -= ax * off.dot(ax)
                rl = hw * self._lin(pin_ref).length * FOREARM_GIRTH
                rd = hd * self._lin(dor_ref).length * FOREARM_GIRTH
                c = origin + ax * along(dmm) + off
                rings.append(section(c, lat, dor_dir, rl, rd, FOREARM_SEGS))
                ts.append(i / (FOREARM_RINGS - 1))
            first = sum(rings[0], Vector()) / FOREARM_SEGS
            last = sum(rings[-1], Vector()) / FOREARM_SEGS
            self.pieces.append(Piece(name, "Forearm", rings, ts, start=first - ax * 0.002, end=last + ax * 0.004))

    # ------------------------------------------------------------ maillage réuni
    def _weld(self):
        """Cette méthode permet de réunir les pièces en un maillage (sommets, faces orientées vers l'extérieur, poids
        à 100 % sur l'os du rig de chaque pièce, coordonnées le long de l'os et de griffe par sommet)."""
        verts, faces, weights, bone_t, claw_t, owner = [], [], [], [], [], []
        self.ranges = {}
        for pc in self.pieces:
            base = len(verts)
            n = len(pc.rings[0])
            pf = []
            for ring, t, cl in zip(pc.rings, pc.ts, pc.claw):
                verts += ring
                bone_t += [t] * n
                claw_t += [cl] * n
            rows = len(pc.rings)
            for j in range(rows - 1):
                for i in range(n):
                    a, b = base + j * n + i, base + j * n + (i + 1) % n
                    pf.append([a, b, b + n, a + n])
            for end, j, t, cl in ((pc.start, 0, pc.ts[0], pc.claw[0]), (pc.end, rows - 1, pc.ts[-1], pc.claw[-1])):
                c = end if end is not None else sum(pc.rings[j], Vector()) / n
                ci = len(verts)
                verts.append(c)
                bone_t.append(t)
                claw_t.append(min(1.0, cl * 1.05) if j else cl)
                for i in range(n):
                    a, b = base + j * n + i, base + j * n + (i + 1) % n
                    pf.append([a, b, ci] if j else [b, a, ci])
            # faces vers l'extérieur : volume signé positif
            vol = sum(verts[f[0]].dot(verts[f[1]].cross(verts[f[2]])) for f in _tris(pf))
            if vol < 0:
                pf = [list(reversed(f)) for f in pf]
            faces += pf
            count = len(verts) - base
            weights += [{pc.bone: 1.0}] * count
            owner += [pc.name] * count
            self.ranges[pc.name] = (base, len(verts))
        self.verts, self.faces, self.weights = verts, faces, weights
        self.bone_t, self.claw_t, self.owner = bone_t, claw_t, owner

    def claw_ids(self, d):
        """Cette méthode permet de lister les sommets de la partie libre de la griffe d'un doigt (au-delà du bout du
        doigt d'avant)."""
        lo, hi = self.ranges[f"{d}3"]
        return [i for i in range(lo, hi) if self.claw_t[i] > 0.0]


def _tris(faces):
    """Cette méthode permet de découper des faces en triangles (éventail) lorsqu'on calcule un volume signé."""
    for f in faces:
        for k in range(1, len(f) - 1):
            yield (f[0], f[k], f[k + 1])


def reference_mesh(skel, hand, folder):
    """Cette méthode permet de poser les os de la référence BodyParts3D comme la main de la Mort (chaque os passé sur
    l'os de la Mort qui lui correspond : longueur de la Mort, épaisseur à l'échelle, puis la pose de son os du rig)
    lorsqu'on rend une planche de comparaison ; renvoie (sommets, faces). Jamais exporté (licence à partage à
    l'identique)."""
    import measure_bone_ref as mref


    parts = mref.load_parts(folder)
    wrist, rot, _palm, _ends = mref.frame(parts)
    prof = skel.prof
    s_r = skel.scale * BONE_GIRTH
    z = np.array([0.0, 0.0, 1.0])
    verts, faces, owner = [], [], []

    def emit(tris, fn, bone):
        """Cette méthode permet d'ajouter les triangles d'un os, passés par `fn` puis posés par l'os du rig `bone`."""
        base = len(verts)
        flat = tris.reshape(-1, 3)
        for v in flat:
            verts.append(tuple(hand.world_point(fn(v), {bone: 1.0})))
            owner.append(bone)
        faces.extend([[base + 3 * i, base + 3 * i + 1, base + 3 * i + 2] for i in range(len(tris))])

    for name, tris in parts.items():
        tris = mref.to_canon(wrist, rot, tris.reshape(-1, 3)).reshape(-1, 3, 3)
        if name in prof["long"]:
            ref = prof["long"][name]
            b0, h0 = np.array(ref["base"]), np.array(ref["head"])
            ax0 = (h0 - b0) / np.linalg.norm(h0 - b0)
            dor0 = z - ax0 * z.dot(ax0)
            dor0 /= np.linalg.norm(dor0)
            pin0 = np.cross(ax0, dor0)
            d, k = name[:-1], int(name[-1])
            if k == 0:
                m = MH_METACARPAL[d]
                head, tail = hand.j(f"metacarpal{m}.head"), hand.j(f"metacarpal{m}.tail")
                bone, length = "Hand", (tail - head).length
            else:
                b = hand.bones[name]
                head, tail, bone = b.head, b.tail, name
                length = b.length * (DISTAL_BONE if k == 3 else 1.0)
            ax = (tail - head).normalized()
            dor = _ortho(ax, Vector((0, 0, 1)))
            pin = ax.cross(dor) * skel.side
            k_ax = length / ref["len"]

            def fn(v, b0=b0, ax0=ax0, dor0=dor0, pin0=pin0, head=head, ax=ax, dor=dor, pin=pin, k_ax=k_ax):
                """Cette méthode permet de passer un point d'un os long de la référence sur l'os de la Mort."""
                q = v - b0
                return head + pin * (q.dot(pin0) * s_r) + ax * (q.dot(ax0) * k_ax) + dor * (q.dot(dor0) * s_r)

            emit(tris, fn, bone)
        elif name in prof["carpals"]:
            c = np.array(prof["carpals"][name]["c"])
            mc = skel._map(c)

            def fn(v, c=c, mc=mc):
                """Cette méthode permet de passer un point d'un os du carpe sur la main de la Mort."""
                return mc + (skel._map(v) - mc) * BONE_GIRTH

            emit(tris, fn, "Hand")
        else:
            fore = hand.bones["Forearm"]
            fax = np.array(prof["forearm"]["axis"])
            near = FOREARM_NEAR_MM * skel.scale
            ref_len = prof["forearm"][name + "_len"]
            stretch = (fore.length - near) / max((ref_len - FOREARM_NEAR_MM) * skel.scale, 1e-6)

            def fn(v, fax=fax, stretch=stretch, near=near, fore=fore):
                """Cette méthode permet de passer un point du radius ou du cubitus sur l'avant-bras de la Mort."""
                dmm = float(v.dot(fax))
                dd = dmm * skel.scale if dmm <= FOREARM_NEAR_MM else near + (dmm - FOREARM_NEAR_MM) * skel.scale * stretch
                off = skel._lin(v - fax * dmm) * FOREARM_GIRTH
                off -= fore.axis * off.dot(fore.axis)
                return skel.wrist_centre + fore.axis * dd + off

            emit(tris, fn, "Forearm")
    return verts, faces, owner
