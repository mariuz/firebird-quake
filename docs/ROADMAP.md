# Roadmap: what is missing

What Firebird Quake does today is in [ARCHITECTURE.md](ARCHITECTURE.md). This is the list of what it
does not do yet, roughly by how much it would change the experience. Items marked *SQL* belong in
`sql/`, *JS* in `src/`, *tests* in `scripts/`.

## Next

What is left above is blocked (the registered pak) or by design; these are the next things worth doing,
in order of what they would change.

- ~~**The painter in a worker, in parallel with the SQL frame**~~ done the other way round: the engine
  already ran in a Web Worker (it has to: it blocks on mutexes), so the painter stayed and the loop was
  pipelined: a tic and its frame queries are issued as one promise and painted when they arrive, the
  painting of one frame overlapping the engine's work on the next (ARCHITECTURE section 10, the loop).
  On the way, a bug: the loop ran at least one tic per display frame, so the game ran faster than real
  time whenever a frame took under 50 ms (2.7× at 55 fps, measured in a headless browser). It now runs
  twenty tics a second and paints every display frame, the last rows again between tics with the time run
  on, so the time-driven effects move at the display's rate: E1M1 in both logics 60 fps and 20 tics/s
  where it was 51 fps and 55 tics/s (PSQL) or 29 fps and 27 tics/s (QuakeC); E1M2 in QuakeC mode 40 fps
  and 20 tics/s where it was 23 and 20. The stats line shows both rates.
