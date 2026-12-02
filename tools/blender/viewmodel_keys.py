"""Poses clés du viewmodel de la Mort (#111) : images clés sur le rig du corps, doigts compris. Sans interface.

  blender -b --factory-startup --python tools/blender/viewmodel_keys.py -- [--no-drape] [--render <dossier>]
      [--blend <sortie.blend>] [--size <largeur>] [--only <Pose1,Pose2>]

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
# repos (retour de l'utilisateur) : coude plus bas ; traction de l'âme : coude bas et dehors, bras tendu vers l'avant
POLE_REST = (-0.55, -1.0, 0.2)
POLE_PULL = (-0.6, -1.0, 0.1)
# voilée / révélée (#142) : main levée vers la capuche, coude dehors et bas (il ne monte pas dans le champ) ; main qui
# referme la cape devant la caméra, coude bas, sous l'avant-bras
POLE_HOOD = (-0.6, -1.0, 0.3)
POLE_SWEEP = (-0.3, -1.0, 0.2)
# gaze tenue en haut du cadre (#142, itération 2) : coude bien dehors, l'avant-bras entre en diagonale par la gauche
# (coude bas, la manche couvrait le milieu de l'écran : rendu de contrôle)
POLE_GAUZE = (-1.0, -0.7, 0.3)
# essuie (#150) : main gauche sur la lame baissée, coude bas et dehors ; éblouie : avant-bras levé devant les yeux,
# coude bas (la manche entre par le bas gauche, pas par la liste des mortels en haut à gauche)
POLE_WIPE = (-0.7, -1.0, 0.1)
POLE_DAZZLE = (-1.0, -0.28, 0.1)
# Prise de la main gauche sur le manche, au-dessus de la droite (t du manche) et côté d'où vient son poignet (repère
# du manche posé dans le modèle : vers l'épaule gauche, un peu en arrière)
LEFT_GRIP_T = scythe.HAND_T - 0.1
LEFT_WRIST_DIR = Vector((-1.0, -0.35, 0.0))
# Pronation (degrés, de part et d'autre de la pose du modèle) : au-delà, le radius croiserait le cubitus plus qu'un bras
PRONATION_MAX = 85


def cam_to_world(v):
    """Cette méthode permet de passer un point de l'espace caméra (X à droite, Y en haut, -Z devant) au repère Blender
    de la racine."""
    return EYE + Vector((v[0], -v[2], v[1]))


def world_to_cam(w):
    """Cette méthode permet de passer un point du repère Blender de la racine à l'espace caméra (inverse de
    cam_to_world)."""
    return (w.x - EYE.x, w.z - EYE.z, -(w.y - EYE.y))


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


def finger_segments(hand, d):
    """Cette méthode permet de donner les directions posées d'un doigt (métacarpien puis phalanges) et son axe latéral
    (sens positif : vers la paume) lorsque sa flexion est mesurée ou imposée."""
    back = hand.pose_q["Hand"] @ Vector((0.0, 0.0, 1.0))
    segs = [(hand.joint_world(f"{d}1") - hand.joint_world("Hand")).normalized()]
    for k in (1, 2, 3):
        n = f"{d}{k}"
        segs.append((hand.joint_world(n, "tail") - hand.joint_world(n)).normalized())
    return segs, segs[0].cross(-back).normalized()


def finger_flex(hand):
    """Cette méthode permet de mesurer la flexion signée (degrés, positive vers la paume) des MCP, PIP et DIP de chaque
    doigt lorsqu'une main est posée : {doigt: [MCP, PIP, DIP]} (main gauche : mêmes valeurs que tests/lib/FingerFlex)."""
    out = {}
    for d in handlib.FINGERS:
        segs, axis = finger_segments(hand, d)
        out[d] = [math.degrees(math.atan2(a.cross(b).dot(axis), a.dot(b))) for a, b in zip(segs, segs[1:])]
    return out


