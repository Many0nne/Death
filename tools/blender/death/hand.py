"""Avant-bras et main anatomiques de la Mort (#109), tirés d'une vraie main modélisée : le maillage de base hm08 de
MakeHuman (CC0, extrait par tools/blender/fetch_makehuman.py dans assets/meshes/makehuman/hm08_arm_r.obj), au lieu
de doigts en chapelets de sphères.

Étapes, toutes par script (rejouables) :
1. repère canonique de la main (origine au poignet, Y vers la jointure du majeur, Z côté dos, X côté auriculaire pour
   la droite), mise à l'échelle (paume de PALM_LEN stud) ; la main gauche est le miroir de la droite ;
2. poids d'os d'après les segments du squelette MakeHuman (avant-bras, main = carpe et métacarpiens, trois phalanges
   par doigt), calculés sur la forme d'origine, doigts bien séparés ;
3. proportions de spectre et chair desséchée : avant-bras allongé (FOREARM), doigts très allongés (STRETCH), chair
   qui colle aux os (phalanges creusées, jointures noueuses, pulpe desséchée), métacarpiens et tendons sur le dos de
   la main, radius et cubitus sous la peau de l'avant-bras, poignet resserré ;
4. pose par os (skinning linéaire) : la droite serre le manche (doigts enroulés par un solveur de contact, pouce
   opposé), la gauche détendue, doigts mi-pliés ;
5. griffes : ongle corné qui couvre le bout du doigt et le prolonge en pointe (pas posé sur le dos de la phalange).

Unités : stud. Les os gardent les noms du rig (`R_Forearm`, `R_Hand`, `R_Index1`... `R_Thumb3`), têtes aux vraies
articulations de la forme posée.
"""

import math
import os
import random

from mathutils import Matrix, Vector

from lib.mesh import smoothstep

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
BASE = os.path.join(ROOT, "assets", "meshes", "makehuman", "hm08_arm_r.obj")

FINGERS = ("Index", "Middle", "Ring", "Pinky")
DIGITS = ("Thumb",) + FINGERS
# doigt MakeHuman (finger<n>-<k>) -> nom du rig
MH_DIGIT = {"Thumb": 1, "Index": 2, "Middle": 3, "Ring": 4, "Pinky": 5}
# métacarpien MakeHuman de chaque doigt long (le pouce a le sien : Thumb1)
MH_METACARPAL = {"Index": 1, "Middle": 2, "Ring": 3, "Pinky": 4}

# poignet -> jointure du majeur (studs) : une paume d'humain de 7,2 studs (environ 4 studs par mètre), un peu longue
PALM_LEN = 0.4
# paume et doigts un peu resserrés en largeur (main maigre)
PALM_NARROW = 0.9
# allongement de chaque phalange (base, milieu, bout) : doigts de spectre nettement plus longs que la paume
STRETCH = {"Thumb": (1.2, 1.45, 1.6), "Index": (1.7, 1.85, 1.95), "Middle": (1.7, 1.85, 1.95),
           "Ring": (1.7, 1.85, 1.95), "Pinky": (1.8, 1.95, 2.0)}
# chair des doigts : épaisseur gardée (os sous la peau), creux au milieu des phalanges, jointures renflées
FINGER_THIN = 0.8
KNOB = 0.26
KNOB_WIDTH = 0.15  # étendue d'une jointure renflée (part de la phalange)
# avant-bras anatomique (#109, itération 2) : radius et cubitus sous une chair desséchée, plus large vers le coude.
# Largeur et épaisseur totales (stud) juste au-dessus du poignet, puis vers le coude (bout ouvert, dans la manche) ;
# il déborde de la manche d'ombre du viewmodel (rayon 0,075) jusqu'à la vraie manche de #111 (accepté)
FOREARM_WIDTH = (0.15, 0.2)
FOREARM_DEPTH = (0.1, 0.14)
FOREARM_STUMP = 0.6  # resserrement du bout ouvert, vers le coude
FOREARM_WINDOW = 0.035  # demi-largeur de la fenêtre d'un anneau de l'avant-bras (stud)
FOREARM_GROOVE = 0.011  # sillon entre les deux os, sur le dos et côté paume (stud)
# peau qui pend : palmure lâche entre le pouce et l'index (chute côté paume, portée autour du segment, stud) et
# bourrelet de peau flasque au pli du poignet, côté paume (stud)
WEB_SAG = 0.009
WEB_REACH = 0.035
WRIST_FOLD = 0.006
WRIST_PINCH = 0.16  # poignet resserré (carpe), plus étroit que la paume et que l'avant-bras
# poids d'os : distances multipliées (> 1 : l'os prend moins de chair autour de lui)
WEIGHT_BIAS = {"Thumb1": 1.5, "Hand": 0.9}
# largeur du fondu des poids entre deux os (stud) : plus large au poignet et au pouce (pli de la base du pouce écrasé
# par la flexion, face retournée constatée)
WEIGHT_SPAN = {"Forearm": 0.045, "Hand": 0.045, "Thumb": 0.045}


