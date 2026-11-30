"""Poses clés du viewmodel de la Mort (#111) : images clés sur le rig du corps, doigts compris. Sans interface.

  blender -b --factory-startup --python tools/blender/viewmodel_keys.py -- [--no-drape] [--render <dossier>]
      [--blend <sortie.blend>] [--size <largeur>]

Construit le modèle (tools/blender/death_model.py), puis pour chaque pose clé de POSES :
- place la faux (point de prise, direction du manche et de la lame, vus de la caméra du joueur) ; la main droite la
  serre comme sur le modèle (la faux ne glisse plus : elle suit l'os R_Hand) ;
- pose chaque bras par IK (épaule fixe, coude vers un pôle), la pronation par l'os du radius (angle qui laisse au
  poignet la plus petite rotation), la main à sa cible (sur le manche, paume vers le haut, tendue...) ;
- pose les doigts : prise du modèle (main droite), prise du manche par le solveur (main gauche au-dessus de la droite),
  main détendue, ouverte ou en griffe ;
- pose l'armature (`BodyRig`) et insère les images clés de l'Action `Viewmodel` (une image par pose) ;
- rend la pose vue de la caméra du joueur (champ de 80°, écran de 1611 x 759) si --render est donné.

Écrit `src/shared/DeathViewmodelKeys.luau` (repère Roblox de la racine du modèle) : os du corps (nom, parent, tête au
repos), rotation locale de chaque os par pose (rotation autour de sa tête, après celle de son parent, axes de la
racine), repère de la racine dans l'espace de la caméra (VIEW). Le client compose ces rotations le long du rig
(Shared.DeathViewmodelPose) et les écrit dans `Bone.Transform` ; la faux suit l'os `R_Hand`.
"""

import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import death_model  # noqa: E402
import hand_points  # noqa: E402
from death import anatomy, hand as handlib, posture, scythe, veil  # noqa: E402

OUT = os.path.join(ROOT, "src", "shared", "DeathViewmodelKeys.luau")
REPORT = os.path.join(ROOT, "tools", "models", "death.viewmodel.json")

# Caméra du joueur Mort dans le repère de la racine (Blender) : les yeux du spectre (Shared.CameraRules,
# DEATH_CAMERA_OFFSET (0 ; 0,68 ; -0,62) au-dessus du point visé à 2 studs). Les bras du viewmodel partent des vraies
# épaules du modèle : aucune triche de longueur ni de place.
EYE = Vector((0.0, 0.62, 2.68))
FOV = 80.0
ASPECT = 1611 / 759
# Pôle du coude par côté (direction vers laquelle le coude plie, espace caméra : bas et dehors)
POLE = {1: (0.8, -1.0, 0.2), -1: (-0.6, -1.0, 0.0)}
# Main gauche libre : le coude part sur le côté, hors du cadre, l'avant-bras entre par le bord gauche vers le centre
# (vue de côté, la manche ne cache pas la main ; vue de derrière, l'ourlet la cachait : rendus de contrôle)
POLE_FREE = (-1.0, -0.45, 0.4)
# Prise de la main gauche sur le manche, au-dessus de la droite (t du manche) et côté d'où vient son poignet (repère
# du manche posé dans le modèle : vers l'épaule gauche, un peu en arrière)
LEFT_GRIP_T = scythe.HAND_T + 0.08
LEFT_WRIST_DIR = Vector((-1.0, -0.35, 0.0))
# Pronation (degrés, de part et d'autre de la pose du modèle) : au-delà, le radius croiserait le cubitus plus qu'un bras
PRONATION_MAX = 85


def cam_to_world(v):
    """Cette méthode permet de passer un point de l'espace caméra (X à droite, Y en haut, -Z devant) au repère Blender
    de la racine."""
    return EYE + Vector((v[0], -v[2], v[1]))


def cam_dir(v):
    """Cette méthode permet de passer une direction de l'espace caméra au repère Blender de la racine."""
    return Vector((v[0], -v[2], v[1])).normalized()


def frame_of(y, z):
    """Cette méthode permet de construire une rotation (colonnes x, y, z) d'après son axe y et une direction proche de
    son axe z : repère canonique d'une main (y : vers les doigts, z : dos de la main)."""
    y = Vector(y).normalized()
    z = Vector(z)
    z = (z - y * z.dot(y)).normalized()
    return Matrix((y.cross(z), y, z)).transposed()


def rigid(rot, head0, head):
    """Cette méthode permet de construire le déplacement rigide (4x4) d'un os tourné de `rot` autour de sa tête de
    repos `head0`, tête amenée en `head`."""
    return Matrix.Translation(head) @ rot.to_4x4() @ Matrix.Translation(-head0)


