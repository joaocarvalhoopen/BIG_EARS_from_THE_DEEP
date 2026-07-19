package main

// ============================================================================
//  Procedural audio engine (miniaudio playback device + custom mix callback)
//  Every sound is synthesised in real time: sonar pings, cavitation, whale
//  song, torpedo hiss, missile whoosh, explosions and warning tones.
//  Voices are panned by relative bearing so headphones give true directional
//  audio — the primary sensor of the game.
//  NOTE: the mix callback is a `proc "c"` and cannot call helper procs, so all
//  synthesis is inlined directly in audio_mix using only core:math calls.
// ============================================================================

import ma "vendor:miniaudio"
import "core:math"

VoiceKind :: enum {
	None,
	Ambient,    // sea-state bed
	Contact,    // screw cavitation (ship / sub / torpedo)
	Whale,      // biological song
	Helo,       // rotor thump (air contact)
	Ping,       // own / enemy active sonar transmit
	Echo,       // active sonar return
	Explosion,  // detonation
	Missile,    // air-launched weapon whoosh
	Warning,    // threat tone
	BuoyPing,   // sonobuoy active ping
}

Voice :: struct {
	kind:        VoiceKind,
	active:      bool,
	release:     bool,
	seen:        bool,
	contact_id:  i32,

	target_gain: f32,
	gain:        f32,
	target_pan:  f32,
	pan:         f32,

	freq:  f32,
	freq2: f32,
	t:     f32,
	dur:   f32,
	delay: f32,

	phase: f32,
	phase2: f32,
	lp:    f32,
	lp2:   f32,
	rng:   u32,
}

// ---- globals (read by the audio thread) ----------------------------------
voices:          [MAX_VOICES]Voice
audio_device:    ma.device
audio_init_ok:   bool
audio_sr:        f32 = 48000.0
audio_smooth:    f32
audio_pan_smooth: f32
master_gain:     f32 = 0.9
ambient_voice:   ^Voice
warn_voice:      ^Voice

// inline LCG -> [-1,1] noise sample, advances v.rng
@(private)
noise_sample :: proc(v: ^Voice) -> f32 {
	v.rng = v.rng * 1664525 + 1013904223
	return f32(i32(v.rng)) / f32(2147483647.0)
}

