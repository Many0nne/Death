"""Voile du spectre (#81) : tout le tissu, drapé par simulation sur un corps de substitution tiré de la posture.

- Shroud : suaire qui recouvre le crâne (le relief du visage se devine à travers), tombe sur les épaules et le haut de
  la poitrine, bord effiloché ;
- Cloak : robe lourde qui tombe des épaules en longs plis verticaux, trouée sur la poitrine (le torse décharné se voit
  à travers), ourlet en langues irrégulières ; à os (chaînes Cxx_y animées par Client.CloakAnimator) ;
- Tatters : longues lanières de longueurs très différentes, presque liquides, qui pendent sous la robe et traînent
  vers l'arrière ; pièce séparée (Client.DeathView peut l'estomper), skinnée sur les mêmes os que la robe ;
- Sleeves : manches très larges, épinglées aux épaules, qui pendent sous les bras, poignet en lambeaux.
"""

import math
import random

import bpy
from mathutils import Vector

from lib import cloth, mesh, organic
from lib.mesh import grid_object, interp_cr, material, smoothstep, solidify

from . import posture

GROUND = posture.GROUND
CLOTH_RGB = (0.012, 0.012, 0.016)
_rnd = random.Random(posture.SEED)


def _phases(n):
    """Cette méthode permet de tirer n phases aléatoires (graine fixe) pour les bruits de forme."""
    return [_rnd.uniform(0, 2 * math.pi) for _ in range(n)]


PH = _phases(12)


def wave(th, terms):
    """Cette méthode permet de sommer des sinusoïdes (amplitude, fréquence, phase) autour du corps : bruit périodique
    doux, sans dents de scie."""
    return sum(a * math.sin(f * th + p) for a, f, p in terms)


# ---------------------------------------------------------------- corps de substitution
def collider(ob, thickness=0.03, friction=6.0):
    """Cette méthode permet de faire d'un objet une surface de collision pour le tissu (cachée aux rendus)."""
    ob.modifiers.new("Collision", "COLLISION")
    ob.collision.thickness_outer = thickness
    ob.collision.cloth_friction = friction
    ob.hide_render = True
    return ob


def body_proxies():
    """Cette méthode permet de construire le reste du corps de substitution : cou, épaules osseuses, colonne voûtée,
    puis une colonne qui s'évase sous le bassin (la robe d'un spectre sans jambes ne retombe pas à plat)."""
    s = posture.SHOULDER
    sp = posture.SPINE
    yoke = [
        organic.Node("n", posture.NECK_BASE + Vector((0, 0, 0.12)), 0.13),
        organic.Node("r", s[1] + Vector((0.03, 0, 0)), 0.14, "n"),
        organic.Node("l", s[-1] + Vector((-0.03, 0, 0)), 0.14, "n"),
    ]
    column = [
        organic.Node("c0", sp[4] + Vector((0, -0.02, 0)), 0.3),
        organic.Node("c1", sp[3], 0.46, "c0"),
        organic.Node("c2", sp[2], 0.5, "c1"),
        organic.Node("c3", sp[1], 0.5, "c2"),
        organic.Node("c4", sp[0], 0.5, "c3"),
        organic.Node("c5", Vector((0, -0.18, -1.0)), 0.56, "c4"),
        organic.Node("c6", Vector((0, -0.32, -2.3)), 0.66, "c5"),
    ]
    out = [organic.skin_object("YokeProxy", yoke, subdiv=1), organic.skin_object("ColumnProxy", column, subdiv=1)]
    for ob in out:
        collider(ob)
    return out


def arm_proxy(side):
    """Cette méthode permet de construire le bras de substitution (capsules un peu plus épaisses que le bras) sur lequel
    pend la manche."""
    sh, el, wr = posture.arm_chain(side)
    nodes = [
        organic.Node("s", sh, 0.15),
        organic.Node("e", el, 0.12, "s"),
        organic.Node("w", wr, 0.1, "e"),
    ]
    return collider(organic.skin_object(f"ArmProxy{side}", nodes, subdiv=1), 0.02)


# ---------------------------------------------------------------- robe
COLS, ROWS = 72, 34
CHAINS, CHAIN_BONES = 16, 4
T_SKIN = 0.14  # au-dessus : épinglé pendant le drapé, os racine ; en dessous : chaînes
ROBE = [  # (t, z, demi-largeur, demi-profondeur, centre y) : étroite sous les épaules, s'évase vers le bas
    (0.0, 2.46, 0.25, 0.21, 0.02),
    (0.06, 2.34, 0.6, 0.36, 0.03),
    (0.12, 2.16, 0.8, 0.44, 0.0),
    (0.3, 1.25, 0.7, 0.5, -0.1),
    (0.55, -0.15, 0.78, 0.6, -0.2),
    (0.8, -1.4, 0.95, 0.74, -0.34),
    (1.0, -2.35, 1.1, 0.88, -0.48),
]
HEM = [(0.2, 3, PH[0]), (0.13, 5, PH[1]), (0.07, 9, PH[2]), (0.045, 14, PH[3])]
# trous du voile : (angle, hauteur, demi-largeur angulaire, demi-hauteur) ; bord déchiré par un bruit
HOLES = [(-0.38, 1.42, 0.36, 0.42), (0.22, 0.95, 0.16, 0.2), (1.25, 0.7, 0.14, 0.32), (-1.9, 1.2, 0.12, 0.2)]


