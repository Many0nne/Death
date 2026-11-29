"""Anatomie décharnée du spectre (#81, mains refaites en #109) : avant-bras et mains anatomiques (la droite serre la
faux, la gauche détendue, doigts mi-pliés), torse aux côtes saillantes.

Les mains et la faux sont ce que voit le plus le joueur Mort (première personne, #74) : elles ont le plus de détail.
Depuis #109, l'avant-bras et la main partent d'une vraie main modélisée (base MakeHuman CC0, death/hand.py) au lieu
de doigts en chapelets de sphères : paume avec du volume, métacarpiens et tendons sous la peau, jointures noueuses,
radius et cubitus, doigts de spectre très longs, griffes qui prolongent l'ongle.
"""

import math
import random

from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from lib import mesh, organic
from lib.mesh import Builder, interp, material, smoothstep

from . import hand as handlib
from . import posture, scythe

FINGERS = handlib.FINGERS
# chair grise et sale (couleur de la version jouable ; la texture cuite porte le détail)
FLESH_RGB = (0.24, 0.23, 0.21)
# chemins (points, rayons) des phalanges qui serrent la poignée, pour la mesure du contact : 3 par doigt (index ->
# auriculaire), puis le pouce d'un trait
GRIP_PATHS = []
# articulations des doigts (point, direction du doigt, côté dos, rayon), pour les plis de la chair (detail_strokes)
JOINTS = []
# griffes posées (bout du doigt, direction, dos de l'ongle, longueur), pour les stries de la cuisson
CLAWS = []
# faces retournées par l'adaptation et par la pose, par côté (contrôlé par checks.py : aucune)
FLIPPED = {}
# repères des mains posées, pour les traits de la cuisson : {côté: (poignet, rotation de la main, jointures de base,
# arbre de recherche de la peau)}
FRAMES = {}
# main gauche : la main se casse un peu au poignet, vers l'avant et le bas, et tourne côté pouce vers le haut (degrés)
LEFT_BEND = Vector((0.0, 0.25, -0.12))
LEFT_ROLL = 25


def _side_prefix(side):
    """Cette méthode permet de donner le préfixe des os d'un côté (R_ pour la droite, L_ pour la gauche)."""
    return "R_" if side > 0 else "L_"


def grip():
    """Cette méthode permet de décrire la prise de la faux (centre, axe du manche, rayon du cuir)."""
    return handlib.Grip(scythe.shaft_point(scythe.GRIP_T), scythe.shaft_axis(scythe.GRIP_T), scythe.GRIP_R)


def left_rotation(wr, el):
    """Cette méthode permet d'orienter la main gauche tendue devant le corps : prolonge l'avant-bras en se cassant un
    peu vers l'avant, paume vers le bas, tournée côté pouce vers le haut (main détendue)."""
    y = ((wr - el).normalized() + LEFT_BEND).normalized()
    down = Vector((0.0, 0.25, -1.0))
    z = -(down - y * down.dot(y)).normalized()  # dos de la main vers le haut
    best = None
    for sgn in (1, -1):
        zr = handlib.rotation(y, sgn * math.radians(LEFT_ROLL)) @ z
        x = y.cross(zr)  # main gauche : X canonique = côté index
        if best is None or x.z > best[0]:
            best = (x.z, zr)
    z = best[1]
    return Matrix((y.cross(z), y, z)).transposed()


def hand_mesh(h, name, prefix):
    """Cette méthode permet de créer l'objet Blender d'une main posée, avec ses groupes d'os (préfixe du côté)."""
    import bpy

    verts = h.posed()
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], h.faces)
    me.update()
    ob = mesh.link(bpy.data.objects.new(name, me))
    for p in me.polygons:
        p.use_smooth = True
    groups = {}
    for i, w in enumerate(h.weights):
        for bone, x in w.items():
            if bone not in groups:
                groups[bone] = ob.vertex_groups.new(name=prefix + bone)
            groups[bone].add([i], x, "REPLACE")
    return ob, verts


def claw_creases(claw, rings):
    """Cette méthode permet de garder vives la pointe et l'arête du dos d'une griffe (anneaux de hand.claw_rings, le
    quatrième sommet de chaque anneau sur l'arête) lorsque la subdivision et le détail adouciraient le reste."""
    me = claw.data
    segs = handlib.CLAW_SEGS
    crease = me.attributes.new("crease_edge", "FLOAT", "EDGE")
    ring_verts = rings * segs
    ridge = segs // 4

    def ring(k):
        """Cette méthode permet de donner l'anneau d'un sommet (None pour un centre de bouchon)."""
        return k // segs if k < ring_verts else None

    for e in me.edges:
        a, b = e.vertices
        ra, rb = ring(a), ring(b)
        if all(r is None or r >= rings - 3 for r in (ra, rb)) and (ra is not None or rb is not None):
            crease.data[e.index].value = 1.0
        elif ra is not None and rb is not None and a % segs == ridge and b % segs == ridge:
            crease.data[e.index].value = 0.7


