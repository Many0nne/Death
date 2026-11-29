"""Os de la main et de l'avant-bras de la Mort (#115), et peau tendue dessus en coque mince.

Le squelette d'abord : chaque os est une chaîne d'ellipsoïdes dont les sections viennent de la table de proportions
`bone_profiles.json` (mesurée sur la référence anatomique BodyParts3D par tools/blender/measure_bone_ref.py : sections
de chaque os long à 11 stations, ellipsoïdes du carpe, radius et cubitus le long de l'avant-bras). Les os sont placés
sur les articulations de la base MakeHuman de hand.py (doigts allongés en spectre) : métacarpiens, phalanges, carpe,
radius et cubitus avec leurs styloïdes, plus les tendons extenseurs tendus sur le dos de la main. Aucun maillage de la
référence n'est repris.

Puis la peau : la peau MakeHuman (topologie déformable gardée) est rabattue sur ces os jusqu'à une épaisseur bornée
(`SKIN`), en gardant une part réglable de la chair d'origine (`FLESH_KEEP`), le déplacement lissé sur les voisins
pour que la peau reste tendue d'un os à l'autre (espaces entre les métacarpiens creusés, pas collée dans chaque creux).

Unités : stud, repère canonique de hand.py (poignet à l'origine, Y vers les doigts, Z côté dos ; X côté auriculaire
pour la main droite, miroir pour la gauche).
"""

import json
import math
import os

import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
PROFILES = os.path.join(HERE, "bone_profiles.json")

FINGERS = ("Index", "Middle", "Ring", "Pinky")
# métacarpien MakeHuman (metacarpal<k>) de chaque doigt long
MH_METACARPAL = {"Index": 1, "Middle": 2, "Ring": 3, "Pinky": 4}
# os du carpe (référence) -> os du rig qui le porte
CARPALS = ("Scaphoid", "Lunate", "Triquetral", "Pisiform", "Trapezium", "Trapezoid", "Capitate", "Hamate")

# épaisseur des os par rapport à la référence mise à l'échelle de la paume : la Mort est plus grêle qu'un humain
BONE_GIRTH = 0.85
# part de l'articulation à la pointe occupée par l'os de la phalange distale (la pulpe au-delà se dessèche)
DISTAL_BONE = 0.86
# écart maximal entre deux ellipsoïdes d'un os (stud) et demi-longueur d'un ellipsoïde (en écarts)
STATION_STEP = 0.006
CHAIN_OVERLAP = 2.6
# os du carpe grossis (ligaments et capsule qui les lient) : sans cela la peau tombait entre eux (dos du poignet
# bosselé, constaté)
CARPAL_PAD = 1.3
# fondu entre os voisins dans le champ de distance (stud) : une articulation se lit sans arête vive
BLEND = 0.0028
# avant-bras : radius et cubitus à l'échelle de la paume sur les 60 premiers millimètres (poignet), puis étirés
# jusqu'au coude ; un peu plus grêles que les os de la main
FOREARM_NEAR_MM = 60.0
FOREARM_GIRTH = 0.8
# tendons extenseurs (demi-largeur, demi-hauteur en stud), tendus de la tête du métacarpien au dos du carpe
TENDON = (0.0055, 0.004)
TENDON_LIFT = 0.0018  # au-dessus du dos des métacarpiens (stud)

# Peau tendue sur les os : épaisseur de peau sur l'os (stud) et part de la chair d'origine gardée au-delà, par zone.
# C'est le réglage de la quantité de chair : 0 = peau collée à l'os, 1 = main MakeHuman.
SKIN = {"dorsal": 0.0022, "palmar": 0.0035, "palm": 0.0045, "forearm": 0.003}
FLESH_KEEP = {"finger": 0.08, "tip": 0.3, "dorsal": 0.0, "palm": 0.14, "thenar": 0.12, "forearm": 0.22}
# l'avant-bras retrouve de la chair vers le coude, là où la manche le cache (part gardée à 0,45 stud du poignet)
FOREARM_KEEP_ELBOW = 0.3
# passes de rabattement et lissage du déplacement à chaque passe (tension de la peau)
SHRINK_PASSES = 7
TENSION = 4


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


