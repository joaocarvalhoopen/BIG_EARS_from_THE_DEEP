package main

// ============================================================================
//  Rendering (raylib): ocean map, entities, sonar PPI scope, HUD, overlays
// ============================================================================

import rl "vendor:raylib"
import "core:c"
import "core:math"

screen_w, screen_h: c.int

OCEAN   := rl.Color{ 6, 18, 34, 255 }
OCEAN2  := rl.Color{ 10, 28, 48, 255 }
GRID    := rl.Color{ 28, 52, 74, 130 }
RING    := rl.Color{ 40, 70, 95, 160 }

game_font:   rl.Font
game_loaded: bool
FONT_SCALE : f32 = 2.6

dtxt :: proc(text: cstring, x, y: c.int, size: i32, color: rl.Color) {
	rl.DrawTextEx(game_font, text, rl.Vector2{f32(x), f32(y)}, f32(size) * FONT_SCALE, 1.0, color)
}

dtxt_c :: proc(text: cstring, cx, y: c.int, size: i32, color: rl.Color) {
	sz := f32(size) * FONT_SCALE
	w := rl.MeasureTextEx(game_font, text, sz, 1.0).x
	rl.DrawTextEx(game_font, text, rl.Vector2{f32(cx) - w * 0.5, f32(y)}, sz, 1.0, color)
}

ci :: proc(x: f32) -> c.int { return c.int(x) }

w2s :: proc(w: Vec2) -> rl.Vector2 {
	return rl.Vector2{ f32(screen_w)/2 + (w.x - cam_pos.x)*cam_zoom, f32(screen_h)/2 - (w.y - cam_pos.y)*cam_zoom }
}

tracked :: proc(id: i32) -> bool {
	for i in 0..<MAX_TRACKS {
		if tracks[i].active && tracks[i].id == id { return true }
	}
	return false
}

draw_headed_tri :: proc(center: rl.Vector2, heading: f32, size: f32, col: rl.Color) {
	fx := f32(math.sin(f64(heading))) * size
	fy := -f32(math.cos(f64(heading))) * size
	ca := f32(math.cos(f32(2.4))); sa := f32(math.sin(f32(2.4)))
	lx := fx*ca - fy*sa; ly := fx*sa + fy*ca
	rx := fx*ca + fy*sa; ry := -fx*sa + fy*ca
	p1 := rl.Vector2{ center.x + fx, center.y + fy }
	p2 := rl.Vector2{ center.x + lx, center.y + ly }
	p3 := rl.Vector2{ center.x + rx, center.y + ry }
	rl.DrawTriangle(p1, p2, p3, col)
}

draw_ocean :: proc() {
	rl.DrawRectangle(0, 0, screen_w, screen_h, OCEAN)
	// subtle vignette band
	rl.DrawRectangle(0, 0, screen_w, 6, OCEAN2)
}

draw_grid :: proc() {
	g := f32(10000.0) // 10 km grid
	left := cam_pos.x - (f32(screen_w)/2)/cam_zoom
	right := cam_pos.x + (f32(screen_w)/2)/cam_zoom
	bottom := cam_pos.y - (f32(screen_h)/2)/cam_zoom
	top := cam_pos.y + (f32(screen_h)/2)/cam_zoom
	x0 := f32(math.floor(f64(left/g)) * f64(g))
	for x := x0; x <= right; x += g {
		s := w2s(Vec2{x, 0})
		rl.DrawLine(ci(s.x), 0, ci(s.x), screen_h, GRID)
	}
	y0 := f32(math.floor(f64(bottom/g)) * f64(g))
	for y := y0; y <= top; y += g {
		s := w2s(Vec2{0, y})
		rl.DrawLine(0, ci(s.y), screen_w, ci(s.y), GRID)
	}
	// world border
	bl := w2s(Vec2{WORLD_MIN, WORLD_MIN})
	tr := w2s(Vec2{WORLD_MAX, WORLD_MAX})
	rl.DrawRectangleLines(ci(bl.x), ci(tr.y), ci(tr.x-bl.x), ci(bl.y-tr.y), RING)
}

