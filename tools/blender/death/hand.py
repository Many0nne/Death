"""Avant-bras et mains de la Mort (#109, #115) : depuis #115 (itération 5), les vrais os scannés BodyParts3D articulés
par #119 (death/skeleton.py), allongés en spectre, livrés à nu dans la pièce `Hands`.

Étapes, toutes par script (rejouables) :
1. os du rig tirés des repères articulaires du scan (centre de la tête du capitatum au poignet, centres des têtes aux
   jointures, selle trapézo-métacarpienne), dans le repère canonique de la main (origine au poignet, Y vers la jointure
   du majeur, Z côté dos, X côté auriculaire pour la droite) ; la main gauche est le miroir de la droite ;
2. proportions de spectre : avant-bras allongé (FOREARM), phalanges allongées aux longueurs de l'itération 4
   (death/skeleton.py) ;
3. os à nu : chaque os du scan pondéré à 100 % sur l'os du rig qui le porte (carpe et métacarpiens des doigts longs
   sur l'os de la main, cubitus sur l'avant-bras, radius sur son os `Radius`, #110) ;
4. pose par os : la droite serre le manche (doigts enroulés par un solveur de contact, pouce refermé par-dessus les
   doigts), la gauche détendue, doigts mi-pliés.

Unités : stud. Les os gardent les noms du rig (`R_Forearm`, `R_Hand`, `R_Index1`... `R_Thumb3`), têtes aux vraies
articulations de la forme posée.
"""

import math

from mathutils import Matrix, Vector

from . import skeleton

FINGERS = ("Index", "Middle", "Ring", "Pinky")
DIGITS = ("Thumb",) + FINGERS

# poignet -> jointure du majeur (stud) dans la pose de prise : longueur de la paume vue par le placement sur le manche
# (#115, itération 5 : poignet au centre de la tête du capitatum du scan, plus près des jointures que l'ancien poignet
# MakeHuman ; la main garde la taille de l'itération 4)
PALM_LEN = 0.31