def bend_fingers(hand, wrist, rot, forearm_dir, flex, spread):
    """Cette méthode permet de plier les doigts lorsqu'une forme du viewmodel est calculée : flexion absolue `flex` de
    chaque articulation (finger_flex ; pouce relatif, hand.flex_axis), écartement `spread` à la base (docs/assets.md)."""
    local = {}
    for d in handlib.DIGITS:
        for k in (1, 2, 3):
            name = f"{d}{k}"
            hand.fk(wrist, rot, forearm_dir, local)
            r = Matrix.Identity(3)
            if k == 1:
                zb = hand.pose_q["Hand"] @ Vector((0.0, 0.0, 1.0))
                r = handlib.rotation(zb, math.radians(spread.get(d, 0.0)) * hand.side)
                local[name] = r @ local.get(name, Matrix.Identity(3))
                hand.fk(wrist, rot, forearm_dir, local)
            if d == "Thumb":
                r = handlib.rotation(handlib.flex_axis(hand, name), math.radians(flex[d][k - 1]))
            else:
                segs, axis = finger_segments(hand, d)
                a, b = segs[k - 1], segs[k]
                now = math.atan2(a.cross(b).dot(axis), a.dot(b))
                r = handlib.rotation(axis, math.radians(flex[d][k - 1]) - now)
            local[name] = r @ local.get(name, Matrix.Identity(3))
    hand.fk(wrist, rot, forearm_dir, local)
    return local


# Main gauche détendue du viewmodel (#111, itération 3) : flexion absolue de chaque articulation des doigts (degrés,
# MCP, PIP, DIP, mesurée par finger_flex), de plus en plus pliée vers l'auriculaire, la DIP dans la continuité de la
# PIP ; pouce : flexion relative de ses trois os autour de hand.flex_axis
VM_RELAX = {"Index": (18, 28, 16), "Middle": (22, 32, 18), "Ring": (26, 36, 20), "Pinky": (30, 40, 22),
            "Thumb": (14, 18, 18)}


def relaxed(rest, side, scale=1.0, spread=1.0, flex=None, spreads=None):
    """Cette méthode permet de donner la forme d'une main détendue (angles de VM_RELAX multipliés par `scale`, ou
    imposés par doigt, `flex` ; écartement de hand.RELAX_SPREAD multiplié par `spread`, ou imposé par doigt,
    `spreads`), pliée phalange par phalange (bend_fingers)."""
    angles = {d: tuple(a * scale for a in (flex.get(d, v) if flex else v)) for d, v in VM_RELAX.items()}
    spreads = {d: (spreads or {}).get(d, v * spread) for d, v in handlib.RELAX_SPREAD.items()}
    r = rest.hands[side]
    local = bend_fingers(r["hand"], r["wrist"], r["rot"], r["fdir"], angles, spreads)
    return finger_shape(rest, side, local)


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
    # sous la main droite, sur la poignée de cuir (son rayon), ailleurs sur le bois
    on_leather = abs(LEFT_GRIP_T - scythe.GRIP_T) <= scythe.GRIP_LEN
    radius = scythe.GRIP_R if on_leather else scythe.shaft_radius(LEFT_GRIP_T) + 0.006
    g = handlib.Grip(scythe.placed_point(LEFT_GRIP_T), scythe.placed_axis(LEFT_GRIP_T), radius)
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


def pose_arm(rest, side, wrist, hand_rot, shape, pole, up_cost=None):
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
        cost = sol[7] + (ELBOW_UP_COST if up_cost is None else up_cost) * lift + POLE_COST * math.radians(abs(k)) + 5 * (wrist - sol[5]).length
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
        self.tip = tip.copy()
        self.blade_center = c.copy()
        self.blade_points = [blade.matrix_world @ v.co for v in blade.data.vertices][::5]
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
def on_screen(point, margin=0.02):
    """Cette méthode permet de savoir si un point (repère Blender de la racine) se projette dans l'écran du joueur."""
    v = point - EYE
    depth = v.y
    if depth <= 0.05:
        return False
    half = math.tan(math.radians(FOV) / 2)
    x = v.x / (depth * half * ASPECT)
    y = v.z / (depth * half)
    return abs(x) <= 1 + margin and abs(y) <= 1 + margin


# Main tendue (retour de l'utilisateur, itération 3) : l'index vise le point regardé, au centre de l'écran à AIM_DIST
# studs (vers l'horizon, comme un curseur), et non plus l'objet de l'invite (Shared.DeathViewmodelPose.REACH)
AIM_DIST = 30.0


