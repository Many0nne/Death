// Prise « manche » du bras squelettique de référence (#119, os scannés) : place le manche (Ø 35 mm) à 3 mm des têtes
// des métacarpiens et des bases des phalanges proximales, cherche par grille les angles de chaque doigt qui l'enroulent
// (phalanges à ~2 mm du cylindre, sans le toucher), puis ceux du pouce refermé par-dessus, contre l'index ou le majeur.
// Affiche le manche (HANDLE) et le préréglage à reporter dans docs/reference/bras-squelette.html.
//
//   node tools/bras-squelette/fit-grip.mjs
import { loadModel } from "./export-glb.mjs";

const { mod, scan } = await loadModel();
/** Cette méthode permet de garder un sommet sur k d'un os lorsqu'on évalue vite des milliers de poses. */
const sample = (id, k) => { const b = scan.bones[id], out = []; for (let i = 0; i < b.pos.length; i += 3 * k) out.push([b.pos[i], b.pos[i + 1], b.pos[i + 2]]); return out; };
const S = Object.fromEntries(Object.keys(scan.bones).map((id) => [id, sample(id, 3)]));
/** Cette méthode permet de donner la plus petite distance signée au manche des sommets d'un os posé par T. */
const minCyl = (id, T) => { let m = Infinity; for (const p of S[id]) { const d = mod.handleDist(mod.apply(T, p)); if (d < m) m = d; } return m; };
const T0 = mod.poseTransforms({});

/** Cette méthode permet de placer le manche (y, obliquité, pente palmaire) puis d'ajuster les quatre doigts autour. */
function fitFingers(cy, tilt, dz) {
  Object.assign(mod.HANDLE, { c: [mod.HANDLE.c[0], cy, 30], d: [1, tilt, dz] });
  const near0 = () => Math.min(...[2, 3, 4, 5].flatMap((n) => [minCyl("mc" + n, T0[`mc${n}`]), minCyl("pp" + n, T0[`pp${n}`])]));
  for (let i = 0; i < 3; i++) mod.HANDLE.c[2] += 3 - near0();
  const pose = {}, info = [];
  let total = 0;
  for (const n of [2, 3, 4, 5]) {
    let best = null;
    for (let mcp = 20; mcp <= 95; mcp += 5)
      for (let ipp = 20; ipp <= 110; ipp += 5)
        for (let ipd = 0; ipd <= 85; ipd += 5) {
          const T = mod.poseTransforms({ ["mcp" + n]: mcp, ["ipp" + n]: ipp, ["ipd" + n]: ipd });
          const d = ["pp", "mp", "dp"].map((k) => minCyl(k + n, T[k + n]));
          const pen = Math.max(0, 1 - Math.min(...d)) * 100;
          const cost = pen + 0.5 * (d[0] - 2.5) ** 2 + (d[1] - 2) ** 2 + (d[2] - 2) ** 2 + 0.004 * Math.max(0, 45 - mcp) ** 2;
          if (!best || cost < best.cost) best = { cost, mcp, ipp, ipd, d };
        }
    Object.assign(pose, { ["mcp" + n]: best.mcp, ["ipp" + n]: best.ipp, ["ipd" + n]: best.ipd });
    info.push(`doigt ${n} : MCP ${best.mcp}°, IPP ${best.ipp}°, IPD ${best.ipd}° ; distance au manche P1 ${best.d[0].toFixed(2)}, P2 ${best.d[1].toFixed(2)}, P3 ${best.d[2].toFixed(2)} mm`);
    total += best.cost;
  }
  return { c: [...mod.HANDLE.c], d: [...mod.HANDLE.d], pose, info, total };
}
let fit = null;
for (const cy of [-66, -72, -78, -84]) for (const tilt of [0.3, 0.45, 0.6]) for (const dz of [0, 0.15]) {
  const f = fitFingers(cy, tilt, dz);
  console.log(`manche y ${cy}, obliquité ${tilt}, pente palmaire ${dz} : coût ${f.total.toFixed(2)}`);
  if (!fit || f.total < fit.total) fit = f;
}
Object.assign(mod.HANDLE, { c: fit.c, d: fit.d });
const pose = fit.pose;
console.log(`manche retenu : c [${fit.c.map((v) => v.toFixed(1))}], d [${fit.d}]`);
fit.info.forEach((l) => console.log(l));