draw_range_rings :: proc() {
	p := player()
	if p == nil { return }
	c := w2s(p.pos)
	rings := [3]f32{5, 10, 20}
	for i in 0..<3 {
		km := rings[i]
		r := km * 1000.0 * cam_zoom
		rl.DrawCircleLines(ci(c.x), ci(c.y), r, RING)
		}
}

draw_helo_glyph :: proc(x, y: f32, col: rl.Color) {
	r := f32(7)
	rl.DrawCircleLines(ci(x), ci(y), r, col)            // rotor disc (top-down)
	rl.DrawLine(ci(x - r), ci(y), ci(x + r), ci(y), col) // rotor blade
	rl.DrawLine(ci(x), ci(y - r), ci(x), ci(y + r), col) // rotor blade
	rl.DrawCircle(ci(x), ci(y), f32(2), col)              // fuselage
}

draw_world_entities :: proc() {
	p := player()
	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if !e.active { continue }
		draw_it := e.team == .Player || tracked(e.id)
		if !draw_it { continue }
		s := w2s(e.pos)
		switch e.kind {
		case .PlayerSub:
			// directional sonar ear (3-line cone) around the boat
			ear_len := f32(7000.0)
			ce := w2s(vadd(e.pos, vscale(heading_dir(cmd.sonar_bearing), ear_len)))
			cl := w2s(vadd(e.pos, vscale(heading_dir(cmd.sonar_bearing - SONAR_CONE_HALF), ear_len)))
			cr := w2s(vadd(e.pos, vscale(heading_dir(cmd.sonar_bearing + SONAR_CONE_HALF), ear_len)))
			rl.DrawTriangle([2]f32{cl.x, cl.y}, [2]f32{cr.x, cr.y}, [2]f32{s.x, s.y}, rl.Color{230, 220, 60, 30})
			rl.DrawLine(ci(s.x), ci(s.y), ci(ce.x), ci(ce.y), rl.Color{230, 220, 60, 220})
			rl.DrawLine(ci(s.x), ci(s.y), ci(cl.x), ci(cl.y), rl.Color{230, 220, 60, 150})
			rl.DrawLine(ci(s.x), ci(s.y), ci(cr.x), ci(cr.y), rl.Color{230, 220, 60, 150})
			dir := heading_dir(e.heading)
			eh := w2s(vadd(e.pos, vscale(dir, 60.0)))
			rl.DrawLine(ci(s.x), ci(s.y), ci(eh.x), ci(eh.y), rl.GREEN)
			draw_headed_tri(s, e.heading, 11, rl.GREEN)
			rl.DrawCircle(ci(s.x), ci(s.y), 4, rl.GREEN)
			rl.DrawCircleLines(ci(s.x), ci(s.y), 16, rl.Color{0, 180, 0, 120})
			if cmd.towed_array {
				tdir := heading_dir(e.heading + PI)
				tw := w2s(vadd(e.pos, vscale(tdir, TOWED_VIS_LEN)))
				rl.DrawLine(ci(s.x), ci(s.y), ci(tw.x), ci(tw.y), rl.Color{220, 200, 40, 200})
				for k in 1..=6 {
					dp := w2s(vadd(e.pos, vscale(tdir, TOWED_VIS_LEN * f32(k) / 6.0)))
					rl.DrawCircle(ci(dp.x), ci(dp.y), 3, rl.YELLOW)
				}
			}
		case .EnemyShip:
			w := f32(14.0); h := f32(7.0)
			rl.DrawRectangle(ci(s.x - w/2), ci(s.y - h/2), ci(w), ci(h), rl.RED)
			rl.DrawLine(ci(s.x), ci(s.y - 12), ci(s.x), ci(s.y + 12), rl.RED)
		case .EnemySub:
			rl.DrawCircle(ci(s.x), ci(s.y), 6, rl.ORANGE)
			rl.DrawLine(ci(s.x - 8), ci(s.y), ci(s.x + 8), ci(s.y), rl.ORANGE)
			rl.DrawLine(ci(s.x), ci(s.y - 8), ci(s.x), ci(s.y + 8), rl.ORANGE)
		case .Helo:
			draw_helo_glyph(s.x, s.y, rl.MAROON)
			rl.DrawText("H", ci(s.x)+9, ci(s.y)-6, 12, rl.MAROON)
		case .FriendlyAircraft:
			draw_headed_tri(s, e.heading, 9, rl.SKYBLUE)
		case .Whale:
			rl.DrawCircle(ci(s.x), ci(s.y), 5, rl.BLUE)
			rl.DrawCircleLines(ci(s.x), ci(s.y), 9, rl.Color{0, 120, 220, 140})
		case .SonarBuoy:
			rl.DrawCircle(ci(s.x), ci(s.y), 5, rl.YELLOW)
			rl.DrawCircleLines(ci(s.x), ci(s.y), 11, rl.Color{220, 200, 0, 140})
			rl.DrawLine(ci(s.x), ci(s.y)-11, ci(s.x), ci(s.y)-19, rl.YELLOW)
			rl.DrawText("B", ci(s.x)+7, ci(s.y)-7, 12, rl.YELLOW)
		case .Torpedo:
			col := rl.GREEN if e.team == .Player else rl.RED
			vdir := heading_dir(e.heading)
			vend := w2s(vadd(e.pos, vscale(vdir, 90.0)))
			rl.DrawLine(ci(s.x), ci(s.y), ci(vend.x), ci(vend.y), col)
			draw_headed_tri(s, e.heading, 10, col)
			rl.DrawText("T", ci(s.x)+9, ci(s.y)-9, 12, col)
		case .AirToShipMissile, .AirToAirMissile, .SubToShipMissile, .SubToAirMissile:
			col := rl.RED if e.team == .Enemy else rl.GREEN
			vdir := heading_dir(e.heading)
			vend := w2s(vadd(e.pos, vscale(vdir, 90.0)))
			rl.DrawLine(ci(s.x), ci(s.y), ci(vend.x), ci(vend.y), col)
			draw_headed_tri(s, e.heading, 10, col)
			rl.DrawText("M", ci(s.x)+9, ci(s.y)-9, 12, col)
		case .Noisemaker:
			rl.DrawCircle(ci(s.x), ci(s.y), 4, rl.LIGHTGRAY)
		}
		// selected target highlight
		if e.id == cmd.selected_target {
			rl.DrawCircleLines(ci(s.x), ci(s.y), 20, rl.YELLOW)
		}
		// contact read-out: bearing (relative) + distance from own ship
		if e.team == .Enemy && tracked(e.id) && p != nil {
			rb := deg(angle_norm(bearing_to(p.pos, e.pos) - p.heading))
			rg := vdist(p.pos, e.pos) / 1000.0
			rl.DrawText(rl.TextFormat("%03.0f  %4.0fkm", rb, rg), ci(s.x)+10, ci(s.y)+8, 11, rl.Color{200, 200, 200, 230})
		}
	}
}

