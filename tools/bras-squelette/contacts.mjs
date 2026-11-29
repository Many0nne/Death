// Distance signée entre os scannés (#119) : point le plus proche sur les triangles d'un os (grille de 3 mm), signe par
// vote de parité sur trois rayons ; négatif = le point est dans l'os. Sert à fit-joints.mjs et aux contrôles de contact.

const CELL = 3;

/** Cette méthode permet de ranger les triangles d'un os (sommets en mm) dans une grille de cellules de 3 mm, avec
 * leurs normales, pour retrouver vite les plus proches d'un point. */
export function triGrid(bone) {
  const P = bone.pos, I = bone.idx, grid = new Map(), tris = [];
  for (let t = 0; t < I.length; t += 3) {
    const a = [P[3 * I[t]], P[3 * I[t] + 1], P[3 * I[t] + 2]];
    const b = [P[3 * I[t + 1]], P[3 * I[t + 1] + 1], P[3 * I[t + 1] + 2]];
    const c = [P[3 * I[t + 2]], P[3 * I[t + 2] + 1], P[3 * I[t + 2] + 2]];
    const u = [b[0] - a[0], b[1] - a[1], b[2] - a[2]], v = [c[0] - a[0], c[1] - a[1], c[2] - a[2]];
    const n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]], nl = Math.hypot(...n) || 1;
    const k = tris.length;
    tris.push({ a, b, c, n: n.map((x) => x / nl) });
    const lo = [0, 1, 2].map((r) => Math.floor(Math.min(a[r], b[r], c[r]) / CELL)), hi = [0, 1, 2].map((r) => Math.floor(Math.max(a[r], b[r], c[r]) / CELL));
    for (let x = lo[0]; x <= hi[0]; x++) for (let y = lo[1]; y <= hi[1]; y++) for (let z = lo[2]; z <= hi[2]; z++) {
      const key = x + "," + y + "," + z;
      (grid.get(key) || grid.set(key, []).get(key)).push(k);
    }
  }
  let hi = [-Infinity, -Infinity, -Infinity];
  for (let i = 0; i < P.length; i += 3) for (let r = 0; r < 3; r++) hi[r] = Math.max(hi[r], P[i + r]);
  return { grid, tris, hi: hi.map((v) => Math.floor(v / CELL)) };
}

/** Cette méthode permet de compter les triangles traversés par un rayon parallèle à un axe (parité : impair = dedans). */
function rayHits(g, p, axis) {
  const c = p.map((v) => Math.floor(v / CELL)), seen = new Set();
  let hits = 0;
  for (let k = c[axis]; k <= g.hi[axis]; k++) {
    const cell = [...c];
    cell[axis] = k;
    const l = g.grid.get(cell.join(","));
    if (!l) continue;
    for (const id of l) {
      if (seen.has(id)) continue;
      seen.add(id);
      const t = g.tris[id], u = (axis + 1) % 3, w = (axis + 2) % 3;
      // projection sur le plan (u, w) : le point est-il dans le triangle projeté ?
      const x = p[u], y = p[w], ax = t.a[u], ay = t.a[w], bx = t.b[u], by = t.b[w], cx = t.c[u], cy = t.c[w];
      const d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy);
      if (Math.abs(d) < 1e-12) continue;
      const l1 = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / d, l2 = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / d, l3 = 1 - l1 - l2;
      if (l1 < 0 || l2 < 0 || l3 < 0) continue;
      const h = l1 * t.a[axis] + l2 * t.b[axis] + l3 * t.c[axis];
      if (h > p[axis]) hits++;
    }
  }
  return hits;
}
/** Cette méthode permet de dire si un point est dans un os : vote de parité sur trois rayons parallèles aux axes. */
export function inside(g, p) {
  const q = [p[0] + 1.3e-4, p[1] + 2.1e-4, p[2] + 0.7e-4];
  return (rayHits(g, q, 0) % 2) + (rayHits(g, q, 1) % 2) + (rayHits(g, q, 2) % 2) >= 2;
}