# ---------------------------------------------------------------- repos du rig
class Rest:
    """Repos du rig du corps (armature `BodyRig`, mains de anatomy.BUILT) : têtes, queues, parents, repères."""

    def __init__(self):
        """Cette méthode permet de relever le repos du rig lorsque le modèle vient d'être construit."""
        self.rig = death_model.BUILT["body_rig"]
        self.bones = self.rig.data.bones
        self.order = []

        def walk(b):
            self.order.append(b.name)
            for c in b.children:
                walk(c)

        walk(self.bones[death_model.rig.ROOT])
        self.head = {n: self.bones[n].head_local.copy() for n in self.order}
        self.tail = {n: self.bones[n].tail_local.copy() for n in self.order}
        self.parent = {n: (self.bones[n].parent.name if self.bones[n].parent else None) for n in self.order}
        self.hands = {}
        for side in (1, -1):
            h, wr, rot, fdir = anatomy.BUILT[side]
            self.hands[side] = {"hand": h, "wrist": wr.copy(), "rot": rot.copy(), "fdir": fdir.copy(),
                                "q": {k: v.copy() for k, v in h.pose_q.items()},
                                "h": {k: v.copy() for k, v in h.pose_h.items()}}

    def prefix(self, side):
        """Cette méthode permet de donner le préfixe des os d'un côté."""
        return "R_" if side > 0 else "L_"


# ---------------------------------------------------------------- doigts
def finger_shape(rest, side, local):
    """Cette méthode permet de relever la forme des doigts d'une pose de la main (rotations des doigts `local` du solveur,
    hand.fk) dans le repère de la main : {os: rotation canonique -> repère de la main}."""
    r = rest.hands[side]
    h = r["hand"]
    h.fk(r["wrist"], r["rot"], r["fdir"], local)
    inv = h.pose_q["Hand"].inverted()
    shape = {n: inv @ q for n, q in h.pose_q.items() if n not in ("Forearm", "Radius")}
    h.fk(r["wrist"], r["rot"], r["fdir"], rest_local(rest, side))
    return shape


def rest_local(rest, side):
    """Cette méthode permet de retrouver les rotations des doigts de la pose du modèle (`local` de hand.fk) lorsqu'une
    main est remise au repos après un essai."""
    r = rest.hands[side]
    out = {}
    for n, q in r["q"].items():
        b = r["hand"].bones[n]
        if b.parent and n not in ("Forearm", "Radius", "Hand"):
            out[n] = q @ r["q"][b.parent].inverted()
    return out


def relaxed(rest, side, scale=1.0, spread=1.0, flex=None):
    """Cette méthode permet de donner la forme d'une main détendue (hand.relaxed_pose), flexion multipliée par `scale`
    (ou imposée par doigt, `flex`), écartement par `spread`."""
    saved = dict(handlib.RELAX_FLEX), dict(handlib.RELAX_SPREAD)
    try:
        for d, v in handlib.RELAX_FLEX.items():
            handlib.RELAX_FLEX[d] = tuple(a * scale for a in (flex.get(d, v) if flex else v))
        for d, v in handlib.RELAX_SPREAD.items():
            handlib.RELAX_SPREAD[d] = v * spread
        r = rest.hands[side]
        local = handlib.relaxed_pose(r["hand"], r["wrist"], r["rot"], r["fdir"])
        return finger_shape(rest, side, local)
    finally:
        handlib.RELAX_FLEX.clear()
        handlib.RELAX_FLEX.update(saved[0])
        handlib.RELAX_SPREAD.clear()
        handlib.RELAX_SPREAD.update(saved[1])


def model_shape(rest, side):
    """Cette méthode permet de donner la forme des doigts de la pose du modèle (main droite : la prise de la faux)."""
    r = rest.hands[side]
    inv = r["q"]["Hand"].inverted()
    return {n: inv @ q for n, q in r["q"].items() if n not in ("Forearm", "Radius")}


LEFT_GRIP_REPORT = {}
# prise de la main gauche sur la faux à sa place dans le modèle : poignet et rotation de l'os L_Hand (Shared.DeathViewmodelPose
# la recolle sur le manche à l'exécution)
LEFT_HOLD = {}


