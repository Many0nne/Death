"""Avant-bras et main anatomiques de la Mort (#109), tirés d'une vraie main modélisée : le maillage de base hm08 de
MakeHuman (CC0, extrait par tools/blender/fetch_makehuman.py dans assets/meshes/makehuman/hm08_arm_r.obj), au lieu
de doigts en chapelets de sphères.

Étapes, toutes par script (rejouables) :
1. repère canonique de la main (origine au poignet, Y vers la jointure du majeur, Z côté dos, X côté auriculaire pour
   la droite), mise à l'échelle (paume de PALM_LEN stud) ; la main gauche est le miroir de la droite ;
2. poids d'os d'après les segments du squelette MakeHuman (avant-bras, main = carpe et métacarpiens, trois phalanges
   par doigt), calculés sur la forme d'origine, doigts bien séparés ;
3. proportions de spectre : avant-bras allongé (FOREARM), doigts très allongés (STRETCH) ; puis (#115) le squelette
   d'abord : os de la main et de l'avant-bras d'après une référence anatomique (death/skeleton.py), peau tendue
   dessus en coque mince (épaisseur et part de chair gardée réglées par zone), lit et replis des ongles ;
4. pose par os (skinning linéaire) : la droite serre le manche (doigts enroulés par un solveur de contact, pouce
   refermé par-dessus l'index), la gauche détendue, doigts mi-pliés ;
5. ongles : plaque de corne enchâssée sur le dessus de la phalange distale, prolongée en griffe recourbée.

Unités : stud. Les os gardent les noms du rig (`R_Forearm`, `R_Hand`, `R_Index1`... `R_Thumb3`), têtes aux vraies
articulations de la forme posée.
"""

import math
import os
import random

from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from lib.mesh import smoothstep

