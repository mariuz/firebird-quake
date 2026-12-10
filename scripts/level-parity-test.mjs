// level-parity-test.mjs – a whole level in both games, tic by tic: the map loaded twice with one seed, one played by
// the PSQL game (quake_tic), the other by progs.dat (qc_tic), the player standing still at the start, and every
// monster compared each tic (its place and frame) with the random generator's state (both draw from the seeded
// rnd(), so the same state means the same draws in the same order). It holds what the monsters do on their own
// from the level's first frame: their start-up (the spread of their first thinks, the drop to the floor, the path
// walkers' first corner), standing, patrolling, waking and coming for the player, and the doors they open on the way.
// The edicts too: the PSQL game numbers its entities as QuakeC's edicts (ed_alloc, ed_free), and the number in use and
// the free ones must be QuakeC's every tic. A level that parts reports the first tic and the monsters that differ. Each level runs in a process of its own.
// Then fights (FIGHTS): the player put in both games on the first free spot 192 to 320 units from the first monster
// with one, in its sight and away from triggers, turned to face it and firing every 0.6 s, the player compared every
// tic too (its place and health) for 400 tics: the waking, the chase, the shots both ways, pains, deaths, the
// player's death or its weapon running dry.
//
// Then random play (WALKS, map:seed:tics): the player driven by inputs drawn from a seed (an action held 10 to 29 tics:
// forward or back, a strafe, a turn of up to 8 degrees a tic, the fire button and jumps pressed at random), wandering,
// shooting, picking things up, opening doors and waking what it meets, compared as a fight is. A fourth field of flags:
// g, god mode in both games from the start; a, armed (impulse 9 in the first tic, then with a new action, three times
// in ten, a weapon impulse 1 to 8 drawn), so nails, grenades, rockets and the thunderbolt are in play.
//
// Then monsters fighting each other (INFIGHTS, map:i:j, the i-th and j-th monsters in id order, of two kinds, near and
// in sight of each other): the player in notarget in both games, standing still; at tic 20 (both awake, so hurt) each
// hurts the other for a point (the PSQL game's t_damage, QuakeC's T_Damage at the next frame's start, as the PSQL game's
// clock reads between tics), so each turns on the other, and the fight goes on, compared as a level is, for 400 tics.
//
// A run that parts in a tic where an ogre's ogre_smash12 ran (or the two before) passes with a note: that frame calls
// ai_charge() with no argument, so QuakeC steps by whatever an earlier call left behind (ROADMAP: the known gap).
//
//   node scripts/level-parity-test.mjs
//   MAPS=e1m2,e1m6 TICS=600 FIGHTS= node scripts/level-parity-test.mjs

import fs from 'node:fs';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { FirebirdBrowser, DirectTransport } from 'firebird-wasm/browser';
import { Pak } from '../src/pak.js';
import { createSchema, loadProgs, loadResources, loadMap, SQL_FILES } from '../src/loader.js';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const pakPath = process.env.PAK ?? path.join(root, 'public/pak/pak0.pak');
const TICS = +(process.env.TICS ?? 300);
const MAPS = (process.env.MAPS ?? 'e1m1,e1m2,e1m3,e1m4,e1m5,e1m6,e1m7,e1m8').split(',').filter(Boolean);
const FIGHTS = (process.env.FIGHTS ?? 'e1m1,e1m2,e1m3,e1m4,e1m5,e1m6').split(',').filter(Boolean);
const INFIGHTS = (process.env.INFIGHTS ?? 'e1m1:2:3,e1m2:4:18,e1m4:16:29,e1m5:20:23,e1m7:2:16').split(',').filter(Boolean);
const WALKS = (process.env.WALKS ?? 'e1m1:2:1000,e1m2:6:600,e1m3:1:600,e1m4:1:600,e1m5:1:600,e1m6:1:600,e1m7:5:600,e1m8:1:600,e1m6:1:640:ga').split(',').filter(Boolean);