class Bone:
    """Os de la main canonique : tête, queue, parent."""

    def __init__(self, name, head, tail, parent):
        """Cette méthode permet de créer un os lorsqu'on décrit la main canonique."""
        self.name = name
        self.head = head
        self.tail = tail
        self.parent = parent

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
    """Avant-bras et main d'un côté (+1 droite, -1 gauche) : os du rig, maillage des os du scan, poids, puis forme
    posée ; `spectre` False : le scan seulement mis à l'échelle (référence des planches)."""

    def __init__(self, side, spectre=True):
        """Cette méthode permet de préparer une main de ce côté (la gauche est le miroir de la droite) ; ses os et son
        maillage viennent de reshape."""
        self.side = side
        self.spectre = spectre
        self.bones = {}
        self.pose_q = {}
        self.pose_h = {}

    def _mirror(self, v):
        """Cette méthode permet de passer un point canonique de la main droite du côté de cette main."""
        return Vector((v.x * self.side, v.y, v.z))

    def reshape(self, forearm_len, cut=None):
        """Cette méthode permet de construire les os du rig sur les repères articulaires du scan (avant-bras de
        `forearm_len`, phalanges allongées en spectre) et le squelette nu de la main (death/skeleton.py) : il devient
        le maillage de la main (sommets, faces, poids)."""
        self.forearm_len, self.forearm_cut = forearm_len, cut
        self.skeleton = skeleton.Skeleton(self.side, forearm_len, self.spectre, cut=cut)
        arm = self.skeleton.arm
        j = {k: self._mirror(v) for k, v in arm.joints.items()}
        fore = self._mirror(arm.forearm_axis)
        # le radius (#110) a le même repère que l'avant-bras dans la pose du modèle (pas de pronation au repos) ; son
        # axe de rotation (pronation) est `pronation`, de la tête du radius à celle du cubitus
        bones = {"Forearm": Bone("Forearm", j["wrist"], j["wrist"] + fore * forearm_len, None),
                 "Radius": Bone("Radius", j["wrist"], j["wrist"] + fore * forearm_len, "Forearm"),
                 "Hand": Bone("Hand", j["wrist"], j["Middle1"], "Radius")}
        self.pronation = tuple(self._mirror(v) for v in arm.pronation)
        for d in DIGITS:
            for k in (1, 2, 3):
                head = j[f"{d}{k}"]
                if k < 3:
                    tail = j[f"{d}{k + 1}"]
                else:  # phalange distale : queue au bout du doigt (bout de la houppe le long de son axe)
                    tail = head + self._mirror(arm.pieces[f"{d}3"].axis) * self.skeleton.tips[d]["end"]
                bones[f"{d}{k}"] = Bone(f"{d}{k}", head, tail, "Hand" if k == 1 else f"{d}{k - 1}")
        self.bones = bones
        self.thumb_axes = {k: self._mirror(v) for k, v in arm.thumb_axes.items()}
        self.verts = list(self.skeleton.verts)
        self.faces = self.skeleton.faces
        self.weights = self.skeleton.weights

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
        self.pose_q["Radius"] = self.pose_q["Forearm"]
        self.pose_h["Radius"] = wrist.copy()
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
# écart visé entre l'os d'une phalange et le cuir (stud) ; contrôlé par checks.grip_contact (0,005 au plus)
GRIP_TARGET = 0.0015
# roulis de la main autour de son grand axe (degrés) : la main est creusée, l'auriculaire plus bas dans la paume ;
# sans roulis, il vise l'intérieur du manche au lieu de passer à côté (mesuré)
GRIP_ROLL = 0.0
# jour entre la paume et le cuir, près des jointures (stud) : collée, la base des doigts ne plie que de 10° avant
# d'appuyer (mesuré) ; un peu écartée, elle plie franchement et les coussinets prennent le manche
GRIP_PALM_GAP = 0.025
# pente de la paume le long du manche (composante de la direction poignet -> jointures, < 0 : vers le pommeau) : elle
# suit un peu l'avant-bras, qui descend vers la prise (poignet moins cassé)
GRIP_RISE = -0.2
# pente des doigts le long du manche (produit scalaire avec l axe) : doigts pas en rangée parfaite, l index monte et
# l auriculaire descend ; #115, itération 6 : l'index (0,36 avant) et le majeur (0,14 avant) montent davantage en
# spirale le long du manche, ce qui leur laisse de quoi rentrer le bout sur le cuir sans dépasser 220° d'enroulement
# (majeur à 0,14 : houppe à 0,02 du cuir mais milieu décollé de 0,022 ; à 0,3 : 0,016 ; index à 0,45 : base décollée
# de 0,0052 sur le maillage, hors tolérance ; à 0,38 : houppe à 0,0295, mesuré)
GRIP_SLOPE = {"Index": 0.42, "Middle": 0.3, "Ring": -0.14, "Pinky": -0.36}
# écartement maximal d'un doigt à sa base pour suivre sa pente (degrés, #110) : poing fermé sur le manche, une base trop
# écartée entrait dans la tête du métacarpien (annulaire : -0,022 stud, mesuré)
GRIP_SPREAD_MAX = 12.0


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


def grip_frame(grip, wrist, alpha, side=1):
    """Cette méthode permet de donner la rotation de la main qui serre le manche, poignet fixe : rangée des jointures
    le long du manche (auriculaire vers le pommeau, doigts qui plient autour de l'axe), paume tournée de `alpha`
    (radians) depuis la direction poignet -> axe ; le dos de la main regarde hors du manche. `side` : -1 pour la main
    gauche (#111, seconde prise du viewmodel), dont l'axe X canonique est côté index."""
    inward = -grip.radial(wrist)
    tangent = grip.ax.cross(inward)
    # des deux sens, celui dont le dos regarde le plus hors du manche (#115, itération 5 : à alpha = 0, les deux sens
    # donnent la même main et le test strict ne tenait qu'aux arrondis)
    best = None
    for sgn in (1.0, -1.0):
        yp = inward * math.cos(alpha) + tangent * math.sin(alpha) * sgn
        y = (yp + grip.ax * GRIP_RISE).normalized()
        x = -grip.ax * side
        x = (x - y * x.dot(y)).normalized()
        knuckle = wrist + y * PALM_LEN
        score = grip.radial(knuckle).dot(x.cross(y))
        if best is None or score > best[0]:
            x = rotation(y, math.radians(GRIP_ROLL)) @ x  # roulis : le côté de l'auriculaire s'écarte du manche
            best = (score, Matrix((x, y, x.cross(y))).transposed())
    return best[1]


