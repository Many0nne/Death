// Interlignes articulaires du bras scanné (#119) : le scan ne sépare pas le cartilage, ses os se chevauchent aux
// articulations. Pour chaque articulation, de la racine vers les doigts, cherche le plus petit écartement de l'os le long
// de l'articulation (pas de 0,1 mm, au plus 3 mm) qui laisse au moins 0,1 mm entre l'os et ses voisins sur toute la
// plage de ses curseurs, puis réécrit le bloc « reglages » (OFFSETS) de docs/reference/bras-squelette.html.
//
//   node tools/bras-squelette/fit-joints.mjs [--dry]
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { loadModel } from "./export-glb.mjs";
import { minSigned, points, triGrid } from "./contacts.mjs";

const HTML = join(resolve(dirname(fileURLToPath(import.meta.url)), "../.."), "docs/reference/bras-squelette.html");
const TARGET = 0.1, MAX = 3;
const { mod, scan } = await loadModel();
const R = mod.RIG, L = R.L;
// Départ sans écart ni recalage : axe de prono-supination tel qu'ajusté sur le scan (preparation.json)
for (const k of Object.keys(mod.OFFSETS)) delete mod.OFFSETS[k];
const prep = JSON.parse(readFileSync(join(dirname(HTML), "bras/scan/preparation.json"), "utf8"));
Object.assign(L.pronosup, { p: prep.reperes.pronosup.p, q: prep.reperes.pronosup.q });
const ids = Object.keys(scan.bones);
const G = Object.fromEntries(ids.map((k) => [k, triGrid(scan.bones[k])]));
const S = Object.fromEntries(ids.map((k) => [k, points(scan.bones[k], 2)]));
/** Cette méthode permet de ne garder que les sommets d'un os à moins de `r` mm d'un point (la région articulaire). */
const nearPts = (k, c, r) => S[k].filter((p) => Math.hypot(p[0] - c[0], p[1] - c[1], p[2] - c[2]) < r);
const range = (a, b, s) => { const r = []; for (let v = a; v <= b + 1e-9; v += s) r.push(v); if (r[r.length - 1] !== b) r.push(b); return r; };
const PR = Object.fromEntries(mod.params().map((p) => [p.k, p]));
/** Cette méthode permet de donner les valeurs d'un curseur sur toute sa plage (bornes de la page), par pas `s`. */
const span = (k, s) => range(PR[k].min, PR[k].max, s);
/** Cette méthode permet de donner des poses où chaque curseur de `axes` varie seul, les autres à la pose du scan. */
const sweep = (axes) => [{}, ...Object.entries(axes).flatMap(([k, vs]) => vs.map((v) => ({ [k]: v })))];
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const norm = (a) => { const l = Math.hypot(...a); return a.map((v) => v / l); };
const centroid = (k) => { const p = S[k], c = [0, 0, 0]; for (const q of p) for (let r = 0; r < 3; r++) c[r] += q[r] / p.length; return c; };

/** Cette méthode permet de donner la plus petite distance signée entre des os mobiles et leurs voisins sur des poses. */
function worst(moving, against, poses, region) {
  let m = Infinity, at = null;
  for (const v of poses) {
    const T = mod.poseTransforms(v);
    for (const a of moving) for (const b of against) {
      const pa = region ? nearPts(a, region.c, region.r) : S[a], pb = region ? nearPts(b, region.c, region.r) : S[b];
      const d = Math.min(minSigned(mod, pa, T[a], G[b], T[b]), minSigned(mod, pb, T[b], G[a], T[a]));
      if (d < m) { m = d; at = { a, b, v }; }
    }
  }
  return { m, at };
}

// Direction latérale du radius : du pied sur l'axe de prono-supination vers le centre de la diaphyse radiale
const q = L.pronosup.q, p = L.pronosup.p, ax = norm(sub(p, q)), cr = centroid("radius");
const foot = ((t) => [q[0] + ax[0] * t, q[1] + ax[1] * t, q[2] + ax[2] * t])(sub(cr, q).reduce((s, v, i) => s + v * ax[i], 0));
const F = L.fingers;
const JOINTS = [
  // Coude : pas d'écart (l'incisure trochléaire embrasse la trochlée, toute translation l'y enfonce) ; la flexion
  // maximale est la butée osseuse de cet individu (FLEX_MAX dans la page)
  { id: "radius", dir: norm(sub(cr, foot)), moving: ["radius"], against: ["ulna"], poses: sweep({ prono: span("prono", 10) }) },
  { id: "hand", dir: norm(R.hy.map((v) => -v)), moving: ["scaphoid", "lunate", "triquetrum", "pisiform", "trapezium", "trapezoid", "capitate", "hamate"], against: ["radius", "ulna"],
    poses: sweep({ pFlex: span("pFlex", 10), pInc: span("pInc", 5), prono: span("prono", 20) }), region: { c: R.W, r: 35 } },
  { id: "mc1", dir: norm(F[1].dirs[0]), moving: ["mc1"], against: ["trapezium", "trapezoid", "scaphoid", "mc2"],
    poses: sweep({ opp: span("opp", 20), cmcAbd: span("cmcAbd", 10), cmcFlex: span("cmcFlex", 10) }), region: { c: F[1].cmc, r: 25 } },
  { id: "pp1", dir: norm(F[1].dirs[1]), moving: ["pp1"], against: ["mc1"], poses: sweep({ mcp1: span("mcp1", 10) }), region: { c: F[1].pivots[0], r: 16 } },
  { id: "dp1", dir: norm(F[1].dirs[2]), moving: ["dp1"], against: ["pp1"], poses: sweep({ ip1: span("ip1", 10) }), region: { c: F[1].pivots[1], r: 14 } },
];
for (const n of [2, 3, 4, 5]) {
  JOINTS.push(
    { id: "pp" + n, dir: norm(F[n].dirs[1]), moving: ["pp" + n], against: ["mc" + n], poses: sweep({ ["mcp" + n]: span("mcp" + n, 10), ["ecart" + n]: span("ecart" + n, 10) }), region: { c: F[n].pivots[0], r: 16 } },
    { id: "mp" + n, dir: norm(F[n].dirs[2]), moving: ["mp" + n], against: ["pp" + n], poses: sweep({ ["ipp" + n]: span("ipp" + n, 10) }), region: { c: F[n].pivots[1], r: 13 } },
    { id: "dp" + n, dir: norm(F[n].dirs[3]), moving: ["dp" + n], against: ["mp" + n], poses: sweep({ ["ipd" + n]: span("ipd" + n, 10) }), region: { c: F[n].pivots[2], r: 12 } },
  );
}