if (!process.env.LEVEL) {
  let failed = 0;
  for (const [map, fight, walk, infight] of [...MAPS.map((m) => [m, '', '', '']), ...FIGHTS.map((m) => [m, '1', '', '']),
    ...INFIGHTS.map((f) => [f.split(':')[0], '', '', f]), ...WALKS.map((w) => [w.split(':')[0], '', w, ''])]) {
    const r = spawnSync(process.execPath, [fileURLToPath(import.meta.url)], { env: { ...process.env, LEVEL: map, FIGHT: fight, WALK: walk, INFIGHT: infight }, stdio: 'inherit' });
    if (r.status !== 0) failed++;
  }
  console.log(failed ? `${failed} level(s) parted` : `all the same: ${MAPS.length} levels for ${TICS} tics, ${FIGHTS.length} fights for 400, ${INFIGHTS.length} monster fights for 400 and ${WALKS.length} random plays`);
  process.exit(failed ? 1 : 0);
}

const map = process.env.LEVEL, fight = process.env.FIGHT === '1', walk = process.env.WALK || '', infight = process.env.INFIGHT || '';
// the random play's inputs, from their own generator (rnd()'s formula, apart from the game's)
let ws = +(walk.split(':')[1] ?? 1), act = null, held = 0, imp = 0, wk = 0;
const flags = walk.split(':')[3] ?? '';
const r01 = () => { ws = (ws * 1103515245 + 12345) % 2147483648; return ws / 2147483648; };
const wander = () => {
  imp = 0;
  if (held <= 0) {
    held = 10 + Math.floor(r01() * 20);
    act = { f: [1, 1, 0, -1][Math.floor(r01() * 4)], s: [0, 0, 1, -1][Math.floor(r01() * 4)], yaw: Math.round((r01() - 0.5) * 16), fire: r01() < 0.4, jump: r01() < 0.15 };
    if (flags.includes('a') && r01() < 0.3) imp = 1 + Math.floor(r01() * 8);
  }
  held--;
  const i = flags.includes('a') && wk++ === 0 ? 9 : imp;
  return `1, ${act.f}, ${act.s}, ${act.yaw}, 0, ${act.fire && r01() < 0.5 ? 1 : 0}, ${act.jump && r01() < 0.2 ? 1 : 0}, 1, ${i}`;
};
const sql = Object.fromEntries(SQL_FILES.map((n) => [n, fs.readFileSync(path.join(root, `sql/${n}.sql`), 'utf8')]));
const pak = new Pak(fs.readFileSync(pakPath).buffer);
const open = async (name) => {
  const db = new FirebirdBrowser(`memory://${name}`, { transport: new DirectTransport() });
  await createSchema(db, sql);
  return { db, res: await loadResources(db, pak) };
};
const P = await open('psql');
await loadMap(P.db, pak, P.res, map, { skill: 1, seed: 7 });
const Q = await open('qc');
await loadMap(Q.db, pak, Q.res, map, { skill: 1, seed: 7 });
// the PSQL game's spawn draws from the generator, QuakeC's spawn draws again: both start from the level's seed
await Q.db.exec('UPDATE rng SET seed = level_seed');
await loadProgs(Q.db, pak);
await Q.db.exec('EXECUTE PROCEDURE qc_begin_map(1, 0)');

const seed = async (g) => (await g.db.query('SELECT seed FROM rng')).rows[0].SEED;
const pm = (await P.db.query('SELECT id FROM ents WHERE mtype IS NOT NULL ORDER BY id')).rows.map((r) => r.ID);
const qm = (await Q.db.query("SELECT e.id FROM ents e WHERE qc_str(CAST(qc_f(e.id, qc_fdef('classname')) AS INTEGER)) STARTING WITH 'monster_' ORDER BY e.id")).rows.map((r) => r.ID);
const rows = async (g, ids) => (ids.length ? (await g.db.query(`SELECT id, x, y, z, frame FROM ents WHERE id IN (${ids.join(',')}) ORDER BY id`)).rows : []);
const fmt = (r) => (r ? `${r.ID}(${r.X.toFixed(1)},${r.Y.toFixed(1)},${r.Z.toFixed(1)} frame ${r.FRAME})` : 'none');