def place_on_grip(hand, grip, wrist, forearm_dir):
    """Cette méthode permet de tourner la paume vers le manche jusqu'à GRIP_PALM_GAP du cuir (près des jointures : le
    poignet est loin du manche, le talon de la paume s'en écarte) ; renvoie (rotation de la main, angle de la paume
    en degrés)."""
    palm_ids = hand.owned({"Hand"})

    def palm_gap(alpha):
        """Cette méthode permet de mesurer l'écart de la paume au cuir pour un angle de la paume."""
        hand.fk(wrist, grip_frame(grip, wrist, alpha, hand.side), forearm_dir, {})
        return min_gap(hand, grip, palm_ids) - GRIP_PALM_GAP

    alpha = bisect(palm_gap, 0.0, math.radians(40), iters=20)
    return grip_frame(grip, wrist, alpha, hand.side), math.degrees(alpha)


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
# flexion du bout (DIP) : cherchée avec la base et le milieu (#115, itération 2) pour poser le bout du doigt (la
# houppe, depuis l'itération 4) sur le cuir, dans ces bornes (degrés)
GRIP_DIP_RANGE = (20.0, 80.0)
# au-delà, pénalité forte (par degré) : os à nu (#115, itération 3), plus de peau qui se replie au bout du doigt
# (faces retournées à 85° avec la peau, constaté)
GRIP_DIP_HARD = 0.01
# extension maximale du milieu et du bout d'un doigt vers le dos (degrés, négatif)
GRIP_HYPEREXT = -5.0
# houppe à moins de GRIP_TIP_REST du cuir (stud), poids de l'écart au-delà : le bout du doigt revient vers le manche au
# lieu de sortir du poing (#115, itération 3 pour la griffe du majeur ; itération 4 : la houppe, plus courte, demande
# un poids de 1 pour que le majeur garde son bout plié à 80° : 0,3 le laissait à 34°, houppe à 0,14 du cuir, mesuré ;
# itération 6, os scannés : 20, avec 1 le majeur sortait du poing, bout plié à 3°, houppe à 0,103 du cuir, mesuré).
# Contrôlé par checks.tip_errors (houppes de la main qui serre à GRIP_TIP_REST au plus)
GRIP_TIP_REST = 0.03
GRIP_TIP_WEIGHT_OUT = 20.0
# enfoncement d'une phalange dans le cuir au-delà duquel la flexion est pénalisée (stud, négatif) et poids par stud
GRIP_SINK_SOFT = -0.004
GRIP_SINK_COST = 40.0
# poids du contact du bout du doigt face à celui de la base et du milieu (il se pose, il n'appuie pas ; #115,
# itération 4 : 0,1, sinon le contact de la houppe passait devant celui du milieu du majeur)
GRIP_TIP_WEIGHT = 0.1
# part du fût (coordonnée le long de l'os) où se mesure le coussinet d'une phalange
GRIP_PAD_SPAN = (0.25, 0.75)
# jeu toléré sur le coussinet de la base et du milieu avant une pénalité forte (stud)
GRIP_PAD_SLACK = 0.0005
# poids par stud de ce jeu (#115, itération 3 : 2 avant ; le bout du doigt tiré vers le cuir décollait la phalange de
# base de l'index de 0,009 stud)
GRIP_PAD_COST = 10.0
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
# cette hauteur au-dessus de l'axe de l'os (os du doigt et du pouce à nu, stud) ; #115, itération 6 : 0,6 (0,45
# avant), plus près du bout des doigts rentrés sur le cuir, d'où la houppe du pouce plus près du cuir
THUMB_ON_FINGER = 0.6
THUMB_PAD = 0.02
# écart minimal entre l'os du pouce et l'os d'un doigt (stud) : en deçà, le pouce entre dans la rangée des doigts
THUMB_CLEAR = 0.022
# départs de la descente qui affine la pose du pouce (les meilleurs de la grille)
THUMB_STARTS = 6
# rotation du métacarpien du pouce au-delà de laquelle la pose est pénalisée (degrés) : la chair de l'éminence
# thénar suit le métacarpien
THUMB_CMC_MAX = 55.0
# extension maximale des phalanges du pouce vers le dos (degrés, négatif)
THUMB_HYPEREXT = -10.0
# flexion maximale de la phalange distale du pouce (degrés, plage des curseurs de la page de référence #119, autour de
# l'axe mesuré sur le scan)
THUMB_IP_MAX = 80.0
# poids (par stud au-delà de GRIP_TIP_REST) de la houppe du pouce loin du cuir (#115, itération 6 : sans lui, 0,044
# à 0,065 stud ; avec, 0,029 : la houppe repose sur la phalange distale de l'index, elle-même sur le cuir, mesuré)
THUMB_TIP_WEIGHT = 10.0
# phalange distale du pouce le long du manche : cosinus maximal avec l'axe du manche, et poids au-delà (#115, itération
# 6 : sans lui, le pouce se couchait à 6° du manche, à angle droit des doigts ; avec, 41°, en biais sur l'index et le
# majeur, mesuré ; contrôlé par checks.thumb_errors)
THUMB_ALONG_MAX = 0.5
THUMB_ALONG_WEIGHT = 0.5