// ---- the mix callback (audio thread, proc "c") --------------------------
audio_mix :: proc "c" (pDevice: ^ma.device, pOutput, pInput: rawptr, frameCount: u32) {
	out := ([^]f32)(pOutput)
	sr := audio_sr
	inv := 1.0 / sr
	for f in 0..<frameCount {
		l := f32(0.0)
		r := f32(0.0)
		for i in 0..<MAX_VOICES {
			v := &voices[i]
			if !v.active { continue }
			if v.release && v.gain < 0.003 {
				v.active = false
				continue
			}
			v.gain += (v.target_gain - v.gain) * audio_smooth
			v.pan  += (v.target_pan  - v.pan ) * audio_pan_smooth
			v.t += inv

			s := f32(0.0)
			switch v.kind {
			case .Ambient:
				n := f32(i32(v.rng*1664525+1013904223)) / f32(2147483647.0); v.rng = v.rng*1664525+1013904223
				v.lp += (n - v.lp) * 0.0015
				v.phase += inv * 0.15
				sw := 0.6 + 0.4 * math.sin(v.phase)
				s = v.lp * sw * 4.0

			case .Contact:
				n := f32(i32(v.rng*1664525+1013904223)) / f32(2147483647.0); v.rng = v.rng*1664525+1013904223
				coef := inv * TAU * 1800.0
				if coef > 1 { coef = 1 }
				if coef < 0 { coef = 0 }
				v.lp += (n - v.lp) * coef
				v.phase  += inv * TAU * v.freq
				v.phase2 += inv * TAU * v.freq * 2.0
				ton := 0.6 * math.sin(v.phase) + 0.25 * math.sin(v.phase2)
				beat := 0.7 + 0.3 * math.sin(v.t * TAU * (v.freq / 6.0 + 0.5))
				s = 0.45 * v.lp + 0.45 * ton * beat

						case .Whale:
				n := f32(i32(v.rng*1664525+1013904223)) / f32(2147483647.0); v.rng = v.rng*1664525+1013904223
				f0 := (90.0 + math.sin(math.mod(v.t, 4.0) / 4.0 * PI) * 180.0) * (1.0 + 0.04 * math.sin(v.t * TAU * 1.5))
				v.phase  += inv * TAU * f0
				v.phase2 += inv * TAU * f0 * 2.0
				v.lp2    += inv * TAU * f0 * 3.0
				env := math.sin(math.mod(v.t, 4.0) / 4.0 * PI); env = env * env
				fund := math.sin(v.phase)
				harm := 0.4 * math.sin(v.phase2) + 0.15 * math.sin(v.lp2)
				s = (fund + harm + 0.05 * n * env) * env * 0.9


						case .Helo:
				n := f32(i32(v.rng*1664525+1013904223)) / f32(2147483647.0); v.rng = v.rng*1664525+1013904223
				v.phase  += inv * TAU * v.freq
				bp := math.sin(v.phase)
				pulse := bp > 0.6 ? (bp - 0.6) / 0.4 : f32(0.0)
				pulse = pulse * pulse
				v.phase2 += inv * TAU * (v.freq * 22.0)
				whine := 0.25 * math.sin(v.phase2) * (0.7 + 0.3 * math.sin(v.t * TAU * 0.7))
				v.lp += (n - v.lp) * 0.08
				s = 0.8 * pulse + whine + 0.25 * v.lp


			case .Ping, .Echo, .BuoyPing:
				reverb := f32(0.25)
				if v.kind == .Echo { reverb = 0.12 }
				if v.kind == .BuoyPing { reverb = 0.15 }
				if v.t < v.delay {
					s = 0
				} else {
					tt := v.t - v.delay
					if tt > v.dur { v.active = false; s = 0 } else {
						frac := tt / v.dur
						inst := v.freq + (v.freq2 - v.freq) * frac
						v.phase += inv * TAU * inst
						tone := math.sin(v.phase)
						env := math.exp(-tt * 6.0)
						if tt < 0.006 { env *= tt / 0.006 }
						n := f32(i32(v.rng*1664525+1013904223)) / f32(2147483647.0); v.rng = v.rng*1664525+1013904223
						rev := n * math.exp(-tt * 3.0) * reverb
						s = tone * env + rev
					}
				}

			case .Explosion:
				if v.t < v.delay {
					s = 0
				} else {
					tt := v.t - v.delay
					if tt > v.dur { v.active = false; s = 0 } else {
						n := f32(i32(v.rng*1664525+1013904223)) / f32(2147483647.0); v.rng = v.rng*1664525+1013904223
						v.lp += (n - v.lp) * 0.5
						boom_f := v.freq + (v.freq2 - v.freq) * (tt / v.dur)
						v.phase += inv * TAU * boom_f
						boom := math.sin(v.phase) * math.exp(-tt * 7.0)
						noise := v.lp * math.exp(-tt * 4.5)
						s = boom * 0.8 + noise * 0.7
					}
				}

			case .Missile:
				if v.t < v.delay {
					s = 0
				} else {
					tt := v.t - v.delay
					if tt > v.dur { v.active = false; s = 0 } else {
						n := f32(i32(v.rng*1664525+1013904223)) / f32(2147483647.0); v.rng = v.rng*1664525+1013904223
						v.lp += (n - v.lp) * 0.25
						v.phase += inv * TAU * (v.freq + (v.freq2 - v.freq) * (tt / v.dur))
						screech := math.sin(v.phase) * 0.35
						env := f32(1.0)
						if tt < 0.12 { env = tt / 0.12 }
						if tt > v.dur - 0.2 { env = (v.dur - tt) / 0.2 }
						s = (v.lp * 0.5 + screech) * env
					}
				}

			case .Warning:
				v.phase += inv * TAU * v.freq
				modv := math.sin(v.t * TAU * 4.0)
				gate := f32(0.15) + f32(0.85) * (modv > 0 ? f32(1.0) : f32(0.0))
				s = math.sin(v.phase) * gate

			case .None:
				s = 0
			}

			pp := (v.pan + 1.0) * 0.5 * (PI * 0.5)
			pl := math.cos(pp)
			pr := math.sin(pp)
			l += s * pl * v.gain
			r += s * pr * v.gain
		}
l *= master_gain
		r *= master_gain
		if l > 1 { l = 1 } else if l < -1 { l = -1 }
		if r > 1 { r = 1 } else if r < -1 { r = -1 }
		out[f*2]   = l
		out[f*2+1] = r
	}
}