def _phalanx_paths(h, names):
    """Cette méthode permet d'échantillonner des phalanges posées (9 points de la tête à la queue de chaque os)."""
    pts = []
    for name in names:
        head, tail = h.joint_world(name), h.joint_world(name, "tail")
        pts += [head.lerp(tail, m / 8) for m in range(9)]
    return pts


def build_hands():
    """Cette méthode permet de construire les deux avant-bras et leurs mains, chair et griffes, dans la pièce `Hands`
    (skinnée sur les os du corps) ; renvoie (objet, os du corps des bras (nom, tête, queue, parent))."""
    parts = []
    bones = []
    CLAWS.clear()
    GRIP_PATHS.clear()
    JOINTS.clear()
    FRAMES.clear()
    FLIPPED.clear()
    flesh = material("Flesh", FLESH_RGB, 0.0, 0.7)
    for side in (1, -1):
        p = _side_prefix(side)
        h = handlib.Hand(side)
        h.reshape(posture.FOREARM)
        sh, el, wr = posture.arm_chain(side)
        if side > 0:
            _g, _ax, palm, sd = scythe.hand_frame()
            rot, local = handlib.grip_pose(h, grip(), wr, el - wr, (palm, sd))
        else:
            rot = left_rotation(wr, el)
            local = handlib.relaxed_pose(h, wr, rot, el - wr)
        h.fk(wr, rot, el - wr, local)
        ob, verts = hand_mesh(h, f"Hands{'R' if side > 0 else 'L'}", p)
        FLIPPED[p + "reshape"] = h.reshape_flips
        FLIPPED[p + "pose"] = h.flipped_faces(verts)
        organic.set_zone(ob, 0)
        ob.data.materials.append(flesh)
        parts.append(ob)
        bvh = BVHTree.FromPolygons(verts, h.faces)
        bones += [(p + "UpperArm", sh, el, "Spine"), (p + "Forearm", el, wr, p + "UpperArm"),
                  (p + "Hand", wr, h.joint_world("Hand", "tail"), p + "Forearm")]
        for d in handlib.DIGITS:
            for k in (1, 2, 3):
                name = f"{d}{k}"
                parent = p + ("Hand" if k == 1 else f"{d}{k - 1}")
                bones.append((p + name, h.joint_world(name), h.joint_world(name, "tail"), parent))
                head = h.joint_world(name)
                fd = (h.joint_world(name, "tail") - head).normalized()
                z = h.pose_q[name] @ Vector((0, 0, 1))
                dorsal = (z - fd * z.dot(fd)).normalized()
                JOINTS.append((head, fd, dorsal, handlib.surface_dist(bvh, head, dorsal, 0.03)))
            if side > 0:
                names = [f"{d}{k}" for k in (1, 2, 3)]
                if d == "Thumb":
                    GRIP_PATHS.append((_phalanx_paths(h, names[1:]), []))
                else:
                    for name in names:
                        GRIP_PATHS.append((_phalanx_paths(h, [name]), []))
            # griffe : ongle corné qui couvre le bout du doigt et le prolonge ; elle suit la dernière phalange
            rings, tip, fd, up = handlib.claw_rings(h, bvh, d)
            cb = Builder(f"Claw{p}{d}")
            cb.grid(rings, cap_start=True, cap_end=True)
            claw = cb.finish(flesh)
            claw.vertex_groups.new(name=f"{p}{d}3").add(list(range(len(claw.data.vertices))), 1.0, "REPLACE")
            organic.set_zone(claw, 1)
            claw_creases(claw, len(rings))
            CLAWS.append((tip, fd, up, handlib.CLAW_LEN))
            parts.append(claw)
        if side > 0:  # pouce en dernier (les chemins des doigts longs d'abord, cf. checks.grip_contact)
            thumb = GRIP_PATHS.pop(0)
            GRIP_PATHS.append(thumb)
        FRAMES[side] = (wr.copy(), rot.copy(), [h.joint_world(f"{d}1") for d in FINGERS], bvh)
    hands = organic.merge_objects("Hands", parts)
    # une seule matière (une MeshPart Roblox = une matière) : les griffes se distinguent par l'attribut de face
    # « zone » (1), lu par la matière détaillée à la cuisson
    mesh.atlas_uv(hands)
    return hands, bones


