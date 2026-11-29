// Poses du bras squelettique de référence (#119), sans navigateur : relit le bloc « modele » de
// docs/reference/bras-squelette.html (code sans Three.js) et les os scannés de docs/reference/bras/scan/bras-scan.glb,
// puis écrit un .glb par préréglage (os cuits en coordonnées monde, en mètres, un nœud par os ; la prise « manche »
// emporte le manche, nœud « manche »).
//
//   node tools/bras-squelette/export-glb.mjs <dossier>
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const HTML = join(ROOT, "docs/reference/bras-squelette.html");
const SCAN = join(ROOT, "docs/reference/bras/scan/bras-scan.glb");

/** Cette méthode permet de charger le modèle pur de la page et le scan, et de construire la chaîne articulaire. */
export async function loadModel() {
  const html = readFileSync(HTML, "utf8");
  const m = html.match(/\/\/ <modele>([\s\S]*?)\/\/ <\/modele>/);
  if (!m) throw new Error("bloc // <modele> introuvable dans " + HTML);
  const code = m[1] + "\nexport { parseGlb, setScan, poseTransforms, PRESETS, HANDLE, handleMesh, handleDist, handFrame, defaults, apply, mv, LABELS, MEANS, OFFSETS, offsetOf, RIG, params };\n";
  const mod = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
  const buf = readFileSync(SCAN);
  const scan = mod.parseGlb(buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength));
  mod.setScan(scan);
  return { mod, scan };
}

/** Cette méthode permet d'écrire un .glb (un maillage par os, sommets posés par la transformation T, en mètres). */
function writeGlb(path, bones, T, poseName, extras) {
  const chunks = [], views = [], accessors = [], meshes = [], nodes = [];
  let offset = 0;
  const push = (buf, target) => {
    const pad = (4 - (buf.byteLength % 4)) % 4;
    chunks.push(Buffer.from(buf.buffer, buf.byteOffset, buf.byteLength), Buffer.alloc(pad));
    views.push({ buffer: 0, byteOffset: offset, byteLength: buf.byteLength, target });
    offset += buf.byteLength + pad;
    return views.length - 1;
  };
  for (const b of bones) {
    const t = T[b.id], M = t.M, n = b.pos.length / 3;
    const P = new Float32Array(n * 3), N = new Float32Array(n * 3);
    const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    for (let i = 0; i < n; i++) {
      const x = b.pos[3 * i], y = b.pos[3 * i + 1], z = b.pos[3 * i + 2];
      const nx = b.nor[3 * i], ny = b.nor[3 * i + 1], nz = b.nor[3 * i + 2];
      for (let r = 0; r < 3; r++) {
        const v = (M[3 * r] * x + M[3 * r + 1] * y + M[3 * r + 2] * z + t.t[r]) / 1000;
        P[3 * i + r] = v;
        lo[r] = Math.min(lo[r], v);
        hi[r] = Math.max(hi[r], v);
        N[3 * i + r] = M[3 * r] * nx + M[3 * r + 1] * ny + M[3 * r + 2] * nz;
      }
    }
    const small = n < 65536;
    const I = small ? Uint16Array.from(b.idx) : b.idx;
    const vp = push(P, 34962), vn = push(N, 34962), vi = push(I, 34963);
    accessors.push({ bufferView: vp, componentType: 5126, count: n, type: "VEC3", min: lo, max: hi });
    accessors.push({ bufferView: vn, componentType: 5126, count: n, type: "VEC3" });
    accessors.push({ bufferView: vi, componentType: small ? 5123 : 5125, count: I.length, type: "SCALAR" });
    const a = accessors.length;
    meshes.push({ name: b.id, primitives: [{ attributes: { POSITION: a - 3, NORMAL: a - 2 }, indices: a - 1, material: b.id === "manche" ? 1 : 0 }] });
    nodes.push({ name: b.id, mesh: meshes.length - 1 });
  }
  const json = {
    asset: { version: "2.0", generator: "Death tools/bras-squelette/export-glb.mjs (os : BodyParts3D, CC BY-SA 2.1 JP)" },
    scene: 0,
    scenes: [{ name: "bras-squelette-" + poseName, nodes: nodes.map((_, i) => i), extras: { pose: poseName, ...extras } }],
    nodes, meshes, accessors, bufferViews: views,
    buffers: [{ byteLength: offset }],
    materials: [
      { name: "Os", pbrMetallicRoughness: { baseColorFactor: [0.89, 0.85, 0.77, 1], metallicFactor: 0, roughnessFactor: 0.88 } },
      { name: "Manche", pbrMetallicRoughness: { baseColorFactor: [0.54, 0.35, 0.17, 1], metallicFactor: 0, roughnessFactor: 0.6 } },
    ],
  };
  let js = Buffer.from(JSON.stringify(json), "utf8");
  js = Buffer.concat([js, Buffer.alloc((4 - (js.length % 4)) % 4, 0x20)]);
  const bin = Buffer.concat(chunks);
  const head = Buffer.alloc(12);
  head.writeUInt32LE(0x46546c67, 0);
  head.writeUInt32LE(2, 4);
  head.writeUInt32LE(12 + 8 + js.length + 8 + bin.length, 8);
  const ch = (l, type) => { const b = Buffer.alloc(8); b.writeUInt32LE(l, 0); b.writeUInt32LE(type, 4); return b; };
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, Buffer.concat([head, ch(js.length, 0x4e4f534a), js, ch(bin.length, 0x004e4942), bin]));
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const dir = resolve(process.argv[2] || "poses");
  const { mod, scan } = await loadModel();
  const bones = Object.entries(scan.bones).map(([id, b]) => ({ id, ...b }));
  /** Cette méthode permet de donner les axes de la main posée (x ulnaire, y proximal, z palmaire) en repère Blender. */
  const handAxes = (T) => {
    const H = mod.handFrame();
    return Object.fromEntries(["x", "y", "z"].map((k) => { const v = mod.mv(T.capitate.M, H[k]); return ["hand_" + k, [v[0], -v[2], v[1]]]; }));
  };
  for (const [k, p] of Object.entries(mod.PRESETS)) {
    const T = mod.poseTransforms(p.v);
    writeGlb(join(dir, `pose-${k}.glb`), k === "manche" ? [...bones, mod.handleMesh()] : bones, T, k, handAxes(T));
    console.log("écrit " + join(dir, `pose-${k}.glb`));
  }
}
