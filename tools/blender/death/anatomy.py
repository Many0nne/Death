"""Anatomie décharnée du spectre (#81, mains refaites en #109) : avant-bras et mains anatomiques (la droite serre la
faux, la gauche détendue, doigts mi-pliés), torse aux côtes saillantes.

Les mains et la faux sont ce que voit le plus le joueur Mort (première personne, #74) : elles ont le plus de détail.
Depuis #115 (itération 3), les avant-bras et les mains sont des os à nu ; depuis l'itération 5, ce sont les vrais os
scannés BodyParts3D (CC BY-SA 2.1 JP, CREDITS.md) articulés par #119 (death/skeleton.py, death/hand.py) : carpe,
métacarpiens, phalanges allongées en spectre, houppe au bout des doigts, radius et cubitus ; ivoire vieilli.
"""

import math
import os

from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from lib import mesh, organic
from lib.mesh import interp, material, smoothstep

from . import hand as handlib
from . import posture, scythe, skeleton

FINGERS = handlib.FINGERS
# os ivoire vieilli (couleur de la version jouable ; la texture cuite porte le détail) et chair du torse
BONE_RGB = (0.62, 0.56, 0.43)
FLESH_RGB = (0.24, 0.23, 0.21)
# phalanges de la main droite autour de la poignée, pour la mesure du contact (checks.grip_contact) : (os, points de
# l'os, contact exigé) ; la base et le milieu des doigts longs doivent appuyer, bouts de doigts et pouce ne doivent
# pas s'enfoncer
GRIP_PATHS = []
# mesures des phalanges distales par côté et doigt (longueur d'un bout à l'autre de l'os, rapport à la phalange moyenne
# et celui de la référence, largeur de la houppe et du fût ; écart de la houppe au cuir pour la main qui serre),
# écrites dans les mesures
TIP_REPORT = {}
# faces retournées par la pose, par côté (contrôlé par checks.py : aucune)
FLIPPED = {}
# interstices des articulations des doigts dans la pose du modèle, par côté (checks.py : aucun os n'entre dans son
# voisin)
JOINT_GAPS = {}
# triangles par main
HAND_TRIS = {}
# mains construites, par côté : (main, poignet, rotation de la main, direction de l'avant-bras), pour la version
# détaillée de la cuisson (os pleine résolution dans la pose de cuisson)
BUILT = {}
# main gauche : la main se casse un peu au poignet, vers l'avant et le bas, et tourne côté pouce vers le haut (degrés)
LEFT_BEND = Vector((0.0, 0.25, -0.12))
LEFT_ROLL = 25


def _side_prefix(side):
    """Cette méthode permet de donner le préfixe des os d'un côté (R_ pour la droite, L_ pour la gauche)."""
    return "R_" if side > 0 else "L_"


def grip():
    """Cette méthode permet de décrire la prise de la faux (centre, axe du manche, rayon du cuir)."""
    return handlib.Grip(scythe.placed_point(scythe.HAND_T), scythe.placed_axis(scythe.HAND_T), scythe.GRIP_R)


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


def reference_hand(side, wr, rot, forearm_dir, local, forearm_len, cut=None):
    """Cette méthode permet de poser le scan seulement mis à l'échelle (sans allongement de spectre) comme la main de
    la Mort (mêmes rotations des os) lorsqu'on rend une planche de comparaison ; renvoie (sommets, faces, os)."""
    ref = handlib.Hand(side, spectre=False)
    ref.reshape(forearm_len, cut)
    ref.fk(wr, rot, forearm_dir, local)
    return ref.posed(), ref.faces, [next(iter(w)) for w in ref.weights]


def debug_bones(h, name, geometry, rgb):
    """Cette méthode permet de créer, caché au rendu, un objet d'os posés (référence anatomique posée comme la main)
    lorsqu'on prépare une planche de comparaison (variable d'environnement DTH_HAND_REF, jamais dans la chaîne
    d'export)."""
    import bpy

    verts, faces, owner = geometry
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    for poly in me.polygons:
        poly.use_smooth = True
    ob = mesh.link(bpy.data.objects.new(name, me))
    ob.data.materials.append(material(name, rgb, 0.0, 0.6))
    prefix = _side_prefix(h.side)
    groups = {}
    for i, bone in enumerate(owner):  # os du rig de chaque sommet : l'objet suit la pose des rendus (main ouverte)
        if bone not in groups:
            groups[bone] = ob.vertex_groups.new(name=prefix + bone)
        groups[bone].add([i], 1.0, "REPLACE")
    ob.hide_render = True
    return ob


