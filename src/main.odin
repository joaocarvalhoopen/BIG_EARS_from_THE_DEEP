package main

// ============================================================================
//  BIG EARS FROM THE DEEP — modern nuclear submarine simulation
//  Headphone first naval warfare: passive/active sonar, ESM, sonobuoys,
//  ASW helicopters, whales, torpedoes, air-to-ship and air-to-air missiles.
//  Odin + raylib ( graphics ) + miniaudio ( procedural audio ).
//
//  Headless test mode:  SUB_HEADLESS=1 ./submarine_game
//  runs the simulation logic without a window / audio device to smoke-test
//  for crashes and prints periodic diagnostics.
// ============================================================================

import rl "vendor:raylib"
import "core:math/rand"
import "core:math"
import "core:os"
import "core:fmt"

main :: proc() {
	// ---- headless self-test (no window / audio) -------------------------
	envbuf: [256]u8
	if os.get_env_buf(envbuf[:], "SUB_HEADLESS") == "1" {
		run_headless()
		return
	}

	rand.reset_u64(u64(rl.GetTime() * 1000.0))

	// normal, resizable desktop window
	rl.SetConfigFlags({rl.ConfigFlag.WINDOW_RESIZABLE})
rl.InitWindow(1366, 768, "Big Ears from the Deep — Nuclear Submarine Simulator")
	rl.SetExitKey(rl.KeyboardKey.KEY_NULL)
	defer rl.CloseWindow()
	rl.SetTargetFPS(60)
	rl.SetWindowMinSize(800, 600)

	audio_init()
	if !audio_init_ok {
		dtxt("Audio device unavailable — running silent.", 200, 200, 20, rl.RED)
	}
	render_init()

	world_init()
	tutorial_active = false

	for !rl.WindowShouldClose() {
		dt := rl.GetFrameTime()
		if dt > 0.1 { dt = 0.1 } // clamp huge frames (alt-tab)

		// ---- intro animation (before the tutorial) ----
		if intro_active {
			intro_time += dt
			if rl.IsKeyPressed(rl.KeyboardKey.SPACE) || rl.IsKeyPressed(rl.KeyboardKey.ENTER) || rl.IsKeyPressed(rl.KeyboardKey.ESCAPE) {
				intro_end()
			}
			draw_intro()
			if intro_time >= INTRO_DURATION { intro_end() }
			continue
		}

		handle_input()

		if !tutorial_active {
			if game_state == .Playing {
				sim_dt := dt * cmd.time_compression
				steps := i32(math.ceil(f64(sim_dt) / 0.05))
				if steps < 1 { steps = 1 }
				if steps > 40 { steps = 40 }
				sub := sim_dt / f32(steps)
				for _ in 0..<steps {
					sim_update(sub)
				}
			}
			sensor_update(dt)
		}

		render()
	}

	if game_loaded { rl.UnloadFont(game_font) }
	audio_shutdown()
}

run_headless :: proc() {
	world_init()
	fmt.println("Headless sim starting...")

	ping_timer := f32(0.0)
	fire_timer := f32(0.0)
	total := f32(0.0)
	steps := 0
	for total < 300.0 { // ~5 minutes of game time
		dt := f32(1.0 / 60.0 * 4.0) // 4x time compression per step

		// drive the player toward the nearest enemy and engage
		if p := player(); p != nil {
			best := i32(-1)
			bestr := f32(1e9)
			for i in 0..<MAX_TRACKS {
				t := &tracks[i]
				if !t.active { continue }
				o := entity_by_id(t.id)
				if o == nil || o.team != .Enemy { continue }
				r := vdist(p.pos, o.pos)
				if r < bestr { bestr = r; best = t.id }
			}
			if best != -1 {
				o := entity_by_id(best)
				b := bearing_to(p.pos, o.pos)
				e := angle_diff(b, p.heading)
				if e > 0.05 { cmd.rudder = 1 }
				else if e < -0.05 { cmd.rudder = -1 }
				else { cmd.rudder = 0 }
				cmd.throttle = 0.85
				cmd.target_depth = PERISCOPE_DEPTH
			}
		}

		sim_update(dt)
		sensor_update(dt)
		total += dt
		steps += 1

		ping_timer -= dt
		if ping_timer <= 0 {
			ping_requested = true // also drives an active-sonar cycle
			ping_timer = 25.0
		}

		fire_timer -= dt
		if fire_timer <= 0 {
			player_fire_torpedo()
			fire_timer = 10.0
		}

		if steps % 1200 == 0 {
			active := 0
			for e in entities { if e.active { active += 1 } }
			nc := 0
			for c in frame_contacts { if c.voice_kind != .None { nc += 1 } }
			nt := 0
			for t in tracks { if t.active { nt += 1 } }
			fmt.printf("t=%6.0fs entities=%d contacts=%d tracks=%d kills=%d score=%d state=%v\n",
				f64(total), active, nc, nt, kills, score, game_state)
		}
	}

	active := 0
	for e in entities { if e.active { active += 1 } }
	fmt.printf("Headless complete: steps=%d game_time=%.0fs entities=%d kills=%d score=%d state=%v\n",
		steps, f64(total), active, kills, score, game_state)
}