from . import skeleton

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
# chair (#115) : la peau est tendue sur les os de death/skeleton.py (épaisseur et part de chair gardée réglées là) ;
# l'avant-bras déborde de la manche d'ombre du viewmodel (rayon 0,075) jusqu'à la vraie manche de #111 (accepté)
FOREARM_STUMP = 0.6  # resserrement du bout ouvert, vers le coude (dans la manche du modèle)
# peau qui pend : palmure lâche entre le pouce et l'index (chute côté paume, portée autour du segment, stud) et
# bourrelet de peau flasque au pli du poignet, côté paume (stud)
WEB_SAG = 0.006
WEB_REACH = 0.03
WRIST_FOLD = 0.004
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

    # ------------------------------------------------------------ proportions, os et peau tendue
    def reshape(self, forearm_len):
        """Cette méthode permet d'allonger l'avant-bras (jusqu'à `forearm_len`) et les doigts, de construire les os de
        la main (death/skeleton.py) et d'y tendre la peau en coque mince ; met à jour sommets et os."""
        before = list(self.verts)
        bones = self.bones
        fore = bones["Forearm"]
        s_fore = forearm_len / fore.length
        new_head = {"Hand": bones["Hand"].head.copy(), "Forearm": fore.head.copy()}
        funcs = {"Hand": lambda p: p.copy()}

        def stretch_fn(b, s, head2):
            """Cette méthode permet de donner la déformation d'un os : allongé de `s` au-delà de sa tête, tête déplacée
            en `head2` (la chair est reprise ensuite par la coque sur les os)."""
            ax = b.axis

            def fn(p):
                """Cette méthode permet de déformer un point porté par l'os."""
                q = p - b.head
                a = q.dot(ax)
                along = s * a if a > 0 else a
                return head2 + ax * along + (q - ax * a)

            return fn

        funcs["Forearm"] = stretch_fn(fore, s_fore, fore.head)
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
                funcs[b.name] = stretch_fn(b, STRETCH[d][k - 1], h2)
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
        # le squelette d'abord, puis la peau tendue dessus
        self.skeleton = skeleton.Skeleton(self)
        self.shell_report = skeleton.shrink(self, self.skeleton, self._normals())
        self._stump()
        self._loose_skin()
        # lit et replis des ongles, puis arbre de recherche de la peau canonique (pose des ongles)
        nail_folds(self, BVHTree.FromPolygons(self.verts, self.faces))
        self.bvh = BVHTree.FromPolygons(self.verts, self.faces)
        # relief des os, cuit dans la couleur (crêtes claires, creux sombres) : attribut `relief` de la pièce
        self.relief = skeleton.relief(self, self.skeleton)
        self.reshape_flips = sum(1 for f in self.faces if _normal([before[i] for i in f]).dot(
            _normal([self.verts[i] for i in f])) < 0)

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

    def _stump(self):
        """Cette méthode permet de resserrer le bout ouvert de l'avant-bras, vers le coude (caché dans la manche du
        modèle) : élargi, il entrait dans le champ du viewmodel par l'autre main d'un clone (tests de cadrage)."""
        fore = self.bones["Forearm"]
        ax = fore.axis
        us = [(p - fore.head).dot(ax) for p in self.verts]
        end = max(u for u, w in zip(us, self.weights) if w.get("Forearm", 0) > 0.5)
        for i, (p, u) in enumerate(zip(self.verts, us)):
            k = FOREARM_STUMP * smoothstep(end - 0.25, end, u)
            if k > 0:
                q = p - fore.head
                self.verts[i] = fore.head + ax * u + (q - ax * u) * (1 - k)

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
GRIP_TARGET = 0.004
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
GRIP_SLOPE = {"Index": 0.26, "Middle": 0.06, "Ring": -0.18, "Pinky": -0.36}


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
# flexion du bout (DIP) : cherchée avec la base et le milieu (#115, itération 2) pour poser le bout du doigt sur le
# cuir, dans ces bornes (degrés) ; la griffe recourbée reste au-dessus du cuir d'au moins GRIP_CLAW_CLEAR (stud)
GRIP_DIP_RANGE = (10.0, 65.0)
# au-delà, la peau du bout du doigt se replie (faces retournées à 85°, constaté) : pénalité forte (par degré)
GRIP_DIP_HARD = 0.01
GRIP_CLAW_CLEAR = 0.003
# la griffe se couche sur le cuir (pointe à moins de GRIP_CLAW_REST, stud) au lieu de pointer dans le vide comme un
# piquant ajouté ; poids de cet écart
GRIP_CLAW_REST = 0.012
GRIP_CLAW_WEIGHT = 0.15
# poids du contact du bout du doigt face à celui de la base et du milieu (il se pose, il n'appuie pas)
GRIP_TIP_WEIGHT = 0.3
# jeu toléré sur le coussinet de la base et du milieu avant une pénalité forte (stud)
GRIP_PAD_SLACK = 0.0005
# départs de la descente qui affine la flexion d'un doigt (les meilleurs de la grille)
GRIP_STARTS = 8
# enroulement maximal d'un doigt autour de l'axe du manche (degrés, de la jointure de base au bout du doigt)
GRIP_WRAP_MAX = 220.0
# prise en cascade (#115, itération 2 : quatre anneaux pareils se lisaient comme des ressorts) : enroulement maximal
# décroissant de l'index à l'auriculaire (degrés), préféré (poids par degré au-delà) sans passer avant le contact des
# coussinets
GRIP_WRAP_BY_FINGER = {"Index": 219.0, "Middle": 208.0, "Ring": 196.0, "Pinky": 172.0}
GRIP_CASCADE_COST = 0.0015
# enroulement minimal (degrés) : sans lui, l'auriculaire, court et bas dans la paume, se repliait sous la paume au
# lieu de faire le tour du manche (constaté)
GRIP_WRAP_MIN = 150.0
# flexion du bout du pouce (degrés, point de départ de la recherche)
THUMB_TIP_FLEX = 20.0
# pouce refermé par-dessus l'index et le majeur (#115), comme dans un poing serré : son coussinet se pose sur le dos de
# l'index, son bout sur le dos du majeur, chacun à cette position le long de la phalange distale (0 : jointure) et à
# cette hauteur au-dessus de l'os (peau du doigt + pulpe du pouce, stud)
THUMB_ON_FINGER = 0.45
THUMB_PAD = 0.024
# écart minimal entre l'os du pouce et l'os d'un doigt (stud) : en deçà, le pouce entre dans la rangée des doigts
THUMB_CLEAR = 0.022
# départs de la descente qui affine la pose du pouce (les meilleurs de la grille)
THUMB_STARTS = 6
# rotation du métacarpien du pouce au-delà de laquelle la pose est pénalisée (degrés) : la chair de l'éminence
# thénar suit le métacarpien
THUMB_CMC_MAX = 55.0
# extension maximale des phalanges du pouce vers le dos (degrés, négatif)
THUMB_HYPEREXT = -10.0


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


