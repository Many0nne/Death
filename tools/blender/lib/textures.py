"""Matières CC0 (assets/textures/cc0, téléchargées par tools/blender/fetch_cc0.py) branchées sur un matériau
Principled de la version détaillée : la cuisson en tire couleur, rugosité et relief fin.

La couleur CC0 ne sert que de motif : sa luminance mélange deux teintes choisies par la pièce (la direction
artistique reste maîtresse de la palette), salie par un bruit large.
"""

import os

import bpy

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
CC0 = os.path.join(ROOT, "assets", "textures", "cc0")

# os ivoire vieilli des mains (#115, itération 3), RGB linéaire : ivoire et ivoire clair (marbrure), taches brunes,
# crasse des creux et des fêlures, arêtes éclaircies, pointe des griffes brunie ; parts de chacun
BONE_RGB = (0.4, 0.32, 0.19)
BONE_LIGHT_RGB = (0.62, 0.54, 0.37)
BONE_STAIN_RGB = (0.17, 0.1, 0.045)
BONE_STAIN_MIX = 0.7
BONE_ENDS_MIX = 0.8
# fêlures : demi-largeur (écart du bruit à sa médiane) et part de crasse
CRACK_WIDTH = 0.012
CRACK_MIX = 0.6
BONE_GRIME_RGB = (0.05, 0.032, 0.018)
BONE_CREST_RGB = (0.8, 0.74, 0.58)
CLAW_TIP_RGB = (0.11, 0.07, 0.04)
CLAW_TIP_MIX = 0.65
# creux et arêtes fins (Pointiness de Cycles sur la version détaillée : 0,5 = plat) : plage ramenée à [0, 1], part
CAVITY_RANGE = (0.5, 0.44)
CAVITY_MIX = 0.75
CREST_RANGE = (0.5, 0.56)
CREST_MIX = 0.45
# rugosité de l'os, et rugosité ôtée vers la pointe des griffes (polie)
BONE_ROUGH = (0.5, 0.75)
CLAW_GLOSS = 0.25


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


class _Net:
    """Petits outils de réseau de nœuds d'une matière procédurale (bruits en coordonnées objet décalées par la graine,
    mélanges, rampes, attributs, opérations)."""

    def __init__(self, mat, seed):
        """Cette méthode permet de préparer le réseau d'une matière lorsqu'on la construit par script."""
        nt = mat.node_tree
        self.nodes, self.links = nt.nodes, nt.links
        self.bsdf = next(n for n in self.nodes if n.type == "BSDF_PRINCIPLED")
        coord = self.nodes.new("ShaderNodeTexCoord")
        self.shift = self.nodes.new("ShaderNodeVectorMath")
        self.shift.operation = "ADD"
        self.shift.inputs[1].default_value = (seed * 3.1, seed * 1.7, seed * 2.3)
        self.links.new(coord.outputs["Object"], self.shift.inputs[0])

    def noise(self, scale, detail=6.0, rough=0.6):
        """Cette méthode permet d'ajouter un bruit (coordonnées objet décalées par la graine) au réseau."""
        n = self.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        self.links.new(self.shift.outputs["Vector"], n.inputs["Vector"])
        return n

    def mix(self, a, b, fac, clamp=True):
        """Cette méthode permet de mélanger deux couleurs (valeur ou sortie de nœud) selon un facteur."""
        m = self.nodes.new("ShaderNodeMix")
        m.data_type = "RGBA"
        m.clamp_factor = clamp
        for sock, val in (("A", a), ("B", b)):
            if isinstance(val, tuple):
                m.inputs[sock].default_value = (*val, 1)
            else:
                self.links.new(val, m.inputs[sock])
        if isinstance(fac, float):
            m.inputs["Factor"].default_value = fac
        else:
            self.links.new(fac, m.inputs["Factor"])
        return m.outputs["Result"]

    def ramp(self, src, lo, hi, to=(0.0, 1.0)):
        """Cette méthode permet de ramener une sortie de [lo, hi] à [to] lorsqu'on règle un contraste."""
        r = self.nodes.new("ShaderNodeMapRange")
        r.inputs["From Min"].default_value = lo
        r.inputs["From Max"].default_value = hi
        r.inputs["To Min"].default_value = to[0]
        r.inputs["To Max"].default_value = to[1]
        self.links.new(src, r.inputs["Value"])
        return r.outputs["Result"]

    def attr(self, name):
        """Cette méthode permet de lire un attribut de sommet (0 là où il n'est pas posé)."""
        a = self.nodes.new("ShaderNodeAttribute")
        a.attribute_type = "GEOMETRY"
        a.attribute_name = name
        return a.outputs["Fac"]

    def op(self, kind, a, b=None):
        """Cette méthode permet d'ajouter une opération mathématique (valeur ou sortie de nœud) au réseau."""
        m = self.nodes.new("ShaderNodeMath")
        m.operation = kind
        for k, val in enumerate((a, b)):
            if val is None:
                continue
            if isinstance(val, float):
                m.inputs[k].default_value = val
            else:
                self.links.new(val, m.inputs[k])
        return m.outputs["Value"]

    def bump(self, scale, strength, distance):
        """Cette méthode permet de brancher des bosses de bruit fin sur la normale de la matière."""
        bump = self.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = strength
        bump.inputs["Distance"].default_value = distance
        self.links.new(self.noise(scale, detail=4.0, rough=0.7).outputs["Fac"], bump.inputs["Height"])
        self.links.new(bump.outputs["Normal"], self.bsdf.inputs["Normal"])


