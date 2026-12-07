// demos.js – a demo (sql/demo.sql) out of Firebird and back in, and played back.
//
// exportDemo reads the demo row and its tics into a plain object (the page keeps it in IndexedDB beside
// the saves and offers it as a file); importDemo writes such an object back; DemoPlayer hands the
// recorded arguments to the loop one quake_tic call at a time; joinDemo makes one demo of the levels a
// recording went through. Shared by the page and scripts/demo-test.mjs.

import { lit, execInserts, exportSave, importSave } from './saves.js';

export const DEMO_VERSION = 1;
const COLS = ['tics', 'fwd', 'side', 'yaw_d', 'pitch_d', 'fire', 'jump', 'run', 'imp'];

/** { version, map, skill, qc, seed, the server's rules (deathmatch, coop, nbots, fraglimit, timelimit),
 *    tics: [[tics, fwd, side, yaw_d, pitch_d, fire, jump, run, imp] …], and for a demo recorded mid-level
 *    save: the game where it starts (src/saves.js's export of slot 13) }, or null. */
export async function exportDemo(db) {
  const d = (await db.query('SELECT map_name, skill, qc_mode, seed, deathmatch, coop, nbots, fraglimit, timelimit, from_save FROM demo WHERE id = 1', [], { rowMode: 'object' })).rows[0];
  if (!d?.MAP_NAME) return null;
  const { rows } = await db.query(`SELECT ${COLS.join(', ')} FROM demo_tics ORDER BY n`, [], { rowMode: 'array' });
  return { version: DEMO_VERSION, map: d.MAP_NAME, skill: d.SKILL, qc: d.QC_MODE, seed: Number(d.SEED),
    deathmatch: d.DEATHMATCH, coop: d.COOP, nbots: d.NBOTS, fraglimit: d.FRAGLIMIT, timelimit: d.TIMELIMIT, tics: rows,
    ...(d.FROM_SAVE ? { save: await exportSave(db, 13) } : {}) };
}

/** A demo object back into the demo tables (not recording). */
export async function importDemo(db, demo) {
  if (!demo || demo.version !== DEMO_VERSION || !Array.isArray(demo.tics)) throw new Error('not a demo of this version of Firebird Quake');
  await db.exec(`DELETE FROM demo_tics; UPDATE demo SET map_name = ${lit(demo.map)}, skill = ${lit(demo.skill)}, qc_mode = ${lit(demo.qc)}, seed = ${lit(demo.seed)}, recording = 0, calls = ${demo.tics.length},
    deathmatch = ${lit(demo.deathmatch ?? 0)}, coop = ${lit(demo.coop ?? 0)}, nbots = ${lit(demo.nbots ?? 0)}, fraglimit = ${lit(demo.fraglimit ?? 0)}, timelimit = ${lit(demo.timelimit ?? 0)} WHERE id = 1`);
  await execInserts(db, demo.tics.map((r, i) => `INSERT INTO demo_tics (n, ${COLS.join(', ')}) VALUES (${i + 1}, ${r.map(lit).join(', ')});`));
  await db.exec(`UPDATE demo SET from_save = ${demo.save ? 1 : 0} WHERE id = 1`);
  if (demo.save) await importSave(db, demo.save, 13);        // load_game(13) puts it back once the map is loaded
}

/**
 * A demo that went on through level changes: the first level's demo with the later ones under `levels`
 * ({ map, skill, seed, tics } each: a level changed to starts from its spawn with what the player carried,
 * which the calls before it decide, so its seed and calls are all it needs).
 */
export function joinDemo(parts) {
  const [first, ...rest] = parts.filter(Boolean);
  if (!first) return null;
  return rest.length ? { ...first, levels: rest.map(({ map, skill, seed, tics }) => ({ map, skill, seed, tics })) } : first;
}

/** The recorded calls in order, level by level: next() gives a call's nine arguments, or null at the end of the
 *  level's; advance() goes on to the next level's (its { map, skill, seed, tics }). */
export class DemoPlayer {
  constructor(demo) { this.demo = demo; this.levels = [demo, ...(demo.levels ?? [])]; this.level = 0; this.n = 0; }
  get tics() { return this.levels[this.level].tics; }
  get done() { return this.n >= this.tics.length; }
  get hasNext() { return this.level + 1 < this.levels.length; }
  advance() { this.level++; this.n = 0; return this.levels[this.level]; }
  next() { return this.done ? null : this.tics[this.n++]; }
  /** the recorded calls that make up about `tics` tics of game time (at least one) */
  take(tics) {
    const out = [];
    let t = 0;
    while (!this.done && (out.length === 0 || t + this.tics[this.n][0] <= tics)) { const r = this.next(); out.push(r); t += r[0]; }
    return out;
  }
}