def curl_finger(hand, grip, wrist, rot, forearm_dir, local, d, bounds=GRIP_FLEX_RANGE, claw=None):
    """Cette méthode permet d'enrouler un doigt long sur le manche, angles nets aux jointures (phalanges droites) : le
    doigt est tourné à sa base (pente GRIP_SLOPE), puis la flexion de la base, du milieu et du bout est cherchée
    ensemble (grille puis affinage) pour que les coussinets des trois phalanges appuient sur le cuir (bout du doigt
    posé), angles dans `bounds` autant que le contact le permet, enroulement sous GRIP_WRAP_BY_FINGER (cascade), griffe
    (points canoniques `claw`) hors du cuir ; renvoie (angles en degrés, contact atteint)."""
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
    wrap_max = GRIP_WRAP_BY_FINGER.get(d, GRIP_WRAP_MAX)
    claw = claw or []

    def apply(mcp, pip, dip):
        """Cette méthode permet de plier le doigt de `mcp`, `pip` et `dip` degrés."""
        local[names[0]] = base
        local.pop(names[1], None)
        local.pop(names[2], None)
        for n, deg in zip(names, (mcp, pip, dip)):
            hand.fk(wrist, rot, forearm_dir, local)
            local[n] = rotation(flex_axis(hand, n), math.radians(deg)) @ local.get(n, Matrix.Identity(3))
        hand.fk(wrist, rot, forearm_dir, local)

    def outside(x, lo, hi):
        """Cette méthode permet de mesurer de combien un angle sort de ses bornes (degrés)."""
        return max(0.0, lo - x, x - hi)

    def claw_gap():
        """Cette méthode permet de mesurer l'écart au cuir de la griffe posée (point le plus proche)."""
        if not claw:
            return 1.0
        return min(grip.gap(hand.world_point(q, {names[2]: 1.0})) for q in claw)

    def cost(a):
        """Cette méthode permet de noter une flexion : coussinets loin du cuir ou enfoncés, griffe dans le cuir, angles
        hors bornes et enroulement au-delà de la limite du doigt pénalisés."""
        mcp, pip, dip = a
        apply(mcp, pip, dip)
        g1, g2, g3 = (min_gap(hand, grip, i) for i in ids)
        pts = [hand.joint_world(names[0]), hand.joint_world(names[1]), hand.joint_world(names[2]),
               hand.joint_world(names[2], "tail")]
        c = abs(g1 - GRIP_TARGET) + abs(g2 - GRIP_TARGET) + GRIP_TIP_WEIGHT * abs(g3 - GRIP_TARGET)
        # la base et le milieu appuient d'abord (contrôle checks.grip_contact), la cascade et les bouts ensuite
        c += 2 * (max(0.0, g1 - GRIP_TARGET - GRIP_PAD_SLACK) + max(0.0, g2 - GRIP_TARGET - GRIP_PAD_SLACK))
        cg = claw_gap()
        c += 3 * max(0.0, -g3 - 0.002) + 5 * max(0.0, GRIP_CLAW_CLEAR - cg)
        c += GRIP_CLAW_WEIGHT * max(0.0, cg - GRIP_CLAW_REST)  # griffe couchée sur le cuir, pas pointée dans le vide
        c += GRIP_ANGLE_COST * (outside(mcp, *bounds[0]) + outside(pip, *bounds[1]) + outside(dip, *GRIP_DIP_RANGE))
        c += GRIP_DIP_HARD * max(0.0, dip - GRIP_DIP_RANGE[1])
        wrap = wrap_angle(grip, pts)
        c += 0.02 * max(0.0, wrap - GRIP_WRAP_MAX + 1.0) + 0.002 * max(0.0, GRIP_WRAP_MIN - wrap)
        c += GRIP_CASCADE_COST * max(0.0, wrap - wrap_max)  # cascade : préférence, le contact passe avant
        return c

    # grille, puis descente de coordonnées depuis les meilleurs départs (une seule restait dans un creux local : base
    # du doigt décollée, constaté)
    grid = ((m, q, r) for m in range(-20, 91, 10) for q in range(20, 121, 10) for r in range(10, 76, 13))
    starts = sorted(((cost(g), g) for g in grid), key=lambda t: t[0])[:GRIP_STARTS]
    best = None
    for c, a in starts:
        a = list(a)
        step = 5.0
        while step > 0.3:
            moved = False
            for k in range(3):
                for sgn in (1, -1):
                    b = list(a)
                    b[k] += sgn * step
                    cb = cost(b)
                    if cb < c:
                        c, a, moved = cb, b, True
            if not moved:
                step /= 2
        if best is None or c < best[0]:
            best = (c, a)
    a = best[1]
    apply(*a)
    g1, g2 = (min_gap(hand, grip, i) for i in ids[:2])
    ok = all(-GRIP_SINK_OK <= g - GRIP_TARGET <= GRIP_CONTACT_TOL for g in (g1, g2))
    GRIP_REPORT.setdefault("tips", {})[d] = {"gaps": [round(g1, 4), round(g2, 4), round(min_gap(hand, grip, ids[2]), 4)],
                                              "claw_gap": round(claw_gap(), 4)}
    return [round(x, 1) for x in a], ok