def hand_mesh(h, name, prefix, verts):
    """Cette méthode permet de créer l'objet Blender d'une main posée (sommets `verts`), avec ses groupes d'os
    (préfixe du côté)."""
    import bpy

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


def set_point_attr(ob, name, values):
    """Cette méthode permet de poser un attribut de sommet (réel) lu par la matière de cuisson des os : `bone_t` (0 à
    la base de l'os, 1 au bout : bouts articulaires salis)."""
    attr = ob.data.attributes.new(name, "FLOAT", "POINT")
    for d, x in zip(attr.data, values):
        d.value = float(x)


def set_bake_co(ob, cos):
    """Cette méthode permet de garder sur les sommets d'une pièce leur place dans la pose de cuisson (attribut
    `bake_co`), lue par bake_pose."""
    attr = ob.data.attributes.new("bake_co", "FLOAT_VECTOR", "POINT")
    for d, co in zip(attr.data, cos):
        d.vector = co


def bake_pose(low):
    """Cette méthode permet de passer la pièce `Hands` dans sa pose de cuisson (main ouverte) lorsque la chaîne la
    cuit ; renvoie la fonction qui la remet dans la pose du modèle (None : pas de pose de cuisson)."""
    attr = low.data.attributes.get("bake_co")
    if attr is None:
        return None
    me = low.data
    saved = [v.co.copy() for v in me.vertices]
    for v, d in zip(me.vertices, attr.data):
        v.co = d.vector
    me.update()

    def restore():
        """Cette méthode permet de remettre la pièce dans la pose du modèle après la cuisson."""
        for v, co in zip(me.vertices, saved):
            v.co = co
        me.update()

    return restore


def _phalanx_paths(h, names, reach=1.0):
    """Cette méthode permet d'échantillonner des phalanges posées (9 points de la tête de chaque os à la part `reach`
    de sa longueur : la phalange distale s'arrête au bout de son os, avant la queue de l'os du rig)."""
    pts = []
    for name in names:
        head, tail = h.joint_world(name), h.joint_world(name, "tail")
        pts += [head.lerp(tail, reach * m / 8) for m in range(9)]
    return pts


# directions des rayons du test d'intérieur (parité)
INSIDE_RAYS = (Vector((0.31, 0.77, 0.56)), Vector((-0.83, 0.12, 0.54)), Vector((0.21, -0.68, -0.7)))


def inside(tree, p):
    """Cette méthode permet de dire si un point est dans un os fermé (arbre de recherche) lorsqu'on mesure un
    interstice : nombre impair de traversées pour la majorité de trois rayons."""
    votes = 0
    for d in INSIDE_RAYS:
        n, o = 0, p.copy()
        for _ in range(32):
            hit = tree.ray_cast(o, d)
            if hit[0] is None:
                break
            n += 1
            o = hit[0] + d * 1e-6
        votes += n % 2
    return votes >= 2


def joint_gaps(h, posed):
    """Cette méthode permet de mesurer, dans la pose, l'interstice de chaque articulation d'un doigt : distance signée
    (négative : l'os entre dans son voisin) entre les sommets de la base d'un os et la surface de l'os qui le précède ;
    renvoie {articulation: distance} (stud)."""
    sk = h.skeleton
    trees = {}

    def tree(name):
        """Cette méthode permet de construire l'arbre de recherche d'un os posé."""
        if name not in trees:
            lo, hi = sk.ranges[name]
            idx = {i: k for k, i in enumerate(range(lo, hi))}
            faces = [[idx[i] for i in f] for f in sk.faces if lo <= f[0] < hi]
            trees[name] = BVHTree.FromPolygons(posed[lo:hi], faces)
        return trees[name]

    out = {}
    for d in handlib.DIGITS:
        chain = ([f"{d}0"] if d != "Thumb" else []) + [f"{d}{k}" for k in (1, 2, 3)]
        for par, child in zip(chain, chain[1:]):
            lo, hi = sk.ranges[child]
            best = 1.0
            for i in range(lo, hi):
                if sk.bone_t[i] > 0.15:
                    continue
                hit = tree(par).find_nearest(posed[i])
                if hit[0] is None:
                    continue
                dist = (posed[i] - hit[0]).length
                # signe de la face la plus proche, confirmé par la parité des rayons (#110 : sur une arête vive de l'os
                # décimé, la face la plus proche changeait de côté et la distance sautait de +0,004 à -0,022 stud
                # entre deux degrés de flexion, sans que l'os entre dans son voisin)
                if (posed[i] - hit[0]).dot(hit[1]) < 0 and inside(tree(par), posed[i]):
                    dist = -dist
                best = min(best, dist)
            out[f"{par}-{child}"] = round(best, 4)
    return out