// ---- sonar PPI scope (relative bearing, ahead = up) -----------------------
draw_scope :: proc() {
	SCOPE_R := f32(125.0)
	cx := f32(screen_w) - 165.0
	cy := f32(screen_h)/2 - 40.0
	SCOPE_RANGE := f32(40000.0)

	rl.DrawCircle(ci(cx), ci(cy), SCOPE_R + 8, rl.Color{0, 0, 0, 180})
	rl.DrawCircleLines(ci(cx), ci(cy), SCOPE_R, rl.Color{0, 200, 120, 200})
	rings4 := [4]f32{10, 20, 30, 40}
	for i in 0..<4 {
		km := rings4[i]
		r := (km * 1000.0 / SCOPE_RANGE) * SCOPE_R
		rl.DrawCircleLines(ci(cx), ci(cy), r, rl.Color{0, 140, 90, 120})
		}
	// cross + labels (relative)
	rl.DrawLine(ci(cx), ci(cy - SCOPE_R), ci(cx), ci(cy + SCOPE_R), rl.Color{0, 140, 90, 90})
	rl.DrawLine(ci(cx - SCOPE_R), ci(cy), ci(cx + SCOPE_R), ci(cy), rl.Color{0, 140, 90, 90})
	dtxt("FWD", ci(cx - 12), ci(cy - SCOPE_R - 14), 14, rl.Color{0, 220, 140, 255})
	dtxt("STBD", ci(cx + SCOPE_R - 4), ci(cy - 8), 12, rl.Color{0, 220, 140, 255})
	dtxt("PORT", ci(cx - SCOPE_R - 28), ci(cy - 8), 12, rl.Color{0, 220, 140, 255})
	// directional sonar ear (3-line cone) — where the "ear" points
	if pp := player(); pp != nil {
		sb := angle_norm(cmd.sonar_bearing - pp.heading)
		R := SCOPE_R * 0.82
		ce := Vec2{ cx + f32(math.sin(f64(sb))) * R, cy - f32(math.cos(f64(sb))) * R }
		cl := Vec2{ cx + f32(math.sin(f64(sb - SONAR_CONE_HALF))) * R, cy - f32(math.cos(f64(sb - SONAR_CONE_HALF))) * R }
		cr := Vec2{ cx + f32(math.sin(f64(sb + SONAR_CONE_HALF))) * R, cy - f32(math.cos(f64(sb + SONAR_CONE_HALF))) * R }
		rl.DrawTriangle([2]f32{cl.x, cl.y}, [2]f32{cr.x, cr.y}, [2]f32{cx, cy}, rl.Color{230, 220, 60, 30})
		rl.DrawLine(ci(cx), ci(cy), ci(ce.x), ci(ce.y), rl.Color{230, 220, 60, 220})
		rl.DrawLine(ci(cx), ci(cy), ci(cl.x), ci(cl.y), rl.Color{230, 220, 60, 150})
		rl.DrawLine(ci(cx), ci(cy), ci(cr.x), ci(cr.y), rl.Color{230, 220, 60, 150})
	}

	// contacts
	for i in 0..<MAX_TRACKS {
		t := &tracks[i]
		if !t.active { continue }
			rad := SCOPE_R * 0.92
			if t.has_range { rad = clamp(t.range / SCOPE_RANGE, 0.02, 1.0) * SCOPE_R }
			b := t.rel_bearing
			px := cx + f32(math.sin(f64(b))) * rad
			py := cy - f32(math.cos(f64(b))) * rad
			col := rl.RED
			o := entity_by_id(t.id)
			if t.threat { col = rl.Color{255, 80, 80, 255} }
			else if o != nil && o.team == .Friendly { col = rl.SKYBLUE }
			rl.DrawLine(ci(cx), ci(cy), ci(px), ci(py), rl.Color{col.r, col.g, col.b, 70})
			if o != nil && o.kind == .Helo {
				draw_helo_glyph(px, py, col)
				rl.DrawText("H", ci(px)+9, ci(py)-6, 12, col)
			} else {
				rl.DrawCircle(ci(px), ci(py), 4, col)
			}
	}
	// player marker (up)
	draw_headed_tri(rl.Vector2{ cx, cy}, 0.0, 8, rl.GREEN)
	dtxt("SONAR (relative bearing)", ci(cx - 90), ci(cy + SCOPE_R + 14), 13, rl.Color{0, 220, 140, 255})
}

