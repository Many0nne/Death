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
# avant-bras : chair desséchée qui colle au radius et au cubitus
# rayon maximal de l'avant-bras autour de son os (stud), au poignet puis vers le coude : il tient dans la manche d'ombre
# du viewmodel (rayon 0,075, Shared.DeathViewmodelPose.SLEEVE) ; sans quoi la peau en dépassait (constaté dans Studio)
FOREARM_RADIUS = (0.05, 0.058)
FOREARM_WINDOW = 0.035  # demi-largeur de la fenêtre d'un anneau de l'avant-bras (stud)
FOREARM_GROOVE = 0.008  # sillon entre les deux os, sur le dos et côté paume (stud)
WRIST_PINCH = 0.12  # poignet resserré (carpe), plus étroit que la paume et que l'avant-bras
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
            knob = KNOB * big * math.exp(-((t / 0.18) ** 2))
            if not tip:
                knob += KNOB * 0.85 * math.exp(-(((1 - t) / 0.18) ** 2))
            dorsal = FINGER_THIN * (1 - 0.14 * hollow) + 1.15 * knob
            palm = FINGER_THIN * (1 - 0.28 * hollow) + 0.4 * knob
            flank = FINGER_THIN * (1 - 0.18 * hollow) + 0.8 * knob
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
        """Cette méthode permet d'amaigrir l'avant-bras sur ses deux os : chaque tranche est recentrée sur l'axe et
        ramenée au rayon de FOREARM_RADIUS (plus large vers le coude), puis creusée entre le radius (côté pouce) et le
        cubitus (côté auriculaire), arête et styloïde du cubitus en relief ; le poignet se resserre (carpe)."""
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
            """Cette méthode permet de donner le centre et le rayon maximal de l'avant-bras à la position u (lu à
            0,06 stud du poignet au plus près : au poignet, les sommets de l'avant-bras ne font plus un anneau entier)."""
            u = max(u, 0.06)
            near = [perp for v, perp in ring if abs(v - u) < FOREARM_WINDOW]
            if not near:
                near = [min(ring, key=lambda r: abs(r[0] - u))[1]]
            c = sum(near, Vector()) / len(near)
            return c, max((perp - c).length for perp in near)

        for i, (p, w) in enumerate(zip(self.verts, self.weights)):
            wf = w.get("Forearm", 0.0)
            if wf <= 0:
                continue
            q = p - fore.head
            u = q.dot(ax)
            if u < -0.02:
                continue
            perp = q - ax * u
            target = FOREARM_RADIUS[0] + (FOREARM_RADIUS[1] - FOREARM_RADIUS[0]) * smoothstep(0.05, 0.7, u)
            # bout ouvert un peu resserré : il reste caché dans le viewmodel (tests de cadrage, lutte pour l'âme)
            target *= 1 - 0.25 * smoothstep(end - 0.12, end, u)
            c, rm = section(u)
            local = (perp - c) * min(1.0, target / max(rm, 1e-3))  # on ne fait qu'amaigrir
            x, y = local.dot(lat), local.dot(dor)
            groove = FOREARM_GROOVE * math.exp(-((x / (0.32 * target)) ** 2)) * smoothstep(0.06, 0.2, u)
            # styloïde du cubitus : bosse au poignet, côté auriculaire, sur le dos
            styl = 0.008 * math.exp(-(((u - 0.04) / 0.035) ** 2)) * math.exp(-(((x * ulna / target) - 0.75) / 0.3) ** 2)
            # arête du cubitus le long du dos (os sous la peau)
            ridge = 0.004 * math.exp(-(((x * ulna / target) - 0.55) / 0.25) ** 2) * smoothstep(0.1, 0.3, u)
            ny = y - math.copysign(groove, y) + (styl + ridge) * smoothstep(-0.2, 0.3, y / target)
            k = smoothstep(-0.02, 0.14, u)
            moved = fore.head + ax * u + perp.lerp(lat * x + dor * ny, k)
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
                d += wh * dor * (-0.016 + 0.03 * ridge)
                d -= wh * palm * 0.007 * smoothstep(0.1, 0.25, p.y) * smoothstep(0.42, 0.3, p.y)
            for m in mcps:
                d += 0.02 * dor * math.exp(-(((p - m).length / 0.03) ** 2))
            field.append(d)
        # lissé sur les voisins : d'un sommet à l'autre, un relief brusque fait des marches d'ombrage (constaté)
        field = self.smooth(field, 2)
        self.verts = [p + n * d for p, n, d in zip(self.verts, ns, field)]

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
GRIP_TARGET = -0.004
# hauteur de la jointure du majeur le long du manche, depuis le centre de la prise (studs, vers la lame)
GRIP_KNUCKLE_H = 0.05
# pente des doigts le long du manche (produit scalaire avec l'axe) : l'index monte un peu, l'auriculaire descend
GRIP_SLOPE = {"Index": 0.08, "Middle": 0.0, "Ring": -0.06, "Pinky": -0.14, "Thumb": -0.35}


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