def hem_drop(th):
    """Cette méthode permet de donner l'ourlet de la robe (z) à l'angle th : plus long derrière, langues irrégulières."""
    back = 0.5 - 0.5 * math.cos(th)
    return -1.95 - 0.55 * back + wave(th, HEM)


def robe_shape(i, j, ample=0.0):
    """Cette méthode permet de placer un sommet de la robe (colonne i, 0 devant ; rangée j depuis le cou) : `ample`
    élargit le bas (tissu en trop qui plissera au drapé)."""
    th = 2 * math.pi * (i % COLS) / COLS
    t = j / (ROWS - 1)
    z, rx, ry, cy = interp_cr(ROBE, t)
    if t > 0.55:  # l'ourlet suit hem_drop
        k = smoothstep(0.55, 1.0, t)
        z = z + (hem_drop(th) - ROBE[-1][1]) * k
    r = 1 + ample * smoothstep(T_SKIN, 0.5, t)
    # les épaules : la robe s'appuie dessus, plus large de côté
    x, y = rx * r * math.sin(th), cy + ry * r * math.cos(th)
    return (x, y, z)


def robe_start(i, j):
    """Cette méthode permet de placer un sommet de la robe avant le drapé (trop ample : la simulation fait les plis) ;
    un sommet du bord d'un trou glisse sur le contour déchiré, sinon le bord suivrait les cases en escalier."""
    i, j = snap_to_hole(i, j)
    return robe_shape(i, j, ample=0.16)


def hole_index(th, z):
    """Cette méthode permet de donner le trou du voile (indice dans HOLES) où tombe le point (angle, hauteur) de la
    robe, ou None ; bord déchiré par un bruit."""
    for k, (h_th, h_z, w, hgt) in enumerate(HOLES):
        d = math.atan2(math.sin(th - h_th), math.cos(th - h_th))
        rag = 1 + 0.25 * math.sin(7 * math.atan2(z - h_z, d) + PH[4 + k]) + 0.12 * math.sin(13 * d + 5 * z)
        if (d / w) ** 2 + ((z - h_z) / hgt) ** 2 < rag:
            return k
    return None


def hole_at(th, z):
    """Cette méthode permet de savoir si le point (angle, hauteur) de la robe tombe dans un trou du voile."""
    return hole_index(th, z) is not None


def _grid_hole(i, j):
    """Cette méthode permet de donner le trou où tombe le point de grille (i, j) fractionnaire, ou None."""
    th = 2 * math.pi * (i % COLS) / COLS
    return hole_index(th, robe_shape(i, j)[2])


def snap_to_hole(i, j):
    """Cette méthode permet de déplacer (en coordonnées de grille) un sommet du bord d'un trou sur le contour du trou :
    recherche par dichotomie le long de la droite qui va du centre du trou au sommet."""
    if j <= 0 or j >= ROWS - 1:
        return i, j
    faces = [((i + di) % COLS, j + dj) for di in (-1, 0) for dj in (-1, 0)]
    kept = [robe_keep(fi, fj) for fi, fj in faces]
    if all(kept) or not any(kept):
        return i, j
    removed = next(f for f, k in zip(faces, kept) if not k)
    k = _grid_hole(removed[0] + 0.5, removed[1] + 0.5)
    if k is None:
        return i, j
    h_th, h_z = HOLES[k][0], HOLES[k][1]
    ic = (h_th / (2 * math.pi) * COLS) % COLS
    jc = min((abs(robe_shape(ic, jj / 10)[2] - h_z), jj / 10) for jj in range(10 * (ROWS - 1) + 1))[1]
    di = ((i - ic + COLS / 2) % COLS) - COLS / 2
    dj = j - jc

    def inside(s):
        """Cette méthode permet de savoir si le point à la part s du centre du trou au sommet est dans le trou."""
        return _grid_hole(ic + di * s, jc + dj * s) == k

    if not inside(0):
        return i, j
    lo, hi = 0.0, 1.0
    while inside(hi) and hi < 3:
        hi *= 1.5
    for _ in range(24):
        mid = (lo + hi) / 2
        if inside(mid):
            lo = mid
        else:
            hi = mid
    s = hi
    return (ic + di * s) % COLS, jc + dj * s


def robe_keep(i, j):
    """Cette méthode permet de garder une case de la robe (False : trou du voile)."""
    th = 2 * math.pi * (i + 0.5) / COLS
    _x, _y, z = robe_shape(i + 0.5, j + 0.5)
    return not hole_at(th, z)