- ~~**Mods, for real**~~ done (`src/zip.js`, the page's **Mod** control and **Impulse** box, `npm run
  fetch-mods`, `npm run test:mod`; ARCHITECTURE section 8c): a mod's zip as released (loose files, pak
  files, or both, the game directory at any depth) or its pak files are laid over id1 as a game directory
  is; a mod with its own `progs.dat` runs in QuakeC mode. Three released mods play E1M1: id's progs 1.06
  recompiled with the fish fix, Reinforcer 1.1 and FrikBot X, whose bots connect into spare client slots
  and roam. They found four things in the VM: client edicts must exist from worldspawn on and only
  connected clients run (FrikBot counts the slots with `nextent` and moves its bots itself), `colormap`
  and `team` are set on connect, `findradius` returned the world when a radius reached the map's centre,
  and Quake's coloured characters did not load (mapped to plain ones from the bytes). The site serves
  FrikBot X (public domain); the other two are fetched for the test only. Left: FrikBot's bots are slow,
  since each runs the whole client physics in QuakeC every frame: with two of them beside three of ours a
  tic is about 120 ms once its hot functions are compiled (33 ms without them, 24 under id's progs), so
  the game runs at a third of real time. Measured alone (`MOD=fbxc npm run profile`: FrikBot's two bots and the
  player, its QuakeC compiled as it gets hot): 64 ms a frame (55 median), where 50 is real time; of it the builtins
  about a third, `traceline` most (22 a frame at about 570 µs, the trace itself 310), then `walkmove`, `setorigin`
  and `find`, the rest the compiled QuakeC. `find` reads the string by a join in one query (2.3 → 1 ms: FrikBot asks
  each frame for grenades, missiles and spikes, which are seldom there, so every edict is read), `setorigin` sets
  the origin in one `UPDATE` (470 → 310 µs) and `traceline` writes its nine globals in one (the frame 70 → 64 ms,
  three alternating rounds). `trace_move` now looks only at the entities the segment reaches before the world stops
  it (one past that point can hit nothing nearer, one the start is inside is still in the box): a long line that
  hits a wall early went from 430 to 300 µs, and seeded games of 700 random tics hash the same before and after); a mod that needs a builtin the VM lacks (DarkPlaces' or FTE's
  extensions) stops at the first call.
- ~~**A Quake console**~~ done (`src/console.js`, `src/binds.js`, `sql/host.sql`, `npm run test:console`;
  ARCHITECTURE section 11): `` ` `` brings Quake's console down over `gfx/conback.lmp`, with `map`,
  `changelevel`, `restart`, `skill`, `god`, `notarget`, `noclip`, `give`, `kill`, `impulse`, `bind` and
  its kin, `sql`, the cvars and more; the game commands are `host_cmd`, host_cmd.c's in PSQL, in both
  logics (the PSQL player got `MOVETYPE_NOCLIP`, and QuakeC mode's `localcmd("restart")`, which
  `ClientKill`'s single-player `respawn` sends, restarts the level). Every key, mouse button and wheel
  turn is a binding with Quake's names, `+` buttons held and commands run, kept in `localStorage`, and the
  menu's **Customize controls** rebinds them as `M_Keys` does. ~~`alias`, `exec` of a config file, and the console's notify lines over the view~~ done (`src/console.js`,
  `npm run test:console`): `alias` names a line of commands and runs it like one (kept in `localStorage`, an alias
  that runs itself stopped at 16 deep; a key bound to `+name` runs the `+name` alias going down and `-name`
  coming up, as keys.c does), `exec` runs a config file from the paks a line at a time (`exec default.cfg`
  runs id's own, every line known: `unbindall`, its binds, its zoom aliases, `viewsize` and `gamma` accepted),
  `wait` is accepted, and the last four lines printed in three seconds show over the top of the view while the
  console is away (`Con_DrawNotify`: the game's messages, and what a bound key's command answers). `wait` holds the rest
  of a line until the next display frame, so the zoom aliases step through their fields of view. Not there:
  cvars beyond these few.
- ~~**Fast revisits**~~ done (`scripts/build.mjs`, `openDatabase` and `cachedBuffer` in `src/main.js`,
  `npm run test:image`; ARCHITECTURE section 2): the build runs `createSchema` once and ships the database
  as a gzipped image (0.7 MB, named by a hash of what built it), which the page opens instead of
  compiling the PSQL, and the paks are kept in the Cache API after the first download, keyed by the
  server's validator. Measured in a headless browser against the local server: a first visit is playing
  after 5.0 s instead of 7.9 (the database ready in 1.6 s instead of 5.7), a revisit after 3.1 s instead
  of 6.0 (0.8 s instead of 4.1, no pak downloaded). What is left is the engine's start (about 0.7 s,
  the WASM compiled again) and loading the map (1.3 s).
- **Episodes 2 to 4 scene tests that run where the pak is** (*tests*): begun with `npm run test:levels`
  (`scripts/levels-test.mjs`), which checks every level of the paks it is given in both logics: the
  player standing at full health, the monsters there, every exit leading to a map the paks have and
  ending the level, progs.dat counting the same monsters to kill as the PSQL game (`total_monsters`), a
  second played without a QuakeC error. CI runs it on the shareware levels, where it passes;
  `PAK1=/path/to/pak1.pak npm run test:levels` runs episodes 2 to 4, the end and dm1 to dm6, which has not
  been run here (no registered pak in this environment), so its first run on them is still to come. Set
  pieces per episode (E2's runes, E3's and E4's traps) would follow the same way, gated on the pak.
- ~~**Split `qcvm.sql` as `game.sql` was**~~ done (ARCHITECTURE section 8a): six files of 140 to 560
  lines in load order, `qcvm.sql` (globals, fields, strings, edicts), `qcbuiltins.sql`, `qcexec.sql`
  (the interpreter), `qcserver.sql` (spawning, the client), `qcphysics.sql` (the server frame) and
  `qcpage.sql` (the page's tic). The builtins became five procedures by kind (math, move, trace, ent,
  io), each declaring only the locals it uses, behind a `qc_builtin` that dispatches on `qc_bi_group(n)`;
  the JIT calls the group's procedure directly. Measured in the engine, the fixed cost of a builtin call
  was 5.5 µs of locals (sixty, about 0.1 µs each), 3.4 µs of the prelude's `SELECT` and up to 7 µs of
  the `IF` chain: `break` went from 10.7 µs to 3.6 called directly, the last builtin from 17.7 to 6.5,
  `vlen` from 50 to 35. `bench:qc` with every function compiled: a server frame 18 → 16 ms asleep,
  27 → 24 awake; interpreted, 30 → 26 asleep.
- ~~**Performance numbers in CI**~~ done (`npm run perf`, the workflow's `perf` job): `bench`, `bench:qc`
  (interpreted and with every function compiled) and `bench:paint` write their numbers to a JSON
  (`BENCH_JSON`), and `scripts/perf.mjs` sets each against the median of the last five runs in the
  history the site serves (`perf-history.json`, the last 200 runs, each with its commit and runner),
  puts the table in the job summary, flags a number more than 50 % and 1 ms slower as a warning, and
  hands the history with the run added to the build to deploy. Warnings, not failures: on one machine a
  number moves by 10 to 35 % from one run to the next. The microsecond timings (a builtin, a statement)
  still need to be taken inside the engine, as `qc_builtin`'s were for the split above.
- ~~**Touch controls**~~ done (`src/touch.js`, `npm run test:touch`): from the first touch the view
  carries a stick that appears where the left thumb lands (forward and sideways as far as it is pushed,
  a dead zone of an eighth, full speed at 56 px), the right side to look by dragging (0.4° a pixel at the
  default mouse speed; a quick tap fires once), buttons for fire and jump (held, and a touch shorter
  than a tic still read once), the next weapon, the menu and full screen (letterboxed at 4:3, turned to
  landscape where the phone allows), and while the menu is up a pad of arrows, OK and back that sends it
  the keys. Driven in a phone-sized headless Chromium against the built page: the stick walked the
  player 500 units in a second and a half, a drag turned it 32°, a tap on fire spent a shell, the pad
  moved the menu's cursor and closed it. Not tried on a real phone here.
- ~~Smaller: a `.sav` file export; a note in the README of what is not a goal~~ done: the **Save** controls
  download the last game saved or loaded as a `.sav.json` (the exported slot with the data set it was
  made on, since its model ids are that data's) and load one back, refused with the reason when it is of
  other game data or not a save (`saveFile`, `readSaveFile` in `src/saves.js`, `npm run test:save`;
  tried in a headless browser: saved at 77 health, downloaded, loaded into a fresh browser at 77). The
  README's "What it does not try to be" names multiplayer between people, GLQuake, Quake's own file
  formats and speed.

## The game

- ~~**Dynamic lights**~~ done (`src/dlights.js`, ARCHITECTURE section 10): rockets, explosions, the muzzle flashes and the powerup glows light the world and the models, the lit faces rebuilt for the frame as Quake's `R_AddDynamicLights` does. ~~Left: the slow renderer (`frame_faces`) lights world faces only~~ done (`npm run test:compare`): its rows carry each face's brush model origin, so a door is lit in both renderers (15500 pixels differed before), and an edge exactly on a scanline's centre no longer takes another row in each (the painter rounds screen positions to a millionth of a pixel; E1M1's start differed in 84 pixels); ~~and the PSQL game has no muzzle flash for monsters~~ done: a grunt's and an enforcer's shot set `EF_MUZZLEFLASH` (bit 2, which the PSQL game's fullbright marks leave free), `quake_tic` clears it at the next call, and the page lights it as the player's (`npm run test:infight`).
- ~~**Monster infighting**~~ done (`npm run test:infight`): `t_damage` follows `T_Damage` (mad at any attacker but the world, itself and its current enemy, never at its own class except soldiers, the player kept in `oldenemy_id`), and `monster_think` goes back to the player when the enemy dies. ~~Left: a monster's attacks aim at a monster as at the player~~ done: sight (`visible`) and `check_attack` go from eye to eye, `origin + view_ofs` as Quake has it (`eye_height`: the player 22, walking and flying monsters 25, swimmers 10, anything else 0), where they used the player's 22 for any target and a monster's height less 8 for its own eye.
- ~~**Skill 3 (nightmare)**~~ done (`npm run test:skill`): no wait before attacks, pain at most every five seconds, the hard skill's entities; the page offers it, and the start map's halls (`trigger_setskill`, nightmare's hidden one included) choose the skill for the next level in both modes.
- ~~**Intermission**~~ done: the stats screen is drawn as Quake's (`Sbar_IntermissionOverlay`, `gfx/complete.lmp`, `gfx/inter.lmp`, the time, secrets and kills) until fire, in both modes, from an `info_intermission` camera (in the PSQL game `changelevel` does what `execute_changelevel` does: a random camera, else the start, its `mangle` as the view, the eye at the spot, the player frozen, the intermission music).
- ~~**The menu**~~ done (`src/menu.js`): Quake's menu in the frame (Escape): Single Player (New Game, Load, Save), Options (the sliders and checkboxes of `M_Options_Draw` over the page's settings: screen size, mouse speed, music and sound volume, always run, invert mouse, and this game's logic and renderer), Help (the help pages), Quit (a new game from the start map); the game pauses under it, and the PAUSE plaque shows when paused. Multiplayer starts a deathmatch with bots; Customize controls and the console came later (Next).
- ~~**Save and load**~~ done (`sql/save.sql`, `src/saves.js`, `npm run test:save`; ARCHITECTURE section 6a): `save_game(slot)` copies the state's rows (`game`, `player`, `ents`, `lightstyles`, and in QuakeC mode the VM's globals, fields, edicts, run-time strings and parms) into `sv_<table>` copies generated from the live tables' columns; `load_game(slot)` puts them back over a freshly loaded copy of the map, renumbering its brush models. The page keeps each slot in IndexedDB per data set, so saves outlive the page; the menu's Load and Save show Quake's twelve slots, F6 and F9 quick save and load. ~~No file export~~ done: a save downloads as `<map>-s<slot>.sav.json` and opens again from the file picker. ~~Saves are tied to the data set they were made with~~ done: a save carries its models' names, so it loads on any data set that has them and the same map (a shareware save on pak0.pak with LibreQuake's monsters, in both logics; `npm run test:save`); the browser still lists each data set's slots apart.
- ~~**Demos**~~ done (`sql/demo.sql`, `src/demos.js`, `npm run test:demo`; ARCHITECTURE section 6b): every random choice goes through `rnd()`, a seeded generator in the `rng` table (`init_map` seeds it, from `loadMap`'s `seed` option or at random), and the edicts are numbered from 1 each level, so a level spawned with the same seed and fed the same `quake_tic`/`qc_tic` arguments replays bit for bit, in either logic, in a fresh database or a used one, and with QuakeC interpreted or compiled. The page records a level (Record demo restarts it as a new game), plays a demo back, keeps the last one in IndexedDB and saves or opens it as a `.dem.json` file. ~~A demo starts from a new game~~ done: recorded mid-level, a demo carries a save of the moment it starts (slot 13, `rng` with it) and plays back from it bit for bit in both logics (`npm run test:demo`; on the page, 67 tics of a recording and its playback compared equal). ~~A demo is one level~~ done: recording goes on through a level change, as Quake's does (the next level recorded from its spawn, the demo carrying each level's seed and calls; played back, each level is loaded as a level change with its seed, the player carrying what the calls before gave it). Left: the scene tests could pass a seed to `loadMap` and drop their timing margins.
- ~~**Deathmatch and coop**~~ done in QuakeC mode, against bots (`sql/bots.sql`, `npm run test:dm`; ARCHITECTURE section 8b): the server has `game.maxclients` clients in edicts 1..maxclients, progs.dat's own rules run them (frags and obituaries, respawning, `info_player_deathmatch`/`info_player_coop`, the monsters gone in deathmatch, the items coming back, fraglimit and timelimit), and clients 2.. are bots whose moves `qc_bot_think` makes in PSQL: they see by tracing, fight the nearest enemy they can see (a client in deathmatch, a monster in coop) circle-strafing with a skill's aim error, run for items they can see, and wander away from walls and drops otherwise. The page's **Game** setting (and the menu's Multiplayer) starts one; a frag list shows in the corner; demos and saves carry the rules. ~~The bots all wore the same colours~~ done: each client has Quake's colours (`top * 16 + bottom`: the bots red, blue, green, yellow, magenta, orange and light blue, the player whatever the console's `color` sets), `colormap` is routed to `ents` so a client and its corpse carry the client's number, `frame_ents` returns the colours and the painter recolours the shirt and pants as `R_TranslatePlayerSkin` does; the team is the bottom colour + 1 (`npm run test:dm`). Left: the PSQL game is still single player, and is likely to stay so: counted again, 127 places pin `player.id = 1`, 93 statements update the `player` table and 32 read it, and 22 call `player_ent()`, so a second player would thread a player id through nearly every procedure of the player, the weapons, the items and the monsters, while QuakeC mode already plays deathmatch and coop by progs.dat's own rules; ~~the bots had no route finding~~ done (`npm run test:nav`): they learn the level as FrikBot's bots do, every client on the floor dropping linked nodes where it goes, and with nothing in sight a bot runs a way through the links to a pickup it has not in view, striking off a link it cannot cross; each bot costs roughly 7 ms a tic in Node and more in the browser (three bots: a 54 ms `qc_tic` in Chromium, 20 frames a second); there is no network play (a second human would need a transport between browsers).
- ~~**Mods**~~ done: the PSQL game is a rewrite of `progs.dat`, so for mods the real `progs.dat` runs in QuakeC mode, on a QuakeC VM in PSQL (`sql/qcvm.sql`, ARCHITECTURE section 8a), and a mod's zip lays its files over id1 (see Next). How it got there:
  1. ~~**Spawning through QuakeC**~~ done: `qc_spawn_map(skill, t)` spawns every map entity through its classname function (E1M1: 336 functions, 0 failures, 1 s).
  2. ~~**The tic through QuakeC**~~ done as procedures: `qc_frame(t, dt)` runs `StartFrame` and the due thinks; `qc_client_connect(t)` and `qc_player_frame(...)` run the client's `ClientConnect`, `PutClientInServer`, `PlayerPreThink` and `PlayerPostThink` with the input in the fields; `qc_touch(e, other)` delivers a touch. What is still missing is calling them from `quake_tic` in place of the PSQL game, which needs item 3 first (the engine's movement between the two player thinks, and the touches from the physics).
  3. ~~**The engine's physics on QC edicts**~~ done: QuakeC mode (`qc_enter`) makes `ents` the store of the engine's fields, routed by `qc_engine_fields`, and `qc_server_frame` runs `Host_ServerFrame` on the PSQL engine's traces and movers (ARCHITECTURE section 8a). E1M1 plays: doors, pickups, rockets, gravity and friction as Quake's.
  3a. ~~**The page in QuakeC mode**~~ done: the **Logic** setting; `qc_begin_map`, `qc_change_parms` and `qc_tic` (ARCHITECTURE section 8a). The temp-entity effects (`WriteByte`, item 4), the intermission's stats screen and the episode-end texts (**Intermission**, above) came later.
  4. ~~**The remaining builtins**~~ done: `walkmove`, `movetogoal`, `checkclient`, `checkbottom`, `aim`, `particle` and the temp entities written with `WriteByte`/`WriteCoord` (ARCHITECTURE section 8a); the monsters see, chase, shoot and die. The client messages followed: `svc_intermission` (the stats screen), `svc_finale` (its text, typed out under `gfx/finale.lmp`) and `svc_cdtrack` (the music) come through the `WriteByte` state machine into `game` and `qc_tic`'s row (`npm run test:qctic` stages E1M7's ending). ~~Still approximate: `lightning`'s beam~~ done: a beam's `WriteEntity` is kept as the effect's owner (`qc_vm.te_ent`), and the page moves the player's own beam to the player each frame as `CL_UpdateTEnts` does, so the thunderbolt follows the player who holds it; the monsters' beams start where their message said (`npm run test:qcplay` fires the thunderbolt in QuakeC mode).
  5. **Speed**: **QuakeC is compiled to PSQL** (`src/qcjit.js`, `npm run test:qcjit`): the hot functions become stored procedures with their temporaries, locals and parameters in variables, compiled between frames; every function of id's and LibreQuake's `progs.dat` compiles. Then the engine's share of a frame went down: `link_ent` walks the BSP once with the box (`box_leafs`) instead of ten times with points, `checkclient` keeps each caller's eye leaf, a think is set up in two statements instead of six. An E1M1 frame takes 15 to 22 ms asleep and 21 to 26 ms awake (the PSQL game's tic went from 7 to 5 ms idle, a running monster's think from 4.7 to 2.3 ms). A 10 Hz server was measured and left out: with 0.1 s frames a game second costs 250 to 300 ms of server time against 300 to 400 at 20 Hz (the thinks are 10 Hz either way; only the client's physics, `StartFrame` and the edict loop are saved), but the page is render-bound (a tic of about 17 ms against 20 to 150 ms of frame queries and painting), so skipping every other tic would gain a few percent of frame rate for a departure from Quake's 20 Hz physics and an interpolating renderer. What is left of a frame is spread thin: a monster's think is about 1.3 ms (0.6 in builtins, `movetogoal` 1.6 ms a patrolling one, `checkclient` 0.2; 0.3 in compiled QuakeC, mostly field reads of 10 µs; the rest the call's plumbing), the client 3 to 4 ms; the monsters' `trace_move` (0.5 ms a step) and the edict loop's query (0.1 ms an edict) are the next candidates. Measured again inside the engine (timings taken from JavaScript carry 50 µs of round trip each, which had inflated every number): a settled E1M1 frame of 13 to 15 ms is the monsters' thinks (about fifteen a frame at 0.35 ms: a standing grunt's `checkclient` 67 µs, `FindTarget`'s own statements about 70, the think's run and call plumbing about 110), the client 2.5 ms (`PlayerPreThink` 0.7, `PlayerPostThink` 0.4, `link_ent` 0.16, `check_water` 0.1), the edict loop's query 1.5, two moving doors 1.4 each and `StartFrame` 0.2 (three `cvar` builtins at 45 µs). Nothing is big; every builtin pays about 30 µs of dispatch, a routed field write cost 21 µs and a read 6. The accessors are cheaper now (`qc_sf` writes one column, 15 µs; compiled code reads and writes a known engine field's column directly, 2.6 and 12 µs; the loop's query joins once instead of four `EXISTS`), which the frame does not show above its noise. The page is render-bound in any case: the frame queries and the painter cost more than a tic, so that is where a frame goes (the Performance section). Before the compiler: the interpreter is 2.5 times faster (13.5 µs a statement: one joined query and one `UPDATE`; locals saved only on recursion; parameters by one `MERGE`; `checkclient`'s PVS kept for 0.1 s; only edicts with a think due are visited), and a server frame went from 60 to 37 ms with the monsters asleep and from 85 to 43 ms awake (`npm run bench:qc`). That is still short of 20 frames a second. A frame now spends about 5 ms in statements and the rest in about 60 QuakeC calls (some 0.15 ms each with the engine around them) and the engine's per-edict work, so the next steps are, in order of yield: **compile QuakeC to PSQL** (one procedure per function, locals and temporaries as PSQL variables, globals and fields as today: most statements become assignments of a microsecond; compile the functions a level calls, on first call, since compiling all 2000 would take long); run the server at 10 Hz with the page interpolating; and fold the engine's per-edict queries (`qc_physics_ent`, `qc_run_think`) into the edict loop's query. The old notes: ~100 us per statement is 10x too slow for a full frame (`StartFrame` plus ~50 thinks is ~20 k statements). Keep the running function's hot globals in PSQL variables instead of rows, batch `OP_STORE` sequences, and drop the `qc_vm` round trips inside `qc_call`. A seeded `random` would make it deterministic.
  6. ~~**LibreQuake's QuakeC**~~ done (`npm run test:qclq`): its `progs.dat` declares no builtin the VM lacks (FTEQCC strips their names; the numbers are Quake's). What broke it was FTEQCC's layout: it overlaps the locals of different functions (191 of 193 with locals share slots), relying on Quake's VM saving a callee's locals on entry and restoring them on exit, and the interpreter saved them only on recursion, so `EntitiesTouching` overwrote `LinkDoors`' loop variable and the door chain never ended (a tic of 20 minutes, cut by the runaway limit edict after edict). `qc_functions.shared` marks those functions, which now save and restore their locals on every call; the compiler keeps what such a function writes in its range in variables. LibreQuake's levels spawn and play in QuakeC mode, interpreted or compiled to the same positions. (An `item_shells` in `lq_e0m1` drops out of the level: its box starts in a wall, which QuakeSpasm's `droptofloor` rejects too.)