def left_grip(rest):
    """Cette méthode permet de poser la main gauche sur le manche, au-dessus de la droite (faux à sa place dans le
    modèle) avec le solveur de la prise : renvoie (poignet, rotation de la main, forme des doigts)."""
    r = rest.hands[-1]
    h = r["hand"]
    g = handlib.Grip(scythe.placed_point(LEFT_GRIP_T), scythe.placed_axis(LEFT_GRIP_T),
                     scythe.shaft_radius(LEFT_GRIP_T) + 0.006)
    out = LEFT_WRIST_DIR - g.ax * LEFT_WRIST_DIR.dot(g.ax)
    wrist = g.c + out.normalized() * scythe.WRIST_DIST - g.ax * scythe.WRIST_DROP
    fdir = (out.normalized() + Vector((0, -0.4, -0.5))).normalized()
    saved = dict(handlib.GRIP_REPORT)
    rot, local = handlib.grip_pose(h, g, wrist, fdir)
    LEFT_GRIP_REPORT.clear()
    LEFT_GRIP_REPORT.update(handlib.GRIP_REPORT)
    LEFT_GRIP_REPORT["tip_gaps"] = {d: round(min(g.gap(p) for p in tip_points(h, d)), 4) for d in handlib.FINGERS}
    handlib.GRIP_REPORT.clear()
    handlib.GRIP_REPORT.update(saved)
    shape = finger_shape(rest, -1, local)
    return wrist, rot, shape


def tip_points(h, d):
    """Cette méthode permet de donner les sommets posés de la houppe d'un doigt."""
    ids = h.skeleton.tip_ids(d)
    return [h.world_point(h.verts[i], h.weights[i]) for i in ids]


# ---------------------------------------------------------------- bras
def elbow_axis(sh, el, wr):
    """Cette méthode permet de donner l'axe du coude (X du bras et de l'avant-bras, comme anatomy.arm_bones)."""
    x = (el - sh).cross(wr - el)
    if x.length < 1e-6:
        x = Vector((0.0, 0.0, 1.0)).cross(wr - el)
    return x.normalized()


def seg_frame(head, tail, x):
    """Cette méthode permet de donner le repère d'un segment (y le long du segment, x imposé perpendiculaire)."""
    y = (tail - head).normalized()
    x = (x - y * x.dot(y)).normalized()
    return Matrix((x, y, x.cross(y))).transposed()


def solve_arm(rest, side, wrist, r_hand, pole):
    """Cette méthode permet de résoudre un bras pour un pôle du coude donné : IK du coude, pronation par le radius
    (angle qui laisse au poignet la plus petite rotation), poignet recalé sur le radius tourné ; renvoie (rotations du
    bras, de l'avant-bras et du radius, coude, centre de la tête du radius, poignet atteint, pronation, rotation laissée
    au poignet en radians)."""
    p = rest.prefix(side)
    up, fo, ra, ha = p + "UpperArm", p + "Forearm", p + "Radius", p + "Hand"
    sh, el0, wr0 = rest.head[up], rest.head[fo], rest.head[ha]
    l1, l2 = (el0 - sh).length, (wr0 - el0).length
    x0 = elbow_axis(sh, el0, wr0)
    f_up0, f_fo0 = seg_frame(sh, el0, x0), seg_frame(el0, wr0, x0)
    rh0, uh0 = rest.head[ra], rest.tail[ra]
    aim = wrist.copy()
    for _ in range(6):
        el = posture.ik_elbow(sh, aim, l1, l2, pole)
        wr = el + (aim - el).normalized() * l2
        x = elbow_axis(sh, el, wr)
        r_up = seg_frame(sh, el, x) @ f_up0.inverted()
        r_fo = seg_frame(el, wr, x) @ f_fo0.inverted()
        c = el + r_fo @ (rh0 - el0)
        axis = (r_fo @ (uh0 - rh0)).normalized()
        # pronation : la part de rotation de la main autour de l'axe du radius (décomposition pivot / torsion), bornée
        d = r_fo.inverted() @ r_hand
        q = d.to_quaternion()
        a0 = (uh0 - rh0).normalized()
        proj = Vector((q.x, q.y, q.z)).dot(a0)
        phi = 2 * math.atan2(proj, q.w)
        phi = (phi + math.pi) % (2 * math.pi) - math.pi
        lim = math.radians(PRONATION_MAX)
        phi = max(-lim, min(lim, phi))
        r_ra = Matrix.Rotation(phi, 3, axis) @ r_fo
        # poignet : torsion restante (au-delà de la pronation permise) et flexion absolue au-delà de WRIST_FREE
        rest_q = (r_ra.inverted() @ r_hand).to_quaternion()
        tw = 2 * math.atan2(Vector((rest_q.x, rest_q.y, rest_q.z)).dot(a0), rest_q.w)
        tw = abs((tw + math.pi) % (2 * math.pi) - math.pi)
        hand_dir = r_hand @ (rest.tail[ha] - wr0)
        bend = (r_ra @ (wr0 - el0)).angle(hand_dir)
        res = tw + max(0.0, bend - math.radians(WRIST_FREE))
        wpos = c + r_ra @ (wr0 - rh0)
        err = wrist - wpos
        aim = aim + err
        if err.length < 1e-4:
            break
    return r_up, r_fo, r_ra, el, c, wpos, phi, res