def expected_cloak_vertices():
    """Cette méthode permet de compter les sommets que la grille de la robe doit garder (ceux d'au moins une case non
    trouée) lorsqu'on vérifie que le drapé n'en a ni ajouté ni retiré (poids d'os recalculés d'après la grille)."""
    used = set()
    for j in range(ROWS - 1):
        for i in range(COLS):
            if robe_keep(i, j):
                used.update({(i, j), ((i + 1) % COLS, j), (i, j + 1), ((i + 1) % COLS, j + 1)})
    return len(used)


def chain_t(b):
    """Cette méthode permet de donner la hauteur relative (t) du début de l'os b d'une chaîne."""
    return T_SKIN + (1.0 - T_SKIN) * b / CHAIN_BONES


def robe_weights(i, j):
    """Cette méthode permet de répartir un sommet de la robe entre l'os racine et les deux chaînes voisines."""
    t = j / (ROWS - 1)
    if t <= T_SKIN:
        return {"Root": 1.0}
    c = i * CHAINS / COLS
    c0 = int(c) % CHAINS
    c1 = (c0 + 1) % CHAINS
    wc = c - int(c)
    s = (t - T_SKIN) / (1.0 - T_SKIN) * CHAIN_BONES
    out = {}
    root_w = max(0.0, 1 - s / 0.5)
    for b in range(CHAIN_BONES):
        wb = max(0.0, 1 - abs(s - (b + 0.5)))
        if b == CHAIN_BONES - 1 and s > b + 0.5:
            wb = 1.0
        if b == 0 and s < 0.5:
            wb = s / 0.5
        if wb > 0:
            out[f"C{c0:02d}_{b}"] = out.get(f"C{c0:02d}_{b}", 0) + wb * (1 - wc)
            out[f"C{c1:02d}_{b}"] = out.get(f"C{c1:02d}_{b}", 0) + wb * wc
    if root_w > 0:
        out["Root"] = root_w
    total = sum(out.values())
    return {k: v / total for k, v in out.items()}


def build_armature(cloak):
    """Cette méthode permet de créer l'armature de la robe (racine + chaînes), chaque os posé sur la robe drapée
    d'après les indices de grille ; la dernière chaîne descend jusqu'au bas des lanières."""
    index = mesh.grid_index(cloak)
    co = cloak.data.vertices
    arm = bpy.data.armatures.new("CloakRig")
    ob = mesh.link(bpy.data.objects.new("CloakRig", arm))
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    root = arm.edit_bones.new("Root")
    root.head, root.tail = (0, 0, 1.6), (0, 0, 2.2)
    for c in range(CHAINS):
        col = int(c * COLS / CHAINS)
        parent = root
        for b in range(CHAIN_BONES):
            eb = arm.edit_bones.new(f"C{c:02d}_{b}")
            j0 = round(chain_t(b) * (ROWS - 1))
            j1 = round(chain_t(b + 1) * (ROWS - 1))
            # une case trouée n'a pas de sommet : on prend la colonne voisine qui en a un
            eb.head = _grid_co(co, index, col, j0)
            eb.tail = _grid_co(co, index, col, j1)
            eb.parent = parent
            eb.use_connect = b > 0
            parent = eb
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def _grid_co(co, index, col, j):
    """Cette méthode permet de trouver la position du sommet (col, j) de la grille, ou du plus proche sur la rangée."""
    for d in range(COLS):
        for c in (col + d, col - d):
            k = index.get((c % COLS, j))
            if k is not None:
                return co[k].co.copy()
    raise KeyError(f"rangée {j} vide")


def bone_segments(rig):
    """Cette méthode permet de relever (tête, queue) monde de chaque os de chaîne, pour skinner les lanières."""
    return {b.name: (rig.matrix_world @ b.head_local, rig.matrix_world @ b.tail_local)
            for b in rig.data.bones if b.name != "Root"}