# poses successives de la main pour placer son poignet (point fixe : la rotation de la main dépend du poignet), et
# écart restant entre le poignet posé et sa place visée, par côté (stud, écrit dans les mesures)
WRIST_PASSES = 3
WRIST_REPORT = {}


def pose_hand(side, el, wr0):
    """Cette méthode permet de construire et poser la main d'un côté (la droite serre le manche, la gauche détendue)
    lorsque son poignet est le vrai centre de rotation du scan (#115, itération 5) : le poignet de la posture `wr0`
    était celui de l'itération 4, le poignet du scan est à `skeleton.wrist_shift()` de lui dans le repère de la main ;
    poser, déplacer le poignet d'autant dans la rotation trouvée, reposer (WRIST_PASSES fois) ; renvoie (main,
    poignet, rotation de la main, rotations des doigts)."""
    shift = skeleton.wrist_shift()
    shift.x *= side
    # coupe de l'avant-bras près du même point du monde qu'à l'itération 4 (dans la manche)
    cut_point = wr0 + (el - wr0).normalized() * skeleton.FOREARM_KEEP
    wr = wr0
    for k in range(WRIST_PASSES + 1):
        if k and side > 0:
            wr = wr0 + rot @ shift
        elif side < 0:
            # main gauche (détendue, rien à serrer) : le poignet avance le long de l'avant-bras, qui reste où il était
            # (le long de la main, cassée de 15° au poignet, il relevait l'avant-bras gauche de 0,01 à 0,02 stud et son
            # dessus entrait dans le champ du viewmodel pendant la traction, mesuré)
            wr = wr0 + (wr0 - el).normalized() * shift.y
        h = handlib.Hand(side)
        h.reshape((wr - el).length, (cut_point - wr).dot((el - wr).normalized()))
        if side > 0:
            rot, local = handlib.grip_pose(h, grip(), wr, el - wr)
        else:
            rot = left_rotation(wr, el)
            local = handlib.relaxed_pose(h, wr, rot, el - wr)
    WRIST_REPORT[_side_prefix(side)[:-1]] = round((wr0 + rot @ shift - wr).length, 4)  # gauche : écart voulu
    h.fk(wr, rot, el - wr, local)
    return h, wr, rot, local


def _roll(head, tail, x):
    """Cette méthode permet de donner l'axe Z d'un os (Blender, X × Y) pour que son axe X soit `x` (rendu perpendiculaire
    à l'os) lorsque l'armature est construite : chaque os plie autour de son X (#110)."""
    y = (tail - head).normalized()
    x = (x - y * x.dot(y)).normalized()
    return x.cross(y)


def arm_bones(h, p, sh, el, wr):
    """Cette méthode permet de décrire les os d'un bras posé (#110) : (nom, tête, queue, parent, axe Z), axes locaux
    propres pour l'animation (#111) : X du bras, de l'avant-bras = axe du coude (angle positif : le coude plie) ; Y du
    radius = axe de pronation (tête du radius -> tête du cubitus) ; X de la main et des phalanges = axe de flexion
    (positif : vers la paume ; pouce : axes mesurés sur le scan, positif vers l'auriculaire), Z de la main côté dos."""
    elbow_x = (el - sh).cross(wr - el)
    if elbow_x.length < 1e-6:
        elbow_x = Vector((0.0, 0.0, 1.0)).cross(wr - el)
    elbow_x.normalize()
    zh = h.pose_q["Hand"] @ Vector((0, 0, 1))
    hand_tail = h.joint_world("Hand", "tail")
    rh, uh = (h.world_point(v, {"Radius": 1.0}) for v in h.pronation)
    out = [(p + "UpperArm", sh, el, "Spine", _roll(sh, el, elbow_x)),
           (p + "Forearm", el, wr, p + "UpperArm", _roll(el, wr, elbow_x)),
           (p + "Radius", rh, uh, p + "Forearm", (lambda y: (zh - y * zh.dot(y)).normalized())((uh - rh).normalized())),
           (p + "Hand", wr, hand_tail, p + "Radius", _roll(wr, hand_tail, zh.cross(hand_tail - wr)))]
    for d in handlib.DIGITS:
        for k in (1, 2, 3):
            name = f"{d}{k}"
            parent = p + ("Hand" if k == 1 else f"{d}{k - 1}")
            head, tail = h.joint_world(name), h.joint_world(name, "tail")
            out.append((p + name, head, tail, parent, _roll(head, tail, handlib.flex_axis(h, name))))
    return out