def load_base(path=BASE):
    """Cette méthode permet de lire l'extrait MakeHuman (sommets, faces, articulations) dans ses unités d'origine."""
    verts, faces, joints = [], [], {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("# joint "):
                _h, _j, name, x, y, z = line.split()
                joints[name] = Vector((float(x), float(y), float(z)))
            elif line.startswith("v "):
                verts.append(Vector(tuple(float(x) for x in line.split()[1:4])))
            elif line.startswith("f "):
                faces.append([int(t) - 1 for t in line.split()[1:]])
    if len(verts) < 1000 or "wrist.head" not in joints:
        raise RuntimeError(f"base des mains illisible ({path}) : lancer python -I tools/blender/fetch_makehuman.py "
                           "(ou git lfs pull)")
    return verts, faces, joints


class Bone:
    """Os de la main canonique : tête, queue, parent, segments du squelette MakeHuman qu'il porte (poids)."""

    def __init__(self, name, head, tail, parent, segs):
        """Cette méthode permet de créer un os lorsqu'on décrit la main canonique."""
        self.name = name
        self.head = head
        self.tail = tail
        self.parent = parent
        self.segs = segs

    @property
    def length(self):
        """Cette méthode permet de donner la longueur de l'os."""
        return (self.tail - self.head).length

    @property
    def axis(self):
        """Cette méthode permet de donner la direction de l'os (tête -> queue)."""
        return (self.tail - self.head).normalized()


def _normal(ps):
    """Cette méthode permet de donner la normale (non normée) d'un polygone."""
    n = Vector()
    for a, b in zip(ps, ps[1:] + ps[:1]):
        n += a.cross(b)
    return n


def point_segment(p, a, b):
    """Cette méthode permet de donner la distance d'un point à un segment et la position relative du projeté."""
    ab = b - a
    ll = ab.length_squared
    t = 0.0 if ll < 1e-12 else max(0.0, min(1.0, (p - a).dot(ab) / ll))
    return (p - (a + ab * t)).length, t


class Hand:
    """Avant-bras et main d'un côté (+1 droite, -1 gauche) : maillage canonique, os, poids, puis forme posée."""

    def __init__(self, side):
        """Cette méthode permet de charger la base, de la passer dans le repère canonique et de la mettre à l'échelle
        lorsqu'on construit une main (la gauche est le miroir de la droite)."""
        self.side = side
        verts, faces, joints = load_base()
        o = joints["wrist.head"]
        y = (joints["metacarpal2.tail"] - o).normalized()
        lat = joints["metacarpal1.tail"] - joints["metacarpal4.tail"]  # auriculaire -> index
        lat = (lat - y * lat.dot(y)).normalized()
        z = y.cross(lat).normalized()  # dos de la main droite
        x = y.cross(z)  # côté auriculaire (repère direct)
        rot = Matrix((x, y, z))  # lignes : monde MakeHuman -> canonique
        scale = PALM_LEN / (joints["metacarpal2.tail"] - o).length

        def canon(p):
            """Cette méthode permet de passer un point MakeHuman dans le repère canonique de la main de ce côté."""
            c = rot @ (p - o) * scale
            c.x *= PALM_NARROW * side
            return c

        self.verts = [canon(p) for p in verts]
        # miroir : l'ordre des sommets des faces s'inverse pour garder les normales vers l'extérieur
        self.faces = faces if side > 0 else [list(reversed(f)) for f in faces]
        self.joints = {k: canon(p) for k, p in joints.items()}
        self.bones = self._bones()
        self.weights = self._weights()
        self.pose_q = {}
        self.pose_h = {}

    def j(self, name):
        """Cette méthode permet de donner une articulation canonique (tête ou queue d'un os MakeHuman)."""
        return self.joints[name]

    def _bones(self):
        """Cette méthode permet de décrire les os de la main canonique (noms du rig sans préfixe)."""
        j = self.j
        bones = {
            "Forearm": Bone("Forearm", j("wrist.head"), j("lowerarm01.head"), None,
                            [(j("lowerarm01.head"), j("lowerarm02.head")), (j("lowerarm02.head"), j("wrist.head"))]),
            "Hand": Bone("Hand", j("wrist.head"), j("metacarpal2.tail"), "Forearm",
                         [(j("wrist.head"), j("wrist.tail"))]
                         + [(j(f"metacarpal{k}.head"), j(f"metacarpal{k}.tail")) for k in range(1, 5)]),
        }
        for d in DIGITS:
            n = MH_DIGIT[d]
            for k in (1, 2, 3):
                h, t = j(f"finger{n}-{k}.head"), j(f"finger{n}-{k}.tail")
                bones[f"{d}{k}"] = Bone(f"{d}{k}", h, t, "Hand" if k == 1 else f"{d}{k - 1}", [(h, t)])
        return bones

    def _weights(self):
        """Cette méthode permet de calculer les poids d'os de chaque sommet (os des segments les plus proches, fondu
        aux articulations, 4 os au plus, normalisés) sur la forme d'origine."""
        out = []
        for p in self.verts:
            ds = {}
            for name, b in self.bones.items():
                # le métacarpien du pouce passe sous le dos de la main : sans pénalité, il en emporte une part et le
                # dos se plie quand le pouce bouge (facettes retournées, constaté)
                k = WEIGHT_BIAS.get(name, 1.0)
                ds[name] = k * min(point_segment(p, a, c)[0] for a, c in b.segs)
            best = min(ds.values())
            w = {}
            for name, d in ds.items():
                span = WEIGHT_SPAN.get(name[:-1] if name[-1].isdigit() else name, 0.03)
                k = (d - best) / span
                if k < 1:
                    w[name] = 0.5 + 0.5 * math.cos(math.pi * k)
            top = sorted(w.items(), key=lambda kv: -kv[1])[:4]
            total = sum(v for _n, v in top)
            out.append({n: v / total for n, v in top})
        return out

    # ------------------------------------------------------------ proportions et chair desséchée
    def reshape(self, forearm_len):
        """Cette méthode permet d'allonger l'avant-bras (jusqu'à `forearm_len`) et les doigts, et de dessécher la chair
        (phalanges creusées, jointures noueuses, os de l'avant-bras) ; met à jour sommets et os."""
        before = list(self.verts)
        bones = self.bones
        fore = bones["Forearm"]
        s_fore = forearm_len / fore.length
        new_head = {"Hand": bones["Hand"].head.copy(), "Forearm": fore.head.copy()}
        funcs = {"Hand": lambda p: p.copy()}
        z = Vector((0, 0, 1))

        def stretch_fn(b, s, head2, thin):
            """Cette méthode permet de donner la déformation d'un os : allongé de `s` au-delà de sa tête, chair
            modulée par `thin(t, côté)` autour de son axe, tête déplacée en `head2`."""
            ax = b.axis
            dor = (z - ax * z.dot(ax)).normalized()
            lat = ax.cross(dor)
            length = b.length

            def fn(p):
                """Cette méthode permet de déformer un point porté par l'os."""
                q = p - b.head
                a = q.dot(ax)
                rd, rl = q.dot(dor), q.dot(lat)
                t = max(0.0, min(1.0, a / length))
                kd, kp, kl = thin(t)
                if a < 0:  # derrière la tête (dans la paume), la chair revient à sa forme : pas de marche
                    e = math.exp(-((a / (0.25 * length)) ** 2))
                    kd, kp, kl = 1 + (kd - 1) * e, 1 + (kp - 1) * e, 1 + (kl - 1) * e
                along = s * a if a > 0 else a
                return head2 + ax * along + dor * rd * (kd if rd > 0 else kp) + lat * rl * kl

            return fn

        funcs["Forearm"] = stretch_fn(fore, s_fore, fore.head, lambda t: (1.0, 1.0, 1.0))
        for d in DIGITS:
            for k in (1, 2, 3):
                b = bones[f"{d}{k}"]
                parent = bones[b.parent]
                if k == 1:
                    h2 = b.head.copy()
                else:
                    s_par = STRETCH[d][k - 2]
                    h2 = new_head[b.parent] + (b.head - parent.head) * s_par
                new_head[b.name] = h2
                funcs[b.name] = stretch_fn(b, STRETCH[d][k - 1], h2, self._finger_thin(d, k))
        self.verts = [sum((funcs[n](p) * w for n, w in wv.items()), Vector())
                      for p, wv in zip(self.verts, self.weights)]
        # os : têtes déplacées, queues allongées
        for name, b in bones.items():
            if name == "Forearm":
                b.tail = b.head + (b.tail - b.head) * s_fore
                b.segs = [(b.tail, b.head)]
            elif name != "Hand":
                d, k = name[:-1], int(name[-1])
                b.tail = new_head[name] + (b.tail - b.head) * STRETCH[d][k - 1]
                b.head = new_head[name]
                b.segs = [(b.head, b.tail)]
        self._forearm_bones()
        self._back_of_hand()
        self._loose_skin()
        self.reshape_flips = sum(1 for f in self.faces if _normal([before[i] for i in f]).dot(
            _normal([self.verts[i] for i in f])) < 0)

    def _finger_thin(self, d, k):
        """Cette méthode permet de donner le profil de chair d'une phalange (facteurs dos, paume, flancs selon la
        position t de 0 à la tête à 1 à la queue) : os qui se lit, milieu creusé, jointures renflées, pulpe sèche."""
        tip = k == 3
        big = 1.35 if k == 1 else 1.0  # la jointure de base est la plus grosse

        def thin(t):
            """Cette méthode permet de donner les facteurs (dos, paume, flancs) au point t de la phalange."""
            hollow = math.sin(math.pi * t)
            knob = KNOB * big * math.exp(-((t / KNOB_WIDTH) ** 2))
            if not tip:
                knob += KNOB * 0.85 * math.exp(-(((1 - t) / KNOB_WIDTH) ** 2))
            # jointures noueuses lisibles dans la silhouette : milieu de phalange creusé, os qui se lit
            dorsal = FINGER_THIN * (1 - 0.2 * hollow) + 1.3 * knob
            palm = FINGER_THIN * (1 - 0.32 * hollow) + 0.4 * knob
            flank = FINGER_THIN * (1 - 0.24 * hollow) + 0.95 * knob
            if tip:  # bout du doigt effilé, pulpe desséchée
                taper = 1 - 0.25 * smoothstep(0.4, 1.0, t)
                dorsal, palm, flank = dorsal * taper, palm * taper * 0.92, flank * taper
            if d == "Thumb" and k == 1:  # le pouce garde un peu de chair à sa base
                return (1.0, 0.9, 0.95)
            return dorsal, palm, flank

        return thin

    def _normals(self):
        """Cette méthode permet de calculer les normales des sommets (moyenne des faces, pondérée par l'aire)."""
        ns = [Vector() for _ in self.verts]
        for f in self.faces:
            ps = [self.verts[i] for i in f]
            n = Vector()
            for a, b in zip(ps, ps[1:] + ps[:1]):
                n += a.cross(b)
            for i in f:
                ns[i] += n
        return [n.normalized() if n.length > 1e-12 else Vector((0, 0, 1)) for n in ns]

    def _forearm_bones(self):
        """Cette méthode permet de donner à l'avant-bras sa section anatomique : chaque tranche est recentrée sur l'axe
        et ramenée à FOREARM_WIDTH x FOREARM_DEPTH (plus large et plus ronde vers le coude), puis creusée entre le
        radius (côté pouce) et le cubitus (côté auriculaire), arête et styloïde du cubitus en relief ; le poignet se
        resserre (carpe)."""
        fore = self.bones["Forearm"]
        ax = fore.axis  # poignet -> coude
        z = Vector((0, 0, 1))
        dor = (z - ax * z.dot(ax)).normalized()
        lat = ax.cross(dor)
        ulna = 1.0 if lat.dot(Vector((1, 0, 0))) * self.side > 0 else -1.0
        # anneau autour de chaque position : sommets portés par l'avant-bras à FOREARM_WINDOW stud près le long de l'os
        # (fenêtre glissante : des tranches fixes mêlaient deux anneaux du maillage étiré, rayon irrégulier constaté)
        ring = []
        for p, w in zip(self.verts, self.weights):
            if w.get("Forearm", 0) > 0.5:
                q = p - fore.head
                u = q.dot(ax)
                ring.append((u, q - ax * u))

        end = max(r[0] for r in ring)  # bout ouvert, dans la manche

        def section(u):
            """Cette méthode permet de donner le centre et les demi-largeur et demi-épaisseur de l'avant-bras à la
            position u (lu à 0,06 stud du poignet au plus près : au poignet, les sommets de l'avant-bras ne font plus
            un anneau entier)."""
            u = max(u, 0.06)
            near = [perp for v, perp in ring if abs(v - u) < FOREARM_WINDOW]
            if not near:
                near = [min(ring, key=lambda r: abs(r[0] - u))[1]]
            c = sum(near, Vector()) / len(near)
            return c, max(abs((perp - c).dot(lat)) for perp in near), max(abs((perp - c).dot(dor)) for perp in near)

        for i, (p, w) in enumerate(zip(self.verts, self.weights)):
            wf = w.get("Forearm", 0.0)
            if wf <= 0:
                continue
            q = p - fore.head
            u = q.dot(ax)
            if u < -0.02:
                continue
            perp = q - ax * u
            s = smoothstep(0.05, 0.45, u)
            hw = 0.5 * (FOREARM_WIDTH[0] + (FOREARM_WIDTH[1] - FOREARM_WIDTH[0]) * s)
            hd = 0.5 * (FOREARM_DEPTH[0] + (FOREARM_DEPTH[1] - FOREARM_DEPTH[0]) * s)
            # bout ouvert resserré (dans la manche du modèle) : élargi, il entrait dans le champ du viewmodel par l'autre
            # main du clone (tests de cadrage)
            stump = 1 - FOREARM_STUMP * smoothstep(end - 0.25, end, u)
            hw, hd = hw * stump, hd * stump
            c, rx, ry = section(u)
            local = perp - c
            x, y = local.dot(lat) * hw / max(rx, 1e-3), local.dot(dor) * hd / max(ry, 1e-3)
            groove = FOREARM_GROOVE * math.exp(-((x / (0.3 * hw)) ** 2)) * smoothstep(0.06, 0.2, u)
            # styloïde du cubitus : bosse au poignet, côté auriculaire, sur le dos
            styl = 0.01 * math.exp(-(((u - 0.04) / 0.035) ** 2)) * math.exp(-(((x * ulna / hw) - 0.75) / 0.3) ** 2)
            # arête du cubitus le long du dos (os sous la peau), et bord du radius côté pouce
            ridge = 0.007 * math.exp(-(((x * ulna / hw) - 0.55) / 0.22) ** 2) * smoothstep(0.1, 0.3, u)
            ridge += 0.004 * math.exp(-(((x * ulna / hw) + 0.6) / 0.25) ** 2) * smoothstep(0.05, 0.25, u)
            ny = y - math.copysign(groove, y) + (styl + ridge) * smoothstep(-0.2, 0.3, y / hd)
            k = smoothstep(-0.02, 0.14, u)
            moved = fore.head + ax * u + perp.lerp(c + lat * x + dor * ny, k)
            self.verts[i] = p.lerp(moved, wf)
        # carpe : le poignet se resserre, plus étroit que la paume et que l'avant-bras, quel que soit l'os qui porte
        # le sommet (main ou avant-bras)
        for i, p in enumerate(self.verts):
            q = p - fore.head
            u = q.dot(ax)
            pinch = WRIST_PINCH * math.exp(-(((u - 0.04) / 0.08) ** 2))
            if pinch > 1e-3:
                radial = q - ax * u
                self.verts[i] = fore.head + ax * u + radial * (1 - pinch)

    def _back_of_hand(self):
        """Cette méthode permet de dessiner le dos de la main sous la peau : métacarpiens et tendons extenseurs en
        crêtes, creux entre eux, jointures de base saillantes ; paume creusée."""
        ns = self._normals()
        carpus = self.j("wrist.tail")
        mcps = [self.j(f"metacarpal{k}.tail") for k in range(1, 5)]
        z = Vector((0, 0, 1))
        field = []
        for p, n, w in zip(self.verts, ns, self.weights):
            wh = w.get("Hand", 0.0)
            dor = smoothstep(0.1, 0.55, n.dot(z))
            palm = smoothstep(0.2, 0.7, -n.dot(z))
            d = 0.0
            if wh > 0:
                ridge = 0.0
                for m in mcps:
                    a, b = carpus, m
                    dist, t = point_segment(Vector((p.x, p.y, 0)), Vector((a.x, a.y, 0)), Vector((b.x, b.y, 0)))
                    ridge = max(ridge, math.exp(-((dist / 0.022) ** 2)) * smoothstep(0.0, 0.35, t))
                d += wh * dor * (-0.02 + 0.04 * ridge)
                d -= wh * palm * 0.007 * smoothstep(0.1, 0.25, p.y) * smoothstep(0.42, 0.3, p.y)
            for m in mcps:
                d += 0.024 * dor * math.exp(-(((p - m).length / 0.028) ** 2))
            field.append(d)
        # lissé sur les voisins : d'un sommet à l'autre, un relief brusque fait des marches d'ombrage (constaté)
        field = self.smooth(field, 2)
        self.verts = [p + n * d for p, n, d in zip(self.verts, ns, field)]

    def _loose_skin(self):
        """Cette méthode permet de faire pendre un peu la peau desséchée : palmure lâche entre le pouce et l'index (elle
        tombe côté paume et se creuse au bord), bourrelet de peau flasque au pli du poignet, côté paume."""
        ns = self._normals()
        t2, i1 = self.bones["Thumb2"].head, self.bones["Index1"].head
        web = t2.lerp(i1, 0.5)
        fore = self.bones["Forearm"]
        ax = fore.axis
        z = Vector((0, 0, 1))
        field = []
        for p, n, w in zip(self.verts, ns, self.weights):
            d = Vector()
            share = w.get("Hand", 0.0) + w.get("Thumb1", 0.0) + w.get("Thumb2", 0.0) + w.get("Index1", 0.0)
            dist, t = point_segment(p, t2, i1)
            fall = math.exp(-((dist / WEB_REACH) ** 2)) * math.sin(math.pi * t) * share
            fall *= smoothstep(0.03, 0.0, (p - web).dot(self.bones["Hand"].axis) + 0.02)  # au bord, pas dans la paume
            d += -z * WEB_SAG * fall
            u = (p - fore.head).dot(ax)
            palm = smoothstep(0.1, 0.6, -n.dot(z))
            d += n * WRIST_FOLD * math.exp(-(((u - 0.025) / 0.02) ** 2)) * palm
            field.append(d)
        self.verts = [p + d for p, d in zip(self.verts, field)]

    def smooth(self, values, iterations, factor=0.5):
        """Cette méthode permet de lisser un champ par sommet (moyenne des voisins par arête) lorsqu'un relief
        calculé sommet par sommet doit rester doux."""
        nbr = [set() for _ in self.verts]
        for f in self.faces:
            for a, b in zip(f, f[1:] + f[:1]):
                nbr[a].add(b)
                nbr[b].add(a)
        cur = list(values)
        for _ in range(iterations):
            cur = [x + (sum(cur[j] for j in ns) / len(ns) - x) * factor if ns else x for x, ns in zip(cur, nbr)]
        return cur

    # ------------------------------------------------------------ pose (skinning linéaire)
    def world_point(self, p, w):
        """Cette méthode permet de poser un point canonique de poids `w` (pose courante, skinning linéaire)."""
        acc = Vector()
        for n, x in w.items():
            b = self.bones[n]
            acc += (self.pose_h[n] + self.pose_q[n] @ (p - b.head)) * x
        return acc

    def fk(self, wrist, hand_rot, forearm_dir, local):
        """Cette méthode permet de poser la main : poignet `wrist`, rotation monde de la main `hand_rot`, avant-bras
        vers `forearm_dir` (sans torsion au poignet : la pronation est portée par l'avant-bras), rotations monde
        `local[os]` des doigts (autour de leur tête, composées le long de la chaîne)."""
        self.pose_q["Hand"] = hand_rot
        self.pose_h["Hand"] = wrist.copy()
        f0 = hand_rot @ self.bones["Forearm"].axis
        swing = f0.rotation_difference(forearm_dir.normalized()).to_matrix()
        self.pose_q["Forearm"] = swing @ hand_rot
        self.pose_h["Forearm"] = wrist.copy()
        for d in DIGITS:
            for k in (1, 2, 3):
                b = self.bones[f"{d}{k}"]
                par = b.parent
                pb = self.bones[par]
                self.pose_h[b.name] = self.pose_h[par] + self.pose_q[par] @ (b.head - pb.head)
                self.pose_q[b.name] = local.get(b.name, Matrix.Identity(3)) @ self.pose_q[par]

    def joint_world(self, name, end="head"):
        """Cette méthode permet de donner la tête (ou la queue) posée d'un os."""
        b = self.bones[name]
        if end == "head":
            return self.pose_h[name].copy()
        return self.pose_h[name] + self.pose_q[name] @ (b.tail - b.head)

    def posed(self):
        """Cette méthode permet de donner tous les sommets posés."""
        return [self.world_point(p, w) for p, w in zip(self.verts, self.weights)]

    def flipped_faces(self, posed):
        """Cette méthode permet de compter les faces que la pose retourne (normale posée opposée à la normale
        canonique tournée par l'os principal de la face) lorsqu'on contrôle le skinning."""
        count = 0
        for f in self.faces:
            acc = {}
            for i in f:
                for n, x in self.weights[i].items():
                    acc[n] = acc.get(n, 0.0) + x
            bone = max(acc.items(), key=lambda kv: kv[1])[0]
            n0 = self.pose_q[bone] @ _normal([self.verts[i] for i in f])
            if n0.dot(_normal([posed[i] for i in f])) < 0:
                count += 1
        return count

    def owned(self, names):
        """Cette méthode permet de lister les sommets dont l'os principal est dans `names`."""
        out = []
        for i, w in enumerate(self.weights):
            if max(w.items(), key=lambda kv: kv[1])[0] in names:
                out.append(i)
        return out


def rotation(axis, angle):
    """Cette méthode permet de donner la matrice de rotation (3x3) d'un angle (radians) autour d'un axe."""
    return Matrix.Rotation(angle, 3, axis.normalized())


# ---------------------------------------------------------------- prise du manche (main droite)
# écart visé entre la peau et le cuir (stud, négatif : la chair presse le cuir) ; contrôlé par checks.grip_contact
GRIP_TARGET = 0.003
# roulis de la main autour de son grand axe (degrés) : la main est creusée, l'auriculaire plus bas dans la paume ;
# sans roulis, il vise l'intérieur du manche au lieu de passer à côté (mesuré)
GRIP_ROLL = 0.0
# jour entre la paume et le cuir, près des jointures (stud) : collée, la base des doigts ne plie que de 10° avant
# d'appuyer (mesuré) ; un peu écartée, elle plie franchement et les coussinets prennent le manche
GRIP_PALM_GAP = 0.035
# pente de la paume le long du manche (composante de la direction poignet -> jointures, < 0 : vers le pommeau) : elle
# suit un peu l'avant-bras, qui descend vers la prise (poignet moins cassé)
GRIP_RISE = -0.2
# pente des doigts le long du manche (produit scalaire avec l axe) : doigts pas en rangée parfaite, l index monte et
# l auriculaire descend
GRIP_SLOPE = {"Index": 0.22, "Middle": 0.05, "Ring": -0.1, "Pinky": -0.24}


def bisect(fn, lo, hi, iters=24):
    """Cette méthode permet de trouver un zéro de `fn` entre lo et hi (signes opposés) par dichotomie."""
    flo = fn(lo)
    for _ in range(iters):
        mid = (lo + hi) / 2
        fm = fn(mid)
        if (fm > 0) == (flo > 0):
            lo, flo = mid, fm
        else:
            hi = mid
    return (lo + hi) / 2


class Grip:
    """Manche à serrer : centre et axe de la prise, rayon du cuir."""

    def __init__(self, centre, axis, radius):
        """Cette méthode permet de décrire la prise lorsqu'on pose la main sur le manche."""
        self.c = centre
        self.ax = axis.normalized()
        self.r = radius

    def gap(self, p):
        """Cette méthode permet de donner l'écart d'un point à la surface du cuir (négatif : dedans)."""
        q = p - self.c
        return (q - self.ax * q.dot(self.ax)).length - self.r

    def radial(self, p):
        """Cette méthode permet de donner la direction qui part de l'axe du manche vers un point."""
        q = p - self.c
        return (q - self.ax * q.dot(self.ax)).normalized()


def min_gap(hand, grip, ids):
    """Cette méthode permet de donner le plus petit écart au cuir des sommets `ids` dans la pose courante."""
    return min(grip.gap(hand.world_point(hand.verts[i], hand.weights[i])) for i in ids)


def grip_frame(grip, wrist, alpha):
    """Cette méthode permet de donner la rotation de la main qui serre le manche, poignet fixe : rangée des jointures
    le long du manche (auriculaire vers le pommeau, doigts qui plient autour de l'axe), paume tournée de `alpha`
    (radians) depuis la direction poignet -> axe ; le dos de la main regarde hors du manche."""
    inward = -grip.radial(wrist)
    tangent = grip.ax.cross(inward)
    best = None
    for sgn in (1.0, -1.0):
        yp = inward * math.cos(alpha) + tangent * math.sin(alpha) * sgn
        y = (yp + grip.ax * GRIP_RISE).normalized()
        x = -grip.ax
        x = (x - y * x.dot(y)).normalized()
        knuckle = wrist + y * PALM_LEN
        if grip.radial(knuckle).dot(x.cross(y)) > 0:
            x = rotation(y, math.radians(GRIP_ROLL)) @ x  # roulis : le côté de l'auriculaire s'écarte du manche
            best = Matrix((x, y, x.cross(y))).transposed()
    return best


def place_on_grip(hand, grip, wrist, forearm_dir):
    """Cette méthode permet de tourner la paume vers le manche jusqu'à GRIP_PALM_GAP du cuir (près des jointures : le
    poignet est loin du manche, le talon de la paume s'en écarte) ; renvoie (rotation de la main, angle de la paume
    en degrés)."""
    palm_ids = hand.owned({"Hand"})

    def palm_gap(alpha):
        """Cette méthode permet de mesurer l'écart de la paume au cuir pour un angle de la paume."""
        hand.fk(wrist, grip_frame(grip, wrist, alpha), forearm_dir, {})
        return min_gap(hand, grip, palm_ids) - GRIP_PALM_GAP

    alpha = bisect(palm_gap, 0.0, math.radians(40), iters=20)
    return grip_frame(grip, wrist, alpha), math.degrees(alpha)


# flexion permise à chaque jointure d'un doigt long qui serre (degrés : base MCP, milieu PIP, bout DIP) : une vraie
# main plie aux jointures, phalanges droites ; la phalange distale ne touche pas le manche. La base plie peu : la paume
# touche le cuir près des jointures et les phalanges, deux fois plus longues que le rayon du manche, y appuient dès
# 30 à 45° (60 à 80° décollaient la paume de 0,12 stud et les doigts n'entouraient plus le manche : mesuré)
GRIP_FLEX_RANGE = ((25.0, 80.0), (80.0, 100.0), (20.0, 50.0))
# poids d'un degré hors des bornes face à l'écart des coussinets au cuir (stud par degré)
GRIP_ANGLE_COST = 0.0006
# contact d'un coussinet : écart au cuir toléré (stud) et enfoncement toléré (stud)
GRIP_CONTACT_TOL = 0.005
GRIP_SINK_OK = 0.01
# flexion du bout (DIP) par doigt : l'auriculaire plus serré, l'index plus ouvert ; le bout du doigt dépasse en crochet
GRIP_DIP = {"Index": 24.0, "Middle": 28.0, "Ring": 38.0, "Pinky": 46.0}
# enroulement maximal d'un doigt autour de l'axe du manche (degrés, de la jointure de base au bout du doigt)
GRIP_WRAP_MAX = 220.0
# enroulement minimal (degrés) : sans lui, l'auriculaire, court et bas dans la paume, se repliait sous la paume au
# lieu de faire le tour du manche (constaté)
GRIP_WRAP_MIN = 150.0
# flexion du bout du pouce posé sur l'index (degrés, point de départ de la recherche)
THUMB_TIP_FLEX = 20.0
# où le pouce se pose sur l'index : position le long de sa phalange distale (0 : jointure), hauteur au-dessus de l'os
# (chair de l'index + chair du pouce, stud)
THUMB_ON_INDEX = 0.25
THUMB_PAD = 0.05
# rotation du métacarpien du pouce au-delà de laquelle la pose est pénalisée (degrés) : la chair de l'éminence
# thénar suit le métacarpien
THUMB_CMC_MAX = 55.0


def flex_axis(hand, name):
    """Cette méthode permet de donner l'axe de flexion d'une phalange posée (son axe latéral, orienté pour qu'un angle
    positif plie le doigt vers la paume)."""
    q = hand.pose_q[name]
    b = hand.bones[name]
    fd = q @ b.axis
    zw = q @ Vector((0, 0, 1))
    # perpendiculaire à la phalange, dans le plan de la main (un doigt écarté plie dans son propre plan)
    xw = fd.cross(zw).normalized()
    return xw if (rotation(xw, 0.3) @ fd).dot(zw) < fd.dot(zw) else -xw


def wrap_angle(grip, points):
    """Cette méthode permet de mesurer l'angle (degrés) dont une ligne brisée tourne autour de l'axe du manche."""
    total = 0.0
    for a, b in zip(points, points[1:]):
        ra, rb = grip.radial(a), grip.radial(b)
        total += math.degrees(math.atan2(grip.ax.dot(ra.cross(rb)), ra.dot(rb)))
    return abs(total)


def contact_angle(gap_at, lo, hi, step=2.0):
    """Cette méthode permet de trouver la plus petite flexion (degrés, entre lo et hi) où une phalange touche le cuir
    (`gap_at` passe sous zéro), par balayage puis dichotomie (l'écart n'est pas monotone : une phalange trop pliée
    repasse de l'autre côté du manche) ; renvoie (angle, contact) : lo si elle touche déjà, hi si jamais."""
    if gap_at(lo) <= 0:
        return lo, False
    prev = lo
    a = lo + step
    while a <= hi + 1e-9:
        if gap_at(a) <= 0:
            return bisect(gap_at, prev, a, iters=16), True
        prev, a = a, a + step
    return hi, False


def curl_finger(hand, grip, wrist, rot, forearm_dir, local, d, bounds=GRIP_FLEX_RANGE):
    """Cette méthode permet d'enrouler un doigt long sur le manche, angles nets aux jointures (phalanges droites) : le
    doigt est tourné à sa base (pente GRIP_SLOPE), puis la flexion de la base et du milieu est cherchée ensemble (grille
    puis affinage) pour que les coussinets des deux phalanges appuient sur le cuir, angles dans `bounds` autant que le
    contact le permet, enroulement sous GRIP_WRAP_MAX ; le bout plie de GRIP_DIP sans toucher ; renvoie (angles en
    degrés, contact atteint)."""
    names = [f"{d}{k}" for k in (1, 2, 3)]
    for n in names:
        local.pop(n, None)
    hand.fk(wrist, rot, forearm_dir, local)
    zw = rot @ Vector((0, 0, 1))
    head = hand.joint_world(names[0])
    dir0 = hand.joint_world(names[0], "tail") - head

    def slope(a):
        """Cette méthode permet de mesurer la pente du doigt le long du manche pour une rotation de base."""
        return (rotation(zw, a) @ dir0).normalized().dot(grip.ax) - GRIP_SLOPE[d]

    base = rotation(zw, bisect(slope, -1.2, 1.2)) if slope(-1.2) * slope(1.2) < 0 else Matrix.Identity(3)
    ids = [hand.owned({n}) for n in names]

    def apply(mcp, pip):
        """Cette méthode permet de plier le doigt de `mcp` et `pip` degrés (bout de GRIP_DIP)."""
        local[names[0]] = base
        local.pop(names[1], None)
        local.pop(names[2], None)
        for n, deg in zip(names, (mcp, pip, GRIP_DIP[d])):
            hand.fk(wrist, rot, forearm_dir, local)
            local[n] = rotation(flex_axis(hand, n), math.radians(deg)) @ local.get(n, Matrix.Identity(3))
        hand.fk(wrist, rot, forearm_dir, local)

    def outside(x, lo, hi):
        """Cette méthode permet de mesurer de combien un angle sort de ses bornes (degrés)."""
        return max(0.0, lo - x, x - hi)

    def cost(mcp, pip):
        """Cette méthode permet de noter une flexion : coussinets loin du cuir ou enfoncés, bout enfoncé, angles hors
        bornes et enroulement au-delà de la limite pénalisés."""
        apply(mcp, pip)
        g1, g2, g3 = (min_gap(hand, grip, i) for i in ids)
        pts = [hand.joint_world(names[0]), hand.joint_world(names[1]), hand.joint_world(names[2]),
               hand.joint_world(names[2], "tail")]
        c = abs(g1 - GRIP_TARGET) + abs(g2 - GRIP_TARGET) + 3 * max(0.0, -g3 - 0.002)
        c += GRIP_ANGLE_COST * (outside(mcp, *bounds[0]) + outside(pip, *bounds[1]))
        wrap = wrap_angle(grip, pts)
        c += 0.002 * max(0.0, wrap - GRIP_WRAP_MAX) + 0.002 * max(0.0, GRIP_WRAP_MIN - wrap)
        return c

    best = min(((cost(m, q), m, q) for m in range(-20, 91, 5) for q in range(20, 121, 5)), key=lambda r: r[0])
    c, mcp, pip = best
    step = 2.5
    while step > 0.3:
        moved = False
        for dm, dq in ((step, 0), (-step, 0), (0, step), (0, -step)):
            cq = cost(mcp + dm, pip + dq)
            if cq < c:
                c, mcp, pip, moved = cq, mcp + dm, pip + dq, True
        if not moved:
            step /= 2
    apply(mcp, pip)
    g1, g2 = (min_gap(hand, grip, i) for i in ids[:2])
    ok = all(-GRIP_SINK_OK <= g - GRIP_TARGET <= GRIP_CONTACT_TOL for g in (g1, g2))
    return [round(mcp, 1), round(pip, 1), GRIP_DIP[d]], ok


def rest_thumb(hand, grip, wrist, rot, forearm_dir, local):
    """Cette méthode permet de poser le pouce lorsque les doigts serrent déjà le manche : il fait le tour du manche par
    l'autre côté et vient se poser sur le dos de l'index, à l'endroit le plus proche qu'il atteint (le début de la
    phalange distale : la phalange moyenne est de l'autre côté du manche, hors de portée) ; pose cherchée sur une grille
    puis affinée (rotation du métacarpien bornée, pas d'enfoncement dans le cuir) ; renvoie l'écart final (stud) entre
    le coussinet du pouce et sa cible."""
    hand.fk(wrist, rot, forearm_dir, local)
    ih, it = hand.joint_world("Index3"), hand.joint_world("Index3", "tail")
    idor = hand.pose_q["Index3"] @ Vector((0, 0, 1))
    idor = (idor - (it - ih).normalized() * idor.dot((it - ih).normalized())).normalized()
    target = ih.lerp(it, THUMB_ON_INDEX) + idor * THUMB_PAD
    tb = hand.bones["Thumb3"]
    ids = hand.owned({"Thumb2", "Thumb3"})[::2]
    zh = rot @ Vector((0, 0, 1))
    x1 = flex_axis(hand, "Thumb1")
    t1 = (hand.joint_world("Thumb1", "tail") - hand.joint_world("Thumb1")).normalized()

    def apply(p):
        """Cette méthode permet de poser le pouce pour des angles (lacet, flexion, roulis du métacarpien ; flexion
        des deux phalanges), en degrés."""
        yaw, pitch, roll, a2, a3 = p
        local["Thumb1"] = (rotation(zh, math.radians(yaw)) @ rotation(x1, math.radians(pitch))
                           @ rotation(t1, math.radians(roll)))
        local.pop("Thumb2", None)
        local.pop("Thumb3", None)
        hand.fk(wrist, rot, forearm_dir, local)
        local["Thumb2"] = rotation(flex_axis(hand, "Thumb2"), math.radians(a2))
        hand.fk(wrist, rot, forearm_dir, local)
        local["Thumb3"] = rotation(flex_axis(hand, "Thumb3"), math.radians(a3))
        hand.fk(wrist, rot, forearm_dir, local)

    def cost(p):
        """Cette méthode permet de noter une pose du pouce : distance du coussinet à sa cible, enfoncement dans le cuir
        et rotation du métacarpien au-delà de THUMB_CMC_MAX pénalisés."""
        apply(p)
        pad = hand.joint_world("Thumb3") + hand.pose_q["Thumb3"] @ (tb.axis * tb.length * 0.55)
        sink = max(0.0, -min_gap(hand, grip, ids) - 0.003)
        cmc = math.degrees(Matrix.Identity(3).to_quaternion().rotation_difference(
            local["Thumb1"].to_quaternion()).angle)
        return (pad - target).length + 10 * sink + 0.002 * max(0.0, cmc - THUMB_CMC_MAX)

    best = None
    for yaw in range(-60, 61, 15):
        for pitch in range(0, 76, 15):
            for roll in range(-45, 46, 15):
                for a2 in range(0, 61, 15):
                    p = (yaw, pitch, roll, a2, THUMB_TIP_FLEX)
                    c = cost(p)
                    if best is None or c < best[0]:
                        best = (c, p)
    c, p = best
    step = 8.0
    while step > 0.5:  # descente de coordonnées
        moved = False
        for k in range(5):
            for sgn in (1, -1):
                q = list(p)
                q[k] += sgn * step
                cq = cost(q)
                if cq < c:
                    c, p, moved = cq, tuple(q), True
        if not moved:
            step /= 2
    apply(p)
    pad = hand.joint_world("Thumb3") + hand.pose_q["Thumb3"] @ (tb.axis * tb.length * 0.55)
    GRIP_REPORT["thumb_angles"] = [round(v, 1) for v in p]
    return (pad - target).length


# angles de la dernière prise posée (degrés par doigt : base, milieu, bout), enroulement autour du manche, contacts et
# écart du pouce à sa cible ; lus par checks.py et les mesures
GRIP_REPORT = {}


def grip_pose(hand, grip, wrist, forearm_dir):
    """Cette méthode permet de poser la main droite serrée sur le manche : paume tournée vers le cuir, doigts pliés aux
    jointures (coussinets sur le cuir, bouts en crochet), pouce qui fait le tour par l'autre côté et se pose sur
    l'index ; renvoie la rotation de la main et celles des doigts."""
    rot, alpha = place_on_grip(hand, grip, wrist, forearm_dir)
    local = {}
    GRIP_REPORT.clear()
    GRIP_REPORT["palm_angle"] = round(alpha, 1)
    for d in FINGERS:
        angles, ok = curl_finger(hand, grip, wrist, rot, forearm_dir, local, d)
        GRIP_REPORT[d] = {"flex": angles, "contact": ok}
    GRIP_REPORT["thumb_gap"] = round(rest_thumb(hand, grip, wrist, rot, forearm_dir, local), 4)
    hand.fk(wrist, rot, forearm_dir, local)
    for d in FINGERS:
        pts = [hand.joint_world(f"{d}1"), hand.joint_world(f"{d}2"), hand.joint_world(f"{d}3"),
               hand.joint_world(f"{d}3", "tail")]
        GRIP_REPORT[d]["wrap"] = round(wrap_angle(grip, pts), 1)
    return rot, local


# ---------------------------------------------------------------- main gauche détendue
# flexion de chaque phalange (degrés, base -> bout) : doigts mi-pliés, de plus en plus vers l'auriculaire
RELAX_FLEX = {"Index": (16, 30, 22), "Middle": (20, 34, 24), "Ring": (25, 38, 26), "Pinky": (30, 42, 28),
              "Thumb": (14, 18, 18)}
# écartement à la base (degrés, autour du dos de la main ; + vers le pouce)
RELAX_SPREAD = {"Index": -9, "Middle": 0, "Ring": -3, "Pinky": -8, "Thumb": -20}


def relaxed_pose(hand, wrist, rot, forearm_dir):
    """Cette méthode permet de poser une main détendue : doigts mi-pliés vers la paume, un peu écartés ; renvoie les
    rotations des doigts."""
    local = {}
    zw = rot @ Vector((0, 0, 1))
    for d in DIGITS:
        for k in (1, 2, 3):
            name = f"{d}{k}"
            hand.fk(wrist, rot, forearm_dir, local)
            head = hand.joint_world(name)
            fd = (hand.joint_world(name, "tail") - head).normalized()
            curl = zw.cross(fd)  # tourner autour de cet axe rapproche le doigt de la paume
            r = rotation(curl, -math.radians(RELAX_FLEX[d][k - 1]))
            if (r @ fd).dot(zw) > fd.dot(zw):
                r = rotation(curl, math.radians(RELAX_FLEX[d][k - 1]))
            if k == 1:
                # autour du dos, un angle positif écarte vers le pouce à droite, vers l'auriculaire à gauche
                r = r @ rotation(zw, math.radians(RELAX_SPREAD[d]) * hand.side)
            local[name] = r @ local.get(name, Matrix.Identity(3))
    hand.fk(wrist, rot, forearm_dir, local)
    return local


# ---------------------------------------------------------------- griffes
# Ongles cornés (#109, itération 2) : base aussi large que le bout du doigt, épaisse, section en tuile, recourbés vers
# la paume ; ils dépassent du bout du doigt d'un tiers de phalange distale environ, pointe émoussée ou ébréchée.
CLAW_SEGS = 12  # sommets autour : 7 sur le dessus bombé (le quatrième sur l'arête), 5 dessous (creux de la tuile)
CLAW_ON = 5  # anneaux sur le bout du doigt (de la cuticule, à mi-phalange, au bout de la chair)
CLAW_FREE = 3  # anneaux de la partie libre, au-delà du bout du doigt
CLAW_WIDTH = (0.028, 0.036)  # largeur de la base (stud), bornes : celle du bout du doigt
CLAW_HEIGHT = 0.6  # hauteur de la section / largeur
CLAW_CURL = 0.45  # chute de la pointe vers la paume / longueur libre
# partie libre au-delà du bout du doigt (stud) et ébréchure du bout (amplitude, stud) par côté et par doigt : longueurs
# irrégulières (± 20 %), l'annulaire droit et l'index gauche cassés court
CLAW_FREE_LEN = {
    1: {"Thumb": (0.048, 0.004), "Index": (0.056, 0.003), "Middle": (0.06, 0.004), "Ring": (0.02, 0.009),
        "Pinky": (0.044, 0.005)},
    -1: {"Thumb": (0.05, 0.004), "Index": (0.022, 0.008), "Middle": (0.058, 0.003), "Ring": (0.052, 0.005),
         "Pinky": (0.04, 0.004)},
}


def surface_dist(bvh, origin, direction, fallback):
    """Cette méthode permet de mesurer la distance d'un point intérieur à la peau dans une direction (rayon), ou
    `fallback` si le rayon ne la touche pas."""
    hit = bvh.ray_cast(origin, direction, 0.2)
    return (hit[0] - origin).length if hit[0] is not None else fallback


def claw_section(c, t_dir, up, w, h, thick):
    """Cette méthode permet de dessiner la section en tuile d'un ongle autour du point `c` (milieu du dessus) : dessus
    bombé de demi-largeur `w` et de flèche `h`, dessous creux qui suit la voûte, épaisseur `thick` au milieu."""
    u = (up - t_dir * up.dot(t_dir)).normalized()
    lt = t_dir.cross(u)
    base = c - u * h  # corde du dessus
    ring = []
    for i in range(7):  # dessus, d'un bord à l'autre
        th = math.pi * i / 6
        ring.append(base + lt * (w * math.cos(th)) + u * (h * math.sin(th)))
    for j in range(1, 6):  # dessous, retour par le creux
        th = math.pi * (1 - j / 6)
        ring.append(base + lt * (0.8 * w * math.cos(th)) + u * (0.75 * h * math.sin(th) - thick))
    return ring


def claw_rings(hand, bvh, d):
    """Cette méthode permet de dessiner la griffe d'un doigt posé : ongle corné en tuile qui naît sous la peau à
    mi-phalange distale, couvre le dos du bout du doigt puis le prolonge d'un tiers de phalange en se recourbant vers
    la paume, bout émoussé ou cassé net ; renvoie (anneaux, bout du doigt, direction, dos de l'ongle, mesures)."""
    name = f"{d}3"
    head, tail = hand.joint_world(name), hand.joint_world(name, "tail")
    fd = (tail - head).normalized()
    z = hand.pose_q[name] @ Vector((0, 0, 1))
    up = (z - fd * z.dot(fd)).normalized()
    lat = fd.cross(up)
    length = (tail - head).length
    free, jag = CLAW_FREE_LEN[1 if hand.side > 0 else -1][d]
    wn = surface_dist(bvh, head.lerp(tail, 0.65), lat, 0.016)
    w = max(CLAW_WIDTH[0] / 2, min(CLAW_WIDTH[1] / 2, 0.95 * wn))
    # bout de la chair : le rayon le long du doigt, depuis l'intérieur de la phalange
    end = length * 0.8 + surface_dist(bvh, head.lerp(tail, 0.8), fd, length * 0.25)
    rows = []
    last_r = None
    for m in range(CLAW_ON):
        a = length * 0.5 + (end - length * 0.5 - 0.004) * m / (CLAW_ON - 1)
        p = head + fd * a
        r = surface_dist(bvh, p, up, last_r or 0.015) if a < end - 0.01 else 0.0
        # l'ongle ne suit pas l'arrondi du bout de la chair : il reste haut et la couvre jusqu'au bout
        if last_r is not None:
            r = max(r, last_r - 0.003)
        last_r = r
        k = m / (CLAW_ON - 1)
        ww = w * (0.8 + 0.2 * smoothstep(0.0, 0.4, k))
        hh = CLAW_HEIGHT * 2 * ww - 0.006
        # la racine (cuticule) s'enfonce dans la peau : pas de marche entre la chair et la corne
        sink = 0.007 * (1 - smoothstep(0.0, 0.3, k))
        rows.append((p + up * (r - sink + 0.0025), ww, hh, 0.006, 0.5 * k))
    tip = head + fd * end + up * (last_r - 0.004)
    for m in range(1, CLAW_FREE + 1):
        s = m / CLAW_FREE
        c = tip + fd * (free * s) - up * (CLAW_CURL * free * s * s)
        ww = w * (1 - 0.4 * s)
        hh = (CLAW_HEIGHT * 2 * w - 0.006) * (1 - 0.35 * s)
        rows.append((c, ww, hh, 0.006 * (1 - 0.3 * s), 0.5 + 0.5 * s))
    rnd = random.Random(f"{hand.side}{d}")
    out, ts = [], []
    for k, (c, ww, hh, thick, t) in enumerate(rows):
        nxt = rows[min(k + 1, len(rows) - 1)][0]
        prv = rows[max(k - 1, 0)][0]
        t_dir = (nxt - prv).normalized()
        ring = claw_section(c, t_dir, up, ww, hh, thick)
        if k == len(rows) - 1:  # bout ébréché : chaque sommet du bord recule d'une quantité irrégulière
            ring = [q - t_dir * (jag * rnd.random()) for q in ring]
        out.append(ring)
        ts.append(t)
    return out, tip, fd, up, {"free": free, "width": 2 * w, "height": CLAW_HEIGHT * 2 * w, "t": ts}