def flex_axis(hand, name):
    """Cette méthode permet de donner l'axe de flexion d'une phalange posée (son axe latéral, orienté pour qu'un angle
    positif plie le doigt vers la paume) ; pour les phalanges du pouce, l'axe mesuré sur le scan (#115, itération 5),
    orienté pour qu'un angle positif plie le pouce vers l'auriculaire."""
    q = hand.pose_q[name]
    b = hand.bones[name]
    fd = q @ b.axis
    if name in getattr(hand, "thumb_axes", {}):
        ax = (q @ hand.thumb_axes[name]).normalized()
        ulnar = q @ Vector((hand.side, 0.0, 0.0))
        return ax if (rotation(ax, 0.3) @ fd).dot(ulnar) > fd.dot(ulnar) else -ax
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


def curl_finger(hand, grip, wrist, rot, forearm_dir, local, d, bounds=None):
    """Cette méthode permet d'enrouler un doigt long sur le manche, angles nets aux jointures (phalanges droites) : le
    doigt est tourné à sa base (pente GRIP_SLOPE), puis la flexion de la base, du milieu et du bout est cherchée
    ensemble (grille puis affinage) pour que les coussinets des trois phalanges appuient sur le cuir (houppe du bout du
    doigt posée), angles dans `bounds` autant que le contact le permet, enroulement sous GRIP_WRAP_BY_FINGER (cascade) ;
    renvoie (angles en degrés, contact atteint)."""
    bounds = bounds or GRIP_FLEX_RANGE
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

    lim = math.radians(GRIP_SPREAD_MAX)
    if slope(-lim) * slope(lim) < 0:
        angle = bisect(slope, -lim, lim)
    else:  # pente hors d'atteinte sous l'écartement permis : le plus proche des deux bords
        angle = min((-lim, lim), key=lambda a: abs(slope(a)))
    base = rotation(zw, angle)
    ids = [hand.owned({n}) for n in names]
    bt = hand.skeleton.bone_t
    # coussinet : le fût de la phalange (#115, itération 5 : os scannés, la base et la tête débordent du fût côté paume ;
    # le contrôle checks.grip_contact mesure le fût)
    pads = [[i for i in ids_k if GRIP_PAD_SPAN[0] <= bt[i] <= GRIP_PAD_SPAN[1]] for ids_k in ids]
    tuft = hand.skeleton.tip_ids(d)
    wrap_max = GRIP_WRAP_BY_FINGER.get(d, GRIP_WRAP_MAX)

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

    def cost(a):
        """Cette méthode permet de noter une flexion : coussinets loin du cuir ou enfoncés, angles hors bornes et
        enroulement au-delà de la limite du doigt pénalisés."""
        mcp, pip, dip = a
        apply(mcp, pip, dip)
        g1, g2, g3 = (min_gap(hand, grip, i) for i in pads)
        s1, s2, s3 = (min_gap(hand, grip, i) for i in ids)
        pts = [hand.joint_world(names[0]), hand.joint_world(names[1]), hand.joint_world(names[2]),
               hand.joint_world(names[2], "tail")]
        c = abs(g1 - GRIP_TARGET) + abs(g2 - GRIP_TARGET) + GRIP_TIP_WEIGHT * abs(g3 - GRIP_TARGET)
        # la base et le milieu appuient d'abord (contrôle checks.grip_contact), la cascade et les bouts ensuite
        c += GRIP_PAD_COST * (max(0.0, g1 - GRIP_TARGET - GRIP_PAD_SLACK) + max(0.0, g2 - GRIP_TARGET - GRIP_PAD_SLACK))
        c += 3 * max(0.0, -g3 - 0.002)
        c += GRIP_TIP_WEIGHT_OUT * max(0.0, min_gap(hand, grip, tuft) - GRIP_TIP_REST)
        # os à nu (#115, itération 3) : rien ne cède, une phalange qui entre dans le cuir se lit tout de suite
        c += GRIP_SINK_COST * sum(max(0.0, GRIP_SINK_SOFT - g) for g in (s1, s2, s3))
        c += GRIP_ANGLE_COST * (outside(mcp, *bounds[0]) + outside(pip, *bounds[1]) + outside(dip, *GRIP_DIP_RANGE))
        c += GRIP_DIP_HARD * max(0.0, dip - GRIP_DIP_RANGE[1])
        # jointures du milieu et du bout jamais renversées vers le dos (#115, itération 3 : sans peau, le solveur
        # renversait l'auriculaire de -88° pour poser ses coussinets)
        c += GRIP_DIP_HARD * (max(0.0, GRIP_HYPEREXT - pip) + max(0.0, GRIP_HYPEREXT - dip))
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
    g1, g2 = (min_gap(hand, grip, i) for i in pads[:2])
    ok = all(-GRIP_SINK_OK <= g - GRIP_TARGET <= GRIP_CONTACT_TOL for g in (g1, g2))
    GRIP_REPORT.setdefault("tips", {})[d] = {"gaps": [round(g1, 4), round(g2, 4), round(min_gap(hand, grip, ids[2]), 4)],
                                              "tuft_gap": round(min_gap(hand, grip, tuft), 4)}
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
    tuft = hand.skeleton.tip_ids("Thumb")[::2]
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

    def thumb_dir():
        """Cette méthode permet de donner la direction posée de la phalange distale du pouce."""
        return hand.pose_q["Thumb3"] @ tb.axis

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
        # houppe du pouce rentrée dans le poing, pas en l'air au-dessus des doigts (#115, itération 6)
        c += THUMB_TIP_WEIGHT * max(0.0, min_gap(hand, grip, tuft) - GRIP_TIP_REST)
        # pouce qui fait le tour du manche, en biais sur les doigts, pas couché le long du manche à angle droit des
        # doigts (#115, itération 6)
        c += THUMB_ALONG_WEIGHT * max(0.0, abs(thumb_dir().dot(grip.ax)) - THUMB_ALONG_MAX)
        cmc = math.degrees(Matrix.Identity(3).to_quaternion().rotation_difference(
            local["Thumb1"].to_quaternion()).angle)
        # phalanges du pouce jamais renversées vers le dos (la peau s'y replie : faces retournées, constaté à -57°)
        c += 0.002 * (max(0.0, THUMB_HYPEREXT - p[3]) + max(0.0, THUMB_HYPEREXT - p[4]))
        c += 0.01 * max(0.0, p[4] - THUMB_IP_MAX)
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
    # angles (degrés) de la phalange distale du pouce avec l'axe du manche et avec la phalange distale du majeur
    md = (hand.joint_world("Middle3", "tail") - hand.joint_world("Middle3")).normalized()
    GRIP_REPORT["thumb_shaft_angle"] = round(math.degrees(math.acos(min(1.0, abs(thumb_dir().dot(grip.ax))))), 1)
    GRIP_REPORT["thumb_middle_angle"] = round(math.degrees(thumb_dir().angle(md)), 1)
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
        angles, ok = curl_finger(hand, grip, wrist, rot, forearm_dir, local, d)
        GRIP_REPORT[d] = {"flex": angles, "contact": ok}
    GRIP_REPORT["thumb_gap"] = round(rest_thumb(hand, grip, wrist, rot, forearm_dir, local), 4)
    hand.fk(wrist, rot, forearm_dir, local)
    for d in FINGERS:
        pts = [hand.joint_world(f"{d}1"), hand.joint_world(f"{d}2"), hand.joint_world(f"{d}3"),
               hand.joint_world(f"{d}3", "tail")]
        GRIP_REPORT[d]["wrap"] = round(wrap_angle(grip, pts), 1)
    # écart de chaque jointure (centre de la tête du métacarpien) au cuir : l'arche transverse de la paume
    GRIP_REPORT["knuckles"] = {d: round(grip.gap(hand.joint_world(f"{d}1")), 4) for d in FINGERS}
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