- **Episodes 2 to 4** have no scene tests of their own (they need the registered `pak1.pak`, which CI does not have; `npm run test:levels` covers every level where the pak is, see Next); episode 1 and LibreQuake are covered. ~~**LibreQuake's levels**~~ done (`npm run test:lq`): every level of LibreQuake lite loads with the player on the floor (or swimming) at full health, its monsters spawned, every exit naming a map the pak has (but lq_e0m2's dangling `e0-level-trans`, LibreQuake's own) and ending the level; and lq_e0m7's boss trap in both modes: two buttons count down a `trigger_counter`, the vore's pillar sinks into the lava and a `trigger_hurt` of 50000 kills it through its 3000 armour. ~~**`trigger_hurt` and lava/slime**~~ done (`npm run test:hazard`, and the trap above): slime 4 × waterlevel a second and nothing in the biosuit, lava 10 × waterlevel every 0.2 s (a hit every fifth tic at 20 Hz) and every second in the suit, the same in the PSQL game as progs.dat's `WaterMove` gives in QuakeC mode. The tests found and fixed: the PSQL game's slime hit five times a second and the suit stopped lava; health over 100 rotted without a megahealth; gravity was skipped on the ground, so `FL_ONGROUND` went off every other frame (half the friction, dropped jumps); the player spawned on the floor instead of a unit above it; a sinking pusher left monsters hanging in the air (`push_move` now carries all but walkers, with a unit more of slack for brush models' padded bounds) and what it carried touched no triggers; `trigger_hurt` hurt only the player; a fractional `dmg` (0.1) became 5; QuakeC entities lost every map key the loader had no column for (now `map_keys` and `ED_ParseEpair`, so the boss has its armour); and `makestatic` freed QuakeC statics instead of keeping them drawn (every torch was invisible in QuakeC mode).
- **Small gaps found in the maps**: ~~`light_globe`~~ done (its `s_light` sprite); `ambient_suck_wind` is not silent after all (the page plays the map's ambients from its entity list, and `ambience/suck1.wav` is in the shareware pak); ~~the `misc_fireball` arc and the shambler's lightning~~ done (`npm run test:fire`): a fireball spawner without a speed key keeps speed 0 and throws its lava ball only up to 200 high, as misc.qc's `self.speed == 1000` (a comparison, not an assignment) leaves it; the shambler casts on `sham_magic6`, skips magic7 and magic8, casts on magic9 and magic10 and, on nightmare, magic11, and its trace ends at `self.origin + dir * 600` as `CastLightning` has it.

## The renderer

- ~~**Resolution and scaling**~~ done: the **Detail** setting (and the menu's Screen size) has 640×400 beside 320×200 and 160×100; above 320 the status bar stays 320×24 and centred, as in Quake's higher video modes. The painter was already fast enough (`npm run bench:paint`: 4 to 7 ms a frame with the surface cache warm at 640×400); building surfaces was the cost, and `buildSurface` now steps the light across each 16-texel block as `R_DrawSurfaceBlock` does instead of blending four luxels per texel, three times faster (E1M4's lake, every surface built: 44 → 15 ms at 640×400, 29 → 10 at 320×200) and pixel for pixel the same. In Chromium E1M1's start runs at 41 frames a second at 640×400 (49 at 320×200).
- ~~**Underwater warp**~~ done (`Renderer.warpView`, `D_WarpScreen`): with the eye in water, slime or lava the finished 3D view is resampled through Quake's sine table. ~~**View roll** when strafing~~ done (`V_CalcRoll`: 2° at 200 units a second sideways, from the player's motion between frames). **Fullbright texture pixels** need nothing: Quake's colormap keeps colours 224–255 unchanged at every light level (all 2048 entries), and the surface cache goes through it. **Coloured lighting** (not Quake, not needed).
- ~~**Mip levels**~~ done: each face picks its mip by `D_MipLevelForScale` (its nearest point, the view's pixels per unit, the texinfo's `mipadjust`; thresholds 1, 0.4, 0.2), and the surface cache builds it at 1/2^mip the size from the texture's mip with the lightmap sampled 16 >> mip texels apart. Distant faces no longer shimmer, and the raster got faster (E1M1's start view: 50 ms against 77). The nearest distance is rounded to a thousandth before the thresholds: the grid puts many faces exactly 160, 400 or 800 units away, where the SQL projection's last digits would otherwise pick another level than the JS one (`--compare`).
- ~~**BSP2 / 2PSB and large maps**~~ done (`npm run test:bsp2`): `Bsp` reads BSP2 and 2PSB beside BSP 29, and PVS strings are a `d_pvs` domain of 8192 characters (32768 leaves, against 8192 before). No free map at hand uses the formats, so the test rewrites E1M1 in both and requires the same parse, the same rows, the same frame query and the same 150 tics of play. Left: maps past 32768 leaves would need a longer `d_pvs`; ~~BSP 29 maps with more than 32767 clipnodes~~ done: BSP 29's 16-bit node and clipnode children are read unsigned, an index below the count a node and above it a leaf or contents, as QuakeSpasm's `Mod_LoadNodes_S` and `Mod_LoadClipnodes` do (no free map that large was at hand: id's and LibreQuake's maps parse exactly as before); `.lit` coloured light is not handled; a real BSP2 map (a modern release in a pak) has not been tried.
- ~~**Transparent water**~~ done (`npm run test:water`): the **Liquids** setting (and the menu) draws water, slime and lava see-through at half, as GLQuake's and QuakeSpasm's `r_wateralpha` do, but only the liquids the map was vised for (an open leaf's PVS holds leaves of them: all of LibreQuake's maps, none of id's, which stay opaque rather than show the void). The 8-bit frame blends through a 64 KB table of nearest palette colours (`blendTable`); the liquids are drawn after the models, depth-tested, without writing depth. ~~Teleporters stay opaque. Left: one alpha for every liquid~~ done: each kind has its own as QuakeSpasm's `GL_WaterAlphaForSurface` gives it (`Renderer.alphaFor`): the map's worldspawn keys first (`wateralpha`, `lavaalpha`, `slimealpha`, `telealpha`: LibreQuake's lq_e0m4 asks for water at 0.6 and opaque lava, which it now gets), then the console's `r_lavaalpha`, `r_slimealpha`, `r_telealpha`, 0 meaning as the water (`r_wateralpha`, 0.5); teleporters go by the water's vis, as they sit in water leaves; Liquids **Opaque** still keeps every liquid opaque. ~~Left: an opaque liquid's back side is not drawn from below~~ not a gap after all: qbsp makes every liquid face both ways (E1M1: 121 slime and 30 water faces up, as many down), so from under the surface its underside is drawn as a face of its own, warped (`npm run test:water` looks up from under E1M1's water).

## Fidelity audit (QuakeC mode against id's engine)

Going through the engine's side of QuakeC mode function by function against WinQuake's source, each
difference fixed with a test that fails without it:

- ~~**`SV_ClientThink`**~~ done (`npm run test:qcplay`): there was no `SV_WaterJump`, so the push `CheckWaterJump`
  puts in `movedir` to climb out of the water over a ledge was lost to the air move; now the velocity is
  `movedir` while `FL_WATERJUMP` holds, and the flag and `teleport_time` clear after it or out of the water.
  The body's roll was always 0 where Quake leans the model into a strafe (`V_CalcRoll(angles, velocity) * 4`:
  8° at 200 units/s and over), so the bots now lean as players did; and its pitch and yaw take the punch
  (`v_angle + punchangle`).
- ~~**`SV_Physics_Client`**~~ done (`npm run test:qcplay`): there was no `SV_CheckStuck`, so a walking client left
  inside something solid (a `setorigin`, a spawn) stayed there; now it goes back to its last free place
  (`oldorigin`) or to the first free spot within a unit sideways and 17 up. The check is skipped while the
  client is where its last move left it (`oldorigin` is stored after `walk_move`, whose traces only end in
  room), which is what kept it from costing 2 ms a frame. And a noclipping client touched no triggers, where
  `SV_LinkEdict(ent, true)` touches them for every movetype (only `SOLID_NOT` skips): noclip now picks up
  items and walks into teleporters and level exits as in Quake.