class Skeleton:
    """Os d'une main canonique : ellipsoïdes (centre, axes, demi-axes, os du rig qui les porte) et champ de distance."""

    def __init__(self, hand):
        """Cette méthode permet de construire les os d'une main canonique (après hand.reshape) lorsqu'on tend la peau
        dessus."""
        self.hand = hand
        self.side = hand.side
        self.prof = load_profiles()
        self.scale = 0.4 / self.prof["palm_mm"]  # stud par mm (paume de hand.PALM_LEN)
        self.prims = []  # (centre, lignes d'axes 3x3, demi-axes, os du rig, groupe)
        self.affine = self._fit_affine()
        self.wrist_centre = self._map([0.0, 0.0, 0.0])
        for d in FINGERS:
            self._metacarpal(d)
            for k in (1, 2, 3):
                self._phalanx(d, k)
        for k in (1, 2, 3):
            self._phalanx("Thumb", k)
        self._carpus()
        self._forearm()
        self._tendons()
        self._pack()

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

    def _add(self, c, ax, dor, radii, bone, group):
        """Cette méthode permet d'ajouter un ellipsoïde (axes : côté, long de l'os, dos)."""
        lat = ax.cross(dor).normalized()
        self.prims.append((c, (lat, ax, dor), radii, bone, group))

    def _chain(self, head, ax, dor, length, stations, scale, bone, group, scale_lat=None):
        """Cette méthode permet de poser un os long en chaîne d'ellipsoïdes de `head` le long de `ax` sur `length`,
        sections de la table (mm) mises à l'échelle (`scale` en épaisseur, `scale_lat` en largeur)."""
        scale_lat = scale_lat or scale
        pin = ax.cross(dor) * self.side  # côté auriculaire
        t0, t1 = stations[0][0], stations[-1][0]
        n = max(6, int(math.ceil(length * (t1 - t0) / STATION_STEP)) + 1)
        step = length * (t1 - t0) / (n - 1)
        for i in range(n):
            t = t0 + (t1 - t0) * i / (n - 1)
            cx, cz, hw, hd = _interp(stations, t)
            c = head + ax * (t * length) + pin * (cx * scale_lat) + dor * (cz * scale)
            rl, rd = hw * scale_lat, hd * scale
            # bouts arrondis : l'ellipsoïde du bout est aussi long que large ; ailleurs, ellipsoïdes longs qui se
            # recouvrent (plus courts, ils faisaient des perles le long de l'os : constaté)
            along = min(rl, rd) if i in (0, n - 1) else CHAIN_OVERLAP * step
            self._add(c, ax, dor, (rl, max(along, CHAIN_OVERLAP * step), rd), bone, group)

    def _phalanx(self, d, k):
        """Cette méthode permet de poser une phalange (ou le métacarpien du pouce, `Thumb1`) entre ses articulations."""
        b = self.hand.bones[f"{d}{k}"]
        ax = b.axis
        dor = _ortho(ax, Vector((0, 0, 1)))
        length = b.length * (DISTAL_BONE if k == 3 else 1.0)
        ref = self.prof["long"][f"{d}{k}"]
        self._chain(b.head, ax, dor, length, ref["stations"], self.scale * BONE_GIRTH, f"{d}{k}", f"{d}{k}")

    def _metacarpal(self, d):
        """Cette méthode permet de poser le métacarpien d'un doigt long (porté par l'os de la main)."""
        m = MH_METACARPAL[d]
        h, t = self.hand.j(f"metacarpal{m}.head"), self.hand.j(f"metacarpal{m}.tail")
        ax = (t - h).normalized()
        dor = _ortho(ax, Vector((0, 0, 1)))
        ref = self.prof["long"][f"{d}0"]
        self._chain(h, ax, dor, (t - h).length, ref["stations"], self.scale * BONE_GIRTH, "Hand", f"{d}0")

    def _carpus(self):
        """Cette méthode permet de poser les huit os du carpe (ellipsoïdes de la référence passés par l'affine)."""
        for name in CARPALS:
            c = self.prof["carpals"][name]
            vecs = [self._lin([a * c["r"][i] * BONE_GIRTH * CARPAL_PAD for a in c["axes"][i]]) for i in range(3)]
            # axes rendus orthogonaux (l'affine les cisaille un peu), demi-axes gardés
            a0 = vecs[0].normalized()
            a1 = _ortho(a0, vecs[1])
            a2 = a0.cross(a1)
            radii = (vecs[0].length, vecs[1].length, abs(vecs[2].dot(a2)) or vecs[2].length)
            self.prims.append((self._map(c["c"]), (a0, a1, a2), radii, "Hand", name))

    def _forearm(self):
        """Cette méthode permet de poser le radius et le cubitus le long de l'avant-bras : extrémités du poignet à
        l'échelle de la paume (styloïdes comprises), diaphyses étirées jusqu'au coude."""
        fore = self.hand.bones["Forearm"]
        ax = fore.axis  # poignet -> coude
        # centre du poignet : l'articulation MakeHuman du poignet est sur la peau du dos ; le bout du radius et du
        # cubitus part du centre du poignet de la référence passé par l'affine (sinon un vide les sépare du carpe)
        origin = self.wrist_centre
        fa = self.prof["forearm"]
        fax = Vector(fa["axis"])
        z = Vector((0, 0, 1))
        dor_ref = _ortho(fax, z)
        pin_ref = dor_ref.cross(fax)
        near = FOREARM_NEAR_MM * self.scale
        for name in ("Radius", "Ulna"):
            st = fa[name]
            ref_len = fa[name + "_len"]
            stretch = (fore.length - near) / max((ref_len - FOREARM_NEAR_MM) * self.scale, 1e-6)

            def along(dmm, stretch=stretch):
                """Cette méthode permet de donner la distance au poignet (stud) d'une station de la référence (mm)."""
                return dmm * self.scale if dmm <= FOREARM_NEAR_MM else near + (dmm - FOREARM_NEAR_MM) * self.scale * stretch

            n = max(8, int(math.ceil((along(st[-1][0]) - along(st[0][0])) / (STATION_STEP * 1.5))) + 1)
            dmm0, dmm1 = st[0][0], st[-1][0]
            for i in range(n):
                dmm = dmm0 + (dmm1 - dmm0) * (i / (n - 1)) ** 1.6  # plus serré au poignet (styloïdes)
                k = 0
                while k < len(st) - 2 and st[k + 1][0] < dmm:
                    k += 1
                a, b = st[k], st[k + 1]
                u = min(1.0, max(0.0, (dmm - a[0]) / (b[0] - a[0])))
                cx, cz, hw, hd = [x + (y - x) * u for x, y in zip(a[1:], b[1:])]
                off = self._lin(pin_ref * cx + dor_ref * cz)
                off -= ax * off.dot(ax)
                lat_dir = _ortho(ax, self._lin(pin_ref))
                dor_dir = ax.cross(lat_dir).normalized()
                if dor_dir.dot(z) < 0:
                    dor_dir = -dor_dir
                rl = hw * self._lin(pin_ref).length * FOREARM_GIRTH
                rd = hd * self._lin(dor_ref).length * FOREARM_GIRTH
                step = (along(dmm1) - along(dmm0)) / (n - 1)
                c = origin + ax * along(dmm) + off
                lat = dor_dir.cross(ax).normalized()
                self.prims.append((c, (lat, ax, dor_dir), (rl, max(2.2 * step, min(rl, rd)), rd), "Forearm", name))

    def _tendons(self):
        """Cette méthode permet de tendre les tendons extenseurs sur le dos de la main : de la tête de chaque
        métacarpien au dos du carpe, en ligne droite au-dessus des os (ils se lèvent entre les têtes et le poignet)."""
        dorsal_top = {}
        for c, (lat, ax, dor), radii, bone, group in self.prims:
            top = (c + dor * radii[2]).z
            dorsal_top[group] = max(dorsal_top.get(group, -1.0), top)
        cap = self.prof["carpals"]["Capitate"]
        carpus = self._map(cap["c"])
        carpus.z = max(dorsal_top[n] for n in ("Capitate", "Trapezoid", "Hamate", "Lunate"))
        for d in FINGERS:
            m = MH_METACARPAL[d]
            h, t = self.hand.j(f"metacarpal{m}.head"), self.hand.j(f"metacarpal{m}.tail")
            a = h.lerp(t, 0.93)
            a.z = dorsal_top[f"{d}0"] + TENDON_LIFT
            b = Vector((carpus.x + (a.x - carpus.x) * 0.45, carpus.y, carpus.z + TENDON_LIFT))
            ax = (b - a).normalized()
            dor = _ortho(ax, Vector((0, 0, 1)))
            n = max(4, int((b - a).length / STATION_STEP) + 1)
            for i in range(n):
                p = a.lerp(b, i / (n - 1))
                self._add(p, ax, dor, (TENDON[0], 1.6 * STATION_STEP, TENDON[1]), "Hand", f"Tendon{d}")

    def _pack(self):
        """Cette méthode permet de ranger les ellipsoïdes en tableaux (calcul du champ de distance)."""
        self.C = np.array([list(p[0]) for p in self.prims])
        self.R = np.array([[list(v) for v in p[1]] for p in self.prims])
        self.S = np.array([list(p[2]) for p in self.prims])
        self.bone_of = [p[3] for p in self.prims]

    # ------------------------------------------------------------ champ de distance
    def sdf(self, pts, prims=None):
        """Cette méthode permet de donner la distance (approchée, signée) de points (m x 3) à la surface des os, avec
        un fondu de BLEND entre os voisins."""
        C, R, S = prims if prims is not None else (self.C, self.R, self.S)
        out = np.empty(len(pts))
        for lo in range(0, len(pts), 512):
            p = pts[lo : lo + 512]
            loc = np.einsum("nij,mnj->mni", R, p[:, None, :] - C[None])
            k0 = np.linalg.norm(loc / S, axis=2)
            k1 = np.linalg.norm(loc / (S * S), axis=2)
            d = np.where(k1 > 1e-9, k0 * (k0 - 1.0) / np.maximum(k1, 1e-9), -S.min(1)[None])
            m = d.min(1)
            out[lo : lo + 512] = m - BLEND * np.log(np.exp(-(d - m[:, None]) / BLEND).sum(1))
        return out

    def grad(self, pts, prims=None, h=2e-4):
        """Cette méthode permet de donner la direction (normée) qui éloigne des os, par différences centrées."""
        g = np.zeros_like(pts)
        for i in range(3):
            e = np.zeros(3)
            e[i] = h
            g[:, i] = self.sdf(pts + e, prims) - self.sdf(pts - e, prims)
        n = np.linalg.norm(g, axis=1)
        return g / np.maximum(n, 1e-12)[:, None]

    def posed(self, hand):
        """Cette méthode permet de donner les ellipsoïdes dans la pose courante de la main (chaque os suit l'os du rig
        qui le porte, sans déformation)."""
        C, R = self.C.copy(), self.R.copy()
        for i, b in enumerate(self.bone_of):
            q = np.array(hand.pose_q[b])
            C[i] = np.array(hand.pose_h[b]) + q @ (self.C[i] - np.array(hand.bones[b].head))
            R[i] = self.R[i] @ q.T
        return C, R, self.S