// ---- public API -----------------------------------------------------------
alloc_voice :: proc() -> ^Voice {
	for i in 0..<MAX_VOICES {
		v := &voices[i]
		if !v.active {
			v^ = Voice{}
			v.active = true
			return v
		}
	}
	return nil
}

audio_init :: proc() {
	audio_sr = 48000.0
	audio_smooth     = 1.0 - math.exp(-1.0 / (audio_sr * 0.05))
	audio_pan_smooth = 1.0 - math.exp(-1.0 / (audio_sr * 0.03))

	cfg := ma.device_config_init(ma.device_type.playback)
	cfg.playback.format   = ma.format.f32
	cfg.playback.channels = 2
	cfg.sampleRate        = u32(audio_sr)
	cfg.dataCallback      = audio_mix

	res := ma.device_init(nil, &cfg, &audio_device)
	if res != ma.result.SUCCESS { audio_init_ok = false; return }
	res = ma.device_start(&audio_device)
	if res != ma.result.SUCCESS { ma.device_uninit(&audio_device); audio_init_ok = false; return }
	audio_init_ok = true

	ambient_voice = alloc_voice()
	if ambient_voice != nil {
		ambient_voice^ = Voice{}
		ambient_voice.active = true
		ambient_voice.kind = .Ambient
		ambient_voice.gain = 0.15
		ambient_voice.target_gain = 0.15
		ambient_voice.rng = 0x1234abcd
	}
}

audio_shutdown :: proc() {
	if audio_init_ok { ma.device_uninit(&audio_device) }
	audio_init_ok = false
}

audio_ping :: proc(pan, gain, delay: f32, echo: bool) {
	v := alloc_voice()
	if v == nil { return }
	v.kind = .Echo if echo else .Ping
	v.gain = gain
	v.target_gain = gain
	v.target_pan = pan
	v.pan = pan
	v.freq = 2400.0
	v.freq2 = 900.0
	v.dur = 0.6
	v.delay = delay
	v.t = 0
	v.rng = u32(sim_time * 1000.0) * 2654435761 + 7
}

audio_buoy_ping :: proc(pan, gain: f32) {
	v := alloc_voice()
	if v == nil { return }
	v.kind = .BuoyPing
	v.gain = gain
	v.target_gain = gain
	v.target_pan = pan
	v.pan = pan
	v.freq = 3200.0
	v.freq2 = 1500.0
	v.dur = 0.35
	v.delay = 0
	v.t = 0
	v.rng = 4242
}

audio_explosion :: proc(pan, gain, delay: f32) {
	v := alloc_voice()
	if v == nil { return }
	v.kind = .Explosion
	v.gain = gain
	v.target_gain = gain
	v.target_pan = pan
	v.pan = pan
	v.freq = 95.0
	v.freq2 = 35.0
	v.dur = 0.9
	v.delay = delay
	v.t = 0
	v.rng = u32(sim_time * 1000.0) * 40503 + 13
}

