-- monsters.sql – ai.qc, fight.qc and the monsters' .qc files, plus the
-- per-tic driver (sv_main.c's SV_Physics) and level setup.

SET TERM ^ ;

CREATE OR ALTER PROCEDURE run_think (eid INTEGER, think VARCHAR(24)) AS BEGIN END^
CREATE OR ALTER PROCEDURE teleporttrain_next (eid INTEGER) AS BEGIN END^
CREATE OR ALTER PROCEDURE mover_blocked (eid INTEGER, other INTEGER) AS BEGIN END^

-- the current frame of an entity's animation
CREATE OR ALTER PROCEDURE set_anim (eid INTEGER, anim VARCHAR(16))
AS
DECLARE mid INTEGER; DECLARE ff INTEGER;
BEGIN
  SELECT e.model_id FROM ents e WHERE e.id = :eid INTO mid;
  SELECT a.first_frame FROM anims a WHERE a.model_id = :mid AND a.anim = :anim INTO ff;
  IF (ff IS NULL) THEN SELECT FIRST 1 a.first_frame FROM anims a WHERE a.model_id = :mid ORDER BY a.first_frame INTO ff;
  UPDATE ents e SET e.anim = :anim, e.anim_frame = 0, e.frame = COALESCE(:ff, 0) WHERE e.id = :eid;
END^

-- ChangeYaw: turn toward ideal_yaw by at most yaw_speed
CREATE OR ALTER PROCEDURE change_yaw (eid INTEGER)
AS
DECLARE cur DOUBLE PRECISION; DECLARE ideal DOUBLE PRECISION; DECLARE spd DOUBLE PRECISION; DECLARE mv DOUBLE PRECISION;
BEGIN
  -- (PF_changeyaw's anglemod: (int)(a * 65536 / 360) & 65535, the angle in 65536ths of a turn cut down, before the
  -- turn and after it, as QuakeC mode's builtin)
  SELECT BIN_AND(CAST(TRUNC(e.yaw * 65536 / 360) AS BIGINT), 65535) * 360.0e0 / 65536, e.ideal_yaw, e.yaw_speed FROM ents e WHERE e.id = :eid INTO cur, ideal, spd;
  IF (cur = ideal) THEN EXIT;
  mv = ideal - cur;
  IF (ideal > cur) THEN BEGIN IF (mv >= 180) THEN mv = mv - 360; END
  ELSE BEGIN IF (mv <= -180) THEN mv = mv + 360; END
  IF (mv > 0) THEN BEGIN IF (mv > spd) THEN mv = spd; END
  ELSE BEGIN IF (mv < -spd) THEN mv = -spd; END
  UPDATE ents e SET e.yaw = BIN_AND(CAST(TRUNC((:cur + :mv) * 65536 / 360) AS BIGINT), 65535) * 360.0e0 / 65536 WHERE e.id = :eid;
END^

CREATE OR ALTER FUNCTION facing_ideal (eid INTEGER) RETURNS SMALLINT
AS
DECLARE d DOUBLE PRECISION;
BEGIN
  SELECT anglemod(e.yaw - e.ideal_yaw) FROM ents e WHERE e.id = :eid INTO d;
  RETURN IIF(d > 45 AND d < 315, 0, 1);
END^

-- SV_StepDirection: turn to yaw and try to step dist that way
CREATE OR ALTER FUNCTION step_direction (eid INTEGER, yaw DOUBLE PRECISION, dist DOUBLE PRECISION) RETURNS SMALLINT
AS
DECLARE ox DOUBLE PRECISION; DECLARE oy DOUBLE PRECISION; DECLARE oz DOUBLE PRECISION; DECLARE d DOUBLE PRECISION;
BEGIN
  UPDATE ents e SET e.ideal_yaw = :yaw WHERE e.id = :eid;
  EXECUTE PROCEDURE change_yaw(eid);
  SELECT e.x, e.y, e.z FROM ents e WHERE e.id = :eid INTO ox, oy, oz;
  IF (move_step(eid, COS(yaw * 0.0174532925e0) * dist, SIN(yaw * 0.0174532925e0) * dist, 0) = 1) THEN
  BEGIN
    -- (the difference as it comes, not wrapped, as Quake has it: turning anticlockwise, the step is taken)
    SELECT e.yaw - e.ideal_yaw FROM ents e WHERE e.id = :eid INTO d;
    IF (d > 45 AND d < 315) THEN
    BEGIN
      -- not turned far enough, so don't take the step
      UPDATE ents e SET e.x = :ox, e.y = :oy, e.z = :oz WHERE e.id = :eid;
      EXECUTE PROCEDURE link_ent(eid);
    END
    RETURN 1;
  END
  RETURN 0;
END^

-- SV_NewChaseDir: pick a direction toward the goal, trying the sides
CREATE OR ALTER PROCEDURE new_chase_dir (eid INTEGER, goal INTEGER, dist DOUBLE PRECISION)
AS
DECLARE olddir DOUBLE PRECISION; DECLARE turnaround DOUBLE PRECISION;
DECLARE dx DOUBLE PRECISION; DECLARE dy DOUBLE PRECISION; DECLARE d1 DOUBLE PRECISION; DECLARE d2 DOUBLE PRECISION; DECLARE tdir DOUBLE PRECISION;
DECLARE nodir DOUBLE PRECISION = -1;
BEGIN
  SELECT anglemod(TRUNC(e.ideal_yaw / 45) * 45) FROM ents e WHERE e.id = :eid INTO olddir;
  turnaround = anglemod(olddir - 180);
  SELECT g.x - e.x, g.y - e.y FROM ents e CROSS JOIN ents g WHERE e.id = :eid AND g.id = :goal INTO dx, dy;
  IF (dx IS NULL) THEN EXIT;
  d1 = IIF(dx > 10, 0, IIF(dx < -10, 180, nodir));
  d2 = IIF(dy < -10, 270, IIF(dy > 10, 90, nodir));
  -- try direct route
  IF (d1 <> nodir AND d2 <> nodir) THEN
  BEGIN
    tdir = IIF(d1 = 0, IIF(d2 = 90, 45, 315), IIF(d2 = 90, 135, 215));
    IF (tdir <> turnaround AND step_direction(eid, tdir, dist) = 1) THEN EXIT;
  END
  -- try other directions
  IF (rnd() < 0.5e0 OR ABS(TRUNC(dy)) > ABS(TRUNC(dx))) THEN BEGIN tdir = d1; d1 = d2; d2 = tdir; END
  IF (d1 <> nodir AND d1 <> turnaround AND step_direction(eid, d1, dist) = 1) THEN EXIT;
  IF (d2 <> nodir AND d2 <> turnaround AND step_direction(eid, d2, dist) = 1) THEN EXIT;
  -- there is no direct path to the player, so pick another direction
  IF (olddir <> nodir AND step_direction(eid, olddir, dist) = 1) THEN EXIT;
  tdir = IIF(rnd() < 0.5e0, 0, 315);
  d1 = 0;
  WHILE (d1 < 8) DO
  BEGIN
    d2 = anglemod(tdir + IIF(tdir = 0, 45, -45) * d1);
    IF (d2 <> turnaround AND step_direction(eid, d2, dist) = 1) THEN EXIT;
    d1 = d1 + 1;
  END
  IF (turnaround <> nodir AND step_direction(eid, turnaround, dist) = 1) THEN EXIT;
  UPDATE ents e SET e.ideal_yaw = :olddir WHERE e.id = :eid;     -- can't move
  -- SV_FixCheckBottom: with a bridge pulled out from under it, it may have no standing place at all
  IF (check_bottom(eid) = 0) THEN UPDATE ents e SET e.flags = BIN_OR(e.flags, 1024) WHERE e.id = :eid;
END^

-- SV_MoveToGoal (its steps touch no triggers: move_to_goal does, once, where the move ends)
CREATE OR ALTER PROCEDURE move_to_goal_steps (eid INTEGER, dist DOUBLE PRECISION)
AS
DECLARE goal INTEGER; DECLARE flags INTEGER; DECLARE iy DOUBLE PRECISION; DECLARE close_ SMALLINT = 0; DECLARE enemy INTEGER;
DECLARE m DOUBLE PRECISION;
BEGIN
  SELECT COALESCE(e.goal_id, e.enemy_id), e.flags, e.ideal_yaw, e.enemy_id FROM ents e WHERE e.id = :eid INTO goal, flags, iy, enemy;
  IF (BIN_AND(flags, 512 + 1 + 2) = 0) THEN EXIT;              -- in the air
  -- (a goal gone: the edict it had, whoever has it now; none, and the move steps on along ideal_yaw)
  IF (goal < 0) THEN goal = COALESCE((SELECT FIRST 1 g.id FROM ents g WHERE g.edict = -:goal), goal);
  IF (goal IS NULL) THEN EXIT;
  -- SV_CloseEnough: the boxes within dist, each as SV_LinkEdict pads it (absmin/absmax: a unit, an item 15); with an
  -- enemy, any enemy, a goal that close ends the move
  SELECT IIF(BIN_AND(e.flags, 256) <> 0, 15, 1) + IIF(BIN_AND(g.flags, 256) <> 0, 15, 1) + :dist FROM ents e CROSS JOIN ents g
    WHERE e.id = :eid AND g.id = :goal INTO m;
  SELECT 1 FROM ents e CROSS JOIN ents g WHERE e.id = :eid AND g.id = :goal
     AND g.x + g.minx <= e.x + e.maxx + :m AND g.x + g.maxx >= e.x + e.minx - :m
     AND g.y + g.miny <= e.y + e.maxy + :m AND g.y + g.maxy >= e.y + e.miny - :m
     AND g.z + g.minz <= e.z + e.maxz + :m AND g.z + g.maxz >= e.z + e.minz - :m INTO close_;
  IF (close_ = 1 AND COALESCE(enemy, 0) > 0) THEN EXIT;
  IF (FLOOR(rnd() * 4) = 1 OR step_direction(eid, iy, dist) = 0) THEN
    EXECUTE PROCEDURE new_chase_dir(eid, goal, dist);
END^

-- movetogoal(dist): SV_MoveToGoal, then the triggers where it ended (SV_StepDirection's SV_LinkEdict(ent, true) after
-- the step it took or took back: not at a step tried and undone), as QuakeC mode does it
CREATE OR ALTER PROCEDURE move_to_goal (eid INTEGER, dist DOUBLE PRECISION)
AS
DECLARE ctx INTEGER;
BEGIN
  IF (NOT EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND BIN_AND(e.flags, 512 + 1 + 2) <> 0)) THEN EXIT;
  ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'MTG', 1);
  EXECUTE PROCEDURE move_to_goal_steps(eid, dist);
  ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'MTG', NULL);
  EXECUTE PROCEDURE monster_touch_triggers(eid);
END^

-- FindTarget: can this monster see the player?
CREATE OR ALTER FUNCTION find_target (eid INTEGER) RETURNS INTEGER
AS
DECLARE pe INTEGER; DECLARE r INTEGER; DECLARE inv DOUBLE PRECISION; DECLARE sh DOUBLE PRECISION;
DECLARE client INTEGER; DECLARE se INTEGER; DECLARE set_ DOUBLE PRECISION; DECLARE sf INTEGER; DECLARE en INTEGER;
DECLARE cen INTEGER; DECLARE cfl INTEGER; DECLARE t DOUBLE PRECISION; DECLARE pvs VARCHAR(8192) CHARACTER SET OCTETS; DECLARE cl INTEGER;
BEGIN
  -- FindTarget: the monster that saw the player in the last 0.1 s (sight_entity), unless this one waits in ambush
  -- (spawnflags & 3); else the player, if this monster's leaf is in the PVS of the player's eye (checkclient: that leaf
  -- is found every 0.1 s, so a player who has just moved is seen from where it stood)
  t = now_();
  pe = player_ent();
  SELECT g.sight_entity, g.sight_entity_time FROM game g WHERE g.id = 1 INTO se, set_;
  SELECT e.spawnflags, e.enemy_id FROM ents e WHERE e.id = :eid INTO sf, en;
  IF (set_ >= t - 0.1e0 AND BIN_AND(COALESCE(sf, 0), 3) = 0 AND se IS NOT NULL AND EXISTS (SELECT 1 FROM ents e WHERE e.id = :se)) THEN
  BEGIN
    client = se;
    SELECT e.enemy_id FROM ents e WHERE e.id = :se INTO cen;
    IF (cen IS NOT DISTINCT FROM en) THEN RETURN 0;
  END
  ELSE
  BEGIN
    SELECT g.check_time, g.check_leaf FROM game g WHERE g.id = 1 INTO sh, cl;
    IF (sh IS NULL OR t - sh >= 0.1e0 OR t < sh) THEN
    BEGIN
      SELECT point_leaf(e.x, e.y, e.z + p.view_ofs) FROM ents e CROSS JOIN player p WHERE e.id = :pe AND p.id = 1 INTO cl;
      UPDATE game g SET g.check_time = :t, g.check_leaf = :cl WHERE g.id = 1;
    END
    SELECT l.pvs FROM leaves l WHERE l.id = :cl INTO pvs;
    IF (pvs_visible(pvs, (SELECT e.leaf FROM ents e WHERE e.id = :eid)) = 0) THEN RETURN 0;
    IF ((SELECT e.health FROM ents e WHERE e.id = :pe) <= 0) THEN RETURN 0;
    client = pe;
  END
  IF (client IS NOT DISTINCT FROM en) THEN RETURN 0;
  SELECT e.flags FROM ents e WHERE e.id = :client INTO cfl;
  IF (BIN_AND(cfl, 128) <> 0) THEN RETURN 0;                       -- FL_NOTARGET
  IF (client = pe) THEN SELECT p.invisible_finished, p.show_hostile FROM player p WHERE p.id = 1 INTO inv, sh;
  ELSE SELECT e.show_hostile FROM ents e WHERE e.id = :client INTO sh;
  IF (client = pe AND inv > t) THEN RETURN 0;                       -- IT_INVISIBILITY: not seen at all
  r = ent_range(eid, client);
  IF (r = 3) THEN RETURN 0;
  IF (visible(eid, client) = 0) THEN RETURN 0;
  IF (r = 1) THEN BEGIN IF (sh < t AND infront(eid, client) = 0) THEN RETURN 0; END
  ELSE IF (r = 2) THEN BEGIN IF (infront(eid, client) = 0) THEN RETURN 0; END
  -- got one: a monster seen is the way to its enemy, which must be the player
  IF (client <> pe) THEN
  BEGIN
    IF (cen IS DISTINCT FROM pe) THEN RETURN 0;
    client = cen;
  END
  RETURN client;
END^

-- FoundTarget / HuntTarget: the enemy (the player it saw, or whoever hurt it), the sight sound, the
-- run, and a second before the first attack
CREATE OR ALTER PROCEDURE found_target (eid INTEGER, enemy INTEGER)
AS
DECLARE s VARCHAR(64); DECLARE run_ VARCHAR(16); DECLARE fr INTEGER;
BEGIN
  SELECT t.sight_snd, t.run_anim FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid INTO s, run_;
  -- FoundTarget: with the player for its enemy, the monster is the sight_entity a moment (others that see it wake),
  -- and its show_hostile is a second on; QuakeC's time (think_base: woken by the player's shot, the frame's start)
  IF (enemy = player_ent()) THEN UPDATE game g SET g.sight_entity = :eid, g.sight_entity_time = think_base() WHERE g.id = 1;
  UPDATE ents e SET e.show_hostile = think_base() + 1 WHERE e.id = :eid;
  EXECUTE PROCEDURE snd(eid, 2, s, 1, 1);
  UPDATE ents e SET e.enemy_id = :enemy, e.goal_id = NULL, e.st = 'run', e.search_time = think_base() + 5,
         e.attack_finished = IIF(nightmare() = 1, e.attack_finished, think_base() + 1) WHERE e.id = :eid;   -- SUB_AttackFinished
  -- HuntTarget: ideal_yaw toward the enemy (the run's movetogoal steps that way), think = th_run 0.1 s on (a pain's
  -- next frame put off: woken by the player's shot, from the frame's start), so the run's first frame comes with the
  -- next think; until then the frame stays
  UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT n.x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT n.y FROM ents n WHERE n.id = :enemy) - e.y),
         e.nextthink = think_base() + 0.1e0 WHERE e.id = :eid;
  SELECT e.frame FROM ents e WHERE e.id = :eid INTO fr;
  EXECUTE PROCEDURE set_anim(eid, run_);
  UPDATE ents e SET e.frame = :fr, e.anim_frame = COALESCE((SELECT a.frame_count - 1 FROM anims a WHERE a.model_id = e.model_id AND a.anim = :run_), 0) WHERE e.id = :eid;
END^

-- th_melee / th_missile called at once (CheckAttack's and SoldierCheckAttack's way): the attack's animation and its
-- starting sound, without waiting to face the enemy as ai_run_melee and ai_run_missile do
CREATE OR ALTER PROCEDURE start_attack (eid INTEGER, melee SMALLINT)
AS
DECLARE a VARCHAR(16); DECLARE ss VARCHAR(64); DECLARE mt VARCHAR(16); DECLARE mid INTEGER; DECLARE fmv DOUBLE PRECISION;
DECLARE r DOUBLE PRECISION; DECLARE hp INTEGER; DECLARE fr INTEGER;
BEGIN
  SELECT IIF(:melee = 1, t.melee_anim, t.missile_anim), IIF(:melee = 1, t.melee_start_snd, t.missile_start_snd), e.mtype, e.model_id, e.health
    FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid INTO a, ss, mt, mid, hp;
  -- th_melee's choice: ogre_melee smashes when random() > 0.5, else swings; sham_melee smashes above 0.6 (or at full
  -- health), swings right above 0.3, else left
  IF (melee = 1 AND mt = 'ogre') THEN a = TRIM(IIF(rnd() > 0.5e0, 'smash', 'swing'));
  ELSE IF (melee = 1 AND mt = 'shambler') THEN
  BEGIN
    r = rnd();
    a = TRIM(IIF(r > 0.6e0 OR hp = 600, 'smash', IIF(r > 0.3e0, 'swingr', 'swingl')));
  END
  -- zombie_missile: random() below 0.3 throws from atta, below 0.6 from attb, else from attc
  ELSE IF (melee = 0 AND mt = 'zombie') THEN
  BEGIN
    r = rnd();
    a = TRIM(IIF(r < 0.3e0, 'atta', IIF(r < 0.6e0, 'attb', 'attc')));
  END
  -- knight_attack: closer than 80 eye to eye it stands and swings (knight_atk1), else it runs at the enemy, swinging as
  -- it passes (knight_runatk1, whose sword sound is the first random draw)
  ELSE IF (melee = 1 AND mt = 'knight') THEN
  BEGIN
    SELECT vlen(b.x - a.x, b.y - a.y, b.z + eye_height(b.id) - a.z - eye_height(a.id)) FROM ents a JOIN ents b ON b.id = a.enemy_id WHERE a.id = :eid INTO r;
    IF (r >= 80) THEN
    BEGIN
      a = 'runattack';
      ss = TRIM(IIF(rnd() > 0.5e0, 'knight/sword2.wav', 'knight/sword1.wav'));
    END
  END
  UPDATE ents e SET e.st = TRIM(IIF(:melee = 1, 'melee', 'missile')), e.attack_state = 1 WHERE e.id = :eid;
  EXECUTE PROCEDURE set_anim(eid, a);
  IF (ss IS NOT NULL) THEN EXECUTE PROCEDURE snd(eid, 1, ss, 1, 1);
  -- Wiz_StartFast (wiz_fast1): two shooters by its sides, 30 up and 14 ahead (makevectors(self.angles)), the left one
  -- firing in 0.3 s, the right one in 0.8 s (wiz_fastfire); each aims 13 units off the enemy, to its own side
  -- the first frame's function runs now (th_melee calls it): its ai_charge, ai_face then the step
  fr = (SELECT e.frame FROM ents e WHERE e.id = :eid);
  fmv = frame_move(mid, fr, NULL);
  IF (fmv IS NOT NULL OR frame_faces(mid, fr) = 1) THEN
  BEGIN
    UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT n.x FROM ents n WHERE n.id = e.enemy_id) - e.x, (SELECT n.y FROM ents n WHERE n.id = e.enemy_id) - e.y)
     WHERE e.id = :eid AND e.enemy_id IS NOT NULL;
    EXECUTE PROCEDURE change_yaw(eid);
    IF (fmv IS NOT NULL) THEN EXECUTE PROCEDURE move_to_goal(eid, fmv);
  END
  -- (wiz_fast1: ai_face, then Wiz_StartFast with the yaw it turned to)
  IF (melee = 0 AND mt = 'wizard') THEN
  BEGIN
    SELECT e.yaw * 0.0174532925e0 FROM ents e WHERE e.id = :eid INTO r;
    EXECUTE PROCEDURE mv_set(0, r / 0.0174532925e0);
    INSERT INTO ents (id, classname, x, y, z, owner_id, enemy_id, dstx, dsty, think, nextthink)
      SELECT NEXT VALUE FOR ent_seq, 'wiz_fastfire', e.x + COS(:r) * 14 + SIN(:r) * 14, e.y + SIN(:r) * 14 - COS(:r) * 14, e.z + 30, e.id, e.enemy_id,
             SIN(:r), -COS(:r), 'wiz_fastfire', now_() + 0.8e0 FROM ents e WHERE e.id = :eid;
    INSERT INTO ents (id, classname, x, y, z, owner_id, enemy_id, dstx, dsty, think, nextthink)
      SELECT NEXT VALUE FOR ent_seq, 'wiz_fastfire', e.x + COS(:r) * 14 - SIN(:r) * 14, e.y + SIN(:r) * 14 + COS(:r) * 14, e.z + 30, e.id, e.enemy_id,
             -SIN(:r), COS(:r), 'wiz_fastfire', now_() + 0.3e0 FROM ents e WHERE e.id = :eid;
  END