def debug_mesh(skel, hand, rings=6, segs=10):
    """Cette méthode permet de donner un maillage des os posés (un ellipsoïde par élément, sommets et faces) lorsqu'on
    rend le squelette de la Mort à côté de la peau (planches de comparaison)."""
    C, R, S = skel.posed(hand)
    verts, faces, owner = [], [], []
    unit = []
    for i in range(rings + 1):
        th = math.pi * i / rings
        for j in range(segs):
            ph = 2 * math.pi * j / segs
            unit.append((math.sin(th) * math.cos(ph), math.cos(th), math.sin(th) * math.sin(ph)))
    for c, r, s, bone in zip(C, R, S, skel.bone_of):
        base = len(verts)
        for u in unit:
            v = c + (np.array(u) * s) @ r
            verts.append(tuple(v))
            owner.append(bone)
        for i in range(rings):
            for j in range(segs):
                a = base + i * segs + j
                b = base + i * segs + (j + 1) % segs
                faces.append([a, b, b + segs, a + segs])
    return verts, faces, owner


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


def neighbours(nverts, faces):
    """Cette méthode permet de lister les voisins par arête de chaque sommet."""
    nbr = [set() for _ in range(nverts)]
    for f in faces:
        for a, b in zip(f, f[1:] + f[:1]):
            nbr[a].add(b)
            nbr[b].add(a)
    return [np.array(sorted(s)) for s in nbr]