def finger_dorsal(hand, name):
    """Cette méthode permet de donner le dos (direction posée, normée) d'une phalange posée."""
    h, t = hand.joint_world(name), hand.joint_world(name, "tail")
    ax = (t - h).normalized()
    z = hand.pose_q[name] @ Vector((0, 0, 1))
    return (z - ax * z.dot(ax)).normalized()


def thumb_samples(hand):
    """Cette méthode permet d'échantillonner l'os posé du pouce (phalanges proximale et distale)."""
    pts = []
    for name in ("Thumb2", "Thumb3"):
        h, t = hand.joint_world(name), hand.joint_world(name, "tail")
        pts += [h.lerp(t, k / 6) for k in range(7)]
    return pts


def thumb_crossing(hand, grip):
    """Cette méthode permet de mesurer comment le pouce posé croise les doigts (os, pas la peau) : pour chaque point du
    pouce proche d'un doigt (moins de 0,04 stud de son os), le doigt, l'écart, le côté (positif : côté dos du doigt) et
    s'il est plus loin de l'axe du manche que le doigt (par-dessus) ; renvoie (points, doigts touchés par le bout)."""
    segs = []
    for d in FINGERS:
        for k in (1, 2, 3):
            n = f"{d}{k}"
            segs.append((d, n, hand.joint_world(n), hand.joint_world(n, "tail"), finger_dorsal(hand, n)))
    out = []
    for p in thumb_samples(hand):
        best = None
        for d, n, a, b, dor in segs:
            dist, t = point_segment(p, a, b)
            if best is None or dist < best[0]:
                best = (dist, d, n, a.lerp(b, t), dor)
        dist, d, n, q, dor = best
        if dist < 0.04:
            v = p - q
            over = (grip.gap(p) - grip.gap(q)) > -0.004
            out.append({"finger": n, "dist": round(dist, 4), "dorsal": round(v.normalized().dot(dor), 2),
                        "over": over})
    tip = hand.joint_world("Thumb3").lerp(hand.joint_world("Thumb3", "tail"), 0.55)
    touched = sorted({d for d, n, a, b, _dor in segs if point_segment(tip, a, b)[0] < 0.04})
    return out, touched