END^

-- ai_run_slide: face the enemy (ideal_yaw = enemy_yaw, as the last ai_run worked it out), then walkmove(ideal_yaw ± 90,
-- movedist), the other way if that side is blocked
CREATE OR ALTER PROCEDURE ai_run_slide (eid INTEGER, dist DOUBLE PRECISION, ey DOUBLE PRECISION)
AS
DECLARE d DOUBLE PRECISION; DECLARE l SMALLINT; DECLARE ok SMALLINT;
BEGIN
  UPDATE ents e SET e.ideal_yaw = :ey WHERE e.id = :eid;
  EXECUTE PROCEDURE change_yaw(eid);
  SELECT e.ideal_yaw, e.lefty FROM ents e WHERE e.id = :eid INTO d, l;
  IF (move_step(eid, COS((d + IIF(l = 1, 90, -90)) * 0.0174532925e0) * dist, SIN((d + IIF(l = 1, 90, -90)) * 0.0174532925e0) * dist, 0) = 0) THEN
  BEGIN
    UPDATE ents e SET e.lefty = 1 - e.lefty WHERE e.id = :eid;
    ok = move_step(eid, COS((d - IIF(l = 1, 90, -90)) * 0.0174532925e0) * dist, SIN((d - IIF(l = 1, 90, -90)) * 0.0174532925e0) * dist, 0);
  END
END^

-- CheckAnyAttack (ai.qc): nothing without sight of the enemy; then the monster's own check: SoldierCheckAttack,
-- OgreCheckAttack, ShamCheckAttack, DemonCheckAttack, DogCheckAttack, WizardCheckAttack, else CheckAttack (fight.qc).
-- attack_state: 1 AS_STRAIGHT, 2 AS_SLIDING, 3 AS_MELEE, 4 AS_MISSILE (begun by ai_run once facing the enemy).
-- SUB_AttackFinished leaves attack_finished alone on nightmare.
CREATE OR ALTER FUNCTION check_attack (eid INTEGER) RETURNS SMALLINT
AS
DECLARE enemy INTEGER; DECLARE r INTEGER; DECLARE has_melee SMALLINT; DECLARE has_missile SMALLINT; DECLARE af DOUBLE PRECISION;
DECLARE chance DOUBLE PRECISION; DECLARE mt VARCHAR(16); DECLARE t DOUBLE PRECISION; DECLARE nm SMALLINT;
DECLARE x1 DOUBLE PRECISION; DECLARE y1 DOUBLE PRECISION; DECLARE z1 DOUBLE PRECISION; DECLARE x2 DOUBLE PRECISION; DECLARE y2 DOUBLE PRECISION; DECLARE z2 DOUBLE PRECISION;
DECLARE f DOUBLE PRECISION; DECLARE ex DOUBLE PRECISION; DECLARE ey DOUBLE PRECISION; DECLARE ez DOUBLE PRECISION;
DECLARE nx DOUBLE PRECISION; DECLARE ny DOUBLE PRECISION; DECLARE nz DOUBLE PRECISION;
DECLARE als SMALLINT; DECLARE sts SMALLINT; DECLARE io SMALLINT; DECLARE iw SMALLINT; DECLARE hit INTEGER; DECLARE d DOUBLE PRECISION;
DECLARE clear_ SMALLINT; DECLARE sz1 DOUBLE PRECISION; DECLARE sz2 DOUBLE PRECISION; DECLARE ez1 DOUBLE PRECISION; DECLARE ez2 DOUBLE PRECISION;
BEGIN
  SELECT e.enemy_id, IIF(t.melee_anim IS NULL, 0, 1), IIF(t.missile_anim IS NULL, 0, 1), e.attack_finished, e.mtype
    FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid INTO enemy, has_melee, has_missile, af, mt;
  IF (enemy IS NULL) THEN RETURN 0;
  IF (visible(eid, enemy) = 0) THEN RETURN 0;                  -- enemy_vis
  t = now_(); nm = nightmare();
  r = ent_range(eid, enemy);
  -- the shot's line, eye to eye: clear (it ends on the enemy) and not across a liquid's surface; a line that meets nothing
  -- is not clear (trace_ent is the world, not the enemy: one lying down, not solid, is out of reach)
  SELECT e.x, e.y, e.z + eye_height(e.id), e.z + e.minz, e.z + e.maxz FROM ents e WHERE e.id = :eid INTO x1, y1, z1, sz1, sz2;
  SELECT e.x, e.y, e.z + eye_height(e.id), e.z + e.minz, e.z + e.maxz FROM ents e WHERE e.id = :enemy INTO x2, y2, z2, ez1, ez2;
  EXECUTE PROCEDURE trace_move(eid, 0, 0, 0, 0, 0, 0, x1, y1, z1, x2, y2, z2, 0)
    RETURNING_VALUES f, ex, ey, ez, nx, ny, nz, als, sts, io, iw, hit;
  clear_ = IIF(hit = enemy AND NOT (io = 1 AND iw = 1), 1, 0);

  IF (mt = 'army') THEN
  BEGIN
    IF (clear_ = 0 OR t < af OR r = 3) THEN RETURN 0;
    chance = DECODE(r, 0, 0.9e0, 1, 0.4e0, 2, 0.05e0, 0);
    IF (rnd() >= chance) THEN RETURN 0;
    EXECUTE PROCEDURE start_attack(eid, 0);
    UPDATE ents e SET e.attack_finished = IIF(:nm = 1, e.attack_finished, :t + 1 + rnd()) WHERE e.id = :eid;
    IF (rnd() < 0.3e0) THEN UPDATE ents e SET e.lefty = 1 - e.lefty WHERE e.id = :eid;
    RETURN 1;
  END
  IF (mt IN ('ogre', 'shambler')) THEN
  BEGIN
    IF (r = 0 AND can_damage(enemy, eid) = 1) THEN
    BEGIN
      UPDATE ents e SET e.attack_state = 3 WHERE e.id = :eid;
      RETURN 1;
    END
    IF (t < af) THEN RETURN 0;
    IF (mt = 'shambler' AND vlen(x2 - x1, y2 - y1, z2 - z1) > 600) THEN RETURN 0;
    IF (clear_ = 0 OR r = 3) THEN RETURN 0;
    -- (OgreCheckAttack works out a chance by range and never uses it: the ogre always throws)
    UPDATE ents e SET e.attack_state = 4,
      e.attack_finished = IIF(:nm = 1, e.attack_finished, :t + IIF(:mt = 'ogre', 1 + 2 * rnd(), 2 + 2 * rnd())) WHERE e.id = :eid;
    RETURN 1;
  END
  IF (mt IN ('demon1', 'dog')) THEN
  BEGIN
    IF (r = 0) THEN
    BEGIN
      UPDATE ents e SET e.attack_state = 3 WHERE e.id = :eid;
      RETURN 1;
    END
    -- the jump: the heights overlapping (between a quarter and three quarters of the enemy's), 80 to 150 across
    -- for the dog, from 100 for the fiend (past 200 one time in ten)
    IF (sz1 > ez1 + 0.75e0 * (ez2 - ez1) OR sz2 < ez1 + 0.25e0 * (ez2 - ez1)) THEN RETURN 0;
    SELECT vlen(b.x - a.x, b.y - a.y, 0) FROM ents a CROSS JOIN ents b WHERE a.id = :eid AND b.id = :enemy INTO d;
    IF (mt = 'dog' AND (d < 80 OR d > 150)) THEN RETURN 0;
    IF (mt = 'demon1' AND (d < 100 OR (d > 200 AND rnd() < 0.9e0))) THEN RETURN 0;
    UPDATE ents e SET e.attack_state = 4 WHERE e.id = :eid;
    IF (mt = 'demon1') THEN EXECUTE PROCEDURE snd(eid, 2, 'demon/djump.wav', 1, 1);
    RETURN 1;
  END
  IF (mt = 'wizard') THEN
  BEGIN
    -- WizardCheckAttack: out of reach or without a clear shot it goes straight at the enemy, near it slides; each
    -- change of mind enters its run (wiz_run1, wiz_side1) at once
    IF (t < af) THEN RETURN 0;
    SELECT e.attack_state FROM ents e WHERE e.id = :eid INTO nm;
    IF (r = 3 OR hit IS DISTINCT FROM enemy) THEN
    BEGIN
      IF (nm <> 1) THEN
      BEGIN
        UPDATE ents e SET e.attack_state = 1 WHERE e.id = :eid;
        EXECUTE PROCEDURE wizard_enter_run(eid, 0);
      END
      RETURN 0;
    END
    chance = DECODE(r, 0, 0.9e0, 1, 0.6e0, 2, 0.2e0, 0);
    IF (rnd() < chance) THEN
    BEGIN
      UPDATE ents e SET e.attack_state = 4 WHERE e.id = :eid;
      RETURN 1;
    END
    IF (r = 2 AND nm <> 1) THEN
    BEGIN
      UPDATE ents e SET e.attack_state = 1 WHERE e.id = :eid;
      EXECUTE PROCEDURE wizard_enter_run(eid, 0);
    END
    ELSE IF (r <> 2 AND nm <> 2) THEN
    BEGIN
      UPDATE ents e SET e.attack_state = 2 WHERE e.id = :eid;
      EXECUTE PROCEDURE wizard_enter_run(eid, 1);
    END
    RETURN 0;
  END
  -- CheckAttack
  IF (clear_ = 0) THEN RETURN 0;
  IF (r = 0 AND has_melee = 1) THEN
  BEGIN
    EXECUTE PROCEDURE start_attack(eid, 1);
    RETURN 1;
  END
  IF (has_missile = 0 OR t < af OR r = 3) THEN RETURN 0;
  IF (r = 0) THEN
  BEGIN
    chance = 0.9e0;
    UPDATE ents e SET e.attack_finished = 0 WHERE e.id = :eid;
  END
  ELSE IF (r = 1) THEN chance = IIF(has_melee = 1, 0.2e0, 0.4e0);
  ELSE IF (r = 2) THEN chance = IIF(has_melee = 1, 0.05e0, 0.1e0);
  ELSE chance = 0;
  IF (rnd() >= chance) THEN RETURN 0;
  EXECUTE PROCEDURE start_attack(eid, 0);
  UPDATE ents e SET e.attack_finished = IIF(:nm = 1, e.attack_finished, :t + 2 * rnd()) WHERE e.id = :eid;
  RETURN 1;
END^

-- a monster's missile at the frame that fires
CREATE OR ALTER PROCEDURE monster_missile (eid INTEGER)
AS
DECLARE mk VARCHAR(16); DECLARE enemy INTEGER; DECLARE asnd VARCHAR(64);
DECLARE x1 DOUBLE PRECISION; DECLARE y1 DOUBLE PRECISION; DECLARE z1 DOUBLE PRECISION; DECLARE yaw DOUBLE PRECISION;
DECLARE x2 DOUBLE PRECISION; DECLARE y2 DOUBLE PRECISION; DECLARE z2 DOUBLE PRECISION;
DECLARE dx DOUBLE PRECISION; DECLARE dy DOUBLE PRECISION; DECLARE dz DOUBLE PRECISION; DECLARE dl DOUBLE PRECISION;
DECLARE evx DOUBLE PRECISION; DECLARE evy DOUBLE PRECISION; DECLARE evz DOUBLE PRECISION;
DECLARE f DOUBLE PRECISION; DECLARE hx DOUBLE PRECISION; DECLARE hy DOUBLE PRECISION; DECLARE hz DOUBLE PRECISION;
DECLARE nx DOUBLE PRECISION; DECLARE ny DOUBLE PRECISION; DECLARE nz DOUBLE PRECISION;
DECLARE als SMALLINT; DECLARE sts SMALLINT; DECLARE io SMALLINT; DECLARE iw SMALLINT; DECLARE hit INTEGER; DECLARE g INTEGER; DECLARE leap_up DOUBLE PRECISION; DECLARE leap_spd DOUBLE PRECISION;
BEGIN
  SELECT t.missile_kind, e.enemy_id, t.attack_snd, e.x, e.y, e.z, e.yaw, t.leap_up, t.leap_speed FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid
    INTO mk, enemy, asnd, x1, y1, z1, yaw, leap_up, leap_spd;
  IF (enemy IS NULL) THEN EXIT;
  SELECT e.x, e.y, e.z, e.vx, e.vy, e.vz FROM ents e WHERE e.id = :enemy INTO x2, y2, z2, evx, evy, evz;
  IF (x2 IS NULL) THEN EXIT;
  IF (mk = 'shotgun') THEN
  BEGIN
    -- army_fire's own ai_face first (army_atk5 has faced once already)
    UPDATE ents e SET e.ideal_yaw = vectoyaw(:x2 - e.x, :y2 - e.y) WHERE e.id = :eid;
    EXECUTE PROCEDURE change_yaw(eid);
    EXECUTE PROCEDURE snd(eid, 1, asnd, 1, 1);
    -- army_fire: at the enemy's origin less 0.2 s of its velocity (harder to hit dodging), from the grunt's origin
    dx = x2 - evx * 0.2e0 - x1; dy = y2 - evy * 0.2e0 - y1; dz = z2 - evz * 0.2e0 - z1; dl = vlen(dx, dy, dz);
    IF (dl > 0) THEN EXECUTE PROCEDURE fire_bullets(eid, 4, x1, y1, z1, dx / dl, dy / dl, dz / dl, 0.1e0, 0.1e0);
    UPDATE ents e SET e.effects = BIN_OR(e.effects, 2) WHERE e.id = :eid;   -- army_fire: EF_MUZZLEFLASH
  END
  ELSE IF (mk = 'grenade') THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 1, asnd, 1, 1);
    dx = x2 - x1; dy = y2 - y1; dz = z2 - z1; dl = vlen(dx, dy, dz);
    IF (dl = 0) THEN EXIT;
    -- OgreFireGrenade: normalize(enemy - origin) * 600 with velocity_z then set to 200, from the ogre's origin
    EXECUTE PROCEDURE mv_set(0, yaw);                      -- (its makevectors(self.angles))
    EXECUTE PROCEDURE launch_grenade(eid, x1, y1, z1, dx / dl * 600, dy / dl * 600, 200, 40, 'progs/grenade.mdl', 2.5e0);
  END
  ELSE IF (mk = 'wspike') THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 1, asnd, 1, 1);
    dx = x2 - x1; dy = y2 - y1; dz = z2 - z1;
    EXECUTE PROCEDURE launch_spike(eid, x1 + SIN(yaw * 0.0174532925e0) * 14, y1 - COS(yaw * 0.0174532925e0) * 14, z1 + 30, dx, dy, dz, 600, 'wizspike');
  END
  ELSE IF (mk = 'gib') THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 1, asnd, 1, 1);
    -- ZombieFireGrenade(st): from origin + st_x v_forward + st_y v_right + (st_z - 24) v_up (atta13 '-10 -22 30', attb14
    -- '-10 -24 29', attc12 '-12 -19 29'), normalize(enemy - org) * 600 with velocity_z then set to 200. Its makevectors
    -- comes after the origin is worked out, so the vectors are the ones left over: the frame's last makevectors (mv_set),
    -- PlayerPreThink's of the player's view unless a monster's came after it
    SELECT IIF(e.anim = 'attc', -12, -10), DECODE(e.anim, 'attb', -24, 'attc', -19, -22), IIF(e.anim = 'atta', 6, 5) FROM ents e WHERE e.id = :eid INTO f, nx, nz;
    SELECT p.pitch * 0.0174532925e0, e.yaw * 0.0174532925e0 FROM player p CROSS JOIN ents e WHERE p.id = 1 AND e.id = player_ent() INTO ny, yaw;
    IF (RDB$GET_CONTEXT('USER_TRANSACTION', 'MV_YAW') IS NOT NULL) THEN
    BEGIN
      ny = CAST(RDB$GET_CONTEXT('USER_TRANSACTION', 'MV_PITCH') AS DOUBLE PRECISION) * 0.0174532925e0;
      yaw = CAST(RDB$GET_CONTEXT('USER_TRANSACTION', 'MV_YAW') AS DOUBLE PRECISION) * 0.0174532925e0;
    END
    hx = x1 + COS(ny) * COS(yaw) * f + SIN(yaw) * nx + SIN(ny) * COS(yaw) * nz;
    hy = y1 + COS(ny) * SIN(yaw) * f - COS(yaw) * nx + SIN(ny) * SIN(yaw) * nz;
    hz = z1 - SIN(ny) * f + COS(ny) * nz;
    dx = x2 - hx; dy = y2 - hy; dz = z2 - hz; dl = vlen(dx, dy, dz);
    IF (dl = 0) THEN EXIT;
    EXECUTE PROCEDURE spawn_ent('zombie_gib', hx, hy, hz) RETURNING_VALUES g;
    EXECUTE PROCEDURE set_model(g, 'progs/zom_gib.mdl');
    UPDATE ents e SET e.owner_id = :eid, e.movetype = 10, e.solid = 2, e.vx = :dx / :dl * 600, e.vy = :dy / :dl * 600, e.vz = 200,
           e.avel_yaw = 300, e.think = 'remove', e.nextthink = think_base() + 2.5e0 WHERE e.id = :g;
    EXECUTE PROCEDURE mv_set(0, (SELECT e.yaw FROM ents e WHERE e.id = :eid));     -- (its own makevectors(self.angles))
  END
  ELSE IF (mk = 'lavaball') THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 1, asnd, 1, 1);
    dx = x2 - x1 + evx * 0.3e0; dy = y2 - y1 + evy * 0.3e0; dz = z2 - z1 + 100;
    EXECUTE PROCEDURE launch_rocket(eid, x1 + COS(yaw * 0.0174532925e0) * 80, y1 + SIN(yaw * 0.0174532925e0) * 80, z1 + 100, dx, dy, dz, 300, 100, 'progs/lavaball.mdl');
    UPDATE ents e SET e.classname = 'lavaball', e.movetype = 6, e.vz = e.vz + 150 WHERE e.id = (SELECT MAX(r.id) FROM ents r WHERE r.classname = 'rocket' AND r.owner_id = :eid);
  END
  ELSE IF (mk = 'lightning') THEN
  BEGIN
    -- CastLightning: from 40 up, aimed at the enemy's origin + 16, traced to self.origin + dir * 600 (from
    -- the origin, not the bolt's start: so it ends 40 lower than the aim line would)
    dx = x2 - x1; dy = y2 - y1; dz = z2 + 16 - (z1 + 40); dl = vlen(dx, dy, dz);
    IF (dl = 0) THEN EXIT;
    EXECUTE PROCEDURE trace_move(eid, 0, 0, 0, 0, 0, 0, x1, y1, z1 + 40, x1 + dx / dl * 600, y1 + dy / dl * 600, z1 + dz / dl * 600, 1)
      RETURNING_VALUES f, hx, hy, hz, nx, ny, nz, als, sts, io, iw, hit;
    EXECUTE PROCEDURE snd(eid, 1, 'shambler/sboom.wav', 1, 1);
    EXECUTE PROCEDURE fx(4, x1, y1, z1 + 40, hx, hy, hz, eid);
    EXECUTE PROCEDURE lightning_damage(eid, x1, y1, z1 + 40, hx, hy, hz, 10);
  END
  ELSE IF (mk = 'laser') THEN
  BEGIN
    -- enforcer: a laser bolt from the gun, 15 damage
    EXECUTE PROCEDURE snd(eid, 1, asnd, 1, 1);
    dx = x2 - x1; dy = y2 - y1; dz = z2 + 16 - z1 - 20;
    EXECUTE PROCEDURE launch_rocket(eid, x1 + COS(yaw * 0.0174532925e0) * 30 + SIN(yaw * 0.0174532925e0) * 8.5e0,
      y1 + SIN(yaw * 0.0174532925e0) * 30 - COS(yaw * 0.0174532925e0) * 8.5e0, z1 + 16, dx, dy, dz, 600, 15, 'progs/laser.mdl');
    UPDATE ents e SET e.classname = 'laser', e.effects = 4 WHERE e.id = (SELECT MAX(r.id) FROM ents r WHERE r.classname = 'rocket' AND r.owner_id = :eid);
    UPDATE ents e SET e.effects = BIN_OR(e.effects, 2) WHERE e.id = :eid;   -- enforcer_fire: EF_MUZZLEFLASH
  END
  ELSE IF (mk = 'kspike') THEN
  BEGIN
    -- hell knight: one flame spike per frame, fanned around the aim
    IF ((SELECT e.anim_frame FROM ents e WHERE e.id = :eid) = 6) THEN EXECUTE PROCEDURE snd(eid, 1, asnd, 1, 1);
    dx = x2 - x1; dy = y2 - y1; dz = z2 - z1;
    dl = ((SELECT e.anim_frame FROM ents e WHERE e.id = :eid) - 8.5e0) * 0.1e0;
    EXECUTE PROCEDURE launch_spike(eid, x1, y1, z1 + 20, dx - dy * dl * 0.7e0, dy + dx * dl * 0.7e0, dz, 300, 'kspike');
  END
  ELSE IF (mk = 'voreball') THEN
  BEGIN
    -- vore: a homing pod
    EXECUTE PROCEDURE snd(eid, 1, 'shalrath/attack2.wav', 1, 1);
    dx = x2 - x1; dy = y2 - y1; dz = z2 - z1;
    EXECUTE PROCEDURE launch_rocket(eid, x1, y1, z1 + 10, dx, dy, dz, 400, 40, 'progs/v_spike.mdl');
    UPDATE ents e SET e.classname = 'voreball', e.effects = 0, e.think = 'vore_track', e.nextthink = think_base() + 0.1e0, e.enemy_id = :enemy
     WHERE e.id = (SELECT MAX(r.id) FROM ents r WHERE r.classname = 'rocket' AND r.owner_id = :eid);
  END
  ELSE IF (mk = 'leap') THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 2, asnd, 1, 1);
    -- dog_leap2, demon1_jump4: makevectors(self.angles), a unit up, velocity v_forward * speed + the upward part,
    -- off the ground; still MOVETYPE_STEP, so it flies in SV_Physics_Step's fall from the next frame
    EXECUTE PROCEDURE mv_set(0, yaw);
    UPDATE ents e SET e.z = e.z + 1, e.vx = COS(:yaw * 0.0174532925e0) * :leap_spd, e.vy = SIN(:yaw * 0.0174532925e0) * :leap_spd, e.vz = :leap_up,
           e.flags = BIN_AND(e.flags, BIN_NOT(512)), e.attack_state = 5 WHERE e.id = :eid;
    EXECUTE PROCEDURE link_ent(eid);
  END
