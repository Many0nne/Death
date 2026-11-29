// Prise « manche » du bras squelettique de référence (#119) : place le manche (Ø 35 mm) à 2 mm des têtes des
// métacarpiens, puis cherche par grille les angles de chaque doigt et du pouce qui l'enroulent (os à 1-4 mm du
// cylindre, aucun contact), et affiche le préréglage et les distances mesurées.
//
//   node tools/bras-squelette/fit-grip.mjs
import { readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const html = readFileSync(join(ROOT, "docs/reference/bras-squelette.html"), "utf8");
const src = html.match(/\/\/ <modele>([\s\S]*?)\/\/ <\/modele>/)[1];
const mod = await import("data:text/javascript;base64," + Buffer.from(src + "\nexport { buildArm, poseTransforms, rig, handleSdf, HANDLE, apply };").toString("base64"));
const bones = Object.fromEntries(mod.buildArm().map((b) => [b.id, b]));
const R = mod.rig();
const sdf = Object.fromEntries(R.defs.map((d) => [d.id, d.sdf]));

/** Cette méthode permet de garder un sommet sur k d'un os lorsqu'on évalue vite des milliers de poses. */
const sample = (id, k) => { const b = bones[id], out = []; for (let i = 0; i < b.pos.length; i += 3 * k) out.push([b.pos[i], b.pos[i + 1], b.pos[i + 2]]); return out; };
const S = {};
for (const id of Object.keys(bones)) S[id] = sample(id, 4);

/** Cette méthode permet de donner la plus petite distance au manche des sommets d'un os posé par T. */
function minCyl(id, T, cyl) {
  let m = Infinity;
  for (const p of S[id]) { const d = cyl(mod.apply(T, p)); if (d < m) m = d; }
  return m;
}

// 1-2. Pour plusieurs positions du manche le long de la main (y) et obliquités, le manche est approché à 3 mm des
// têtes des métacarpiens et des bases des phalanges proximales, puis chaque doigt II à V cherche (MCP, IPP, IPD) qui
// enroulent ses trois phalanges à ~2 mm du cylindre sans le toucher ; on garde la position la moins coûteuse.
const T0 = mod.poseTransforms({});
/** Cette méthode permet de placer le manche (y, obliquité) puis d'ajuster les quatre doigts autour de lui. */
function fitFingers(cy, tilt, dz) {
  mod.HANDLE.c[1] = cy;
  mod.HANDLE.d[1] = tilt;
  mod.HANDLE.d[2] = dz;
  let cyl = mod.handleSdf();
  const near0 = () => Math.min(...[2, 3, 4, 5].flatMap((n) => [minCyl("mc" + n, T0[`mc${n}`], cyl), minCyl("pp" + n, T0[`pp${n}`], cyl)]));
  for (let i = 0; i < 2; i++) { mod.HANDLE.c[2] += 3 - near0(); cyl = mod.handleSdf(); }
  const pose = {}, info = [];
  let total = 0;
  for (const n of [2, 3, 4, 5]) {
    let best = null;
    for (let mcp = 20; mcp <= 90; mcp += 5)
      for (let ipp = 20; ipp <= 110; ipp += 5)
        for (let ipd = 0; ipd <= 80; ipd += 5) {
          const T = mod.poseTransforms({ ["mcp" + n]: mcp, ["ipp" + n]: ipp, ["ipd" + n]: ipd });
          const d = ["pp", "mp", "dp"].map((k) => minCyl(k + n, T[k + n], cyl));
          const pen = Math.max(0, 1 - Math.min(...d)) * 100;
          const cost = pen + 0.5 * (d[0] - 2.5) ** 2 + (d[1] - 2) ** 2 + (d[2] - 2) ** 2 + 0.004 * Math.max(0, 45 - mcp) ** 2;
          if (!best || cost < best.cost) best = { cost, mcp, ipp, ipd, d };
        }
    Object.assign(pose, { ["mcp" + n]: best.mcp, ["ipp" + n]: best.ipp, ["ipd" + n]: best.ipd });
    info.push(`doigt ${n} : MCP ${best.mcp}°, IPP ${best.ipp}°, IPD ${best.ipd}° ; distance au manche P1 ${best.d[0].toFixed(2)}, P2 ${best.d[1].toFixed(2)}, P3 ${best.d[2].toFixed(2)} mm`);
    total += best.cost;
  }
  return { cy, tilt, dz, c: [...mod.HANDLE.c], pose, info, total, cyl };
}
let fit = null;
for (const cy of [-74, -78, -82]) for (const tilt of [0.45, 0.6, 0.75]) for (const dz of [0, 0.15, 0.3]) {
  const f = fitFingers(cy, tilt, dz);
  console.log(`manche y ${cy}, obliquité ${tilt}, pente palmaire ${dz} : coût ${f.total.toFixed(2)}`);
  if (!fit || f.total < fit.total) fit = f;
}
mod.HANDLE.c.splice(0, 3, ...fit.c);
mod.HANDLE.d[1] = fit.tilt;
mod.HANDLE.d[2] = fit.dz;
const cyl = fit.cyl, pose = fit.pose;
console.log(`manche retenu : centre [${fit.c.map((v) => v.toFixed(1))}], axe [${mod.HANDLE.d}]`);
fit.info.forEach((l) => console.log(l));

// 3. Pouce refermé sur le manche, sa phalange distale contre l'index ou le majeur (2 à 6 mm), sans contact
const Tf = mod.poseTransforms(pose);
const near = ["pp2", "mp2", "dp2", "pp3", "mp3", "dp3"];
/** Cette méthode permet de donner la plus petite distance signée des sommets d'un os du pouce aux doigts déjà posés
 * (champ de chaque doigt évalué dans son repère de repos). */
function minFingers(id, T) {
  let m = Infinity;
  for (const k of near) {
    const Tk = Tf[k], M = Tk.M, Mt = [M[0], M[3], M[6], M[1], M[4], M[7], M[2], M[5], M[8]];
    for (const p of S[id]) {
      const w = mod.apply(T, p), q = [w[0] - Tk.t[0], w[1] - Tk.t[1], w[2] - Tk.t[2]];
      const r = [Mt[0] * q[0] + Mt[1] * q[1] + Mt[2] * q[2], Mt[3] * q[0] + Mt[4] * q[1] + Mt[5] * q[2], Mt[6] * q[0] + Mt[7] * q[1] + Mt[8] * q[2]];
      const d = sdf[k](r);
      if (d < m) m = d;
    }
  }
  return m;
}
let best = null;
for (let opp = 0; opp <= 100; opp += 10)
  for (let cmcAbd = -10; cmcAbd <= 50; cmcAbd += 10)
    for (let cmcFlex = -20; cmcFlex <= 40; cmcFlex += 10)
      for (let mcp1 = 0; mcp1 <= 60; mcp1 += 10)
        for (let ip1 = 0; ip1 <= 80; ip1 += 10) {
          const v = { ...pose, opp, cmcAbd, cmcFlex, mcp1, ip1 };
          const T = mod.poseTransforms(v);
          const dc = ["mc1", "pp1", "dp1"].map((k) => minCyl(k, T[k], cyl));
          if (Math.min(...dc) < 1) continue;
          const cost0 = (dc[1] - 2) ** 2 + (dc[2] - 2) ** 2;
          if (best && cost0 > best.cost) continue;
          const df = minFingers("dp1", T[`dp1`]), dpp = minFingers("pp1", T.pp1);
          if (df < 1 || dpp < 1) continue;
          const cost = cost0 + 0.3 * Math.max(0, df - 4) ** 2;
          if (!best || cost < best.cost) best = { cost, v, dc, df };
        }
Object.assign(pose, { opp: best.v.opp, cmcAbd: best.v.cmcAbd, cmcFlex: best.v.cmcFlex, mcp1: best.v.mcp1, ip1: best.v.ip1 });
console.log(`pouce : opposition ${best.v.opp} %, abduction ${best.v.cmcAbd}°, flexion TM ${best.v.cmcFlex}°, MCP ${best.v.mcp1}°, IP ${best.v.ip1}° ; distance au manche P1 ${best.dc[1].toFixed(2)}, P2 ${best.dc[2].toFixed(2)} mm ; phalange distale – doigts ${best.df.toFixed(2)} mm`);
console.log("préréglage :", JSON.stringify(pose));
