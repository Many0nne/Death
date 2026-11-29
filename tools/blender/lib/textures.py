"""Matières CC0 (assets/textures/cc0, téléchargées par tools/blender/fetch_cc0.py) branchées sur un matériau
Principled de la version détaillée : la cuisson en tire couleur, rugosité et relief fin.

La couleur CC0 ne sert que de motif : sa luminance mélange deux teintes choisies par la pièce (la direction
artistique reste maîtresse de la palette), salie par un bruit large.
"""

import os

import bpy

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
CC0 = os.path.join(ROOT, "assets", "textures", "cc0")

# chair : relief des os cuit dans la couleur (#115, itération 2) ; teinte des crêtes (peau parcheminée sur l'os) et
# des creux, part de chacune au plus fort du relief
RIDGE_RGB = (0.5, 0.47, 0.4)
RIDGE_MIX = 0.75
HOLLOW_RGB = (0.03, 0.027, 0.028)
HOLLOW_MIX = 0.8
# creux et arêtes fins (Pointiness de Cycles sur la version détaillée : 0,5 = plat) : plage ramenée à [0, 1], part
CAVITY_RANGE = (0.5, 0.44)
CAVITY_MIX = 0.65
CREST_RANGE = (0.5, 0.56)
CREST_MIX = 0.35
# rugosité ôtée sur les crêtes : la peau tendue sur l'os luit un peu
RIDGE_GLOSS = 0.25
# corne des ongles : sombre à la racine, jaunie vers la griffe (plus claire que la chair : elle doit se lire)
HORN_ROOT_RGB = (0.16, 0.12, 0.06)
HORN_TIP_RGB = (0.6, 0.49, 0.24)


def cc0_path(asset, suffix):
    """Cette méthode permet de trouver le fichier d'une carte CC0 (diff, nor_gl, rough, disp) ; erreur claire s'il
    manque (lancer fetch_cc0.py)."""
    path = os.path.join(CC0, asset, f"{asset}_{suffix}_1k.jpg")
    if not os.path.isfile(path):
        raise FileNotFoundError(f"{path} absent : python -I tools/blender/fetch_cc0.py")
    return path


def _image(nodes, asset, suffix, non_color):
    """Cette méthode permet d'ajouter un nœud d'image CC0 (espace de couleur adapté à la carte)."""
    node = nodes.new("ShaderNodeTexImage")
    img = bpy.data.images.load(cc0_path(asset, suffix), check_existing=True)
    if non_color:
        img.colorspace_settings.is_data = True
    node.image = img
    return node


