// Letters on things: words that stand in the world, on a wall, a box or in the air, behind what is nearer and lit as
// the rest is, and one sheet of letters that any material can print from.
//
//   const letters = createLetters(createFont({ family: 'monospace' }));
//   const print = createPrint(letters, { room: 2000 });
//   print.write('AISLE 7', [0, 4, 0], { size: 0.5, turn: turns.facing([0, 0, 1]), align: 'middle' });
//   engine.build([...crowd.passes(engine.sources), ...print.passes(engine.sources)]);
//
// A material that prints COPYs LETTERS (LINKAGE), PRINTWS (LOCAL-STORAGE) and LETTERING (its paragraphs).
import { ROW, card, noShadows } from './fx.js';

const EM = 40, HIGH = 64, ACROSS = 16, FIRST = 32;

/** The letters of a font on one sheet for the GPU. A font made by cobgl's createFont, best with `em: 40`, which this asks
 *  for if it is given a function: createLetters(em => createFont({ family, em })). A letter of ASCII is in the cell of its
 *  own number, so a material can print a byte as it is; the font's others come after 127. */
export function createLetters(font) {
  if (typeof font === 'function') font = font(EM);
  const k = EM / font.em, extras = [...font.glyphs.keys()].filter(c => { const n = c.codePointAt(0); return n < FIRST || n > 126; }).slice(0, 384);
  const cells = new Map(), wide = 56, rows = Math.ceil((128 + extras.length) / ACROSS), W = wide * ACROSS, H = HIGH * rows, sheet = new Float32Array(W * H), base = Math.round(HIGH * 0.72);
  for (const [ch, g] of font.glyphs) {
    const n = ch.codePointAt(0), cell = n >= FIRST && n <= 126 ? n : extras.includes(ch) ? 128 + extras.indexOf(ch) : -1;
    if (cell < 0) continue;
    // Where the pen is in the cell, so that the letter's own width is in the middle of it.
    const pen = (wide - g.advance * k) / 2, ox = (cell % ACROSS) * wide, oy = Math.floor(cell / ACROSS) * HIGH;
    cells.set(ch, { cell, advance: g.advance / font.em, pen: pen / EM });
    for (let y = 0; y < HIGH; y++) for (let x = 0; x < wide; x++) {
      const v = near(g, (x + 0.5 - pen) / k - g.left - 0.5, (y + 0.5 - base) / k + g.top - 0.5);
      // As bytes over 255, so that the stage can keep the sheet in a quarter of the room. A cell's edge is always clear.
      sheet[(oy + y) * W + ox + x] = x === 0 || y === 0 || x === wide - 1 || y === HIGH - 1 ? 0 : Math.round(Math.min(1, Math.max(0, v)) * 255) / 255;
    }
  }
  const held = { 'PRINT-SHEET': sheet };
  return {
    cells, wide, high: HIGH, em: EM, sheet, w: W, h: H,
    /** The cell a character is in: its own number for ASCII. */
    cell(ch) { return (cells.get(ch) ?? cells.get('?')).cell; },
    /** How wide a line of text is, `size` tall. */
    measure(text, size = 1) { let w = 0; for (const ch of String(text)) w += (cells.get(ch) ?? cells.get('?')).advance; return w * size; },
    books() { return { LETTERS: card([
      '* LETTERS: written by cob3d. A sheet of letters, a cell for each,',
      `* ${ACROSS} to a row. A dot says how near it is to the edge of the ink:`,
      '* over a half is inside. A letter of ASCII is in the cell of its',
      '* own number. An em is how big the letters are said to be.',
      `78 CELLS-ACROSS VALUE ${ACROSS}.`, `78 CELL-WIDE VALUE ${wide}.`, `78 CELL-HIGH VALUE ${HIGH}.`, `78 CELL-EM VALUE ${EM}.`, `78 CELL-BASE VALUE ${base}.`,
      '01 PRINT-SHEET.', `   05 SHEET-LINE OCCURS ${H} TIMES.`, `      10 SHEET-DOT OCCURS ${W} TIMES.`, '         15 NEAR-INK  COMP-1.']) }; },
    held: () => held,
  };
}
// A glyph at a place between its dots, 0 outside it.
function near(g, x, y) {
  const c = Math.floor(x), r = Math.floor(y), fx = x - c, fy = y - r, at = (a, b) => (a >= 0 && a < g.w && b >= 0 && b < g.h ? g.near[b * g.w + a] : 0);
  return (at(c, r) * (1 - fx) + at(c + 1, r) * fx) * (1 - fy) + (at(c, r + 1) * (1 - fx) + at(c + 1, r + 1) * fx) * fy;
}