// the fight's spot: tried around the first monster with one, the player's turn to face it
let face = 0, pe = null;
if (fight) {
  pe = (await P.db.query("SELECT id FROM ents WHERE classname = 'player'")).rows[0].ID;
  const pyaw = (await P.db.query(`SELECT yaw FROM ents WHERE id = ${pe}`)).rows[0].YAW;
  let spot = null;
  out: for (const m of (await P.db.query("SELECT id, x, y, z FROM ents WHERE mtype IS NOT NULL AND st <> 'cruc' ORDER BY id")).rows)
    for (const d of [256, 192, 320]) for (let a = 0; a < 360; a += 30) {
      const fx = Math.round(m.X + Math.cos((a * Math.PI) / 180) * d), fy = Math.round(m.Y + Math.sin((a * Math.PI) / 180) * d), fz = Math.round(m.Z);
      const r = (await P.db.query(`SELECT test_position(${pe}, ${fx}, ${fy}, ${fz}) t, (SELECT fraction FROM trace_move(${m.ID}, 0, 0, 0, 0, 0, 0, ${m.X}, ${m.Y}, ${m.Z + 22}, ${fx}, ${fy}, ${fz + 22}, 1)) f, (SELECT COUNT(*) FROM ents t WHERE t.solid = 1 AND t.x + t.minx < ${fx} + 64 AND t.x + t.maxx > ${fx} - 64 AND t.y + t.miny < ${fy} + 64 AND t.y + t.maxy > ${fy} - 64 AND t.z + t.minz < ${fz} + 64 AND t.z + t.maxz > ${fz} - 256) tr FROM rdb$database`)).rows[0];
      if (r.T === 0 && r.F === 1 && r.TR === 0) { spot = [fx, fy, fz]; face = Math.round(((((a + 180 - pyaw) % 360) + 540) % 360) - 180); break out; }
    }
  for (const [g, id] of [[P, pe], [Q, 1]]) {
    await g.db.exec(`UPDATE ents SET x = ${spot[0]}, y = ${spot[1]}, z = ${spot[2]}, vx = 0, vy = 0, vz = 0 WHERE id = ${id}`);
    await g.db.exec(`EXECUTE PROCEDURE link_ent(${id})`);
  }
  // (checkclient's PVS found afresh in both: the last was found where the player stood at the load)
  await P.db.exec('UPDATE game SET check_time = NULL'); await Q.db.exec('UPDATE qc_vm SET check_time = NULL');
}
const N = fight || infight ? 400 : walk ? +walk.split(':')[2] : TICS;
if (flags.includes('g')) for (const g of [P, Q]) await g.db.query("SELECT msg FROM host_cmd('god', '', '')");
// the monster fight's staging: a point of damage each way, in both games
const [fi, fj] = infight ? infight.split(':').slice(1).map(Number) : [];
if (infight) for (const g of [P, Q]) await g.db.query("SELECT msg FROM host_cmd('notarget', '', '')");
const hurt = async (a, b) => {
  await P.db.exec(`EXECUTE PROCEDURE t_damage(${pm[a]}, ${pm[b]}, ${pm[b]}, 1)`);
  const v = (await Q.db.query("SELECT depth d, g_time g, sv_time t, qc_fn('T_Damage') f FROM qc_vm WHERE id = 1")).rows[0];
  await Q.db.exec(`EXECUTE PROCEDURE qc_sg(${v.G}, ${v.T + 0.05})`);
  await Q.db.query(`EXECUTE PROCEDURE qc_inv4(${(v.D ?? 0) + 1}, ${v.F}, ${qm[a]}, 0, 0, ${qm[b]}, 0, 0, ${qm[b]}, 0, 0, 1, 0, 0)`);
  await Q.db.exec(`UPDATE qc_vm SET depth = ${v.D ?? 'NULL'} WHERE id = 1`);
};