# Recherche du pôle du coude (#111) : le coude tourne autour de l'axe épaule -> poignet, par pas de SWIVEL_STEP degrés,
# pour laisser au poignet la plus petite rotation ; un coude qui monte au-dessus de l'épaule (il entrerait dans le
# champ) ou s'écarte du pôle voulu est pénalisé (radians par stud, par radian)
SWIVEL_STEP = 15
SWIVEL_MAX = 45
ELBOW_UP_COST = 4.0
POLE_COST = 0.4
# Roulis de la faux autour de son manche (degrés, de part et d'autre de la lame voulue) : cherché pour laisser aux
# deux poignets la plus petite rotation (la lame reste lisible : contrôlé par les tests de cadrage)
ROLL_MAX = 0
ROLL_STEP = 10
# Flexion du poignet (degrés, main par rapport à l'avant-bras) sans coût : la pose du modèle serre la faux poignet cassé
# de 73° (#110)
WRIST_FREE = 75


def pose_arm(rest, side, wrist, hand_rot, shape, pole):
    """Cette méthode permet de poser un bras pour amener le poignet en `wrist` et la main à la rotation `hand_rot`
    (canonique -> monde), doigts de forme `shape` : pôle du coude cherché autour de `pole` (poignet le moins tordu),
    IK, pronation par le radius ; renvoie ({os: (rotation monde, tête)}, mesures)."""
    p = rest.prefix(side)
    up, fo, ra, ha = p + "UpperArm", p + "Forearm", p + "Radius", p + "Hand"
    sh = rest.head[up]
    hrest = rest.hands[side]["q"]["Hand"]
    r_hand = hand_rot @ hrest.inverted()
    axis = (wrist - sh).normalized()
    base = (pole - axis * pole.dot(axis)).normalized()
    best = None
    for k in range(-SWIVEL_MAX, SWIVEL_MAX + 1, SWIVEL_STEP):
        cand = Matrix.Rotation(math.radians(k), 3, axis) @ base
        sol = solve_arm(rest, side, wrist, r_hand, cand)
        el = sol[3]
        # coude plus haut que l'épaule ou que le poignet : il monterait dans le champ
        lift = max(0.0, el.z - sh.z) + max(0.0, el.z - wrist.z)
        cost = sol[7] + ELBOW_UP_COST * lift + POLE_COST * math.radians(abs(k)) + 5 * (wrist - sol[5]).length
        if best is None or cost < best[0]:
            best = (cost, sol)
    r_up, r_fo, r_ra, el, c, wpos, phi, res = best[1]
    sh, wr = rest.head[up], wpos
    l1 = (rest.head[fo] - sh).length
    l2 = (rest.head[ha] - rest.head[fo]).length
    out = {up: (r_up, sh.copy()), fo: (r_fo, el.copy()), ra: (r_ra, c), ha: (r_hand, wpos)}
    # doigts : ils suivent la main (forme `shape`, repère de la main), têtes par la chaîne
    h = rest.hands[side]["hand"]
    rq = rest.hands[side]["q"]
    posed_q = {"Hand": hand_rot}
    posed_h = {"Hand": wpos}
    for d in handlib.DIGITS:
        for k in (1, 2, 3):
            n = f"{d}{k}"
            b = h.bones[n]
            par = b.parent
            pb = h.bones[par]
            posed_h[n] = posed_h[par] + posed_q[par] @ (b.head - pb.head)
            posed_q[n] = hand_rot @ shape[n]
            out[p + n] = (posed_q[n] @ rq[n].inverted(), posed_h[n])
    flex = math.degrees(math.pi - (sh - el).angle(wr - el))
    wrist_turn = math.degrees(res)
    return out, {"elbowFlex": round(flex, 1), "pronation": round(math.degrees(phi), 1),
                 "wristTurn": round(wrist_turn, 1), "wristError": round((wrist - wpos).length, 4),
                 "reach": round((wrist - sh).length / (l1 + l2), 3)}