- ~~**`SV_CheckWaterTransition`**~~ done (`npm run test:qcplay`): monsters (after their step and think) and tossed
  things (after a move that hit something, where Quake's toss reaches it) never noticed water: no splash
  (`misc/h2ohit1.wav`) going in or out, and `watertype`/`waterlevel` stayed as spawned. Now they splash and keep
  both as Quake does (out of the water `waterlevel` is the contents, -1), and QuakeC edicts start with
  `watertype` 0 as id's fresh edicts do, so one spawned in water takes it silently.
- ~~**`SV_Physics`' `force_retouch`**~~ done (`npm run test:qcplay`): the frame loop ignored it, so what already
  stood in a trigger when it came to life (a teleporter switched on by its targetname sets `force_retouch = 2`
  for this) was never touched. Now, while it is set, every edict is linked again with its touches before its
  physics, and it counts down by one at each frame's end, as Quake does.
- ~~**`SV_PushEntity`'s clip**~~ done (`npm run test:qcplay`): every pushed thing clipped as `MOVE_NORMAL`. Now a flying
  missile clips as `MOVE_MISSILE` (a monster is hit by a box 15 units each way, so a rocket or a nail that grazes
  a grunt hits it) and a trigger or non-solid thing as `MOVE_NOMONSTERS` (a backpack falls through monsters and
  players). `trace_move`'s `nomonsters` = 2 is the missile clip. The PSQL game's missiles share `push_entity`
  and clip the same way. And in QuakeC mode the mover is now linked with its trigger touches before the
  impact, as `SV_LinkEdict(ent, true)` comes before `SV_Impact` there: a rocket stopped by a wall inside a
  trigger touches the trigger, then explodes (with the impact first it was gone before the trigger saw it).
- ~~**`SV_WalkMove`**~~ done (`npm run test:qcplay`): there was no `SV_WallFriction`, so running into a wall nearly
  head-on slid along it at full speed; now the speed along it is cut by how squarely the view faces it (facing it,
  half is kept). There was no `SV_TryUnstick` either, so a run caught on a jamb's edge by a unit stopped dead; now a
  step-up that made no headway is nudged 2 units each way in turn and the move tried again. The step-up is also
  skipped for a water jump and for a client whose touch changed its movetype, and `fly_move` returns 7 when it is
  stopped in a corner, as `SV_FlyMove` does. Both games give `walk_move` the view's forward vector, so the PSQL
  game's player has the wall friction and the unsticking too (`npm test` checks the friction through `quake_tic`).
- ~~**`SV_movestep`**~~ done (`npm run test:qcplay`): there was no `SV_CheckBottom` after the step, so a monster
  walked on towards a drop for as long as any part of its box's trace down found floor, until a corner was all
  that stood on the edge; now the step is refused when the floor under its middle or a corner is more than a step
  down (one whose floor was pulled out, `FL_PARTIALGROUND`, may still take it to correct). The retry from the
  wished height after a start in something solid traced 36 units down instead of to the same end, 18. The check is
  `check_bottom`, which the `checkbottom` builtin uses too; the PSQL game's monsters walk by the same `move_step`.
- ~~**`SV_MoveToGoal`**~~ done (`npm run test:qcplay`): `SV_CloseEnough` stopped the move only when the goal was the
  enemy itself, where Quake stops it for any enemy once the goal is in reach (a grunt with the player for its enemy
  and a path corner or item for its goal), and its y test used the x bound; the boxes are now padded as
  `SV_LinkEdict`'s `absmin`/`absmax` are (a unit, an item 15). `SV_StepDirection` compares `yaw - ideal_yaw` as it
  comes, unwrapped, so a monster turning anticlockwise steps while still turning and one turning clockwise first
  turns; ours wrapped it and neither stepped. `SV_NewChaseDir`'s search round all eight directions now skips the
  turnaround, and a monster that can step nowhere while hanging over a drop is marked `FL_PARTIALGROUND`
  (`SV_FixCheckBottom`), which lets its next step take it off the edge.
- ~~**The builtins (`pr_cmds.c`)**~~ done (`npm run test:qcplay`): `traceline` set `trace_inopen` to "hit something",
  where Quake sets it when the line went through open air; id's `visible()` takes a line through air and water both
  for a crossed surface, so monsters saw across the top of water that hides the player from them in Quake. Now it is
  the trace's own `inopen`. `vectoyaw` and `vectoangles` kept fractions of a degree where Quake casts them to whole
  degrees (with the exact `180 / π`, so straight along y is 90 and not 89). `findradius`'s chain ran from the lowest
  edict up, where Quake's runs from the highest down (it walks up and puts each in front): a blast's
  `T_RadiusDamage` now hurts things in Quake's order.
- ~~**`SV_Impact` and `SV_TouchLinks`**~~ done (`npm run test:qcplay`): both left `self` and `other` set to the last
  touch they ran, where Quake puts them back; a monster's `walkmove` into a trigger came back with `other` changed
  (`PF_walkmove` restores only `self`, relying on the touch to restore `other`). `aim` now looks through the edicts in
  order, as `PF_aim` does, so a tie goes to the later one.
- ~~**`PF_setmodel`**~~ done (`npm run test:qcplay`): an alias model left the edict's size as it was, where Quake gives it
  the fixed box `Mod_LoadAliasModel` sets, 16 units each way, until a `setsize`, and a sprite the box
  `Mod_LoadSpriteModel` gives it: half its widest frame across and half its tallest up and down.
- ~~**`groundentity`**~~ done (`npm run test:qcplay`): only a landing toss set it; `SV_FlyMove` sets it to the
  `SOLID_BSP` thing or the world a fall stops on, and `SV_movestep` to what a monster's step stands on. Of the
  progs at hand only LibreQuake's reads it (its `ClientObituary`). Left different on purpose: `SV_WalkMove`'s step down
  sets `FL_ONGROUND` only for a `SOLID_BSP` mover, which a player never is (an id bug); here a step down lands the
  player on the ground, one frame sooner than Quake would.
- Checked and found faithful: `SV_Physics_Pusher` (the move limited to the think's time, the think on the
  pusher's `ltime`), `SV_RunThink` (due within the frame, run at its own time, `other` the world), `droptofloor`, `walkmove`,
  `makevectors`, `rint`, `normalize`, `setorigin`, `setsize`, `checkclient` (`PF_newcheckclient`'s turn every
  0.1 s and the PVS of the client's eye; `FL_NOTARGET` is the progs' own test), `SV_Physics_Toss` (gravity but
  for fly and missiles, the touch's velocity and movetype used for the bounce, 60 units/s to stop a bounce),
  `SV_Physics_Step` (the fall, `demon/dland2.wav` on landing, then the think).

## The PSQL game against QuakeC mode

The fidelity audit above fixed QuakeC mode; where the PSQL game has its own copy of the same rule, it is brought
to the same behaviour, with a test of its own:

- ~~**`SV_WalkMove`**~~ done (`npm test`): the PSQL player's walk is given the view's forward vector, so it has
  `SV_WallFriction` and `SV_TryUnstick` as QuakeC mode does.
- ~~**`T_RadiusDamage`**~~ done (`npm run test:infight`): the blast reached a box of `damage + 40` around it (a
  grunt 200 units off a rocket took 20), where `findradius` takes the middles within a sphere of that radius and
  skips `SOLID_NOT`; `CanDamage` traced once to the middle (and let a trace that started in a wall through), where
  Quake tries the origin and four points 15 units off it across, or the middle of a brush model's bounds; the
  shambler takes half of every blast; and the blast goes from the highest edict down, as the chain does.
- ~~**Noclip touches triggers**~~ done (`npm run test:console`): the PSQL game's noclip linked the player without
  its touches; now `player_touch_triggers` (the triggers, items and door and plat fields the player is in) runs for
  noclip as for walking, so noclip picks up items and goes through teleporters and exits as in Quake.
- ~~**`SV_CheckWaterTransition` and the landing thud**~~ done (`npm run test:infight`): the PSQL game's monsters and
  tossed things never splashed going into or out of water; now `water_transition` (one procedure for both games, in
  `game.sql`) runs after a monster's think and after a toss that hit something. And a monster landing thudded
  (`demon/dland2.wav`) after any fall, where Quake thuds only after one faster than a tenth of gravity.
- ~~**`SV_CheckStuck`**~~ done (`npm test`): the PSQL player left inside something solid stayed there; now
  `player_check_stuck` puts it back at the last place a move ended free (`player.free_x/y/z`, QuakeC's `oldorigin`,
  cleared at each spawn) or the first free spot within a unit across and 17 up, untested while the player is where
  its last move left it.
- ~~**Swimming walks**~~ done (`npm test`): the PSQL player swam with a plain `fly_move`, where Quake's
  `MOVETYPE_WALK` player always moves by `SV_WalkMove`, whose step-up is allowed in the water: waist-deep against a
  ledge a step above, the player now stairs up onto it without a water jump, as in Quake and QuakeC mode.
- ~~**Autoaim**~~ done (`npm run test:infight`): the PSQL game's weapons fired straight along the view, where id's
  shotguns, nailguns and rocket launcher take `aim(self, …)`: `aim_dir` is `PF_aim` (`sv_aim` 0.93), so a shot
  bends up or down onto a monster near the crosshair, as in Quake and QuakeC mode (the grenade launcher, the
  thunderbolt and the axe fire straight, as id's do).
- ~~**`T_Damage`'s order**~~ done (`npm test`): the PSQL game returned at god mode and invulnerability before the
  armor and the push; Quake spends the armor and gives the push first, so in god mode a rocket still throws the
  player (a rocket jump) and the armor still goes. The invulnerability's sound has its own 2-second timer
  (`player.invincible_sound`) instead of borrowing the pain timer, and on nightmare the player's next pain waits
  five seconds, as `T_Damage` does after any `th_pain`.
- ~~**The jump after the input**~~ done (`npm test`): the PSQL game jumped before `SV_ClientThink`'s friction and
  acceleration, where `PlayerJump` runs in `PlayerPreThink`, after them: a running jump skipped its frame's ground
  friction (300 kept where Quake leaves 240), and water friction cut the liquid's swim-up speed (100 in water) by a fifth.
- ~~**`SV_AirMove`'s input**~~ done (`npm test`): the PSQL game capped every wish at the walk's 200 or the run's
  320, flat along the yaw, with friction always 4; Quake's client sends 200 forward and 350 to the side (twice
  running) and the server takes the body's angles, whose pitch is a third of the view's, caps the wish at 320,
  refuses backing into a teleporter just used and doubles the friction at an edge. The PSQL game's input now
  follows QuakeC mode's `SV_ClientThink`: a walking strafe is as fast as a run, looking far down slows the walk, and
  the swim's wish takes the same speeds.
- ~~**The water jump**~~ done (`npm run test:e1m3`): the PSQL game hopped out of the water only with forward held and
  looked for the open space at 24 up; `CheckWaterJump` runs whenever the player is waist deep, whatever the input,
  looks at the head (`maxs_z`, 32), and keeps the push into the ledge (the wall's normal × -50, `player.wj_dx/dy`)
  that `SV_WaterJump` then holds as the velocity across. A swimming jump no longer overrides the hop (`PlayerJump`
  returns during it), the check comes after the frame's move as `PlayerPreThink` does, and the jump ends by the
  water level the last frame left, as `SV_ClientThink` sees it, which is what lets the push carry the player over.
- ~~**`FindTarget` and `FoundTarget`**~~ done (`npm run test:infight`): the PSQL monsters saw an invisible player one
  look in twenty and ignored `notarget`; in Quake the ring hides the player entirely and `FL_NOTARGET` is never
  found. And a monster that sees the player now wakes the others, as `FoundTarget`'s `sight_entity` does: for 0.1 s
  any monster not lying in ambush (`spawnflags & 3`) that sees it takes up its enemy, the player, invisible or not
  (`game.sight_entity`, `ents.show_hostile` for the near test).
- ~~**Monster attacks**~~ done (`npm run test:infight`): the PSQL game had one `CheckAttack` for every monster, its
  chances scaled by a per-type factor and its melee by the distance across. `check_attack` is now `CheckAnyAttack`:
  no attack without sight of the enemy, then the soldier's (0.9, 0.4, 0.05 by range; firing at once; the next shot
  1 to 2 s later), the ogre's (a melee it can reach, else always a grenade: the chance `OgreCheckAttack` works out
  is never used; 1 to 3 s), the shambler's (lightning within 600 only; 2 to 4 s), the fiend's and the dog's (the
  slash in melee range, the leap with the heights overlapping, 80 to 150 across for the dog, from 100 for the fiend,
  past 200 one time in ten) and the scrag's (0.9, 0.6, 0.2; else straight on at mid range or sliding sideways near
  it, `ai_run_slide`), and `CheckAttack` for the rest (melee at once in melee range; 0.9, 0.2 or 0.4, 0.05 or 0.1;
  0 to 2 s). The ranges are eye to eye, as `range()` measures them (they were between the boxes' middles), and the
  ogre's and shambler's melee asks `CanDamage` (now `can_damage`, shared with the blasts). Left as it was: the
  knight's choice between its two swings (`knight_attack`).
- ~~**Thrown objects**~~ done (`npm test`): `toss_move` now caps the velocity at 2000 units/s on each axis before the
  gravity (`SV_CheckVelocity`; something thrown at 5000 went at 4000 after the gravity) and takes the velocity and
  movetype again after the move's touch, for the bounce, as `SV_Physics_Toss` and QuakeC mode's `qc_toss` do.
- ~~**Items and backpacks**~~ done (`npm run test:infight`): a gibbed grunt, ogre or Enforcer dropped a backpack too,
  where `DropBackpack` comes in the regular death's frames only; the pack was put down on the floor where Quake
  throws it from 24 below the body, 300 up and up to 100 each way across; and picking it up with the axe in hand
  changed to the best weapon, where single player keeps the weapon in hand (`self.weapon = new`, the player's own
  when the pack holds none). The message lists the ammo with commas, as `BackpackTouch` sprints it. The items'
  respawn is deathmatch's, which the PSQL game does not play (QuakeC mode runs progs.dat's own). Left as it was:
  the pack comes at the moment of death, not on the third death frame 0.2 s later.