def build_cloak(drape=True, frames=70):
    """Cette méthode permet de construire la robe trouée : drapée sur le corps de substitution (épinglée aux épaules),
    puis skinnée sur l'armature de la robe."""
    cloak = grid_object("Cloak", COLS, ROWS, robe_start if drape else robe_shape, keep=robe_keep, uv_shift=COLS // 2)
    if drape:
        mesh.set_group(cloak, "Pin", lambda i, j: 1.0 if j / (ROWS - 1) <= T_SKIN + 1e-6 else 0.0)
        cloth.drape(cloak, "Pin", frames=frames, stiffness=18.0)
        cloak.vertex_groups.remove(cloak.vertex_groups["Pin"])
    rig = build_armature(cloak)
    mesh.set_weights(cloak, robe_weights)
    solidify(cloak, 0.05)
    mod = cloak.modifiers.new("Rig", "ARMATURE")
    mod.object = rig
    cloak.parent = rig
    cloak.data.materials.append(material("CloakCloth", CLOTH_RGB, 0, 0.95))
    return rig, cloak


# ---------------------------------------------------------------- suaire
# grille du suaire : colonnes autour du crâne (plus serrées sur le visage), rangées du sommet au bas du voile
SC, SR = 60, 44
# part des rangées posées sur le crâne (le reste tombe) : le visage a la résolution
SKULL_ROWS = 0.56
# tension du tissu : part du relief du crâne gardée sur les bosses (pommettes, arcade, mâchoire) et dans les creux
# (orbites, joues, tempes : le tissu tendu les enjambe en partie)
HUG_RIDGE = 0.95
HUG_HOLLOW = 0.62
CLOTH_GAP = 0.03  # épaisseur du tissu posé sur le crâne
SHROUD_HEM = [(0.07, 4, PH[5]), (0.05, 7, PH[6]), (0.035, 11, PH[7])]


def shroud_hem(th):
    """Cette méthode permet de donner le bas du suaire (z) : court devant (les clavicules et le haut des côtes se
    voient par les trous de la robe), long sur les épaules et dans le dos."""
    front = max(0.0, math.cos(th))
    return 1.72 + 0.42 * front ** 2 - 0.12 * (0.5 - 0.5 * math.cos(th)) + wave(th, SHROUD_HEM)


SHROUD_FOLDS = [(0.1, 7, PH[10]), (0.05, 11, PH[11]), (0.03, 17, PH[5])]
SHROUD_AXIS = Vector((0.0, 0.06, 0.0))  # axe vertical du rideau (repère du corps)


def support_radius(th, z):
    """Cette méthode permet de donner la distance à l'axe du corps, à l'angle th et à la hauteur z, du dessus de la robe
    (cou, épaules, poitrine) sur lequel le rideau du suaire vient se poser."""
    if z >= ROBE[0][1]:
        return 0.0
    keys = [(-k[1], k[2], k[3], k[4]) for k in ROBE]  # profil indexé par la hauteur (croissante en -z)
    rx, ry, cy = interp_cr(keys, -z)
    # rayon de l'ellipse (centrée en cy) dans la direction th, mesuré depuis l'axe du rideau
    d = Vector((math.sin(th), math.cos(th), 0.0))
    a = d.x * d.x / (rx * rx) + d.y * d.y / (ry * ry)
    b = 2 * d.y * (SHROUD_AXIS.y - cy) / (ry * ry)
    c = (SHROUD_AXIS.y - cy) ** 2 / (ry * ry) - 1
    disc = max(b * b - 4 * a * c, 0.0)
    return (-b + math.sqrt(disc)) / (2 * a)


def shroud_release(u):
    """Cette méthode permet de donner la hauteur du crâne (0 sommet, 1 sous la mâchoire) où le tissu quitte le crâne
    dans la colonne u (0 devant) : sous le menton devant, à l'angle de la mâchoire sur les côtés, à l'occiput derrière."""
    front = 0.5 + 0.5 * math.cos(2 * math.pi * u)
    return 0.56 + 0.37 * front ** 1.3


def cloth_on_skull(u, vs):
    """Cette méthode permet de placer le tissu tendu sur le crâne au point (u, vs) : il épouse les bosses, enjambe
    en partie les creux, à CLOTH_GAP de la surface."""
    smooth = posture.skull_point(u, vs, relief=False)
    rough = posture.skull_point(u, vs)
    c = posture.SKULL_CENTER
    hollow = (rough - c).length < (smooth - c).length
    return smooth.lerp(rough, HUG_HOLLOW if hollow else HUG_RIDGE) + _skull_normal(u, vs) * CLOTH_GAP


def _shroud_columns():
    """Cette méthode permet de répartir les colonnes du suaire autour du crâne, deux fois plus serrées sur le visage."""
    return mesh.warp_samples(SC, lambda u: 1 + 1.4 * max(0.0, math.cos(2 * math.pi * u)) ** 2, closed=True)


def shroud_shape_fn():
    """Cette méthode permet de construire la fonction de placement du suaire (colonnes réparties une fois)."""
    cols = _shroud_columns()

    def fn(i, j):
        """Cette méthode permet de placer le sommet (i autour, j du sommet au bas) du suaire : il épouse le crâne
        jusqu'à sa ligne de chute (menton, mâchoire, occiput), puis tombe en rideau sur le cou et les épaules."""
        u = cols[i % SC]
        k = j / (SR - 1)
        rel = shroud_release(u)
        if k <= SKULL_ROWS:
            return cloth_on_skull(u, 0.03 + (rel - 0.03) * k / SKULL_ROWS)
        s = (k - SKULL_ROWS) / (1 - SKULL_ROWS)
        p0 = cloth_on_skull(u, rel)
        tangent = (cloth_on_skull(u, rel + 0.01) - cloth_on_skull(u, rel - 0.01)).normalized()
        flat = Vector((p0.x - SHROUD_AXIS.x, p0.y - SHROUD_AXIS.y, 0.0))
        th = math.atan2(flat.x, flat.y)
        z1 = shroud_hem(th)
        r1 = support_radius(th, z1) + 0.1
        p1 = SHROUD_AXIS + Vector((r1 * math.sin(th), r1 * math.cos(th), z1))
        length = (p1 - p0).length
        # Hermite : le tissu part tangent au crâne, arrive presque vertical sur le corps
        h00, h10 = 2 * s ** 3 - 3 * s * s + 1, s ** 3 - 2 * s * s + s
        h01, h11 = -2 * s ** 3 + 3 * s * s, s ** 3 - s * s
        p = p0 * h00 + tangent * (0.9 * length) * h10 + p1 * h01 + Vector((0, 0, -0.6 * length)) * h11
        # il ne rentre pas dans le corps : maximum adouci avec le dessus de la robe
        flat = Vector((p.x - SHROUD_AXIS.x, p.y - SHROUD_AXIS.y, 0.0))
        a = flat.length
        b = support_radius(th, p.z) + 0.08
        r = 0.5 * (a + b + math.sqrt((a - b) ** 2 + 0.1 ** 2))
        r *= 1 + smoothstep(0.1, 0.6, s) * wave(th + 0.25 * s, SHROUD_FOLDS)
        d = flat.normalized() if a > 1e-6 else Vector((math.sin(th), math.cos(th), 0.0))
        return SHROUD_AXIS + d * r + Vector((0, 0, p.z))

    return fn


def _skull_normal(u, v):
    """Cette méthode permet de donner la normale extérieure du crâne lisse au point (u, v)."""
    e = 1e-3
    du = posture.skull_point(u + e, v, relief=False) - posture.skull_point(u - e, v, relief=False)
    dv = posture.skull_point(u, v + e, relief=False) - posture.skull_point(u, v - e, relief=False)
    n = dv.cross(du).normalized()
    c = posture.SKULL_CENTER
    if n.dot(posture.skull_point(u, v, relief=False) - c) < 0:
        n = -n
    return n


def build_shroud():
    """Cette méthode permet de construire le suaire, forme dessinée d'un seul tenant (tissu tendu sur le crâne, rideau
    posé sur le corps) ; le sculpt (tools/blender/death/sessions/head.py) creuse ensuite le visage et les plis."""
    ob = grid_object("Shroud", SC, SR, shroud_shape_fn())
    mesh.cap_row(ob, 0, inward=0.01)
    solidify(ob, 0.04)
    ob.data.materials.append(material("ShroudCloth", CLOTH_RGB, 0, 0.95))
    return ob


# ---------------------------------------------------------------- manches
SLC, SLR = 28, 24


# #111, retour de l'utilisateur : la manche s'arrête au poignet, on voit le début de la main (elle couvrait la prise,
# « comme s'il agrippait la faux avec la cape ») : l'axe s'arrête SLEEVE_SHORT stud avant le poignet, l'ourlet ne le
# dépasse plus que de CUFF_TOP (dessus) à CUFF_TOP + CUFF_LOW (dessous, où le tissu pend)
SLEEVE_SHORT = 0.16
CUFF_TOP = 0.0
CUFF_LOW = 0.16


def sleeve_frame(side):
    """Cette méthode permet de donner l'axe de la manche (points de l'épaule au poignet) et le rayon de chaque point."""
    sh, el, wr = posture.arm_chain(side)
    wr = wr - (wr - el).normalized() * SLEEVE_SHORT
    pts = []
    for k in range(SLR):
        s = k / (SLR - 1)
        # de l'épaule (rentrée sous la robe) au poignet, en passant par le coude
        if s < 0.5:
            p = sh.lerp(el, s / 0.5)
        else:
            p = el.lerp(wr, (s - 0.5) / 0.5)
        pts.append(p)
    return pts


def sleeve_start(side):
    """Cette méthode permet de construire la fonction de placement d'une manche avant le drapé : tube évasé autour du
    bras, épaule rentrée dans la robe, bord du poignet en lambeaux plus longs dessous."""
    pts = sleeve_frame(side)
    frames = []
    prev = None
    for k, p in enumerate(pts):
        t = (pts[min(k + 1, SLR - 1)] - pts[max(k - 1, 0)]).normalized()
        if prev is None:
            ref = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
            n = t.cross(ref).normalized()
        else:
            n = (prev - t * prev.dot(t)).normalized()
        prev = n
        frames.append((p, t, n, t.cross(n)))
    ph = PH[8] if side > 0 else PH[9]

    def fn(i, j):
        """Cette méthode permet de placer le sommet (i autour, j le long) de la manche."""
        p, t, n, b = frames[j]
        a = 2 * math.pi * i / SLC
        s = j / (SLR - 1)
        r = 0.17 + 0.42 * s ** 2.2
        d = n * math.cos(a) + b * math.sin(a)
        q = p + d * r
        if s > 0.8:  # lambeaux du poignet : plus longs sur le dessous (là où le tissu pend)
            low = max(0.0, -d.z)
            q += t * (CUFF_TOP + CUFF_LOW * low) * (s - 0.8) / 0.2 * (1 + 0.5 * math.sin(5 * a + ph))
        return q

    return fn


# manche de la faux sous la main droite (#110) : la manche droite tombe autour (pas au travers), de SHAFT_SPAN (en t
# du manche) de part et d'autre de la main, rayon de la poignée et une marge
SHAFT_SPAN = 0.12
SHAFT_MARGIN = 0.03


def shaft_proxy():
    """Cette méthode permet de construire le manche de substitution (la faux posée dans la main droite, #110) sur
    lequel s'arrête la manche droite pendant le drapé."""
    from . import scythe

    ts = [scythe.HAND_T - SHAFT_SPAN, scythe.HAND_T, scythe.HAND_T + SHAFT_SPAN]
    nodes = [organic.Node(f"t{k}", scythe.placed_point(t), scythe.GRIP_R + SHAFT_MARGIN, f"t{k - 1}" if k else None)
             for k, t in enumerate(ts)]
    return collider(organic.skin_object("ShaftProxy", nodes, subdiv=1), 0.02)


def sleeve_skeleton(side):
    """Cette méthode permet de donner le squelette d'une manche (épaule, coude, poignet) : elle suit l'os du bras ou de
    l'avant-bras le plus proche (bras animables, #55)."""
    sh, el, wr = posture.arm_chain(side)
    p = "R_" if side > 0 else "L_"
    return [
        organic.Node("s", sh, 0.15, None, p + "UpperArm"),
        organic.Node("e", el, 0.12, "s", p + "UpperArm"),
        organic.Node("w", wr, 0.1, "e", p + "Forearm"),
    ]


# Os de la manche (#111) : le pan qui pend sous l'avant-bras et l'ourlet du poignet portent deux os, sous l'avant-bras
# (`<côté>_Sleeve1` puis `<côté>_Sleeve2`), que Shared.SleeveMotion balance (traîne, retard sur les gestes, ondulation)
# en première personne comme vue d'un mortel. Le tissu serré autour du bras (moins de DRAPE_TIGHT de l'axe) suit le
# bras seul ; au-delà, il passe peu à peu sur les os de la manche, à partir de DRAPE_FROM sur l'avant-bras (0 coude,
# 1 poignet), au plus DRAPE_MAX.
DRAPE_BONES = ("Sleeve1", "Sleeve2")
DRAPE_FROM = 0.3
DRAPE_TIGHT = 0.14
DRAPE_LOOSE = 0.34
DRAPE_MAX = 0.9
# os des manches de la dernière construction : (nom, tête, queue, parent, axe Z), ajoutés à l'armature du corps
SLEEVE_BONES = []


def drape_bones(ob, side):
    """Cette méthode permet de placer les deux os d'une manche drapée (tête sur l'axe de l'avant-bras, vers le bas du pan
    qui pend, puis jusqu'au point le plus bas de l'ourlet) et de leur donner leurs poids, pris sur ceux du bras ; renvoie
    les os (nom, tête, queue, parent, axe Z)."""
    _sh, el, wr = posture.arm_chain(side)
    p = "R_" if side > 0 else "L_"
    axis = wr - el
    length = axis.length
    axis.normalize()
    pts = [ob.matrix_world @ v.co for v in ob.data.vertices]

    def split(q):
        """Cette méthode permet de donner la position le long de l'avant-bras (0 coude, 1 poignet) et l'écart à l'axe."""
        u = (q - el).dot(axis) / length
        return u, q - (el + axis * (u * length))

    # direction du pan : moyenne des écarts des sommets lâches de la moitié du poignet, pondérée par leur écart
    hang = Vector()
    for q in pts:
        u, o = split(q)
        if u > 0.5 and o.length > DRAPE_LOOSE:
            hang += o * o.length
    hang = hang.normalized() if hang.length > 1e-6 else Vector((0, 0, -1))
    low = max(pts, key=lambda q: split(q)[1].dot(hang) + 0.3 * max(0.0, split(q)[0]))
    head = el + axis * (DRAPE_FROM * length)
    mid = head.lerp(low, 0.5)
    x = axis.cross(hang)
    bones = [(p + DRAPE_BONES[0], head, mid, p + "Forearm", (lambda y: x.cross(y))((mid - head).normalized())),
             (p + DRAPE_BONES[1], mid, low, p + DRAPE_BONES[0], (lambda y: x.cross(y))((low - mid).normalized()))]
    seg = low - head
    groups = {g.index: g.name for g in ob.vertex_groups}
    g1 = ob.vertex_groups.new(name=bones[0][0])
    g2 = ob.vertex_groups.new(name=bones[1][0])
    for v, q in zip(ob.data.vertices, pts):
        u, o = split(q)
        # seul le tissu du côté du pan suit les os de la manche : le dessus du bras, levé avec lui, découvrait l'avant-bras
        # (rendu de contrôle, os tournés de 35°)
        side_k = smoothstep(-0.1, 0.6, o.normalized().dot(hang)) if o.length > 1e-6 else 0.0
        w = (DRAPE_MAX * side_k * smoothstep(DRAPE_TIGHT, DRAPE_LOOSE, o.length)
             * smoothstep(DRAPE_FROM - 0.25, DRAPE_FROM + 0.2, u))
        if w <= 1e-4:
            continue
        k2 = smoothstep(0.35, 0.95, (q - head).dot(seg) / seg.length_squared)
        for ge in v.groups:
            ob.vertex_groups[groups[ge.group]].add([v.index], ge.weight * (1 - w), "REPLACE")
        if w * (1 - k2) > 1e-4:
            g1.add([v.index], w * (1 - k2), "REPLACE")
        if w * k2 > 1e-4:
            g2.add([v.index], w * k2, "REPLACE")
    return bones


def build_sleeves(drape=True, frames=50):
    """Cette méthode permet de construire les deux manches (pièce `Sleeves`) : épinglées à l'épaule, elles tombent sur
    le bras de substitution et pendent sous lui, très larges ; skinnées sur les os des bras, le pan qui pend sur les
    deux os de la manche (#111, SLEEVE_BONES)."""
    obs = []
    SLEEVE_BONES.clear()
    for side in (1, -1):
        ob = grid_object(f"Sleeve{side}", SLC, SLR, sleeve_start(side))
        if drape:
            proxies = [arm_proxy(side)] + ([shaft_proxy()] if side > 0 else [])
            mesh.set_group(ob, "Pin", lambda i, j: 1.0 if j <= 3 else 0.0)
            cloth.drape(ob, "Pin", frames=frames, stiffness=14.0, mass=0.25, bending=2.0)
            ob.vertex_groups.remove(ob.vertex_groups["Pin"])
            for proxy in proxies:
                bpy.data.objects.remove(proxy, do_unlink=True)
        organic.skeleton_weights(ob, sleeve_skeleton(side), blend=1.5)
        SLEEVE_BONES.extend(drape_bones(ob, side))
        obs.append(ob)
    sleeves = organic.merge_objects("Sleeves", obs)
    mesh.atlas_uv(sleeves)
    solidify(sleeves, 0.04)
    sleeves.data.materials.clear()
    sleeves.data.materials.append(material("SleeveCloth", CLOTH_RGB, 0, 0.95))
    return sleeves


# ---------------------------------------------------------------- lanières
STRIPS = 40
STRIP_ROWS = 22
STRIP_COLS = 3  # sommets en travers d'une lanière (gouttière en V adoucie par le lissage)
STRIP_FLOOR = GROUND + 0.3  # une lanière se couche en traîne au-dessus du sol, sans le toucher
# recul maximal derrière la racine (studs) : sans collision, une traîne plus longue passerait à travers un mur dos
# auquel la Mort se cache et la trahirait dans la pièce voisine
TRAIL_MAX = 2.6


def strip_specs():
    """Cette méthode permet de tirer les lanières (graine fixe) : angle d'attache, longueur (très inégales : les plus
    longues derrière, jusqu'à ~4 studs, un quart de lambeaux courts), largeur, torsion, ondulation de coulure."""
    rnd = random.Random(posture.SEED * 7)
    out = []
    for k in range(STRIPS):
        th = 2 * math.pi * (k + rnd.uniform(-0.4, 0.4)) / STRIPS
        back = 0.5 - 0.5 * math.cos(th)
        length = 1.0 + 2.0 * back ** 1.2 + rnd.uniform(0.0, 1.0) * (0.5 + 0.9 * back)
        if rnd.random() < 0.25:
            length *= rnd.uniform(0.3, 0.5)  # lambeaux courts
        out.append({
            "th": th,
            "length": length,
            "width": rnd.uniform(0.12, 0.34),
            "twist": rnd.uniform(-0.8, 0.8),
            "sway": rnd.uniform(0.04, 0.12),
            "waves": rnd.uniform(1.5, 3.0),
            "phase": rnd.uniform(0, 2 * math.pi),
            "drip": rnd.random() < 0.6,
        })
    return out


def strip_root(cloak, th):
    """Cette méthode permet de trouver le point d'attache d'une lanière sous la robe drapée : un peu au-dessus de
    l'ourlet de la colonne la plus proche, légèrement rentré."""
    index = mesh.grid_index(cloak)
    i = round(th / (2 * math.pi) * COLS) % COLS
    j = ROWS - 9
    p = _grid_co(cloak.data.vertices, index, i, j)
    inward = Vector((-p.x, -(p.y + 0.3), 0)).normalized()
    return p + inward * 0.09


def strip_path(root, spec):
    """Cette méthode permet de suivre l'axe d'une lanière depuis son attache, raccourcie au besoin pour ne pas reculer
    au-delà de TRAIL_MAX derrière la racine ; renvoie les points."""
    length = spec["length"]
    for _ in range(8):
        pts = _strip_axis(root, spec, length)
        reach = -min(p.y for p in pts)
        if reach <= TRAIL_MAX:
            return pts
        length *= max(0.2, (TRAIL_MAX + root.y) / max(1e-3, reach + root.y)) * 0.97
    return pts


def _strip_axis(root, spec, length):
    """Cette méthode permet de tracer l'axe d'une lanière de longueur donnée : elle plonge en diagonale vers l'arrière,
    de plus en plus couchée, ondule comme une coulure, et son bout se relève au-dessus du sol comme une fumée."""
    out = Vector((math.sin(spec["th"]), math.cos(spec["th"]), 0))
    side = Vector((math.cos(spec["th"]), -math.sin(spec["th"]), 0))
    back_k = 0.5 - 0.5 * math.cos(spec["th"])
    step = length / (STRIP_ROWS - 1)
    pts = []
    p = root.copy()
    for k in range(STRIP_ROWS):
        pts.append(p.copy())
        s = k / (STRIP_ROWS - 1)
        # angle à la verticale, vers l'arrière : presque droite à l'attache, couchée au bout
        ang = 0.1 + 0.4 * back_k ** 1.5 + (0.35 + 0.8 * back_k) * s ** 1.1
        d = Vector((0, -math.sin(ang), -math.cos(ang))) + out * (0.08 * (1 - s))
        # coulure : ondule de côté, de plus en plus en descendant
        d += side * (spec["sway"] * 6 * s * math.cos(2 * math.pi * spec["waves"] * s + spec["phase"]))
        # près du sol, elle se couche puis se relève un peu
        if p.z < STRIP_FLOOR + 0.4:
            k_floor = max(0.0, (p.z - STRIP_FLOOR) / 0.4)
            d.z = max(d.z * k_floor, 0.2 * (1 - k_floor))
            d.y = min(d.y, -0.8)
        p = p + d.normalized() * step
    return pts


def strip_width(spec, s):
    """Cette méthode permet de donner la largeur d'une lanière au point s : s'effile, puis coulure (étranglement,
    goutte, pointe) pour certaines."""
    # étroite à l'attache (cachée sous la robe), pleine largeur à la sortie, puis s'effile
    w = spec["width"] * (0.35 + 0.65 * smoothstep(0.0, 0.22, s)) * (1 - 0.75 * s ** 1.2)
    if spec["drip"] and s > 0.78:
        k = (s - 0.78) / 0.22
        w *= 0.55 + 0.45 * math.cos(2.4 * math.pi * k) * (1 - k)
    return max(w, 0.004)


def build_tatters(cloak, rig):
    """Cette méthode permet de construire les lanières (pièce `Tatters`) : rubans creusés en gouttière, tordus,
    effilés en coulures ; skinnées sur les deux chaînes de la robe les plus proches."""
    from lib.mesh import Builder

    b = Builder("Tatters")
    weights = []
    segs = bone_segments(rig)
    for spec in strip_specs():
        root = strip_root(cloak, spec["th"])
        pts = strip_path(root, spec)
        out = Vector((math.sin(spec["th"]), math.cos(spec["th"]), 0))
        rows = []
        for k, p in enumerate(pts):
            s = k / (STRIP_ROWS - 1)
            t = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
            across = t.cross(out).normalized()
            normal = across.cross(t)
            tw = spec["twist"] * s
            across, normal = (across * math.cos(tw) + normal * math.sin(tw),
                              normal * math.cos(tw) - across * math.sin(tw))
            w = strip_width(spec, s)
            row = []
            for m in range(STRIP_COLS):
                a = 2 * m / (STRIP_COLS - 1) - 1
                # gouttière : les bords se relèvent un peu
                row.append(p + across * (a * w) + normal * (0.25 * w * a * a))
            rows.append(row)
        vs = b.grid(rows, closed_u=False)
        for row in vs:
            for v in row:
                weights.append((v, tatter_weights(v.co, spec["th"], segs)))
    ob = b.finish(material("TatterCloth", CLOTH_RGB, 0, 0.95))
    # les sommets du bmesh sont recréés dans le même ordre : index = rang d'ajout
    groups = {}
    for k, (_v, w) in enumerate(weights):
        for name, x in w.items():
            if name not in groups:
                groups[name] = ob.vertex_groups.new(name=name)
            groups[name].add([k], x, "REPLACE")
    mesh.atlas_uv(ob)
    solidify(ob, 0.025)
    mod = ob.modifiers.new("Rig", "ARMATURE")
    mod.object = rig
    ob.parent = rig
    return ob


def tatter_weights(p, th, segs):
    """Cette méthode permet de skinner un sommet de lanière : les deux chaînes voisines (selon l'angle), puis l'os de
    la chaîne le plus proche en hauteur (le dernier sous l'ourlet), fondu entre os voisins."""
    c = (th % (2 * math.pi)) / (2 * math.pi) * CHAINS
    c0 = int(c) % CHAINS
    c1 = (c0 + 1) % CHAINS
    wc = c - int(c)
    out = {}
    for chain, wchain in ((c0, 1 - wc), (c1, wc)):
        best = []
        for b in range(CHAIN_BONES):
            head, tail = segs[f"C{chain:02d}_{b}"]
            d, _t = organic.point_segment(Vector((0, 0, p.z)), Vector((0, 0, head.z)), Vector((0, 0, tail.z)))
            best.append((d, b))
        best.sort()
        d0, b0 = best[0]
        d1, b1 = best[1]
        k = 0.5 * max(0.0, 1 - (d1 - d0) / 0.3)
        for b, x in ((b0, 1 - k), (b1, k)):
            if x > 0:
                name = f"C{chain:02d}_{b}"
                out[name] = out.get(name, 0.0) + x * wchain
    total = sum(out.values())
    return {k: v / total for k, v in out.items() if v > 1e-4}
