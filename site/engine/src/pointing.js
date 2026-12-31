// From the world to the screen and back: PIN says where a point of the world is on the
// screen, and PICK which actor is under the pointer. Both are COBOL, on the CPU, and read
// the VIEW that SCENE made for the frame, so they agree with what the GPU draws.
import { run, unweave, sync, SHAPE_FIELDS } from './tables.js';

const VIEW = ['VIEW_X', 'VIEW_Y', 'VIEW_Z', 'VIEW_W'];

/** pin() and pick() for the scene whose LINKAGE SECTION is `scene`. */
export function createPointing(sources, scene) {
  let pinner = null;
  const pickers = new WeakMap();
  const look = L => { for (const v of VIEW) for (let c = 0; c < 4; c++) L[v][c] = scene[v][c]; };

  function pin(point, [w, h]) {
    pinner ??= run(sources.programs.PIN, sources.books, 'PIN.cob');
    const { L, RUN } = pinner;
    look(L); [L.POINT_X, L.POINT_Y, L.POINT_Z] = point; RUN();
    const ahead = L.PINNED_DEEP > 0;
    return { x: (L.PINNED_X + 1) / 2 * w, y: (1 - L.PINNED_Y) / 2 * h, deep: L.PINNED_DEEP, ahead, inside: ahead && Math.abs(L.PINNED_X) <= 1 && Math.abs(L.PINNED_Y) <= 1 };
  }

  function pickOne(cast, x, y, [w, h], slack, through) {
    let p = pickers.get(cast);
    // A cast that grew has more rows, and the program says how many.
    if (!p || p.rows !== cast.rows) {
      pickers.set(cast, p = { ...run(sources.programs.PICK, { ...sources.books, ...cast.books() }, 'PICK.cob'), rows: cast.rows, seen: {} });
      const held = cast.held();
      for (const [name, fields] of Object.entries(SHAPE_FIELDS)) unweave(p.L, fields, held[name]);
    }
    const { L, RUN } = p;
    sync(L, p.seen, cast.values(), ['ACTOR-PLACES', 'ACTOR-TURNS', 'ACTOR-MORES', 'ACTOR-FORMS'], cast.room);
    look(L);
    L.EYE_X = scene.EYE_X; L.EYE_Y = scene.EYE_Y; L.EYE_Z = scene.EYE_Z;
    L.POINTER_X = x / w * 2 - 1; L.POINTER_Y = 1 - y / h * 2; L.ACTOR_TOTAL = cast.room; L.SEE_PAST = through ? 1 : 0;
    L.SLACK = slack * 2 / h * Math.tan(scene.CAMERA_FOV * Math.PI / 360);
    RUN();
    if (!L.HIT_ACTOR) return null;
    const d = L.HIT_DISTANCE;
    return { miss: L.HIT_MISS, hit: { ...cast.who(L.HIT_ACTOR - 1), of: cast, distance: d, point: [scene.EYE_X + L.RAY_X * d, scene.EYE_Y + L.RAY_Y * d, scene.EYE_Z + L.RAY_Z * d] } };
  }
  // Of several casts and crowds, the nearest that is right there, or else the one that was missed by least.
  function pick(casts, x, y, size, { slack = 0, through = false } = {}) {
    let best = null;
    for (const cast of [casts].flat()) {
      const got = pickOne(cast, x, y, size, slack, through);
      if (got && (!best || got.miss < best.miss || (got.miss === best.miss && got.hit.distance < best.hit.distance))) best = got;
    }
    return best?.hit ?? null;
  }
  return { pin, pick };
}