# ---------------------------------------------------------------- faux
class Scythe:
    """Faux posée dans le modèle : point de prise, axe du manche, direction de la lame."""

    def __init__(self):
        """Cette méthode permet de relever la faux du modèle lorsque le rig est au repos."""
        self.grip = scythe.placed_point(scythe.HAND_T)
        self.axis = scythe.placed_axis(scythe.HAND_T)
        head = scythe.placed_point(1.0)
        blade = next(o for o in bpy.data.objects if o.type == "MESH" and o.data.name == "Blade")
        c = sum((blade.matrix_world @ v.co for v in blade.data.vertices), Vector()) / len(blade.data.vertices)
        b = c - head
        self.blade = (b - self.axis * b.dot(self.axis)).normalized()
        tip = max((blade.matrix_world @ v.co for v in blade.data.vertices), key=lambda q: (q - head).length)
        # repères de la faux pour les tests de cadrage (repère Roblox de la racine)
        self.marks = {"grip": to_roblox(self.grip), "pommel": to_roblox(scythe.placed_point(0.0)),
                      "head": to_roblox(head), "tip": to_roblox(tip), "bladeCenter": to_roblox(c),
                      "bladeNormal": to_roblox(self.axis.cross(self.blade).normalized())}

    def delta(self, grip_cam, shaft_cam, blade_cam, roll=0.0):
        """Cette méthode permet de donner le déplacement rigide (4x4) qui amène la faux du modèle à sa pose vue de la
        caméra : point de prise, direction du manche (vers la lame), direction de la lame autour du manche."""
        a = cam_dir(shaft_cam)
        b = cam_dir(blade_cam)
        b = Matrix.Rotation(math.radians(roll), 3, a) @ (b - a * b.dot(a)).normalized()
        f0 = Matrix((self.blade, self.axis, self.blade.cross(self.axis))).transposed()
        f1 = Matrix((b, a, b.cross(a))).transposed()
        rot = f1 @ f0.inverted()
        return rigid(rot, self.grip, cam_to_world(grip_cam))


# ---------------------------------------------------------------- poses
def hand_on_scythe(rest, side, s_delta, wrist0, rot0):
    """Cette méthode permet de donner le poignet et la rotation d'une main qui tient la faux déplacée de `s_delta` (la
    main garde sa place sur le manche : la faux ne glisse pas)."""
    return s_delta @ wrist0, s_delta.to_3x3() @ rot0


def build_poses(rest, sc):
    """Cette méthode permet de calculer toutes les poses clés : {nom: ({os: (rotation monde, tête)}, mesures)}."""
    rh = rest.hands[1]
    right_shape = model_shape(rest, 1)
    lw, lrot, lshape = left_grip(rest)
    shapes = {
        "relaxed": relaxed(rest, -1, 1.1),
        "curled": relaxed(rest, -1, 1.75, 0.8),
        "open": relaxed(rest, -1, 0.35, 1.7),
        "claw": relaxed(rest, -1, 1.0, 1.6, {"Index": (8, 22, 30), "Middle": (8, 24, 32), "Ring": (10, 26, 32),
                                              "Pinky": (12, 28, 30), "Thumb": (10, 12, 14)}),
    }

    def right_on(s_delta):
        w, r = hand_on_scythe(rest, 1, s_delta, rh["wrist"], rh["rot"])
        return pose_arm(rest, 1, w, r, right_shape, cam_dir(POLE[1]))

    def left_on(s_delta):
        w, r = hand_on_scythe(rest, -1, s_delta, lw, lrot)
        return pose_arm(rest, -1, w, r, lshape, cam_dir(POLE[-1]))

    def left_free(wrist_cam, fingers_cam, back_cam, shape):
        return pose_arm(rest, -1, cam_to_world(wrist_cam), frame_of(cam_dir(fingers_cam), cam_dir(back_cam)),
                        shapes[shape], cam_dir(POLE_FREE))

    poses = {}

    def add(name, scy, left):
        best = None
        rolls = range(-ROLL_MAX, ROLL_MAX + 1, ROLL_STEP) if callable(left) else (0,)
        for roll in rolls:
            s = sc.delta(*scy, roll=roll)
            right, mr = right_on(s)
            lft, ml = left(s) if callable(left) else left
            cost = mr["wristTurn"] + ml["wristTurn"] + 0.3 * abs(roll) + 500 * (mr["wristError"] + ml["wristError"])
            if best is None or cost < best[0]:
                best = (cost, s, right, mr, lft, ml, roll)
        _c, s, right, mr, lft, ml, roll = best
        mr["roll"] = roll
        bones = dict(right)
        bones.update(lft)
        poses[name] = (bones, {"right": mr, "left": ml, "scythe": s})

    hl = rest.hands[-1]["q"]["Hand"]
    LEFT_HOLD.update({"wrist": lw.copy(), "rotation": (lrot @ hl.inverted()).to_quaternion()})
    rest_scythe = SCYTHE["rest"]
    rest_left = left_free(*LEFT["rest"], "relaxed")
    add("Rest", rest_scythe, rest_left)
    add("RestCurl", rest_scythe, left_free(*LEFT["rest"], "curled"))
    add("Reach", rest_scythe, left_free(*LEFT["reach"], "claw"))
    add("Blow", rest_scythe, left_free(*LEFT["blow"], "open"))
    for name, scy in SCYTHE.items():
        if name.startswith(("Reap", "Pull")):
            add(name, scy, left_on)
    return poses