def rest_thumb(hand, grip, wrist, rot, forearm_dir, local):
    """Cette méthode permet de poser le pouce lorsque les doigts serrent déjà le manche : comme dans un poing serré, il
    fait le tour du manche par l'autre côté et se referme par-dessus les doigts, coussinet sur le dos de la phalange
    distale de l'index (là où elle ressort en crochet), bout vers le dos de celle du majeur, sans jamais entrer dans la
    rangée des doigts ; pose cherchée sur une grille puis affinée (rotation du métacarpien bornée, pas d'enfoncement
    dans le cuir) ; renvoie l'écart final (stud) entre le coussinet du pouce et le dos de l'index."""
    hand.fk(wrist, rot, forearm_dir, local)

    def on_finger(d):
        """Cette méthode permet de donner le segment où le pouce peut se poser sur le dos de la phalange distale d'un
        doigt (de THUMB_ON_FINGER autour du milieu, à la hauteur de la pulpe du pouce)."""
        h, t = hand.joint_world(f"{d}3"), hand.joint_world(f"{d}3", "tail")
        up = finger_dorsal(hand, f"{d}3") * THUMB_PAD
        return h.lerp(t, THUMB_ON_FINGER - 0.25) + up, h.lerp(t, THUMB_ON_FINGER + 0.25) + up

    target_pad, target_tip = on_finger("Index"), on_finger("Middle")
    finger_segs = [(hand.joint_world(f"{d}{k}"), hand.joint_world(f"{d}{k}", "tail"), finger_dorsal(hand, f"{d}{k}"))
                   for d in FINGERS for k in (1, 2, 3)]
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

    def pad_tip():
        """Cette méthode permet de donner le coussinet et le bout du pouce posé."""
        h = hand.joint_world("Thumb3")
        return h + hand.pose_q["Thumb3"] @ (tb.axis * tb.length * 0.45), h + hand.pose_q["Thumb3"] @ (tb.axis * tb.length)

    def cost(p):
        """Cette méthode permet de noter une pose du pouce : coussinet et bout loin de leurs cibles, pouce qui entre
        dans la rangée des doigts (os trop proches), enfoncement dans le cuir et rotation du métacarpien au-delà de
        THUMB_CMC_MAX pénalisés."""
        apply(p)
        pad, tip = pad_tip()
        c = point_segment(pad, *target_pad)[0] + 0.5 * point_segment(tip, *target_tip)[0]
        for q in thumb_samples(hand):
            near, a, b, dor = min(((point_segment(q, a, b)[0], a, b, dor) for a, b, dor in finger_segs),
                                  key=lambda r: r[0])
            c += 3 * max(0.0, THUMB_CLEAR - near)
            if near < 0.04:  # près d'un doigt, le pouce doit être de son côté dos (par-dessus), jamais dessous
                foot = a.lerp(b, point_segment(q, a, b)[1])
                c += 2 * max(0.0, -(q - foot).normalized().dot(dor)) * (0.04 - near)
        c += 10 * max(0.0, -min_gap(hand, grip, ids) - 0.003)
        cmc = math.degrees(Matrix.Identity(3).to_quaternion().rotation_difference(
            local["Thumb1"].to_quaternion()).angle)
        # phalanges du pouce jamais renversées vers le dos (la peau s'y replie : faces retournées, constaté à -57°)
        c += 0.002 * (max(0.0, THUMB_HYPEREXT - p[3]) + max(0.0, THUMB_HYPEREXT - p[4]))
        return c + 0.002 * max(0.0, cmc - THUMB_CMC_MAX)

    # grille large, puis descente de coordonnées depuis les meilleurs départs : la cible est derrière le crochet des
    # phalanges distales, une seule descente restait coincée dans ce crochet (constaté)
    starts = sorted((cost(p), p) for p in (
        (yaw, pitch, roll, a2, a3) for yaw in range(-90, 91, 30) for pitch in range(0, 91, 30)
        for roll in range(-60, 61, 30) for a2 in range(0, 91, 30) for a3 in (0, 30, 60)))[:THUMB_STARTS]
    best = None
    for c, p in starts:
        step = 12.0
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
        if best is None or c < best[0]:
            best = (c, p)
    p = best[1]
    apply(p)
    pad, tip = pad_tip()
    GRIP_REPORT["thumb_angles"] = [round(v, 1) for v in p]
    GRIP_REPORT["thumb_tip_gap"] = round(point_segment(tip, *target_tip)[0], 4)
    crossing, touched = thumb_crossing(hand, grip)
    GRIP_REPORT["thumb_crossing"] = crossing
    GRIP_REPORT["thumb_touches"] = touched
    return point_segment(pad, *target_pad)[0]