// ---- HUD ------------------------------------------------------------------
msg_color :: proc(k: MessageKind) -> rl.Color {
	switch k {
	case .Warn:   return rl.ORANGE
	case .Danger: return rl.RED
	case .Good:   return rl.GREEN
	case .Info:   return rl.RAYWHITE
	}
	return rl.RAYWHITE
}

draw_hud :: proc() {
	p := player()

	// top bar
	rl.DrawRectangle(0, 0, screen_w, 44, rl.Color{0, 0, 0, 160})
	tt := f64(sim_time)
	mm := i32(tt / 60) % 100
	ss := i32(tt) % 60
	dtxt(rl.TextFormat("BIG EARS FROM THE DEEP   T+%02d:%02d   KILLS %d   SCORE %d   TC x%1.0f",
		mm, ss, kills, score, cmd.time_compression), 10, 8, 16, rl.RAYWHITE)

	// threat banner
	if threat_level > 0.001 {
		rl.DrawRectangle(0, 30, screen_w, 46, rl.Color{120, 0, 0, 180})
		dtxt(rl.TextFormat("%s", threat_text), screen_w/2 - 220, 40, 16, rl.RED)
	}

	if p != nil {
		// own-sub status (bottom-left)
		spd := p.speed / MPS_PER_KNOT
		rl.DrawRectangle(6, screen_h - 300, 340, 290, rl.Color{0, 0, 0, 150})
		dtxt(rl.TextFormat("SPEED  %5.1f kn", spd), 14, screen_h - 288, 15, rl.GREEN)
		dtxt(rl.TextFormat("DEPTH  %5.0f m", p.depth), 14, screen_h - 248, 15, rl.GREEN)
		dtxt(rl.TextFormat("HDG    %5.0f deg", deg(p.heading)), 14, screen_h - 208, 15, rl.GREEN)
		dtxt(rl.TextFormat("THROTTLE %+1.2f", cmd.throttle), 14, screen_h - 168, 15, rl.RAYWHITE)
		mode := "PASSIVE"; if ping_requested { mode = "ACTIVE" }
	twa := "STOWED"; if cmd.towed_array && p.speed > TOWED_STREAM_SPEED { twa = "STREAM" }
	dtxt(rl.TextFormat("SONAR %s  TWA:%s BRG%3.0f", mode, twa, deg(cmd.sonar_bearing)), 14, screen_h - 128, 15, rl.SKYBLUE)
		wp := [5]string{ "TORPEDO", "SONOBUOY", "NOISEMAKER", "TOMAHAWK", "SAM" }
		dtxt(rl.TextFormat("WP: %s   T%d B%d D%d S%d A%d", wp[cmd.weapon], p.ammo_torps, p.ammo_buoys, p.ammo_decoy, p.ammo_ssl, p.ammo_sam), 14, screen_h - 88, 15, rl.YELLOW)
		dtxt("HEADPHONES ON — LISTEN.", 14, screen_h - 48, 14, rl.Color{160, 220, 255, 255})

		// track table (left, above status)
		rl.DrawRectangle(6, 60, 380, 320, rl.Color{0, 0, 0, 130})
		dtxt("CONTACTS", 14, 64, 15, rl.SKYBLUE)
		ty := i32(96)
		n := 0
		for i in 0..<MAX_TRACKS {
			t := &tracks[i]
			if !t.active { continue }
			n += 1
			if n > 7 { break }
			brg := deg(t.true_bearing)
			rng := cstring("BRG ONLY")
			if t.has_range { rng = rl.TextFormat("%4.1f km", t.range/1000.0) }
			sp := cstring("--")
			if t.speed_est >= 0 { sp = rl.TextFormat("%3.0f", t.speed_est) }
			sel := " "
			if t.id == cmd.selected_target { sel = ">" }
			col := rl.RAYWHITE
			if t.threat { col = rl.RED }
			dtxt(rl.TextFormat("%s%5.0f %-9s %s %2skn", sel, brg, rng, t.class_text, sp), 12, ty, 13, col)
			ty += 38
		}
		if n == 0 { dtxt("  (no contacts)", 14, 86, 13, rl.GRAY) }

		// message log (bottom-center/right)
		ml := i32(min(f64(480.0), f64(screen_w) - 540.0))
		mw := i32(500)
		rl.DrawRectangle(ml, screen_h - 250, mw, 230, rl.Color{0, 0, 0, 120})
		mx := ml + 8
		yy := screen_h - 230
		for k in 0..<MAX_MESSAGES {
			idx := (msg_idx - 1 - k + MAX_MESSAGES*4) % MAX_MESSAGES
			m := messages[idx]
			if m.text == "" { continue }
			dtxt(rl.TextFormat("%s", m.text), mx, yy, 13, msg_color(m.kind))
			yy += 56
			if yy > screen_h - 12 { break }
		}
	}
}