# Faux de chaque pose (espace caméra) : point de prise de la main droite, direction du manche vers la lame, direction
# de la lame. Repos : main droite en bas à droite, manche dressé, penché vers la droite et l'arrière, lame derrière
# l'épaule (hors du cadre).
SCYTHE = {
    "rest": ((1.2, -0.5, -1.95), (0.12, 1.0, 0.3), (-0.3, 0.0, 1.0)),
    # fauchage : la main gauche vient sur le manche (Reap0), la faux bascule vers la gauche en se levant (Reap1) et
    # s'arme (Reap2 : manche penché à gauche, lame qui barre le haut de l'écran, de face), s'abat devant le regard
    # (Reap3 : la lame tourne autour de la douille, en haut au centre, et balaie l'écran du haut droit vers le bas, de face), puis remonte
    # (Reap4). Une lame longue de 2,75 studs tenue à deux mains ne peut pas finir au centre, douille visible et mains à
    # portée (recherche) : c'est son balayage qui passe devant le centre. Calées par recherche sur
    # la pointe, la douille, le centre et l'orientation de la lame, mains à portée (tests/lib/ViewmodelFraming.luau)
    "Reap0": ((0.8, -0.55, -1.7), (0.0, 1.0, 0.2), (0.2, 0.3, 1.0)),
    "Reap1": ((0.45, -0.6, -1.5), (-0.45, 1.0, 0.0), (0.55, 0.5, 0.45)),
    "Reap2": ((0.16, -0.69, -1.39), (-0.88, 1.0, -0.32), (0.767, 0.601, -0.224)),
    # milieu du coup : la lame descend devant le centre, de face (fondue directement, elle passait sur la liste des
    # mortels en haut à gauche)
    "Reap2b": ((0.6, -0.8, -1.65), (-0.45, 1.0, -0.1), (0.1, -1.0, -0.2)),
    "Reap3": ((0.8, -0.9, -1.75), (-0.35, 1.0, -0.15), (-0.85, -0.4, -0.35)),
    # remontée : clé intermédiaire, la main gauche reste sur le manche (fondue directement, elle s'en écartait de
    # 0,36 stud)
    "Reap3b": ((0.7, -0.65, -1.65), (-0.2, 1.0, 0.2), (-0.5, 0.0, 0.85)),
    "Reap4": ((0.8, -0.6, -1.8), (0.2, 1.0, 0.25), (-0.2, 0.2, 1.0)),
    # traction : deux mains sur le manche, manche penché à gauche, lame crochetée au-dessus du centre, pointe vers le
    # bas à droite ; de la prise (PullFrom) à l'âme sortie (PullTo), saccade (PullTug) : la faux revient vers soi
    "PullFrom": ((0.22, -0.82, -1.45), (-0.81, 1.0, -0.18), (0.644, 0.411, -0.645)),
    "PullTo": ((0.22, -0.85, -1.32), (-0.75, 1.0, 0.0), (0.65, 0.35, -0.6)),
    "PullTug": ((0.24, -0.88, -1.24), (-0.6, 1.0, 0.12), (0.7, 0.3, -0.55)),
}
# Main gauche libre (espace caméra) : poignet, direction des doigts, dos de la main
LEFT = {
    # repos : paume vers le haut, de trois quarts, à demi visible en bas à gauche
    "rest": ((-1.2, -1.1, -1.45), (0.9, 0.25, -0.4), (0.1, -1.0, 0.3)),
    # main tendue : poignet sous le centre, main cassée vers le haut (elle sort de la manche), griffes ouvertes vers
    # l'avant
    "reach": ((-0.3, -0.55, -1.55), (0.6, 0.15, -0.8), (0.0, 1.0, 0.2)),
    # souffle : poussée vers l'avant et le haut, paume vers l'avant, doigts ouverts
    "blow": ((-0.35, -0.5, -1.55), (0.3, 0.85, -0.45), (0.15, -0.35, 0.9)),
}


# ---------------------------------------------------------------- rig et export
def deltas(rest, bones):
    """Cette méthode permet de compléter les déplacements de tous les os (un os non posé suit son parent) : {os: 4x4}."""
    out = {}
    for n in rest.order:
        if n in bones:
            rot, head = bones[n]
            out[n] = rigid(rot, rest.head[n], head)
        else:
            par = rest.parent[n]
            out[n] = out[par].copy() if par else Matrix.Identity(4)
    return out


