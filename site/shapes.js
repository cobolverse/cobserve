// SPDX-License-Identifier: MIT
// cob3d system demo meshes. See engine/NOTICE.txt.
/** A ball of radius 1 round its middle, every face anticlockwise from outside. */
export function ball(paint, across = 32, down = 18) {
  const p = (i, j) => { const a = i / across * Math.PI * 2, b = j / down * Math.PI; return [Math.sin(b) * Math.sin(a), Math.cos(b), Math.sin(b) * Math.cos(a)]; }, out = [];
  for (let j = 0; j < down; j++) for (let i = 0; i < across; i++) {
    const [a, b, c, d] = [p(i, j), p(i, j + 1), p(i + 1, j + 1), p(i + 1, j)];
    if (j < down - 1) out.push([a, b, c, paint, 1]);
    if (j > 0) out.push([a, c, d, paint, 1]);
  }
  return out;
}
/** A flat ring, both its sides. */
export function ring(inner, outer, paint, across = 64) {
  const p = (i, r) => { const a = i / across * Math.PI * 2; return [Math.sin(a) * r, 0, Math.cos(a) * r]; }, out = [];
  for (let i = 0; i < across; i++) {
    const [a, b, c, d] = [p(i, inner), p(i, outer), p(i + 1, outer), p(i + 1, inner)];
    out.push([a, b, c, paint, 1], [a, c, d, paint, 1], [a, c, b, paint, 1], [a, d, c, paint, 1]);
  }
  return out;
}
/** A ship, its nose along +z. */
export function ship(paint = 1) {
  const nose = [0, 0, 1.6], top = [0, 0.42, -0.9], low = [0, -0.2, -0.9], left = [-1, 0, -1.1], right = [1, 0, -1.1];
  return [[nose, right, top], [nose, top, left], [nose, low, right], [nose, left, low], [top, right, low], [top, low, left]].map(t => [...t, paint, 1]);
}