draw_help :: proc() {
	rl.DrawRectangle(0, 0, screen_w, screen_h, rl.Color{0, 0, 0, 200})
	lines := []string{
		"BIG EARS FROM THE DEEP — controls",
		"",
		"W / S ............ tap to raise / lower ordered speed (holds; S = reverse)",
		"A / D ............ rudder left / right (turns even at low speed)",
			"Q / E ............ rotate the DIRECTIONAL SONAR EAR (3-line cone) — best hearing where it points",
			"H ............... extend / collect the towed hydrophone array (yellow trail)",
		"R / F ............ tap to rise / deepen (set & hold)",
		"Z / C / X ........ periscope depth / crash dive / surface",
		"P ............... ACTIVE SONAR ping (reveals range, reveals you)",
		"SPACE ........... fire the SELECTED weapon (torpedo / Tomahawk / SAM / buoy / decoy)",
		"B ............... deploy sonobuoy (extends passive sonar)",
			"4 / 5 ............ select weapon: Tomahawk (sub-to-ship) / SAM (sub-to-air)",
			"SPACE ........... fire the SELECTED weapon",
		"N ............... deploy NoiseMaker decoy (astern)",
		"TAB ............. cycle target contact",
		"1 / 2 / 3 ....... select weapon: torpedo / buoy / decoy",
		"T ............... cycle time compression (1/2/4/8x)",
		"ARROWS / drag ... pan map    [ ] or wheel ... zoom    G ... recenter",
		"F1 .............. toggle this help    ESC ... close help / skip tutorial",
		"",
		"Put on HEADPHONES. Passive sonar is your primary sensor:",
		"louder + more centred = closer & ahead. Whales sing; screws cavitate;",
		"torpedoes hiss; pings echo. Trust your ears, then confirm on the scope.",
	}
	y := i32(50)
	for l in lines {
		dtxt(rl.TextFormat("%s", l), 80, y, 18, rl.RAYWHITE)
		y += 42
	}
}