def index_axis(rest, bones):
    """Cette méthode permet de donner la base (tête de L_Index1) et le bout (queue de L_Index3) de l'index gauche posé
    (repère Blender de la racine) lorsque sa visée est mesurée."""
    rot, head = bones["L_Index3"]
    tip = head + rot @ (rest.tail["L_Index3"] - rest.head["L_Index3"])
    return bones["L_Index1"][1], tip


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
        "relaxed": relaxed(rest, -1, 1.0),
        "curled": relaxed(rest, -1, 1.6, 0.8),
        # souffle (retour de l'utilisateur, itération 3) : paume ouverte, les quatre doigts tendus et écartés, le pouce
        # sorti sur le côté (écarté vers l'extérieur, pas rentré dans la paume)
        "open": relaxed(rest, -1, 1.0, 1.6, {"Index": (0, 3, 2), "Middle": (0, 3, 2), "Ring": (2, 3, 2),
                                             "Pinky": (3, 4, 2), "Thumb": (-10, -5, 0)}, {"Thumb": 30}),
        # index pointé : l'index presque tendu, les autres doigts repliés vers la paume, le pouce rentré
        "point": relaxed(rest, -1, 1.0, 0.6, {"Index": (3, 6, 4), "Middle": (80, 90, 55), "Ring": (82, 90, 55),
                                              "Pinky": (80, 85, 50), "Thumb": (35, 35, 25)}),
        # traction de l'âme (retour de l'utilisateur, itération 3) : main en coupe, comme pour tenir un ballon (flexion
        # répartie sur les trois articulations, pouce en opposition) ; un peu plus refermée quand l'âme vient
        "reach_out": relaxed(rest, -1, 1.0, 1.5, {"Index": (18, 24, 18), "Middle": (20, 26, 20), "Ring": (22, 28, 20),
                                                  "Pinky": (25, 30, 22), "Thumb": (30, 15, 10)}),
        "grasp": relaxed(rest, -1, 1.0, 1.2, {"Index": (28, 34, 26), "Middle": (30, 36, 28), "Ring": (32, 38, 28),
                                              "Pinky": (35, 40, 28), "Thumb": (40, 20, 15)}),
        # essuie (#150) : la lame pincée entre le pouce et l'index, les autres doigts repliés dessous
        # éblouie (#150, itération 2) : doigts écartés et à demi repliés, la main fait écran
        "shield": relaxed(rest, -1, 1.5, 1.3),
        "pinch": relaxed(rest, -1, 1.0, 0.7, {"Index": (35, 45, 20), "Middle": (50, 60, 35), "Ring": (60, 70, 40),
                                              "Pinky": (65, 70, 40), "Thumb": (35, 25, 15)}),
    }

    def right_on(s_delta):
        w, r = hand_on_scythe(rest, 1, s_delta, rh["wrist"], rh["rot"])
        return pose_arm(rest, 1, w, r, right_shape, cam_dir(POLE[1]))

    def left_on(s_delta):
        w, r = hand_on_scythe(rest, -1, s_delta, lw, lrot)
        return pose_arm(rest, -1, w, r, lshape, cam_dir(POLE[-1]))

    def left_free(wrist_cam, fingers_cam, back_cam, shape, pole=POLE_FREE, up_cost=None):
        return pose_arm(rest, -1, cam_to_world(wrist_cam), frame_of(cam_dir(fingers_cam), cam_dir(back_cam)),
                        shapes[shape], cam_dir(pole), up_cost)

    def left_pointing(wrist_cam, fingers_cam, back_cam, shape, pole=POLE_FREE):
        """Cette méthode permet de poser la main tendue lorsque l'index doit viser le point regardé (centre de l'écran,
        à AIM_DIST studs) : la main tourne autour du poignet jusqu'à aligner l'axe de l'index sur ce point."""
        wrist = cam_to_world(wrist_cam)
        rot = frame_of(cam_dir(fingers_cam), cam_dir(back_cam))
        target = cam_to_world((0.0, 0.0, -AIM_DIST))
        for _ in range(6):
            bones, meas = pose_arm(rest, -1, wrist, rot, shapes[shape], cam_dir(pole))
            base, tip = index_axis(rest, bones)
            have, want = (tip - base).normalized(), (target - base).normalized()
            if have.angle(want) < 1e-4:
                break
            rot = have.rotation_difference(want).to_matrix() @ rot
        meas["indexAim"] = round(math.degrees(have.angle(want)), 2)
        return bones, meas

    poses = {}
    rest_choice = {}

    def add(name, scy, left, roll_range=None, hide_blade=False):
        best = None
        if roll_range is None:
            roll_range = range(-ROLL_MAX, ROLL_MAX + 1, ROLL_STEP) if callable(left) else (0,)
        for roll in roll_range:
            s = sc.delta(*scy, roll=roll)
            right, mr = right_on(s)
            lft, ml = left(s) if callable(left) else left
            cost = mr["wristTurn"] + ml["wristTurn"] + 0.3 * abs(roll) + 500 * (mr["wristError"] + ml["wristError"])
            if hide_blade:
                cost += 1000 * sum(1 for q in sc.blade_points if on_screen(s @ q, 0.04))
            if best is None or cost < best[0]:
                best = (cost, s, right, mr, lft, ml, roll)
        _c, s, right, mr, lft, ml, roll = best
        mr["roll"] = roll
        bones = dict(right)
        bones.update(lft)
        poses[name] = (bones, {"right": mr, "left": ml, "scythe": s})
        return roll

    hl = rest.hands[-1]["q"]["Hand"]
    LEFT_HOLD.update({"wrist": lw.copy(), "rotation": (lrot @ hl.inverted()).to_quaternion()})
    rest_scythe = SCYTHE["rest"]
    rest_left = left_free(*LEFT["rest"], "relaxed", POLE_REST)
    # repos : la faux tourne autour de son manche pour laisser au poignet droit la plus petite torsion, lame hors de
    # l'écran (au repos, la lame vers l'avant pendait devant le regard : pointe près du centre)
    roll = add("Rest", rest_scythe, rest_left, range(-90, 91, 10), hide_blade=True)
    for name, left in (("RestCurl", left_free(*LEFT["rest"], "curled", POLE_REST)),
                       ("Reach", left_pointing(*LEFT["reach"], "point")),
                       ("Blow", left_free(*LEFT["blow"], "open")),
                       ("PullFrom", left_free(*LEFT["pullFrom"], "reach_out", POLE_PULL)),
                       ("PullTo", left_free(*LEFT["pullTo"], "grasp", POLE_PULL)),
                       ("PullTug", left_free(*LEFT["pullTug"], "reach_out", POLE_PULL))):
        add(name, rest_scythe, left, (roll,))
    for name, scy in SCYTHE.items():
        if name.startswith("Reap") or name.startswith("Swing"):
            add(name, scy, left_on)
    # essuie (#150) : la faux baissée en travers, la main gauche pince la lame près du talon (WipeA) puis glisse
    # jusqu'au ventre de la lame (WipeB) ; la main suit la lame posée (points de la lame dans l'espace caméra)
    wipe = sc.delta(*SCYTHE["wipe"])
    for name, s_blade in (("WipeA", WIPE["from"]), ("WipeB", WIPE["to"])):
        point = world_to_cam(wipe @ (scythe.placement() @ scythe.blade_point(s_blade, 0.45, 0)))
        fingers, back, lift = WIPE["fingers"], WIPE["back"], WIPE["lift"]
        # le poignet en retrait de la prise (milieu des doigts) le long des doigts, puis décalé de `lift`
        wrist = Vector(point) - Vector(fingers).normalized() * WIPE["reach"] + Vector(lift)
        add(name, SCYTHE["wipe"], left_free(tuple(wrist), fingers, back, "pinch", POLE_WIPE))
    # éblouie (#150, pour #145) : l'avant-bras gauche levé devant les yeux, en diagonale depuis le bas gauche (la manche
    # ne monte pas sur la liste des mortels), paume vers le visage ; la faux baissée
    # (l'avant-bras levé en travers : le coude monte à hauteur d'œil, sans pénalité)
    dazzle_left = left_free(*LEFT["dazzle"], "shield", POLE_DAZZLE, up_cost=0.0)
    add("Dazzle", SCYTHE["dazzle"], dazzle_left, range(-90, 91, 10), hide_blade=True)
    # corps vu des mortels (#150, itération 2) : coup à deux mains, essuie (la main gauche pince la lame comme au
    # viewmodel, points de la lame posée) et éblouie (le même avant-bras devant les yeux, faux baissée)
    for name in ("BodyReady", "BodySwing0", "BodySwing1", "BodySwing2", "BodySwingOver"):
        add(name, BODY_SCYTHE[name], left_on)
    body_wipe = sc.delta(*BODY_SCYTHE["bodyWipe"])
    for name, s_blade in (("BodyWipeA", WIPE["from"]), ("BodyWipeB", WIPE["to"])):
        point = world_to_cam(body_wipe @ (scythe.placement() @ scythe.blade_point(s_blade, 0.45, 0)))
        fingers, back = BODY_WIPE["fingers"], BODY_WIPE["back"]
        wrist = Vector(point) - Vector(fingers).normalized() * WIPE["reach"] + Vector(BODY_WIPE["lift"])
        add(name, BODY_SCYTHE["bodyWipe"], left_free(tuple(wrist), fingers, back, "pinch", POLE_WIPE))
    add("BodyDazzle", BODY_SCYTHE["bodyDazzle"], dazzle_left)
    # voilée / révélée (#142) : révélation (la main gauche monte saisir le bord de la capuche, la rabat en arrière, puis
    # s'ouvre sur le côté pendant que la faux se dresse) et voile (la main gauche saisit le bord gauche de la cape et la
    # referme devant la caméra) ; la faux reste au repos sauf quand elle se dresse
    for name, left in (("HoodGrab", left_free(*LEFT["hoodGrab"], "grasp", POLE_HOOD)),
                       ("HoodThrow", left_free(*LEFT["hoodThrow"], "grasp", POLE_HOOD)),
                       ("VeilStart", left_free(*LEFT["veilStart"], "grasp", POLE_REST)),
                       ("VeilSweep", left_free(*LEFT["veilSweep"], "grasp", POLE_SWEEP)),
                       ("GauzeLow", left_free(*LEFT["gauzeLow"], "grasp", POLE_REST)),
                       ("GauzeHigh", left_free(*LEFT["gauzeHigh"], "grasp", POLE_GAUZE))):
        add(name, rest_scythe, left, (roll,))
    add("ScytheRaise", SCYTHE["raise"], left_free(*LEFT["open"], "open", POLE_REST), range(-30, 31, 10))
    return poses


