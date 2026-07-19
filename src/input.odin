package main

// ============================================================================
//  Input & control scheme
// ============================================================================

import rl "vendor:raylib"
import "core:math"

show_help:  bool  = false
cam_follow: bool  = true
mouse_prev: rl.Vector2
drag_pan_enabled: bool = true

handle_input :: proc() {
	// ---- F10: exit the program ----
	if rl.IsKeyPressed(rl.KeyboardKey.F10) { rl.CloseWindow(); return }

	// ---- tutorial takes precedence (SPACE/ENTER advance, ESC skips) ----
	if tutorial_active {
		if rl.IsKeyPressed(rl.KeyboardKey.SPACE) || rl.IsKeyPressed(rl.KeyboardKey.ENTER) { tutorial_advance() }
		if rl.IsKeyPressed(rl.KeyboardKey.ESCAPE) { tutorial_end() }
		return
	}

	// ---- restart after win / loss ----
	if game_state == .Won || game_state == .Lost {
		if rl.IsKeyPressed(rl.KeyboardKey.R) { world_init(); game_state = .Playing; cam_follow = true }
		return
	}

	// ---- F1 help; ESC only closes help / tutorial (never pauses or ends) ----
	if rl.IsKeyPressed(rl.KeyboardKey.F1) { show_help = !show_help }
	if rl.IsKeyPressed(rl.KeyboardKey.ESCAPE) {
		if show_help { show_help = false }
		return
	}
	if game_state == .Paused { return }

	p := player()

	// ---- throttle (W/S) — tap to change the ordered speed; it then HOLDS (no need to keep the key down) ----
	if rl.IsKeyPressed(rl.KeyboardKey.W) { cmd.throttle = clamp(cmd.throttle + 0.1, -0.3, 1.0) }
	if rl.IsKeyPressed(rl.KeyboardKey.S) { cmd.throttle = clamp(cmd.throttle - 0.1, -0.3, 1.0) }

	// ---- rudder (A/D) — turns the boat (works even at low speed now) ----
	if rl.IsKeyDown(rl.KeyboardKey.A) { cmd.rudder = approach(cmd.rudder, -1.0, 0.06) }
	else if rl.IsKeyDown(rl.KeyboardKey.D) { cmd.rudder = approach(cmd.rudder, 1.0, 0.06) }
	else { cmd.rudder = approach(cmd.rudder, 0.0, 0.06) }

	// ---- steer the passive sonar "ear" (Q/E) ----
	if rl.IsKeyDown(rl.KeyboardKey.Q) { cmd.sonar_bearing = angle_norm(cmd.sonar_bearing - SONAR_STEER_RATE / 60.0) }
	if rl.IsKeyDown(rl.KeyboardKey.E) { cmd.sonar_bearing = angle_norm(cmd.sonar_bearing + SONAR_STEER_RATE / 60.0) }

	// ---- depth (R rise / F deepen / Z periscope / C crash dive / X surface) — tap to set & hold ----
	if rl.IsKeyPressed(rl.KeyboardKey.R) { cmd.target_depth = clamp(cmd.target_depth - 12.0, 0.0, MAX_DEPTH) }
	if rl.IsKeyPressed(rl.KeyboardKey.F) { cmd.target_depth = clamp(cmd.target_depth + 12.0, 0.0, MAX_DEPTH) }
	if rl.IsKeyPressed(rl.KeyboardKey.Z) { cmd.target_depth = PERISCOPE_DEPTH }
	if rl.IsKeyPressed(rl.KeyboardKey.C) { cmd.target_depth = CRASH_DIVE_DEPTH }
	if rl.IsKeyPressed(rl.KeyboardKey.X) { cmd.target_depth = 0.0 }

	// ---- sensors / weapons ----
	if rl.IsKeyPressed(rl.KeyboardKey.P) { ping_requested = true }
	if rl.IsKeyPressed(rl.KeyboardKey.SPACE) { player_fire() }
	if rl.IsKeyPressed(rl.KeyboardKey.B) { player_deploy_buoy() }
	if rl.IsKeyPressed(rl.KeyboardKey.N) { player_deploy_noisemaker() }
	if rl.IsKeyPressed(rl.KeyboardKey.TAB) { cycle_target() }

	// ---- towed hydrophone array (H) — extend / collect ----
	if rl.IsKeyPressed(rl.KeyboardKey.H) {
		cmd.towed_array = !cmd.towed_array
		add_message(msg("Towed hydrophone array: ", cmd.towed_array ? "STREAMED" : "STOWED"), .Info)
	}

	// weapon select
	if rl.IsKeyPressed(rl.KeyboardKey.ONE)   { cmd.weapon = 0 }
	if rl.IsKeyPressed(rl.KeyboardKey.TWO)   { cmd.weapon = 1 }
	if rl.IsKeyPressed(rl.KeyboardKey.THREE) { cmd.weapon = 2 }
	if rl.IsKeyPressed(rl.KeyboardKey.FOUR)  { cmd.weapon = 3 }
	if rl.IsKeyPressed(rl.KeyboardKey.FIVE)  { cmd.weapon = 4 }

	// time compression
	if rl.IsKeyPressed(rl.KeyboardKey.T) { cycle_time() }

	// recenter camera on player
	if rl.IsKeyPressed(rl.KeyboardKey.G) { cam_follow = true }

	// ---- mouse: left click selects a target (map / scope / right-hand list) ----
	drag_pan_enabled = true
	if rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
		mx := i32(rl.GetMouseX()); my := i32(rl.GetMouseY())
		id := pick_contact(mx, my)
		if id != -1 { cmd.selected_target = id; drag_pan_enabled = false }
	}

	// ---- camera: arrows pan, [ ] zoom, mouse wheel zoom, drag pan ----
	step := 60.0 / cam_zoom
	if rl.IsKeyDown(rl.KeyboardKey.UP)    { cam_pos.y += step; cam_follow = false }
	if rl.IsKeyDown(rl.KeyboardKey.DOWN)  { cam_pos.y -= step; cam_follow = false }
	if rl.IsKeyDown(rl.KeyboardKey.LEFT)  { cam_pos.x -= step; cam_follow = false }
	if rl.IsKeyDown(rl.KeyboardKey.RIGHT) { cam_pos.x += step; cam_follow = false }

	wheel := rl.GetMouseWheelMove()
	if wheel != 0 { cam_zoom = clamp(cam_zoom * f32(math.exp(f64(wheel * 0.12))), 0.004, 0.25); cam_follow = false }

	if rl.IsKeyDown(rl.KeyboardKey.MINUS) { cam_zoom = clamp(cam_zoom * 0.98, 0.004, 0.25); cam_follow = false }
	if rl.IsKeyDown(rl.KeyboardKey.EQUAL) { cam_zoom = clamp(cam_zoom * 1.02, 0.004, 0.25); cam_follow = false }

	if drag_pan_enabled && rl.IsMouseButtonDown(rl.MouseButton.LEFT) {
		mp := rl.GetMousePosition()
		dx := mp.x - mouse_prev.x
		dy := mp.y - mouse_prev.y
		cam_pos.x -= dx / cam_zoom
		cam_pos.y += dy / cam_zoom
		cam_follow = false
	}
	mouse_prev = rl.GetMousePosition()

	if cam_follow && p != nil { cam_pos = p.pos }
}

cycle_target :: proc() {
	ids: [MAX_TRACKS]i32
	n := 0
	for i in 0..<MAX_TRACKS {
		t := &tracks[i]
		if t.active {
			if o := entity_by_id(t.id); o != nil && o.team == .Enemy {
				ids[n] = t.id
				n += 1
			}
		}
	}
	if n == 0 { cmd.selected_target = -1; return }
	idx := 0
	for i in 0..<n { if ids[i] == cmd.selected_target { idx = i } }
	cmd.selected_target = ids[(idx + 1) % n]
	if o := entity_by_id(cmd.selected_target); o != nil {
		add_message(msg("Target: ", classify(o, true)), .Info)
	}
}

cycle_time :: proc() {
	seq := [4]f32{1, 2, 4, 8}
	for i in 0..<4 {
		if cmd.time_compression == seq[i] {
			cmd.time_compression = seq[(i + 1) % 4]
			break
		}
	}
}