def smooth_field(values, nbr, iterations, factor=0.5):
    """Cette méthode permet de lisser un champ par sommet (moyenne des voisins) lorsqu'un déplacement doit rester
    tendu d'un sommet à l'autre."""
    cur = values.copy()
    for _ in range(iterations):
        avg = np.array([cur[n].mean(0) if len(n) else cur[i] for i, n in enumerate(nbr)])
        cur = cur + (avg - cur) * factor
    return cur


def zones(hand, verts, normals):
    """Cette méthode permet de classer chaque sommet de la peau (doigt, dos, paume, éminence du pouce, avant-bras)
    et de donner son épaisseur de peau et sa part de chair gardée."""
    skin, keep = np.zeros(len(verts)), np.zeros(len(verts))
    fore = hand.bones["Forearm"]
    for i, (p, n, w) in enumerate(zip(verts, normals, hand.weights)):
        main = max(w.items(), key=lambda kv: kv[1])[0]
        dorsal = n.dot(Vector((0, 0, 1)))
        u = (p - fore.head).dot(fore.axis)
        if main == "Forearm" or u > 0.02:
            s = min(1.0, max(0.0, (u - 0.05) / 0.35))
            skin[i] = SKIN["forearm"]
            keep[i] = FLESH_KEEP["forearm"] + (FOREARM_KEEP_ELBOW - FLESH_KEEP["forearm"]) * s * s * (3 - 2 * s)
        elif main == "Hand":
            skin[i] = SKIN["dorsal"] if dorsal > 0.2 else SKIN["palm"]
            keep[i] = FLESH_KEEP["dorsal"] if dorsal > 0.2 else FLESH_KEEP["palm"]
        elif main == "Thumb1":
            skin[i] = SKIN["dorsal"] if dorsal > 0.2 else SKIN["palm"]
            keep[i] = FLESH_KEEP["dorsal"] if dorsal > 0.2 else FLESH_KEEP["thenar"]
        elif main.endswith("3"):  # bout du doigt : la pulpe sèche porte le lit de l'ongle, il lui faut sa largeur
            skin[i] = SKIN["dorsal"] if dorsal > 0.0 else SKIN["palmar"]
            keep[i] = FLESH_KEEP["tip"]
        else:
            skin[i] = SKIN["dorsal"] if dorsal > 0.0 else SKIN["palmar"]
            keep[i] = FLESH_KEEP["dorsal"] if dorsal > 0.3 else FLESH_KEEP["finger"]
    return skin, keep


