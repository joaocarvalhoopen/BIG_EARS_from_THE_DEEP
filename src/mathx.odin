package main

import "core:math"

PI  :: f32(math.PI)
TAU :: f32(2.0 * math.PI)

Vec2 :: struct { x, y: f32 }

vadd   :: proc(a, b: Vec2) -> Vec2 { return Vec2{a.x + b.x, a.y + b.y} }
vsub   :: proc(a, b: Vec2) -> Vec2 { return Vec2{a.x - b.x, a.y - b.y} }
vscale :: proc(a: Vec2, s: f32) -> Vec2 { return Vec2{a.x * s, a.y * s} }
vlen   :: proc(a: Vec2) -> f32 { return f32(math.sqrt(f64(a.x*a.x + a.y*a.y))) }
vdist  :: proc(a, b: Vec2) -> f32 { return vlen(vsub(a, b)) }
vdot   :: proc(a, b: Vec2) -> f32 { return a.x*b.x + a.y*b.y }
vnorm  :: proc(a: Vec2) -> Vec2 {
	l := vlen(a)
	if l > 1e-6 { return Vec2{a.x / l, a.y / l} }
	return Vec2{0, 0}
}

// heading: radians, 0 = North (+y), increasing CLOCKWISE (toward East/+x)
heading_dir :: proc(h: f32) -> Vec2 {
	return Vec2{f32(math.sin(f64(h))), f32(math.cos(f64(h)))}
}
dir_heading :: proc(d: Vec2) -> f32 {
	return f32(math.atan2(f64(d.x), f64(d.y)))
}

// compass bearing from `from` to `to` (0=N, clockwise, [0,TAU))
bearing_to :: proc(from, to: Vec2) -> f32 {
	dx := to.x - from.x
	dy := to.y - from.y
	return angle_norm(f32(math.atan2(f64(dx), f64(dy))))
}

angle_norm :: proc(a: f32) -> f32 {
	r := f32(math.mod(f64(a), f64(TAU)))
	if r < 0 { r += TAU }
	return r
}
// smallest signed difference a-b  in (-PI, PI]
angle_diff :: proc(a, b: f32) -> f32 {
	d := angle_norm(a - b)
	if d > PI { d -= TAU }
	return d
}

lerp    :: proc(a, b, t: f32) -> f32 { return a + (b - a) * t }
clamp   :: proc(x, lo, hi: f32) -> f32 { if x < lo { return lo }; if x > hi { return hi }; return x }
@(contextless) clamp01 :: proc(x: f32) -> f32 { return clamp(x, 0, 1) }
deg     :: proc(r: f32) -> f32 { return r * 180.0 / PI }
rad     :: proc(d: f32) -> f32 { return d * PI / 180.0 }

// move `x` toward `target` by at most `maxstep`
approach :: proc(x, target, maxstep: f32) -> f32 {
	r := x
	if r < target {
		r += maxstep
		if r > target { r = target }
	} else {
		r -= maxstep
		if r < target { r = target }
	}
	return r
}

// turn `cur` heading toward `desired` by at most `maxstep` radians
turn_toward :: proc(cur, desired, maxstep: f32) -> f32 {
	d := angle_diff(desired, cur)
	if d > maxstep { d = maxstep }
	if d < -maxstep { d = -maxstep }
	return angle_norm(cur + d)
}
