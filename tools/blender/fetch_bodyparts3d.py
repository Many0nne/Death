"""Télécharge les os bruts de la main et de l'avant-bras droits de BodyParts3D (Life Science Integrated Database
Center, licence CC BY-SA 2.1 Japon), d'après le miroir https://github.com/Kevin-Mattheus-Moerman/BodyParts3D (commit
figé) : 29 os (l'humérus, FMA23130, s'ajoute à la main pour tools/blender/prepare_scan_bras.py).

Sans Blender : python -I tools/blender/fetch_bodyparts3d.py [<dossier>]   (défaut : tools/blender/.ref/bodyparts3d)

Ces STL sont la source de `docs/reference/bras/scan/bras-scan.glb` (#119, tools/blender/prepare_scan_bras.py), dont
les os sont livrés dans la pièce `Hands` de la Mort depuis #115 (itération 5), sous CC BY-SA 2.1 JP avec attribution
(CREDITS.md). Le dossier téléchargé est ignoré par git.
"""

import os
import sys
import urllib.request

COMMIT = "2c83c698788cff57f6317bddcf712e7acfbea7d8"
RAW = f"https://raw.githubusercontent.com/Kevin-Mattheus-Moerman/BodyParts3D/{COMMIT}/assets/BodyParts3D_data"
HEADERS = {"User-Agent": "dth-asset-fetch/1.0"}
DEFAULT = os.path.join("tools", "blender", ".ref", "bodyparts3d")
# identifiant FMA -> os (main droite)
PARTS = {
    "FMA23464": "right radius", "FMA23467": "right ulna",
    "FMA24435": "right scaphoid", "FMA24437": "right lunate", "FMA24439": "right triquetral",
    "FMA24441": "right pisiform", "FMA24443": "right trapezium", "FMA23725": "right trapezoid",
    "FMA24446": "right capitate", "FMA24448": "right hamate",
    "FMA24464": "right first metacarpal bone", "FMA24466": "right second metacarpal bone",
    "FMA24468": "right third metacarpal bone", "FMA24470": "right fourth metacarpal bone",
    "FMA24472": "right fifth metacarpal bone",
    "FMA24450": "proximal phalanx of right thumb", "FMA24451": "proximal phalanx of right index finger",
    "FMA24452": "proximal phalanx of right middle finger", "FMA24453": "proximal phalanx of right ring finger",
    "FMA24454": "proximal phalanx of right little finger",
    "FMA24455": "middle phalanx of right index finger", "FMA24456": "middle phalanx of right middle finger",
    "FMA24457": "middle phalanx of right ring finger", "FMA24458": "middle phalanx of right little finger",
    "FMA24459": "distal phalanx of right thumb", "FMA24460": "distal phalanx of right index finger",
    "FMA24461": "distal phalanx of right middle finger", "FMA24462": "distal phalanx of right ring finger",
    "FMA24463": "distal phalanx of right little finger",
}


def fetch(url):
    """Cette méthode permet de lire un fichier distant en entier (taille annoncée vérifiée)."""
    with urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS), timeout=60) as r:
        expected = int(r.headers.get("Content-Length") or 0)
        data = r.read()
    if expected and len(data) != expected:
        raise IOError(f"{url} : {len(data)} octets reçus sur {expected}")
    return data


def main():
    """Cette méthode permet de télécharger les os de la référence et sa licence dans le dossier demandé."""
    out = sys.argv[1] if len(sys.argv) > 1 else DEFAULT
    os.makedirs(out, exist_ok=True)
    licence = fetch(f"{RAW}/LICENSE_content").decode("utf-8")
    if "BY-SA" not in licence and "by-sa" not in licence:
        raise SystemExit("licence de BodyParts3D introuvable dans LICENSE_content : arrêt")
    with open(os.path.join(out, "LICENSE_content"), "w", encoding="utf-8") as f:
        f.write(licence)
    for fma, name in PARTS.items():
        path = os.path.join(out, f"{fma}.stl")
        if not os.path.isfile(path):
            with open(path, "wb") as f:
                f.write(fetch(f"{RAW}/stl/{fma}.stl"))
    with open(os.path.join(out, "parts.tsv"), "w", encoding="utf-8") as f:
        f.writelines(f"{fma}\t{name}\n" for fma, name in PARTS.items())
    print(f"{len(PARTS)} os de BodyParts3D (CC BY-SA 2.1 JP, commit {COMMIT[:7]}) dans {out}")


if __name__ == "__main__":
    main()