# Faux de chaque pose (espace caméra) : point de prise de la main droite, direction du manche vers la lame, direction
# de la lame. Repos (et main tendue, souffle, traction de l'âme : la main gauche seule bouge) : main droite en bas à
# droite, manche dressé, penché vers la droite et l'arrière, lame hors de l'écran.
SCYTHE = {
    "rest": ((1.3, -0.72, -1.95), (0.2, 1.0, 0.7), (1.0, -0.13, -0.09)),
    # fauchage (retours de l'utilisateur, #111) : main droite au-dessus de la gauche (droitier) ; la main gauche vient
    # sous la droite (Reap0), la faux s'arme levée en diagonale haute droite (Reap1) ; à la fin de l'invite, elle
    # s'abat d'un seul arc jusqu'en bas à gauche (Reap2, lame vers l'avant pendant le coup) : itération 3, plus de clé
    # au milieu du coup (elle cassait la trajectoire en deux temps), le jeu fond Reap1 -> Reap2 d'un trait
    "Reap0": ((0.85, -0.45, -1.7), (0.1, 1.0, 0.2), (0.0, 0.3, -1.0)),
    "Reap1": ((0.9, 0.0, -1.4), (0.3, 0.8, 0.5), (-0.2, 0.5, -0.8)),
    "Reap2": ((0.3, -1.1, -1.5), (-0.55, 0.25, -0.95), (-0.25, -0.95, 0.0)),
    # révélation (#142) : la faux se dresse devant, à droite, manche penché vers l'avant (la lame entre par le haut du
    # cadre), lame tournée vers la gauche
    "raise": ((0.85, -0.5, -1.55), (-0.12, 0.72, -0.68), (-1.0, 0.1, 0.1)),
    # coup de faux (#150), deux mains sur le manche : armé (Swing0 : les mains ramènent la faux par-dessus l'épaule
    # droite, manche vers l'arrière et le haut, la douille et la lame derrière, hors du cadre en haut à droite), contact
    # (Swing1 : le manche vers l'avant, la lame en travers du centre de l'écran, à hauteur de taille), fin de la frappe
    # (Swing2 : bas gauche) et dépassement d'un coup raté (SwingOver : la lame continue vers la gauche et l'arrière,
    # elle entraîne les bras). La lame mène : elle pointe vers où va le coup.
    # (itération 2 : la pointe de la lame déjà dans le coin haut droit au bout de l'armé, lame tournée vers la droite et
    # l'avant ; derrière, la lame n'entrait à l'écran qu'à mi-frappe. Mains plus basses : le manche sort par le bord
    # droit, sous la lame, sinon il cachait la pointe en jeu)
    "Swing0": ((1.08, 0.12, -1.18), (0.53, 0.5, 0.69), (0.57, 0.39, -0.72)),
    "Swing1": ((0.45, -1.0, -1.55), (-0.28, 0.3, -0.91), (-0.9, -0.35, 0.1)),
    "Swing2": ((0.1, -1.1, -1.4), (-0.75, -0.15, -0.65), (-0.2, -0.9, 0.4)),
    "SwingOver": ((-0.2, -1.15, -1.25), (-0.95, -0.25, 0.15), (0.1, -0.9, 0.4)),
    # essuie (#150) : faux baissée en travers, la douille à gauche du centre, la lame qui pend vers le bas et la caméra
    # (au retour en garde, elle passe par le centre, pas sur la liste des mortels en haut à gauche ; la main droite reste
    # au-dessus du panneau du rôle)
    "wipe": ((1.25, -0.2, -1.4), (-0.93, 0.28, -0.23), (0.1, -0.9, 0.35)),
    # éblouie (#150) : faux baissée, tenue comme au repos un peu plus bas, lame tournée vers le sol, hors de l'écran
    # (itération 2 : douille vers le bas, le bout du manche remontait en travers de l'écran, rendu de contrôle)
    "dazzle": ((1.3, -0.8, -1.95), (0.25, 1.0, 0.75), (0.6, -0.6, 0.4)),
}
# Poses du corps vu des mortels (#150, itération 2 ; Shared.DeathLook) : les poses du viewmodel, cadrées pour l'œil de la
# Mort, se jouaient à hauteur de tête sur le corps (lame cachée derrière le capuchon à l'armé, frappe au-dessus du regard
# d'un mortel). Mêmes conventions (espace caméra : la racine est à (0 ; -2,68 ; 0,62), le sol à -6,33, le haut du
# capuchon à +0,86), placements cherchés sous Lune puis vérifiés par tests/lib/BodyFraming.luau :
# - garde à deux mains (BodyReady, à la place de Reap0 : prise de l'armé, de l'essuie et de la récupération) : la faux
#   dressée devant le corps, la lame en haut, tournée vers la gauche ;
# - armé (BodySwing0, buste tourné de 30° vers la droite) : la main droite levée au-dessus de l'épaule droite, le manche
#   dressé au-dessus de la tête, la lame en l'air au-dessus et devant elle, pointée vers l'avant et la droite, hors de la
#   silhouette, de plat vers le mortel (vue d'un mortel à 8 studs, plus grande que l'ancienne faux dressée) ;
# - contact (BodySwing1) : manche vers l'avant et la gauche, la lame devant, à hauteur du torse d'un mortel (4 studs du
#   sol), à 5 studs devant ;
# - fin de la frappe (BodySwing2) : la lame en bas à gauche, devant ; dépassement d'un raté (BodySwingOver) : plus à
#   gauche, elle passe sur le côté ;
# - essuie (bodyWipe) : la faux en travers devant le corps, à hauteur de poitrine, la lame qui pend vers le sol ;
# - éblouie (bodyDazzle) : la faux baissée le long du côté droit, lame vers le sol devant.
BODY_SCYTHE = {
    "BodyReady": ((0.85, -0.98, -0.68), (0.25, 0.95, -0.15), (-0.8, 0.1, -0.6)),
    "BodySwing0": ((0.47, 0.82, -1.1), (-0.84, 0.53, 0.09), (0.22, 0.49, -0.84)),
    "BodySwing1": ((0.02, -1.38, -2.02), (-0.76, -0.31, -0.58), (0.64, -0.14, -0.76)),
    "BodySwing2": ((-0.01, -2.21, -1.42), (-0.87, -0.33, -0.37), (0.49, -0.48, -0.73)),
    "BodySwingOver": ((-0.51, -2.13, -0.21), (-0.91, -0.34, 0.24), (0.07, -0.69, -0.72)),
    "bodyWipe": ((0.9, -1.28, -0.68), (-1.0, 0.0, -0.1), (0.0, -1.0, 0.0)),
    "bodyDazzle": ((1.35, -2.31, -0.87), (0.15, -0.66, 0.73), (0.24, -0.7, -0.68)),
}
# Essuie (#150) : la main gauche pince la lame (point à `from` puis `to` le long de la lame, 0 talon, 1 pointe), doigts
# vers le haut, dos de la main vers l'avant ; le poignet en retrait de `reach` le long des doigts, décalé de `lift`
WIPE = {"from": 0.05, "to": 0.28, "fingers": (0.3, 0.2, -0.93), "back": (-0.3, 0.9, 0.0), "reach": 0.35,
        "lift": (0.0, 0.0, 0.08)}