- ~~**A test that plays both games**~~ done (`npm run test:parity`, `scripts/parity-test.mjs`): E1M1 loaded twice
  with the same seed, the same input given to `quake_tic` and `qc_tic` tic by tic, and the player compared every tic
  (place to a hundredth, view, health, armor, ammo, weapon, the view weapon's frame) through walking, a ramp,
  strafing, wall slides, the shotgun, a weapon change, the nailgun, a rocket jump, falls, swimming, drowning and slime.
  It found eleven differences in the PSQL game, all fixed to id's code (the old SQL fails 14 of its 17 checks):
  - `SV_UserFriction` scales the vertical speed too: running down a ramp the PSQL player kept 1 % more speed a tic.
  - The view weapon's frames: id's `player_shot1..6` and kin step them every 0.1 s on the think's phase (a think
    due before the frame's end runs in it), six for the shotguns and launchers, four for the axe, the nailguns
    cycling 1 to 8 and the thunderbolt 1 to 4 while held; the PSQL game drew them a tic late, from the time left to
    `attack_finished` (the shotgun never reached frame 6). `player_weapon_frame` runs before the move, where the
    client's think runs.
  - The nailguns' and the thunderbolt's shots come from those frame thinks (one per 0.1 s, the second a tic after
    the first), and a fresh press waits for `attack_finished`, 0.2 s after the last shot (`W_FireSpikes`); the
    PSQL game fired on a 0.1 s timer after the move.
  - Impulses (a weapon change) wait in `W_WeaponFrame` until `attack_finished` has passed, kept until then
    (`player.impulse`, `player_impulse_due`), and a change puts the view weapon back to frame 0 (`player_run`); the
    PSQL game changed weapons at once, mid-shot.
  - The landing (`PlayerPostThink`): judged by the vertical speed the last frame in the air left (`jump_flag`,
    `player.jump_flag`), on anything (a lift or a door too), a splash in water; the PSQL game used the speed at the
    impact, which already had the landing frame's gravity, and only on the world.
  - `WaterMove`'s drag: in a liquid the speed loses 0.8 × waterlevel of itself a second.
  - The water level each step sees: everything before the move sees the level the last frame's `SV_CheckWater`
    stored, and this frame's check decides only the gravity; the PSQL game checked first and used the new level
    throughout, a frame early.
  - `SV_WaterMove` accelerates by the wish less the whole speed (not the speed along the wish), and drifts down
    with jump held too (jump is a button, not `upmove`).
  - The rest of `WaterMove`: the burn timer cleared on going in (so slime and lava bite again the frame after the
    first bite), the liquid's own entry sound and `misc/outwater.wav`, the gasp coming up, and drowning that grows
    by 2 a second (2, 4 … 14, then 10, `player.drown_dmg`) instead of a steady 2.
  - The rocket (`T_MissileTouch`): 100 to 120 on what it hits and a blast of 120; the PSQL rocket's blast was its
    direct damage, 100.
  - `T_Damage` takes the damage as a fraction (`t_damage`'s `damage` is now `DOUBLE PRECISION`): the push is
    8 × all of it, the armor and the health take its ceiling; the blasts were rounded first.
  And the PSQL game's view kick on pain (2° up) is gone: `player_pain` has none. Quake's kick on damage is the
  client's `V_ParseDamage`, now done for both games (below).
- ~~**The damage kick**~~ done (`dmg_kick` in `game.sql`, `viewKick` in `src/main.js`, `npm run test:parity`): a hit
  jolts the view as `V_ParseDamage` and `V_CalcViewRoll` do: the count (half the health and half the armor the hit
  took, at least 10) × 0.6 × the direction from the player to the inflictor's middle (`dmg_inflictor`, the world's
  being the level's middle) along the body's forward (pitch) and right (roll), fading out over 0.5 s. The game works
  out the direction, so both tic rows carry `DMG_PITCH` and `DMG_ROLL` for the tic of a hit (the PSQL game keeps the
  inflictor in `player.dmg_x/y/z`, moved back 8 units after a rocket's blast as `T_MissileTouch` moves the rocket);
  the page adds them to the view. The parity test compares them every tic (a rocket jump kicks both alike). The
  SQL-projected renderer (the comparison mode) takes its pitch from the tables, so there only the roll shows.
- ~~**Items, doors, buttons, lifts and the teleporter in the parity test**~~ done (`npm run test:parity`): the player
  walks into every kind of item E1M1 has in single player, two doors, two buttons, a lift and the teleporter, with
  the items bitmask, the armor type and the message line compared too (the monsters are moved out of the way first:
  they wander by each game's own random numbers). Eight more differences, fixed to id's code:
  - An item's touch box: `SV_LinkEdict` makes every edict's absolute box a unit bigger all round and an item's
    (`FL_ITEM`) 15 units bigger across, so items are picked up from a little way off; the PSQL game used the bare
    boxes, so the player had to walk 16 units further into a health box or a box of shells.
  - The health box is 56 tall like every other item (`setsize '0 0 0' '32 32 56'`), not 32.
  - `PlaceItem`: an item drops to the floor through `MOVE_NORMAL` (monsters stop it too) once everything has
    spawned, and one that cannot ("Bonus item fell out of level") is removed: E1M1's rotten health box under a grunt
    at 1224 2464 is not there in id's game. And `walkmonster_start_go` lifts a monster a unit before its drop, so it
    rests 0.03 above the floor as everything dropped does (a grunt's head was 0.03 lower to step onto).
  - The megahealth's rot (`item_megahealth_rot`): from 5 s after the pickup, then a point a second, the item's own
    think, then `IT_SUPERHEALTH` off (`player.rot_time`); the PSQL game rotted every whole second of the clock from
    the moment of the pickup.
  - `W_SetCurrentAmmo`'s bits: `IT_SHELLS`, `IT_NAILS`, `IT_ROCKETS` or `IT_CELLS` for the weapon in hand, in the
    items bitmask (`player_current_ammo`).
  - The artifacts' message: "You got the Quad Damage" and so on (`powerup_touch`: "You got the " and the netname).
  - "player entered the game" on the message line at the level's start (`ClientConnect`'s `bprint`), and the
    message line's three seconds counted from the frame's start, as QuakeC's prints are (the PSQL clock runs at the
    frame's end, which is what makes its thinks fall on Quake's frames).
  - In QuakeC mode, the view after a teleport: the page's `qc_tic` took the destination's angles (`fixangle`) only
    at the start of the next tic, so the row showed the old view for one; now it takes them with the frame, as the
    client does with `svc_setangle`.
  Since compared too: the super shotgun, the super nailgun, two grenades and the thunderbolt, given and fired along
  the hall, every draw alike. `W_FireGrenade` was off: looking up or down it throws `v_forward × 600 + v_up × 200`
  with `crandom() × 10` along `v_right` and `v_up` (two draws), looking level `aim × 600` with 200 up, from the
  player's origin (the PSQL game threw from the eye, along v_forward plus 200 straight up, drawing nothing), and its
  fuse counts from QuakeC's time (`think_base()`: the frame's start in the player's think), a tic earlier.
  Not compared: picking up the super shotgun on E1M1 (no walkable spot found by the test), the Pentagram.
- ~~**The monsters' idle sounds**~~ done (`npm test`): read from `progs.dat` itself (the frame functions whose code
  plays an `idle` sound, and the constants they compare `random()` against): id's monsters grumble on entering one
  frame of their walk or run, `army_walk1`, `army_run1`, the dog's, fiend's, knight's, Enforcer's, Vore's and hell
  knight's first frames, one time in five; the ogre on `stand5` and `walk3` (`ogidle`) and `run1` (`ogidle2`); the
  shambler on `walk12` and `run6`; the zombie on `walk19` and `run18`; the fish on `run1` one time in two; the scrag
  on `walk1` and `run1` (`Wiz_idlesound`, at most every 2 s: `ents.idle_time`); the crucified zombie on `cruc1` one
  time in ten. The PSQL game played the idle sound of any standing monster one think in fifty: on E1M1, 39 idle
  sounds in ten seconds, every one from a monster standing still, against 7 from walkers now
  (`monster_idle_sound`). Both games draw from the same seeded `rnd()`, which is what would let a later parity test
  follow a monster tic by tic: their random draws must come in the same order.
- ~~**A monster in both games, tic by tic**~~ done (`scripts/monster-parity-test.mjs`, in `npm run test:parity`): each
  shareware monster in turn (grunt, dog, knight, ogre, fiend, scrag, shambler, zombie) against the player in both
  games from the same seed, compared every tic, the shared random generator's state included, which shows the two
  make the same draws in the same order. Each fights alike to the blow that kills the player (the player's death is
  not compared): the grunt 211 tics, the dog 94, the knight 131, the ogre 83, the fiend 92, the scrag 359, the
  shambler 49, the zombie 307. What it took, read from `progs.dat` where the numbers live (the frame functions' code
  and constants):
  - **Each frame's step**: id's frame functions hand `ai_walk`, `ai_run` and `ai_charge` their own distance
    (`army_run1` 11, `run2` 15 …, `dog_run5` 64), where the PSQL game stepped a fixed speed a monster; now
    `frame_moves` (`FRAME_MOVES` in `src/gamedata.js`, 437 frames of 13 monsters) gives the step of the frame a think
    enters, and the attack frames charge (`ai_charge`: the dog closes in while it bites, the knights while they swing).
  - **The frame, then the AI**: a frame function sets its frame first (`OP_STATE`); the PSQL run advanced it last,
    so a think that started an attack left the frame and drew the run's idle sound twice. `FoundTarget` hands over to
    `th_run` for the next think (the PSQL monster jumped into its run at once, a frame ahead); an attack's frame acts
    on entering it (`army_atk5` fires as it sets `$shoot5`; the PSQL game acted on leaving it, a think late), and the
    last attack frame goes on into `run1` with its move in the same think.
  - **The idle sound's draw** before or after `ai_run`, as each frame function has it (`army_run1` draws first, the
    ogre's and shambler's after); the order of draws decides what each draw is used for.
  - **`FireBullets`**: two spread draws then, for a pellet that hits, `TraceAttack`'s two blood draws; one
    `T_Damage` for a run of pellets on one target (`AddMultiDamage`); the shot from `origin + v_forward × 10` at 0.7
    of the box, spread along `v_angle` (a monster never sets it, so along the world's axes); the grunt aiming at the
    enemy less 0.2 s of its velocity.
  - **The leap** (`dog_leap2`, `demon1_jump4`): along the monster's facing (300, the fiend's 600), a unit up,
    `MOVETYPE_STEP` still, so it flies in `SV_Physics_Step`'s fall, which runs before the think and at the frame's
    start (the PSQL game moved it after the think, a tic early); `Dog_JumpTouch` and `Demon_JumpTouch` bite what
    they hit faster than 300 (400) and hand over to the run once over solid ground.
  - **The blows**: `dog_bite` (r + r + r) × 8 and the knights', ogre's, shambler's and fish's formulas, the reach (100,
    the knights' and fish's 60), `CanDamage`, and the frames that strike (`melee_frames`: the knight's three swings,
    the ogre's six chainsaw frames, the fiend's two claws, the fish's three bites). As compiled, `random() + random()`
    is the second draw twice (QCC calls both into the one return slot before adding): the first is drawn and lost.
  - **The dog is 64 units wide** (`setsize '-32 -32 -24' '32 32 40'`, the shambler's hull for the world), not 32.
  - `vectoyaw` in whole degrees, as `PF_vectoyaw` casts it; the frames that strike, from the frame functions
    (`dog_atta4`, `knight_atk6`, `demon1_atta5`, the fiend's leap on `jump4`, `f_attack3`, `hknight_magicc6`), where
    the gamedata had some one off; and two of its lines had lost their attack kind to a comment.
  - **The attack choices**: `ogre_melee` (smash or chainsaw on `random() > 0.5`), `sham_melee` (smash, right or
    left), `knight_attack` (standing swing within 80, else the running one, `knight_runatk1`'s sword sound drawn),
    `zombie_missile` (atta, attb or attc); attacks whose frames are not one run (`melee_seq`, `missile_seq`: the
    ogre's grenade, the knight's swing, the scrag's spell); the chainsaw's turn of up to 25° a frame, `ogre_smash11`'s
    later think, `sham_magic3`'s held charge (0.2 s), `zombie_attb14` showing `$attb13` again (a slip in
    `zombie.qc`), the meat spray's draws (`SpawnMeatSpray`), `Demon_Melee`'s 12 units of closing before the reach.
  - **The run keeps its course**: `ai_run` turns to the enemy only in the melee, missile and slide branches;
    `movetogoal` steps along the `ideal_yaw` that `HuntTarget` set (the PSQL game never set it there) or the chase
    picked, where the PSQL run aimed at the enemy every frame. `ai_charge` faces first (`knight_runatk1`).
  - **The fiend's landing** goes on through `leap11` and `leap12` before its run; `demon1_jump10` waits 3 s in the air.
  - **The zombie's throw** from `origin + st_x v_forward + st_y v_right + (st_z − 24) v_up`, at 600 with `velocity_z`
    200, with the vectors left over from `PlayerPreThink`'s `makevectors(v_angle)` (the zombie's frames call none).
  - **The scrag**: `WizardCheckAttack` enters `wiz_side1` or `wiz_run1` at once, an `ai_run` inside the one that
    asked (its own check, slide or step, `Wiz_IdleSound`), and the outer slide then takes its `movedist` and
    `enemy_yaw` (globals); sliding hovers on `hover1`–`hover8`; `wiz_fast10`'s `SUB_AttackFinished(2)` and
    `WizardAttackFinished`'s choice; the spikes come from `Wiz_StartFast`'s two shooters, by its sides, at 0.3 and
    0.8 s, aimed 13 units off the enemy (`wiz_fastfire`).
  - **`spike_touch`'s blood** (`spawn_touchblood`): `wall_velocity`'s two draws before the damage, the player's
    nails too.
  - **`checkclient` keeps the player's eye leaf 0.1 s** (`game.check_time`, `check_leaf`), as `PF_newcheckclient`
    does: a player who has just moved is looked for where it stood.
  - **A think runs at its own time** (`SV_RunThink`: `time` is the `nextthink` it was given, not before the frame's
    start), so what it times from then (`attack_finished`, the next think) rounds as QuakeC mode's does.
  The duels keep the player off triggers (E1M6's exit pit), still E1M6's lava fireballs, and put the player on whole units (the angle to a spot at exactly −30.000° truncates to either whole
  degree, QuakeC's floats and PSQL's doubles each their own way).
- ~~**Pain and death, tic by tic**~~ done: each duel again the other way round (`DUEL=army:fight`): the player, in
  god mode, turns to the monster every tic and shoots every 0.6 s (the zombie with rockets: its health is back to 60
  at every hit) until it lies dead, every draw compared; all eight die alike (the shambler after 328 tics). What it
  took, from `progs.dat`:
  - **Each monster's `th_pain`**: `army_pain`, `dog_pain`, `ogre_pain`, `knight_pain`, `demon1_pain`, `wiz_pain`,
    `sham_pain`, `zombie_pain` and the Enforcer's, their draws, waits and conditions (the fiend's flinch when
    `random() × 200` is not over the damage, none mid-leap; the zombie's `inpain`, `ents.inpain`), where the PSQL game
    had one rule for all; the pain's first frame and its next think at once, the last into `run1` with its move.
  - **The pain and death frames' steps** (`STEP_MOVES`: `ai_pain` and `ai_back` back, `ai_forward` forward,
    `ai_painforward` toward `ideal_yaw`, 110 frames read out of `progs.dat`).
  - **Death**: `ClientObituary`'s `random()`, drawn for any victim before it asks whether it was a player; the death
    picked by `random()` against 0.5 each monster its own way round; `ThrowHead` before the three `ThrowGib`s (the
    dog's after), with `VelocityForDamage`'s and the spins' draws (seven a gib, four a head); `DropBackpack` on the
    third death frame; `wiz_death1` throwing the body; a dying monster still `MOVETYPE_STEP`, falling and sliding as
    one; its next think 0.1 s from QuakeC's time.
  - **The shambler's swings**: `sham_swingr9` charges twice and either swing goes on into the other one time in two;
    `ShamClaw` charges 10 before its reach. **The zombie down**: not solid, 5 s on the ground, up only where there is
    room. **The rocket**: `100 + random() × 20` with its fraction (half on a shambler).
  Held, the trigger's next shot falls exactly 0.5 s on (`attack_finished`), which each game's clock rounds its own way:
  the duels fire every 0.6 s.
- ~~**Walking a path, tic by tic**~~ done (`DUEL=army:walk`): each kind that patrols a `path_corner` chain on the
  shareware levels (grunt, knight, ogre, fiend, zombie, scrag), unseen (notarget), set alike and compared 400 tics,
  every draw and every corner reached (up to four). The PSQL game's walk now follows `ai_walk` and `t_movetarget`:
  `FindTarget` every frame (it was every other), `movetogoal` along the `ideal_yaw` set at the start and at each
  corner (it re-aimed at the corner every step), the corner reached by touching its box (it was 24 units off), the
  next corner the first of its name, none: standing for good (no pause at a corner: 1.06 has no `wait` there); a
  monster whose target is no corner stands (E1M6's shambler, whose target is a door, walked on the spot). The
  ogre's `walk6` drag sound draws too; the scrag walks and stands on `hover1`–`hover8`. And an attack frame faces
  the enemy only if its function does (`FACE_FRAMES`, read out of `progs.dat`: the fiend in the air keeps its
  heading, the ogre's chainsaw frames turn only in `chainsaw`'s own `ai_charge`).
- ~~**The player's death, tic by tic**~~ done: each duel goes on two seconds past the player's death, its draws, the
  death picked and the body's fall compared (the PSQL game keeps the player's animation by name). `PlayerDie` as id
  has it: tossed up by `random() × 300` unless rising, `GibPlayer` below -40 (the head, three gibs, `gib` or `udeath`),
  `DeathSound` (`rint(random() × 4 + 1)`) before the death, `1 + floor(random() × 6)` picking deatha to deathd or
  deathe, `axdeth` with the axe; `ClientObituary`'s second draw for a death in water, slime or lava. The body tosses
  in the player's own physics (not the general toss a frame early). A drowning or burning death in the PSQL game's
  player think now stops it there (`PlayerPreThink` returns while dying; it ran the walk and reset the animation),
  and `WaterMove` comes after `SV_ClientThink`'s velocity as in id (the death tosses up from the input's velocity,
  then the drag). After its enemy dies, a monster's run frame draws its idle sound before `ai_run` notices, and
  goes back to `th_walk` if it has a `movetarget` (any entity its target names), walking at the dead enemy until it
  touches its corner, else stands.
- ~~**Air bubbles**~~ done: the PSQL game had none (`air_bubbles` was skipped at spawn, no `DeathBubbles`), where
  QuakeC's `bubble_bob` draws three randoms a bubble every 0.5 s. Now `air_bubbles` lets out a bubble every 0.5 to
  1.5 s (`make_bubbles`), a pain under water one (`DeathBubbles(1)`), a death under water twenty (`DeathSound`); a bubble
  (`s_bubble.spr`, `MOVETYPE_NOCLIP`) bobs up, splits on its fourth bob (the first then gone: nothing works out a
  noclip thing's water level) and ends on its twentieth, as `misc.qc` has it. The monster duels play in the water
  again (the zombie's, in E1M3's flooded hall), and a new one sets E1M4's two bubble makers going on the same tic in
  both games: 300 tics alike, up to 17 bubbles at once. On the way, the player parity test compares the random
  generator and the bubbles every tic too, which found:
  - **PainSound**: under water `DeathBubbles(1)` and drown1 or drown2 (the PSQL game drew a pain sound and then a
    drown sound, two draws for one); in slime or lava lburn1 or lburn2 on every bite; none while the weapon's frames
    run or while invisible (`player_pain`); the axe's thud on `axhitme`; `rint(random() × 5 + 1)` for pain1 to 6.
  - **`T_MissileTouch`** draws its `100 + random() × 20` whatever the rocket hit, the floor of a rocket jump too.
  - **The teleport's sound** is `spawn_tfog`'s `play_teleport` 0.2 s later, one where the traveller stood and one 32
    ahead of the destination, each drawing; the PSQL game played two at once.
  - **QuakeC's time**: what a frame schedules for another entity's think counts from the frame's start (`sv.time`)
    outside a think, where the PSQL game's clock reads the frame's end (`think_base()`, `CLOCK_LAG`).
  - The parity test's QuakeC monsters were moved away but still thinking, drawing for their walks and idle sounds.
  And in the duels: an attack's frames play on to its end when the enemy dies (only `ai_run` notices), and the think
  that goes on into the run does not face the enemy first.
- ~~The scrag's walk~~ done: `hover1`–`hover8`, as `wiz_walk`.
- Already the same: `visible` (a line through air and water is no sight), the monsters' stepping and chasing
  (`move_step`, `move_to_goal`: one copy for both games), the pushed things' clip (`push_entity`).
- ~~**Whole levels in both games**~~ done (`npm run test:levelparity`, `scripts/level-parity-test.mjs`): E1M1 to E1M6
  loaded twice from one seed, the player standing at the start, every monster the same in both every tic for 300 tics
  (its place, frame, and the random generator's state). The monsters' start-up was the PSQL game's own; now it is
  `monsters.qc`'s:
  - **The spread**: `walkmonster_start` draws `random() × 0.5` for the first think, and `walkmonster_start_go` and
    `swimmonster_start_go` draw again at its end (`flymonster_start_go` does not, nor faces its first corner); the
    flags (`FL_FLY`, `FL_SWIM`) are set at that first think.
  - **The drop**: `walkmove(0, 0)` at start-up can lift a monster onto a ledge (`move_step` with no move).
  - **The path walker's first corner**: `th_walk`, then, by the missing braces, `th_stand`, whose `ai_stand` (with
    `pausetime` 0) runs `th_walk` again.
  - **A monster's step touches triggers** (`SV_movestep`'s `SV_LinkEdict(ent, true)`, `monster_touch_triggers`): a
    door's trigger field opens for anything alive (`door_trigger_touch`), and teleporters, monster jumps, pushes and
    hurts take monsters too. The fields exist from the level's second frame (`LinkDoors`, the doors' first think),
    when the player's spawn has every edict touch again (`spawn_tdeath`'s `force_retouch`): E1M6's zombie standing on
    a bridge opens it, though only once its door's turn has come in edict order.
  - **`show_hostile` 0** is in the past in the first frame: a grunt with the player behind it saw him at once on E1M2,
    the PSQL clock starting at 0 (it starts at 1 now, below).
  - **The crucified zombies**: `zombie_cruc2` to `cruc6` each draw their next frame's time, 0.1 to 0.2 s on (the
    PSQL game ticked them every 0.1 s without a draw); the start map parted on it.
  E1M7, E1M8 and the start map hold for 600 tics as well (run them with `MAPS=`).
- ~~**Fights on whole levels**~~ done (`FIGHTS` in `npm run test:levelparity`): the player put in both games on a
  free spot facing a level's first monster, firing every 0.6 s, the player and every monster compared each tic for 400
  tics, on E1M1, E1M2, E1M3, E1M5 and E1M6 (the monsters wake, chase, shoot, flinch, die and infight; the player dies
  on E1M6 and empties the shotgun on E1M5). What it found:
  - **The clock starts at 1**, as the server's (`sv.time`): QuakeC mode's times and the PSQL game's are the same sums
    to the last bit. From 0 they rounded apart: a scrag's think at 0.9999999999999999 found its `attack_finished` of 1
    not come where QuakeC's at 2.000000000000001 found 2 come. What counted from 0 counts from the level's start now:
    the fireballs' first throw, the shooters', the player's air, the level's message.
  - **A path walker that sees the player on its first think** (`walkmonster_start_go`'s missing braces once more):
    `HuntTarget` sends it to `th_run`, then `th_stand` and `ai_stand` put it back on `th_walk`; from then on it walks
    at the player in its walk frames, `FindTarget` finding nothing new while the player is its enemy.
  - **`HuntTarget`** puts the next think 0.1 s on, and a monster woken by the player's shot counts its `attack_finished`,
    `show_hostile` and `search_time` from the frame's start (`think_base()`): an ogre in pain, shot, runs at the next
    think, not this one.
  - **A pain looks at no enemy**: a monster in pain when the player died saw it only in `th_run`'s first frame, with
    that frame's draw.
  - **`FireBullets`** starts at `absmin_z + size_z × 0.7`, and `absmin` is a unit under the box: the pellets went a
    unit higher, one more hitting a scrag.
  - **`changeyaw`** turns in 65536ths of a turn, `(int)(a × 65536 / 360) & 65535` (`anglemod`), cut down and never
    negative, in both games: QuakeC mode's builtin rounded and kept negative angles, and the PSQL game did not cut.
  - **The axe** draws its swing (`player_axe1`, `axeb1`, `axec1`, `axed1`: the view's frames 1 to 4 or 5 to 8) and
    strikes on its third frame (`player_axe_hit`), and **an empty weapon** is put away at once (`PlayerPreThink`:
    `W_BestWeapon` when `currentammo` is 0 and the attack is over), not at the next press of the button.
- ~~**Missiles and edict order**~~ done (`ents.edict`, `ed_alloc`, `ed_free`, the edicts checked every tic by
  `npm run test:levelparity`, whose fights now include E1M4's): on E1M4 the fight parted at a scrag's spike. QuakeC
  moves each edict in turn, its think then its physics, so a missile spawned into a free edict below its launcher first
  moves in the next frame, one above it in this one; the PSQL game's new entities took fresh ids and every missile
  moved in the frame it was launched. Now the PSQL game numbers its entities as QuakeC's edicts:
  - **At load** (`spawn_map_ents`): the world, the client and InitBodyQue's four take 0 to 5, then each map entity in
    order takes the next, where a spawn function that frees its edict at once (the static lights' `makestatic`,
    `info_null`, `light` without a targetname, `func_illusionary`, a skill's leftovers) leaves it to the next; a plat's
    inside trigger takes the one after it, the player is 1, and `spawn_tdeath` takes one more. The same as QuakeC's on
    all nine shareware levels.
  - **In play**: every entity made takes `ED_Alloc`'s edict (`ents_ed_alloc`, a trigger: the lowest free one freed
    before 2 s into the level or more than 0.5 s ago, else a new one), and every one deleted gives it back
    (`ents_ed_free`); what QuakeC keeps the PSQL game deletes (an item picked up, an episode gate) keeps its edict, what
    QuakeC spawns and the PSQL game only draws (a meat spray) takes one for its second (`ed_ghost`), and what QuakeC
    frees later than the PSQL game (an explosion's sprite, 0.6 s on; PlaceItem's dropped item and `spawn_tdeath`, 0.2
    s in) frees in the tic its `SUB_Remove` runs, counted from QuakeC's time (`ed_free_later`). `LinkDoors`' trigger
    fields take theirs in the level's second frame.
  - **QuakeC mode** had reused a freed edict at once; it keeps `ED_Alloc`'s half second now too (`qc_edicts.freetime`).
  - **The order**: one spawned below the edict whose think made it (`RUN_EDICT`) sits out this frame's move
    (`hold_tic`): a scrag's spike, a lava fireball.
- ~~**Random play in both games**~~ done (`WALKS` in `npm run test:levelparity`: E1M1 1000 tics, E1M2 to E1M8 600
  each): the player driven by inputs drawn from a seed (an action held 10 to 29 tics: forward or back, a strafe, a turn,
  the fire button and jumps at random), wandering, shooting, picking things up, opening doors and waking what it meets,
  the player, every monster and the edicts compared every tic. Of 88 seeds over E1M1 to E1M8 (eight a level, four
  more on E1M1 to E1M6; 1000 tics each), 77 hold to the end; the eleven that part all part on `ogre_smash12` (below).
  What it found:
  - **A shot exactly 0.5 s on**: the player's `attack_finished` counted from the frame's end, which rounds its own way;
    it counts from the frame's start (`sv_time`) as QuakeC's `time` does.
  - **The view's yaw** is not wrapped (`anglemod`): QuakeC mode's `v_angle` adds up, and `cos(339°)` is not `cos(-21°)`
    to the last bit; a millionth a tic grew into a wall bumped one frame apart.
  - **`monster_use`** (a trigger waking a monster) sets the enemy and has `FoundTarget` come 0.1 s on as its think,
    only for the player, visible and not notarget; the PSQL game set it running at once.
  - **The thinks** run in edict order, and each reads its `nextthink` when its turn comes (`SV_RunThink`): a grunt killed
    by an ogre's chainsaw earlier in the frame thought again.
  - **A body stays solid** until its death's frame that sets `SOLID_NOT` (`die_solid_frame`: `army_cdie3` and the
    like, `demon1_die6`, the dog at once), at its full height: the player strafing into a grunt it had just killed was
    held a frame longer.
  - **A trigger_once** keeps its edict 0.1 s after it fires, **an item taken** keeps its own (backpacks and keys go),
    **a zombie's gib that misses** stops and waits for its next touch, and **`ai_run`** keeps `show_hostile` a second
    on every frame.
  - **`ZombieFireGrenade`'s leftover vectors**: its origin uses `v_forward`, `v_right` and `v_up` before its own
    `makevectors`, the frame's last one: a running monster's `infront`, an ogre's grenade, a teleport's, the player's
    view. The PSQL game keeps that call's angles (`mv_set`) where QuakeC would make it.
  - **The physics edict by edict** (`SV_Physics`): each edict's fall, think, then toss or noclip move in edict order,
    so what one does is there for the next; the pushers in edict order too: a button that reaches its place uses a
    door before it in the next frame.
  - **A button** uses its targets when it arrives (`button_wait`, with the one who pressed it kept as `self.enemy`),
    not when pressed, and shows its pressed texture then; even one already in place moves for 0.1 s.
  - **`HuntTarget`** (a monster turning back to the player when the monster it fought dies) sets its think to th_run:
    run1 next, not the frame after the one it was in. **The scrag** picks its run (`WizardAttackFinished`) on
    `wiz_fast10`, from the globals as they are then, not a frame later when another scrag's `ai_run` has changed them.
  - **The clock of a touch**: `SV_Impact`, and `SV_TouchLinks` when it touches a trigger, set `time` to the frame's
    start, and the frame function that moved goes on with it: an ogre's meat spray after a chainsaw step that touched a
    corner is timed from there (`touch_clock`). A movetogoal touches once, where it ended (`SV_StepDirection` relinks
    after a step taken back too), only doors with a trigger field count, and a corner is a trigger.
  - **QuakeC's time everywhere a think is scheduled**: from the player's frame (a gib, a missile's life, `multi_wait`,
    `delayed_use`) `think_base()`, the frame's start, not its end; the player's weapon think runs at its own time
    (a nailgun's next shot, the axe's blow and the pain it gives); the player's `pain_finished` is on QuakeC's time
    wherever it is set and read (it had drowned the player a frame early).
  - **A leaping dog** keeps its speed after `Dog_JumpTouch` (it flies on till it lands), its touch counts from the
    frame's start, and **`dog_bite`** plays its sound first and charges (`ai_charge(10)`) before its reach.
  - **The zombie's run1** clears `inpain` however the run was entered (another monster's hit mid-pain sends it there).
  - **Lava balls** are triggers: what walks into one (a monster's step, the player) takes 20 and it is gone; and a
    monster whose walk step was hurt keeps the pain's frame, the rest of its frame function drawing on.
  - **A goal that goes**: a monster's `goalentity` is an edict, so when what it went for is removed (HuntTarget's
    enemy, a lava ball) it goes for whatever takes that edict next (`goal_id = -edict`).
  - **Deaths**: a player killed in water, slime or lava by a monster draws no water line (`ClientObituary` gives the
    monster's line first); one burnt in lava below -15 health draws none either ("burst into flames"); a body killed at
    exactly 0 health still feels the water's drag (`WaterMove` leaves only below 0); the biosuit keeps the air full
    every frame (`CheckPowerups`), to the frame it runs out in.
  - **No PSQL shortcut**: a monster chasing from far off and out of sight thought every 0.3 s with a triple stride;
    it thinks every 0.1 s as QuakeC's does.
  - **The pushers in the edict loop**: a door moves in its turn among the edicts, so one a monster opens in its think
    moves that frame if it comes after it (E1M8's floor that slides out from under an ogre); an idle pusher's ltime
    runs on after the loop, or at once when something sets it moving after its turn has passed. The level's second
    frame relinks each edict with its touches in its turn too (`force_retouch`), not all before the loop.
  - **A monster is not there to hurt before its first think** (`walkmonster_start_go` gives `takedamage`), which
    comes after the player's in the first frame: a shot then neither hits nor aims at it. Autoaim takes solid targets
    in edict order.
  - **A door's `lip` and `wait` of 0** mean 8 and 3 (`if (!self.lip)`), a map's explicit 0 too.
  - **Chthon** loops his missile frames once risen and after a shock (`boss_missile1` to 23, `boss_face` on each,
    which always draws; a lava ball on 9 and 20 from his side, `launch_spike`'s flying missile with the rocket's
    touch), and idles once the player is dead; the PSQL game had walked him between attacks.
  - **`army_fire`** faces the enemy again after `army_atk5` has (two turns that frame); a **drowned player** lets out
    twenty bubbles (the pak's `DeathSound`); a body with a water level of -1 is dragged (`!self.waterlevel`); an
    item met by a monster's step counts by its box 15 wider across, as `SV_LinkEdict` links it.
  - **Armed** (`ARMED=1` in the sweeps: impulse 9 at the start, a random weapon impulse with three new actions in
    ten): nails, grenades, rockets and the thunderbolt in play. It found: **impulse 9** is `CheatCommand`'s (every
    weapon and both keys, 100 shells, 200 nails, 100 rockets, 200 cells, the rocket launcher in hand; no health, no
    armour, no message); **a shootable secret door** opens through its pain (`fd_secret_use` as `th_pain`: its
    10000 health never runs out, so the PSQL game never opened it), and cannot be shot while it moves; **nails**
    leave from the origin 16 up and to the side (`W_FireSpikes`), not 8 forward as rockets do; **items** are placed
    by `PlaceItem`'s think 0.2 s in, in their turn, not as the level loads, so a rocket in the way then drops one out
    of the level; **the player's walk** touches triggers at each push (`SV_PushEntity`: the step up reaches a health
    pack the move ends below); **a body** keeps the player's box (`PlayerDie` sets no size); **a trigger** waiting
    out its `wait` is checked against QuakeC's time, not the frame's end; **ammo picked up** changes weapon only when
    the one in hand was the best (`ammo_touch`), not from the axe. Of 42 armed seeds over E1M1 and E1M3 to E1M8
    (1000 tics each), 37 hold to the end; the five that part do so on `ogre_smash12`. Swept again with new seeds
    (`WALKS`): seed 11 armed in god mode on all eight levels for 600 tics, seed 21 armed and mortal on E1M2 to E1M7
    for 1200: all hold but E1M8's, which parts on `ogre_smash12` at tic 323. The thunderbolt under water is compared too (the parity test fires it once in E1M1's pool, five cells):
    `W_FireLightning`'s `W_SetCurrentAmmo` puts the view weapon at rest before the blast, so its pain plays (`player_pain`
    returns early only while `weaponframe` is set), with `PainSound`'s random draw; the PSQL game had left frame 1.
  - **God mode** (`GOD=1` in the sweeps, `g` in `WALKS`: `host_cmd('god')` in both games), armed, 2000 tics: the
    player lives through the whole level, so the walks reach its far end. It found: the **thunderbolt** sets
    `attack_finished` in its think, and its **discharge** in water takes every cell (`35 * cells` of damage, then 0),
    before the punch; `W_FireLightning` starts the beam at the origin 16 up, and `LightningDamage` offsets its two side
    traces by its own vector; a **weapon's push** comes from the client's think, before the move; a
    **`trigger_monsterjump`** uses its `movedir`; the **Ring of Shadows** plays its idle sound 1 to 4 s apart
    (`CheckPowerups`, a random number each time); **keys and powerups** are taken away at a level change; **Chthon**
    has no `FL_MONSTER`; a **teleport** spawns `spawn_tdeath`'s edict (0.2 s) and sets `force_retouch` to 2, so the
    next frame relinks every edict with its touches; a **key door**'s trigger field is never made, unlocked or not;
    a **monster's death** fires its targets (`monster_death_use`) before `th_die`, and takes away `FL_FLY` and
    `FL_SWIM`; a **trigger_relay** stays after it fires (the PSQL game had removed it as a `trigger_once`); a
    **pickup of ammo** ends a nailgun's cycle (`W_SetCurrentAmmo`'s `player_run`); and the player's velocity is held to
    `sv_maxvelocity` (2000) at the end of `PlayerPreThink`. Of 28 seeds over E1M1 and E1M3 to E1M8 (2000 tics each,
    free edicts compared every tic), 23 hold to the end; the five that part do so on `ogre_smash12` (E1M3's 2 and 4,
    E1M6's 1, 3 and 4).
  - **Monsters fighting monsters** (`INFIGHTS=map:i:j` in the level parity test: the player in notarget, two monsters of
    two kinds near each other hurt once each way at tic 20, then left to fight; staged between tics, QuakeC's
    `T_Damage` runs at the next frame's start, which is what the PSQL game's clock reads there). Eleven pairs over
    E1M1 to E1M8 for 600 tics: nine hold to the end, one parts on `ogre_smash12` (nine more on E1M3, E1M7 and E1M8
    for 400 tics, every pair of kinds there with a clear line: seven hold, two part on it), and the shambler's showed its
    **flash**: `sham_magic3` spawns `s_light.mdl` as an edict of its own (the shambler's `owner`, `SUB_Remove` 0.7 s
    on) and `sham_magic6` removes it as it casts, so the edicts after it are numbered as QuakeC's only with it taken.
    The shambler's `owner` stays that edict's number after it is gone, and `SV_ClipToLinks` skips on owner both ways,
    so whatever takes the number next (a zombie's gib, here) passes through the shambler and it through that
    (`trace_move` keeps the number, negated in `linked_id`). An **attack check** needs its line to end on the enemy
    (`trace_ent != targ`: a line that meets nothing leaves the world there), so a zombie lying down, not solid, is never
    shot at; the PSQL game had counted a line that met nothing as clear. And `ed_free` of an edict whose removal was
    pending (`ed_free_later`) frees it now.
  Left: **`ogre_smash12`** calls `ai_charge()` with no argument, so its step is whatever the last call left in
  `OFS_PARM0`; the PSQL game cannot know it without QuakeC's globals (E1M2's seeds 2, 3, 4, 7, 8, 10 and 12,
  where the ogres smash often, E1M3's 9 and 12, E1M6's 8 and 12). Logged in QuakeC mode, it was 2, 3 or 5 in those
  runs: the first argument of whatever call ran last before the ogre's think, mostly another monster's step
  (`movetogoal(dist)` at the end of `ai_walk`), else an entity (an edict number in this VM). Mirroring it would mean
  following every call's first argument through the PSQL game's imitation of the frame, so it stays a known gap.

## Performance

- **The PSQL game's monsters**: an idle PSQL tic on E1M1 took 9.3 ms where the player's think, the pushers and the
  physics timed alone took 2.5: alone the clock does not move, so no monster thinks. With it moving, the 23 monsters'
  thinks (one each 0.1 s, about 11 a tic) are 8 ms, and the six patrolling ones' `move_to_goal` most of that, 1.8 ms
  a step (found with `MODE=psql npm run profile`, the profiler's new PSQL mode). Two walks down the world's tree went:
  `water_transition`, after every think, read the contents at the monster's origin by a walk (about 120 µs); an
  entity linked where it stands already has its origin's leaf (`link_ent`), so it is that leaf's contents now (18 µs).
  And `check_bottom`'s quick test walked the tree four times, once a corner; `corners_solid` walks it once for the four,
  each lookup moving on every corner at that node (the levels they share read once; 0.5 → 0.2 ms; a recursive version
  that split the corners was twice as slow as the four walks, PSQL calls being dear). The idle tic: 9.3 → 7.3 ms. The
  smoke test checks both shortcuts against `point_contents`. What a patrolling step costs now: the traces (2 or 3 at
  about 0.4 ms), `check_bottom`'s real check when the corners are not all over solid (five point traces), the relink.
- **The physics write only what changes, too**: of a deathmatch frame's 46 `ents` updates, 11 changed nothing (found with a trigger recording the columns each update changed): the client's angles and velocity set again unchanged while standing or not turning, the water level stored by `check_water` and then again by `qc_physics_client`, and `walk_move` clearing an on-ground flag that was already clear. Those are now conditional or gone (2 a frame left), and the frame went from 23.3 to 22.0 ms (four alternating rounds). The last unchanged global writes (34 a frame, all `OFS_RETURN` written by `qc_exec` after a think or touch it ran compiled) and the VM's depth are conditional as well, about 0.2 ms more. What remains are real changes: `flags` (`walk_move` clears the on-ground flag and `fly_move` sets it again, 6.7 a frame), gravity's `vz`, positions and frames.
- **QuakeC writes only what changes**: an `UPDATE` is mostly the new version of the row it writes (8 to 10 µs for a `qc_globals` or `qc_fields` row, 16 for a wide `ents` row, 25 for `qc_vm`'s), and half of a deathmatch frame's global writes, three fifths of its field writes and a sixth of its `ents` column writes stored the value already there. `qc_sg`, `qc_sgu`, `qc_sfq`, `qc_sf`'s columns and fields, the parameter setters and `qc_run_think` now write only a different value (`IS DISTINCT FROM`; a missing row is still inserted), as does the compiled code's own column store: global writes 226 → 145 a frame, field writes 44 → 17, `ents` 55 → 46, and the frame 24.6 → 23.2 ms (four alternating rounds of 300 frames each). Measured on the way: a call costs 2 µs, a read through `qc_fq` or `qc_g` 5 (the same subquery inline 3.5). Tried and left: the compiled code reading globals and fields by subqueries in place instead of through `qc_g` and `qc_fq` (about 300 reads a frame at 1.5 µs less each, which four alternating rounds could not tell from the noise: 23.1 against 23.0 ms), and a narrow table for `qc_vm`'s counters (its 15 updates a frame cost 15 µs against 8, 0.1 ms in all).
- **The compiled QuakeC reads its globals less**: a global read once stays read past a call that cannot write it (`QcJit.callWrites`: the globals each function may write, through its static calls, with the builtins' own) and through an `if`'s join when every way in had it; `self` was read again after every call and every join. A deathmatch frame with three bots reads globals 143 times instead of 263, which is about half a millisecond of the frame, inside its noise (23 to 25 ms); what the compiled player code spends now is mostly its field reads and writes (`qc_fq` 155 a frame, `qc_sg`/`qc_sgu` 120, `qc_f` 80, each a function call and a query of 3 to 10 µs).
- **The bots' sight tests** skip the trace when the target is outside the PVS of the bot's eye (`pvs_leafs`: none of the leaves `link_ent` listed for it is in the PVS; never in sight, so the result is the same, and the bot demo still replays bit for bit). A long sight line between players is a 1.2 ms trace; the bots' looks went from 2.4 to 0.5 ms a frame and their brains from 3.9 to 1.9 ms (inside the engine, with timing wrappers), which is about 0.5 ms of a 25 ms deathmatch frame on average, since a bot looks only every 0.3 s. Tried and left: walking `box_leafs` two levels a row as the traces do (the same leaves, but each extra branch of the recursive query is another join, so it was slightly slower). What a deathmatch frame with three bots spends now (wrapped, so inflated): the clients' physics 15 ms of which the QuakeC player code is 7 (its builtins only 1.5: the rest is the compiled code itself), `trace_move` 5.5 (19 a frame: the world walk about 250 µs each, the scan of the 32 solid entities 40), `walk_move` 3.6, `link_ent` 2.
- **firebird-wasm 0.7** (from 0.3), and the page on its build without threads: a call costs less (a trivial query 45 → 17 µs from Node; kept prepared statements, column shapes sent once, values written without `snprintf`), DDL is quicker (the schema built in 2.3 s against 3.2 to 4.9, all of `progs.dat` compiled in 11.5 s against 15), and the page needs no cross-origin isolation, so the first visit no longer reloads; in Chromium it plays 0.7 to 0.9 s sooner (the database open from the image 344 ms against 735, the start map loaded in 0.96 s against 1.34). The game's own work is unchanged: a PSQL tic, the frame queries and a QuakeC deathmatch frame with three bots take the same in either build and in 0.3, since they are spent inside the engine running PSQL. Left off: `sharedReads` (a QuakeC frame got slower, 18 → 21 ms, its `SELECT`s from procedures that write being run twice). Measuring it found two page bugs the Node tests could not see, fixed first: the page stopped at start-up since the per-liquid alpha commands (a `const` used before its line), and QuakeC mode failed to spawn on the schema image (the compiler's first rewrite of the dispatchers, before any QuakeC had run).
- **The world's traces** are twice as fast: `rhc` loops through the nodes a segment does not cross and through the far side of a split (only the near side is a call), each `hulls` row carries its children's planes so a lookup descends two levels, and the lookups are `FOR SELECT`s (no check for a second row). E1M1's hull‑0 trace went from 560 to 220 µs, the player hull's from 240 to 120, a point's contents and leaf from 220 to 175 µs the pair (E1M3: 900 → 320, 280 → 130, 370 → 270), and a QuakeC deathmatch frame with three bots from 26 to 20 ms (median of 300). The traces' results are unchanged to the millionth. Next in a trace: the scan of `ents` for brush models and boxes, about 50 µs.
- **QuakeC mode with bots** (a deathmatch, three PSQL bots and the player, measured inside the engine with timing wrappers): a server frame went from 30.6 to 25.8 ms. `link_ent` skips the BSP walk when the origin, box and touch margin are those it last linked (`ents.lk_*`), and `nav_mark` skips a client that has not moved 4 units since its last mark (the four clients' marks 2.3 → 0.16 ms when idle). What is left of a frame: `walk_move` 5.4 ms, `PlayerPostThink` 4.1, the bots' brains 4.0, `PlayerPreThink` 3.1, the bots' client thinks 2.8, `link_ent` 1.8 (the moving clients), `check_water` 0.9. A trace costs about 250 µs for a box over 20 units, of which the world hull's walk is 190; `point_contents` and `point_leaf` about 90 each. The world BSP walk is the next target.
- A tic is 5 to 12 ms and a frame's queries about 4 ms (`frame_faces_fast` 2.4 in a leaf seen before, 16 on a leaf's first visit; `frame_ents` 1, the light styles and the events under 1), and the painter 2 to 7 ms with the surface cache warm (`npm run bench:paint`), up to 15 ms when a scene's surfaces are all built afresh. ~~The frame queries were 7 to 15 ms~~ done: `leaf_faces` and `vis_faces` carry each face's plane and sphere, so the culling scans them without a join to `faces` per candidate (the fast query 5.0 → 2.4 ms, the slow mode 28 → 24), and `vis_faces` is rebuilt only when the view leaf changed or a brush entity moved, appeared, went or changed model (`vis_ents` remembers them; the check is a few probes where the rebuild was 0.8 ms a frame; the smoke test watches a door move and go).
- ~~`mark_faces` on a leaf change is 15 ms~~ done: a view leaf's world faces are marked once into `leaf_faces` (keyed by leaf) and read from there by the frame queries, so returning to a leaf costs nothing (`npm run bench`: a frame in a leaf seen before 5 ms, against about 21 when it was marked again; the first visit 16 ms; the same leaf 5 ms, from 6). The cache grows with the leaves visited (a few hundred rows each) and is emptied with the map.
- `frame_faces` (the slow mode) remains four times the fast mode; it exists to prove the projection in SQL and for `--compare`.
- ~~The loaders~~ done: the `LOAD_<table>` procedures read fixed-width fields (each chunk starts with its columns' widths, a string carries its length) instead of searching for `|` with `POSITION`, which was most of their cost: E1M1 loads in 1.2 s instead of 2, E1M3 1.3 s instead of 2.2, LibreQuake's lq_e0m2 1.8 s instead of 3.5, progs.dat 0.65 s instead of 1.2, the rows identical (`npm run bench` prints the load). What is left is the `CAST` of each number (about 1.3 µs, the same for an integer as a double) and the `INSERT`; binary parameters, if the engine ever binds them, would remove the first.

## Tooling and tests

- ~~**Nothing opened the page**~~ done (`npm run test:page`, in the build job before the deploy): every test ran the SQL under Node, so the page stopping at start-up (a `const` used above its line) and QuakeC failing to spawn on the schema image both went out with CI green. The test serves `dist/` without COOP/COEP, opens it in headless Chromium and waits for tics in the PSQL game and in a QuakeC deathmatch with three bots, failing on any page error; put back, each of the two bugs fails it.
- ~~**CI takes about three minutes**~~ (it had grown to eight in one job) done: the tests run as a matrix of five groups side by side after one job caches the paks, and the site is built when they all pass.
- ~~**Flakiness**~~ done: every scene test loads its levels with `seed: 1` (only the demo test records from a random seed, on purpose), so random first thinks and AI choices are the same every run; the last flake (the QuakeC dog's `movetogoal` detours in `test:qcai`, which failed once in CI) is gone with it. Event expiry (look each tic) is still the tests' own care.
- ~~`bench.mjs` should also time the painter~~ done: `scripts/paint-bench.mjs` (`npm run bench:paint`) paints four scenes at both resolutions, warm and cold.
- The screenshots page has every level of episodes 1 and 2, the first three of episode 3, and (from where the player starts) every LibreQuake lite level; E3M4 to E3M7 and episode 4 are not pictured (they need the registered pak).
- ~~A **LibreQuake scene test**~~ done: `npm run test:lq` (every level, and lq_e0m7's boss trap).

## Code and repository hygiene

- ~~`sql/game.sql` is 1600 lines~~ done: it is six files, run in the order they were cut from it (`SQL_FILES`), so the statements are the same: `game.sql` (the stubs, utilities and entity helpers, 270 lines), `movers.sql`, `triggers.sql`, `items.sql`, `combat.sql` and `spawn.sql` (170 to 400 lines each).
- Line endings: the working copy is CRLF under `core.autocrlf=true`, the repository LF; an earlier cp1252 round trip doubled lines and broke UTF-8 in three files, since repaired. Keep sources UTF-8 and let git normalise.
- ~~The monster `CASE` branches in `monsters.sql` could move into `monster_types` columns~~ done: the melee and missile start sounds, the leap's landing sound, damage, upward speed and shortest range, the gib sound, the nightmare-only missile frames and the frames never shown are columns (`src/gamedata.js`), and the zombie always gibs by a `gib_health` of 1. The branches left are behaviour (the zombie's pain, the spawn's explosion, Chthon, Shub-Niggurath). Found on the way: a comment had swallowed the shambler's `attack_chance: 0.4, pain_chance: 0.5`, so it attacked and flinched at the defaults (0.3, 1).
- ~~The page's SQL console has no history or completion~~ done: ↑ and ↓ walk the last hundred statements run (kept in `localStorage`; from the first or last line of the text, or Alt+↑/↓), and Tab completes the word before the caret from the tables, columns, procedures and functions (`RDB$RELATIONS`, `RDB$RELATION_FIELDS`, `RDB$PROCEDURES`, `RDB$FUNCTIONS`, read once) and the keywords, cycling the matches and listing them in the output.
