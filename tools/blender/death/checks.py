"""Contrôles propres au spectre (#81), lancés par tools/blender/pipeline.py après la construction : contact réel de
chaque phalange avec la poignée, faces des mains retournées, skinning des pièces animées, silhouette (hauteur, pieds
absents, lanières au-dessus du sol)."""

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

from lib import mesh

from . import anatomy, hand, posture, scythe

# écart maximal toléré entre le coussinet d'une phalange qui serre et le cuir (stud) : la base et le milieu des doigts
# longs appuient (#109, itération 2 : angles nets aux jointures, le bout du doigt dépasse en crochet sans toucher)
GRIP_TOLERANCE = 0.005
# exceptions mesurées (stud) : l'auriculaire, court et bas dans la paume, appuie par le milieu, sa base reste au-dessus
# du cuir quand il fait le tour du manche ; l'annulaire (#115, itération 5 : os scannés) suit l'arche transverse des
# métacarpiens, sa jointure reste plus loin du cuir que celles de l'index et du majeur (hand.GRIP_REPORT["knuckles"]) :
# sa base touche à 0,0115 stud près sans dépasser 220° d'enroulement ; le milieu du majeur (#115, itération 6) se
# décolle un peu pour que son bout rentre sur le cuir (un doigt un peu décollé se voit moins qu'un doigt qui dépasse) ;
# la base de l'index (#111) : la faux tournée lame vers l'avant présente un autre relief des lanières sous la main, la
# base touche à 0,006 stud près pour tous les angles essayés de -80 à -100°
GRIP_TOLERANCE_BY_BONE = {"R_Pinky1": 0.03, "R_Ring1": 0.015, "R_Middle2": 0.02, "R_Index1": 0.0065}
# profondeur sous le cuir où commence la recherche de la peau d'un doigt (un doigt peut l'enfoncer jusque-là)
GRIP_SINK_SEARCH = 0.03
# enfoncement maximal toléré d'une phalange dans le cuir (stud), contact exigé ou non
GRIP_SINK_MAX = 0.01
# hauteur maximale du modèle, faux comprise (portes de 8 studs, HouseLayout.DOOR_HEIGHT)
DOOR_CLEARANCE = 7.9
# recul maximal des lanières derrière la racine (veil.TRAIL_MAX et une marge d'épaisseur)
TRAIL_LIMIT = 2.7
# Roblox lit au plus 4 os par sommet
MAX_INFLUENCES = 4
# pouce sur le manche (#115) : près d'un doigt, il en est du côté dos (cosinus minimal entre l'écart pouce -> doigt et
# le dos du doigt) et plus loin de l'axe du manche (par-dessus), jamais dessous ni entre deux doigts
THUMB_DORSAL_MIN = -0.3
# angle minimal (degrés) entre la phalange distale du pouce et l'axe du manche (#115, itération 6) : le pouce fait le
# tour du manche en biais sur les doigts, il ne se couche pas le long du manche à angle droit des doigts
THUMB_SHAFT_MIN = 30.0
# enfoncement toléré d'un os dans son voisin à une articulation d'un doigt, dans la pose (stud, #115 : os à nu)
JOINT_SINK_MAX = 0.001
# enfoncement toléré de la houppe d'un doigt de la main qui serre dans le cuir (stud, #115, itération 4 : plus de
# griffe, le bout du doigt peut se poser sur le cuir ; os à nu, rien ne cède)
TIP_SINK_MAX = 0.005
# écart maximal de chaque houppe de la main qui serre au cuir (stud, #115, itération 6) : les cinq bouts de doigts
# rentrent dans le poing, aucun ne file hors du manche (le majeur sortait à 0,103 stud)
TIP_REST_MAX = 0.03


