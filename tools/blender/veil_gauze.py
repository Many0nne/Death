"""Textures de la gaze de la Mort voilée, en première personne (#142, Client.DeathGauzeView) : la Mort voit à travers
le voile de sa tête. Trois images blanches (la couleur vient de l'interface, ImageColor3), l'alpha porte la matière :
- trame (`veil_weave.png`, carré, se répète dans les deux sens) : fils de chaîne et de trame un peu ondulés, d'épaisseur
  et de densité inégales (flammes), jours presque vides entre les fils ;
- plis (`veil_folds.png`, étirée sur tout l'écran) : plis verticaux qui partent du haut de la tête et s'écartent vers le
  bas, bords et haut plus épais (le tissu qui tombe de la capuche, vu de dedans) ;
- ourlet (`veil_hem.png`, se répète en largeur) : bord roulé, plus dense, et effilochures qui pendent dessous.
Graine fixe, rejouable :
    blender -b --factory-startup --python tools/blender/veil_gauze.py -- <dossier de sortie> [aperçu.png]
Sources versionnées : assets/textures/death/veil_*.png (envoyées par Open Cloud, type Image, docs/assets.md).
"""

import os
import sys

import bpy
import numpy as np

SEED = 142


def value_noise_1d(n, cells, rng):
    """Cette méthode permet de tirer un bruit lisse et périodique sur `n` points lorsqu'un fil varie le long de sa
    longueur (valeur entre 0 et 1)."""
    grid = rng.random(cells)
    coords = np.arange(n) * cells / n
    i0 = np.floor(coords).astype(int) % cells
    i1 = (i0 + 1) % cells
    f = coords - np.floor(coords)
    f = f * f * (3 - 2 * f)
    return grid[i0] * (1 - f) + grid[i1] * f


def value_noise(w, h, cx, cy, rng):
    """Cette méthode permet de tirer un bruit lisse et périodique de `cx` x `cy` cases lorsque la texture est composée
    (tableau h x w, valeur entre 0 et 1)."""
    grid = rng.random((cy, cx))
    xs = np.arange(w) * cx / w
    ys = np.arange(h) * cy / h
    x0 = np.floor(xs).astype(int) % cx
    y0 = np.floor(ys).astype(int) % cy
    x1, y1 = (x0 + 1) % cx, (y0 + 1) % cy
    fx = xs - np.floor(xs)
    fy = ys - np.floor(ys)
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    top = grid[y0][:, x0] * (1 - fx)[None, :] + grid[y0][:, x1] * fx[None, :]
    bottom = grid[y1][:, x0] * (1 - fx)[None, :] + grid[y1][:, x1] * fx[None, :]
    return top * (1 - fy)[:, None] + bottom * fy[:, None]


def threads(size, count, rng, axis):
    """Cette méthode permet de dessiner une nappe de fils parallèles (axis 0 : fils verticaux, 1 : horizontaux) lorsque
    la trame est composée : chaque fil ondule un peu, change d'épaisseur et de densité le long de sa longueur."""
    pitch = size / count
    along = np.arange(size)
    across = np.arange(size)[:, None]
    out = np.zeros((size, size))
    for k in range(count):
        wobble = (value_noise_1d(size, 6, rng) - 0.5) * pitch * 0.35
        width = pitch * (0.2 + 0.1 * value_noise_1d(size, 9, rng))
        density = 0.65 + 0.35 * value_noise_1d(size, 5, rng)
        center = (k + 0.5) * pitch + wobble
        # distance au fil, périodique (la texture se répète)
        d = np.abs(((across - center[None, :]) + size / 2) % size - size / 2)
        line = np.exp(-((d / width[None, :]) ** 2)) * density[None, :]
        out = np.maximum(out, line)
    return out if axis == 0 else out.T


def weave(size, rng):
    """Cette méthode permet de composer la trame lorsque le script tourne : chaîne et trame croisées (un fil sur deux
    passe dessus, un peu plus dense), jours presque vides, duvet léger."""
    count = 16
    warp = threads(size, count, rng, 0).T  # fils verticaux : variation le long de y
    weft = threads(size, count, rng, 1).T
    pitch = size / count
    y, x = np.mgrid[0:size, 0:size]
    over = ((np.floor(x / pitch) + np.floor(y / pitch)) % 2) == 0
    top = np.where(over, warp, weft)
    alpha = 1 - (1 - warp * 0.85) * (1 - weft * 0.85)
    alpha = np.maximum(alpha, top * 0.95)
    fuzz = value_noise(size, size, 32, 32, rng)
    alpha = np.clip(alpha + 0.06 * fuzz, 0, 1)
    shade = 0.85 + 0.15 * top
    return shade, alpha