END^

-- Dog_JumpTouch and Demon_JumpTouch: what the leap touches takes 10 + 10 × random() (the fiend's 40 + 10 × random())
-- if the leap is still faster than 300 (400); then over solid ground (checkbottom) the run comes with the next think,
-- and on the ground but over an edge the leap starts again
CREATE OR ALTER PROCEDURE monster_jump_touch (e1 INTEGER, e2 INTEGER)
AS
DECLARE mt VARCHAR(16); DECLARE spd DOUBLE PRECISION; DECLARE td SMALLINT; DECLARE run_ VARCHAR(16); DECLARE leap_ VARCHAR(16); DECLARE fr INTEGER;
BEGIN
  SELECT e.mtype, vlen(e.vx, e.vy, e.vz), t.run_anim, t.missile_anim FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :e1 INTO mt, spd, run_, leap_;
  -- (the frame shown stays until the next think's frame function; the touch comes in the physics, at the frame's start)
  IF (e2 > 0) THEN SELECT e.takedamage FROM ents e WHERE e.id = :e2 INTO td;
  IF (COALESCE(td, 0) > 0 AND spd > IIF(mt = 'demon1', 400, 300)) THEN
    EXECUTE PROCEDURE t_damage(e2, e1, e1, IIF(mt = 'demon1', 40, 10) + 10 * rnd());
  IF (NOT EXISTS (SELECT 1 FROM ents e WHERE e.id = :e1 AND e.health > 0)) THEN EXIT;
  IF (check_bottom(e1) = 0) THEN
  BEGIN
    IF (EXISTS (SELECT 1 FROM ents e WHERE e.id = :e1 AND BIN_AND(e.flags, 512) <> 0)) THEN
    BEGIN
      -- think = dog_leap1: the leap's first frame with the next think
      UPDATE ents e SET e.st = 'missile', e.attack_state = 1, e.nextthink = think_base() + 0.1e0 WHERE e.id = :e1;
      SELECT e.frame FROM ents e WHERE e.id = :e1 INTO fr;
      EXECUTE PROCEDURE set_anim(e1, leap_);
      UPDATE ents e SET e.anim_frame = -1, e.frame = :fr WHERE e.id = :e1;
    END
    EXIT;
  END
  -- the fiend: think = demon1_jump11, the leap's last two frames before the run
  IF (mt = 'demon1') THEN
  BEGIN
    UPDATE ents e SET e.st = 'missile', e.attack_state = 1, e.anim_frame = 9, e.nextthink = think_base() + 0.1e0 WHERE e.id = :e1;
    EXIT;
  END
  -- think = dog_run1, the touch spent (the leap's speed kept: in the air still, over ground near enough, it flies on
  -- till it lands)
  UPDATE ents e SET e.st = 'run', e.attack_state = 1, e.nextthink = think_base() + 0.1e0 WHERE e.id = :e1;
  SELECT e.frame FROM ents e WHERE e.id = :e1 INTO fr;
  EXECUTE PROCEDURE set_anim(e1, run_);
  UPDATE ents e SET e.frame = :fr, e.anim_frame = COALESCE((SELECT a.frame_count - 1 FROM anims a WHERE a.model_id = e.model_id AND a.anim = :run_), 0) WHERE e.id = :e1;
END^

-- ai_charge_side: face the enemy, then walkmove 20 toward a point 30 units to its left (v_right of the monster's
-- angles); ai_melee_side swings after it: within 60 and CanDamage, (random() + random() + random()) × 3 (2 r2 + r3)
CREATE OR ALTER PROCEDURE knight_charge_side (eid INTEGER, swing SMALLINT)
AS
DECLARE enemy INTEGER; DECLARE yaw DOUBLE PRECISION; DECLARE h DOUBLE PRECISION; DECLARE ok SMALLINT; DECLARE r DOUBLE PRECISION;
DECLARE d DOUBLE PRECISION;
BEGIN
  SELECT e.enemy_id FROM ents e WHERE e.id = :eid INTO enemy;
  IF (enemy IS NULL) THEN EXIT;
  UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT n.x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT n.y FROM ents n WHERE n.id = :enemy) - e.y) WHERE e.id = :eid;
  EXECUTE PROCEDURE change_yaw(eid);
  SELECT e.yaw * 0.0174532925e0 FROM ents e WHERE e.id = :eid INTO yaw;
  SELECT vectoyaw(n.x - 30 * SIN(:yaw) - e.x, n.y + 30 * COS(:yaw) - e.y) FROM ents e CROSS JOIN ents n WHERE e.id = :eid AND n.id = :enemy INTO h;
  ok = move_step(eid, COS(h * 0.0174532925e0) * 20, SIN(h * 0.0174532925e0) * 20, 0);
  IF (swing = 0) THEN EXIT;
  SELECT vlen(n.x - e.x, n.y - e.y, n.z - e.z) FROM ents e CROSS JOIN ents n WHERE e.id = :eid AND n.id = :enemy INTO d;
  IF (d > 60 OR can_damage(enemy, eid) = 0) THEN EXIT;
  r = rnd(); r = rnd(); r = r + r + rnd();
  EXECUTE PROCEDURE t_damage(enemy, eid, eid, r * 3);
END^