draw_gameover :: proc() {
	rl.DrawRectangle(0, 0, screen_w, screen_h, rl.Color{0, 0, 0, 210})
	win := game_state == .Won
	col := rl.GREEN if win else rl.RED
	dtxt(rl.TextFormat("%s", "VICTORY" if win else "SS LOST"), screen_w/2 - 160, screen_h/2 - 80, 48, col)
	dtxt(rl.TextFormat("Kills %d   Score %d", kills, score), screen_w/2 - 120, screen_h/2 - 10, 22, rl.RAYWHITE)
	dtxt("Press R to restart", screen_w/2 - 110, screen_h/2 + 40, 20, rl.SKYBLUE)
}

render :: proc() {
	screen_w = rl.GetScreenWidth()
	screen_h = rl.GetScreenHeight()

	rl.BeginDrawing()
	draw_ocean()
	draw_grid()
	draw_range_rings()
	draw_world_entities()
	draw_scope()
	draw_hud()
	draw_target_panel()

	if game_state == .Paused { dtxt("PAUSED (ESC to resume)", screen_w/2 - 130, 60, 22, rl.SKYBLUE) }
	if show_help { draw_help() }
	if game_state == .Won || game_state == .Lost { draw_gameover() }
	if tutorial_active { draw_tutorial() }
	rl.EndDrawing()
}

// ---- font loading (common Linux UI font, larger & crisp) -----------------
render_init :: proc() {
	candidates := []cstring{
		"/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
		"/usr/share/fonts/dejavu/DejaVuSans.ttf",
		"/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
		"/usr/share/fonts/noto/NotoSans-Regular.ttf",
		"/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
		"/usr/share/fonts/TTF/DejaVuSans.ttf",
	}
	for c in candidates {
		if rl.FileExists(c) {
			game_font = rl.LoadFont(c)
			game_loaded = true
			return
		}
	}
	game_font = rl.GetFontDefault()
	game_loaded = false
}

draw_tutorial :: proc() {
	rl.DrawRectangle(0, 0, screen_w, screen_h, rl.Color{0, 12, 22, 225})
	st := &tutorial_steps[tutorial_step]
	dtxt_c(rl.TextFormat("%s", st.title), screen_w/2, 70, 30, rl.SKYBLUE)
	y := i32(150)
	for line in st.body {
		dtxt(rl.TextFormat("%s", line), 120, y, 20, rl.RAYWHITE)
		y += 56
	}
	dtxt_c(rl.TextFormat("STEP %d / %d     SPACE / ENTER: next     ESC: skip tutorial",
		tutorial_step + 1, len(tutorial_steps)), screen_w/2, screen_h - 50, 18, rl.YELLOW)
}

// ---- target detail panel (right side) + helpers -------------------------
team_color :: proc(tm: Team) -> rl.Color {
	switch tm {
	case .Enemy:    return rl.RED
	case .Friendly: return rl.SKYBLUE
	case .Neutral:  return rl.YELLOW
	case .Player:   return rl.GREEN
	}
	return rl.RAYWHITE
}

team_name :: proc(tm: Team) -> string {
	switch tm {
	case .Enemy:    return "ENEMY"
	case .Friendly: return "FRIENDLY"
	case .Neutral:  return "NEUTRAL"
	case .Player:   return "OWN"
	}
	return "?"
}

