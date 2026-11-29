"""Extrait la base anatomique des avant-bras et des mains de la Mort (#109) : le maillage de base hm08 de MakeHuman
(licence CC0 1.0, déclarée dans l'en-tête du fichier, https://github.com/makehumancommunity/makehuman, assets publiés
en CC0 en septembre 2020), avant-bras droit à partir de FOREARM_CUT et main, avec les articulations de son squelette
par défaut (default.mhskel, CC0 aussi).

Sans Blender : python -I tools/blender/fetch_makehuman.py [--force]   (depuis la racine du dépôt)
Écrit assets/meshes/makehuman/hm08_arm_r.obj (Git LFS) : sommets et faces de l'avant-bras et de la main (unités
d'origine, le décimètre), puis une ligne `# joint <nom> x y z` par tête ou queue d'os du bras et de la main ; et
assets/meshes/makehuman/sources.json (source, commit, licence). Commit figé : même fichier à chaque fois.
L'adaptation (proportions de spectre, chair desséchée, griffes, pose) est faite par tools/blender/death/anatomy.py.
"""

import json
import os
import sys
import urllib.request

COMMIT = "a8bc2d54ff0ac92e78ff71431b1023eda42bf482"
RAW = f"https://raw.githubusercontent.com/makehumancommunity/makehuman/{COMMIT}/makehuman/data"
FILES = {"base.obj": f"{RAW}/3dobjs/base.obj", "default.mhskel": f"{RAW}/rigs/default.mhskel"}
OUT = os.path.join("assets", "meshes", "makehuman")
HEADERS = {"User-Agent": "dth-asset-fetch/1.0"}
# part de l'avant-bras (depuis le coude) d'où part l'extrait : comme avant #109, la chair commence à 45 % de
# l'avant-bras (le reste est dans la manche)
FOREARM_CUT = 0.45
# os gardés (côté droit) : avant-bras, poignet, métacarpiens, phalanges
BONES = (["lowerarm01", "lowerarm02", "wrist"] + [f"metacarpal{k}" for k in range(1, 5)]
         + [f"finger{f}-{k}" for f in range(1, 6) for k in range(1, 4)])


def fetch(url):
    """Cette méthode permet de lire un fichier distant en entier (taille annoncée vérifiée)."""
    with urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS), timeout=60) as r:
        expected = int(r.headers.get("Content-Length") or 0)
        data = r.read()
    if expected and len(data) != expected:
        raise IOError(f"{url} : {len(data)} octets reçus sur {expected}")
    return data


def parse_obj(text):
    """Cette méthode permet de lire les sommets et les faces du groupe `body` d'un OBJ MakeHuman (aides exclues)."""
    verts, faces, group = [], [], None
    for line in text.splitlines():
        if line.startswith("v "):
            verts.append(tuple(float(x) for x in line.split()[1:4]))
        elif line.startswith("g "):
            group = line.split()[1]
        elif line.startswith("f ") and group == "body":
            faces.append([int(t.split("/")[0]) - 1 for t in line.split()[1:]])
    return verts, faces


def centroid(verts, ids):
    """Cette méthode permet de donner le centre d'un groupe de sommets (une articulation MakeHuman)."""
    return tuple(sum(verts[i][k] for i in ids) / len(ids) for k in range(3))


def component(faces, seed):
    """Cette méthode permet de garder les faces reliées (par un sommet) à la face `seed`, lorsqu'un découpage par plan
    attrape aussi un bout du corps."""
    by_vert = {}
    for k, f in enumerate(faces):
        for i in f:
            by_vert.setdefault(i, []).append(k)
    seen, todo = {seed}, [seed]
    while todo:
        k = todo.pop()
        for i in faces[k]:
            for n in by_vert[i]:
                if n not in seen:
                    seen.add(n)
                    todo.append(n)
    return [faces[k] for k in sorted(seen)]


def main():
    """Cette méthode permet de télécharger la base, d'en extraire l'avant-bras et la main droite et d'écrire l'OBJ."""
    path = os.path.join(OUT, "hm08_arm_r.obj")
    if os.path.isfile(path) and os.path.getsize(path) > 1024 and "--force" not in sys.argv:
        print(f"déjà présent : {path} (--force pour refaire)")
        return
    obj = fetch(FILES["base.obj"]).decode("utf-8")
    skel = json.loads(fetch(FILES["default.mhskel"]).decode("utf-8"))
    if "CC0" not in obj[:2000] or "CC0" not in skel.get("license", "") + json.dumps(skel.get("copyright", "")):
        raise SystemExit("licence CC0 introuvable dans les fichiers téléchargés : extraction refusée")
    verts, faces = parse_obj(obj)
    joints = {}
    for b in BONES:
        for end in ("head", "tail"):
            ids = skel["joints"][skel["bones"][f"{b}.R"][end]]
            joints[f"{b}.{end}"] = centroid(verts, ids)
    el, wr = joints["lowerarm01.head"], joints["wrist.head"]
    axis = [wr[k] - el[k] for k in range(3)]
    cut = [el[k] + axis[k] * FOREARM_CUT for k in range(3)]

    def beyond(i):
        """Cette méthode permet de savoir si un sommet est au-delà du plan de coupe, côté main."""
        return sum((verts[i][k] - cut[k]) * axis[k] for k in range(3)) > 0

    keep = [f for f in faces if all(beyond(i) for i in f)]
    wrist_face = min(range(len(keep)), key=lambda k: sum(
        sum((verts[i][c] - wr[c]) ** 2 for c in range(3)) for i in keep[k]))
    keep = component(keep, wrist_face)
    used = sorted({i for f in keep for i in f})
    remap = {i: k + 1 for k, i in enumerate(used)}
    lines = [
        "# Avant-bras et main droite extraits du maillage de base hm08 de MakeHuman",
        "# (tools/blender/fetch_makehuman.py).",
        "# Licence : CC0 1.0 (asset MakeHuman publié en CC0 en septembre 2020 ; copyright avant la publication :",
        "# Data Collection AB, Joel Palmius, Jonas Hauquier). Source :",
        f"# https://github.com/makehumancommunity/makehuman/tree/{COMMIT}/makehuman/data/3dobjs/base.obj",
        "# Unités d'origine (décimètre). Articulations : default.mhskel (CC0), centres des sommets de chaque",
        "# articulation.",
    ]
    lines += [f"# joint {name} {x:.5f} {y:.5f} {z:.5f}" for name, (x, y, z) in joints.items()]
    lines += ["v %.5f %.5f %.5f" % verts[i] for i in used]
    lines += ["f " + " ".join(str(remap[i]) for i in f) for f in keep]
    os.makedirs(OUT, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    sources = {
        "hm08_arm_r.obj": {
            "source": "MakeHuman, maillage de base hm08 et squelette par défaut",
            "url": FILES["base.obj"],
            "skeleton": FILES["default.mhskel"],
            "commit": COMMIT,
            "license": "CC0 1.0",
            "licenseUrl": "https://creativecommons.org/publicdomain/zero/1.0/",
            "extract": f"avant-bras droit depuis {FOREARM_CUT} de sa longueur, main ; groupe `body` seulement",
            "vertices": len(used),
            "faces": len(keep),
        }
    }
    with open(os.path.join(OUT, "sources.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(sources, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"OK {path} : {len(used)} sommets, {len(keep)} faces, {len(joints)} articulations")


if __name__ == "__main__":
    main()