def place_on_grip(hand, grip, wrist, forearm_dir, frame_axes):
    """Cette méthode permet de poser la paume contre le manche : poignet fixe, jointure du majeur sur le cercle de la
    prise (angle trouvé pour la longueur de la paume, rayon pour que la paume touche le cuir) ; renvoie la rotation."""
    palm_dir, side_dir = frame_axes
    palm_ids = hand.owned({"Hand"})
    knuckle = hand.bones["Hand"].tail

    def frame(theta, rho):
        """Cette méthode permet de donner la rotation de la main pour une jointure du majeur en (theta, rho)."""
        rk = palm_dir * math.cos(theta) + side_dir * math.sin(theta)
        k = grip.c + grip.ax * GRIP_KNUCKLE_H + rk * rho
        y = (k - wrist).normalized()
        z = (rk - y * rk.dot(y)).normalized()
        x = y.cross(z)
        return Matrix((x, y, z)).transposed(), k

    def theta_for(rho):
        """Cette méthode permet de trouver l'angle où la paume a sa longueur, auriculaire vers le pommeau."""
        def f(th):
            """Cette méthode permet de mesurer l'écart à la longueur de la paume pour un angle."""
            return (frame(th, rho)[1] - wrist).length - knuckle.length

        best = None
        for sgn in (1, -1):
            th = bisect(f, 0.0, sgn * math.pi)
            rot = frame(th, rho)[0]
            if (rot @ Vector((1, 0, 0))).dot(grip.ax) < 0:  # X canonique = auriculaire : vers le bas du manche
                best = th
        return best

    def palm_gap(rho):
        """Cette méthode permet de mesurer l'écart de la paume au cuir pour un rayon de la jointure."""
        rot = frame(theta_for(rho), rho)[0]
        hand.fk(wrist, rot, forearm_dir, {})
        return min_gap(hand, grip, palm_ids) - GRIP_TARGET

    rho = bisect(palm_gap, grip.r * 0.6, grip.r + 0.35)
    rot = frame(theta_for(rho), rho)[0]
    return rot


# part de la rotation d'opposition du pouce portée par son métacarpien (le reste par la phalange suivante) : tout
# porter au métacarpien tirerait trop la chair de l'éminence thénar
THUMB_CMC_SHARE = 0.6