def folds(w, h, rng):
    """Cette méthode permet de composer les plis lorsque le script tourne : plis verticaux qui s'écartent vers le bas
    depuis le haut de la tête, creux sombres et crêtes plus claires, bords et haut plus épais."""
    y, x = np.mgrid[0:h, 0:w]
    u = (x + 0.5) / w
    v = (y + 0.5) / h  # 0 en haut, 1 en bas
    alpha = np.zeros((h, w))
    count = 11
    for k in range(count):
        x0 = (k + 0.5) / count + (rng.random() - 0.5) * 0.06
        spread = 0.55 + 0.45 * v
        center = 0.5 + (x0 - 0.5) * spread + 0.012 * np.sin(6 * v + rng.random() * 6)
        width = (0.018 + 0.03 * rng.random()) * (0.7 + 0.6 * v)
        strength = 0.25 + 0.3 * rng.random()
        d = (u - center) / width
        # creux sombre, crête plus claire juste à côté (le tissu tourne vers la lumière)
        alpha += strength * np.exp(-(d**2)) - 0.35 * strength * np.exp(-((d - 1.6) ** 2))
    alpha = np.clip(alpha, 0, None)
    alpha *= 0.75 + 0.25 * value_noise(w, h, 12, 6, rng)
    # bords et coins plus épais : le voile se referme autour du visage
    ex = (u - 0.5) / 0.5
    ey = (v - 0.45) / 0.62
    r = np.sqrt(ex**2 + ey**2)
    edge = np.clip((r - 0.62) / 0.5, 0, 1)
    alpha += 0.62 * edge * edge * (3 - 2 * edge)
    # haut : le tissu tombe de la capuche, plus dense contre le front
    alpha += 0.4 * np.clip(1 - v / 0.16, 0, 1) ** 2
    return np.ones((h, w)), np.clip(alpha, 0, 0.92)


def hem(w, h, rng):
    """Cette méthode permet de composer l'ourlet lorsque le script tourne : bord roulé dense en haut (BAND de la
    hauteur), effilochures de longueurs inégales qui pendent dessous."""
    band = 0.38
    y, x = np.mgrid[0:h, 0:w]
    v = (y + 0.5) / h
    roll = value_noise(w, h, 24, 2, rng)
    edge = band * (0.85 + 0.25 * roll)
    alpha = np.clip((edge - v) / 0.06, 0, 1) * (0.78 + 0.2 * value_noise(w, h, 64, 4, rng))
    # effilochures : fils fins qui pendent sous l'ourlet
    for _ in range(int(w / 5)):
        cx = rng.random() * w
        length = (0.15 + 0.47 * rng.random() ** 2)
        drift = (rng.random() - 0.5) * 6
        d = np.abs(((x - (cx + drift * (v - band))) + w / 2) % w - w / 2)
        line = np.exp(-((d / 0.9) ** 2)) * np.clip((band + length - v) / 0.08, 0, 1) * (v > band * 0.8)
        alpha = np.maximum(alpha, line * (0.45 + 0.35 * rng.random()))
    return np.ones((h, w)), np.clip(alpha, 0, 1)


def save(name, shade, alpha, out_dir):
    """Cette méthode permet d'écrire une texture (haut de l'image en première ligne) lorsqu'elle est composée."""
    h, w = alpha.shape
    rgba = np.zeros((h, w, 4), dtype=np.float32)
    for c in range(3):
        rgba[..., c] = shade
    rgba[..., 3] = alpha
    image = bpy.data.images.new(name, w, h, alpha=True)
    image.alpha_mode = "STRAIGHT"
    # Blender range les pixels du bas vers le haut
    image.pixels.foreach_set(rgba[::-1].ravel())
    path = os.path.join(out_dir, name + ".png")
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    print(f"{name} : {path} ({w} x {h}), alpha moyen {alpha.mean():.3f}")
    return rgba


def preview(path, weave_a, folds_a, hem_a):
    """Cette méthode permet d'écrire un aperçu lorsque le script reçoit un chemin : la gaze posée sur une scène claire
    (dégradé beige), trame répétée, plis étirés, ourlet levé à mi-hauteur, pour juger la matière à l'oeil."""
    w, h = 1024, 512
    y, x = np.mgrid[0:h, 0:w]
    bg = np.stack([0.75 - 0.3 * y / h, 0.68 - 0.3 * y / h, 0.58 - 0.28 * y / h], axis=-1)
    hem_y = int(h * 0.62)
    tile = 96
    wy = (y % tile) * weave_a.shape[0] // tile
    wx = (x % tile) * weave_a.shape[1] // tile
    wa = weave_a[wy, wx] * 0.7
    fy = np.clip(y * folds_a.shape[0] // hem_y, 0, folds_a.shape[0] - 1)
    fx = x * folds_a.shape[1] // w
    fa = folds_a[fy, fx]
    sheet = (y < hem_y).astype(float)
    a = 1 - (1 - 0.45) * (1 - wa) * (1 - fa)
    a *= sheet
    hh = 40
    hy = np.clip(y - (hem_y - int(hh * 0.38)), 0, hh - 1) * hem_a.shape[0] // hh
    hx = (x % 512) * hem_a.shape[1] // 512
    in_hem = (y >= hem_y - int(hh * 0.38)) & (y < hem_y - int(hh * 0.38) + hh)
    ha = np.where(in_hem, hem_a[hy, hx], 0)
    a = 1 - (1 - a) * (1 - ha * 0.9)
    ink = np.array([0.03, 0.027, 0.045])
    view = bg * (1 - a[..., None]) + ink * a[..., None]
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[..., :3] = view
    image = bpy.data.images.new("veil_preview", w, h, alpha=True)
    image.pixels.foreach_set(rgba[::-1].ravel())
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()


def main():
    args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    out_dir = args[0] if args else "."
    rng = np.random.default_rng(SEED)
    ws, wa = weave(256, rng)
    fs, fa = folds(512, 256, rng)
    hs, ha = hem(512, 64, rng)
    save("veil_weave", ws, wa, out_dir)
    save("veil_folds", fs, fa, out_dir)
    save("veil_hem", hs, ha, out_dir)
    if len(args) > 1:
        preview(args[1], wa, fa, ha)


main()