def thumb_errors(grip_report):
    """Cette méthode permet de vérifier que le pouce se referme par-dessus l'index ou le majeur : sa phalange distale
    est du côté dos de l'un d'eux, et aucun point du pouce proche d'un doigt n'est sous ce doigt ou entre deux doigts
    (mesures de hand.thumb_crossing, sur les os) ; renvoie les erreurs."""
    crossing = grip_report.get("thumb_crossing")
    if crossing is None:
        return ["prise : mesure du pouce absente (hand.thumb_crossing)"]
    errors = []
    under = [c for c in crossing if not c["over"] or c["dorsal"] < THUMB_DORSAL_MIN]
    if under:
        errors.append(f"pouce sous un doigt ou entre deux doigts : {under}")
    on_top = [c for c in crossing if c["finger"][:-1] in ("Index", "Middle") and c["dorsal"] > 0 and c["over"]]
    if not on_top:
        errors.append("pouce qui ne se referme pas par-dessus l'index ou le majeur (côté dos)")
    if grip_report.get("thumb_shaft_angle", 0.0) < THUMB_SHAFT_MIN:
        errors.append(f"pouce couché le long du manche : {grip_report.get('thumb_shaft_angle')}° de son axe "
                      f"(au moins {THUMB_SHAFT_MIN}°)")
    return errors


def tip_errors(tip_report):
    """Cette méthode permet de vérifier que chaque bout de doigt de la main qui serre se pose sur le cuir du manche,
    sans y entrer ni s'en écarter de plus de TIP_REST_MAX (écart minimal des sommets de la houppe au cuir, mesuré par
    anatomy.build_hands) ; renvoie les erreurs."""
    gaps = {k: c["grip_gap"] for k, c in tip_report.items() if "grip_gap" in c}
    inside = {k: g for k, g in gaps.items() if g < -TIP_SINK_MAX}
    out = {k: g for k, g in gaps.items() if g > TIP_REST_MAX}
    errors = [f"bout(s) de doigt dans le cuir du manche : {inside}"] if inside else []
    if out:
        errors.append(f"bout(s) de doigt hors du poing (> {TIP_REST_MAX} stud du cuir) : {out}")
    return errors


def grip_contact():
    """Cette méthode permet de mesurer sur les maillages réels l'écart peau du doigt / cuir (négatif : le doigt presse)
    lorsqu'on vérifie la prise ; renvoie ({os: contact}, plus fort enfoncement, points mesurés, phalanges qui doivent
    toucher et n'ont aucun point au-dessus du cuir), le contact d'une phalange étant son point le plus proche du cuir."""
    # un rayon part de l'axe du manche vers chaque point de l'os d'une phalange, touche le cuir puis la peau
    deps = bpy.context.evaluated_depsgraph_get()

    def tree(name):
        """Cette méthode permet de construire l'arbre de recherche d'une pièce évaluée (modificateurs appliqués)."""
        ob = next(o for o in bpy.data.objects if o.type == "MESH" and o.data.name == name)
        return BVHTree.FromObject(ob.evaluated_get(deps), deps)

    grip, hands = tree("Grip"), tree("Hands")
    g = scythe.placed_point(scythe.HAND_T)
    ax = scythe.placed_axis(scythe.HAND_T)
    contacts, deepest, samples, missed = {}, 0.0, 0, []
    for bone, pts, touch in anatomy.GRIP_PATHS:
        gaps = []
        for p in pts:
            axis_pt = g + ax * (p - g).dot(ax)
            radial = (p - axis_pt).normalized()
            hit = grip.ray_cast(axis_pt, radial, 1.0)
            if hit[0] is None:
                continue  # au-delà du bout du cuir (bout de doigt en crochet) : pas un point d'appui
            r_grip = (hit[0] - axis_pt).length
            # départ un peu sous le cuir : un doigt qui l'enfonce est aussi trouvé
            start = axis_pt + radial * (r_grip - GRIP_SINK_SEARCH)
            skin = hands.ray_cast(start, radial, 0.3)
            if skin[0] is None:
                continue  # le rayon passe à côté de la phalange (bord) : pas un point d'appui
            gaps.append((skin[0] - axis_pt).length - r_grip)
        samples += len(gaps)
        if not gaps:
            if touch:
                missed.append(bone)  # phalange qui doit serrer, hors de la poignée : un échec, pas ignoré
            continue
        contacts[bone] = (round(min(gaps), 4), touch)
        deepest = min(deepest, min(gaps))
    return contacts, -deepest, samples, missed