def detail_strokes():
    """Cette méthode permet de donner les traits de sculpt de la version détaillée des mains (cuisson) : plis de la
    peau sur chaque jointure, tendons extenseurs du dos de la main, veines sèches, plis du poignet, stries des
    griffes ; profondeur > 0 creuse, < 0 relève."""
    rnd = random.Random(109)
    strokes = []
    trees = [f[3] for f in FRAMES.values()]

    def on_skin(pts):
        """Cette méthode permet de poser les points d'un trait sur la peau la plus proche (sinon le trait, loin de la
        surface, ne creuse rien) ; un point tous les 0,01 stud, pour que le trait suive la courbure de la peau."""
        dense = [pts[0]]
        for a, b in zip(pts, pts[1:]):
            n = max(1, int((b - a).length / 0.01))
            dense += [a.lerp(b, k / n) for k in range(1, n + 1)]
        out = []
        for q in dense:
            hits = [t.find_nearest(q) for t in trees]
            out.append(min((hit for hit in hits if hit[0] is not None), key=lambda hit: hit[3])[0])
        return out

    for p, fd, dorsal, r in JOINTS:
        across = fd.cross(dorsal).normalized()
        for k, off in enumerate((-0.016, -0.006, 0.004, 0.014)):
            c = p + fd * off + dorsal * r * 0.95
            half = r * (0.8 if k in (1, 2) else 0.55)
            pts = [c - across * half + dorsal * (-0.3 * r), c, c + across * half + dorsal * (-0.3 * r)]
            strokes.append((on_skin(pts), 0.005, 0.004 if k in (1, 2) else 0.0025))
    for side, (wr, rot, mcps, _bvh) in FRAMES.items():
        z = rot @ Vector((0, 0, 1))
        y = rot @ Vector((0, 1, 0))
        x = rot @ Vector((1, 0, 0))
        carpus = wr + y * 0.06
        for m in mcps:
            # tendon extenseur : de la jointure de base au poignet, en relief sur le dos (les traits suivent la
            # surface de loin : la profondeur est le long de la normale)
            a = m - (m - carpus).normalized() * 0.03
            pts = [a.lerp(carpus, s) + z * 0.035 for s in (0.0, 0.35, 0.7, 1.0)]
            strokes.append((on_skin(pts), 0.011, -0.006))
        for _ in range(3):  # veines sèches qui serpentent sur le dos de la main et le poignet
            start = wr + y * rnd.uniform(0.12, 0.26) + x * rnd.uniform(-0.08, 0.08) + z * 0.04
            pts = [start]
            for _k in range(5):
                pts.append(pts[-1] - y * 0.06 + x * rnd.uniform(-0.025, 0.025))
            strokes.append((on_skin(pts), 0.006, -0.0018))
        for k in range(3):  # plis de la peau en travers du poignet, sur le dos
            c = wr + y * (0.01 - 0.018 * k) + z * 0.05
            strokes.append((on_skin([c - x * 0.06, c + z * 0.004, c + x * 0.06]), 0.006, 0.0022))
    for tip, direction, up, length in CLAWS:  # stries de la corne le long de la griffe
        d = direction.normalized()
        u = (up - d * up.dot(d)).normalized()
        lat = d.cross(u)
        for sgn in (-1, 0, 1):
            a = tip - d * 0.03 + u * 0.006 + lat * sgn * 0.005
            b = tip + d * length * 0.6 - u * 0.01 + lat * sgn * 0.003
            strokes.append(([a, b], 0.003, 0.0012))
    return strokes


# ---------------------------------------------------------------- torse
# profil du torse le long de la hauteur : (z, centre y, demi-largeur, demi-profondeur) ; cage en tonneau, ventre creusé
TORSO = [
    (0.0, 0.10, 0.30, 0.22),
    (0.55, 0.04, 0.27, 0.17),
    (0.95, 0.01, 0.40, 0.26),
    (1.45, -0.02, 0.49, 0.32),
    (1.85, 0.00, 0.49, 0.30),
    (2.12, 0.04, 0.60, 0.26),
    (2.30, 0.06, 0.24, 0.17),
    (2.50, 0.10, 0.12, 0.12),
    (2.78, 0.26, 0.10, 0.11),
]
# grille : colonnes autour, rangées du bas vers le cou, deux fois plus serrées sur la cage (les côtes sculptées)
TORSO_COLS, TORSO_ROWS = 52, 96
RIBS = 10
# bas du sternum (pointe du rebord costal) et bas de la cage sur les côtés
XIPHOID_Z = 1.28
CAGE_LOW_Z = 0.98


