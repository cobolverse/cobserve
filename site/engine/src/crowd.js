// A crowd: thousands of actors that are rows of a table, which the page or a COBOL program fills, and which stays
// on the GPU until it changes. A cast is put on the stage anew each frame; a crowd stands there.
//
//   const crowd = createCrowd({ 1: box }, { room: 20000, shape: 1 });
//   const layout = crowd.program(source, { file: 'LAYOUT.cob' });     // COPYs CAST, and writes its rows
//   layout({ 'SHELF-COUNT': 12 });                                    // sets crowd.count from ACTOR-TOTAL
//   engine.build(crowd.passes(engine.sources));
//   crowd.paints[n * 4 + 3] = 1; crowd.touch('paints');               // row n flashes
//   engine.pick(crowd, x, y)?.row
//
// It is drawn by CRAFT, as the cast is, so any material for the one is a material for the other.
import { ROW, shapeTables, shapesBook, castBook, noShadows, createOrder, clearPass } from './fx.js';
import { compile } from '../vendor/cobgl/src/cobgl.js';
import { CAST_FIELDS, SHAPE_FIELDS, sync, weave4 } from './tables.js';

const TABLES = { places: 'ACTOR-PLACES', turns: 'ACTOR-TURNS', paints: 'ACTOR-PAINTS', mores: 'ACTOR-MORES', forms: 'ACTOR-FORMS' };

/** `shapes` as createCast has them. `room` is the most rows there can be. `shape` is every row's, or 0 if each has its own
 *  (MORE-SHAPE). `forms`: rows can be stretched and seen through. `caster`: they cast shadows. */