// Axe de prono-supination : les centres ajustés (tête radiale, tête ulnaire) sont recalés de ±3 mm au plus, dans le plan
// perpendiculaire à l'axe, pour maximiser le jeu radius-ulna sur toute la pronation (descente par coordonnées)
/** Cette méthode permet de recaler les centres de l'axe de prono-supination et de rendre les nouveaux centres. */
function fitPronosup() {
  const p0 = [...L.pronosup.p], q0 = [...L.pronosup.q], ax = norm(sub(p0, q0));
  const u = norm([ax[1], -ax[0], 0]), w = [ax[1] * u[2] - ax[2] * u[1], ax[2] * u[0] - ax[0] * u[2], ax[0] * u[1] - ax[1] * u[0]];
  mod.OFFSETS.radius = norm(sub(cr, foot)).map((v) => v * 1.0);
  const place = (x) => {
    L.pronosup.p = p0.map((c, i) => c + u[i] * x[0] + w[i] * x[1]);
    L.pronosup.q = q0.map((c, i) => c + u[i] * x[2] + w[i] * x[3]);
  };
  const score = (x) => { place(x); return worst(["radius"], ["ulna"], [-80, -40, 0, 20, 40, 50, 60, 70, 80].map((v) => ({ prono: v }))).m; };
  let x = [0, 0, 0, 0], best = score(x);
  for (const step of [1.5, 0.75, 0.4]) {
    for (let again = true; again; ) {
      again = false;
      for (let i = 0; i < 4; i++) for (const s of [-1, 1]) {
        const y = [...x];
        y[i] += s * step;
        if (Math.abs(y[i]) > 3) continue;
        const m = score(y);
        if (m > best + 0.02) { best = m; x = y; again = true; }
      }
    }
  }
  place(x);
  delete mod.OFFSETS.radius;
  console.log(`axe de prono-supination : centres recalés de [${x.map((v) => v.toFixed(2))}] mm, jeu radius-ulna ${best.toFixed(2)} mm (écart du radius de 1 mm)`);
  return { p: L.pronosup.p.map((c) => +c.toFixed(2)), q: L.pronosup.q.map((c) => +c.toFixed(2)) };
}
const pronosup = fitPronosup();
const out = {}, report = [];
for (const J of JOINTS) {
  const set = (d) => { mod.OFFSETS[J.id] = J.dir.map((v) => +(v * d).toFixed(3)); };
  const w0 = worst(J.moving, J.against, J.poses, J.region);
  let best = { d: 0, w: w0 };
  if (w0.m < TARGET) {
    // plus petit écartement suffisant, par dichotomie au dixième de millimètre (au plus MAX)
    set(MAX);
    const wMax = worst(J.moving, J.against, J.poses, J.region);
    best = wMax.m > w0.m ? { d: MAX, w: wMax } : { d: 0, w: w0 };
    if (wMax.m >= TARGET) {
      let lo = 0, hi = MAX;
      while (hi - lo > 0.1 + 1e-9) {
        const mid = Math.round(((lo + hi) / 2) * 10) / 10;
        set(mid);
        const w = worst(J.moving, J.against, J.poses, J.region);
        if (w.m >= TARGET) { hi = mid; best = { d: mid, w }; } else lo = mid;
      }
    }
    set(best.d);
  } else delete mod.OFFSETS[J.id];
  if (best.d > 0) out[J.id] = J.dir.map((v) => +(v * best.d).toFixed(3));
  report.push(`${J.id.padEnd(8)} chevauchement de départ ${w0.m.toFixed(2)} mm → écart ${best.d.toFixed(1)} mm, distance mini ${best.w.m.toFixed(2)} mm` +
    (best.w.m < TARGET ? ` (pire : ${best.w.at.a}/${best.w.at.b} ${JSON.stringify(best.w.at.v)})` : ""));
  console.log(report[report.length - 1]);
}
const block = "// <reglages>\nconst AXES = " + JSON.stringify({ pronosup }) + ";\nconst OFFSETS = " + JSON.stringify(out).replace(/\],"/g, '],\n  "').replace(/^\{"/, '{\n  "').replace(/\]\}$/, "],\n}") + ";\n// </reglages>";
if (process.argv.includes("--dry")) console.log(block);
else {
  const html = readFileSync(HTML, "utf8");
  writeFileSync(HTML, html.replace(/\/\/ <reglages>[\s\S]*?\/\/ <\/reglages>/, block));
  console.log("écarts écrits dans " + HTML);
}