def oppose_thumb(hand, grip, wrist, rot, forearm_dir, local):
    """Cette méthode permet d'opposer le pouce lorsque la main serre le manche (doigts déjà enroulés) : il est tourné en
    travers du manche, dans le sens opposé aux doigts (il fait le tour par l'autre côté et croise l'index), en pente
    GRIP_SLOPE ; la rotation est partagée entre le métacarpien et la phalange suivante."""
    hand.fk(wrist, rot, forearm_dir, local)
    ih = hand.joint_world("Index1")
    sense = 1.0 if grip.ax.cross(grip.radial(ih)).dot(hand.joint_world("Index1", "tail") - ih) > 0 else -1.0
    for name, share in (("Thumb1", THUMB_CMC_SHARE), ("Thumb2", 1.0)):
        hand.fk(wrist, rot, forearm_dir, local)
        head = hand.joint_world(name)
        cur = (hand.joint_world("Thumb3", "tail") - head).normalized()
        target = (grip.ax.cross(grip.radial(head)) * -sense + grip.ax * GRIP_SLOPE["Thumb"]).normalized()
        q = cur.rotation_difference(target)
        part = Matrix.Identity(3).to_quaternion().slerp(q, share).to_matrix()
        local[name] = part @ local.get(name, Matrix.Identity(3))
    hand.fk(wrist, rot, forearm_dir, local)


def curl_finger(hand, grip, wrist, rot, forearm_dir, local, d):
    """Cette méthode permet d'enrouler un doigt sur le manche : le doigt est d'abord tourné à sa base pour suivre le
    tour du manche (pente GRIP_SLOPE), puis chaque phalange plie jusqu'à toucher le cuir (elle et les suivantes)."""
    names = [f"{d}{k}" for k in (1, 2, 3)]
    hand.fk(wrist, rot, forearm_dir, local)
    # base : rotation autour du dos de la main (ou de l'axe du manche pour le pouce) jusqu'à la pente voulue
    zw = rot @ Vector((0, 0, 1))
    b1 = names[0]
    head = hand.joint_world(b1)
    dir0 = hand.joint_world(b1, "tail") - head

    def slope(a):
        """Cette méthode permet de mesurer la pente du doigt le long du manche pour une rotation de base."""
        return (rotation(zw, a) @ dir0).normalized().dot(grip.ax) - GRIP_SLOPE[d]

    if d == "Thumb":
        oppose_thumb(hand, grip, wrist, rot, forearm_dir, local)
    else:
        base = rotation(zw, bisect(slope, -1.2, 1.2)) if slope(-1.2) * slope(1.2) < 0 else Matrix.Identity(3)
        local[b1] = base
    for k, name in enumerate(names):
        ids = hand.owned(set(names[k:]))
        hand.fk(wrist, rot, forearm_dir, local)
        head = hand.joint_world(name)
        tail = hand.joint_world(name, "tail")
        # sens de flexion : celui qui rapproche le bout de la phalange de l'axe du manche
        ax = grip.ax if grip.ax.cross(tail - head).dot(-grip.radial(head)) > 0 else -grip.ax
        prev = local.get(name, Matrix.Identity(3))

        def gap_at(angle):
            """Cette méthode permet de mesurer l'écart au cuir de la phalange pliée d'un angle."""
            local[name] = rotation(ax, angle) @ prev
            hand.fk(wrist, rot, forearm_dir, local)
            return min_gap(hand, grip, ids) - GRIP_TARGET

        lo = 0.0
        if gap_at(0.0) <= 0:  # déjà dans le cuir : on la redresse
            hi = -0.05
            while gap_at(hi) <= 0 and hi > -1.2:
                hi -= 0.05
            angle = bisect(gap_at, hi, lo)
        else:
            hi = 0.04
            while gap_at(hi) > 0 and hi < 2.8:
                lo, hi = hi, hi + 0.04
            angle = bisect(gap_at, lo, hi) if hi < 2.8 else hi
        local[name] = rotation(ax, angle) @ prev
    hand.fk(wrist, rot, forearm_dir, local)