def skin_report(name):
    """Cette méthode permet de vérifier le skinning d'une pièce : sommets sans os, au-delà de 4 influences, groupes qui
    ne sont pas des os de son armature ; renvoie (rapport, erreurs)."""
    ob = next(o for o in bpy.data.objects if o.type == "MESH" and o.data.name == name)
    arm = next((m.object for m in ob.modifiers if m.type == "ARMATURE" and m.object), None)
    errors = []
    if arm is None:
        return {}, [f"{name} : pas d'armature"]
    bones = {b.name for b in arm.data.bones}
    names = {g.index: g.name for g in ob.vertex_groups}
    stray = sorted({n for n in names.values() if n not in bones})
    unweighted = over = 0
    for v in ob.data.vertices:
        ws = [g for g in v.groups if g.weight > 1e-4]
        if not ws:
            unweighted += 1
        if len(ws) > MAX_INFLUENCES:
            over += 1
    if stray:
        errors.append(f"{name} : groupes hors armature {stray}")
    if unweighted:
        errors.append(f"{name} : {unweighted} sommet(s) sans os")
    if over:
        errors.append(f"{name} : {over} sommet(s) à plus de {MAX_INFLUENCES} os")
    used = sorted({names[g.group] for v in ob.data.vertices for g in v.groups if g.weight > 1e-4})
    return {"bones": len(used), "unweighted": unweighted, "over4": over}, errors


CLOTH = ("Shroud", "Cloak", "Tatters", "Sleeves")
SCYTHE = ("Blade", "Edge", "Engraving", "ScytheHead", "Gem", "Rings", "Shaft", "Grip", "Pommel")


def silhouette():
    """Cette méthode permet de mesurer la silhouette (studs, repère Blender) : sommet de tout le modèle (faux comprise),
    bas du tissu et bas de la faux au-dessus du sol, recul des lanières derrière la racine."""
    top, cloth_bottom, scythe_bottom, back = -1e9, 1e9, 1e9, 0.0
    for o in bpy.data.objects:
        if o.type != "MESH" or o.hide_render or o.data.name not in CLOTH + SCYTHE:
            continue
        lo, hi = mesh.bounds(o)
        top = max(top, hi.z)
        if o.data.name in CLOTH:
            cloth_bottom = min(cloth_bottom, lo.z)
            back = min(back, lo.y)
        else:
            scythe_bottom = min(scythe_bottom, lo.z)
    g = posture.GROUND
    return {"top": round(top, 3), "height": round(top - g, 3), "clearance": round(cloth_bottom - g, 3),
            "scytheClearance": round(scythe_bottom - g, 3), "trailBack": round(-back, 3)}


def _tree(name):
    """Cette méthode permet de construire l'arbre de recherche (repère monde) d'une pièce évaluée."""
    deps = bpy.context.evaluated_depsgraph_get()
    ob = next(o for o in bpy.data.objects if o.type == "MESH" and o.data.name == name)
    ev = ob.evaluated_get(deps)
    me = ev.to_mesh()
    verts = [ob.matrix_world @ v.co for v in me.vertices]
    faces = [list(p.vertices) for p in me.polygons]
    ev.to_mesh_clear()
    return BVHTree.FromPolygons(verts, faces), verts


def clearance(a, b):
    """Cette méthode permet de mesurer l'écart minimal (stud) entre deux pièces (sommets de `a` contre la surface de
    `b`) et le nombre de sommets de `a` entrés dans `b` (côté intérieur de la face la plus proche, à moins de 0,1)."""
    tb, _vb = _tree(b)
    _ta, va = _tree(a)
    best, inside = 1e9, 0
    for p in va:
        hit = tb.find_nearest(p, 2.0)
        if hit[0] is None:
            continue
        d = (p - hit[0]).length
        best = min(best, d)
        if d < 0.1 and (p - hit[0]).dot(hit[1]) < 0:
            inside += 1
    return round(best, 4), inside