// Pouce : grille sur opposition, trapézo-métacarpienne, MCP et IP ; phalanges à 1-4 mm du manche, phalange distale à
// 1-5 mm de l'index ou du majeur, sans contact (distance signée par la normale du sommet le plus proche)
const Tf = mod.poseTransforms(pose);
const grid = new Map();
for (const k of ["pp2", "mp2", "dp2", "pp3", "mp3", "dp3"]) {
  const b = scan.bones[k], t = Tf[k];
  for (let i = 0; i < b.pos.length; i += 6) {
    const p = mod.apply(t, [b.pos[i], b.pos[i + 1], b.pos[i + 2]]), n = mod.mv(t.M, [b.nor[i], b.nor[i + 1], b.nor[i + 2]]);
    const key = p.map((v) => Math.floor(v / 4)).join();
    (grid.get(key) || grid.set(key, []).get(key)).push([p, n]);
  }
}
/** Cette méthode permet de donner la distance signée des sommets d'un os du pouce posé aux doigts II et III. */
function minFingers(id, T) {
  let m = Infinity;
  for (const p0 of S[id]) {
    const p = mod.apply(T, p0), c = p.map((v) => Math.floor(v / 4));
    for (let dx = -1; dx <= 1; dx++) for (let dy = -1; dy <= 1; dy++) for (let dz = -1; dz <= 1; dz++) {
      for (const [q, n] of grid.get([c[0] + dx, c[1] + dy, c[2] + dz].join()) || []) {
        const v = [p[0] - q[0], p[1] - q[1], p[2] - q[2]], d = Math.hypot(...v);
        const s = v[0] * n[0] + v[1] * n[1] + v[2] * n[2] < 0 ? -d : d;
        if (s < m) m = s;
      }
    }
  }
  return m;
}
let best = null;
for (let opp = 0; opp <= 100; opp += 10)
  for (let cmcAbd = -20; cmcAbd <= 50; cmcAbd += 10)
    for (let cmcFlex = -30; cmcFlex <= 40; cmcFlex += 10)
      for (let mcp1 = 0; mcp1 <= 70; mcp1 += 10)
        for (let ip1 = 0; ip1 <= 80; ip1 += 10) {
          const v = { ...pose, opp, cmcAbd, cmcFlex, mcp1, ip1 };
          const T = mod.poseTransforms(v);
          const dc = ["mc1", "pp1", "dp1"].map((k) => minCyl(k, T[k]));
          if (Math.min(...dc) < 1) continue;
          const cost0 = (dc[1] - 2) ** 2 + (dc[2] - 2.5) ** 2;
          if (best && cost0 > best.cost) continue;
          const df = minFingers("dp1", T.dp1), dpp = minFingers("pp1", T.pp1);
          if (df < 1 || dpp < 1) continue;
          const cost = cost0 + 0.3 * Math.max(0, df - 5) ** 2;
          if (!best || cost < best.cost) best = { cost, v, dc, df };
        }
if (!best) throw new Error("aucune position du pouce sans contact");
Object.assign(pose, { opp: best.v.opp, cmcAbd: best.v.cmcAbd, cmcFlex: best.v.cmcFlex, mcp1: best.v.mcp1, ip1: best.v.ip1 });
console.log(`pouce : opposition ${best.v.opp} %, abduction ${best.v.cmcAbd}°, flexion TM ${best.v.cmcFlex}°, MCP ${best.v.mcp1}°, IP ${best.v.ip1}° ; distance au manche P1 ${best.dc[1].toFixed(2)}, P2 ${best.dc[2].toFixed(2)} mm ; phalange distale – index/majeur ${best.df.toFixed(2)} mm`);
console.log("HANDLE :", JSON.stringify({ r: 17.5, len: 150, c: fit.c.map((v) => +v.toFixed(1)), d: fit.d }));
console.log("préréglage :", JSON.stringify(pose));