def flesh_material(name, seed=0, tone=1.0):
    """Cette méthode permet de créer la chair desséchée procédurale (cendre marbrée, veines, rides) du torse ; `tone`
    l'assombrit (torse vu par les trous de la robe)."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    n = _Net(mat, seed)

    def toned(rgb):
        """Cette méthode permet d'appliquer le ton de la pièce à une couleur de chair."""
        return tuple(c * tone for c in rgb)

    # chair : cendre grise, taches brunâtres (marbrure large), veines sombres (bruit étiré en crêtes)
    mottle = n.ramp(n.noise(3.0).outputs["Fac"], 0.42, 0.68)
    flesh = n.mix(toned((0.16, 0.155, 0.145)), toned((0.3, 0.29, 0.265)), n.ramp(n.noise(9.0).outputs["Fac"], 0.3, 0.7))
    flesh = n.mix(flesh, toned((0.2, 0.15, 0.11)), mottle)
    vein = n.op("PINGPONG", n.noise(5.0, detail=3.0, rough=0.4).outputs["Fac"], 0.5)
    vein_mix = n.op("MULTIPLY", n.op("SUBTRACT", 1.0, n.ramp(vein, 0.47, 0.5)), 0.45)
    flesh = n.mix(flesh, (0.07, 0.065, 0.075), vein_mix)
    n.links.new(flesh, n.bsdf.inputs["Base Color"])
    n.links.new(n.ramp(n.noise(20.0).outputs["Fac"], 0.0, 1.0, (0.6, 0.85)), n.bsdf.inputs["Roughness"])
    n.bump(160.0, 0.35, 0.004)  # rides fines
    return mat


def bone_material(name, seed=0):
    """Cette méthode permet de créer l'os ivoire vieilli des mains (#115, itération 3) : ivoire jauni marbré de taches
    brunes, bouts articulaires salis (`bone_t`), creux et interstices bruns, arêtes plus claires (courbure de la
    version détaillée), fêlures fines, pointe des griffes (`claw_t`) plus sombre et plus lisse."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    n = _Net(mat, seed)
    bone = n.mix(BONE_RGB, BONE_LIGHT_RGB, n.ramp(n.noise(7.0).outputs["Fac"], 0.3, 0.7))
    # taches jaunies et brunes, larges
    bone = n.mix(bone, BONE_STAIN_RGB, n.op("MULTIPLY", n.ramp(n.noise(2.4, detail=4.0).outputs["Fac"], 0.5, 0.72),
                                            BONE_STAIN_MIX))
    # bouts articulaires (têtes et bases) salis : bone_t près de 0 ou de 1
    ends = n.op("ABSOLUTE", n.op("SUBTRACT", n.op("MULTIPLY", n.attr("bone_t"), 2.0), 1.0))
    bone = n.mix(bone, BONE_STAIN_RGB, n.op("MULTIPLY", n.ramp(ends, 0.45, 1.0), BONE_ENDS_MIX))
    # griffe : la pointe brunie, comme un os poli par l'usage et sali
    claw = n.attr("claw_t")
    bone = n.mix(bone, CLAW_TIP_RGB, n.op("MULTIPLY", n.ramp(claw, 0.2, 1.0), CLAW_TIP_MIX))
    # fêlures fines : lignes où un bruit passe par sa valeur médiane (écart à 0,5 sous CRACK_WIDTH)
    off = n.op("ABSOLUTE", n.op("SUBTRACT", n.noise(11.0, detail=4.0, rough=0.5).outputs["Fac"], 0.5))
    bone = n.mix(bone, BONE_GRIME_RGB, n.op("MULTIPLY", n.ramp(off, CRACK_WIDTH, 0.0), CRACK_MIX))
    # creux et interstices bruns, arêtes éclaircies (courbure locale de la version détaillée)
    geo = n.nodes.new("ShaderNodeNewGeometry")
    bone = n.mix(bone, BONE_GRIME_RGB, n.op("MULTIPLY", n.ramp(geo.outputs["Pointiness"], *CAVITY_RANGE), CAVITY_MIX))
    bone = n.mix(bone, BONE_CREST_RGB, n.op("MULTIPLY", n.ramp(geo.outputs["Pointiness"], *CREST_RANGE), CREST_MIX))
    n.links.new(bone, n.bsdf.inputs["Base Color"])
    rough = n.ramp(n.noise(18.0).outputs["Fac"], 0.0, 1.0, BONE_ROUGH)
    rough = n.op("SUBTRACT", rough, n.op("MULTIPLY", n.ramp(claw, 0.2, 1.0), CLAW_GLOSS))
    n.links.new(rough, n.bsdf.inputs["Roughness"])
    n.bump(220.0, 0.25, 0.0015)  # grain poreux de l'os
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