def local_rotations(rest, dmap):
    """Cette méthode permet de donner la rotation locale de chaque os (autour de sa tête, après son parent, axes de la
    racine) et l'écart de sa tête à la place que lui donne son parent (stud)."""
    out, gaps = {}, {}
    for n in rest.order:
        par = rest.parent[n]
        pr = dmap[par].to_3x3() if par else Matrix.Identity(3)
        out[n] = (pr.inverted() @ dmap[n].to_3x3()).to_quaternion()
        if par:
            gaps[n] = (dmap[par] @ rest.head[n] - dmap[n] @ rest.head[n]).length
    return out, gaps


def key_rig(rest, poses):
    """Cette méthode permet de poser l'armature et d'insérer une image clé par pose (Action `Viewmodel`)."""
    rig = rest.rig
    rig.animation_data_create()
    action = bpy.data.actions.new("Viewmodel")
    rig.animation_data.action = action
    frames = {}
    for f, (name, (bones, _m)) in enumerate(poses.items(), start=1):
        dmap = deltas(rest, bones)
        for n in rest.order:
            par = rest.parent[n]
            dp = dmap[par] if par else Matrix.Identity(4)
            rb = rig.data.bones[n].matrix_local
            pb = rig.pose.bones[n]
            pb.rotation_mode = "QUATERNION"
            pb.matrix_basis = rb.inverted() @ dp.inverted() @ dmap[n] @ rb
            pb.keyframe_insert("rotation_quaternion", frame=f)
            pb.keyframe_insert("location", frame=f)
        frames[name] = f
        # la faux suit la main droite (pièces posées dans le modèle : leur repère d'objet est le déplacement)
        for ob in scythe_objects():
            ob.matrix_world = _m["scythe"]
            ob.keyframe_insert("location", frame=f)
            ob.keyframe_insert("rotation_euler", frame=f)
    return frames


def scythe_objects():
    """Cette méthode permet de lister les pièces de la faux du modèle."""
    return [o for o in bpy.data.objects if o.type == "MESH" and o.data.name in death_model.SCYTHE_PARTS]


C = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0)))


def to_roblox(v):
    """Cette méthode permet de passer un point Blender au repère Roblox de la racine (x, z, -y)."""
    return (v.x, v.z, -v.y)


def q_roblox(q):
    """Cette méthode permet de passer une rotation Blender au repère Roblox (quaternion x, y, z, w)."""
    r = (C @ q.to_matrix() @ C.transposed()).to_quaternion()
    if r.w < 0:
        r = -r
    return (r.x, r.y, r.z, r.w)


def fmt(xs, nd=5):
    """Cette méthode permet d'écrire des nombres pour le module Luau."""
    return ", ".join(f"{x:.{nd}f}".rstrip("0").rstrip(".") if abs(x) > 10 ** -nd else "0" for x in xs)