audio_missile :: proc(pan, gain, delay: f32, air: bool) {
	v := alloc_voice()
	if v == nil { return }
	v.kind = .Missile
	v.gain = gain
	v.target_gain = gain
	v.target_pan = pan
	v.pan = pan
	v.freq  = 700.0
	v.freq2 = 1700.0
	v.dur = 0.7
	v.delay = delay
	v.t = 0
	v.rng = 777
	_ = air
}

audio_set_threat :: proc(level: f32, freq: f32) {
	if level <= 0.001 {
		if warn_voice != nil { warn_voice.release = true; warn_voice.target_gain = 0 }
		return
	}
	if warn_voice == nil {
		warn_voice = alloc_voice()
		if warn_voice != nil {
			warn_voice^ = Voice{}
			warn_voice.active = true
			warn_voice.kind = .Warning
			warn_voice.gain = 0
			warn_voice.t = 0
			warn_voice.rng = 999
		}
	}
	if warn_voice != nil {
		warn_voice.freq = freq
		warn_voice.target_gain = level
		warn_voice.target_pan = 0
		warn_voice.release = false
	}
}

// Refresh continuous contact voices from this frame's detections.
audio_update_contacts :: proc(contacts: []Contact) {
	for i in 0..<MAX_VOICES {
		v := &voices[i]
		if v.active && (v.kind == .Contact || v.kind == .Whale || v.kind == .Helo) {
			v.seen = false
		}
	}
	for c in contacts {
		if !c.audio_on { continue }
		found := false
		for i in 0..<MAX_VOICES {
			v := &voices[i]
			if v.active && v.kind == c.voice_kind && v.contact_id == c.id {
				v.target_gain = c.loudness
				v.target_pan  = c.pan
				v.freq = c.voice_freq
				v.release = false
				v.seen = true
				found = true
			}
		}
		if !found {
			v := alloc_voice()
			if v != nil {
				v^ = Voice{}
				v.active = true
				v.kind = c.voice_kind
				v.contact_id = c.id
				v.target_gain = c.loudness
				v.gain = 0.0
				v.target_pan = c.pan
				v.pan = c.pan
				v.freq = c.voice_freq
				v.freq2 = c.voice_freq * 2.0
				v.rng = u32(c.id) * 2654435761 + 12345
				v.seen = true
				v.release = false
				v.t = 0
			}
		}
	}
	for i in 0..<MAX_VOICES {
		v := &voices[i]
		if v.active && (v.kind == .Contact || v.kind == .Whale || v.kind == .Helo) && !v.seen {
			v.release = true
			v.target_gain = 0
		}
	}
}

// ---- tutorial: play each signature sound to train the player's ear ------
TutorialSound :: enum { None, Contact, Whale, Helo, Ping, Torpedo, Explosion, Missile, Warning }

TutorialStep :: struct {
	title: string,
	body:  []string,
	sound: TutorialSound,
}

tutorial_active:   bool = true
tutorial_step:     int  = 0
tutorial_demo_voice: ^Voice