def grip_pose(hand, grip, wrist, forearm_dir, frame_axes):
    """Cette méthode permet de poser la main droite serrée sur le manche : paume contre le cuir, doigts enroulés,
    pouce opposé qui fait le tour dans l'autre sens ; renvoie les rotations des doigts."""
    rot = place_on_grip(hand, grip, wrist, forearm_dir, frame_axes)
    local = {}
    for d in FINGERS + ("Thumb",):
        curl_finger(hand, grip, wrist, rot, forearm_dir, local, d)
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
CLAW_SEGS = 12  # sommets autour (le quatrième sur l'arête du dos)
CLAW_ON = 5  # anneaux sur le bout du doigt (l'ongle couvre la dernière phalange)
CLAW_FREE = 9  # anneaux de la partie libre, qui prolonge le doigt
CLAW_LEN = 0.1  # longueur de la partie libre (stud)


def surface_dist(bvh, origin, direction, fallback):
    """Cette méthode permet de mesurer la distance d'un point intérieur à la peau dans une direction (rayon), ou
    `fallback` si le rayon ne la touche pas."""
    hit = bvh.ray_cast(origin, direction, 0.2)
    return (hit[0] - origin).length if hit[0] is not None else fallback


def claw_rings(hand, bvh, d):
    """Cette méthode permet de dessiner la griffe d'un doigt posé : ongle corné bombé qui couvre le dos de la dernière
    phalange, épouse le bout du doigt, puis le prolonge en une pointe qui recourbe vers la paume ; renvoie
    (anneaux, bout du doigt, direction, dos de l'ongle)."""
    name = f"{d}3"
    head, tail = hand.joint_world(name), hand.joint_world(name, "tail")
    fd = (tail - head).normalized()
    z = hand.pose_q[name] @ Vector((0, 0, 1))
    up = (z - fd * z.dot(fd)).normalized()
    lat = fd.cross(up)
    length = (tail - head).length
    rows = []
    wn = 0.8 * surface_dist(bvh, head.lerp(tail, 0.6), lat, 0.02)
    ts = [0.45 + 0.5 * m / (CLAW_ON - 1) for m in range(CLAW_ON)]
    last_r = None
    centres = []
    for t in ts:
        a = head.lerp(tail, t)
        r = surface_dist(bvh, a, up, last_r or 0.02)
        last_r = r
        centres.append((a + up * r, t))
    tip = centres[-1][0]
    for k, (c, t) in enumerate(centres):
        # la racine (cuticule) s'enfonce dans la peau : pas de marche entre la chair et la corne
        w = wn * (0.62 + 0.38 * smoothstep(0.45, 0.66, t))
        h = 0.0035 + 0.006 * smoothstep(0.45, 0.95, t)
        sink = 0.6 + 1.2 * (1 - smoothstep(0.45, 0.62, t))
        rows.append((c - up * h * sink, w, h, 0.4))
    for m in range(1, CLAW_FREE + 1):
        s = m / CLAW_FREE
        c = tip + fd * (CLAW_LEN * s) - up * (0.035 * s * s + 0.004 * s)
        w = wn * (1 - s) ** 0.85 + 0.0012
        h = (0.0095 * (1 - s) ** 0.6 + 0.0012) * (1 + 0.4 * math.sin(math.pi * s))
        rows.append((c - up * h * 0.5, w, h, 0.4 * (1 - s) + 0.1))
    out = []
    for k, (c, w, h, arch) in enumerate(rows):
        # direction locale de la griffe (elle recourbe) pour orienter la section
        nxt = rows[min(k + 1, len(rows) - 1)][0]
        prv = rows[max(k - 1, 0)][0]
        t_dir = (nxt - prv).normalized()
        u = (up - t_dir * up.dot(t_dir)).normalized()
        lt = t_dir.cross(u)
        ring = []
        for i in range(CLAW_SEGS):
            ang = 2 * math.pi * i / CLAW_SEGS
            ca, sa = math.cos(ang), math.sin(ang)
            hy = h * (1.0 if sa > 0 else 0.5) * sa - arch * w * ca * ca
            ring.append(c + lt * (w * ca) + u * hy)
        out.append(ring)
    return out, tip, fd, up
