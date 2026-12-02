"""Textures du givre que la Mort voilée laisse au sol à chacun de ses pas (#142, itération 3, Client.DeathCues).

Une planche de 4 traces côte à côte (1024 x 256, une trace par carré de 256), blanches (la couleur bleutée vient de
l'interface, ImageColor3), l'alpha porte la matière :
- forme : empreinte allongée (traces 1 et 2, axe long vertical dans l'image) ou plaque irrégulière (traces 3 et 4),
  bord cassé par un bruit, sans contour net ;
- matière : aiguilles de glace à 60 degrés (givre hexagonal), avec branches, plus serrées au coeur, éparses au bord,
  et un grain fin de cristaux entre elles.
Graine fixe, rejouable :
    blender -b --factory-startup --python tools/blender/frost_trace.py -- <sortie.png> [aperçu.png]
(chemins absolus : avec un chemin relatif, Blender n'écrit rien, sans erreur)
Source versionnée : assets/textures/death/frost_trace.png (envoyée par Open Cloud, type Image, docs/assets.md).
"""

import math
import sys

import bpy
import numpy as np

SEED = 1423
CELL = 256
COUNT = 4


def value_noise(size, cells, rng):
    """Cette méthode permet de tirer un bruit lisse de `cells` cases lorsque la trace est composée (carré size x size,
    valeur entre 0 et 1)."""
    grid = rng.random((cells + 1, cells + 1))
    coords = np.arange(size) * cells / size
    i0 = np.floor(coords).astype(int)
    f = coords - i0
    f = f * f * (3 - 2 * f)
    top = grid[i0][:, i0] * (1 - f)[None, :] + grid[i0][:, i0 + 1] * f[None, :]
    bottom = grid[i0 + 1][:, i0] * (1 - f)[None, :] + grid[i0 + 1][:, i0 + 1] * f[None, :]
    return top * (1 - f)[:, None] + bottom * f[:, None]


def fbm(size, rng, base=3, octaves=4):
    """Cette méthode permet de sommer des octaves de bruit lorsque le bord de la trace doit être cassé à toutes les
    échelles (valeur entre 0 et 1)."""
    total = np.zeros((size, size))
    weight = 0.0
    for o in range(octaves):
        amp = 0.5**o
        total += value_noise(size, base * 2**o, rng) * amp
        weight += amp
    return total / weight


def shape(kind, rng):
    """Cette méthode permet de dessiner la forme d'une trace (masque doux 0 à 1) lorsque la planche est composée :
    empreinte allongée, un peu plus large devant, ou plaque irrégulière ; bord cassé par le bruit."""
    y, x = np.mgrid[0:CELL, 0:CELL]
    u = (x - CELL / 2) / (CELL / 2)
    v = (y - CELL / 2) / (CELL / 2)
    if kind == 0:
        # empreinte : ellipse allongée (largeur 0,42, longueur 0,88), plus large vers l'avant (haut de l'image)
        width = 0.42 * (1 + 0.18 * -v) * (0.9 + 0.2 * rng.random())
        r = np.sqrt((u / width) ** 2 + (v / 0.88) ** 2)
    elif kind == 1:
        # empreinte en deux masses : l'avant large, le talon plus petit, un pont étroit et un peu de biais entre eux
        bend = 0.12 * v
        front = np.sqrt(((u - bend) / 0.4) ** 2 + ((v + 0.32) / 0.55) ** 2)
        heel = np.sqrt(((u - bend) / 0.3) ** 2 + ((v - 0.55) / 0.3) ** 2)
        r = np.minimum(front, heel * 1.05)
    else:
        # plaque : ellipse plus ronde, tournée au hasard, déformée par une onde de faible fréquence
        a = rng.random() * math.pi
        ru = u * math.cos(a) - v * math.sin(a)
        rv = u * math.sin(a) + v * math.cos(a)
        r = np.sqrt((ru / 0.62) ** 2 + (rv / 0.8) ** 2)
        theta = np.arctan2(rv, ru)
        r = r * (1 + 0.14 * np.sin(3 * theta + rng.random() * 6) + 0.08 * np.sin(5 * theta + rng.random() * 6))
    edge = (fbm(CELL, rng) - 0.5) * 0.55
    return np.clip((1.0 + edge - r) / 0.35, 0, 1)