def shrink(hand, skel, normals):
    """Cette méthode permet de tendre la peau de la main canonique sur ses os : chaque sommet est rabattu jusqu'à
    l'épaisseur de peau de sa zone plus la part de chair gardée, le déplacement lissé sur les voisins (peau tendue
    d'un os à l'autre) ; renvoie les mesures (épaisseur sur l'os par zone)."""
    nbr = neighbours(len(hand.verts), hand.faces)
    p0 = np.array([list(v) for v in hand.verts])
    skin, keep = zones(hand, hand.verts, normals)
    f0 = skel.sdf(p0)
    target = skin + keep * np.maximum(f0 - skin, 0.0)
    p = p0.copy()
    for _ in range(SHRINK_PASSES):
        f = skel.sdf(p)
        g = skel.grad(p)
        move = -g * (f - target)[:, None]
        p = p + smooth_field(move, nbr, TENSION)
    # aucun os ne perce la peau : les sommets trop près sont repoussés (sans lissage, sur place)
    f = skel.sdf(p)
    low = f < skin * 0.8
    if low.any():
        g = skel.grad(p[low])
        p[low] += g * (skin[low] * 0.8 - f[low])[:, None]
    relaxed = untangle(p, p0, hand.faces, nbr)
    hand.verts = [Vector(tuple(v)) for v in p]
    f = skel.sdf(p)
    return {"flesh_before": [round(float(np.percentile(f0, q)), 4) for q in (10, 50, 90)],
            "flesh_after": [round(float(np.percentile(f, q)), 4) for q in (10, 50, 90)],
            "min": round(float(f.min()), 4), "max": round(float(f.max()), 4),
            "fit_error": round(skel.fit_error, 4), "untangled": relaxed}


# Relief osseux porté par la texture (#115, itération 2) : la forme seule se perdait dans la couleur cuite. Par sommet,
# un relief signé (-1 creux, +1 crête) qui mêle deux lectures :
# - os sous la peau : peau à moins de RELIEF_THIN de son épaisseur sur l'os (crête : jointure, métacarpien, styloïde,
#   tendon), peau tendue au-delà de RELIEF_SPAN au-dessus des os (creux : entre les métacarpiens, entre les phalanges) ;
# - courbure : écart le long de la normale entre la peau et sa version lissée sur RELIEF_SCALE passes de voisins.
RELIEF_THIN = 0.0012
RELIEF_SPAN = 0.009
RELIEF_SCALE = 6
RELIEF_MIX = (0.45, 0.55)  # part de l'os, part de la courbure
# centrage : passes de voisins de la moyenne locale retranchée, part du relief brut gardée
RELIEF_CENTRE = 10
RELIEF_ABS = 0.15