/** PRINTED: a row for each letter there is in the world. */
export function printBook(rows) {
  const table = (record, prefix, fields) => [`01 ${record}.`, `   05 ${prefix}-ROW OCCURS ${rows} TIMES.`, `      10 ${prefix}-CELL OCCURS ${ROW} TIMES.`, ...fields.map(f => `         15 ${f.padEnd(15)} COMP-1.`)];
  return card([
    '* PRINTED: written by cob3d. A row for each letter: where its',
    '* line starts and how tall an em is, how the line is turned, its',
    '* ink and how much it glows, and its cell on the sheet, where it',
    '* is along the line and up from it, in ems, and how clear it is.',
    ...table('PRINT-PLACES', 'PP', ['PP-X', 'PP-Y', 'PP-Z', 'PP-SIZE']),
    ...table('PRINT-TURNS', 'PT', ['PT-X', 'PT-Y', 'PT-Z', 'PT-W']),
    ...table('PRINT-INKS', 'PI', ['PI-R', 'PI-G', 'PI-B', 'PI-GLOW']),
    ...table('PRINT-CELLS', 'PC', ['PC-NO', 'PC-ALONG', 'PC-UP', 'PC-CLEAR']),
  ]);
}

/** Words in the world: up to `room` letters, on the GPU until they change. */
export function createPrint(letters, { room = 1024, name = 'PRINT' } = {}) {
  const rows = Math.ceil(room / ROW), size = rows * ROW * 4;
  const [places, turns, inks, cells] = ['PRINT-PLACES', 'PRINT-TURNS', 'PRINT-INKS', 'PRINT-CELLS'].map(() => ({ data: new Float32Array(size), version: 0 }));
  const values = { 'PRINT-PLACES': places, 'PRINT-TURNS': turns, 'PRINT-INKS': inks, 'PRINT-CELLS': cells }, all = Object.values(values);
  let count = 0;
  return {
    letters, get count() { return count; }, get room() { return rows * ROW; },
    /** Take every word away. */
    clear() { count = 0; },
    /** Write a line, or several with \n between them, at `at`: where the first line starts, or its middle or end, as `align`
     *  says. It reads along x of `turn` and faces z: turns.facing(way) turns it to face a way. `size` is an em, `ink` its colour,
     *  `glow` how much light it gives off itself, `clear` how much can be seen through it. Returns false if there is no room. */
    write(text, at, { size: s = 1, ink = [1, 1, 1], glow = 0, turn = [0, 0, 0, 1], align = 'left', leading = 1.25, clear = 0 } = {}) {
      const lines = String(text).split('\n'), need = lines.reduce((n, l) => n + [...l].filter(c => c !== ' ').length, 0);
      if (!['left', 'middle', 'right'].includes(align)) throw new Error(`align is left, middle or right, not ${align}.`);
      if (count + need > rows * ROW) return false;
      lines.forEach((line, down) => {
        let x = align === 'left' ? 0 : -letters.measure(line) * (align === 'middle' ? 0.5 : 1);
        for (const ch of line) {
          const c = letters.cells.get(ch) ?? letters.cells.get('?');
          if (ch !== ' ') {
            const i = count++ * 4;
            places.data.set(at, i); places.data[i + 3] = s; turns.data.set(turn, i); inks.data.set(ink, i); inks.data[i + 3] = glow;
            cells.data[i] = c.cell; cells.data[i + 1] = x - c.pen; cells.data[i + 2] = -down * leading; cells.data[i + 3] = clear;
          }
          x += c.advance;
        }
      });
      if (need) for (const t of all) t.version++;
      return true;
    },
    values: () => values,
    /** The pass that draws them, over what is solid. `pixel` is an INK of the page's own. */
    passes(sources, { pixel = sources.programs.INK, file = 'INK.cob', shadows = null, books = {} } = {}) {
      const held = letters.held();
      return [{ name, vertex: sources.programs.INSCRIBE, vertexFile: 'INSCRIBE.cob', pixel, file, books: { ...letters.books(), PRINTED: printBook(rows), ...(shadows ? shadows.books() : noShadows()), ...books },
        held, values: { ...held, ...values }, count: 6, instances: () => count, blend: 'over', depth: 'test', cull: 'back' }];
    },
  };
}

