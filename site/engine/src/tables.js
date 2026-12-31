// Tables, on their way between the two compilers' ideas of them. The GPU has four numbers to a row, side by
// side; the JavaScript target keeps an array for each field. And a table that changes in place is
// { data, version }, which the stage sends to the GPU when its version is another.
import { compile } from '../vendor/cobgl/src/cobgl.js';

/** The fields of CAST's tables, by the JavaScript target's names. */
export const CAST_FIELDS = {
  'ACTOR-PLACES': ['PLACE_X', 'PLACE_Y', 'PLACE_Z', 'PLACE_SIZE'], 'ACTOR-TURNS': ['TURN_X', 'TURN_Y', 'TURN_Z', 'TURN_W'],
  'ACTOR-PAINTS': ['PAINT_R', 'PAINT_G', 'PAINT_B', 'PAINT_FLASH'], 'ACTOR-MORES': ['MORE_SHAPE', 'MORE_GLOW', 'MORE_AGE', 'MORE_OWN'],
  'ACTOR-FORMS': ['FORM_X', 'FORM_Y', 'FORM_Z', 'FORM_CLEAR'],
};
export const SHAPE_FIELDS = { 'SHAPE-CORNERS': ['CORNER_X', 'CORNER_Y', 'CORNER_Z', 'CORNER_PAINT'], 'SHAPE-RANGES': ['RANGE_FIRST', 'RANGE_COUNT', 'RANGE_RADIUS', 'RANGE_SPARE'] };

/** A program compiled for the CPU: { L, RUN }. */
export const run = (source, books, file) => new Function(compile(source, { target: 'js', books, file }).code)();

/** The numbers of a table, given as an array or as { data, version }. */
export const numbers = t => t?.data ?? t;

/** Take the first `rows` of a table apart, into L's arrays for its fields. */
export function unweave(L, names, table, rows = Infinity) {
  names.forEach((name, f) => { const a = L[name], n = Math.min(a.length, Math.floor(table.length / 4), rows); for (let i = 0; i < n; i++) a[i] = table[i * 4 + f]; });
}
/** And put them together again. */
export function weave4(table, L, names, rows = Infinity) {
  names.forEach((name, f) => { const a = L[name], n = Math.min(a.length, Math.floor(table.length / 4), rows); for (let i = 0; i < n; i++) table[i * 4 + f] = a[i]; });
}

/** Bring L's copies of CAST's tables up to date. One given as { data, version } is only read when its version is another. */
export function sync(L, seen, now, names = Object.keys(CAST_FIELDS), rows = Infinity) {
  for (const name of names) {
    const t = now[name];
    if (!t) continue;
    if (t.version !== undefined && seen[name] === t.version && seen.rows >= rows) continue;
    unweave(L, CAST_FIELDS[name], numbers(t), rows); seen[name] = t.version;
  }
  seen.rows = Math.max(seen.rows ?? 0, rows === Infinity ? 0 : rows);
}
