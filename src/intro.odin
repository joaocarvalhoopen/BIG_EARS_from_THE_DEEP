package main

// ============================================================================
//  Intro animation: an ASCII submarine does an emergency blow, broaches the
//  surface at an angle to throw off an incoming torpedo, then splashes back.
//  Plays once on launch, before the sound tutorial.
// ============================================================================

import rl "vendor:raylib"
import "core:math"

intro_active:         bool = true
intro_time:           f32 = 0.0
intro_splash_played:  bool = false
INTRO_DURATION ::     f32(6.0)

// Side-view submarine (bow to the right). No backslashes so it aligns in the
// monospace raylib font.
SUB_ART := [8]cstring{
	"                                |",
	"                              ######",
	"                              ######",
	"                              ######    ======",
	"     #######[]########[]#######################",
	">>> ############################################",
	"     ##########################################",
	" _|__",
}

draw_sub_ascii :: proc(x, y, p: f32) {
	fs := i32(16)
	asc := p < 0.5 // ascending -> bow-up shear, descending -> bow-down shear
	for i in 0..<len(SUB_ART) {
		row := SUB_ART[i]
		shift := i32(0)
		if asc { shift = i32(i - 3) } else { shift = i32(3 - i) }
		rx := i32(x) + shift * (fs / 2)
		ry := i32(y) + i32(i) * (fs + 2)
		rl.DrawText(row, rx, ry, fs, rl.Color{190, 205, 215, 255})
	}
}

draw_intro :: proc() {
	screen_w = rl.GetScreenWidth()
	screen_h = rl.GetScreenHeight()
	rl.BeginDrawing()
	rl.ClearBackground(rl.Color{5, 11, 22, 255})

	waterY := i32(f32(screen_h) * 0.60)

	// titles
	dtxt("BIG EARS FROM THE DEEP", screen_w/2 - 220, 36, 30, rl.Color{185, 222, 255, 255})
	dtxt("EVADING TORPEDO - EMERGENCY BLOW", screen_w/2 - 255, 80, 18, rl.SKYBLUE)

	p := intro_time / INTRO_DURATION
	if p > 1 { p = 1 }

	// vertical arc: 0 at the surface, peaks (breach) at p=0.5, back at p=1
	amplitude := f32(screen_h) * 0.09
	lift := math.sin(p * PI)
	subTopY := f32(waterY) - 8.0 - lift * amplitude
	// horizontal drift so the boat climbs at a step angle (up and to the right)
	subX := f32(screen_w)/2 - 130 + p * f32(screen_w) * 0.10

	// incoming torpedo skimming the surface (passes under the breaching boat)
	tx := f32(screen_w)*0.12 + p * f32(screen_w)*0.82
	ty := f32(waterY) + 8

	// water surface
	wcol := rl.Color{40, 95, 135, 255}
	for wx := i32(0); wx < screen_w; wx += 14 {
		rl.DrawText("~", wx, waterY, 20, wcol)
	}

	// torpedo + label
	rl.DrawText("=====>", i32(tx), i32(ty), 20, rl.RED)
	rl.DrawText("TORPEDO", i32(tx) - 6, i32(ty) - 22, 14, rl.RED)

	// the submarine, breaching
	draw_sub_ascii(subX, subTopY, p)

	// splash on re-entry
	if p > 0.80 {
		rl.DrawText("*  ~  *  ~  *  ~  *", i32(subX) - 16, waterY - 4, 20, rl.Color{200, 232, 255, 255})
		if !intro_splash_played {
			audio_explosion(0.0, 0.5, 0)
			intro_splash_played = true
		}
	}

	dtxt("Press SPACE / ENTER to skip", screen_w/2 - 165, screen_h - 42, 16, rl.GRAY)
	rl.EndDrawing()
}

intro_end :: proc() {
	intro_active = false
	tutorial_active = true
	tutorial_step = 0
	tutorial_play_sound(tutorial_steps[tutorial_step].sound)
}