# angles de la dernière prise posée (degrés par doigt : base, milieu, bout), enroulement autour du manche, contacts et
# écart du pouce à sa cible ; lus par checks.py et les mesures
GRIP_REPORT = {}


def grip_pose(hand, grip, wrist, forearm_dir):
    """Cette méthode permet de poser la main droite serrée sur le manche : paume tournée vers le cuir, doigts pliés aux
    jointures (coussinets sur le cuir, bouts en crochet), pouce qui fait le tour par l'autre côté et se referme
    par-dessus l'index et le majeur ; renvoie la rotation de la main et celles des doigts."""
    rot, alpha = place_on_grip(hand, grip, wrist, forearm_dir)
    local = {}
    GRIP_REPORT.clear()
    GRIP_REPORT["palm_angle"] = round(alpha, 1)
    for d in FINGERS:
        # griffe canonique (partie libre, au-delà du bout de la chair) : elle ne doit pas entrer dans le cuir
        rings = claw_rings(hand, hand.bvh, d)[0]
        claw = [q for ring in rings[NAIL_ROWS - 1 :] for q in ring[::2]]
        angles, ok = curl_finger(hand, grip, wrist, rot, forearm_dir, local, d, claw=claw)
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


# ---------------------------------------------------------------- ongles
# Ongle anatomique allongé (#115) : une plaque de corne enchâssée dans son lit, sur le dessus de la phalange distale
# (racine sous le repli de peau, bords sertis par la peau), qui dépasse le bout du doigt et se prolonge en griffe
# cornée recourbée vers la paume. Tout est calculé dans le repère canonique de l'os distal (sa position et son
# orientation découlent de l'os), puis l'ongle suit cet os sans jamais se déformer (poids 1).
CLAW_SEGS = 12  # sommets autour : 7 sur le dessus bombé (le quatrième sur l'arête), 5 dessous (creux de la tuile)
NAIL_ROOT = 0.36  # racine de l'ongle (part de la phalange distale depuis l'articulation), sous le repli de peau
NAIL_ROWS = 5  # anneaux de la plaque sur son lit (de la racine au bout de la chair)
CLAW_FREE = 7  # anneaux de la griffe, au-delà du bout du doigt (longue : la courbe doit rester ronde)
NAIL_WIDTH = 0.8  # largeur de la plaque / largeur du doigt au même endroit
NAIL_MIN_WIDTH = 0.022  # largeur minimale de la plaque (stud)
NAIL_PROUD = 0.0012  # dessus de la plaque au-dessus de la peau (stud)
NAIL_TUCK = 0.0014  # bords et racine glissés sous la peau (stud)
NAIL_THICK = 0.0024  # épaisseur de la plaque sur son lit (stud) ; la griffe s'épaissit en corne
CLAW_THICK = 0.0065
CLAW_CURL = 0.7  # chute de la pointe vers la paume / longueur libre
CLAW_CURL_POW = 1.5  # la griffe part dans le prolongement de l'ongle et se recourbe de plus en plus vers la pointe
# griffe effilée (#115, itération 2) : largeur gardée à la pointe (part de la largeur au bout de la chair), forme de
# l'affinement ; une griffe cassée (partie libre sous CLAW_BROKEN) garde sa largeur et finit net
CLAW_TIP_WIDTH = 0.16
CLAW_TAPER_POW = 1.3
CLAW_BROKEN = 0.05
# repli de peau à la racine (éponychium) et replis latéraux qui sertissent la plaque (relief, stud), lit de l'ongle
# creusé sous la plaque (stud)
FOLD_RAISE = 0.0013
SIDE_RAISE = 0.0007
BED_SINK = 0.0007
# partie libre au-delà du bout du doigt (stud) et ébréchure du bout (amplitude, stud) par côté et par doigt (#115,
# itération 2 : ongle anatomique allongé en griffe, 0,09 à 0,12, plus de la moitié de la phalange distale) ;
# l'annulaire droit et l'index gauche cassés court
CLAW_FREE_LEN = {
    1: {"Thumb": (0.095, 0.0015), "Index": (0.11, 0.0015), "Middle": (0.12, 0.0015), "Ring": (0.035, 0.008),
        "Pinky": (0.09, 0.0015)},
    -1: {"Thumb": (0.1, 0.0015), "Index": (0.04, 0.008), "Middle": (0.12, 0.0015), "Ring": (0.11, 0.0015),
         "Pinky": (0.092, 0.0015)},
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


class NailFrame:
    """Repère canonique de l'ongle d'un doigt : os distal (tête, axe, dos, côté), bout de la chair, largeur du doigt
    et hauteur de la peau mesurées par rayons depuis l'axe de l'os."""

    def __init__(self, hand, bvh, d):
        """Cette méthode permet de mesurer le bout d'un doigt (peau canonique `bvh`) lorsqu'on pose son ongle."""
        b = hand.bones[f"{d}3"]
        self.head, self.fd, self.length = b.head, b.axis, b.length
        self.up = (Vector((0, 0, 1)) - self.fd * self.fd.z).normalized()
        self.lat = self.fd.cross(self.up)
        self.bvh = bvh
        mid = self.head + self.fd * (self.length * 0.6)
        self.end = self.length * 0.6 + surface_dist(bvh, mid, self.fd, self.length * 0.4)
        self.root = NAIL_ROOT * self.length

    def axis(self, a):
        """Cette méthode permet de donner le point de l'axe de l'os à la distance `a` de l'articulation."""
        return self.head + self.fd * a

    def half_width(self, a):
        """Cette méthode permet de mesurer la demi-largeur du doigt à la distance `a`."""
        p = self.axis(a)
        return 0.5 * (surface_dist(self.bvh, p, self.lat, 0.012) + surface_dist(self.bvh, p, -self.lat, 0.012))

    def top(self, a, off=0.0):
        """Cette méthode permet de mesurer la hauteur de la peau au-dessus de l'axe (décalée de `off` sur le côté)."""
        return surface_dist(self.bvh, self.axis(a) + self.lat * off, self.up, None)

    def local(self, p):
        """Cette méthode permet de donner un point canonique dans le repère de l'ongle (le long, côté, dessus)."""
        q = p - self.head
        return q.dot(self.fd), q.dot(self.lat), q.dot(self.up)


def nail_folds(hand, bvh):
    """Cette méthode permet de creuser le lit de chaque ongle dans la peau canonique et de relever le repli de peau à
    sa racine et les replis qui sertissent ses bords, lorsque la peau est déjà tendue sur les os."""
    field = [Vector() for _ in hand.verts]
    for d in DIGITS:
        nf = NailFrame(hand, bvh, d)
        w_root = nail_half_width(nf, nf.root + 0.01)
        owner = f"{d}3"
        for i, (p, w) in enumerate(zip(hand.verts, hand.weights)):
            share = w.get(owner, 0.0)
            if share < 0.5:
                continue
            a, l, u = nf.local(p)
            if u <= 0:
                continue
            side = abs(l) / max(w_root, 1e-4)
            # repli de la racine : bourrelet juste avant la racine, sur la largeur de l'ongle
            fold = math.exp(-(((a - nf.root + 0.005) / 0.008) ** 2)) * smoothstep(1.4, 0.7, side)
            # replis latéraux : le long des bords, de la racine au bout de la chair
            along = smoothstep(nf.root - 0.004, nf.root + 0.01, a) * smoothstep(nf.end, nf.end - 0.015, a)
            sides = math.exp(-(((side - 1.05) / 0.35) ** 2)) * along
            bed = smoothstep(0.9, 0.5, side) * along
            field[i] = nf.up * ((FOLD_RAISE * fold + SIDE_RAISE * sides - BED_SINK * bed) * share)
    # lissé sur les voisins : sur ce maillage peu dense, un relief sommet par sommet faisait des marches dentelées
    xs = hand.smooth([v.x for v in field], 2)
    ys = hand.smooth([v.y for v in field], 2)
    zs = hand.smooth([v.z for v in field], 2)
    hand.verts = [p + Vector((x, y, z)) for p, x, y, z in zip(hand.verts, xs, ys, zs)]


def nail_half_width(nf, a):
    """Cette méthode permet de donner la demi-largeur de la plaque de l'ongle à la distance `a` : une part de la
    largeur du doigt, jamais sous NAIL_MIN_WIDTH (plus étroit, l'ongle se lisait comme une aiguille)."""
    return max(NAIL_WIDTH * nf.half_width(a), NAIL_MIN_WIDTH / 2)


def claw_rings(hand, bvh, d):
    """Cette méthode permet de dessiner l'ongle d'un doigt dans le repère canonique : plaque de corne posée dans son lit
    sur le dessus de la phalange distale (racine glissée sous le repli, bords sous la peau), qui dépasse le bout de la
    chair et se prolonge en griffe recourbée vers la paume, épaissie, bout émoussé ou cassé net ; renvoie (anneaux,
    bout du doigt, direction, dos de l'ongle, mesures)."""
    nf = NailFrame(hand, bvh, d)
    free, jag = CLAW_FREE_LEN[1 if hand.side > 0 else -1][d]
    rows = []
    last = None
    for m in range(NAIL_ROWS):
        k = m / (NAIL_ROWS - 1)
        a = nf.root + (nf.end - 0.002 - nf.root) * k
        w = nail_half_width(nf, min(a, nf.end - 0.006)) * (0.85 + 0.15 * smoothstep(0.0, 0.35, k))
        top = nf.top(a)
        if top is None or (last is not None and top < last[0] - 0.0025):
            top = last[0] - 0.0025 if last is not None else 0.01  # la plaque ne suit pas l'arrondi du bout
        edge = nf.top(min(a, nf.end - 0.006), w * 0.95)
        edge = edge if edge is not None else top - 0.5 * w
        tuck_root = 2 * NAIL_TUCK * (1 - smoothstep(0.0, 0.3, k))  # la racine plonge sous le repli
        crown = top + NAIL_PROUD - tuck_root
        h = max(0.0015, crown - (edge - NAIL_TUCK) - tuck_root * 0.3)
        rows.append((nf.axis(a) + nf.up * crown, w, h, NAIL_THICK, 0.5 * k))
        last = (top, w, h)
    tip = rows[-1][0]
    _top, w_end, h_end = last
    broken = free < CLAW_BROKEN
    for m in range(1, CLAW_FREE + 1):
        s = m / CLAW_FREE
        c = tip + nf.fd * (free * s) - nf.up * (CLAW_CURL * free * s ** CLAW_CURL_POW)
        thick = NAIL_THICK + (CLAW_THICK - NAIL_THICK) * smoothstep(0.0, 0.4, s)
        if broken:  # cassée : garde sa largeur, bout net
            narrow, thin = 1 - 0.3 * s ** 1.6, 1 - 0.25 * s
        else:  # griffe effilée : s'affine jusqu'à la pointe, épaisse à sa naissance
            narrow = 1 - (1 - CLAW_TIP_WIDTH) * s ** CLAW_TAPER_POW
            thin = 1 - 0.7 * s ** CLAW_TAPER_POW
        rows.append((c, w_end * narrow, h_end * (1 - 0.5 * s) * narrow + thick * 0.4, thick * thin, 0.5 + 0.5 * s))
    rnd = random.Random(f"{hand.side}{d}")
    out, ts = [], []
    for k, (c, ww, hh, thick, t) in enumerate(rows):
        nxt = rows[min(k + 1, len(rows) - 1)][0]
        prv = rows[max(k - 1, 0)][0]
        t_dir = (nxt - prv).normalized()
        ring = claw_section(c, t_dir, nf.up, ww, hh, thick)
        if k == len(rows) - 1:  # bout ébréché : chaque sommet du bord recule d'une quantité irrégulière
            ring = [q - t_dir * (jag * rnd.random()) for q in ring]
        out.append(ring)
        ts.append(t)
    info = {"free": free, "width": 2 * rows[NAIL_ROWS // 2][1], "height": rows[NAIL_ROWS // 2][2],
            "root": nf.root / nf.length, "t": ts}
    return out, tip, nf.fd, nf.up, info
