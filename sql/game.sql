-- game.sql – progs.dat, in PSQL. Part 1: the forward declarations, the utilities and the entity
-- helpers that the rest builds on; movers.sql, triggers.sql, items.sql, combat.sql and spawn.sql
-- follow it, then weapons.sql (the player's tic) and monsters.sql (the AI and the per-tic driver).

SET TERM ^ ;

-- forward declarations (signatures must not change)
CREATE OR ALTER PROCEDURE t_damage (targ INTEGER, inflictor INTEGER, attacker INTEGER, damage DOUBLE PRECISION) AS BEGIN END^
CREATE OR ALTER PROCEDURE use_targets (eid INTEGER, activator INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE monster_die (eid INTEGER, attacker INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE monster_pain (eid INTEGER, attacker INTEGER, damage INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE found_target (eid INTEGER, enemy INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE teleport_touch (trig INTEGER, other INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE door_fire (eid INTEGER, activator INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE plat_go_down (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE plat_go_up (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE trigger_fire (eid INTEGER, activator INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE counter_use (eid INTEGER, activator INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE spikeshooter_fire (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE boss_awake (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE event_lightning_fire (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE changelevel (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE secret_use (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE button_fire (eid INTEGER, activator INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE train_next (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE t_radius_damage (inflictor INTEGER, attacker INTEGER, damage INTEGER, ignore INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE monster_think (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE player_fire (btn SMALLINT) AS BEGIN END^
CREATE OR ALTER PROCEDURE monster_jump_touch (e1 INTEGER, e2 INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE wizard_enter_run (eid INTEGER, side SMALLINT) AS BEGIN END^
-- the QuakeC VM's callbacks (sql/qcvm.sql): SV_Impact and a pusher's .blocked, in QuakeC mode
CREATE OR ALTER PROCEDURE qc_impact (e1 INTEGER, e2 INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE qc_blocked (eid INTEGER, other INTEGER) AS BEGIN END^

-- ── utilities ─────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE snd (eid INTEGER, chan SMALLINT, name VARCHAR(64), vol DOUBLE PRECISION, attn DOUBLE PRECISION)
AS
DECLARE x DOUBLE PRECISION; DECLARE y DOUBLE PRECISION; DECLARE z DOUBLE PRECISION; DECLARE tic INTEGER;
BEGIN
  IF (name IS NULL) THEN EXIT;
  name = TRIM(name);   -- IIF/CASE over literals of different lengths pads the shorter one
  SELECT e.x + (e.minx + e.maxx) / 2, e.y + (e.miny + e.maxy) / 2, e.z + (e.minz + e.maxz) / 2 FROM ents e WHERE e.id = :eid INTO x, y, z;
  SELECT g.tic FROM game g WHERE g.id = 1 INTO tic;
  INSERT INTO sound_events (id, tic, ent_id, chan, snd, vol, attn, x, y, z)
    VALUES (NEXT VALUE FOR sound_seq, :tic, :eid, :chan, :name, :vol, :attn, :x, :y, :z);
END^

-- SV_CheckWaterTransition: after a step or a toss, the water at the origin; crossing into or out of it
-- splashes (misc/h2ohit1.wav). A fresh edict (watertype 0) takes what is there silently. Out of the water
-- waterlevel is the contents (-1), as Quake leaves it.
CREATE OR ALTER PROCEDURE water_transition (e INTEGER)
AS
DECLARE cont INTEGER; DECLARE wt INTEGER;
BEGIN
  -- the contents at the origin: its leaf's, when it is linked where it stands (link_ent keeps the origin's leaf), else
  -- a walk down the world's tree
  SELECT IIF(d.leaf IS NOT NULL AND d.lk_x = d.x AND d.lk_y = d.y AND d.lk_z = d.z,
             (SELECT l.contents FROM leaves l WHERE l.id = d.leaf), point_contents(d.x, d.y, d.z)), d.watertype
    FROM ents d WHERE d.id = :e INTO cont, wt;
  IF (cont IS NULL) THEN EXIT;
  IF (wt = 0) THEN
    UPDATE ents d SET d.watertype = :cont, d.waterlevel = 1 WHERE d.id = :e;
  ELSE IF (cont <= -3) THEN
  BEGIN
    IF (wt = -1) THEN EXECUTE PROCEDURE snd(e, 0, 'misc/h2ohit1.wav', 1, 1);
    UPDATE ents d SET d.watertype = :cont, d.waterlevel = 1 WHERE d.id = :e AND (d.watertype <> :cont OR d.waterlevel <> 1);
  END
  ELSE
  BEGIN
    IF (wt <> -1) THEN EXECUTE PROCEDURE snd(e, 0, 'misc/h2ohit1.wav', 1, 1);
    UPDATE ents d SET d.watertype = -1, d.waterlevel = :cont WHERE d.id = :e AND (d.watertype <> -1 OR d.waterlevel <> :cont);
  END
END^

CREATE OR ALTER PROCEDURE snd_at (x DOUBLE PRECISION, y DOUBLE PRECISION, z DOUBLE PRECISION, name VARCHAR(64), vol DOUBLE PRECISION, attn DOUBLE PRECISION)
AS
DECLARE tic INTEGER;
BEGIN
  SELECT g.tic FROM game g WHERE g.id = 1 INTO tic;
  INSERT INTO sound_events (id, tic, ent_id, chan, snd, vol, attn, x, y, z)
    VALUES (NEXT VALUE FOR sound_seq, :tic, NULL, 0, TRIM(:name), :vol, :attn, :x, :y, :z);
END^

CREATE OR ALTER PROCEDURE fx (kind SMALLINT, x DOUBLE PRECISION, y DOUBLE PRECISION, z DOUBLE PRECISION,
  x2 DOUBLE PRECISION, y2 DOUBLE PRECISION, z2 DOUBLE PRECISION, n INTEGER)
AS
DECLARE tic INTEGER;
BEGIN
  SELECT g.tic FROM game g WHERE g.id = 1 INTO tic;
  INSERT INTO fx_events (id, tic, kind, x, y, z, x2, y2, z2, n) VALUES (NEXT VALUE FOR fx_seq, :tic, :kind, :x, :y, :z, :x2, :y2, :z2, :n);
END^

CREATE OR ALTER PROCEDURE cprint (msg VARCHAR(200))
AS
BEGIN
  UPDATE player p SET p.cprint = :msg, p.cprint_time = (SELECT g.time_ FROM game g WHERE g.id = 1) + 2 WHERE p.id = 1;
END^

-- how far the frame a think enters moves the monster (its frame function's ai_walk or ai_run constant, frame_moves);
-- a monster or model the table lacks steps by its type's speed
CREATE OR ALTER FUNCTION frame_move (mid INTEGER, frame INTEGER, dflt DOUBLE PRECISION) RETURNS DOUBLE PRECISION
AS
BEGIN
  RETURN COALESCE((SELECT f.dist FROM models m JOIN frame_moves f ON f.model = m.name WHERE m.id = :mid AND f.frame = :frame AND f.kind IS NULL), dflt);
END^

-- V_ParseDamage's view kick: count (half the health and half the armor the hit took, at least 10) × v_kickpitch or
-- v_kickroll (0.6) × the hit's direction from the player's origin along the body's forward (axis 0: the pitch) or right
-- (axis 1: the roll); the body's pitch is a third of the view's, turned over (SV_ClientThink: angles = -v_angle / 3)
CREATE OR ALTER FUNCTION dmg_kick (axis SMALLINT, take INTEGER, save INTEGER, vpitch DOUBLE PRECISION, yaw DOUBLE PRECISION,
  px DOUBLE PRECISION, py DOUBLE PRECISION, pz DOUBLE PRECISION, fx DOUBLE PRECISION, fy DOUBLE PRECISION, fz DOUBLE PRECISION)
RETURNS DOUBLE PRECISION
AS
DECLARE cnt DOUBLE PRECISION; DECLARE l DOUBLE PRECISION; DECLARE bp DOUBLE PRECISION; DECLARE y DOUBLE PRECISION;
BEGIN
  IF (fx IS NULL) THEN RETURN 0;
  cnt = MAXVALUE(10, take * 0.5e0 + save * 0.5e0);
  fx = fx - px; fy = fy - py; fz = fz - pz;
  l = SQRT(fx * fx + fy * fy + fz * fz);
  IF (l = 0) THEN RETURN 0;
  fx = fx / l; fy = fy / l; fz = fz / l;
  bp = -vpitch / 3 * 0.0174532925e0; y = yaw * 0.0174532925e0;
  IF (axis = 0) THEN RETURN cnt * 0.6e0 * (fx * COS(bp) * COS(y) + fy * COS(bp) * SIN(y) - fz * SIN(bp));
  RETURN cnt * 0.6e0 * (fx * SIN(y) - fy * COS(y));
END^

-- W_SetCurrentAmmo's bits: IT_SHELLS, IT_NAILS, IT_ROCKETS or IT_CELLS for the weapon in hand (none for the axe)
CREATE OR ALTER PROCEDURE player_current_ammo
AS
BEGIN
  UPDATE player p SET p.items = BIN_OR(BIN_AND(p.items, BIN_NOT(3840)),
      CASE WHEN BIN_AND(p.weapon, 3) <> 0 THEN 256 WHEN BIN_AND(p.weapon, 12) <> 0 THEN 512
           WHEN BIN_AND(p.weapon, 48) <> 0 THEN 1024 WHEN p.weapon = 64 THEN 2048 ELSE 0 END)
   WHERE p.id = 1 AND BIN_AND(p.items, 3840) <> CASE WHEN BIN_AND(p.weapon, 3) <> 0 THEN 256 WHEN BIN_AND(p.weapon, 12) <> 0 THEN 512
           WHEN BIN_AND(p.weapon, 48) <> 0 THEN 1024 WHEN p.weapon = 64 THEN 2048 ELSE 0 END;
END^

CREATE OR ALTER PROCEDURE sprint (msg VARCHAR(200))
AS
BEGIN
  -- three seconds on the message line from the frame's start (the PSQL clock is already at the frame's end; QuakeC
  -- prints at sv.time, the start)
  UPDATE player p SET p.msg = :msg, p.msg_time = (SELECT g.time_ FROM game g WHERE g.id = 1) - 0.05e0 + 3 WHERE p.id = 1;
END^

CREATE OR ALTER FUNCTION now_ () RETURNS DOUBLE PRECISION
AS
DECLARE t DOUBLE PRECISION;
BEGIN
  SELECT g.time_ FROM game g WHERE g.id = 1 INTO t;
  RETURN t;
END^

-- skill 3: monsters attack without the wait SUB_AttackFinished gives them, and flinch at most every 5 s
CREATE OR ALTER FUNCTION nightmare () RETURNS SMALLINT
AS
BEGIN
  RETURN IIF((SELECT g.skill FROM game g WHERE g.id = 1) = 3, 1, 0);
END^

CREATE OR ALTER FUNCTION player_ent () RETURNS INTEGER
AS
DECLARE e INTEGER;
BEGIN
  SELECT p.ent_id FROM player p WHERE p.id = 1 INTO e;
  RETURN e;
END^

CREATE OR ALTER FUNCTION model_by_name (name VARCHAR(64)) RETURNS INTEGER
AS
DECLARE id INTEGER;
BEGIN
  SELECT FIRST 1 m.id FROM models m WHERE m.name = :name ORDER BY m.id DESC INTO id;
  RETURN id;
END^

CREATE OR ALTER FUNCTION vlen (x DOUBLE PRECISION, y DOUBLE PRECISION, z DOUBLE PRECISION) RETURNS DOUBLE PRECISION
AS
BEGIN
  RETURN SQRT(x * x + y * y + z * z);
END^

CREATE OR ALTER FUNCTION vectoyaw (x DOUBLE PRECISION, y DOUBLE PRECISION) RETURNS DOUBLE PRECISION
AS
DECLARE a DOUBLE PRECISION;
BEGIN
  IF (x = 0 AND y = 0) THEN RETURN 0;
  -- whole degrees, as PF_vectoyaw casts them to int (atan2 * 180 / M_PI, in that order), as QuakeC mode's builtin does
  a = TRUNC(ATAN2(y, x) * 180 / PI());
  IF (a < 0) THEN a = a + 360;
  RETURN a;
END^

CREATE OR ALTER FUNCTION anglemod (a DOUBLE PRECISION) RETURNS DOUBLE PRECISION
AS
BEGIN
  RETURN a - 360 * FLOOR(a / 360);
END^

-- the distance between two entities' boxes, classified as Quake's range()
-- forward declaration (below): the eye's height above the origin
CREATE OR ALTER FUNCTION eye_height (e INTEGER) RETURNS DOUBLE PRECISION AS BEGIN RETURN 0; END^

CREATE OR ALTER FUNCTION ent_range (a INTEGER, b INTEGER) RETURNS INTEGER
AS
DECLARE d DOUBLE PRECISION;
BEGIN
  -- range(): eye to eye (origin + view_ofs): melee under 120, near under 500, mid under 1000, else far
  SELECT vlen(e1.x - e2.x, e1.y - e2.y, e1.z + eye_height(e1.id) - e2.z - eye_height(e2.id))
    FROM ents e1 CROSS JOIN ents e2 WHERE e1.id = :a AND e2.id = :b INTO d;
  IF (d IS NULL) THEN RETURN 3;
  RETURN CASE WHEN d < 120 THEN 0 WHEN d < 500 THEN 1 WHEN d < 1000 THEN 2 ELSE 3 END;
END^

-- visible(): a clear line between the eyes, not crossing a water surface
-- an entity's eye above its origin (view_ofs): the player 22 (PutClientInServer), a walking or flying
-- monster 25 and a swimming one 10 (walkmonster_start_go, flymonster_start_go, swimmonster_start_go),
-- anything else its origin
CREATE OR ALTER FUNCTION eye_height (e INTEGER) RETURNS DOUBLE PRECISION
AS
DECLARE cn VARCHAR(64); DECLARE fl INTEGER;
BEGIN
  SELECT x.classname, x.flags FROM ents x WHERE x.id = :e INTO cn, fl;
  IF (cn = 'player') THEN RETURN 22;
  IF (BIN_AND(fl, 32) <> 0) THEN RETURN IIF(BIN_AND(fl, 2) <> 0, 10, 25);
  RETURN 0;
END^

CREATE OR ALTER FUNCTION visible (a INTEGER, b INTEGER) RETURNS SMALLINT
AS
DECLARE x1 DOUBLE PRECISION; DECLARE y1 DOUBLE PRECISION; DECLARE z1 DOUBLE PRECISION;
DECLARE x2 DOUBLE PRECISION; DECLARE y2 DOUBLE PRECISION; DECLARE z2 DOUBLE PRECISION;
DECLARE f DOUBLE PRECISION; DECLARE ex DOUBLE PRECISION; DECLARE ey DOUBLE PRECISION; DECLARE ez DOUBLE PRECISION;
DECLARE nx DOUBLE PRECISION; DECLARE ny DOUBLE PRECISION; DECLARE nz DOUBLE PRECISION;
DECLARE als SMALLINT; DECLARE sts SMALLINT; DECLARE io SMALLINT; DECLARE iw SMALLINT; DECLARE hit INTEGER;
BEGIN
  -- visible(): from self.origin + self.view_ofs to targ.origin + targ.view_ofs
  SELECT e.x, e.y, e.z + eye_height(e.id) FROM ents e WHERE e.id = :a INTO x1, y1, z1;
  SELECT e.x, e.y, e.z + eye_height(e.id) FROM ents e WHERE e.id = :b INTO x2, y2, z2;
  IF (x1 IS NULL OR x2 IS NULL) THEN RETURN 0;
  EXECUTE PROCEDURE trace_move(NULL, 0, 0, 0, 0, 0, 0, x1, y1, z1, x2, y2, z2, 1)
    RETURNING_VALUES f, ex, ey, ez, nx, ny, nz, als, sts, io, iw, hit;
  IF (io = 1 AND iw = 1) THEN RETURN 0;
  RETURN IIF(f = 1, 1, 0);
END^

-- makevectors: QuakeC's v_forward, v_right and v_up are globals, and what reads them without calling it first
-- (ZombieFireGrenade's origin) gets the last call's anywhere in the frame; the PSQL game keeps that call's angles
-- (MV_PITCH, MV_YAW) where QuakeC would have made it
CREATE OR ALTER PROCEDURE mv_set (pitch DOUBLE PRECISION, yaw DOUBLE PRECISION)
AS
DECLARE c INTEGER;
BEGIN
  c = RDB$SET_CONTEXT('USER_TRANSACTION', 'MV_PITCH', pitch);
  c = RDB$SET_CONTEXT('USER_TRANSACTION', 'MV_YAW', yaw);
END^

CREATE OR ALTER FUNCTION infront (a INTEGER, b INTEGER) RETURNS SMALLINT
AS
DECLARE d DOUBLE PRECISION;
BEGIN
  -- (infront's makevectors(self.angles))
  EXECUTE PROCEDURE mv_set(0, (SELECT e.yaw FROM ents e WHERE e.id = :a));
  -- (normalize(targ.origin - self.origin) is the whole vector's, height and all: one above or below is less in front)
  SELECT (COS(e1.yaw * 0.0174532925e0) * (e2.x - e1.x) + SIN(e1.yaw * 0.0174532925e0) * (e2.y - e1.y))
         / MAXVALUE(1e-3, vlen(e2.x - e1.x, e2.y - e1.y, e2.z - e1.z))
    FROM ents e1 CROSS JOIN ents e2 WHERE e1.id = :a AND e2.id = :b INTO d;
  RETURN IIF(d > 0.3e0, 1, 0);
END^

-- ── entities ─────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE spawn_ent (cls VARCHAR(40), x DOUBLE PRECISION, y DOUBLE PRECISION, z DOUBLE PRECISION)
RETURNS (id INTEGER)
AS
BEGIN
  id = NEXT VALUE FOR ent_seq;
  INSERT INTO ents (id, classname, x, y, z) VALUES (:id, :cls, :x, :y, :z);
  SUSPEND;
END^

-- ED_Alloc: the edict QuakeC would give a spawn() now, the lowest free one freed before 2 s into the level or more
-- than 0.5 s before this frame's start (sv.time), else a new one
CREATE OR ALTER FUNCTION ed_alloc () RETURNS INTEGER
AS
DECLARE s INTEGER; DECLARE t DOUBLE PRECISION;
BEGIN
  SELECT g.sv_time FROM game g WHERE g.id = 1 INTO t;
  SELECT FIRST 1 f.edict FROM edict_free f WHERE f.free_tic IS NULL AND (f.freetime < 2 OR :t - f.freetime > 0.5e0) ORDER BY f.edict INTO s;
  IF (s IS NOT NULL) THEN
  BEGIN
    DELETE FROM edict_free f WHERE f.edict = :s;
    RETURN s;
  END
  UPDATE game g SET g.num_edicts = g.num_edicts + 1 WHERE g.id = 1 RETURNING g.num_edicts - 1 INTO s;
  RETURN s;
END^

-- ED_Free: the edict free from this frame's start
CREATE OR ALTER PROCEDURE ed_free (s INTEGER)
AS
BEGIN
  IF (s IS NOT NULL) THEN
    UPDATE OR INSERT INTO edict_free (edict, freetime, free_tic) VALUES (:s, (SELECT g.sv_time FROM game g WHERE g.id = 1), NULL) MATCHING (edict);
END^

-- the time a think scheduled now counts from, QuakeC's time: inside a think the think's own (run_physics sets the
-- clock to it), elsewhere in a frame its start, sv.time (the client's think and move, the touches in the physics),
-- where the PSQL game's clock already reads the frame's end; quake_tic keeps the difference in CLOCK_LAG
CREATE OR ALTER FUNCTION think_base () RETURNS DOUBLE PRECISION
AS
BEGIN
  RETURN now_() - COALESCE(CAST(RDB$GET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG') AS DOUBLE PRECISION), 0);
END^

-- An edict whose SUB_Remove comes life seconds on from QuakeC's time now (think_base): free from the tic whose frame
-- runs that think (its start within 0.05 s before it; the tic's frame starts at 1 + (tic - 1) * 0.05)
CREATE OR ALTER PROCEDURE ed_free_later (s INTEGER, life DOUBLE PRECISION)
AS
BEGIN
  IF (s > 1 AND EXISTS (SELECT 1 FROM game g WHERE g.id = 1 AND g.qc_mode = 0)) THEN
    UPDATE OR INSERT INTO edict_free (edict, freetime, free_tic)
      VALUES (:s, 0, CEILING((think_base() + :life - 1) / 0.05e0 - 1e-6)) MATCHING (edict);
END^

-- An edict QuakeC spawns and the PSQL game draws only as an effect (a meat spray): taken now, free when its
-- SUB_Remove runs, life seconds on
CREATE OR ALTER PROCEDURE ed_ghost (life DOUBLE PRECISION)
AS
BEGIN
  IF (EXISTS (SELECT 1 FROM game g WHERE g.id = 1 AND g.qc_mode = 0)) THEN
    EXECUTE PROCEDURE ed_free_later(ed_alloc(), life);
END^

-- The PSQL game's entities keep QuakeC's edict numbers: one made in play is spawn()'s (ED_Alloc), one deleted gives
-- its edict back (ED_Free). Where QuakeC keeps an edict the PSQL game deletes (an item picked up), the edict is set
-- to NULL first; where it frees one the PSQL game keeps, ed_free. Not in QuakeC mode (its own qc_spawn and qc_free),
-- nor while the level loads (spawn_map_ents numbers it) or a save comes back (EDICTS_OFF).
CREATE OR ALTER TRIGGER ents_ed_alloc FOR ents ACTIVE BEFORE INSERT
AS
BEGIN
  IF (NEW.edict IS NULL AND RDB$GET_CONTEXT('USER_TRANSACTION', 'EDICTS_OFF') IS NULL
      AND EXISTS (SELECT 1 FROM game g WHERE g.id = 1 AND g.qc_mode = 0 AND g.tic > 0)) THEN
  BEGIN
    NEW.edict = ed_alloc();
    -- SV_Physics runs the edicts in turn: one spawned below the edict whose think spawned it (RUN_EDICT) has had its
    -- turn this frame, and first moves in the next
    IF (NEW.edict < COALESCE(CAST(RDB$GET_CONTEXT('USER_TRANSACTION', 'RUN_EDICT') AS INTEGER), 0)) THEN
      NEW.hold_tic = (SELECT g.tic FROM game g WHERE g.id = 1);
  END
END^

CREATE OR ALTER TRIGGER ents_ed_free FOR ents ACTIVE AFTER DELETE
AS
BEGIN
  IF (OLD.edict > 1 AND RDB$GET_CONTEXT('USER_TRANSACTION', 'EDICTS_OFF') IS NULL
      AND EXISTS (SELECT 1 FROM game g WHERE g.id = 1 AND g.qc_mode = 0)) THEN
  BEGIN
    EXECUTE PROCEDURE ed_free(OLD.edict);
    -- a monster's goalentity is an edict: when what it went for goes (HuntTarget's enemy, a lava ball), it goes for
    -- whatever takes that edict next (-edict: move_to_goal looks it up)
    UPDATE ents e SET e.goal_id = -OLD.edict
     WHERE e.mtype IS NOT NULL AND (e.goal_id = OLD.id OR (e.goal_id IS NULL AND e.enemy_id = OLD.id));
  END
END^

CREATE OR ALTER PROCEDURE remove_ent (eid INTEGER)
AS
BEGIN
  DELETE FROM ents e WHERE e.id = :eid;
  UPDATE ents e SET e.enemy_id = NULL WHERE e.enemy_id = :eid;
END^

-- setmodel(): for brush models also setsize() from the model's bounds
CREATE OR ALTER PROCEDURE set_model (eid INTEGER, name VARCHAR(64))
AS
DECLARE mid INTEGER; DECLARE kind CHAR(1);
DECLARE a DOUBLE PRECISION; DECLARE b DOUBLE PRECISION; DECLARE c DOUBLE PRECISION;
DECLARE d DOUBLE PRECISION; DECLARE e_ DOUBLE PRECISION; DECLARE f DOUBLE PRECISION;
BEGIN
  SELECT FIRST 1 m.id, m.kind, m.minx, m.miny, m.minz, m.maxx, m.maxy, m.maxz FROM models m WHERE m.name = :name ORDER BY m.id DESC
    INTO mid, kind, a, b, c, d, e_, f;
  IF (mid IS NULL) THEN
  BEGIN
    UPDATE ents e SET e.model_id = NULL WHERE e.id = :eid;
    EXIT;
  END
  IF (kind = 'B') THEN
    UPDATE ents e SET e.model_id = :mid, e.minx = :a, e.miny = :b, e.minz = :c, e.maxx = :d, e.maxy = :e_, e.maxz = :f WHERE e.id = :eid;
  ELSE
    UPDATE ents e SET e.model_id = :mid WHERE e.id = :eid;
END^

CREATE OR ALTER PROCEDURE set_size (eid INTEGER, a DOUBLE PRECISION, b DOUBLE PRECISION, c DOUBLE PRECISION,
  d DOUBLE PRECISION, e_ DOUBLE PRECISION, f DOUBLE PRECISION)
AS
BEGIN
  UPDATE ents e SET e.minx = :a, e.miny = :b, e.minz = :c, e.maxx = :d, e.maxy = :e_, e.maxz = :f WHERE e.id = :eid;
END^

-- SetMovedir: angle -1 up, -2 down, else a yaw
CREATE OR ALTER PROCEDURE movedir (angle DOUBLE PRECISION) RETURNS (dx DOUBLE PRECISION, dy DOUBLE PRECISION, dz DOUBLE PRECISION)
AS
BEGIN
  dx = 0; dy = 0; dz = 0;
  IF (angle = -1) THEN dz = 1;
  ELSE IF (angle = -2) THEN dz = -1;
  ELSE
  BEGIN
    dx = COS(COALESCE(angle, 0) * 0.0174532925e0);
    dy = SIN(COALESCE(angle, 0) * 0.0174532925e0);
  END
  SUSPEND;
END^

-- droptofloor(): settle an item or monster onto the ground below
CREATE OR ALTER PROCEDURE drop_to_floor (eid INTEGER)
AS
DECLARE px DOUBLE PRECISION; DECLARE py DOUBLE PRECISION; DECLARE pz DOUBLE PRECISION;
DECLARE mnx DOUBLE PRECISION; DECLARE mny DOUBLE PRECISION; DECLARE mnz DOUBLE PRECISION;
DECLARE mxx DOUBLE PRECISION; DECLARE mxy DOUBLE PRECISION; DECLARE mxz DOUBLE PRECISION;
DECLARE f DOUBLE PRECISION; DECLARE ex DOUBLE PRECISION; DECLARE ey DOUBLE PRECISION; DECLARE ez DOUBLE PRECISION;
DECLARE nx DOUBLE PRECISION; DECLARE ny DOUBLE PRECISION; DECLARE nz DOUBLE PRECISION;
DECLARE als SMALLINT; DECLARE sts SMALLINT; DECLARE io SMALLINT; DECLARE iw SMALLINT; DECLARE hit INTEGER;
BEGIN
  SELECT e.x, e.y, e.z, e.minx, e.miny, e.minz, e.maxx, e.maxy, e.maxz FROM ents e WHERE e.id = :eid
    INTO px, py, pz, mnx, mny, mnz, mxx, mxy, mxz;
  -- PF_droptofloor: 256 down, MOVE_NORMAL (monsters stop it too); no floor, or starting inside something, leaves it
  EXECUTE PROCEDURE trace_move(eid, mnx, mny, mnz, mxx, mxy, mxz, px, py, pz, px, py, pz - 256, 0)
    RETURNING_VALUES f, ex, ey, ez, nx, ny, nz, als, sts, io, iw, hit;
  IF (f < 1 AND als = 0) THEN
    UPDATE ents e SET e.z = :ez, e.flags = BIN_OR(e.flags, 512) WHERE e.id = :eid;
  EXECUTE PROCEDURE link_ent(eid);
END^

-- PlaceItem, an item's think 0.2 s in, in its turn: FL_ITEM (wide), a trigger, tossed, 6 units up and dropped to the
-- floor, monsters and missiles in the way too; one that cannot ("Bonus item fell out of level": no floor, or starting
-- inside something) is removed
CREATE OR ALTER PROCEDURE place_item (eid INTEGER)
AS
BEGIN
  UPDATE ents e SET e.flags = 256, e.solid = 1, e.movetype = 6, e.vx = 0, e.vy = 0, e.vz = 0, e.z = e.z + 6 WHERE e.id = :eid;
  EXECUTE PROCEDURE drop_to_floor(eid);
  DELETE FROM ents e WHERE e.id = :eid AND BIN_AND(e.flags, 512) = 0;
END^

-- SUB_CalcMove: start moving a pusher toward a destination
CREATE OR ALTER PROCEDURE calc_move (eid INTEGER, tx DOUBLE PRECISION, ty DOUBLE PRECISION, tz DOUBLE PRECISION,
  spd DOUBLE PRECISION, done VARCHAR(24))
AS
DECLARE px DOUBLE PRECISION; DECLARE py DOUBLE PRECISION; DECLARE pz DOUBLE PRECISION; DECLARE lt DOUBLE PRECISION;
DECLARE len DOUBLE PRECISION; DECLARE tt DOUBLE PRECISION;
BEGIN
  -- (set moving after its turn in this frame's SV_Physics has passed: its ltime ran on then, as an idle pusher's does)
  IF (RDB$GET_CONTEXT('USER_TRANSACTION', 'PHYS_KE') IS NOT NULL) THEN
    UPDATE ents e SET e.ltime = e.ltime + 0.05e0, e.phys_tic = (SELECT g.tic FROM game g WHERE g.id = 1)
     WHERE e.id = :eid AND e.movetype = 7 AND COALESCE(e.edict, 2147483647) < CAST(RDB$GET_CONTEXT('USER_TRANSACTION', 'PHYS_KE') AS INTEGER)
       AND e.phys_tic IS DISTINCT FROM (SELECT g.tic FROM game g WHERE g.id = 1);
  SELECT e.x, e.y, e.z, e.ltime FROM ents e WHERE e.id = :eid INTO px, py, pz, lt;
  len = vlen(tx - px, ty - py, tz - pz);
  IF (spd <= 0) THEN spd = 100;
  tt = len / spd;
  IF (tt < 0.1e0) THEN
  BEGIN
    UPDATE ents e SET e.vx = 0, e.vy = 0, e.vz = 0, e.dstx = :tx, e.dsty = :ty, e.dstz = :tz,
           e.mv_done = :done, e.mv_time = :lt + 0.1e0, e.nextthink = NULL, e.think = NULL WHERE e.id = :eid;
    EXIT;
  END
  UPDATE ents e SET e.vx = (:tx - :px) / :tt, e.vy = (:ty - :py) / :tt, e.vz = (:tz - :pz) / :tt,
         e.dstx = :tx, e.dsty = :ty, e.dstz = :tz, e.mv_done = :done, e.mv_time = :lt + :tt, e.nextthink = NULL, e.think = NULL
   WHERE e.id = :eid;
END^

-- does the frame's function face the enemy (ai_face, ai_charge)?
CREATE OR ALTER FUNCTION frame_faces (mid INTEGER, frame INTEGER) RETURNS SMALLINT
AS
BEGIN
  RETURN IIF(EXISTS (SELECT 1 FROM models m JOIN face_frames f ON f.model = m.name WHERE m.id = :mid AND f.frame = :frame), 1, 0);
END^

-- a pain or death frame's step, as its frame function takes it (STEP_MOVES): ai_pain and ai_back walkmove back from
-- the facing, ai_forward along it, ai_painforward along ideal_yaw
CREATE OR ALTER PROCEDURE step_move (eid INTEGER)
AS
DECLARE k CHAR(1); DECLARE d DOUBLE PRECISION; DECLARE a DOUBLE PRECISION; DECLARE ok SMALLINT;
BEGIN
  SELECT f.kind, f.dist, IIF(f.kind = 'i', e.ideal_yaw, e.yaw + IIF(f.kind = 'b', 180, 0)) * 0.0174532925e0
    FROM ents e JOIN models m ON m.id = e.model_id JOIN frame_moves f ON f.model = m.name AND f.frame = e.frame
   WHERE e.id = :eid AND f.kind IS NOT NULL INTO k, d, a;
  IF (k IS NOT NULL) THEN ok = move_step(eid, COS(a) * d, SIN(a) * d, 0);
END^

-- ── bubbles and teleport fog (misc.qc, player.qc, triggers.qc) ─────────────────────────────────────
-- A bubble (make_bubbles, bubble_split, DeathBubblesSpawn): s_bubble.spr, MOVETYPE_NOCLIP, not solid, bobbing every
-- 0.5 s (bubble_bob); cnt counts its bobs
CREATE OR ALTER PROCEDURE spawn_bubble (x DOUBLE PRECISION, y DOUBLE PRECISION, z DOUBLE PRECISION,
  vx DOUBLE PRECISION, vy DOUBLE PRECISION, vz DOUBLE PRECISION, fr SMALLINT, cnt INTEGER)
AS
DECLARE b INTEGER;
BEGIN
  EXECUTE PROCEDURE spawn_ent('bubble', x, y, z) RETURNING_VALUES b;
  EXECUTE PROCEDURE set_model(b, 'progs/s_bubble.spr');
  UPDATE ents e SET e.movetype = 8, e.solid = 0, e.vx = :vx, e.vy = :vy, e.vz = :vz, e.frame = :fr, e.count_ = :cnt,
         e.minx = -8, e.miny = -8, e.minz = -8, e.maxx = 8, e.maxy = 8, e.maxz = 8, e.think = 'bubble_bob', e.nextthink = think_base() + 0.5e0
   WHERE e.id = :b;
  EXECUTE PROCEDURE link_ent(b);
END^

-- bubble_bob: the fourth bob splits it (bubble_split: a second bubble with its velocity, both on frame 1 and cnt 10,
-- and the first gone, its waterlevel never being 3: nothing works out a noclip thing's), the twentieth ends it; each
-- bob drifts it by three random()s (drawn by a bubble just removed too), kept within ±10 across and 10 to 30 up
CREATE OR ALTER PROCEDURE bubble_bob (eid INTEGER)
AS
DECLARE c INTEGER; DECLARE vx DOUBLE PRECISION; DECLARE vy DOUBLE PRECISION; DECLARE vz DOUBLE PRECISION;
DECLARE r1 DOUBLE PRECISION; DECLARE r2 DOUBLE PRECISION; DECLARE r3 DOUBLE PRECISION;
BEGIN
  UPDATE ents e SET e.count_ = e.count_ + 1 WHERE e.id = :eid RETURNING e.count_, e.vx, e.vy, e.vz INTO c, vx, vy, vz;
  IF (c = 4) THEN
  BEGIN
    EXECUTE PROCEDURE spawn_bubble((SELECT e.x FROM ents e WHERE e.id = :eid), (SELECT e.y FROM ents e WHERE e.id = :eid),
      (SELECT e.z FROM ents e WHERE e.id = :eid), vx, vy, vz, 1, 10);
    UPDATE ents e SET e.frame = 1, e.count_ = 10 WHERE e.id = :eid;
    c = 10;
    DELETE FROM ents e WHERE e.id = :eid AND e.waterlevel <> 3;
  END
  IF (c = 20) THEN DELETE FROM ents e WHERE e.id = :eid;
  r1 = vx + (-10 + rnd() * 20);
  r2 = vy + (-10 + rnd() * 20);
  r3 = vz + 10 + rnd() * 10;
  IF (r1 > 10) THEN r1 = 5;
  IF (r1 < -10) THEN r1 = -5;
  IF (r2 > 10) THEN r2 = 5;
  IF (r2 < -10) THEN r2 = -5;
  IF (r3 < 10) THEN r3 = 15;
  IF (r3 > 30) THEN r3 = 25;
  UPDATE ents e SET e.vx = :r1, e.vy = :r2, e.vz = :r3, e.think = 'bubble_bob', e.nextthink = think_base() + 0.5e0 WHERE e.id = :eid;
END^

-- make_bubbles (air_bubbles): a bubble rising at 15, the next 0.5 to 1.5 s later
CREATE OR ALTER PROCEDURE make_bubbles (eid INTEGER)
AS
BEGIN
  EXECUTE PROCEDURE spawn_bubble((SELECT e.x FROM ents e WHERE e.id = :eid), (SELECT e.y FROM ents e WHERE e.id = :eid),
    (SELECT e.z FROM ents e WHERE e.id = :eid), 0, 0, 15, 0, 0);
  UPDATE ents e SET e.think = 'make_bubbles', e.nextthink = think_base() + rnd() + 0.5e0 WHERE e.id = :eid;
END^

-- DeathBubbles(n): a spawner at the player that, every 0.1 s while the player is under water, lets out a bubble 24
-- above its origin, n in all (count_ the bubbles let out, dmg how many)
CREATE OR ALTER PROCEDURE death_bubbles (owner INTEGER, n INTEGER)
AS
DECLARE s INTEGER;
BEGIN
  EXECUTE PROCEDURE spawn_ent('bubble_spawner', (SELECT e.x FROM ents e WHERE e.id = :owner), (SELECT e.y FROM ents e WHERE e.id = :owner),
    (SELECT e.z FROM ents e WHERE e.id = :owner)) RETURNING_VALUES s;
  UPDATE ents e SET e.owner_id = :owner, e.count_ = 0, e.dmg = :n, e.think = 'death_bubbles', e.nextthink = think_base() + 0.1e0 WHERE e.id = :s;
END^

-- DeathBubblesSpawn: none once the player is out of the water (and the spawner then waits for good)
CREATE OR ALTER PROCEDURE death_bubbles_spawn (eid INTEGER)
AS
DECLARE own INTEGER; DECLARE x DOUBLE PRECISION; DECLARE y DOUBLE PRECISION; DECLARE z DOUBLE PRECISION;
BEGIN
  SELECT o.id, o.x, o.y, o.z FROM ents e JOIN ents o ON o.id = e.owner_id WHERE e.id = :eid AND o.waterlevel = 3 INTO own, x, y, z;
  IF (own IS NULL) THEN EXIT;
  EXECUTE PROCEDURE spawn_bubble(x, y, z + 24, 0, 0, 15, 0, 0);
  UPDATE ents e SET e.think = 'death_bubbles', e.nextthink = think_base() + 0.1e0, e.count_ = e.count_ + 1 WHERE e.id = :eid;
  DELETE FROM ents e WHERE e.id = :eid AND e.count_ >= e.dmg;
END^

-- spawn_tfog: the teleport's flash now (TE_TELEPORT), its sound 0.2 s later (play_teleport: random() × 5 picks one
-- of r_tele1 to r_tele5)
CREATE OR ALTER PROCEDURE spawn_tfog (x DOUBLE PRECISION, y DOUBLE PRECISION, z DOUBLE PRECISION)
AS
DECLARE s INTEGER;
BEGIN
  EXECUTE PROCEDURE spawn_ent('tfog', x, y, z) RETURNING_VALUES s;
  UPDATE ents e SET e.think = 'play_teleport', e.nextthink = think_base() + 0.2e0 WHERE e.id = :s;
  EXECUTE PROCEDURE fx(5, x, y, z, 0, 0, 0, 0);
END^

CREATE OR ALTER PROCEDURE play_teleport (eid INTEGER)
AS
DECLARE v DOUBLE PRECISION;
BEGIN
  v = rnd() * 5;
  EXECUTE PROCEDURE snd(eid, 2, 'misc/r_tele' || CAST(MINVALUE(1 + FLOOR(v), 5) AS INTEGER) || '.wav', 1, 1);
  DELETE FROM ents e WHERE e.id = :eid;
END^

SET TERM ; ^