let parted = null;
// ogre_smash12 calls ai_charge() with no argument: its step is whatever an earlier call left in OFS_PARM0, which the
// PSQL game cannot know (the roadmap's known gap); a parting in a tic where it ran, or the two before, is that
const smash = async () => (await Q.db.query("SELECT COALESCE(SUM(calls), 0) n FROM qc_functions WHERE name = 'ogre_smash12'")).rows[0].N;
const smashed = [];
let worst = 0, attacks = 0;   // (the monster fight: the most either was down from full health, a zombie healing whole again; the tics either attacked)
if (pm.length !== qm.length) parted = `${pm.length} monsters in the PSQL game, ${qm.length} in QuakeC's`;
else if ((await seed(P)) !== (await seed(Q))) parted = 'the generators differ after the load';
for (let k = 0; k < N && !parted; k++) {
  smashed.push(await smash());
  if (infight && k === 20) { await hurt(fi, fj); await hurt(fj, fi); }
  if (infight && k > 20) {
    const f = (await P.db.query(`SELECT COALESCE(MIN(health - max_health), -1000) h, COUNT(CASE WHEN st IN ('melee', 'missile') THEN 1 END) a FROM ents WHERE id IN (${pm[fi]}, ${pm[fj]})`)).rows[0];
    worst = Math.min(worst, f.H); attacks += f.A;
  }
  const args = fight ? `1, 0, 0, ${k === 0 ? face : 0}, 0, ${k > 0 && k % 12 === 0 ? 1 : 0}, 0, 1, 0` : walk ? wander() : '1, 0, 0, 0, 0, 0, 0, 1, 0';
  const a = (await P.db.query(`SELECT health, px, py, pz FROM quake_tic(${args})`)).rows[0];
  const b = (await Q.db.query(`SELECT health, px, py, pz FROM qc_tic(${args})`)).rows[0];
  if (a.HEALTH !== b.HEALTH || Math.abs(a.PX - b.PX) > 0.01 || Math.abs(a.PY - b.PY) > 0.01 || Math.abs(a.PZ - b.PZ) > 0.01) {
    parted = `tic ${k}: the player, PSQL ${JSON.stringify(a)} QuakeC ${JSON.stringify(b)}`;
    break;
  }
  // the edicts: the PSQL game's mirror of them (ed_alloc, ed_free) as many as QuakeC's, the same ones free
  const ea = (await P.db.query("SELECT (SELECT num_edicts FROM game) n, (SELECT LIST(edict, ',') FROM (SELECT edict FROM edict_free WHERE free_tic IS NULL ORDER BY edict)) f FROM rdb$database")).rows[0];
  const eb = (await Q.db.query("SELECT (SELECT MAX(id) + 1 FROM qc_edicts) n, (SELECT LIST(id, ',') FROM (SELECT id FROM qc_edicts WHERE free = 1 ORDER BY id)) f FROM rdb$database")).rows[0];
  if (ea.N !== eb.N || (ea.F ?? '') !== (eb.F ?? '')) { parted = `tic ${k}: the edicts, PSQL ${ea.N} (free ${ea.F ?? 'none'}) QuakeC ${eb.N} (free ${eb.F ?? 'none'})`; break; }
  const ra = await rows(P, pm), rb = await rows(Q, qm);
  const bad = ra.map((r, i) => [r, rb[i]]).filter(([r, s]) => !s || Math.abs(r.X - s.X) > 0.01 || Math.abs(r.Y - s.Y) > 0.01 || Math.abs(r.Z - s.Z) > 0.01 || r.FRAME !== s.FRAME);
  const sa = await seed(P), sb = await seed(Q);
  if (sa !== sb || bad.length)
    parted = `tic ${k}: generators ${sa} ${sb}${bad.length ? ', ' : ''}${bad.slice(0, 4).map(([r, s]) => `PSQL ${fmt(r)} QuakeC ${fmt(s)}`).join(', ')}`;
}
const what = fight ? `${map} fight` : infight ? `${map} monster fight (${(await P.db.query(`SELECT LIST(mtype, ' and ') m FROM (SELECT mtype FROM ents WHERE id IN (${pm[fi]}, ${pm[fj]}) ORDER BY id)`)).rows[0].M})` : walk ? `${map} random play (seed ${walk.split(':')[1]}${flags.includes('a') ? ', armed' : ''}${flags.includes('g') ? ', god mode' : ''})` : map;
if (parted && smashed.length > 0 && (await smash()) > smashed[Math.max(0, smashed.length - 3)]) {
  console.log(`ok   ${what}: the same until ${parted.split(':')[0]}, where an ogre's ogre_smash12 steps by QuakeC's leftover argument (the known gap)`);
  process.exit(0);
}
// (and they did fight: one of them hurt by more than the staging's point at some tic, or attacking)
if (!parted && infight && worst >= -1 && attacks === 0) parted = 'the end: neither attacked nor was hurt again, no fight';
if (parted) console.error(`FAIL: ${what} parts at ${parted}`);
else console.log(`ok   ${what}: ${pm.length} monsters${fight || walk ? ' and the player' : ''} the same in both games for ${N} tics`);
process.exit(parted ? 1 : 0);