def build_hands():
    """Cette méthode permet de construire les deux avant-bras et leurs mains, os à nu (phalanges distales comprises),
    dans la pièce `Hands` (skinnée sur les os du corps, chaque os à 100 % sur l'os du rig qui le porte) ; renvoie
    (objet, os du corps des bras (nom, tête, queue, parent))."""
    parts = []
    bones = []
    TIP_REPORT.clear()
    GRIP_PATHS.clear()
    FLIPPED.clear()
    JOINT_GAPS.clear()
    HAND_TRIS.clear()
    ivory = material("Bone", BONE_RGB, 0.0, 0.6)
    for side in (1, -1):
        p = _side_prefix(side)
        sh, el, wr0 = posture.arm_chain(side)
        h, wr, rot, local = pose_hand(side, el, wr0)
        if os.environ.get("DTH_HAND_REF"):  # planches : la référence anatomique posée comme la main
            sfx = "R" if side > 0 else "L"
            debug_bones(h, f"DebugRef{sfx}", reference_hand(side, wr, rot, el - wr, local, h.forearm_len, h.forearm_cut), (0.86, 0.82, 0.7))
        verts = h.posed()
        ob, verts = hand_mesh(h, f"Hands{'R' if side > 0 else 'L'}", p, verts)
        FLIPPED[p + "pose"] = h.flipped_faces(verts)
        JOINT_GAPS[p[:-1]] = joint_gaps(h, verts)
        HAND_TRIS[p[:-1]] = sum(len(f) - 2 for f in h.faces)
        organic.set_zone(ob, 0)
        set_point_attr(ob, "bone_t", h.skeleton.bone_t)
        ob.data.materials.append(ivory)
        parts.append(ob)
        bones += arm_bones(h, p, sh, el, wr)
        for d in handlib.DIGITS:
            if side > 0:
                for k, name in enumerate(f"{d}{k}" for k in (1, 2, 3)):
                    # coussinets de la base et du milieu des doigts longs sur le cuir ; bout du doigt et pouce : ni
                    # contact exigé, ni enfoncement
                    if d == "Thumb" and k == 0:
                        continue
                    reach = h.skeleton.tips[d]["end"] / h.bones[name].length if k == 2 else 1.0
                    GRIP_PATHS.append((p + name, _phalanx_paths(h, [name], reach), d != "Thumb" and k < 2))
            info = {k: v for k, v in h.skeleton.tips[d].items() if k != "end"}
            TIP_REPORT[p + d] = info
            if side > 0:  # main sur le manche : la houppe se pose sur le cuir sans y entrer (checks.py)
                info["grip_gap"] = round(min(grip().gap(verts[i]) for i in h.skeleton.tip_ids(d)), 4)
        # pose de cuisson : main ouverte (doigts dans le prolongement), même poignet ; la cuisson y est faite
        # (occlusion sans ombre entre des doigts serrés), puis appliquée à la pose du modèle
        h.fk(wr, rot, el - wr, {})
        set_bake_co(ob, h.posed())
        h.fk(wr, rot, el - wr, local)
        BUILT[side] = (h, wr, rot, el - wr)
    hands = organic.merge_objects("Hands", parts)
    mesh.atlas_uv(hands)
    return hands, bones


def detailed_hands():
    """Cette méthode permet de construire la version détaillée de la pièce `Hands` pour la cuisson (#115, itération
    5) : les os du scan en pleine résolution (allongés comme la version jouable), dans la pose de cuisson (main
    ouverte), avec leur coordonnée le long de l'os ; None si les mains n'ont pas été construites."""
    import bpy

    if not BUILT:
        return None
    verts, faces, bone_t = [], [], []
    for side in (1, -1):
        h, wr, rot, fdir = BUILT[side]
        sk = skeleton.Skeleton(side, h.forearm_len, h.spectre, detailed=True, cut=h.forearm_cut)
        h.fk(wr, rot, fdir, {})
        base = len(verts)
        verts += [h.world_point(p, w) for p, w in zip(sk.verts, sk.weights)]
        faces += [[i + base for i in f] for f in sk.faces]
        bone_t += sk.bone_t
    me = bpy.data.meshes.new("Hands_hi")
    me.from_pydata(verts, [], faces)
    me.update()
    for p in me.polygons:
        p.use_smooth = True
    hi = mesh.link(bpy.data.objects.new("Hands_hi", me))
    set_point_attr(hi, "bone_t", bone_t)
    low = next((o for o in bpy.data.objects if o.type == "MESH" and o.data.name == "Hands"), None)
    if low is not None:
        hi.matrix_world = low.matrix_world.copy()
    return hi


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
