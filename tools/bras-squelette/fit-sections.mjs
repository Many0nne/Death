// Ajuste les sections des diaphyses (humérus, ulna, radius) du bras squelettique de référence (#119) sur le scan
// BodyParts3D aligné : à chaque niveau, série de Fourier d'ordre 3 du rayon autour du centre de la coupe, puis réécrit le
// bloc « sections » de docs/reference/bras-squelette.html.
//
//   blender -b --factory-startup --python tools/blender/compare_bras.py -- --bp3d <stl> --poses <glb> --no-render \
//           --skip-poses --dump <dossier>       # scans alignés, en mm, repère du modèle
//   node tools/bras-squelette/fit-sections.mjs <dossier> [--dry]
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const HTML = join(ROOT, "docs/reference/bras-squelette.html");
const LEVELS = 18;

const clamp = (x, a, b) => (x < a ? a : x > b ? b : x);

/** Cette méthode permet de résoudre un petit système linéaire (pivot de Gauss) lorsqu'on ajuste les moindres carrés. */
function solve(A, b) {
  const n = b.length, M = A.map((r, i) => [...r, b[i]]);
  for (let c = 0; c < n; c++) {
    let p = c;
    for (let r = c + 1; r < n; r++) if (Math.abs(M[r][c]) > Math.abs(M[p][c])) p = r;
    [M[c], M[p]] = [M[p], M[c]];
    for (let r = 0; r < n; r++) {
      if (r === c) continue;
      const f = M[r][c] / M[c][c];
      for (let k = c; k <= n; k++) M[r][k] -= f * M[c][k];
    }
  }
  return M.map((r, i) => r[n] / r[i]);
}

/** Cette méthode permet d'ajuster le rayon d'une coupe (points u, v) par une série de Fourier d'ordre 3, en recentrant la
 * coupe tant que le premier harmonique n'est pas nul ; rend [a0, a2, b2, a3, b3, cu, cv]. */
function fitRing(pts) {
  let cu = pts.reduce((s, p) => s + p[0], 0) / pts.length, cv = pts.reduce((s, p) => s + p[1], 0) / pts.length, c = null;
  for (let it = 0; it < 6; it++) {
    const A = Array.from({ length: 7 }, () => Array(7).fill(0)), b = Array(7).fill(0);
    for (const [u, v] of pts) {
      const th = Math.atan2(v - cv, u - cu), r = Math.hypot(u - cu, v - cv);
      const f = [1, Math.cos(th), Math.sin(th), Math.cos(2 * th), Math.sin(2 * th), Math.cos(3 * th), Math.sin(3 * th)];
      for (let i = 0; i < 7; i++) { b[i] += f[i] * r; for (let j = 0; j < 7; j++) A[i][j] += f[i] * f[j]; }
    }
    c = solve(A, b);
    cu += clamp(c[1], -3, 3);
    cv += clamp(c[2], -3, 3);
  }
  return [c[0], c[3], c[4], c[5], c[6], cu, cv];
}

const dir = resolve(process.argv[2]);
const html = readFileSync(HTML, "utf8");
const m = html.match(/\/\/ <modele>([\s\S]*?)\/\/ <\/modele>/);
const mod = await import("data:text/javascript;base64," + Buffer.from(m[1] + "\nexport { rig, SHAFTS };").toString("base64"));
mod.rig();
const out = {};
for (const id of ["humerus", "ulna", "radius"]) {
  const S = mod.SHAFTS[id];
  const pts = JSON.parse(readFileSync(join(dir, `scan-${id}.json`), "utf8")).map((p) => {
    const d = [p[0] - S.a[0], p[1] - S.a[1], p[2] - S.a[2]];
    const dt = (w) => d[0] * w[0] + d[1] * w[1] + d[2] * w[2];
    return [dt(S.n) / S.L, dt(S.x), dt(S.z)];
  });
  const band = Math.max(3, 0.035 * S.L) / S.L;
  out[id] = [];
  for (let i = 0; i < LEVELS; i++) {
    const t = i / (LEVELS - 1);
    const ring = pts.filter((q) => Math.abs(q[0] - t) < band).map((q) => [q[1], q[2]]);
    if (ring.length < 12) continue;
    const f = fitRing(ring);
    if (!f.every(Number.isFinite) || f[0] < 2 || f[0] > 40) continue;
    out[id].push([+t.toFixed(3), ...f.map((v) => +v.toFixed(2))]);
  }
  // Coupe aberrante (scan trop clairsemé) : harmoniques démesurées ou centre qui saute par rapport à ses voisines
  out[id] = out[id].filter((r, i, all) => {
    if (Math.max(...r.slice(2, 6).map(Math.abs)) > 0.65 * r[1]) return false;
    const nb = [all[i - 1], all[i + 1]].filter(Boolean);
    const cu = nb.reduce((s, q) => s + q[6], 0) / nb.length, cv = nb.reduce((s, q) => s + q[7], 0) / nb.length;
    return Math.hypot(r[6] - cu, r[7] - cv) < 4;
  });
  console.log(`${id} : ${out[id].length} sections`);
}
const block = "// <sections>\nconst SECS = " + JSON.stringify(out).replace(/\],\[/g, "],\n  [").replace(/":\[\[/g, '": [\n  [') + ";\n// </sections>";
if (process.argv.includes("--dry")) console.log(block);
else {
  writeFileSync(HTML, html.replace(/\/\/ <sections>[\s\S]*?\/\/ <\/sections>/, block));
  console.log("sections écrites dans " + HTML);
}