def write_module(rest, poses, sc):
    """Cette méthode permet d'écrire src/shared/DeathViewmodelKeys.luau et les mesures des poses."""
    lines = [
        "-- Généré par tools/blender/viewmodel_keys.py (ne pas modifier à la main) : poses clés du viewmodel de la Mort",
        "-- (#111), images clés sur le rig du corps. Repère Roblox de la racine du modèle (HumanoidRootPart).",
        "-- BONES : os du corps dans l'ordre de la chaîne (parent avant enfant), tête au repos ;",
        "-- KEYS[pose][os] : rotation locale (quaternion x, y, z, w autour de la tête de l'os, après celle de son parent,",
        "-- axes de la racine) ; un os absent ne tourne pas par rapport à son parent ;",
        "-- VIEW : repère de la racine dans l'espace de la caméra (les bras partent des vraies épaules du modèle).",
        "local Keys = {}",
        "",
        f"Keys.VIEW = CFrame.new({fmt(to_roblox(-EYE))})",
        "",
        "-- prise de la main gauche sur la faux à sa place dans le modèle : poignet (tête de L_Hand) et rotation de L_Hand",
        f"Keys.LEFT_HOLD = {{ wrist = Vector3.new({fmt(to_roblox(LEFT_HOLD['wrist']))}), "
        f"rotation = {{ {fmt(q_roblox(LEFT_HOLD['rotation']), 6)} }} }}",
        "",
        "Keys.BONES = {",
    ]
    for n in rest.order:
        par = rest.parent[n]
        lines.append(f'\t{{ name = "{n}", parent = {f"{chr(34)}{par}{chr(34)}" if par else "nil"}, '
                     f"head = Vector3.new({fmt(to_roblox(rest.head[n]))}), tail = Vector3.new({fmt(to_roblox(rest.tail[n]))}) }},")
    lines += ["}", "", "Keys.KEYS = {"]
    report = {}
    for name, (bones, meas) in poses.items():
        dmap = deltas(rest, bones)
        loc, gaps = local_rotations(rest, dmap)
        lines.append(f"\t{name} = {{")
        for n in rest.order:
            if loc[n].angle > 1e-5:
                lines.append(f"\t\t{n} = {{ {fmt(q_roblox(loc[n]), 6)} }},")
        lines.append("\t},")
        report[name] = {"right": meas["right"], "left": meas["left"],
                        "jointGapMax": round(max(gaps.values()), 5)}
    lines += ["}", "", "return Keys", ""]
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))
    hand_points.stylua(OUT)
    report["_bones"] = list(rest.order)
    report["_scythe"] = sc.marks
    report["_leftGrip"] = {k: v for k, v in LEFT_GRIP_REPORT.items() if k in ("palm_angle", "tip_gaps", "Index",
                                                                              "Middle", "Ring", "Pinky", "thumb_gap",
                                                                              "thumb_shaft_angle")}
    with open(REPORT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(report, f, indent=1, ensure_ascii=False, default=str)
        f.write("\n")
    print(f"OK {OUT}")


# ---------------------------------------------------------------- rendus
VIEW_PARTS = ("Hands", "Sleeves") + death_model.SCYTHE_PARTS


def render(rest, frames, out_dir, width):
    """Cette méthode permet de rendre chaque pose vue de la caméra du joueur (seuls bras, mains, manches et faux)."""
    os.makedirs(out_dir, exist_ok=True)
    scene = bpy.context.scene
    for ob in bpy.data.objects:
        if ob.type == "MESH":
            ob.hide_render = ob.data.name not in VIEW_PARTS
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.world = scene.world or bpy.data.worlds.new("W")
    scene.world.color = (0.33, 0.33, 0.36)
    scene.render.resolution_x = width
    scene.render.resolution_y = round(width / ASPECT)
    scene.render.film_transparent = False
    cam_data = bpy.data.cameras.new("Eye")
    cam_data.sensor_fit = "VERTICAL"
    cam_data.angle = math.radians(FOV)
    cam_data.clip_start = 0.1
    cam = bpy.data.objects.new("Eye", cam_data)
    scene.collection.objects.link(cam)
    cam.location = EYE
    cam.rotation_euler = (math.radians(90), 0, 0)
    scene.camera = cam
    out_cam = bpy.data.objects.new("Out", bpy.data.cameras.new("Out"))
    scene.collection.objects.link(out_cam)
    out_cam.location = (-1.6, -2.4, 4.6)
    look = (Vector((0.1, 1.6, 2.0)) - out_cam.location).normalized()
    out_cam.rotation_euler = look.to_track_quat("-Z", "Y").to_euler()
    for name, f in frames.items():
        scene.frame_set(f)
        for c, sfx in ((cam, ""), (out_cam, "_out")):
            scene.camera = c
            scene.render.filepath = os.path.join(out_dir, f"{name}{sfx}.png")
            bpy.ops.render.render(write_still=True)
    scene.camera = cam


def args():
    """Cette méthode permet de lire les options passées après `--`."""
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = {"drape": True, "render": None, "blend": None, "size": 806}
    k = 0
    while k < len(argv):
        a = argv[k]
        if a == "--no-drape":
            opts["drape"] = False
        elif a in ("--render", "--blend", "--size"):
            opts[a[2:]] = argv[k + 1] if a != "--size" else int(argv[k + 1])
            k += 1
        else:
            raise SystemExit(f"option inconnue : {a}")
        k += 1
    return opts


def main():
    """Cette méthode permet d'enchaîner construction, poses, images clés, export et rendus."""
    opts = args()
    death_model.build_all(drape=opts["drape"])
    rest = Rest()
    sc = Scythe()
    poses = build_poses(rest, sc)
    hand_points.write(rest.order, sc.marks)
    for name, (_b, m) in poses.items():
        print(f"POSE {name}: droite {m['right']} gauche {m['left']}")
    frames = key_rig(rest, poses)
    write_module(rest, poses, sc)
    if opts["render"]:
        render(rest, frames, opts["render"], opts["size"])
    if opts["blend"]:
        bpy.ops.wm.save_as_mainfile(filepath=opts["blend"])
    print("VIEWMODEL OK")


if __name__ == "__main__":
    main()