/** Cette méthode permet de donner le point le plus proche d'un triangle (méthode d'Ericson). */
function closest(p, a, b, c) {
  const ab = [b[0] - a[0], b[1] - a[1], b[2] - a[2]], ac = [c[0] - a[0], c[1] - a[1], c[2] - a[2]], ap = [p[0] - a[0], p[1] - a[1], p[2] - a[2]];
  const dt = (x, y) => x[0] * y[0] + x[1] * y[1] + x[2] * y[2];
  const at = (s, x, w) => [s[0] + x[0] * w, s[1] + x[1] * w, s[2] + x[2] * w];
  const d1 = dt(ab, ap), d2 = dt(ac, ap);
  if (d1 <= 0 && d2 <= 0) return a;
  const bp = [p[0] - b[0], p[1] - b[1], p[2] - b[2]], d3 = dt(ab, bp), d4 = dt(ac, bp);
  if (d3 >= 0 && d4 <= d3) return b;
  const vc = d1 * d4 - d3 * d2;
  if (vc <= 0 && d1 >= 0 && d3 <= 0) return at(a, ab, d1 / (d1 - d3));
  const cp = [p[0] - c[0], p[1] - c[1], p[2] - c[2]], d5 = dt(ab, cp), d6 = dt(ac, cp);
  if (d6 >= 0 && d5 <= d6) return c;
  const vb = d5 * d2 - d1 * d6;
  if (vb <= 0 && d2 >= 0 && d6 <= 0) return at(a, ac, d2 / (d2 - d6));
  const va = d3 * d6 - d5 * d4;
  if (va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0) {
    const w = (d4 - d3) / (d4 - d3 + (d5 - d6));
    return [b[0] + (c[0] - b[0]) * w, b[1] + (c[1] - b[1]) * w, b[2] + (c[2] - b[2]) * w];
  }
  const den = 1 / (va + vb + vc), v = vb * den, w = vc * den;
  return [a[0] + ab[0] * v + ac[0] * w, a[1] + ab[1] * v + ac[1] * w, a[2] + ab[2] * v + ac[2] * w];
}

/** Cette méthode permet de donner la distance signée d'un point à un os (grille de triangles), cherchée jusqu'à `reach`
 * mm ; Infinity si rien n'est assez proche. */
export function signedDist(g, p, reach = 6, near = 4) {
  const r = Math.ceil(reach / CELL), c = p.map((v) => Math.floor(v / CELL));
  let best = Infinity;
  const seen = new Set();
  for (let x = -r; x <= r; x++) for (let y = -r; y <= r; y++) for (let z = -r; z <= r; z++) {
    const l = g.grid.get(c[0] + x + "," + (c[1] + y) + "," + (c[2] + z));
    if (!l) continue;
    for (const k of l) {
      if (seen.has(k)) continue;
      seen.add(k);
      const t = g.tris[k], q = closest(p, t.a, t.b, t.c), d = Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]);
      if (d < best) best = d;
    }
  }
  if (best === Infinity) return Infinity;
  if (best > near) return best; // chevauchements de quelques millimètres au plus : un point plus loin est dehors
  return inside(g, p) ? -best : best;
}

/** Cette méthode permet de donner la plus petite distance signée des sommets d'un os A (posé par Ta) à un os B (posé
 * par Tb, grille gB en position de repos) : les sommets de A sont ramenés dans le repère de repos de B. */
export function minSigned(mod, ptsA, Ta, gB, Tb, reach = 6) {
  const M = Tb.M, Mt = [M[0], M[3], M[6], M[1], M[4], M[7], M[2], M[5], M[8]];
  let m = Infinity;
  for (const p0 of ptsA) {
    const w = mod.apply(Ta, p0), q = [w[0] - Tb.t[0], w[1] - Tb.t[1], w[2] - Tb.t[2]];
    const r = [Mt[0] * q[0] + Mt[1] * q[1] + Mt[2] * q[2], Mt[3] * q[0] + Mt[4] * q[1] + Mt[5] * q[2], Mt[6] * q[0] + Mt[7] * q[1] + Mt[8] * q[2]];
    const d = signedDist(gB, r, reach);
    if (d < m) m = d;
  }
  return m;
}

/** Cette méthode permet de garder un sommet sur k d'un os (points de test). */
export function points(bone, k = 1) {
  const out = [];
  for (let i = 0; i < bone.pos.length; i += 3 * k) out.push([bone.pos[i], bone.pos[i + 1], bone.pos[i + 2]]);
  return out;
}