def needle(alpha, x0, y0, angle, length, strength):
    """Cette méthode permet de tracer une aiguille de glace fine et lissée (largeur d'environ un pixel) lorsque la
    matière est composée : l'alpha garde le plus fort des traits qui se croisent."""
    steps = max(int(length * 2), 2)
    for k in range(steps + 1):
        t = k / steps
        px = x0 + math.cos(angle) * length * t
        py = y0 + math.sin(angle) * length * t
        ix, iy = int(px), int(py)
        if ix < 1 or iy < 1 or ix >= CELL - 1 or iy >= CELL - 1:
            continue
        # plus fine et plus pâle vers la pointe
        fade = strength * (1 - 0.55 * t)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                d2 = (ix + dx + 0.5 - px) ** 2 + (iy + dy + 0.5 - py) ** 2
                a = fade * math.exp(-d2 / 0.45)
                if a > alpha[iy + dy, ix + dx]:
                    alpha[iy + dy, ix + dx] = a


def crystals(mask, rng):
    """Cette méthode permet de semer les cristaux dans la forme lorsque la trace est composée : aiguilles orientées sur
    les 3 axes du givre (à quelques degrés près), branches à 60 degrés sur les plus longues, plus serrées au coeur."""
    alpha = np.zeros((CELL, CELL))
    placed = 0
    tries = 0
    while placed < 420 and tries < 20000:
        tries += 1
        x0, y0 = rng.random() * CELL, rng.random() * CELL
        m = mask[int(y0), int(x0)]
        # semis plus dense au coeur, épars au bord
        if rng.random() > m**1.5:
            continue
        placed += 1
        axis = rng.integers(0, 3) * math.pi / 3 + rng.normal(0, 0.12) + rng.integers(0, 2) * math.pi
        length = 3 + rng.random() ** 1.6 * (10 + 10 * m)
        strength = 0.45 + 0.55 * rng.random()
        needle(alpha, x0, y0, axis, length, strength)
        if length > 9:
            for side in (-1, 1):
                if rng.random() < 0.7:
                    t = 0.3 + 0.4 * rng.random()
                    bx = x0 + math.cos(axis) * length * t
                    by = y0 + math.sin(axis) * length * t
                    needle(alpha, bx, by, axis + side * math.pi / 3, length * (0.3 + 0.2 * rng.random()), strength * 0.75)
    return alpha


def trace(kind, rng):
    """Cette méthode permet de composer une trace (alpha 0 à 1) lorsque la planche est écrite : aiguilles, grain fin et
    voile très léger dans la forme, le tout coupé par le masque (bord cassé)."""
    mask = shape(kind, rng)
    needles = crystals(mask, rng)
    grain = (rng.random((CELL, CELL)) > 0.86) * rng.random((CELL, CELL)) * 0.55
    # voile léger : vue de loin, la trace se lit comme une tache pâle, pas comme un semis de points
    haze = 0.2 * fbm(CELL, rng, base=6)
    alpha = np.maximum(needles, grain) + haze
    return np.clip(alpha * mask, 0, 1)


def write(path, rgba, name):
    """Cette méthode permet d'écrire une image (haut de l'image en première ligne) lorsqu'elle est composée."""
    h, w = rgba.shape[:2]
    image = bpy.data.images.new(name, w, h, alpha=True)
    image.alpha_mode = "STRAIGHT"
    # Blender range les pixels du bas vers le haut
    image.pixels.foreach_set(rgba[::-1].astype(np.float32).ravel())
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()


def main():
    """Cette méthode permet d'écrire la planche de givre (et son aperçu) lorsque le script est lancé par Blender."""
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    out = args[0] if args else "frost_trace.png"
    rng = np.random.default_rng(SEED)
    sheet = np.zeros((CELL, CELL * COUNT))
    for k in range(COUNT):
        sheet[:, k * CELL : (k + 1) * CELL] = trace(k, rng)
    rgba = np.ones((CELL, CELL * COUNT, 4))
    rgba[..., 3] = sheet
    write(out, rgba, "frost_trace")
    print(f"frost_trace : {out}, alpha moyen {sheet.mean():.3f}, max {sheet.max():.3f}")
    if len(args) > 1:
        # aperçu : la planche posée sur de la terre brune éclairée, à 40 % d'opacité (comme en jeu) puis à 100 %
        ground = np.array([0.33, 0.25, 0.18])
        tint = np.array([0.84, 0.91, 0.96])
        rows = []
        for opacity in (0.4, 1.0):
            a = sheet[..., None] * opacity
            rows.append(ground * (1 - a) + tint * a)
        view = np.concatenate(rows, axis=0)
        prgba = np.ones((view.shape[0], view.shape[1], 4))
        prgba[..., :3] = view
        write(args[1], prgba, "frost_preview")


main()