def _torso_rows():
    """Cette méthode permet de répartir les rangées du torse, serrées sur la cage thoracique."""
    lo, hi = TORSO[0][0], TORSO[-1][0]
    return [lo + (hi - lo) * t for t in mesh.warp_samples(
        TORSO_ROWS, lambda t: 1 + 1.3 * smoothstep(0.28, 0.36, t) * smoothstep(0.8, 0.72, t))]


def costal_margin(th):
    """Cette méthode permet de donner la hauteur du rebord costal (bas de la cage) à l'angle th (0 devant) : un V
    renversé qui part du bas du sternum et descend sur les côtés."""
    a = abs(math.atan2(math.sin(th), math.cos(th)))
    return CAGE_LOW_Z + (XIPHOID_Z - CAGE_LOW_Z) * max(0.0, 1 - a / 1.25) ** 1.4


def rib_relief(th, z):
    """Cette méthode permet de donner la forme lisse du torse (multiplicateur du rayon) à l'angle th et à la hauteur z :
    rebord costal, ventre rentré, clavicules, colonne ; les côtes sont sculptées (death/sessions/torso.py)."""
    front = math.cos(th)
    lateral = abs(math.sin(th))
    rel = 0.0
    # sous le rebord costal, le ventre desséché se creuse (surtout devant)
    margin = costal_margin(th)
    below = smoothstep(margin + 0.02, margin - 0.12, z) * smoothstep(0.15, 0.45, z)
    rel -= below * (0.1 + 0.16 * max(0.0, front) ** 1.5)
    # clavicules
    clav = math.exp(-((z - 2.13) / 0.04) ** 2) * smoothstep(0.2, 0.6, lateral) * max(0.0, front)
    rel += 0.08 * clav
    # creux sous les clavicules
    rel -= 0.05 * math.exp(-((z - 2.02) / 0.05) ** 2) * smoothstep(0.2, 0.6, lateral) * max(0.0, front)
    # colonne saillante dans le dos
    spine = math.exp(-((th - math.pi) / 0.12) ** 2) * (0.5 + 0.5 * math.cos(2 * math.pi * z / 0.12))
    rel += 0.04 * spine * smoothstep(0.5, 0.8, z) * smoothstep(2.4, 2.2, z)
    return 1 + rel


def torso_at(th, z, relief=True):
    """Cette méthode permet de placer un point de la surface du torse à l'angle th (0 devant, + vers la droite) et à
    la hauteur z (repère monde)."""
    cy, rx, ry = interp(TORSO, z)
    k = rib_relief(th, z) if relief else 1.0
    # le dos se voûte avec la colonne
    sp = posture.SPINE
    back = interp([(p.z, p.y) for p in sp], z)[0]
    cy += 0.35 * (back - (-0.1))
    return Vector((rx * k * math.sin(th), cy + ry * k * math.cos(th), z))


def torso_normal(th, z):
    """Cette méthode permet de donner la normale extérieure du torse au point (th, z)."""
    e = 1e-3
    around = torso_at(th + e, z) - torso_at(th - e, z)  # vers +X devant (th croît de l'avant vers la droite)
    up = torso_at(th, z + e) - torso_at(th, z - e)
    return up.cross(around).normalized()


def build_torso():
    """Cette méthode permet de construire le torse décharné (pièce `Torso`, base du sculpt), ouvert en haut et en bas,
    sans épaisseur : on ne le voit que du dehors, par les trous de la robe."""
    rows = _torso_rows()

    def pt(i, j):
        """Cette méthode permet de placer le sommet (i autour, 0 devant ; j du bas vers le cou) du torse."""
        return tuple(torso_at(2 * math.pi * i / TORSO_COLS, rows[j]))

    ob = mesh.grid_object("Torso", TORSO_COLS, TORSO_ROWS, pt, uv_shift=TORSO_COLS // 2)
    # tube ouvert : le recalcul des normales peut les tourner vers l'intérieur (masqué en #81 par l'épaisseur) ;
    # sans épaisseur, Roblox n'afficherait que l'intérieur
    me = ob.data
    outward = sum(1 for p in me.polygons if p.normal.dot(Vector((p.center.x, p.center.y - torso_at(0, p.center.z,
                  relief=False).y + interp(TORSO, p.center.z)[2], 0))) > 0)
    if outward < len(me.polygons) / 2:
        me.flip_normals()
    organic.set_zone(ob, 0)
    ob.data.materials.append(material("Flesh", FLESH_RGB, 0.0, 0.7))
    return ob