-- ai_melee at the frame that hits
CREATE OR ALTER PROCEDURE monster_melee (eid INTEGER)
AS
DECLARE enemy INTEGER; DECLARE d DOUBLE PRECISION; DECLARE dmg DOUBLE PRECISION; DECLARE ms VARCHAR(64); DECLARE mrange DOUBLE PRECISION; DECLARE mt VARCHAR(16);
DECLARE r DOUBLE PRECISION; DECLARE k INTEGER;
BEGIN
  SELECT e.enemy_id, t.melee_dmg, t.melee_snd, t.melee_range, e.mtype FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid
    INTO enemy, dmg, ms, mrange, mt;
  IF (enemy IS NULL) THEN EXIT;
  SELECT vlen(a.x - b.x, a.y - b.y, a.z - b.z) FROM ents a CROSS JOIN ents b WHERE a.id = :eid AND b.id = :enemy INTO d;
  -- each monster's own blow, as its .qc has it: the reach (100, the knights' and the fish's 60), CanDamage for the dog,
  -- fiend and ogre, then the damage: dog_bite (random() + random() + random()) × 8, ai_melee the same × 3, chainsaw
  -- × 4, sham_smash10 × 40, fish_melee (random() + random()) × 3, Demon_Melee 10 + 5 random(). As compiled: QCC calls
  -- both randoms of a sum into the one return slot before adding it, so the first is drawn and lost, and the sum is
  -- the second twice (plus the third): 2 r2 + r3
  IF (mt = 'ogre') THEN
  BEGIN
    -- chainsaw: CanDamage, its own ai_charge(10) (ai_face, then the step), then the reach
    IF (can_damage(enemy, eid) = 0) THEN EXIT;
    UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT n.x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT n.y FROM ents n WHERE n.id = :enemy) - e.y) WHERE e.id = :eid;
    EXECUTE PROCEDURE change_yaw(eid);
    EXECUTE PROCEDURE move_to_goal(eid, 10);
    SELECT vlen(a.x - b.x, a.y - b.y, a.z - b.z) FROM ents a CROSS JOIN ents b WHERE a.id = :eid AND b.id = :enemy INTO d;
  END
  IF (mt = 'dog') THEN
  BEGIN
    -- dog_atta4: the bite's sound whatever comes of it, then dog_bite: its own ai_charge(10) (ai_face, then the step),
    -- CanDamage, then the reach
    IF (ms IS NOT NULL) THEN EXECUTE PROCEDURE snd(eid, 1, ms, 1, 1);
    ms = NULL;
    UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT n.x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT n.y FROM ents n WHERE n.id = :enemy) - e.y) WHERE e.id = :eid;
    EXECUTE PROCEDURE change_yaw(eid);
    EXECUTE PROCEDURE move_to_goal(eid, 10);
    IF (can_damage(enemy, eid) = 0) THEN EXIT;
    SELECT vlen(a.x - b.x, a.y - b.y, a.z - b.z) FROM ents a CROSS JOIN ents b WHERE a.id = :eid AND b.id = :enemy INTO d;
  END
  IF (mt = 'shambler' AND (SELECT e.anim FROM ents e WHERE e.id = :eid) IN ('swingl', 'swingr')) THEN
  BEGIN
    -- ShamClaw: its own ai_charge(10) (ai_face, then the step), then the reach
    UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT n.x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT n.y FROM ents n WHERE n.id = :enemy) - e.y) WHERE e.id = :eid;
    EXECUTE PROCEDURE change_yaw(eid);
    EXECUTE PROCEDURE move_to_goal(eid, 10);
    SELECT vlen(a.x - b.x, a.y - b.y, a.z - b.z) FROM ents a CROSS JOIN ents b WHERE a.id = :eid AND b.id = :enemy INTO d;
  END
  IF (mt = 'demon1') THEN
  BEGIN
    -- Demon_Melee: ai_face, then walkmove(ideal_yaw, 12), a little closing, before the reach
    UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT n.x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT n.y FROM ents n WHERE n.id = :enemy) - e.y) WHERE e.id = :eid;
    EXECUTE PROCEDURE change_yaw(eid);
    SELECT e.ideal_yaw * 0.0174532925e0 FROM ents e WHERE e.id = :eid INTO r;
    k = move_step(eid, COS(r) * 12, SIN(r) * 12, 0);
    SELECT vlen(a.x - b.x, a.y - b.y, a.z - b.z) FROM ents a CROSS JOIN ents b WHERE a.id = :eid AND b.id = :enemy INTO d;
  END
  IF (d IS NULL OR d > IIF(mt IN ('knight', 'hell_knight', 'fish'), 60, 100)) THEN EXIT;
  IF (mt = 'demon1' AND can_damage(enemy, eid) = 0) THEN EXIT;
  IF (ms IS NOT NULL) THEN EXECUTE PROCEDURE snd(eid, 1, ms, 1, 1);
  IF (mt IN ('dog', 'knight', 'hell_knight', 'ogre', 'shambler', 'fish')) THEN
  BEGIN
    r = rnd(); r = rnd(); r = r + r;
    IF (mt <> 'fish') THEN r = r + rnd();
    dmg = r * DECODE(mt, 'dog', 8, 'knight', 3, 'hell_knight', 3, 'ogre', 4, 'shambler', 40, 3);
    IF (mt = 'shambler' AND (SELECT e.anim FROM ents e WHERE e.id = :eid) <> 'smash') THEN dmg = r * 20;   -- ShamClaw
  END
  ELSE IF (mt = 'demon1') THEN dmg = 10 + 5 * rnd();
  ELSE dmg = dmg * (0.5e0 + rnd());
  EXECUTE PROCEDURE t_damage(enemy, eid, eid, dmg);
  -- the meat sprays (SpawnMeatSpray: velocity_z + 250 + 50 random()), drawn as id draws them: the chainsaw on its side
  -- frames (swing6, swing10: one; smash10: crandom() and one), ShamClaw and Demon_Melee (one), sham_smash10 (two
  -- crandom()s and two)
  SELECT e.anim, e.anim_frame FROM ents e WHERE e.id = :eid INTO ms, k;
  -- (each spray an edict of its own for a second: ed_ghost; and the side frames' makevectors(self.angles))
  IF ((mt = 'ogre' AND ((ms = 'swing' AND k IN (5, 9)) OR (ms = 'smash' AND k = 9))) OR mt IN ('shambler', 'demon1')) THEN
    EXECUTE PROCEDURE mv_set(0, (SELECT e.yaw FROM ents e WHERE e.id = :eid));
  IF (mt = 'ogre' AND ms = 'swing' AND k IN (5, 9)) THEN BEGIN r = rnd(); EXECUTE PROCEDURE ed_ghost(1); END
  ELSE IF (mt = 'ogre' AND ms = 'smash' AND k = 9) THEN BEGIN r = rnd(); r = rnd(); EXECUTE PROCEDURE ed_ghost(1); END
  ELSE IF ((mt = 'shambler' AND ms IN ('swingl', 'swingr')) OR mt = 'demon1') THEN BEGIN r = rnd(); EXECUTE PROCEDURE ed_ghost(1); END
  ELSE IF (mt = 'shambler' AND ms = 'smash') THEN
  BEGIN
    r = rnd(); r = rnd(); r = rnd(); r = rnd();
    EXECUTE PROCEDURE ed_ghost(1); EXECUTE PROCEDURE ed_ghost(1);
  END
  EXECUTE PROCEDURE fx(3, (SELECT e.x FROM ents e WHERE e.id = :enemy), (SELECT e.y FROM ents e WHERE e.id = :enemy), (SELECT e.z + 10 FROM ents e WHERE e.id = :enemy), 0, 0, 0, dmg);
END^

-- Wiz_FastFire: if the wizard still lives, a spike at 600 from the shooter toward the enemy's origin less 13 × movedir
CREATE OR ALTER PROCEDURE wiz_fastfire (eid INTEGER)
AS
DECLARE x DOUBLE PRECISION; DECLARE y DOUBLE PRECISION; DECLARE z DOUBLE PRECISION; DECLARE mx DOUBLE PRECISION; DECLARE my DOUBLE PRECISION;
DECLARE own INTEGER; DECLARE en INTEGER; DECLARE ex DOUBLE PRECISION; DECLARE ey DOUBLE PRECISION; DECLARE ez DOUBLE PRECISION;
BEGIN
  SELECT e.x, e.y, e.z, e.dstx, e.dsty, e.owner_id, e.enemy_id FROM ents e WHERE e.id = :eid INTO x, y, z, mx, my, own, en;
  IF (EXISTS (SELECT 1 FROM ents o WHERE o.id = :own AND o.health > 0)) THEN
  BEGIN
    UPDATE ents o SET o.effects = BIN_OR(o.effects, 2) WHERE o.id = :own;
    -- (makevectors(self.enemy.angles): the player's model angles, its pitch a third of the view's, turned)
    IF (en = player_ent()) THEN
      EXECUTE PROCEDURE mv_set((SELECT -(p.pitch + p.punchangle) / 3 FROM player p WHERE p.id = 1), (SELECT n.yaw FROM ents n WHERE n.id = :en));
    ELSE EXECUTE PROCEDURE mv_set(0, (SELECT n.yaw FROM ents n WHERE n.id = :en));
    SELECT n.x - 13 * :mx, n.y - 13 * :my, n.z FROM ents n WHERE n.id = :en INTO ex, ey, ez;
    IF (ex IS NOT NULL) THEN
    BEGIN
      EXECUTE PROCEDURE snd_at(x, y, z, 'wizard/wattack.wav', 1, 1);
      EXECUTE PROCEDURE launch_spike(own, x, y, z, ex - x, ey - y, ez - z, 600, 'wizspike');
    END
  END
  DELETE FROM ents e WHERE e.id = :eid;
END^

-- ShalMissileHome: the vore's pod turns toward its target every 0.1 s
CREATE OR ALTER PROCEDURE vore_track (eid INTEGER)
AS
DECLARE dx DOUBLE PRECISION; DECLARE dy DOUBLE PRECISION; DECLARE dz DOUBLE PRECISION; DECLARE dl DOUBLE PRECISION; DECLARE ehp INTEGER;
BEGIN
  SELECT t.x - e.x, t.y - e.y, t.z + 10 - e.z, t.health FROM ents e JOIN ents t ON t.id = e.enemy_id WHERE e.id = :eid INTO dx, dy, dz, ehp;
  IF (dx IS NULL OR ehp <= 0) THEN
  BEGIN
    DELETE FROM ents e WHERE e.id = :eid;
    EXIT;
  END
  dl = vlen(dx, dy, dz);
  IF (dl = 0) THEN EXIT;
  UPDATE ents e SET e.vx = :dx / :dl * 350, e.vy = :dy / :dl * 350, e.vz = :dz / :dl * 350, e.yaw = vectoyaw(:dx, :dy),
         e.nextthink = think_base() + 0.1e0 WHERE e.id = :eid;
END^

-- the spawn (tarbaby) bursts: 120 radius damage, and it is gone
CREATE OR ALTER PROCEDURE tarbaby_explode (eid INTEGER)
AS
BEGIN
  EXECUTE PROCEDURE t_radius_damage(eid, eid, 120, eid);
  EXECUTE PROCEDURE snd(eid, 2, 'blob/death1.wav', 1, 1);
  EXECUTE PROCEDURE fx(8, (SELECT e.x FROM ents e WHERE e.id = :eid), (SELECT e.y FROM ents e WHERE e.id = :eid), (SELECT e.z FROM ents e WHERE e.id = :eid), 0, 0, 0, 0);
  UPDATE game g SET g.killed = g.killed + 1 WHERE g.id = 1;
  DELETE FROM ents e WHERE e.id = :eid;
END^

-- th_pain, each monster's own (T_Damage hands it the damage taken): army_pain picks by random() (pain1 for 0.6 s
-- below 0.2, painb or painc for 1.1 s), dog_pain one of two on random() > 0.5 with no wait, ogre_pain five by
-- random() (the last two for 2 s), knight_pain pain below 0.85 else painb, demon1_pain (not mid-leap) flinches when
-- random() × 200 is not over the damage, wiz_pain when random() × 70 is not, sham_pain when random() × 400 is not and
-- 2 s have passed, the Enforcer's four by random(); the zombie (zombie_pain) ignores less than 9, goes down from 25
-- or from a second hit within 3 s, else one of four quick pains. Its health is always back to 60. The others: a chance
-- (pain_chance) and one of their pain animations
CREATE OR ALTER PROCEDURE monster_pain (eid INTEGER, attacker INTEGER, damage INTEGER)
AS
DECLARE st VARCHAR(12); DECLARE pf DOUBLE PRECISION; DECLARE pc DOUBLE PRECISION; DECLARE anims VARCHAR(80); DECLARE ps VARCHAR(64); DECLARE n INTEGER; DECLARE pick VARCHAR(16);
DECLARE p INTEGER; DECLARE q INTEGER; DECLARE i INTEGER; DECLARE mt VARCHAR(16); DECLARE hp INTEGER; DECLARE r DOUBLE PRECISION; DECLARE wait_ DOUBLE PRECISION;
DECLARE t DOUBLE PRECISION; DECLARE ip SMALLINT; DECLARE anim VARCHAR(16); DECLARE af INTEGER; DECLARE missile_a VARCHAR(16);
BEGIN
  SELECT e.st, e.pain_finished, t.pain_chance, t.pain_anims, t.pain_snd, e.mtype, e.health, e.inpain, e.anim, e.anim_frame, t.missile_anim
    FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid
    INTO st, pf, pc, anims, ps, mt, hp, ip, anim, af, missile_a;
  IF (st IN ('die', 'dead', 'cruc', 'asleep')) THEN EXIT;
  t = now_();
  wait_ = NULL;
  IF (mt = 'zombie') THEN
  BEGIN
    UPDATE ents e SET e.health = 60 WHERE e.id = :eid;
    IF (damage < 9 OR ip = 2) THEN EXIT;
    IF (damage >= 25) THEN pick = 'paine';
    ELSE IF (ip = 1) THEN
    BEGIN
      UPDATE ents e SET e.pain_finished = :t + 3 WHERE e.id = :eid;
      EXIT;
    END
    ELSE IF (pf > t) THEN pick = 'paine';
    ELSE
    BEGIN
      r = rnd();
      pick = TRIM(IIF(r < 0.25e0, 'paina', IIF(r < 0.5e0, 'painb', IIF(r < 0.75e0, 'painc', 'paind'))));
    END
    UPDATE ents e SET e.st = 'pain', e.inpain = IIF(:pick = 'paine', 2, 1), e.nextthink = think_base() + 0.1e0 WHERE e.id = :eid;
    EXECUTE PROCEDURE snd(eid, 2, TRIM(IIF(:pick IN ('painb', 'paind'), 'zombie/z_pain1.wav', 'zombie/z_pain.wav')), 1, 1);
    EXECUTE PROCEDURE set_anim(eid, pick);
    EXIT;
  END
  IF (mt = 'army') THEN
  BEGIN
    IF (pf > t) THEN EXIT;
    r = rnd();
    pick = TRIM(IIF(r < 0.2e0, 'pain', IIF(r < 0.6e0, 'painb', 'painc')));
    wait_ = IIF(r < 0.2e0, 0.6e0, 1.1e0);
    ps = TRIM(IIF(r < 0.2e0, 'soldier/pain1.wav', 'soldier/pain2.wav'));
  END
  ELSE IF (mt = 'dog') THEN
    pick = TRIM(IIF(rnd() > 0.5e0, 'pain', 'painb'));
  ELSE IF (mt = 'ogre') THEN
  BEGIN
    IF (pf > t) THEN EXIT;
    r = rnd();
    pick = TRIM(IIF(r < 0.25e0, 'pain', IIF(r < 0.5e0, 'painb', IIF(r < 0.75e0, 'painc', IIF(r < 0.88e0, 'paind', 'paine')))));
    wait_ = IIF(r < 0.75e0, 1, 2);
  END
  ELSE IF (mt = 'knight') THEN
  BEGIN
    IF (pf > t) THEN EXIT;
    pick = TRIM(IIF(rnd() < 0.85e0, 'pain', 'painb'));
    wait_ = 1;
  END
  ELSE IF (mt = 'demon1') THEN
  BEGIN
    IF (st = 'missile' AND anim = missile_a AND af >= 3 AND BIN_AND((SELECT e.flags FROM ents e WHERE e.id = :eid), 512) = 0) THEN EXIT;   -- mid-leap (Demon_JumpTouch set)
    IF (pf > t) THEN EXIT;
    UPDATE ents e SET e.pain_finished = :t + 1 WHERE e.id = :eid;
    EXECUTE PROCEDURE snd(eid, 2, ps, 1, 1);
    IF (rnd() * 200 > damage) THEN EXIT;
    ps = NULL; pick = 'pain';
  END
  ELSE IF (mt = 'wizard') THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 2, ps, 1, 1);
    IF (rnd() * 70 > damage) THEN EXIT;
    ps = NULL; pick = 'pain';
  END
  ELSE IF (mt = 'shambler') THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 2, ps, 1, 1);
    IF (hp <= 0 OR rnd() * 400 > damage OR pf > t) THEN EXIT;
    ps = NULL; pick = 'pain'; wait_ = 2;
  END
  ELSE IF (mt = 'enforcer') THEN
  BEGIN
    r = rnd();
    IF (pf > t) THEN EXIT;
    ps = TRIM(IIF(r < 0.5e0, 'enforcer/pain1.wav', 'enforcer/pain2.wav'));
    pick = TRIM(IIF(r < 0.2e0, 'paina', IIF(r < 0.4e0, 'painb', IIF(r < 0.7e0, 'painc', 'paind'))));
    wait_ = IIF(r < 0.7e0, 1, 2);
  END
  ELSE
  BEGIN
    IF (pf > t) THEN EXIT;
    IF (rnd() > pc) THEN EXIT;
    IF (mt = 'boss') THEN EXIT;
    -- one of the pain animations
    n = 1; p = 1;
    WHILE (POSITION(',', anims, p) > 0) DO BEGIN n = n + 1; p = POSITION(',', anims, p) + 1; END
    i = FLOOR(rnd() * n); p = 1;
    WHILE (i > 0) DO BEGIN p = POSITION(',', anims, p) + 1; i = i - 1; END
    q = POSITION(',', anims, p);
    pick = IIF(q = 0, SUBSTRING(anims FROM p), SUBSTRING(anims FROM p FOR q - p));
    wait_ = 1;
  END
  IF (ps IS NOT NULL) THEN EXECUTE PROCEDURE snd(eid, 2, ps, 1, 1);
  -- (the pain's first frame function: its frame, its next think 0.1 s on from QuakeC's time)
  UPDATE ents e SET e.st = 'pain', e.pain_finished = COALESCE(:t + :wait_, e.pain_finished), e.vx = 0, e.vy = 0, e.nextthink = think_base() + 0.1e0 WHERE e.id = :eid;
  EXECUTE PROCEDURE set_anim(eid, pick);
  EXECUTE PROCEDURE step_move(eid);                -- (the first pain frame's function runs now)
END^

-- th_die
-- the frame of a monster's regular death (0 its first) whose function sets SOLID_NOT: army_die3 and cdie3, ogre_die3 and
-- bdie3, knight_die3 and dieb3, sham_death3, wiz_death3, hknight_die3, enf_die3, demon1_die6, f_death21; dog_die and
-- shalrath_die at once. Until then the body blocks as it stood.
CREATE OR ALTER FUNCTION die_solid_frame (mt VARCHAR(16)) RETURNS SMALLINT
AS
BEGIN
  RETURN CASE mt WHEN 'demon1' THEN 5 WHEN 'fish' THEN 20 WHEN 'dog' THEN 0 WHEN 'shalrath' THEN 0 ELSE 2 END;
END^

CREATE OR ALTER PROCEDURE monster_die (eid INTEGER, attacker INTEGER)
AS
DECLARE hp INTEGER; DECLARE gh INTEGER; DECLARE hm VARCHAR(40); DECLARE ds VARCHAR(64); DECLARE anims VARCHAR(80); DECLARE drop_ VARCHAR(16);
DECLARE pick VARCHAR(16); DECLARE q INTEGER; DECLARE mt VARCHAR(16); DECLARE st VARCHAR(12); DECLARE bp INTEGER; DECLARE gs VARCHAR(64);
DECLARE x DOUBLE PRECISION; DECLARE y DOUBLE PRECISION; DECLARE z DOUBLE PRECISION;
BEGIN
  SELECT e.health, t.gib_health, t.head_model, t.death_snd, t.death_anims, t.drop_item, e.mtype, e.st, e.x, e.y, e.z, t.gib_snd
    FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid INTO hp, gh, hm, ds, anims, drop_, mt, st, x, y, z, gs;
  IF (st IN ('die', 'dead')) THEN
  BEGIN
    -- gibbing a corpse
    IF (hp < gh AND hm IS NOT NULL) THEN
    BEGIN
      EXECUTE PROCEDURE snd(eid, 2, gs, 1, 1);
      EXECUTE PROCEDURE throw_gib(eid, 'progs/gib1.mdl', -hp);
      EXECUTE PROCEDURE throw_gib(eid, 'progs/gib2.mdl', -hp);
      EXECUTE PROCEDURE throw_gib(eid, 'progs/gib3.mdl', -hp);
      EXECUTE PROCEDURE throw_head(eid, hm, -hp);
    END
    EXIT;
  END
  IF (mt = 'tarbaby') THEN
  BEGIN
    IF (attacker = player_ent()) THEN UPDATE player p SET p.kills = p.kills + 1 WHERE p.id = 1;
    EXECUTE PROCEDURE tarbaby_explode(eid);
    EXIT;
  END
  IF (mt = 'oldone') THEN
  BEGIN
    -- finale_1: Shub-Niggurath is dead; the browser shows the ending
    EXECUTE PROCEDURE snd(eid, 2, ds, 1, 1);
    UPDATE ents e SET e.st = 'die', e.solid = 0, e.takedamage = 0, e.movetype = 0 WHERE e.id = :eid;
    EXECUTE PROCEDURE set_anim(eid, 'shake');
    UPDATE game g SET g.finale = 1, g.killed = g.killed + 1 WHERE g.id = 1;
    UPDATE ents e SET e.health = 0, e.st = 'dead', e.nextthink = NULL WHERE e.mtype IS NOT NULL AND e.id <> :eid AND e.health > 0 AND e.st <> 'cruc';
    EXECUTE PROCEDURE cprint('Congratulations and well done! You have beaten the hideous Shub-Niggurath, and its hordes of spawn.');
    EXIT;
  END
  UPDATE game g SET g.killed = g.killed + 1 WHERE g.id = 1;
  IF (attacker = player_ent()) THEN UPDATE player p SET p.kills = p.kills + 1 WHERE p.id = 1;
  IF (mt = 'boss') THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 2, ds, 1, 1);
    UPDATE ents e SET e.st = 'die', e.solid = 0, e.takedamage = 0, e.movetype = 0 WHERE e.id = :eid;
    EXECUTE PROCEDURE set_anim(eid, 'death');
    EXECUTE PROCEDURE use_targets(eid, player_ent());
    EXIT;
  END
  -- gib? (a zombie's gib_health is 1: it has no death but the gib) The head first and then three gibs (the dog's
  -- three gibs and then its head), each drawing as ThrowHead and ThrowGib do
  IF (hp < gh) THEN
  BEGIN
    EXECUTE PROCEDURE snd(eid, 2, gs, 1, 1);
    IF (mt <> 'dog') THEN EXECUTE PROCEDURE throw_head(eid, hm, -hp);
    EXECUTE PROCEDURE throw_gib(eid, 'progs/gib1.mdl', -hp);
    EXECUTE PROCEDURE throw_gib(eid, 'progs/gib2.mdl', -hp);
    EXECUTE PROCEDURE throw_gib(eid, 'progs/gib3.mdl', -hp);
    IF (mt = 'dog') THEN EXECUTE PROCEDURE throw_head(eid, hm, -hp);
    IF (hm IS NULL) THEN DELETE FROM ents e WHERE e.id = :eid;
    EXIT;
  END
  EXECUTE PROCEDURE snd(eid, 2, ds, 1, 1);
  -- which death: army_die, ogre_die and knight_die take the first on random() < 0.5, dog_die and the Enforcer's on
  -- random() > 0.5; wiz_death1 throws the body by three random()s
  q = POSITION(',', anims);
  pick = IIF(q > 0, SUBSTRING(anims FROM 1 FOR q - 1), anims);
  IF (q > 0) THEN
  BEGIN
    hp = IIF(rnd() < 0.5e0, 1, 0);
    IF (IIF(mt IN ('dog', 'enforcer'), 1 - hp, hp) = 0) THEN pick = SUBSTRING(anims FROM q + 1);
  END
  IF (mt = 'wizard') THEN
    UPDATE ents e SET e.vx = -200 + 400 * rnd(), e.vy = -200 + 400 * rnd(), e.vz = 100 + 100 * rnd(), e.flags = BIN_AND(e.flags, BIN_NOT(512)) WHERE e.id = :eid;
  q = POSITION(',', pick);
  IF (q > 0) THEN pick = SUBSTRING(pick FROM 1 FOR q - 1);
  -- (still MOVETYPE_STEP, as id leaves it: a body in the air falls by SV_Physics_Step and slides along what it hits;
  -- solid until its death's frame that sets SOLID_NOT, die_solid_frame: the dog's and the vore's at once)
  UPDATE ents e SET e.st = 'die', e.nextthink = think_base() + 0.1e0, e.vx = IIF(:mt = 'wizard', e.vx, 0), e.vy = IIF(:mt = 'wizard', e.vy, 0), e.flags = BIN_AND(e.flags, BIN_NOT(1 + 2)) WHERE e.id = :eid;
  IF (die_solid_frame(mt) = 0) THEN UPDATE ents e SET e.solid = 0, e.minz = -24, e.maxz = -8 WHERE e.id = :eid;
  EXECUTE PROCEDURE set_anim(eid, pick);
  EXECUTE PROCEDURE step_move(eid);
END^

-- DropBackpack, on the third frame of a regular death (army_die3, ogre_die3, enf_die3 and their other deaths'): from
-- 24 below the origin, thrown 300 up and up to 100 each way across, a trigger, gone after two minutes
CREATE OR ALTER PROCEDURE drop_backpack (eid INTEGER)
AS
DECLARE drop_ VARCHAR(16); DECLARE bp INTEGER; DECLARE x DOUBLE PRECISION; DECLARE y DOUBLE PRECISION; DECLARE z DOUBLE PRECISION;
BEGIN
  SELECT t.drop_item, e.x, e.y, e.z FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid INTO drop_, x, y, z;
  IF (drop_ IS NULL) THEN EXIT;
  EXECUTE PROCEDURE spawn_ent('backpack', x, y, z - 24) RETURNING_VALUES bp;
  EXECUTE PROCEDURE set_model(bp, 'progs/backpack.mdl');
  UPDATE ents e SET e.solid = 1, e.movetype = 6, e.flags = 256, e.minx = -16, e.miny = -16, e.minz = 0, e.maxx = 16, e.maxy = 16, e.maxz = 56,
         e.ammo_shells = IIF(:drop_ = 'shells', 5, 0), e.ammo_rockets = IIF(:drop_ = 'rockets', 2, 0), e.ammo_cells = IIF(:drop_ = 'cells', 5, 0),
         e.vx = -100 + rnd() * 200, e.vy = -100 + rnd() * 200, e.vz = 300,
         e.think = 'remove', e.nextthink = think_base() + 120 WHERE e.id = :bp;
  EXECUTE PROCEDURE link_ent(bp);
END^

-- the boss: rises out of the lava when the level triggers it
CREATE OR ALTER PROCEDURE boss_awake (eid INTEGER)
AS
BEGIN
  IF (EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND e.st <> 'asleep')) THEN EXIT;
  UPDATE ents e SET e.st = 'rise', e.solid = 3, e.takedamage = 0, e.model_id = model_by_name('progs/boss.mdl'), e.health = 3,
         e.enemy_id = player_ent(), e.think = 'monster_think', e.nextthink = think_base() + 0.1e0, e.yaw_speed = 5 WHERE e.id = :eid;
  EXECUTE PROCEDURE set_anim(eid, 'rise');
  EXECUTE PROCEDURE snd(eid, 2, 'boss1/out1.wav', 1, 1);
  EXECUTE PROCEDURE snd(eid, 0, 'boss1/sight1.wav', 1, 1);
  EXECUTE PROCEDURE link_ent(eid);
END^

-- event_lightning (boss.qc's lightning_fire): the two terminals are the
-- doors whose target is "lightning"; both must be up (at their top) for the
-- bolt to arc between them, 16 units under their bases. Chthon takes one of
-- his three hits when he stands on the bolt.
CREATE OR ALTER PROCEDURE event_lightning_fire (eid INTEGER)
AS
DECLARE x1 DOUBLE PRECISION; DECLARE y1 DOUBLE PRECISION; DECLARE z1 DOUBLE PRECISION; DECLARE s1 SMALLINT;
DECLARE x2 DOUBLE PRECISION; DECLARE y2 DOUBLE PRECISION; DECLARE z2 DOUBLE PRECISION; DECLARE s2 SMALLINT;
DECLARE b INTEGER; DECLARE hp INTEGER;
BEGIN
  SELECT FIRST 1 e.x + (e.minx + e.maxx) / 2, e.y + (e.miny + e.maxy) / 2, e.z + e.minz - 16, e.mv_state
    FROM ents e WHERE e.target = 'lightning' AND e.classname = 'func_door' ORDER BY e.id INTO x1, y1, z1, s1;
  SELECT FIRST 1 SKIP 1 e.x + (e.minx + e.maxx) / 2, e.y + (e.miny + e.maxy) / 2, e.z + e.minz - 16, e.mv_state
    FROM ents e WHERE e.target = 'lightning' AND e.classname = 'func_door' ORDER BY e.id INTO x2, y2, z2, s2;
  IF (x1 IS NULL OR x2 IS NULL) THEN EXIT;
  IF (s1 <> 0 OR s2 <> 0) THEN EXIT;                        -- a terminal is not up
  -- compensate for the length of the bolt
  x2 = x2 - (x2 - x1) * 0.1e0; y2 = y2 - (y2 - y1) * 0.1e0; z2 = z2 - (z2 - z1) * 0.1e0;
  EXECUTE PROCEDURE fx(4, x1, y1, z1, x2, y2, z2, 0);
  EXECUTE PROCEDURE snd_at((x1 + x2) / 2, (y1 + y2) / 2, z1, 'weapons/lhit.wav', 1, 1);
  EXECUTE PROCEDURE lightning_damage(eid, x1, y1, z1, x2, y2, z2, 10);   -- anything else on the bolt
  SELECT FIRST 1 e.id, e.health FROM ents e WHERE e.classname = 'monster_boss' AND e.st NOT IN ('asleep', 'die', 'dead') INTO b, hp;
  IF (b IS NULL) THEN EXIT;
  -- is Chthon on the bolt? (within his box of the segment, in the horizontal plane)
  IF (NOT EXISTS (SELECT 1 FROM ents e WHERE e.id = :b
        AND ABS((:x2 - :x1) * (e.y - :y1) - (:y2 - :y1) * (e.x - :x1)) / MAXVALUE(1, vlen(:x2 - :x1, :y2 - :y1, 0)) < 160
        AND ((e.x - :x1) * (:x2 - :x1) + (e.y - :y1) * (:y2 - :y1)) BETWEEN 0 AND (:x2 - :x1) * (:x2 - :x1) + (:y2 - :y1) * (:y2 - :y1))) THEN EXIT;
  UPDATE ents e SET e.health = e.health - 1 WHERE e.id = :b RETURNING e.health INTO hp;
  EXECUTE PROCEDURE snd(b, 2, 'boss1/pain.wav', 1, 1);
  IF (hp <= 0) THEN EXECUTE PROCEDURE monster_die(b, player_ent());
  ELSE
  BEGIN
    UPDATE ents e SET e.st = 'pain', e.pain_finished = now_() + 2 WHERE e.id = :b;
    EXECUTE PROCEDURE set_anim(b, CASE hp WHEN 2 THEN 'shocka' WHEN 1 THEN 'shockb' ELSE 'shockc' END);
  END
END^

-- the pos-th (from 0) number of a comma list, and how many it holds
CREATE OR ALTER FUNCTION seq_at (seq VARCHAR(160), pos INTEGER) RETURNS INTEGER
AS
DECLARE p INTEGER = 1; DECLARE q INTEGER; DECLARE k INTEGER = 0;
BEGIN
  seq = seq || ',';
  WHILE (k < pos) DO BEGIN p = POSITION(',', seq, p) + 1; k = k + 1; END
  q = POSITION(',', seq, p);
  RETURN CAST(SUBSTRING(seq FROM p FOR q - p) AS INTEGER);
END^

CREATE OR ALTER FUNCTION seq_len (seq VARCHAR(160)) RETURNS INTEGER
AS
BEGIN
  RETURN CHAR_LENGTH(seq) - CHAR_LENGTH(REPLACE(seq, ',', '')) + 1;
END^

-- the idle sounds, as id's frame functions make them (read from progs.dat): on entering one frame of the walk or the
-- run (army_walk1, army_run1, dog_, demon1_, knight_, enf_, shal_, the hell knight's hk_idle_sound) one time in
-- five; the ogre on stand5 and walk3 (ogidle) and run1 (ogidle2); the shambler on walk12 and run6 (random() > 0.8);
-- the zombie on walk19 and run18 (z_idle, and on run18 z_idle1 too, each one time in five); the fish on run1 one time
-- in two; the scrag on walk1 and run1 (Wiz_idlesound: random() × 5 above 4.5 or below 1.5, at most every 2 s)
-- (before: 1 for the frames whose function draws before its ai_ call, army_walk1 and the like and ogre_stand5, so
-- called at the think's start with the frame it enters; 0 for those that draw after, called at its end)
CREATE OR ALTER PROCEDURE monster_idle_sound (eid INTEGER, mt VARCHAR(16), st VARCHAR(12), af INTEGER, idle_s VARCHAR(64), before SMALLINT)
AS
DECLARE wr DOUBLE PRECISION;
BEGIN
  IF (before = 1) THEN
  BEGIN
    IF (af = 0 AND st IN ('walk', 'run') AND mt IN ('army', 'dog', 'demon1', 'knight', 'enforcer', 'shalrath', 'hell_knight')) THEN
    BEGIN
      IF (rnd() < 0.2e0) THEN EXECUTE PROCEDURE snd(eid, 2, idle_s, 1, 2);
    END
    ELSE IF (mt = 'ogre' AND st = 'stand' AND af = 4) THEN
    BEGIN
      IF (rnd() < 0.2e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'ogre/ogidle.wav', 1, 2);
    END
    EXIT;
  END
  IF (1 = 0) THEN
  BEGIN
    IF (rnd() < 0.2e0) THEN EXECUTE PROCEDURE snd(eid, 2, idle_s, 1, 2);
  END
  ELSE IF (mt = 'ogre' AND ((st = 'walk' AND af = 2) OR (st = 'run' AND af = 0))) THEN
  BEGIN
    IF (rnd() < 0.2e0) THEN EXECUTE PROCEDURE snd(eid, 2, IIF(st = 'run', 'ogre/ogidle2.wav', 'ogre/ogidle.wav'), 1, 2);
  END
  ELSE IF (mt = 'ogre' AND st = 'walk' AND af = 5) THEN       -- ogre_walk6: the chainsaw dragged, one time in ten
  BEGIN
    IF (rnd() < 0.1e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'ogre/ogdrag.wav', 1, 2);
  END
  ELSE IF (mt = 'shambler' AND ((st = 'walk' AND af = 11) OR (st = 'run' AND af = 5))) THEN
  BEGIN
    IF (rnd() > 0.8e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'shambler/sidle.wav', 1, 2);
  END
  ELSE IF (mt = 'zombie' AND ((st = 'walk' AND af = 18) OR (st = 'run' AND af = 17))) THEN
  BEGIN
    IF (rnd() < 0.2e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'zombie/z_idle.wav', 1, 2);
    IF (st = 'run' AND rnd() > 0.8e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'zombie/z_idle1.wav', 1, 2);
  END
  ELSE IF (mt = 'fish' AND st = 'run' AND af = 0) THEN
  BEGIN
    IF (rnd() < 0.5e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'fish/idle.wav', 1, 1);
  END
  ELSE IF (mt = 'wizard' AND af = 0 AND st IN ('walk', 'run')) THEN
  BEGIN
    wr = rnd() * 5;
    IF ((SELECT e.idle_time FROM ents e WHERE e.id = :eid) < now_()) THEN
    BEGIN
      UPDATE ents e SET e.idle_time = now_() + 2 WHERE e.id = :eid;
      IF (wr > 4.5e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'wizard/widle1.wav', 1, 2);
      IF (wr < 1.5e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'wizard/widle2.wav', 1, 2);
    END
  END
END^

-- the 10 Hz monster frame: the state machine of ai.qc
-- wiz_side1 and wiz_run1 called at once by WizardCheckAttack: the frame (hover1, fly1), then ai_run(8) or ai_run(16)
-- inside the ai_run that asked (its own CheckAnyAttack, then the slide or movetogoal), then Wiz_IdleSound. The slide
-- after it, in the ai_run that asked, takes this one's movedist and enemy_yaw (globals): monster_think reads them back
CREATE OR ALTER PROCEDURE wizard_enter_run (eid INTEGER, side SMALLINT)
AS
DECLARE dist DOUBLE PRECISION; DECLARE ey DOUBLE PRECISION; DECLARE ctx INTEGER;
BEGIN
  EXECUTE PROCEDURE set_anim(eid, TRIM(IIF(side = 1, 'hover', 'fly')));
  dist = IIF(side = 1, 8, 16);
  SELECT vectoyaw(n.x - e.x, n.y - e.y) FROM ents e JOIN ents n ON n.id = e.enemy_id WHERE e.id = :eid INTO ey;
  ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'MOVEDIST', dist);
  ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'ENEMYYAW', ey);
  IF (check_attack(eid) = 0) THEN
  BEGIN
    IF ((SELECT e.attack_state FROM ents e WHERE e.id = :eid) = 2) THEN EXECUTE PROCEDURE ai_run_slide(eid, dist, ey);
    ELSE EXECUTE PROCEDURE move_to_goal(eid, dist);
  END
  EXECUTE PROCEDURE monster_idle_sound(eid, 'wizard', 'run', 0, NULL, 0);
END^

-- t_movetarget: a walking monster touching its corner (the boxes as SV_LinkEdict pads them, a unit each way; the
-- corner's '-8 -8 -8' to '8 8 8') heads for the next one, the first of its target's name (the ogre drags its
-- chainsaw); with none it stands for good. 1 when it stood
CREATE OR ALTER FUNCTION path_corner_touch (eid INTEGER) RETURNS SMALLINT
AS
DECLARE goal INTEGER; DECLARE gt VARCHAR(40); DECLARE nx INTEGER; DECLARE x DOUBLE PRECISION; DECLARE y DOUBLE PRECISION;
DECLARE mt VARCHAR(16);
BEGIN
  -- (the movetarget: the first corner its target names; the goalentity may be elsewhere, an enemy that died)
  SELECT c.id, c.target, e.mtype FROM ents e JOIN ents c ON c.id = (SELECT FIRST 1 m.id FROM ents m WHERE m.targetname = e.target ORDER BY m.id)
   WHERE e.id = :eid AND e.enemy_id IS NULL AND c.classname = 'path_corner'
     AND e.x + e.minx - 1 <= c.x + 9 AND e.x + e.maxx + 1 >= c.x - 9
     AND e.y + e.miny - 1 <= c.y + 9 AND e.y + e.maxy + 1 >= c.y - 9
     AND e.z + e.minz - 1 <= c.z + 9 AND e.z + e.maxz + 1 >= c.z - 9 INTO goal, gt, mt;
  IF (goal IS NULL) THEN RETURN 0;
  IF (mt = 'ogre') THEN EXECUTE PROCEDURE snd(eid, 2, 'ogre/ogdrag.wav', 1, 2);
  SELECT FIRST 1 c.id, c.x, c.y FROM ents c WHERE c.targetname = :gt ORDER BY c.id INTO nx, x, y;
  IF (nx IS NULL) THEN
  BEGIN
    UPDATE ents e SET e.goal_id = NULL, e.target = NULL, e.st = 'stand' WHERE e.id = :eid;
    EXECUTE PROCEDURE set_anim(eid, (SELECT t.stand_anim FROM ents e JOIN monster_types t ON t.name = e.mtype WHERE e.id = :eid));
    RETURN 1;
  END
  UPDATE ents e SET e.goal_id = :nx, e.target = :gt, e.ideal_yaw = vectoyaw(:x - e.x, :y - e.y) WHERE e.id = :eid;
  RETURN 0;
END^

-- boss_face: a new enemy if the one it has is dead, or one time in fifty (random() drawn either way: QCC evaluates
-- both sides of the ||; in single player the find comes back to the player), then ai_face
CREATE OR ALTER PROCEDURE boss_face (eid INTEGER)
AS
DECLARE r DOUBLE PRECISION; DECLARE en INTEGER;
BEGIN
  r = rnd();
  SELECT e.enemy_id FROM ents e WHERE e.id = :eid INTO en;
  IF (NOT EXISTS (SELECT 1 FROM ents p WHERE p.id = :en AND p.health > 0) OR r < 0.02e0) THEN
  BEGIN
    en = (SELECT FIRST 1 p.id FROM ents p WHERE p.classname = 'player');
    UPDATE ents e SET e.enemy_id = :en WHERE e.id = :eid;
  END
  IF (en IS NULL) THEN EXIT;
  UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT p.x FROM ents p WHERE p.id = :en) - e.x, (SELECT p.y FROM ents p WHERE p.id = :en) - e.y) WHERE e.id = :eid;
  EXECUTE PROCEDURE change_yaw(eid);
END^

-- boss_missile(p): a lava ball from p (forward, right, up) of the line to the enemy (makevectors of vectoangles, its
-- pitch the wrong way round as Quake's is), at the enemy (where it will be, leading it, above normal skill), 300 a
-- second, launch_spike's flying missile with the rocket's touch, gone after 6 s; then, the enemy dead, boss_idle1
CREATE OR ALTER PROCEDURE boss_missile (eid INTEGER, px DOUBLE PRECISION, py DOUBLE PRECISION, pz DOUBLE PRECISION)
AS
DECLARE en INTEGER; DECLARE x DOUBLE PRECISION; DECLARE y DOUBLE PRECISION; DECLARE z DOUBLE PRECISION;
DECLARE ex DOUBLE PRECISION; DECLARE ey DOUBLE PRECISION; DECLARE ez DOUBLE PRECISION; DECLARE evx DOUBLE PRECISION; DECLARE evy DOUBLE PRECISION;
DECLARE yw DOUBLE PRECISION; DECLARE pt DOUBLE PRECISION; DECLARE ox DOUBLE PRECISION; DECLARE oy DOUBLE PRECISION; DECLARE oz DOUBLE PRECISION;
DECLARE dx DOUBLE PRECISION; DECLARE dy DOUBLE PRECISION; DECLARE dz DOUBLE PRECISION; DECLARE tl DOUBLE PRECISION; DECLARE s INTEGER;
BEGIN
  SELECT e.enemy_id, e.x, e.y, e.z FROM ents e WHERE e.id = :eid INTO en, x, y, z;
  SELECT p.x, p.y, p.z, p.vx, p.vy FROM ents p WHERE p.id = :en INTO ex, ey, ez, evx, evy;
  IF (ex IS NULL) THEN BEGIN ex = 0; ey = 0; ez = 0; evx = 0; evy = 0; END
  -- vectoangles in whole degrees (PF_vectoangles casts them), its pitch up, which makevectors takes as down
  yw = TRUNC(ATAN2(ey - y, ex - x) * 180 / PI()) * PI() / 180;
  pt = TRUNC(ATAN2(ez - z, vlen(ex - x, ey - y, 0)) * 180 / PI()) * PI() / 180;
  ox = x + px * COS(pt) * COS(yw) + py * SIN(yw);
  oy = y + px * COS(pt) * SIN(yw) - py * COS(yw);
  oz = z - px * SIN(pt) + pz;
  IF ((SELECT g.skill FROM game g WHERE g.id = 1) > 1) THEN
  BEGIN
    tl = vlen(ex - ox, ey - oy, ez - oz) / 300;
    ex = ex + tl * evx; ey = ey + tl * evy;
  END
  dx = ex - ox; dy = ey - oy; dz = ez - oz;
  IF (vlen(dx, dy, dz) > 0) THEN
  BEGIN
    EXECUTE PROCEDURE launch_rocket(eid, ox, oy, oz, dx, dy, dz, 300, 100, 'progs/lavaball.mdl');   -- (T_MissileTouch's 100 + 20 random())
    SELECT MAX(r.id) FROM ents r WHERE r.classname = 'rocket' AND r.owner_id = :eid INTO s;
    UPDATE ents e SET e.effects = 0, e.avel_yaw = 100, e.nextthink = think_base() + 6 WHERE e.id = :s;   -- (T_MissileTouch: a rocket's touch)
  END
  EXECUTE PROCEDURE snd(eid, 1, 'boss1/throw.wav', 1, 1);
  IF (NOT EXISTS (SELECT 1 FROM ents p WHERE p.id = :en AND p.health > 0)) THEN
  BEGIN
    UPDATE ents e SET e.st = 'run' WHERE e.id = :eid;
    EXECUTE PROCEDURE set_anim(eid, 'walk');
  END
END^

-- Chthon's frames once risen: boss_missile1..23 round and round (boss_face each, the throws on 9 and 20), and once
-- the enemy is dead boss_idle1..31 (boss_face from idle2 on)
CREATE OR ALTER PROCEDURE boss_frame (eid INTEGER)
AS
DECLARE st VARCHAR(12); DECLARE af INTEGER; DECLARE ff INTEGER; DECLARE fc INTEGER; DECLARE anim VARCHAR(16);
BEGIN
  SELECT e.st, e.anim, e.anim_frame FROM ents e WHERE e.id = :eid INTO st, anim, af;
  SELECT a.first_frame, a.frame_count FROM anims a JOIN ents e ON e.model_id = a.model_id WHERE e.id = :eid AND a.anim = :anim INTO ff, fc;
  af = MOD(af + 1, fc);
  UPDATE ents e SET e.anim_frame = :af, e.frame = :ff + :af WHERE e.id = :eid;
  IF (st = 'missile' AND af = 8) THEN EXECUTE PROCEDURE boss_missile(eid, 100, 100, 200);
  ELSE IF (st = 'missile' AND af = 19) THEN EXECUTE PROCEDURE boss_missile(eid, 100, -100, 200);
  ELSE IF (st = 'missile' OR af <> 0) THEN EXECUTE PROCEDURE boss_face(eid);
END^

CREATE OR ALTER PROCEDURE monster_think (eid INTEGER)
AS
DECLARE st VARCHAR(12); DECLARE anim VARCHAR(16); DECLARE af INTEGER; DECLARE mid INTEGER; DECLARE enemy INTEGER; DECLARE flags INTEGER;
DECLARE mt VARCHAR(16); DECLARE ehp INTEGER; DECLARE t DOUBLE PRECISION; DECLARE ey DOUBLE PRECISION; DECLARE ctx INTEGER; DECLARE ehp_id INTEGER; DECLARE hunt SMALLINT = 0;
DECLARE ff INTEGER; DECLARE fc INTEGER; DECLARE atkst SMALLINT; DECLARE tgt VARCHAR(40); DECLARE goal INTEGER;
DECLARE run_spd DOUBLE PRECISION; DECLARE walk_spd DOUBLE PRECISION; DECLARE stand_a VARCHAR(16); DECLARE walk_a VARCHAR(16); DECLARE run_a VARCHAR(16);
DECLARE melee_a VARCHAR(16); DECLARE melee_f INTEGER; DECLARE missile_a VARCHAR(16); DECLARE missile_f VARCHAR(40); DECLARE idle_s VARCHAR(64);
DECLARE melee_ss VARCHAR(64); DECLARE missile_ss VARCHAR(64); DECLARE leap_s VARCHAR(64); DECLARE leap_d INTEGER; DECLARE missile_nm VARCHAR(40); DECLARE missile_sk VARCHAR(40);
DECLARE x DOUBLE PRECISION; DECLARE y DOUBLE PRECISION; DECLARE z DOUBLE PRECISION; DECLARE gx DOUBLE PRECISION; DECLARE gy DOUBLE PRECISION; DECLARE gz DOUBLE PRECISION;
DECLARE d DOUBLE PRECISION; DECLARE gt VARCHAR(40); DECLARE gw DOUBLE PRECISION; DECLARE pvs d_pvs; DECLARE lf INTEGER; DECLARE ex DOUBLE PRECISION;
DECLARE wl SMALLINT; DECLARE wt INTEGER; DECLARE k SMALLINT; DECLARE melee_fs VARCHAR(40); DECLARE fmv DOUBLE PRECISION; DECLARE mseq VARCHAR(160); DECLARE sseq VARCHAR(160); DECLARE aseq VARCHAR(160); DECLARE afr INTEGER;
BEGIN
  t = now_();
  SELECT e.st, e.anim, e.anim_frame, e.model_id, e.enemy_id, e.flags, e.mtype, e.attack_state, e.target, e.goal_id, e.x, e.y, e.z, e.leaf
    FROM ents e WHERE e.id = :eid INTO st, anim, af, mid, enemy, flags, mt, atkst, tgt, goal, x, y, z, lf;
  SELECT t.run_speed, t.walk_speed, t.stand_anim, t.walk_anim, t.run_anim, t.melee_anim, t.melee_frame, t.missile_anim, t.missile_frames, t.idle_snd,
         t.melee_start_snd, t.missile_start_snd, t.leap_snd, t.leap_dmg, t.missile_frames_nm, t.missile_skip, t.melee_frames, t.melee_seq, t.missile_seq
    FROM monster_types t WHERE t.name = :mt INTO run_spd, walk_spd, stand_a, walk_a, run_a, melee_a, melee_f, missile_a, missile_f, idle_s,
         melee_ss, missile_ss, leap_s, leap_d, missile_nm, missile_sk, melee_fs, mseq, sseq;
  -- walkmonster_start_go (the first think, its nextthink still 0): this think as any other, its next spread by
  -- random() × 0.5
  IF (EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND e.nextthink = 0 AND e.st <> 'cruc')) THEN   -- (zombie_cruc1 draws nothing)
  BEGIN
    -- (flymonster_start_go, swimmonster_start_go: FL_FLY or FL_SWIM from now)
    UPDATE ents e SET e.nextthink = -1, e.takedamage = 2, e.flags = BIN_OR(e.flags, (SELECT BIN_AND(t.flags, 3) FROM monster_types t WHERE t.name = e.mtype)) WHERE e.id = :eid;
    -- (walkmonster_start_go and flymonster_start_go try walkmove(0, 0), which settles a walker within a step of where
    -- it dropped: onto a ledge under part of its box; "in wall" when it fails, and nothing else)
    IF (BIN_AND((SELECT t.flags FROM monster_types t WHERE t.name = :mt), 2) = 0) THEN ctx = move_step(eid, 0, 0, 0);
    EXECUTE PROCEDURE monster_think(eid);
    -- (a walker's twice: start_go's missing braces run th_stand after th_walk, and stand1's ai_stand, its pausetime
    -- still 0, goes straight back to th_walk, walk1 again with its draw and its step)
    -- If walk1's ai_walk found the player, HuntTarget's run is undone the same way: stand1 and walk1 again, and from
    -- then on it walks at the player (its goalentity) in its walk frames, FindTarget finding nothing new while the
    -- player is its enemy, until a pain or a sight of another sends it to th_run
    IF (st = 'walk' AND EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND e.st = 'run' AND e.enemy_id IS NOT NULL)) THEN
    BEGIN
      UPDATE ents e SET e.st = 'walk', e.goal_id = e.enemy_id WHERE e.id = :eid;
      EXECUTE PROCEDURE set_anim(eid, (SELECT t.walk_anim FROM monster_types t WHERE t.name = :mt));
    END
    IF (st = 'walk' AND EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND e.st = 'walk')) THEN
    BEGIN
      UPDATE ents e SET e.anim_frame = -1, e.nextthink = -1 WHERE e.id = :eid;
      EXECUTE PROCEDURE monster_think(eid);
    END
    -- (walkmonster_start_go and swimmonster_start_go spread the next think; flymonster_start_go does not)
    IF (BIN_AND((SELECT t.flags FROM monster_types t WHERE t.name = :mt), 1) = 0) THEN
      UPDATE ents e SET e.nextthink = e.nextthink + rnd() * 0.5e0 WHERE e.id = :eid AND e.nextthink IS NOT NULL;
    EXIT;
  END
  UPDATE ents e SET e.nextthink = :t + 0.1e0 WHERE e.id = :eid;
  IF (st = 'dead' OR st = 'cruc') THEN
  BEGIN
    IF (st = 'cruc') THEN
    BEGIN
      UPDATE ents e SET e.anim_frame = MOD(e.anim_frame + 1, 6), e.frame = COALESCE((SELECT a.first_frame FROM anims a WHERE a.model_id = :mid AND a.anim = 'cruc_'), 0) + MOD(e.anim_frame + 1, 6) WHERE e.id = :eid;
      -- zombie_cruc1: one time in ten as the six frames come round
      IF (MOD((SELECT e.anim_frame FROM ents e WHERE e.id = :eid), 6) = 0 AND rnd() < 0.1e0) THEN EXECUTE PROCEDURE snd(eid, 2, 'zombie/idle_w2.wav', 1, 1);
      -- zombie_cruc2 to 6: the next frame in 0.1 to 0.2 s (self.nextthink = time + 0.1 + random() * 0.1)
      UPDATE ents e SET e.nextthink = :t + 0.1e0 + rnd() * 0.1e0 WHERE e.id = :eid AND MOD(e.anim_frame, 6) <> 0;
    END
    ELSE UPDATE ents e SET e.nextthink = NULL WHERE e.id = :eid;
    EXIT;
  END
  IF (anim IS NULL) THEN
  BEGIN
    EXECUTE PROCEDURE set_anim(eid, CASE st WHEN 'run' THEN run_a WHEN 'walk' THEN walk_a ELSE stand_a END);
    SELECT e.anim FROM ents e WHERE e.id = :eid INTO anim;
    af = 0;
  END
  SELECT a.first_frame, a.frame_count FROM anims a WHERE a.model_id = :mid AND a.anim = :anim INTO ff, fc;
  IF (ff IS NULL) THEN BEGIN ff = 0; fc = 12; END   -- no such animation (model missing): a typical run length, so attack frames still come
  IF (mt = 'wizard' AND anim = 'hover') THEN fc = 8;            -- wiz_stand, wiz_walk, wiz_side: hover1..8

  -- the enemy died? (seen by ai_run, ai_walk, ai_stand: an attack's frames, ai_face and ai_charge, play on to its end,
  -- and a pain's, which look at no enemy: th_run's first frame sees it after)
  IF (mt <> 'boss' AND ((enemy IS NOT NULL AND st NOT IN ('melee', 'missile', 'pain')) OR (enemy IS NULL AND st = 'run'))) THEN
  BEGIN
    SELECT e.health FROM ents e WHERE e.id = :enemy INTO ehp;
    IF (ehp IS NULL OR ehp <= 0) THEN
    BEGIN
      -- ai_run: back to the player it was hunting before a monster hurt it (HuntTarget), if alive
      ehp_id = enemy;
      enemy = NULL;
      SELECT o.id FROM ents e JOIN ents o ON o.id = e.oldenemy_id WHERE e.id = :eid AND o.health > 0 INTO enemy;
      IF (enemy IS NOT NULL) THEN
      BEGIN
        -- (HuntTarget: the run toward it, its ideal_yaw, attack_finished a second on)
        UPDATE ents e SET e.enemy_id = :enemy, e.oldenemy_id = NULL, e.goal_id = NULL, e.st = 'run', e.attack_finished = IIF(nightmare() = 1, e.attack_finished, :t + 1),
               e.ideal_yaw = vectoyaw((SELECT n.x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT n.y FROM ents n WHERE n.id = :enemy) - e.y) WHERE e.id = :eid;
        -- in a run frame ai_run goes on with the new enemy (its sight, an attack, the move) in this frame
        IF (st <> 'run') THEN
        BEGIN
          EXECUTE PROCEDURE set_anim(eid, run_a);
          EXIT;
        END
        hunt = 1;
      END
      ELSE
      BEGIN
      UPDATE ents e SET e.enemy_id = NULL, e.oldenemy_id = NULL WHERE e.id = :eid;
      IF (st IN ('run', 'melee', 'missile')) THEN
      BEGIN
        -- (the run frame's function draws its idle sound before ai_run sees the enemy dead)
        IF (st = 'run') THEN EXECUTE PROCEDURE monster_idle_sound(eid, mt, st, MOD(af + 1, fc), idle_s, 1);
        -- th_walk if it has a movetarget (any entity its target names: a corner, or E1M6's shambler's door), its walk1
        -- running now, its step and its draw; its goalentity is still the dead enemy, toward which it walks until it
        -- touches its corner; else th_stand
        IF (tgt IS NOT NULL AND EXISTS (SELECT 1 FROM ents c WHERE c.targetname = :tgt)) THEN
        BEGIN
          UPDATE ents e SET e.st = 'walk', e.goal_id = IIF(e.goal_id < 0, e.goal_id, :ehp_id) WHERE e.id = :eid;
          EXECUTE PROCEDURE set_anim(eid, walk_a);
          UPDATE ents e SET e.anim_frame = IIF(:walk_a = 'hover', 7, COALESCE((SELECT a.frame_count - 1 FROM anims a WHERE a.model_id = e.model_id AND a.anim = :walk_a), 0)) WHERE e.id = :eid;
          EXECUTE PROCEDURE monster_think(eid);
        END
        ELSE
        BEGIN
          UPDATE ents e SET e.st = 'stand' WHERE e.id = :eid;
          EXECUTE PROCEDURE set_anim(eid, stand_a);
        END
        -- (and the draw the run frame makes after its ai_run: ogre_run1's, the shambler's)
        IF (st = 'run') THEN EXECUTE PROCEDURE monster_idle_sound(eid, mt, st, MOD(af + 1, fc), idle_s, 0);
        EXIT;
      END
      END
    END
  END

  IF (st = 'stand' OR st = 'walk' OR st = 'rise') THEN
  BEGIN
    EXECUTE PROCEDURE monster_idle_sound(eid, mt, st, MOD(af + 1, fc), idle_s, 1);
    -- ai_stand / ai_walk: look for the player every frame (FindTarget; cheap out of the player's PVS)
    IF (st <> 'rise') THEN
    BEGIN
      enemy = find_target(eid);
      IF (enemy > 0) THEN
      BEGIN
        -- (this think's frame function ran first: its frame is set when FoundTarget hands over to the run)
        UPDATE ents e SET e.anim_frame = MOD(:af + 1, :fc), e.frame = :ff + MOD(:af + 1, :fc) WHERE e.id = :eid;
        EXECUTE PROCEDURE found_target(eid, enemy);
        -- (and the draw the frame's function makes after its ai_stand or ai_walk, which ran on: ogre_walk6's drag)
        EXECUTE PROCEDURE monster_idle_sound(eid, mt, st, MOD(af + 1, fc), idle_s, 0);
        EXIT;
      END
    END
    IF (st = 'walk' AND tgt IS NOT NULL) THEN
    BEGIN
      -- walkmonster_start_go: the first corner (goalentity, movetarget) and the way to it, once
      IF (goal IS NULL) THEN
      BEGIN
        SELECT FIRST 1 e.id, e.x, e.y FROM ents e WHERE e.targetname = :tgt AND e.classname = 'path_corner' ORDER BY e.id INTO goal, gx, gy;
        -- (flymonster_start_go sets no ideal_yaw toward it: a flyer keeps the one it has)
        IF (goal IS NOT NULL) THEN UPDATE ents e SET e.goal_id = :goal, e.ideal_yaw = IIF(BIN_AND(e.flags, 1) <> 0, e.ideal_yaw, vectoyaw(:gx - e.x, :gy - e.y)) WHERE e.id = :eid;
        ELSE
        BEGIN
          -- a target that is no path_corner (E1M6's shambler opens a door when it dies): it stands (pausetime 99999999)
          UPDATE ents e SET e.st = 'stand' WHERE e.id = :eid;
          EXECUTE PROCEDURE set_anim(eid, stand_a);
          EXIT;
        END
      END
      IF (goal IS NOT NULL) THEN
      BEGIN
        -- ai_walk: movetogoal along ideal_yaw; touching the corner (t_movetarget) turns it to the next, or, at the
        -- path's end, stands it for good
        EXECUTE PROCEDURE move_to_goal(eid, frame_move(mid, ff + MOD(af + 1, fc), walk_spd));
        -- (what the step touched may have hurt it: its pain's frame stands, the rest of the frame function draws on)
        IF (NOT EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND e.st = :st)) THEN
        BEGIN
          IF (EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid)) THEN EXECUTE PROCEDURE monster_idle_sound(eid, mt, st, MOD(af + 1, fc), idle_s, 0);
          EXIT;
        END
        IF (path_corner_touch(eid) = 1) THEN EXIT;
      END
    END
    -- advance the frame
    af = af + 1;
    IF (af >= fc) THEN
    BEGIN
      af = 0;
      IF (st = 'rise') THEN
      BEGIN
        -- boss_rise17's next think is boss_missile1: its frame now, with its boss_face
        UPDATE ents e SET e.st = 'missile', e.takedamage = 0 WHERE e.id = :eid;
        EXECUTE PROCEDURE set_anim(eid, 'attack');
        EXECUTE PROCEDURE boss_face(eid);
        EXIT;
      END
    END
    UPDATE ents e SET e.anim_frame = :af, e.frame = :ff + :af WHERE e.id = :eid;
    EXECUTE PROCEDURE monster_idle_sound(eid, mt, st, af, idle_s, 0);
    EXIT;
  END

  IF (mt = 'boss' AND st IN ('run', 'missile')) THEN
  BEGIN
    EXECUTE PROCEDURE boss_frame(eid);
    EXIT;
  END
  IF (st = 'run') THEN
  BEGIN
    -- the run frame's function: its frame first (OP_STATE), the idle sound some draw before ai_run, ai_run, and the one
    -- others draw after it, which comes however ai_run ended
    af = MOD(af + 1, fc);
    UPDATE ents e SET e.anim_frame = :af, e.frame = :ff + :af WHERE e.id = :eid;
    -- zombie_run1 clears inpain, however the run was entered (FoundTarget's HuntTarget mid-pain too)
    IF (mt = 'zombie' AND af = 0) THEN UPDATE ents e SET e.inpain = 0 WHERE e.id = :eid AND e.inpain <> 0;
    EXECUTE PROCEDURE monster_idle_sound(eid, mt, st, af, idle_s, 1);
    k = 0;
    WHILE (k = 0) DO
    BEGIN
    k = 1;
    IF (enemy IS NULL) THEN
    BEGIN
      UPDATE ents e SET e.st = 'stand' WHERE e.id = :eid;
      EXECUTE PROCEDURE set_anim(eid, stand_a);
      LEAVE;
    END
    -- leaping: wait until we land
    IF (atkst = 5) THEN
    BEGIN
      SELECT e.flags FROM ents e WHERE e.id = :eid INTO flags;
      IF (BIN_AND(flags, 512) <> 0) THEN
      BEGIN
        UPDATE ents e SET e.attack_state = 1, e.movetype = 4 WHERE e.id = :eid;
        EXECUTE PROCEDURE set_anim(eid, run_a);
      END
      ELSE
      BEGIN
        -- Demon_JumpTouch: hurt the enemy if we land on them
        SELECT vlen(a.x - b.x, a.y - b.y, 0) FROM ents a CROSS JOIN ents b WHERE a.id = :eid AND b.id = :enemy INTO d;
        IF (d < 48 AND (SELECT e.attack_finished FROM ents e WHERE e.id = :eid) < t) THEN
        BEGIN
          IF (leap_s IS NOT NULL) THEN EXECUTE PROCEDURE snd(eid, 1, leap_s, 1, 1);   -- Tar_JumpTouch
          EXECUTE PROCEDURE t_damage(enemy, eid, eid, 10 + FLOOR(rnd() * 10) + leap_d);
          UPDATE ents e SET e.attack_finished = :t + 1 WHERE e.id = :eid;
        END
      END
      LEAVE;
    END
    -- ai_run on a live enemy: show_hostile a second on (others that see it through FindTarget's sight_entity wake),
    -- and enemy_infront's makevectors(self.angles)
    UPDATE ents e SET e.show_hostile = think_base() + 1 WHERE e.id = :eid;
    EXECUTE PROCEDURE mv_set(0, (SELECT e.yaw FROM ents e WHERE e.id = :eid));
    -- (and the globals enemy_vis and enemy_range, which outlive it: the next WizardAttackFinished, anyone's, reads them)
    UPDATE game g SET g.enemy_vis = visible(:eid, :enemy), g.enemy_range = ent_range(:eid, :enemy) WHERE g.id = 1;
    -- enemy_yaw: the melee, missile and slide branches turn to it; movetogoal keeps the ideal_yaw it has (FoundTarget's
    -- or the chase's)
    SELECT vectoyaw(n.x - e.x, n.y - e.y) FROM ents e CROSS JOIN ents n WHERE e.id = :eid AND n.id = :enemy INTO ey;
    IF (atkst = 3 OR atkst = 4) THEN UPDATE ents e SET e.ideal_yaw = :ey WHERE e.id = :eid;
    IF (atkst = 3) THEN                                    -- ai_run_melee
    BEGIN
      EXECUTE PROCEDURE change_yaw(eid);
      IF (facing_ideal(eid) = 1) THEN
      BEGIN
        EXECUTE PROCEDURE start_attack(eid, 1);
      END
      LEAVE;
    END
    IF (atkst = 4) THEN                                    -- ai_run_missile
    BEGIN
      EXECUTE PROCEDURE change_yaw(eid);
      IF (facing_ideal(eid) = 1) THEN
      BEGIN
        EXECUTE PROCEDURE start_attack(eid, 0);
      END
      LEAVE;
    END
    ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'MOVEDIST', NULL);
    ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'ENEMYYAW', NULL);
    IF (check_attack(eid) = 1) THEN LEAVE;
    IF ((SELECT e.attack_state FROM ents e WHERE e.id = :eid) = 2) THEN
    BEGIN
      -- ai_run_slide, by movedist: this frame's, or a wiz_side1 or wiz_run1 entered inside check_attack's
      EXECUTE PROCEDURE ai_run_slide(eid, COALESCE(CAST(RDB$GET_CONTEXT('USER_TRANSACTION', 'MOVEDIST') AS DOUBLE PRECISION), frame_move(mid, ff + af, run_spd)),
        COALESCE(CAST(RDB$GET_CONTEXT('USER_TRANSACTION', 'ENEMYYAW') AS DOUBLE PRECISION), ey));
    END
    ELSE IF (run_spd > 0) THEN EXECUTE PROCEDURE move_to_goal(eid, frame_move(mid, ff + af, run_spd));
    ELSE EXECUTE PROCEDURE change_yaw(eid);
    END
    -- HuntTarget's think (th_run) is the next frame's, unless ai_run went on into an attack or the wizard into its
    -- other run: run1 next (this frame shown till then)
    IF (hunt = 1 AND EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND e.st = 'run' AND e.anim = :anim AND e.anim_frame = :af)) THEN
      UPDATE ents e SET e.anim = :run_a, e.anim_frame = COALESCE((SELECT a.frame_count - 1 FROM anims a WHERE a.model_id = e.model_id AND a.anim = :run_a), 0) WHERE e.id = :eid;
    EXECUTE PROCEDURE monster_idle_sound(eid, mt, 'run', af, idle_s, 0);
    EXIT;
  END

  IF (st = 'melee' OR st = 'missile') THEN
  BEGIN
    -- the next frame, as the frame function that sets it acts (army_atk5 fires on entering $shoot5), over the frames
    -- never shown (sham_magic6 goes on to sham_magic9); an attack with its own sequence of frames counts positions in it
    aseq = IIF(st = 'melee', mseq, sseq);
    IF (aseq IS NOT NULL AND anim = IIF(st = 'melee', melee_a, missile_a)) THEN fc = seq_len(aseq); ELSE aseq = NULL;
    af = af + 1;
    WHILE (st = 'missile' AND missile_sk IS NOT NULL AND POSITION(',' || af || ',', ',' || missile_sk || ',') > 0) DO af = af + 1;
    IF (af >= fc) THEN
    BEGIN
      -- the shambler's swing into its other swing, its first frame now (its sound, its charge)
      IF (mt = 'shambler' AND st = 'melee' AND anim IN ('swingl', 'swingr') AND (SELECT e.count_ FROM ents e WHERE e.id = :eid) = 1) THEN
      BEGIN
        EXECUTE PROCEDURE set_anim(eid, TRIM(IIF(anim = 'swingl', 'swingr', 'swingl')));
        UPDATE ents e SET e.anim_frame = -1, e.count_ = 0 WHERE e.id = :eid;
        IF (melee_ss IS NOT NULL) THEN EXECUTE PROCEDURE snd(eid, 2, melee_ss, 1, 1);
        EXECUTE PROCEDURE monster_think(eid);
        EXIT;
      END
      -- the last frame's function goes on to th_run: run1 comes now, with its think (the run's move); the wizard's to
      -- wiz_side1 or wiz_run1, as WizardAttackFinished chose on wiz_fast10
      UPDATE ents e SET e.st = 'run' WHERE e.id = :eid;
      IF (mt = 'wizard') THEN run_a = TRIM(IIF((SELECT e.attack_state FROM ents e WHERE e.id = :eid) = 2, 'hover', 'fly'));
      EXECUTE PROCEDURE set_anim(eid, run_a);
      UPDATE ents e SET e.anim_frame = IIF(:run_a = 'hover', 7, COALESCE((SELECT a.frame_count - 1 FROM anims a WHERE a.model_id = e.model_id AND a.anim = :run_a), 0)) WHERE e.id = :eid;
      EXECUTE PROCEDURE monster_think(eid);
      EXIT;
    END
    -- ai_face on the attack frames whose function faces (not the think that goes on into the run, nor the fiend's
    -- frames in the air); act on the key frames
    afr = IIF(aseq IS NULL, ff + af, seq_at(aseq, af));
    IF (mt = 'zombie' AND anim = 'attb' AND af = 13) THEN afr = afr - 1;    -- zombie_attb14 shows $attb13 again (zombie.qc), and faces
    IF (enemy IS NOT NULL AND frame_faces(mid, afr) = 1) THEN
    BEGIN
      UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT y FROM ents n WHERE n.id = :enemy) - e.y) WHERE e.id = :eid;
      EXECUTE PROCEDURE change_yaw(eid);
    END
    UPDATE ents e SET e.anim_frame = :af, e.frame = :afr WHERE e.id = :eid;
    -- demon1_jump10: in the air, the next think 3 s off (stuck, it leaps again from demon1_jump1); landing comes first
    IF (st = 'missile' AND mt = 'demon1' AND anim = missile_a AND af = 9) THEN UPDATE ents e SET e.anim_frame = -1, e.nextthink = :t + 3 WHERE e.id = :eid;
    -- ai_charge(n): the frame's step at the enemy (movetogoal), before its blow
    fmv = frame_move(mid, afr, NULL);
    IF (fmv IS NOT NULL AND enemy IS NOT NULL) THEN EXECUTE PROCEDURE move_to_goal(eid, fmv);
    -- knight_runatk2..10: ai_charge_side (a pass to the enemy's left), the middle five swinging (ai_melee_side)
    IF (st = 'melee' AND mt = 'knight' AND anim = 'runattack' AND af BETWEEN 1 AND 9 AND enemy IS NOT NULL) THEN
      EXECUTE PROCEDURE knight_charge_side(eid, IIF(af BETWEEN 4 AND 8, 1, 0));
    IF (st = 'melee' AND anim = melee_a AND (af = melee_f OR POSITION(',' || af || ',', ',' || COALESCE(melee_fs, '') || ',') > 0)) THEN EXECUTE PROCEDURE monster_melee(eid);
    -- the other blows: ogre_swing5..11 (the chainsaw; the ogre turns up to 25 degrees on each), sham_swingl7, swingr7
    IF (st = 'melee' AND mt = 'ogre' AND anim = 'swing' AND af BETWEEN 4 AND 10) THEN
    BEGIN
      EXECUTE PROCEDURE monster_melee(eid);
      UPDATE ents e SET e.yaw = e.yaw + rnd() * 25 WHERE e.id = :eid;
    END
    IF (st = 'melee' AND mt = 'shambler' AND anim IN ('swingl', 'swingr') AND af = 6) THEN EXECUTE PROCEDURE monster_melee(eid);
    -- sham_swingr9 charges twice (1, then 10); both last swing frames go on into the other swing one time in two
    -- (random() < 0.5: the next think is sham_swingl1 or sham_swingr1, kept in count_)
    IF (st = 'melee' AND mt = 'shambler' AND anim IN ('swingl', 'swingr') AND af = 8) THEN
    BEGIN
      IF (anim = 'swingr' AND enemy IS NOT NULL) THEN
      BEGIN
        UPDATE ents e SET e.ideal_yaw = vectoyaw((SELECT x FROM ents n WHERE n.id = :enemy) - e.x, (SELECT y FROM ents n WHERE n.id = :enemy) - e.y) WHERE e.id = :eid;
        EXECUTE PROCEDURE change_yaw(eid);
        EXECUTE PROCEDURE move_to_goal(eid, 10);
      END
      UPDATE ents e SET e.count_ = IIF(rnd() < 0.5e0, 1, 0) WHERE e.id = :eid;
    END
    -- wiz_fast10: SUB_AttackFinished(2)
    IF (st = 'missile' AND mt = 'wizard' AND anim = missile_a AND af = 9 AND nightmare() = 0) THEN UPDATE ents e SET e.attack_finished = :t + 2 WHERE e.id = :eid;
    -- and WizardAttackFinished: near and in sight by the globals the last ai_run left (anyone's), slide; else straight
    IF (st = 'missile' AND mt = 'wizard' AND anim = missile_a AND af = 9) THEN
      UPDATE ents e SET e.attack_state = (SELECT IIF(g.enemy_range < 2 AND g.enemy_vis = 1, 2, 1) FROM game g WHERE g.id = 1) WHERE e.id = :eid;
    -- sham_magic3: the next think 0.2 s later (the charge held), and the flash's model an edict of its own (self.owner,
    -- SUB_Remove 0.7 s on), which sham_magic6 removes as it casts (the edict kept in linked_id, negated: no door's; the shambler's owner)
    IF (st = 'missile' AND mt = 'shambler' AND anim = 'magic' AND af = 2) THEN
    BEGIN
      UPDATE ents e SET e.nextthink = e.nextthink + 0.2e0, e.linked_id = -ed_alloc() WHERE e.id = :eid;
      EXECUTE PROCEDURE ed_free_later((SELECT -e.linked_id FROM ents e WHERE e.id = :eid), 0.7e0);
    END
    IF (st = 'missile' AND mt = 'shambler' AND anim = 'magic' AND af = 5) THEN
    BEGIN
      -- (its owner stays that edict's number: trace_move lets whatever takes it next through, as QuakeC does)
      EXECUTE PROCEDURE ed_free((SELECT -e.linked_id FROM ents e WHERE e.id = :eid));
    END
    -- ogre_smash11: the next think up to 0.2 s later
    IF (st = 'melee' AND mt = 'ogre' AND anim = 'smash' AND af = 10) THEN UPDATE ents e SET e.nextthink = e.nextthink + rnd() * 0.2e0 WHERE e.id = :eid;
    -- (the zombie throws on its throw's last frame: atta13, attb14, attc12)
    IF (st = 'missile' AND POSITION(',' || af || ',', ',' || missile_f || ',') > 0 AND (mt <> 'zombie' OR af = fc - 1)) THEN EXECUTE PROCEDURE monster_missile(eid);
    -- the frames that fire only on nightmare (shambler.qc: sham_magic11 casts a fourth bolt)
    IF (st = 'missile' AND missile_nm IS NOT NULL AND nightmare() = 1 AND POSITION(',' || af || ',', ',' || missile_nm || ',') > 0) THEN EXECUTE PROCEDURE monster_missile(eid);
    EXIT;
  END

  IF (st = 'pain') THEN
  BEGIN
    af = af + 1;
    IF (af >= fc) THEN
    BEGIN
      IF (mt = 'boss') THEN
      BEGIN
        -- boss_shocka10 (b, c) goes on to boss_missile1
        UPDATE ents e SET e.st = 'missile' WHERE e.id = :eid;
        EXECUTE PROCEDURE set_anim(eid, 'attack');
        EXECUTE PROCEDURE boss_face(eid);
        EXIT;
      END
      -- the last pain frame goes on into th_run (army_pain6 → army_run1): run1 comes now, with its think; the
      -- zombie's run1 clears inpain. Without an enemy too (hurt by the world: lava, a trap): run1's ai_run finds
      -- the world dead and goes to th_walk or th_stand, its frame's draws made all the same
      UPDATE ents e SET e.st = 'run', e.inpain = 0 WHERE e.id = :eid;
      EXECUTE PROCEDURE set_anim(eid, run_a);
      UPDATE ents e SET e.anim_frame = COALESCE((SELECT a.frame_count - 1 FROM anims a WHERE a.model_id = e.model_id AND a.anim = :run_a), 0) WHERE e.id = :eid;
      EXECUTE PROCEDURE monster_think(eid);
      EXIT;
    END
    UPDATE ents e SET e.anim_frame = :af, e.frame = :ff + :af WHERE e.id = :eid;
    EXECUTE PROCEDURE step_move(eid);
    -- the zombie down (zombie_paine10..12): not solid on the ground, lying 5 s (health back to 60), then up only where
    -- there is room (walkmove(0, 0)), else down again for another 5 s
    IF (mt = 'zombie' AND anim = 'paine') THEN
    BEGIN
      IF (af = 9) THEN UPDATE ents e SET e.solid = 0 WHERE e.id = :eid;
      ELSE IF (af = 10) THEN UPDATE ents e SET e.nextthink = e.nextthink + 5, e.health = 60 WHERE e.id = :eid;
      ELSE IF (af = 11) THEN
      BEGIN
        EXECUTE PROCEDURE snd(eid, 2, 'zombie/z_idle.wav', 1, 2);
        UPDATE ents e SET e.health = 60, e.solid = 3 WHERE e.id = :eid;
        IF (move_step(eid, 0, 0, 0) = 0) THEN UPDATE ents e SET e.anim_frame = 9, e.solid = 0 WHERE e.id = :eid;
      END
    END
    EXIT;
  END

  IF (st = 'die') THEN
  BEGIN
    af = af + 1;
    IF (af >= fc) THEN
    BEGIN
      UPDATE ents e SET e.st = 'dead', e.anim_frame = :fc - 1, e.frame = :ff + :fc - 1, e.nextthink = NULL WHERE e.id = :eid;
      IF (mt = 'boss') THEN DELETE FROM ents e WHERE e.id = :eid;
      EXIT;
    END
    UPDATE ents e SET e.anim_frame = :af, e.frame = :ff + :af WHERE e.id = :eid;
    IF (af = die_solid_frame(mt)) THEN UPDATE ents e SET e.solid = 0, e.minz = -24, e.maxz = -8 WHERE e.id = :eid;
    IF (af = 2) THEN EXECUTE PROCEDURE drop_backpack(eid);
    EXECUTE PROCEDURE step_move(eid);
    EXIT;
  END
END^

-- the END's spiked ball: glides from path corner to path corner (its target
-- chain is the destinations; the first corner's target keeps the teleport
-- destination name while the ball itself keeps 'target' = next corner)
CREATE OR ALTER PROCEDURE teleporttrain_next (eid INTEGER)
AS
DECLARE tgt VARCHAR(40); DECLARE cx DOUBLE PRECISION; DECLARE cy DOUBLE PRECISION; DECLARE cz DOUBLE PRECISION; DECLARE ctarget VARCHAR(40);
DECLARE px DOUBLE PRECISION; DECLARE py DOUBLE PRECISION; DECLARE pz DOUBLE PRECISION; DECLARE spd DOUBLE PRECISION; DECLARE dl DOUBLE PRECISION;
DECLARE dest VARCHAR(40);
BEGIN
  SELECT e.noise1, e.x, e.y, e.z, e.speed, e.target FROM ents e WHERE e.id = :eid INTO tgt, px, py, pz, spd, dest;
  IF (tgt IS NULL) THEN tgt = dest;                              -- first call: the ball's target is the first corner
  SELECT FIRST 1 e.x, e.y, e.z, e.target FROM ents e WHERE e.targetname = :tgt AND e.classname = 'path_corner' INTO cx, cy, cz, ctarget;
  IF (cx IS NULL) THEN EXIT;
  dl = vlen(cx - px, cy - py, cz - pz);
  IF (dl < 4) THEN
  BEGIN
    -- arrived: head for the next corner
    UPDATE ents e SET e.noise1 = :ctarget, e.vx = 0, e.vy = 0, e.vz = 0, e.nextthink = think_base() + 0.05e0 WHERE e.id = :eid;
    EXIT;
  END
  UPDATE ents e SET e.noise1 = :tgt, e.x = e.x + (:cx - e.x) / :dl * MINVALUE(:dl, :spd * 0.05e0),
         e.y = e.y + (:cy - e.y) / :dl * MINVALUE(:dl, :spd * 0.05e0), e.z = e.z + (:cz - e.z) / :dl * MINVALUE(:dl, :spd * 0.05e0),
         e.yaw = MOD(e.yaw + 5, 360), e.nextthink = think_base() + 0.05e0 WHERE e.id = :eid;
  EXECUTE PROCEDURE link_ent(eid);
END^

-- a console helper: put a monster in front of the player (impulse-free cheating)
CREATE OR ALTER PROCEDURE spawn_monster (mname VARCHAR(16), dist DOUBLE PRECISION)
RETURNS (id INTEGER)
AS
DECLARE px DOUBLE PRECISION; DECLARE py DOUBLE PRECISION; DECLARE pz DOUBLE PRECISION; DECLARE yaw DOUBLE PRECISION;
DECLARE mmodel VARCHAR(40); DECLARE mhp INTEGER; DECLARE mhull SMALLINT; DECLARE mmaxz DOUBLE PRECISION; DECLARE mflags INTEGER; DECLARE mys DOUBLE PRECISION; DECLARE stand VARCHAR(16);
BEGIN
  SELECT e.x, e.y, e.z, e.yaw FROM ents e WHERE e.id = player_ent() INTO px, py, pz, yaw;
  SELECT t.model, t.health, t.hull, t.maxz, t.flags, t.yaw_speed, t.stand_anim FROM monster_types t WHERE t.name = :mname
    INTO mmodel, mhp, mhull, mmaxz, mflags, mys, stand;
  IF (mmodel IS NULL) THEN EXIT;
  EXECUTE PROCEDURE spawn_ent('monster_' || mname, px + COS(yaw * 0.0174532925e0) * dist, py + SIN(yaw * 0.0174532925e0) * dist, pz + 8) RETURNING_VALUES id;
  EXECUTE PROCEDURE set_model(id, mmodel);
  UPDATE ents e SET e.mtype = :mname, e.health = :mhp, e.max_health = :mhp, e.solid = 3, e.takedamage = 2,
         e.movetype = IIF(BIN_AND(:mflags, 3) <> 0, 5, 4), e.flags = BIN_OR(32, :mflags), e.yaw_speed = :mys, e.yaw = anglemod(:yaw + 180),
         e.minx = IIF(:mhull = 2, -32, -16), e.miny = IIF(:mhull = 2, -32, -16), e.minz = -24,
         e.maxx = IIF(:mhull = 2, 32, 16), e.maxy = IIF(:mhull = 2, 32, 16), e.maxz = :mmaxz,
         e.st = 'stand', e.anim = :stand, e.ideal_yaw = e.yaw, e.spawn_x = e.x, e.spawn_y = e.y, e.spawn_z = e.z,
         e.think = 'monster_think', e.nextthink = think_base() + 0.1e0 WHERE e.id = :id;
  IF (mname = 'fish') THEN UPDATE ents e SET e.maxz = 24 WHERE e.id = :id;
  IF (mname = 'oldone') THEN UPDATE ents e SET e.minx = -160, e.miny = -128, e.maxx = 160, e.maxy = 128, e.maxz = 256, e.takedamage = 0, e.movetype = 0 WHERE e.id = :id;
  UPDATE game g SET g.total_monsters = g.total_monsters + 1 WHERE g.id = 1;
  IF (BIN_AND(mflags, 3) = 0) THEN
  BEGIN
    UPDATE ents e SET e.z = e.z + 1 WHERE e.id = :id;          -- walkmonster_start_go: a unit up, then droptofloor
    EXECUTE PROCEDURE drop_to_floor(id);
  END
  ELSE EXECUTE PROCEDURE link_ent(id);
  SUSPEND;
END^

-- ── the pushers (SV_Physics_Pusher) ─────────────────────────────────────
SET TERM ; ^
CREATE GLOBAL TEMPORARY TABLE pushed (
  ent INTEGER NOT NULL PRIMARY KEY,
  ox DOUBLE PRECISION NOT NULL, oy DOUBLE PRECISION NOT NULL, oz DOUBLE PRECISION NOT NULL
) ON COMMIT DELETE ROWS;
SET TERM ^ ;

-- forward declaration (body in qcvm.sql): the triggers a QuakeC edict touches
CREATE OR ALTER PROCEDURE qc_touch_triggers (e INTEGER) AS BEGIN END^

CREATE OR ALTER PROCEDURE push_move (eid INTEGER, movetime DOUBLE PRECISION)
AS
DECLARE vx DOUBLE PRECISION; DECLARE vy DOUBLE PRECISION; DECLARE vz DOUBLE PRECISION;
DECLARE mx DOUBLE PRECISION; DECLARE my DOUBLE PRECISION; DECLARE mz DOUBLE PRECISION;
DECLARE px DOUBLE PRECISION; DECLARE py DOUBLE PRECISION; DECLARE pz DOUBLE PRECISION;
DECLARE mnx DOUBLE PRECISION; DECLARE mny DOUBLE PRECISION; DECLARE mnz DOUBLE PRECISION;
DECLARE mxx DOUBLE PRECISION; DECLARE mxy DOUBLE PRECISION; DECLARE mxz DOUBLE PRECISION;
DECLARE c INTEGER; DECLARE cmt SMALLINT; DECLARE cx DOUBLE PRECISION; DECLARE cy DOUBLE PRECISION; DECLARE cz DOUBLE PRECISION;
DECLARE csolid SMALLINT; DECLARE blocked SMALLINT; DECLARE pe INTEGER; DECLARE r INTEGER;
BEGIN
  SELECT e.vx, e.vy, e.vz, e.x, e.y, e.z, e.minx, e.miny, e.minz, e.maxx, e.maxy, e.maxz FROM ents e WHERE e.id = :eid
    INTO vx, vy, vz, px, py, pz, mnx, mny, mnz, mxx, mxy, mxz;
  IF (vx = 0 AND vy = 0 AND vz = 0) THEN
  BEGIN
    UPDATE ents e SET e.ltime = e.ltime + :movetime WHERE e.id = :eid;
    EXIT;
  END
  mx = vx * movetime; my = vy * movetime; mz = vz * movetime;
  UPDATE ents e SET e.x = e.x + :mx, e.y = e.y + :my, e.z = e.z + :mz, e.ltime = e.ltime + :movetime WHERE e.id = :eid;
  EXECUTE PROCEDURE link_ent(eid);
  DELETE FROM pushed;
  pe = player_ent();

  FOR SELECT e.id, e.movetype, e.x, e.y, e.z, e.solid FROM ents e
       WHERE e.id <> :eid AND e.movetype NOT IN (0, 7, 8) AND e.solid <> 0 AND e.health > -1
         AND e.x + e.maxx >= :px + :mnx + MINVALUE(0, :mx) - 1 AND e.x + e.minx <= :px + :mxx + MAXVALUE(0, :mx) + 1
         AND e.y + e.maxy >= :py + :mny + MINVALUE(0, :my) - 1 AND e.y + e.miny <= :py + :mxy + MAXVALUE(0, :my) + 1
         -- 2 units over the top: a brush model's bounds are padded by one, so a monster resting on it is a unit
         -- above them (the riding test below allows as much)
         AND e.z + e.maxz >= :pz + :mnz + MINVALUE(0, :mz) - 1 AND e.z + e.minz <= :pz + :mxz + MAXVALUE(0, :mz) + 2
        INTO c, cmt, cx, cy, cz, csolid
  DO
  BEGIN
    -- riding on top, or now inside the pusher?
    IF (test_position(c, cx, cy, cz) = 0 AND NOT (cz + 1 >= pz - mz + mxz - 0.5e0 AND cz - 1 <= pz - mz + mxz + 0.5e0 AND mz <> 0)) THEN
    BEGIN
      IF (cz + (SELECT e.minz FROM ents e WHERE e.id = :c) < pz - mz + mxz - 2 OR cz + (SELECT e.minz FROM ents e WHERE e.id = :c) > pz - mz + mxz + 2) THEN CONTINUE;
      IF (cx + (SELECT e.maxx FROM ents e WHERE e.id = :c) < px + mnx OR cx + (SELECT e.minx FROM ents e WHERE e.id = :c) > px + mxx) THEN CONTINUE;
      IF (cy + (SELECT e.maxy FROM ents e WHERE e.id = :c) < py + mny OR cy + (SELECT e.miny FROM ents e WHERE e.id = :c) > py + mxy) THEN CONTINUE;
      -- standing on a sinking pusher: a walker (the player) follows by gravity; anything else rides it down,
      -- as SV_PushMove carries what has it for groundentity (a monster stays FL_ONGROUND and would hang in the air)
      IF (mz < 0 AND cmt = 3) THEN CONTINUE;
    END
    -- try moving the contacted entity along
    INSERT INTO pushed (ent, ox, oy, oz) VALUES (:c, :cx, :cy, :cz);
    UPDATE ents e SET e.x = e.x + :mx, e.y = e.y + :my, e.z = e.z + :mz WHERE e.id = :c;
    IF (test_position(c, cx + mx, cy + my, cz + mz) = 0) THEN
    BEGIN
      EXECUTE PROCEDURE link_ent(c);
      -- SV_LinkEdict(check, true): what a pusher carries touches the triggers it is carried into (QuakeC mode;
      -- the PSQL game checks its monsters' triggers in run_physics)
      IF (EXISTS (SELECT 1 FROM game g WHERE g.id = 1 AND g.qc_mode = 1)) THEN EXECUTE PROCEDURE qc_touch_triggers(c);
      IF (c = pe) THEN UPDATE player p SET p.oldz = p.oldz + :mz WHERE p.id = 1;
      CONTINUE;
    END
    -- if it is ok to leave in the old position, do it
    IF (cmt <> 3) THEN
    BEGIN
      UPDATE ents e SET e.x = :cx, e.y = :cy, e.z = :cz WHERE e.id = :c;
      IF (test_position(c, cx, cy, cz) = 0) THEN
      BEGIN
        DELETE FROM pushed WHERE ent = :c;
        CONTINUE;
      END
    END
    -- corpses and items get crushed out of the way
    IF (csolid IN (0, 1) OR cmt IN (6, 10)) THEN
    BEGIN
      UPDATE ents e SET e.solid = 0, e.minx = 0, e.miny = 0, e.minz = 0, e.maxx = 0, e.maxy = 0, e.maxz = 0 WHERE e.id = :c;
      CONTINUE;
    END
    -- blocked: move everything back
    UPDATE ents e SET e.x = :cx, e.y = :cy, e.z = :cz WHERE e.id = :c;
    UPDATE ents e SET e.x = e.x - :mx, e.y = e.y - :my, e.z = e.z - :mz, e.ltime = e.ltime - :movetime WHERE e.id = :eid;
    EXECUTE PROCEDURE link_ent(eid);
    FOR SELECT p.ent, p.ox, p.oy, p.oz FROM pushed p WHERE p.ent <> :c INTO r, cx, cy, cz DO
    BEGIN
      UPDATE ents e SET e.x = :cx, e.y = :cy, e.z = :cz WHERE e.id = :r;
      EXECUTE PROCEDURE link_ent(r);
    END
    EXECUTE PROCEDURE mover_blocked(eid, c);
    EXIT;
  END
END^

-- SV_Physics_Pusher for one pusher: its move by ltime (to mv_time, then SUB_CalcMoveDone's think), or its think due
-- by ltime; run in its turn in run_physics' edict order
CREATE OR ALTER PROCEDURE push_one (eid INTEGER, dt DOUBLE PRECISION)
AS
DECLARE lt DOUBLE PRECISION; DECLARE mvt DOUBLE PRECISION; DECLARE done VARCHAR(24); DECLARE movetime DOUBLE PRECISION;
DECLARE tx DOUBLE PRECISION; DECLARE ty DOUBLE PRECISION; DECLARE tz DOUBLE PRECISION; DECLARE think VARCHAR(24); DECLARE nt DOUBLE PRECISION;
BEGIN
  SELECT e.ltime, e.mv_time, e.mv_done, e.dstx, e.dsty, e.dstz, e.think, e.nextthink FROM ents e WHERE e.id = :eid INTO lt, mvt, done, tx, ty, tz, think, nt;
  IF (mvt IS NOT NULL) THEN
  BEGIN
    movetime = MINVALUE(dt, MAXVALUE(0, mvt - lt));
    IF (movetime > 0) THEN EXECUTE PROCEDURE push_move(eid, movetime);
    ELSE UPDATE ents e SET e.ltime = e.ltime + :dt WHERE e.id = :eid;
    SELECT e.ltime, e.mv_time FROM ents e WHERE e.id = :eid INTO lt, mvt;
    IF (mvt IS NOT NULL AND lt >= mvt - 1e-6) THEN
    BEGIN
      -- SUB_CalcMoveDone: snap to the destination and run the think
      UPDATE ents e SET e.x = :tx, e.y = :ty, e.z = :tz, e.vx = 0, e.vy = 0, e.vz = 0, e.mv_time = NULL, e.mv_done = NULL WHERE e.id = :eid;
      EXECUTE PROCEDURE link_ent(eid);
      EXECUTE PROCEDURE run_think(eid, done);
    END
  END
  ELSE
  BEGIN
    UPDATE ents e SET e.ltime = e.ltime + :dt WHERE e.id = :eid;
    IF (think IS NOT NULL AND nt IS NOT NULL AND nt <= lt + dt + 1e-6) THEN
    BEGIN
      UPDATE ents e SET e.think = NULL, e.nextthink = NULL WHERE e.id = :eid;
      EXECUTE PROCEDURE run_think(eid, think);
    END
  END
END^

CREATE OR ALTER PROCEDURE run_pushers (dt DOUBLE PRECISION)
AS
DECLARE eid INTEGER;
BEGIN
  FOR SELECT e.id FROM ents e WHERE e.movetype = 7 ORDER BY e.edict, e.id INTO eid DO
    EXECUTE PROCEDURE push_one(eid, dt);
END^

-- dispatch a think by name
CREATE OR ALTER PROCEDURE run_think (eid INTEGER, think VARCHAR(24))
AS
BEGIN
  IF (think IS NULL) THEN EXIT;
  IF (think = 'monster_found') THEN                       -- monster_use's FoundTarget
  BEGIN
    UPDATE ents e SET e.think = 'monster_think' WHERE e.id = :eid;
    EXECUTE PROCEDURE found_target(eid, (SELECT e.enemy_id FROM ents e WHERE e.id = :eid));
  END
  ELSE IF (think = 'door_go_down') THEN EXECUTE PROCEDURE door_go_down(eid);
  ELSE IF (think = 'door_go_up') THEN EXECUTE PROCEDURE door_go_up(eid);
  ELSE IF (think = 'door_hit_top') THEN EXECUTE PROCEDURE door_hit_top(eid);
  ELSE IF (think = 'door_hit_bottom') THEN EXECUTE PROCEDURE door_hit_bottom(eid);
  ELSE IF (think = 'plat_go_down') THEN EXECUTE PROCEDURE plat_go_down(eid);
  ELSE IF (think = 'plat_go_up') THEN EXECUTE PROCEDURE plat_go_up(eid);
  ELSE IF (think = 'plat_hit_top') THEN EXECUTE PROCEDURE plat_hit_top(eid);
  ELSE IF (think = 'plat_hit_bottom') THEN EXECUTE PROCEDURE plat_hit_bottom(eid);
  ELSE IF (think = 'button_wait') THEN EXECUTE PROCEDURE button_wait(eid);
  ELSE IF (think = 'place_item') THEN EXECUTE PROCEDURE place_item(eid);
  ELSE IF (think = 'button_return') THEN EXECUTE PROCEDURE button_return(eid);
  ELSE IF (think = 'button_done') THEN EXECUTE PROCEDURE button_done(eid);
  ELSE IF (think = 'train_next') THEN EXECUTE PROCEDURE train_next(eid);
  ELSE IF (think = 'train_wait') THEN EXECUTE PROCEDURE train_wait(eid);
  ELSE IF (think = 'train_find') THEN EXECUTE PROCEDURE train_find(eid);
  ELSE IF (think STARTING WITH 'secret_move') THEN
  BEGIN
    IF (think = 'secret_move1') THEN EXECUTE PROCEDURE secret_move1(eid);
    ELSE IF (think = 'secret_move2') THEN EXECUTE PROCEDURE secret_move2(eid);
    ELSE IF (think = 'secret_move3') THEN EXECUTE PROCEDURE secret_move3(eid);
    ELSE IF (think = 'secret_move4') THEN EXECUTE PROCEDURE secret_move4(eid);
    ELSE IF (think = 'secret_move5') THEN EXECUTE PROCEDURE secret_move5(eid);
    ELSE IF (think = 'secret_move6') THEN EXECUTE PROCEDURE secret_move6(eid);
  END
  ELSE IF (think = 'secret_done') THEN EXECUTE PROCEDURE secret_done(eid);
  ELSE IF (think = 'multi_wait') THEN EXECUTE PROCEDURE multi_wait(eid);
  ELSE IF (think = 'delayed_use') THEN EXECUTE PROCEDURE delayed_use(eid);
  ELSE IF (think = 'grenade_explode') THEN EXECUTE PROCEDURE grenade_explode(eid);
  ELSE IF (think = 'vore_track') THEN EXECUTE PROCEDURE vore_track(eid);
  ELSE IF (think = 'bubble_bob') THEN EXECUTE PROCEDURE bubble_bob(eid);
  ELSE IF (think = 'make_bubbles') THEN EXECUTE PROCEDURE make_bubbles(eid);
  ELSE IF (think = 'death_bubbles') THEN EXECUTE PROCEDURE death_bubbles_spawn(eid);
  ELSE IF (think = 'play_teleport') THEN EXECUTE PROCEDURE play_teleport(eid);
  ELSE IF (think = 'wiz_fastfire') THEN EXECUTE PROCEDURE wiz_fastfire(eid);
  ELSE IF (think = 'teleporttrain_next') THEN EXECUTE PROCEDURE teleporttrain_next(eid);
  ELSE IF (think = 'remove') THEN DELETE FROM ents e WHERE e.id = :eid;
  ELSE IF (think = 'monster_think') THEN EXECUTE PROCEDURE monster_think(eid);
  ELSE IF (think = 'fireball_think') THEN EXECUTE PROCEDURE fireball_think(eid);
  ELSE IF (think = 'shooter_think') THEN EXECUTE PROCEDURE shooter_think(eid);
END^

-- SV_Physics for everything but the player and the pushers
CREATE OR ALTER PROCEDURE run_physics (dt DOUBLE PRECISION)
AS
DECLARE eid INTEGER; DECLARE mt SMALLINT; DECLARE think VARCHAR(24); DECLARE nt DOUBLE PRECISION; DECLARE t DOUBLE PRECISION;
DECLARE flags INTEGER; DECLARE cls VARCHAR(40); DECLARE wl SMALLINT; DECLARE wt INTEGER; DECLARE pe INTEGER;
DECLARE px DOUBLE PRECISION; DECLARE py DOUBLE PRECISION; DECLARE pz DOUBLE PRECISION; DECLARE tid INTEGER; DECLARE tcls VARCHAR(40);
DECLARE tdm INTEGER;
DECLARE fwx DOUBLE PRECISION; DECLARE fwy DOUBLE PRECISION; DECLARE hitsound SMALLINT; DECLARE ctx INTEGER; DECLARE lag VARCHAR(255);
DECLARE ke INTEGER; DECLARE ki INTEGER; DECLARE tic INTEGER; DECLARE fr INTEGER;
BEGIN
  t = now_();
  pe = player_ent();
  -- force_retouch: the player's spawn (spawn_tdeath) sets it, and in the next frame every edict is linked again with its
  -- touches, the still ones too: a monster standing in a door's trigger field (spawned that frame) opens the door
  IF ((SELECT g.tic FROM game g WHERE g.id = 1) = 2) THEN
  BEGIN
    -- LinkDoors spawns each plain door group's trigger field now (spawn_field): its edict, in the doors' order (a
    -- DOOR_DONT_LINK door links nothing and has none)
    FOR SELECT d.edict FROM ents d
         WHERE d.classname = 'func_door' AND d.linked_id IS NULL AND BIN_AND(d.spawnflags, 4) = 0
           AND (d.targetname IS NULL OR d.targetname = '') AND d.items = 0 AND d.max_health = 0
         ORDER BY d.edict INTO eid DO
      eid = ed_alloc();
  END
  -- SV_Physics: each edict in turn, in edict order (what has none of QuakeC's after), its movetype's physics: a monster
  -- not on the ground falls before its think (SV_Physics_Step), a missile and what tosses or bounces moves after it
  -- (SV_Physics_Toss), a bubble drifts after it (SV_Physics_Noclip); so what one edict's think or move does is there for
  -- the next ones (a spike that hits a knight before a scrag thinks draws the knight's pain before the scrag's chase),
  -- and an entity spawned on the way takes its turn this frame if its edict comes later, the next frame if earlier
  -- (the pushers among them, SV_Physics_Pusher: those moving or with a think coming; an idle one's ltime runs on after
  -- the loop, or when something sets it moving after its turn has passed: calc_move, by PHYS_KE)
  SELECT g.tic FROM game g WHERE g.id = 1 INTO tic;
  fr = COALESCE(CAST(RDB$GET_CONTEXT('USER_TRANSACTION', 'RETOUCH') AS INTEGER), 0);
  ke = -1; ki = -1;
  WHILE (1 = 1) DO
  BEGIN
    eid = NULL;
    SELECT FIRST 1 e.id, COALESCE(e.edict, 2147483647), e.movetype, e.flags, e.think, e.nextthink FROM ents e
     WHERE (COALESCE(e.edict, 2147483647) > :ke OR (COALESCE(e.edict, 2147483647) = :ke AND e.id > :ki))
       AND ((e.movetype <> 7
       AND ((e.nextthink IS NOT NULL AND e.nextthink <= :t + 1e-6 AND e.think IS NOT NULL)
            OR (e.movetype IN (4, 5) AND BIN_AND(e.flags, 512 + 1 + 2) = 0)
            OR (e.movetype IN (6, 9, 10) AND (BIN_AND(e.flags, 512) = 0 OR e.movetype = 9))
            OR e.movetype = 8))
        OR (e.movetype = 7 AND e.phys_tic IS DISTINCT FROM :tic AND (e.mv_time IS NOT NULL OR (e.think IS NOT NULL AND e.nextthink IS NOT NULL)))
        OR ((:tic = 2 OR :fr > 0) AND BIN_AND(e.flags, 32) <> 0 AND e.health > 0))
     ORDER BY COALESCE(e.edict, 2147483647), e.id INTO eid, ke, mt, flags, think, nt;
    IF (eid IS NULL) THEN LEAVE;
    ki = eid;
    ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'PHYS_KE', ke);
    -- (force_retouch, the level's second frame or the one after a teleport: each edict linked again with its touches in
    -- its turn, before its physics: a monster standing in a door's trigger field opens the door, which moves this frame
    -- if it comes after)
    IF ((tic = 2 OR fr > 0) AND BIN_AND(flags, 32) <> 0) THEN
    BEGIN
      EXECUTE PROCEDURE monster_touch_triggers(eid);
      IF (NOT EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid)) THEN CONTINUE;
      SELECT e.flags, e.think, e.nextthink FROM ents e WHERE e.id = :eid INTO flags, think, nt;
    END
    IF (mt = 7) THEN
    BEGIN
      EXECUTE PROCEDURE push_one(eid, dt);
      UPDATE ents e SET e.phys_tic = :tic WHERE e.id = :eid;
      CONTINUE;
    END
    -- SV_Physics_Step, its first half: a monster that is not on the ground falls, before its think (a leap set by a
    -- think flies from the next frame); landing from a real fall (faster than a tenth of gravity) thuds. At the frame's
    -- start (sv.time), so the clock is put back a tic for it: what it touches happens then (a dog's leap bites at that
    -- time, and the bitten one's pain_finished counts from it)
    IF (mt IN (4, 5) AND BIN_AND(flags, 512 + 1 + 2) = 0 AND eid <> pe) THEN
    BEGIN
      UPDATE game g SET g.time_ = :t - :dt WHERE g.id = 1;
      lag = RDB$GET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG');
      ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG', NULL);         -- (the clock reads the start already)
      hitsound = IIF((SELECT e.vz FROM ents e WHERE e.id = :eid) < (SELECT g.gravity FROM game g WHERE g.id = 1) * -0.1e0, 1, 0);
      UPDATE ents e SET e.vz = e.vz - (SELECT g.gravity FROM game g WHERE g.id = 1) * :dt WHERE e.id = :eid;
      EXECUTE PROCEDURE fly_move(eid, dt) RETURNING_VALUES wl, tid, fwx, fwy;
      IF (EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND BIN_AND(e.flags, 512) <> 0)) THEN
      BEGIN
        UPDATE ents e SET e.vx = 0, e.vy = 0, e.vz = 0 WHERE e.id = :eid;
        IF (hitsound = 1) THEN EXECUTE PROCEDURE snd(eid, 2, 'demon/dland2.wav', 1, 1);
      END
      IF (EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid)) THEN EXECUTE PROCEDURE link_ent(eid);
      UPDATE game g SET g.time_ = :t WHERE g.id = 1;
      ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG', lag);
    END
    -- SV_RunThink: the think runs at its own time, the nextthink it was given, though not before the frame's start: what
    -- it times from then, attack_finished, pain_finished, its next think, counts from there, as in QuakeC mode (a hair
    -- of tolerance: tic time accumulates in floating point, and a think due exactly now must run now, not a tic late);
    -- its nextthink read as it is now (a monster killed earlier in the frame has its death's first frame 0.1 s on)
    nt = NULL; think = NULL;
    SELECT e.nextthink, e.think FROM ents e WHERE e.id = :eid AND e.nextthink <= :t + 1e-6 AND e.think IS NOT NULL INTO nt, think;
    IF (nt IS NOT NULL) THEN
    BEGIN
      UPDATE ents e SET e.nextthink = NULL WHERE e.id = :eid AND e.think = :think AND e.think <> 'monster_think';
      IF (nt <> t) THEN UPDATE game g SET g.time_ = MAXVALUE(:nt, :t - :dt) WHERE g.id = 1;
      lag = RDB$GET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG');
      ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG', NULL);
      ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'RUN_EDICT', (SELECT e.edict FROM ents e WHERE e.id = :eid));
      EXECUTE PROCEDURE run_think(eid, think);
      ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'RUN_EDICT', NULL);
      ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG', lag);
      UPDATE game g SET g.time_ = :t WHERE g.id = 1 AND g.time_ <> :t;
      -- SV_Physics_Step: after a monster's think, SV_CheckWaterTransition (the splash going into or out of water)
      IF (EXISTS (SELECT 1 FROM ents e WHERE e.id = :eid AND e.movetype IN (4, 5) AND e.health > 0)) THEN
        EXECUTE PROCEDURE water_transition(eid);
    END
    -- SV_Physics_Toss (toss, bounce, fly, flymissile) and SV_Physics_Noclip, after the think, as it left the entity (one
    -- spawned below the edict being run has had its turn: hold_tic)
    mt = NULL;
    -- (the player moves in its own think, the dead one's toss too)
    SELECT e.movetype, e.flags FROM ents e WHERE e.id = :eid AND e.id <> :pe AND e.hold_tic IS DISTINCT FROM (SELECT g.tic FROM game g WHERE g.id = 1) INTO mt, flags;
    IF (mt IN (6, 9, 10) AND (BIN_AND(flags, 512) = 0 OR mt = 9)) THEN EXECUTE PROCEDURE toss_move(eid, dt);
    ELSE IF (mt = 8) THEN
    BEGIN
      UPDATE ents e SET e.x = e.x + e.vx * :dt, e.y = e.y + e.vy * :dt, e.z = e.z + e.vz * :dt WHERE e.id = :eid;
      EXECUTE PROCEDURE link_ent(eid);
    END
  END
  ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'PHYS_KE', NULL);
  -- the idle pushers' ltime, as SV_Physics_Pusher runs it on each frame
  UPDATE ents e SET e.ltime = e.ltime + :dt, e.phys_tic = :tic WHERE e.movetype = 7 AND e.phys_tic IS DISTINCT FROM :tic;
  -- monsters touching teleporters / monster jumps
  FOR SELECT m.id, m.x, m.y, m.z FROM ents m WHERE BIN_AND(m.flags, 32) <> 0 AND m.health > 0 AND m.st IN ('run', 'walk') INTO eid, px, py, pz DO
  BEGIN
    FOR SELECT tr.id, tr.classname FROM ents tr JOIN ents m ON m.id = :eid
         WHERE tr.solid = 1 AND tr.classname IN ('trigger_teleport', 'trigger_monsterjump')
           AND tr.x + tr.maxx >= m.x + m.minx AND tr.x + tr.minx <= m.x + m.maxx
           AND tr.y + tr.maxy >= m.y + m.miny AND tr.y + tr.miny <= m.y + m.maxy
           AND tr.z + tr.maxz >= m.z + m.minz AND tr.z + tr.minz <= m.z + m.maxz
          INTO tid, tcls DO
    BEGIN
      IF (tcls = 'trigger_teleport') THEN EXECUTE PROCEDURE teleport_touch(tid, eid);
      ELSE
        UPDATE ents e SET e.vx = (SELECT tr.p1x * tr.speed FROM ents tr WHERE tr.id = :tid),
               e.vy = (SELECT tr.p1y * tr.speed FROM ents tr WHERE tr.id = :tid),
               e.vz = (SELECT tr.height FROM ents tr WHERE tr.id = :tid), e.flags = BIN_AND(e.flags, BIN_NOT(512)) WHERE e.id = :eid;
    END
  END
  -- hurt_touch: a trigger_hurt hurts a monster in it as it hurts the player, then rests a second (it goes
  -- SOLID_NOT until hurt_on), whoever it hurt (lq_e0m7's boss dies so, in the lava under its pillar)
  FOR SELECT m.id, tr.id, tr.dmg FROM ents m JOIN ents tr ON tr.solid = 1 AND tr.classname = 'trigger_hurt'
           AND tr.x + tr.maxx >= m.x + m.minx AND tr.x + tr.minx <= m.x + m.maxx
           AND tr.y + tr.maxy >= m.y + m.miny AND tr.y + tr.miny <= m.y + m.maxy
           AND tr.z + tr.maxz >= m.z + m.minz AND tr.z + tr.minz <= m.z + m.maxz
         WHERE BIN_AND(m.flags, 32) <> 0 AND m.health > 0 AND m.takedamage <> 0 AND (tr.nextthink IS NULL OR tr.nextthink < :t)
          INTO eid, tid, tdm DO
  BEGIN
    UPDATE ents e SET e.nextthink = :t + 1 WHERE e.id = :tid AND (e.nextthink IS NULL OR e.nextthink < :t);
    IF (ROW_COUNT > 0) THEN EXECUTE PROCEDURE t_damage(eid, tid, tid, tdm);
  END
END^

-- ── the tic ─────────────────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE quake_tic (
  tics INTEGER, fwd DOUBLE PRECISION, side DOUBLE PRECISION, yaw_d DOUBLE PRECISION, pitch_d DOUBLE PRECISION,
  fire SMALLINT, jump SMALLINT, run SMALLINT, imp SMALLINT)
RETURNS (
  tic INTEGER, time_ DOUBLE PRECISION, health INTEGER, armorvalue INTEGER, armortype DOUBLE PRECISION,
  shells INTEGER, nails INTEGER, rockets INTEGER, cells INTEGER, items INTEGER, weapon INTEGER, weaponframe INTEGER,
  px DOUBLE PRECISION, py DOUBLE PRECISION, pz DOUBLE PRECISION, yaw DOUBLE PRECISION, pitch DOUBLE PRECISION,
  view_z DOUBLE PRECISION, punch DOUBLE PRECISION,
  msg VARCHAR(200), cprint VARCHAR(200), dmg_take INTEGER, dmg_save INTEGER, dmg_time DOUBLE PRECISION, bonus_time DOUBLE PRECISION,
  dead SMALLINT, exit_kind SMALLINT, next_map VARCHAR(32), killed INTEGER, total_monsters INTEGER,
  found_secrets INTEGER, total_secrets INTEGER, waterlevel SMALLINT, watertype INTEGER, map_name VARCHAR(32),
  level_msg VARCHAR(80), invincible SMALLINT, quad SMALLINT, invisible SMALLINT, suit SMALLINT, leaf INTEGER,
  amb_water INTEGER, amb_sky INTEGER, finale SMALLINT,
  intermission SMALLINT, completed_time DOUBLE PRECISION, finale_text VARCHAR(1024), cdtrack SMALLINT, skill SMALLINT,
  dmg_pitch DOUBLE PRECISION, dmg_roll DOUBLE PRECISION)
AS
DECLARE i INTEGER = 0; DECLARE t DOUBLE PRECISION; DECLARE pe INTEGER;
DECLARE wl SMALLINT; DECLARE wt INTEGER; DECLARE ctx INTEGER;
BEGIN
  EXECUTE PROCEDURE demo_note(tics, fwd, side, yaw_d, pitch_d, fire, jump, run, imp);
  SELECT g.tic, g.time_ FROM game g WHERE g.id = 1 INTO tic, t;
  DELETE FROM sound_events s WHERE s.tic < :tic - 40;
  DELETE FROM fx_events f WHERE f.tic < :tic - 40;
  -- a muzzle flash lasts the frame it was sent in (SV_WriteEntitiesToClient clears EF_MUZZLEFLASH)
  UPDATE ents e SET e.effects = BIN_AND(e.effects, -3) WHERE e.effects IN (2, 3, 6, 7, 10, 11, 14, 15);
  WHILE (i < tics) DO
  BEGIN
    UPDATE game g SET g.tic = g.tic + 1, g.sv_time = g.time_, g.time_ = g.time_ + 0.05e0 WHERE g.id = 1;   -- (sv_time: the frame's start)
    UPDATE edict_free f SET f.freetime = (SELECT g.sv_time FROM game g WHERE g.id = 1), f.free_tic = NULL
     WHERE f.free_tic <= (SELECT g.tic FROM game g WHERE g.id = 1);
    -- (the frame runs on its end's clock, where QuakeC's runs at its start, sv.time, but for the thinks: what is
    -- scheduled for another entity's think counts from QuakeC's time, think_base())
    ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG', 0.05e0);
    -- force_retouch as the frame starts (a teleport during it counts from the next): while it lasts, each edict is
    -- linked again with its touches in its turn, before its physics, the player first
    ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'RETOUCH', (SELECT g.force_retouch FROM game g WHERE g.id = 1));
    IF ((SELECT g.force_retouch FROM game g WHERE g.id = 1) > 0) THEN
    BEGIN
      pe = player_ent();
      EXECUTE PROCEDURE link_ent(pe);
      EXECUTE PROCEDURE player_touch_triggers(pe, (SELECT g.time_ FROM game g WHERE g.id = 1));
    END
    EXECUTE PROCEDURE player_think(0.05e0, fwd, side, yaw_d / tics, pitch_d / tics, fire, jump, run, IIF(i = 0, imp, 0));
    EXECUTE PROCEDURE run_physics(0.05e0);
    UPDATE game g SET g.force_retouch = g.force_retouch - 1 WHERE g.id = 1 AND g.force_retouch <> 0;   -- (whatever it is by now)
    i = i + 1;
  END
  ctx = RDB$SET_CONTEXT('USER_TRANSACTION', 'CLOCK_LAG', NULL);
  SELECT g.tic, g.time_, e.health, p.armorvalue, p.armortype, p.shells, p.nails, p.rockets, p.cells, p.items, p.weapon, p.weaponframe,
         e.x, e.y, e.z, e.yaw, p.pitch + p.punchangle, e.z + p.view_ofs - p.stepz, p.punchangle,
         IIF(p.msg_time > g.time_, p.msg, NULL), IIF(p.cprint_time > g.time_, p.cprint, NULL),
         p.dmg_take, p.dmg_save, p.dmg_time, p.bonus_time, e.deadflag, g.exit_kind, g.next_map, g.killed, g.total_monsters,
         g.found_secrets, g.total_secrets, e.waterlevel, e.watertype, g.map_name, g.level_msg,
         IIF(p.invincible_finished > g.time_, 1, 0), IIF(p.super_damage_finished > g.time_, 1, 0),
         IIF(p.invisible_finished > g.time_, 1, 0), IIF(p.radsuit_finished > g.time_, 1, 0), e.leaf,
         COALESCE(l.ambient, 0), COALESCE(l.ambient_sky, 0), g.finale, g.intermission, g.completed_time, g.finale_text, g.cdtrack, g.skill,
         -- a hit in these tics: V_ParseDamage's view kick, which the page fades out over v_kicktime (0.5 s)
         IIF(p.dmg_time > :t + 1e-6 AND (p.dmg_take <> 0 OR p.dmg_save <> 0), dmg_kick(0, p.dmg_take, p.dmg_save, p.pitch, e.yaw, e.x, e.y, e.z, p.dmg_x, p.dmg_y, p.dmg_z), 0),
         IIF(p.dmg_time > :t + 1e-6 AND (p.dmg_take <> 0 OR p.dmg_save <> 0), dmg_kick(1, p.dmg_take, p.dmg_save, p.pitch, e.yaw, e.x, e.y, e.z, p.dmg_x, p.dmg_y, p.dmg_z), 0)
    FROM game g CROSS JOIN player p JOIN ents e ON e.id = p.ent_id LEFT JOIN leaves l ON l.id = e.leaf
   WHERE g.id = 1 AND p.id = 1
    INTO tic, time_, health, armorvalue, armortype, shells, nails, rockets, cells, items, weapon, weaponframe,
         px, py, pz, yaw, pitch, view_z, punch, msg, cprint, dmg_take, dmg_save, dmg_time, bonus_time, dead, exit_kind, next_map,
         killed, total_monsters, found_secrets, total_secrets, waterlevel, watertype, map_name, level_msg, invincible, quad, invisible, suit, leaf,
         amb_water, amb_sky, finale, intermission, completed_time, finale_text, cdtrack, skill, dmg_pitch, dmg_roll;
  UPDATE player p SET p.dmg_take = 0, p.dmg_save = 0 WHERE p.id = 1 AND p.dmg_time < :time_ - 0.05e0;
  SUSPEND;
END^

-- SV_SpawnServer + worldspawn + the player's spawn
CREATE OR ALTER PROCEDURE init_map (map_name VARCHAR(32), world_model INTEGER, skill SMALLINT, new_game SMALLINT)
AS
DECLARE i INTEGER;
BEGIN
  -- the random numbers: the seed asked for (a demo, a test), else a fresh one
  UPDATE rng r SET r.seed = COALESCE(r.next_seed, CAST(RAND() * 2147483647 AS BIGINT)), r.next_seed = NULL WHERE r.id = 1;
  UPDATE rng r SET r.level_seed = r.seed WHERE r.id = 1;
  UPDATE demo d SET d.recording = 0 WHERE d.id = 1;      -- a demo is one level
  -- the edicts are numbered from 1 again (loadMap emptied ents), so a replay makes the same ids
  i = GEN_ID(ent_seq, -GEN_ID(ent_seq, 0));
  -- (the clock starts at 1, as the server's does (sv.time): QuakeC mode's and this game's times are then the same sums,
  -- to the last bit, and a 0 in a time field is in the past from the first frame)
  UPDATE game g SET g.tic = 0, g.time_ = 1, g.sight_entity = NULL, g.sight_entity_time = -1, g.check_time = NULL, g.check_leaf = NULL, g.map_name = :map_name, g.next_map = NULL, g.exit_kind = 0, g.skill = :skill, g.world_model = :world_model,
         g.total_monsters = 0, g.killed = 0, g.total_secrets = 0, g.found_secrets = 0, g.level_msg = NULL, g.intermission_tics = 0, g.finale = 0,
         g.intermission = 0, g.completed_time = 0, g.finale_text = NULL, g.cdtrack = -1,
         g.gravity = IIF(LOWER(:map_name) = 'e1m8', 100, 800) WHERE g.id = 1;   -- worldspawn: Ziggurat Vertigo has low gravity
  -- switchable lights back to their patterns
  DELETE FROM lightstyles l WHERE l.style >= 32;
  i = 32;
  WHILE (i < 64) DO BEGIN INSERT INTO lightstyles (style, pattern) VALUES (:i, 'm'); i = i + 1; END
  IF (new_game = 1) THEN
    UPDATE player p SET p.armorvalue = 0, p.armortype = 0, p.shells = 25, p.nails = 0, p.rockets = 0, p.cells = 0, p.items = 4097, p.weapon = 1,
           p.invincible_finished = 0, p.invisible_finished = 0, p.super_damage_finished = 0, p.radsuit_finished = 0, p.kills = 0 WHERE p.id = 1;
  UPDATE player p SET p.weaponframe = 0, p.attack_finished = 0, p.pain_finished = 0, p.punchangle = 0, p.view_ofs = 22, p.dmg_take = 0, p.dmg_save = 0,
         p.dmg_time = -10, p.bonus_time = -10, p.dead_yaw = NULL, p.msg = NULL, p.msg_time = 0, p.cprint = NULL, p.cprint_time = 0, p.dead_time = 0, p.pitch = 0, p.stepz = 0,
         p.jump_released = 1, p.air_finished = now_() + 12, p.dmg_lava_time = 0, p.drown_dmg = 2, p.jump_flag = 0, p.impulse = 0, p.rot_time = NULL, p.weapon_sound = 0,
         -- (SetChangeParms: keys and powerups stay behind; the player's edict is new, its powerup times 0)
         p.items = BIN_AND(p.items, BIN_NOT(131072 + 262144 + 524288 + 1048576 + 2097152 + 4194304)),
         p.invincible_finished = 0, p.invisible_finished = 0, p.super_damage_finished = 0, p.radsuit_finished = 0, p.invincible_sound = 0, p.invisible_sound = 0 WHERE p.id = 1;
  -- keys don't carry over; neither do dead weapons
  UPDATE player p SET p.weapon = best_weapon() WHERE p.id = 1 AND BIN_AND(p.items, p.weapon) = 0;
  EXECUTE PROCEDURE player_current_ammo;
  -- QuakeC's edicts: the world, the client and the four of InitBodyQue before the map's
  UPDATE game g SET g.num_edicts = 6, g.force_retouch = 0, g.sv_time = 1, g.enemy_range = 0, g.enemy_vis = 0 WHERE g.id = 1;
  DELETE FROM edict_free;
  EXECUTE PROCEDURE spawn_map_ents(skill);
  -- PutClientInServer's spawn_tdeath: an edict of its own, free again 0.2 s on
  INSERT INTO edict_free (edict, freetime, free_tic) VALUES (ed_alloc(), 0, 4);   -- (its think at 1.2 runs in the frame from 1.15, tic 4)
  -- ClientConnect's bprint, single player too (before any frame: three seconds from now)
  UPDATE player p SET p.msg = 'player entered the game', p.msg_time = (SELECT g.time_ FROM game g WHERE g.id = 1) + 3 WHERE p.id = 1;
  -- the level name
  UPDATE player p SET p.cprint = (SELECT g.level_msg FROM game g WHERE g.id = 1), p.cprint_time = now_() + 3 WHERE p.id = 1;
END^

SET TERM ; ^