team_tag :: proc(tm: Team) -> string {
	switch tm {
	case .Enemy:    return "[E]"
	case .Friendly: return "[F]"
	case .Neutral:  return "[N]"
	case .Player:   return "[O]"
	}
	return ""
}

rng_str :: proc(r: f32) -> cstring {
	return rl.TextFormat("%4.1fkm", r/1000.0)
}

draw_target_panel :: proc() {
	p := player()
	x := screen_w - 360
	w := i32(350)
	rl.DrawRectangle(x, 60, w, screen_h - 120, rl.Color{0, 0, 0, 135})
	dtxt("TARGETS  (left-click to select)", x + 10, 66, 15, rl.SKYBLUE)

	y := i32(96)
	if p != nil && cmd.selected_target != -1 {
		if o := entity_by_id(cmd.selected_target); o != nil {
			col := team_color(o.team)
			dtxt(rl.TextFormat("%s", classify(o, true)), x + 10, y, 15, col); y += 24
			dtxt(rl.TextFormat("BRG %5.0f   RNG %s", deg(bearing_to(p.pos, o.pos)), rng_str(vdist(p.pos, o.pos))), x + 10, y, 13, rl.RAYWHITE); y += 24
			dtxt(rl.TextFormat("CRS %3.0f  SPD %4.0fkn  DEPTH %4.0f m", deg(o.heading), o.speed/MPS_PER_KNOT, o.depth), x + 10, y, 13, rl.RAYWHITE); y += 24
		} else { cmd.selected_target = -1 }
	}

	dtxt("CONTACT LIST", x + 10, 180, 14, rl.SKYBLUE)
	yy := i32(206)
	n := 0
	for i in 0..<MAX_TRACKS {
		t := &tracks[i]
		if !t.active { continue }
		col := rl.RAYWHITE
		if t.threat { col = rl.RED }
		else if t.team == .Enemy { col = rl.ORANGE }
		else if t.team == .Friendly { col = rl.SKYBLUE }
		sel := " "
		if t.id == cmd.selected_target { sel = ">" }
		rstr := cstring("BRG ONLY")
		if t.has_range { rstr = rng_str(t.range) }
		dtxt(rl.TextFormat("%s%s  %s %s", sel, rstr, t.class_text, team_tag(t.team)), x + 10, yy, 13, col)
		yy += 22
		n += 1
		if n >= 14 { break }
	}
}

// left-click target picking: map, scope, or right-hand list
pick_contact :: proc(mx, my: i32) -> i32 {
	p := player()
	// right-hand list
	px := screen_w - 360
	if mx >= px && mx <= px + 350 {
		yy := i32(206)
		idx := 0
		for i in 0..<MAX_TRACKS {
			t := &tracks[i]
			if !t.active { continue }
			if my >= yy - 11 && my <= yy + 11 { return t.id }
			yy += 22
			idx += 1
			if idx >= 14 { break }
		}
	}
	// scope (relative bearing)
	if p != nil {
		scx := f32(screen_w) - 165.0
		scy := f32(screen_h)/2 - 40.0
		R := f32(125.0)
		dx := f32(mx) - scx
		dy := f32(my) - scy
		if dx*dx + dy*dy <= R*R {
			brg := f32(math.atan2(f64(dx), f64(-dy)))
			best := i32(-1)
			bestd := f32(0.5)
			for i in 0..<MAX_TRACKS {
				t := &tracks[i]
				if !t.active { continue }
				d := math.abs(angle_norm(t.rel_bearing - brg))
				if d < bestd { bestd = d; best = t.id }
			}
			if best != -1 { return best }
		}
	}
	// map (inverse w2s)
	if p != nil {
		wx := cam_pos.x + f32(mx - screen_w/2) / cam_zoom
		wy := cam_pos.y - f32(my - screen_h/2) / cam_zoom
		best := i32(-1)
		bestr := f32(2500.0)
		for i in 0..<MAX_ENTITIES {
			e := &entities[i]
			if !e.active || e.id == p.id { continue }
			r := vdist(Vec2{wx, wy}, e.pos)
			if r < bestr { bestr = r; best = e.id }
		}
		if best != -1 { return best }
	}
	return -1
}