def relief(hand, skel):
    """Cette méthode permet de mesurer, sur la peau canonique tendue, le relief des os (crêtes claires, creux sombres
    une fois cuits dans la couleur) lorsque la forme seule ne se lit pas dans le rendu texturé ; renvoie un tableau
    par sommet dans [-1, 1]."""
    p = np.array([list(v) for v in hand.verts])
    normals = np.array([list(n) for n in hand._normals()])
    nbr = neighbours(len(p), hand.faces)
    skin, _keep = zones(hand, hand.verts, hand._normals())
    over = skel.sdf(p) - skin
    k = np.clip((over - RELIEF_THIN) / (RELIEF_SPAN - RELIEF_THIN), 0.0, 1.0)
    bone = 1.0 - 2.0 * k * k * (3 - 2 * k)
    conv = ((p - smooth_field(p, nbr, RELIEF_SCALE)) * normals).sum(1)
    scale = max(float(np.percentile(np.abs(conv), 90)), 1e-6)
    curv = np.clip(conv / scale, -1.0, 1.0)
    raw = RELIEF_MIX[0] * bone + RELIEF_MIX[1] * curv
    # la peau est fine presque partout : sans centrage, tout se lisait en crête (médiane +0,6, carte pâle et plate,
    # mesuré) ; le relief se lit par rapport aux voisins (têtes d'os plus claires que le fût, sillons plus sombres)
    local = raw - smooth_field(raw, nbr, RELIEF_CENTRE)
    local /= max(float(np.percentile(np.abs(local), 90)), 1e-6)
    out = (1 - RELIEF_ABS) * local + RELIEF_ABS * raw
    return np.clip(smooth_field(out, nbr, 1), -1.0, 1.0)


def face_normals(p, faces):
    """Cette méthode permet de donner la normale (non normée) de chaque face."""
    out = np.zeros((len(faces), 3))
    for k, f in enumerate(faces):
        ps = p[f]
        out[k] = np.cross(ps, np.roll(ps, -1, axis=0)).sum(0)
    return out


def untangle(p, p0, faces, nbr, rounds=30):
    """Cette méthode permet de déplier les faces que le rabattement a retournées (deux os voisins tirent la peau de
    deux côtés) : les sommets de ces faces sont ramenés vers la moyenne de leurs voisins jusqu'à ce qu'aucune ne le
    soit plus ; renvoie le nombre de sommets détendus."""
    n0 = face_normals(p0, faces)
    moved = set()
    for _ in range(rounds):
        bad = np.where((face_normals(p, faces) * n0).sum(1) < 0)[0]
        if not len(bad):
            break
        ids = sorted({i for k in bad for i in faces[k]} | {j for k in bad for i in faces[k] for j in nbr[i]})
        for i in ids:
            p[i] = p[i] + (p[nbr[i]].mean(0) - p[i]) * 0.6
        moved.update(ids)
    return len(moved)


def push_out(skel, hand, posed, faces, margin):
    """Cette méthode permet de repousser hors des os posés la peau posée (skinning linéaire) qui s'y enfonce aux
    articulations pliées (têtes des métacarpiens et des phalanges), sur le dos et les côtés seulement : côté paume, la
    chair d'un pli se tasse (repoussée, elle entrait dans le cuir de la poignée : constaté) ; renvoie (sommets corrigés,
    nombre, poussée max)."""
    prims = skel.posed(hand)
    p = np.array([list(v) for v in posed])
    f = skel.sdf(p, prims)
    back = np.array([n.z > -0.2 for n in hand._normals()])  # normales de la main canonique
    low = (f < margin) & back
    if not low.any():
        return posed, 0, 0.0
    move = np.zeros_like(p)
    move[low] = skel.grad(p[low], prims) * (margin - f[low])[:, None]
    nbr = neighbours(len(p), faces)
    smoothed = smooth_field(move, nbr, 2, 0.4)
    # le lissage ne doit pas réduire la poussée des sommets enfoncés
    move = np.where(low[:, None], move, smoothed)
    before = p.copy()
    p = p + move
    untangle(p, before, faces, nbr)  # la poussée ne doit retourner aucune face
    return [Vector(tuple(v)) for v in p], int(low.sum()), round(float(np.linalg.norm(move, axis=1).max()), 4)