export function createCrowd(shapes, { room, shape = 0, name = 'CROWD', forms = false, caster = false } = {}) {
  if (!(room > 0)) throw new Error('A crowd needs its room: the most rows it can have.');
  const shapesOf = shapeTables(shapes), rows = Math.ceil(room / ROW), size = rows * ROW * 4;
  if (shape && !shapesOf.info[shape]) throw new Error(`There is no shape ${shape}.`);
  const most = shape ? shapesOf.info[shape].count : Math.max(1, ...Object.values(shapesOf.info).map(i => i.count));
  const kinds = Object.keys(TABLES).filter(k => forms || k !== 'forms');
  const tables = Object.fromEntries(kinds.map(k => [k, { data: new Float32Array(size), version: 0 }]));
  const held = { 'SHAPE-CORNERS': shapesOf.corners, 'SHAPE-FACES': shapesOf.faces, 'SHAPE-RANGES': shapesOf.ranges };
  const books = { SHAPES: shapesBook(shapesOf.rows, shapesOf.kinds), CAST: castBook(rows, forms) };
  let count = 0, sorter = null;
  // A row is whole until something says otherwise: not turned, white, of the crowd's shape, not stretched, not clear.
  for (let i = 0; i < size; i += 4) {
    tables.turns.data[i + 3] = 1; tables.mores.data[i] = shape;
    tables.paints.data.fill(1, i, i + 3); if (forms) tables.forms.data.fill(1, i, i + 3);
  }
  const values = Object.fromEntries(kinds.map(k => [TABLES[k], tables[k]]));
  const crowd = {
    name, rows, tables: shapesOf,
    /** The tables, four numbers to a row, as CAST has them: places (x, y, z, size), turns (a quaternion), paints (r, g, b,
     *  flash), mores (shape, glow, age, own) and forms (stretched x, y, z, clear). Change them, then touch() them. */
    get places() { return tables.places.data; }, get turns() { return tables.turns.data; }, get paints() { return tables.paints.data; },
    get mores() { return tables.mores.data; }, get forms() { return tables.forms?.data ?? null; },
    /** How many rows there are now. Those after it aren't drawn or picked. */
    get count() { return count; },
    set count(n) { if (!(n >= 0 && n <= rows * ROW)) throw new Error(`This crowd has room for ${rows * ROW} rows, not ${n}.`); count = Math.floor(n); },
    get room() { return count; }, get most() { return rows * ROW; },
    /** Say that tables have changed, by name, or all of them. They go to the GPU before the next frame, and only then. */
    touch(...names) {
      for (const n of names.length ? names : kinds) { if (!tables[n]) throw new Error(n === 'forms' ? 'This crowd was made without { forms: true }.' : `A crowd has no table called ${n}.`); tables[n].version++; }
    },
    /** One row, for a page that would rather not count in fours. What is left out stays as it is. */
    set(n, { at, size: s, turn, tint, flash, shape: k, glow, age, own, stretch, clear } = {}) {
      const i = n * 4, put = (kind, list) => { let any = false; list.forEach((v, c) => { if (v !== undefined) { tables[kind].data[i + c] = v; any = true; } }); if (any) tables[kind].version++; };
      if (!(n >= 0 && n < rows * ROW)) throw new Error(`There is no row ${n} in a crowd with room for ${rows * ROW}.`);
      if (!forms && (stretch || clear !== undefined)) throw new Error('This crowd can\'t be stretched or seen through. Make it with { forms: true }.');
      put('places', [...(at ?? [,,,]), s]); put('turns', turn ?? []); put('paints', [...(tint ?? [,,,]), flash]); put('mores', [k, glow, age, own]);
      if (forms) put('forms', [...(stretch ?? [,,,]), clear]);
      if (n >= count) count = n + 1;
    },
    /** A COBOL program that writes the crowd's rows, on the CPU. It COPYs CAST, and any of the page's `books`. Returns a function:
     *  call it with values for its LINKAGE SECTION by COBOL name, and it runs, and the tables it names are the crowd's. `writes`
     *  is the ones it changes (all of those in its PROCEDURE DIVISION USING, unless it says). ACTOR-TOTAL is the crowd's count. */
    program(source, { file = 'PROGRAM', books: more = {}, writes = null } = {}) {
      const made = compile(source, { target: 'js', books: { ...books, ...more }, file }), { L, RUN } = new Function(made.code)(), seen = {};
      const using = /PROCEDURE\s+DIVISION\s+USING\s+([^.]*)\./i.exec(source.replace(/^.{6}\*.*$/gm, ''))?.[1].toUpperCase().split(/\s+/) ?? [];
      const names = kinds.filter(k => using.includes(TABLES[k])), out = writes ?? names;
      for (const k of out) if (!names.includes(k)) throw new Error(`${file} doesn't have ${TABLES[k] ?? k} in its PROCEDURE DIVISION USING.`);
      for (const [t, fields] of Object.entries(SHAPE_FIELDS)) if (using.includes(t)) for (const [f, field] of fields.entries()) for (let i = 0; i < L[field].length && i * 4 < held[t].length; i++) L[field][i] = held[t][i * 4 + f];
      const go = (given = {}) => {
        sync(L, seen, values, names.map(k => TABLES[k]), rows * ROW);
        if ('ACTOR_TOTAL' in L) L.ACTOR_TOTAL = count;
        for (const [k, v] of Object.entries(given)) {
          const key = k.replace(/-/g, '_');
          if (!(key in L)) throw new Error(`${file} has no ${k} in its LINKAGE SECTION.`);
          if (typeof v === 'object') for (let i = 0; i < v.length; i++) L[key][i] = v[i]; else L[key] = v;
        }
        RUN();
        if ('ACTOR_TOTAL' in L) crowd.count = L.ACTOR_TOTAL;
        for (const k of out) { weave4(tables[k].data, L, CAST_FIELDS[TABLES[k]]); seen[TABLES[k]] = ++tables[k].version; }
        return L;
      };
      go.L = L;
      return go;
    },
    /** What engine.pick() says of row `n`. */
    who(n) { const i = n * 4, p = tables.places.data; return { id: n, row: n, block: name, at: [p[i], p[i + 1], p[i + 2]], size: p[i + 3] }; },
    books: () => books, held: () => held, values: () => values,
    /** The passes that draw it, in its material (SOLID unless `pixel`). They carry the tables, so a frame needs no values of the
     *  crowd's. `values` are the material's own. */
    passes(sources, { pixel = sources.programs.SOLID, file = 'SOLID.cob', shadows = null, books: more = {}, values: own = {} } = {}) {
      const all = { ...books, ...(shadows ? shadows.books() : noShadows()), ...more }, out = [];
      const pass = { name, vertex: sources.programs.CRAFT, vertexFile: 'CRAFT.cob', pixel, file, books: all, held, depth: true, cull: 'back', count: most, instances: () => count,
        values: { ...held, ...values, ...own, 'FIRST-ACTOR': 0, 'SHAPE-NO': shape, 'FOR-SUN': 0, 'SEE-THROUGH': 0 } };
      if (shadows && caster) out.push({ ...pass, name: `SUN ${name}`, pixel: sources.programs.DEPTH, file: 'DEPTH.cob', to: 'SUN', scale: shadows.scale, cull: 'none', values: { ...pass.values, 'FOR-SUN': 1 } });
      out.push(pass);
      if (forms) { sorter ??= createOrder(crowd); out.push(clearPass(crowd, sorter, sources, pass, most)); }
      return out;
    },
  };
  return crowd;
}