tutorial_steps := [9]TutorialStep{
	{ "WELCOME, COMMANDER", []string{
		"Put on your HEADPHONES. This is a game you play with your EARS.",
		"Your screens are limited — sound is your primary sensor.",
		"Press SPACE / ENTER to continue,  ESC to skip the tutorial.",
	}, .None },
	{ "PASSIVE SONAR — LISTEN", []string{
		"A contact that is LOUD and CENTERED is close and ahead of you;",
		"a faint contact far to one side is distant.",
		"Keep throttle low — speed makes cavitation that gives you away.",
	}, .Contact },
	{ "SCREW CAVITATION", []string{
		"This rough, rhythmic rumble is a ship's or submarine's propellers,",
		"or an incoming torpedo. Pitch rises as it closes and turns across you.",
	}, .Contact },
	{ "WHALE SONG", []string{
		"Slow, melodic pitched sweeps are whales — biology, not threats.",
		"Learn the difference so you never waste a torpedo on a whale.",
	}, .Whale },
	{ "HELICOPTER ROTOR", []string{
		"A steady low pulsing from 'above' is an ASW helicopter.",
		"Helos hunt you with sonobuoys and torpedoes — a priority threat.",
	}, .Helo },
	{ "ACTIVE SONAR PING", []string{
		"A sharp PING and its ECHO give exact range — but also reveal YOU",
		"to every passive listener. In play, press P to ping; use it sparingly.",
	}, .Ping },
	{ "TORPEDOES & EXPLOSIONS", []string{
		"Your torpedo HISSES as it runs; a BOOM means a hit — yours or theirs.",
		"Fire (SPACE) only inside torpedo range (~25 km).",
	}, .Explosion },
	{ "INCOMING MISSILES", []string{
		"A rising WHOOSH is an air-launched missile. Crash-dive (C) and drop a",
		"NoiseMaker (N) at once — go deep, turn hard, stay noisy-masked.",
	}, .Missile },
	{ "THREAT WARNING TONE", []string{
		"When a track turns RED an enemy has a firing solution. The warning",
		"tone rises in pitch and volume with the danger. Act immediately.",
	}, .Warning },
}

tutorial_play_sound :: proc(s: TutorialSound) {
	audio_set_threat(0.0, 700.0) // clear any standing warning tone
	if tutorial_demo_voice != nil {
		tutorial_demo_voice.release = true
		tutorial_demo_voice.target_gain = 0
		tutorial_demo_voice = nil
	}
	switch s {
	case .None:
	case .Contact:
		if v := alloc_voice(); v != nil {
			v^ = Voice{}
			v.active = true; v.kind = .Contact
			v.gain = 0; v.target_gain = 0.7
			v.pan = 0; v.target_pan = 0
			v.freq = 190.0; v.freq2 = 380.0; v.rng = 12345; v.t = 0
			tutorial_demo_voice = v
		}
	case .Whale:
		if v := alloc_voice(); v != nil {
			v^ = Voice{}
			v.active = true; v.kind = .Whale
			v.gain = 0; v.target_gain = 0.7
			v.pan = -0.3; v.target_pan = -0.3
			v.freq = 160.0; v.rng = 777; v.t = 0
			tutorial_demo_voice = v
		}
	case .Helo:
		if v := alloc_voice(); v != nil {
			v^ = Voice{}
			v.active = true; v.kind = .Helo
			v.gain = 0; v.target_gain = 0.7
			v.pan = 0.3; v.target_pan = 0.3
			v.freq = 22.0; v.rng = 555; v.t = 0
			tutorial_demo_voice = v
		}
	case .Ping:
		audio_ping(0.0, 0.85, 0.0, false)
		audio_ping(0.0, 0.5, 0.30, true)
	case .Torpedo:
		if v := alloc_voice(); v != nil {
			v^ = Voice{}
			v.active = true; v.kind = .Contact
			v.gain = 0; v.target_gain = 0.8
			v.pan = 0; v.target_pan = 0
			v.freq = 260.0; v.freq2 = 520.0; v.rng = 999; v.t = 0
			tutorial_demo_voice = v
		}
	case .Explosion:
		audio_explosion(0.0, 0.95, 0.2)
	case .Missile:
		audio_missile(0.0, 0.85, 0.2, true)
	case .Warning:
		audio_set_threat(0.85, 700.0)
	}
}

tutorial_advance :: proc() {
	tutorial_step += 1
	if tutorial_step >= len(tutorial_steps) {
		tutorial_end()
		return
	}
	tutorial_play_sound(tutorial_steps[tutorial_step].sound)
}

tutorial_end :: proc() {
	tutorial_active = false
	if tutorial_demo_voice != nil {
		tutorial_demo_voice.release = true
		tutorial_demo_voice.target_gain = 0
		tutorial_demo_voice = nil
	}
	audio_set_threat(0.0, 700.0)
}