def cc0_material(name, asset, dark, light, rough=(0.7, 1.0), scale=(6.0, 4.0), normal_strength=1.0, grime=0.5,
                 metallic=0.0):
    """Cette méthode permet de créer le matériau détaillé d'une pièce à partir d'une matière CC0 : teinte entre
    `dark` et `light` (RGB linéaire) selon le motif CC0 et un bruit de saleté, rugosité CC0 ramenée dans `rough`,
    normales CC0 ; UV répétées `scale` fois."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nodes, links = nt.nodes, nt.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Metallic"].default_value = metallic
    uv = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (scale[0], scale[1], 1)
    links.new(uv.outputs["UV"], mapping.inputs["Vector"])
    diff = _image(nodes, asset, "diff", False)
    nor = _image(nodes, asset, "nor_gl", True)
    rgh = _image(nodes, asset, "rough", True)
    for n in (diff, nor, rgh):
        links.new(mapping.outputs["Vector"], n.inputs["Vector"])
    # couleur : luminance du motif x saleté (bruit large, coordonnées objet), entre les deux teintes
    lum = nodes.new("ShaderNodeRGBToBW")
    links.new(diff.outputs["Color"], lum.inputs["Color"])
    dirt = nodes.new("ShaderNodeTexNoise")
    dirt.inputs["Scale"].default_value = 1.4
    dirt.inputs["Detail"].default_value = 6.0
    links.new(uv.outputs["Object"], dirt.inputs["Vector"])
    mix_f = nodes.new("ShaderNodeMath")
    mix_f.operation = "MULTIPLY"
    links.new(lum.outputs["Val"], mix_f.inputs[0])
    dirt_mix = nodes.new("ShaderNodeMapRange")
    dirt_mix.inputs["To Min"].default_value = 1 - grime
    dirt_mix.inputs["To Max"].default_value = 1 + grime
    links.new(dirt.outputs["Fac"], dirt_mix.inputs["Value"])
    links.new(dirt_mix.outputs["Result"], mix_f.inputs[1])
    ramp = nodes.new("ShaderNodeMix")
    ramp.data_type = "RGBA"
    ramp.clamp_factor = True
    ramp.inputs["A"].default_value = (*dark, 1)
    ramp.inputs["B"].default_value = (*light, 1)
    links.new(mix_f.outputs["Value"], ramp.inputs["Factor"])
    links.new(ramp.outputs["Result"], bsdf.inputs["Base Color"])
    # rugosité CC0 ramenée dans la plage de la pièce
    rr = nodes.new("ShaderNodeMapRange")
    rr.inputs["To Min"].default_value = rough[0]
    rr.inputs["To Max"].default_value = rough[1]
    links.new(rgh.outputs["Color"], rr.inputs["Value"])
    links.new(rr.outputs["Result"], bsdf.inputs["Roughness"])
    nmap = nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = normal_strength
    links.new(nor.outputs["Color"], nmap.inputs["Color"])
    links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def flesh_material(name, seed=0, tone=1.0):
    """Cette méthode permet de créer la chair desséchée procédurale (cendre marbrée, veines, rides ; griffes en corne
    jaunie pour la `zone` 1) ; `tone` l'assombrit (torse vu par les trous de la robe)."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nodes, links = nt.nodes, nt.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    coord = nodes.new("ShaderNodeTexCoord")
    shift = nodes.new("ShaderNodeVectorMath")
    shift.operation = "ADD"
    shift.inputs[1].default_value = (seed * 3.1, seed * 1.7, seed * 2.3)
    links.new(coord.outputs["Object"], shift.inputs[0])

    def noise(scale, detail=6.0, rough=0.6):
        """Cette méthode permet d'ajouter un bruit (coordonnées objet décalées par la graine) au réseau."""
        n = nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        links.new(shift.outputs["Vector"], n.inputs["Vector"])
        return n

    def mix(a, b, fac, clamp=True):
        """Cette méthode permet de mélanger deux couleurs (valeur ou sortie de nœud) selon un facteur."""
        m = nodes.new("ShaderNodeMix")
        m.data_type = "RGBA"
        m.clamp_factor = clamp
        for sock, val in (("A", a), ("B", b)):
            if isinstance(val, tuple):
                m.inputs[sock].default_value = (*val, 1)
            else:
                links.new(val, m.inputs[sock])
        if isinstance(fac, float):
            m.inputs["Factor"].default_value = fac
        else:
            links.new(fac, m.inputs["Factor"])
        return m.outputs["Result"]

    def ramp(src, lo, hi):
        """Cette méthode permet de ramener une sortie de [lo, hi] à [0, 1] lorsqu'on règle un contraste."""
        r = nodes.new("ShaderNodeMapRange")
        r.inputs["From Min"].default_value = lo
        r.inputs["From Max"].default_value = hi
        links.new(src, r.inputs["Value"])
        return r.outputs["Result"]

    # chair : cendre grise, taches brunâtres (marbrure large), veines sombres (bruit étiré en crêtes)
    mottle = ramp(noise(3.0).outputs["Fac"], 0.42, 0.68)

    def toned(rgb):
        """Cette méthode permet d'appliquer le ton de la pièce à une couleur de chair."""
        return tuple(c * tone for c in rgb)

    flesh = mix(toned((0.16, 0.155, 0.145)), toned((0.3, 0.29, 0.265)), ramp(noise(9.0).outputs["Fac"], 0.3, 0.7))
    flesh = mix(flesh, toned((0.2, 0.15, 0.11)), mottle)
    vein_src = noise(5.0, detail=3.0, rough=0.4)
    vein = nodes.new("ShaderNodeMath")
    vein.operation = "PINGPONG"
    vein.inputs[1].default_value = 0.5
    links.new(vein_src.outputs["Fac"], vein.inputs[0])
    veins = ramp(vein.outputs["Value"], 0.47, 0.5)
    inv = nodes.new("ShaderNodeMath")
    inv.operation = "SUBTRACT"
    inv.inputs[0].default_value = 1.0
    links.new(veins, inv.inputs[1])
    vein_mix = nodes.new("ShaderNodeMath")
    vein_mix.operation = "MULTIPLY"
    vein_mix.inputs[1].default_value = 0.45
    links.new(inv.outputs["Value"], vein_mix.inputs[0])
    flesh = mix(flesh, (0.07, 0.065, 0.075), vein_mix.outputs["Value"])
    # griffes : corne jaune-brun sale, plus sombre vers la base (cuticule) et dans les stries en long ; attributs
    # `claw_t` (0 à la base, 1 au bout) et `claw_s` (-1 à 1 en travers) posés sur les ongles (death/anatomy.py)
    def attr(name):
        """Cette méthode permet de lire un attribut de sommet (0 là où il n'est pas posé)."""
        a = nodes.new("ShaderNodeAttribute")
        a.attribute_type = "GEOMETRY"
        a.attribute_name = name
        return a.outputs["Fac"]

    def math_node(op, a, b=None):
        """Cette méthode permet d'ajouter une opération mathématique (valeur ou sortie de nœud) au réseau."""
        m = nodes.new("ShaderNodeMath")
        m.operation = op
        for k, val in enumerate((a, b)):
            if val is None:
                continue
            if isinstance(val, float):
                m.inputs[k].default_value = val
            else:
                links.new(val, m.inputs[k])
        return m.outputs["Value"]

    # relief des os (#115, itération 2 ; attributs posés par death/anatomy.py, absents du torse : 0, rien ne change) :
    # crêtes (jointures, métacarpiens, styloïdes, tendons) éclaircies en peau parcheminée tendue sur l'os, creux
    # (entre les os) assombris ; puis creux fins de la version détaillée (rides des jointures, plis) par la courbure
    # locale de Cycles (Pointiness), dosés par `cavity_w`
    rel = attr("relief")
    ridge = math_node("MAXIMUM", rel, 0.0)
    hollow = math_node("MAXIMUM", math_node("MULTIPLY", rel, -1.0), 0.0)
    flesh = mix(flesh, toned(RIDGE_RGB), math_node("MULTIPLY", math_node("POWER", ridge, 0.8), RIDGE_MIX))
    flesh = mix(flesh, toned(HOLLOW_RGB), math_node("MULTIPLY", hollow, HOLLOW_MIX))
    geo = nodes.new("ShaderNodeNewGeometry")
    cav_w = attr("cavity_w")
    fine_hollow = math_node("MULTIPLY", ramp(geo.outputs["Pointiness"], *CAVITY_RANGE), cav_w)
    fine_ridge = math_node("MULTIPLY", ramp(geo.outputs["Pointiness"], *CREST_RANGE), cav_w)
    flesh = mix(flesh, toned(HOLLOW_RGB), math_node("MULTIPLY", fine_hollow, CAVITY_MIX))
    flesh = mix(flesh, toned(RIDGE_RGB), math_node("MULTIPLY", fine_ridge, CREST_MIX))
    claw_t = attr("claw_t")
    horn = mix(HORN_ROOT_RGB, HORN_TIP_RGB, ramp(claw_t, 0.05, 0.75))
    horn = mix(horn, (0.26, 0.2, 0.1), ramp(noise(25.0, detail=3.0).outputs["Fac"], 0.5, 0.75))
    # stries : bandes en long, irrégulières (bruit ajouté à la coordonnée en travers)
    wobble = math_node("MULTIPLY", noise(18.0, detail=2.0).outputs["Fac"], 1.2)
    phase = math_node("ADD", math_node("MULTIPLY", attr("claw_s"), 14.0), wobble)
    band = math_node("ABSOLUTE", math_node("SINE", phase))
    groove = ramp(band, 0.35, 0.0)
    horn = mix(horn, (0.07, 0.05, 0.03), math_node("MULTIPLY", groove, 0.6))
    # crasse au bout ébréché
    horn = mix(horn, (0.09, 0.07, 0.05), math_node("MULTIPLY", ramp(claw_t, 0.85, 1.0), 0.5))
    claw = horn
    zone = nodes.new("ShaderNodeAttribute")
    zone.attribute_type = "GEOMETRY"
    zone.attribute_name = "zone"
    color = mix(flesh, claw, zone.outputs["Fac"])
    links.new(color, bsdf.inputs["Base Color"])
    rough = nodes.new("ShaderNodeMix")
    rough.data_type = "FLOAT"
    rough_flesh = nodes.new("ShaderNodeMapRange")
    rough_flesh.inputs["To Min"].default_value = 0.6
    rough_flesh.inputs["To Max"].default_value = 0.85
    links.new(noise(20.0).outputs["Fac"], rough_flesh.inputs["Value"])
    glossy = math_node("SUBTRACT", rough_flesh.outputs["Result"], math_node("MULTIPLY", ridge, RIDGE_GLOSS))
    links.new(glossy, rough.inputs["A"])
    rough.inputs["B"].default_value = 0.35
    links.new(zone.outputs["Fac"], rough.inputs["Factor"])
    links.new(rough.outputs["Result"], bsdf.inputs["Roughness"])
    # rides fines : bosses de bruit serré, plus fortes sur la chair que sur la corne
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.35
    bump.inputs["Distance"].default_value = 0.004
    wr = noise(160.0, detail=4.0, rough=0.7)
    links.new(wr.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def textured_material(name, maps, metallic=0.0):
    """Cette méthode permet de poser des textures cuites (chemins PNG color/normal/roughness/metalness) sur un matériau, comme
    les recevra la SurfaceAppearance de Roblox (rendus de contrôle)."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nodes, links = nt.nodes, nt.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Metallic"].default_value = metallic
    if maps.get("color"):
        c = nodes.new("ShaderNodeTexImage")
        c.image = bpy.data.images.load(maps["color"], check_existing=True)
        links.new(c.outputs["Color"], bsdf.inputs["Base Color"])
    if maps.get("roughness"):
        r = nodes.new("ShaderNodeTexImage")
        r.image = bpy.data.images.load(maps["roughness"], check_existing=True)
        r.image.colorspace_settings.is_data = True
        links.new(r.outputs["Color"], bsdf.inputs["Roughness"])
    if maps.get("metalness"):
        m = nodes.new("ShaderNodeTexImage")
        m.image = bpy.data.images.load(maps["metalness"], check_existing=True)
        m.image.colorspace_settings.is_data = True
        links.new(m.outputs["Color"], bsdf.inputs["Metallic"])
    if maps.get("normal"):
        n = nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(maps["normal"], check_existing=True)
        n.image.colorspace_settings.is_data = True
        nm = nodes.new("ShaderNodeNormalMap")
        links.new(n.outputs["Color"], nm.inputs["Color"])
        links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return mat