def encumbrance():
    """Cette méthode permet de mesurer l'encombrement du modèle (#110, faux tenue en bâton) : emprise au sol (studs,
    largeur en X, profondeur en Y, depuis la racine), écarts de la lame à la tête (suaire) et du manche à la robe et à
    la manche droite."""
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in bpy.data.objects:
        if o.type != "MESH" or o.hide_render or o.data.name not in CLOTH + SCYTHE + ("Hands", "Torso"):
            continue
        a, b = mesh.bounds(o)
        lo = Vector(map(min, lo, a))
        hi = Vector(map(max, hi, b))
    out = {"x": [round(lo.x, 3), round(hi.x, 3)], "y": [round(lo.y, 3), round(hi.y, 3)],
           "width": round(hi.x - lo.x, 3), "depth": round(hi.y - lo.y, 3)}
    out["blade_head"] = clearance("Blade", "Shroud")
    out["shaft_cloak"] = clearance("Shaft", "Cloak")
    out["sleeves_shaft"] = clearance("Sleeves", "Shaft")
    out["sleeves_cloak"] = clearance("Sleeves", "Cloak")
    return out


def run():
    """Cette méthode permet de rendre les mesures et les erreurs des contrôles du spectre pour le rapport."""
    contacts, sink, n, missed = grip_contact()
    touching = {b: c for b, (c, touch) in contacts.items() if touch}
    report = {"grip_contact": {b: c for b, (c, _t) in contacts.items()}, "grip_samples": n,
              "grip_sink_max": round(sink, 4), "grip_missed": missed}
    errors = []
    for bone, gap in touching.items():
        if gap > GRIP_TOLERANCE_BY_BONE.get(bone, GRIP_TOLERANCE):
            errors.append(f"coussinet de {bone} décollé de la poignée : écart minimal {gap:.3f} stud")
    if sink > GRIP_SINK_MAX:
        errors.append(f"doigt enfoncé dans la poignée de {sink:.3f} stud")
    if missed:
        errors.append(f"phalange(s) qui doivent serrer hors de la poignée : {missed}")
    report["grip_pose"] = dict(hand.GRIP_REPORT)
    for d in hand.FINGERS:
        wrap = hand.GRIP_REPORT.get(d, {}).get("wrap", 0.0)
        if wrap > hand.GRIP_WRAP_MAX:
            errors.append(f"{d} enroulé de {wrap}° autour du manche (> {hand.GRIP_WRAP_MAX}°)")
    errors += thumb_errors(hand.GRIP_REPORT)
    report["tips"] = dict(anatomy.TIP_REPORT)
    errors += tip_errors(anatomy.TIP_REPORT)
    report["hands_joint_gaps"] = dict(anatomy.JOINT_GAPS)
    report["hands_tris"] = dict(anatomy.HAND_TRIS)
    report["hands_wrist_residual"] = dict(anatomy.WRIST_REPORT)
    for side, gaps in anatomy.JOINT_GAPS.items():
        sunk = {j: g for j, g in gaps.items() if g < -JOINT_SINK_MAX}
        if sunk:
            errors.append(f"os de la main {side} entrés dans leur voisin à l'articulation : {sunk}")
    report["hands_flipped"] = dict(anatomy.FLIPPED)
    if any(anatomy.FLIPPED.values()):
        errors.append(f"faces des mains retournées par la pose : {anatomy.FLIPPED}")
    for name in ("Hands", "Sleeves", "Tatters", "Cloak"):
        r, e = skin_report(name)
        report[f"skin_{name}"] = r
        errors += e
    sil = silhouette()
    report["silhouette"] = sil
    enc = encumbrance()
    report["encumbrance"] = enc
    if enc["blade_head"][1] or enc["shaft_cloak"][1]:
        errors.append(f"la faux traverse la tête ou la robe : {enc}")
    if sil["clearance"] < 0.05:
        errors.append(f"le tissu touche le sol (marge {sil['clearance']} stud) : le spectre doit flotter")
    if sil["scytheClearance"] < 0.05:
        errors.append(f"la faux traverse le sol (marge {sil['scytheClearance']} stud)")
    if sil["trailBack"] > TRAIL_LIMIT:
        errors.append(f"lanières trop loin derrière ({sil['trailBack']} stud) : elles traverseraient un mur")
    if sil["height"] > DOOR_CLEARANCE:
        errors.append(f"trop grand pour passer les portes de 8 studs, faux comprise ({sil['height']})")
    return report, errors