# Essuie du corps (#150, itération 2) : la lame pend devant le corps, la main gauche la pince de face, doigts vers la
# droite et le bas (le long de la lame), dos de la main vers l'avant (vers le mortel)
BODY_WIPE = {"fingers": (0.6, -0.6, -0.5), "back": (0.0, 0.3, -1.0), "lift": (0.0, 0.0, 0.0)}
# Main gauche libre (espace caméra) : poignet, direction des doigts, dos de la main
LEFT = {
    # repos (retour de l'utilisateur) : coude plus bas, paume tournée vers la caméra, à demi visible en bas à gauche
    "rest": ((-1.2, -1.05, -1.45), (0.45, 0.85, -0.25), (-0.2, -0.35, -0.9)),
    # main tendue (itération 3) : l'index vise le point regardé (left_pointing), les autres doigts repliés ; la main
    # basse et sur le côté, pouce en haut : l'index se lit de profil (vu de face, au centre, il n'était qu'un point)
    "reach": ((-0.6, -0.7, -1.45), (0.35, 0.35, -0.85), (-0.6, 0.8, 0.0)),
    # souffle : poussée vers l'avant et le haut, paume vers l'avant, doigts ouverts
    "blow": ((-0.35, -0.5, -1.6), (0.25, 0.9, -0.35), (0.1, -0.3, 0.95)),
    # traction de l'âme (retour de l'utilisateur) : la main seule, paume vers l'avant, doigts crispés, tend la main
    # vers l'âme (PullFrom) puis la ramène vers soi en la saisissant (PullTo) ; la résistance la tire en avant (PullTug)
    "pullFrom": ((-0.2, -0.3, -1.9), (0.1, 0.9, -0.4), (0.05, -0.3, 0.95)),
    "pullTo": ((-0.4, -0.5, -1.35), (0.2, 0.85, -0.45), (0.1, -0.35, 0.93)),
    "pullTug": ((-0.12, -0.25, -2.0), (0.05, 0.92, -0.38), (0.0, -0.3, 0.95)),
    # révélation (#142) : la main monte saisir le bord de la capuche en haut du cadre (doigts vers le haut, repliés sur le
    # tissu, dos vers la caméra), puis la rabat en arrière par-dessus la tête (hors du cadre, en haut, par le milieu :
    # par la gauche, la manche passait sur la liste des mortels) ; enfin elle
    # s'ouvre sur le côté gauche, paume vers l'avant (la cape s'ouvre)
    "hoodGrab": ((-0.12, 0.5, -1.05), (0.1, 0.95, -0.3), (-0.05, -0.3, 0.95)),
    "hoodThrow": ((0.1, 1.05, -0.7), (0.05, 0.6, 0.8), (-0.1, 0.8, -0.6)),
    "open": ((-1.3, -0.45, -1.25), (-0.35, 0.75, -0.55), (-0.5, -0.1, 0.86)),
    # voile (#142) : la main saisit le bord gauche de la cape (bord gauche du cadre), puis la tire devant la caméra
    # jusqu'au centre, au-dessus du manche de la faux (plus bas, elle semblait le saisir), dos de la main vers l'avant,
    # doigts vers la droite
    "veilStart": ((-1.05, -0.35, -1.05), (0.35, 0.8, -0.45), (-0.3, 0.3, -0.9)),
    "veilSweep": ((0.08, 0.08, -1.15), (0.9, 0.35, -0.25), (0.15, 0.05, -0.98)),
    # gaze du voile, en première personne (#142, itération 2) : la main tient l'ourlet de la gaze qui couvre le visage,
    # paume vers la caméra, doigts vers le haut repliés sur le tissu (le pouce devant la gaze, les doigts derrière) ; en
    # bas du cadre (GauzeLow : elle le saisit pour le soulever, ou vient de le ramener sur le visage) et en haut du cadre
    # (GauzeHigh : soulevé jusqu'au front, d'où la main le lance par-dessus la tête, ou rattrapé quand il retombe ; la
    # main ne sort pas par le haut : l'épaule est juste à côté de l'œil, le bras levé passait sous le plan proche de la
    # caméra et sa manche couvrait la moitié gauche, rendus et règles de cadrage)
    # (à 1,3 stud et plus : plus près, les doigts tournés vers la caméra passaient sous 0,9 stud, règle de cadrage). Le
    # point de prise (milieu du majeur) est à 0,6 stud au-dessus du poignet : en bas, le poignet sort presque du cadre
    # et les doigts tiennent l'ourlet vers les trois quarts de la hauteur ; en haut, vers le cinquième.
    "gauzeLow": ((-0.35, -1.05, -1.35), (0.15, 0.97, 0.1), (0.0, 0.103, -0.995)),
    "gauzeHigh": ((-0.4, 0.08, -1.3), (0.15, 0.95, 0.2), (0.0, 0.206, -0.978)),
    # éblouie (#150, pour #145 ; itération 2) : l'avant-bras gauche en travers du haut de l'écran, du bas gauche vers le
    # centre, la main devant le centre, doigts à demi repliés vers le haut et la droite, dos de la main vers la caméra
    # (la paume face à la lumière : se protéger, pas « stop »)
    "dazzle": ((0.02, 0.06, -0.64), (0.85, 0.45, -0.1), (0.05, -0.1, 1.0)),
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
        "-- dos de la main gauche au repos du modèle (axe Z de la main, côté dos ; contrôle de la paume en traction)",
        f"Keys.LEFT_BACK = Vector3.new({fmt(to_roblox(rest.hands[-1]['q']['Hand'] @ Vector((0.0, 0.0, 1.0))))})",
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
    close = bpy.data.objects.new("Close", bpy.data.cameras.new("Close"))
    close.data.lens = 70
    scene.collection.objects.link(close)
    side_cam = bpy.data.objects.new("Side", bpy.data.cameras.new("Side"))
    side_cam.data.type = "ORTHO"
    side_cam.data.ortho_scale = 1.1
    # seule la main gauche (à 2 studs, ±0,4) : la main droite peut se trouver sur la ligne de visée
    side_cam.data.clip_start = 1.6
    side_cam.data.clip_end = 2.4
    scene.collection.objects.link(side_cam)
    for name, f in frames.items():
        scene.frame_set(f)
        # gros plan de la main gauche, vu depuis l'œil (contrôle des doigts)
        hand = rest.rig.pose.bones["L_Hand"]
        tip = rest.rig.matrix_world @ rest.rig.pose.bones["L_Middle2"].head
        hpos = (rest.rig.matrix_world @ hand.head).lerp(tip, 0.6)
        close.location = EYE
        close.rotation_euler = (hpos - EYE).normalized().to_track_quat("-Z", "Y").to_euler()
        shots = [(cam, "", None), (out_cam, "_out", None), (close, "_main", None)]
        if not name.startswith(("Reap", "Swing", "Dazzle", "Body")):
            # main gauche libre : gros plans de profil, côté index et côté auriculaire (courbe des doigts)
            shots += [(side_cam, "_profil_index", 1), (side_cam, "_profil_auriculaire", -1)]
        for c, sfx, toward in shots:
            if toward:
                profile_camera(rest, c, toward)
            # de profil, la main seule (la faux et la manche cachaient les doigts)
            for ob in bpy.data.objects:
                if ob.type == "MESH" and ob.data.name in VIEW_PARTS:
                    ob.hide_render = bool(toward) and ob.data.name != "Hands"
            scene.camera = c
            scene.render.filepath = os.path.join(out_dir, f"{name}{sfx}.png")
            bpy.ops.render.render(write_still=True)
    for ob in bpy.data.objects:
        if ob.type == "MESH" and ob.data.name in VIEW_PARTS:
            ob.hide_render = False
    scene.camera = cam


def profile_camera(rest, camera, toward):
    """Cette méthode permet de placer la caméra de profil devant la main gauche posée, côté index (`toward` 1) ou
    auriculaire (-1), dos de la main en haut, lorsque la courbe des doigts est contrôlée."""
    m = rest.rig.matrix_world
    pb = rest.rig.pose.bones
    wrist = m @ pb["L_Hand"].head
    index, pinky = m @ pb["L_Index1"].head, m @ pb["L_Pinky1"].head
    back = (index - wrist).cross(pinky - wrist).normalized()
    across = (index - pinky).normalized() * toward
    centre = wrist.lerp(m @ pb["L_Middle3"].head, 0.5)
    camera.location = centre + across * 2.0
    z = across
    y = (back - z * back.dot(z)).normalized()
    camera.rotation_euler = Matrix((y.cross(z), y, z)).transposed().to_euler()
    return camera


def args():
    """Cette méthode permet de lire les options passées après `--`."""
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = {"drape": True, "render": None, "blend": None, "size": 806, "only": None}
    k = 0
    while k < len(argv):
        a = argv[k]
        if a == "--no-drape":
            opts["drape"] = False
        elif a == "--only":
            opts["only"] = set(argv[k + 1].split(","))
            k += 1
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
        only = opts["only"]
        render(rest, {n: f for n, f in frames.items() if not only or n in only}, opts["render"], opts["size"])
    if opts["blend"]:
        bpy.ops.wm.save_as_mainfile(filepath=opts["blend"])
    print("VIEWMODEL OK")


if __name__ == "__main__":
    main()
