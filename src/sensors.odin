package main
import "core:math"

// ============================================================================
//  Sensors: passive sonar ( acoustic ), active sonar ( ping ), ESM ( emitters ),
//  periscope ( visual ). Produces per-frame Contacts and persistent Tracks,
//  and drives the audio voices + threat warning.
// ============================================================================

ping_requested: bool = false
threat_level:    f32 = 0.0
threat_text:     string = ""

tl :: proc(r: f32) -> f32 {
	rr := r
	if rr < 1 { rr = 1 }
	return SPREADING * f32(math.log10(f64(rr))) + ABS_COEFF * rr
}

player_SL :: proc(e: ^Entity) -> f32 {
	kn := e.speed / MPS_PER_KNOT
	sl := 95.0 + 1.5 * kn
	if e.depth <= PERISCOPE_DEPTH { sl += 5.0 }
	sl += player_noise_boost
	return sl
}

acoustic_sl :: proc(e: ^Entity) -> f32 {
	switch e.kind {
	case .EnemyShip:        return SHIP_SL + (e.speed - SHIP_SPEED) / SHIP_SPEED * 6.0
	case .EnemySub:         return e.source_level
	case .Whale:            return WHALE_SL
	case .Torpedo:          return TORPEDO_SL
	case .Noisemaker:       return e.source_level
	case .PlayerSub:        return player_SL(e)
	case .Helo:             return 0
	case .FriendlyAircraft: return 0
	case .SonarBuoy:        return 0
	case .AirToShipMissile: return 0
	case .AirToAirMissile:  return 0
	case .SubToShipMissile, .SubToAirMissile: return e.source_level
	}
	return 0
}

is_acoustic :: proc(k: EntityKind) -> bool {
	return k == .EnemyShip || k == .EnemySub || k == .Whale || k == .Torpedo || k == .Noisemaker
}

classify :: proc(e: ^Entity, precise: bool) -> string {
	if precise {
		switch e.kind {
		case .EnemyShip:        return "Enemy surface combatant"
		case .EnemySub:         return "Enemy submarine"
		case .Helo:             return "ASW helicopter"
		case .FriendlyAircraft: return "Friendly MPA"
		case .Whale:            return "Whale (biological)"
		case .Torpedo:          return "Torpedo (inbound!)"
		case .SonarBuoy:        return "Sonobuoy"
		case .AirToShipMissile: return "Anti-ship missile"
		case .AirToAirMissile:  return "Air-to-air missile"
		case .Noisemaker:       return "NoiseMaker decoy"
		case .PlayerSub:        return "Own SSN"
			case .SubToShipMissile: return "Tomahawk (sub-launched)"
			case .SubToAirMissile: return "Sub-to-air missile"
		}
	}
	switch e.kind {
	case .EnemyShip:        return "Surface contact (loud)"
	case .EnemySub:         return "Sub contact (quiet)"
	case .Helo:             return "Air contact (rotor)"
	case .FriendlyAircraft: return "Friendly aircraft"
	case .Whale:            return "Biological (whale)"
	case .Torpedo:          return "Weapon — torpedo!"
	case .SonarBuoy:        return "Sonobuoy"
	case .AirToShipMissile: return "Anti-ship missile"
	case .AirToAirMissile:  return "Air-to-air missile"
	case .Noisemaker:       return "Unknown contact"
	case .PlayerSub:        return "Own submarine"
		case .SubToShipMissile: return "Tomahawk (sub-launched)"
		case .SubToAirMissile: return "Sub-to-air missile"
	}
	return "Unknown contact"
}

base_contact :: proc(e: ^Entity) -> Contact {
	p := player()
	c: Contact
	c.id = e.id
	c.kind_est = e.kind
	c.true_bearing = bearing_to(p.pos, e.pos)
	c.rel_bearing = angle_norm(c.true_bearing - p.heading)
	c.pan = clamp(angle_norm(c.true_bearing - cmd.sonar_bearing) / PI, -1, 1)
	c.class_text = classify(e, false)
	switch e.kind {
	case .EnemyShip:        c.voice_kind = .Contact; c.voice_freq = clamp(30 + (e.speed / MPS_PER_KNOT) * 2, 30, 140)
	case .EnemySub:         c.voice_kind = .Contact; c.voice_freq = clamp(30 + (e.speed / MPS_PER_KNOT) * 3, 30, 120)
	case .Whale:            c.voice_kind = .Whale;   c.voice_freq = 200.0
	case .Torpedo:          c.voice_kind = .Contact; c.voice_freq = 120.0
	case .Noisemaker:       c.voice_kind = .Contact; c.voice_freq = 60.0
	case .Helo:             c.voice_kind = .Helo;    c.voice_freq = 18.0
	case .SonarBuoy:        c.voice_kind = .Contact; c.voice_freq = 50.0
	case .PlayerSub:        c.voice_kind = .None
	case .FriendlyAircraft: c.voice_kind = .None
	case .AirToShipMissile: c.voice_kind = .None
	case .AirToAirMissile:  c.voice_kind = .None
	case .SubToShipMissile, .SubToAirMissile: c.voice_kind = .None
	}
	c.audio_on = e.kind == .EnemyShip || e.kind == .EnemySub || e.kind == .Whale || e.kind == .Torpedo || e.kind == .Noisemaker || e.kind == .Helo
	return c
}

push_contact :: proc(c: Contact) {
	for i in 0..<frame_contact_count {
		ex := &frame_contacts[i]
		if ex.id == c.id {
			ex.by_passive = ex.by_passive || c.by_passive
			ex.by_active  = ex.by_active  || c.by_active
			ex.by_esm     = ex.by_esm     || c.by_esm
			ex.by_visual  = ex.by_visual  || c.by_visual
			ex.threat     = ex.threat     || c.threat
			if c.has_range { ex.has_range = true; ex.range = c.range }
			ex.loudness = max(ex.loudness, c.loudness)
			if c.by_active || c.by_visual { ex.class_text = c.class_text; ex.kind_est = c.kind_est }
			ex.audio_on = ex.audio_on || c.audio_on
			return
		}
	}
	if frame_contact_count < MAX_TRACKS {
		frame_contacts[frame_contact_count] = c
		frame_contact_count += 1
	}
}

do_player_ping :: proc() {
	p := player()
	if p == nil { return }
	audio_ping(0.0, 1.0, 0.0, false)
	player_noise_boost = 30.0
	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if !e.active || e.id == p.id { continue }
		if !is_acoustic(e.kind) || e.team == .Player { continue }
		r := vdist(p.pos, e.pos)
		if r > PING_RANGE { continue }
		c := base_contact(e)
		c.by_active = true
		c.has_range = true
		c.range = r
		c.class_text = classify(e, true)
		c.loudness = clamp01(1.0 - r / PING_RANGE) * 0.85 + 0.15
		c.audio_on = true
		push_contact(c)
		delay := 2.0 * r / SOUND_SPEED
		gain := clamp01(1.0 - r / PING_RANGE) * 0.8 + 0.1
		audio_ping(c.pan, gain, delay, true)
	}
	for i in 0..<MAX_ENTITIES {
		en := &entities[i]
		if !en.active || en.team != .Enemy { continue }
		r := vdist(p.pos, en.pos)
		if r > PING_RANGE * 1.5 { continue }
		en.alerted = true
		en.player_known = true
		en.player_brg = bearing_to(en.pos, p.pos)
		en.player_range = r
		en.last_player_seen = sim_time
	}
	add_message("ACTIVE SONAR — ping transmitted.", .Info)
}

update_tracks :: proc() {
	for i in 0..<frame_contact_count {
		c := &frame_contacts[i]
		found := false
		for j in 0..<MAX_TRACKS {
			t := &tracks[j]
			if t.active && t.id == c.id {
				t.true_bearing = c.true_bearing
				t.rel_bearing = c.rel_bearing
				if c.has_range { t.range = c.range; t.has_range = true }
				t.last_seen = sim_time
				t.threat = c.threat
				e := entity_by_id(c.id)
				if e != nil { t.team = e.team; t.depth_est = e.depth }
				if (c.by_active || c.by_visual) && e != nil {
					t.kind_est = c.kind_est
					t.class_text = c.class_text
					t.conf = min(1.0, t.conf + 0.2)
					t.course_est = e.heading
					t.speed_est = e.speed / MPS_PER_KNOT
				}
				found = true
				break
			}
		}
		if !found {
			for j in 0..<MAX_TRACKS {
				t := &tracks[j]
				if !t.active {
					t.active = true
					t.id = c.id
					t.true_bearing = c.true_bearing
					t.rel_bearing = c.rel_bearing
					t.range = c.range
					t.has_range = c.has_range
					t.last_seen = sim_time
					t.threat = c.threat
					t.conf = 0.3
					t.kind_est = c.kind_est
					t.class_text = c.class_text
					t.course_est = -1
					t.speed_est = -1
					if e2 := entity_by_id(c.id); e2 != nil { t.team = e2.team; t.depth_est = e2.depth }
					break
				}
			}
		}
	}
	for j in 0..<MAX_TRACKS {
		t := &tracks[j]
		if t.active && sim_time - t.last_seen > 45.0 {
			t.active = false
			add_message(msg("Lost contact: ", t.class_text), .Warn)
		}
	}
}

assess_threat :: proc() {
	level := f32(0.0)
	text := ""
	p := player()
	for i in 0..<frame_contact_count {
		c := &frame_contacts[i]
		if c.threat { level = max(level, 0.85); text = "INBOUND MISSILE — ESM CONTACT" }
		if c.kind_est == .Torpedo {
			e := entity_by_id(c.id)
			if e != nil && e.team == .Enemy {
				if c.has_range && c.range < 9000 {
					level = max(level, 0.95); text = "TORPEDO INBOUND — HARD TURN!"
				} else {
					level = max(level, 0.55)
					if text == "" { text = "TORPEDO IN THE WATER" }
				}
			}
		}
		if c.kind_est == .EnemyShip && p != nil && p.depth <= PERISCOPE_DEPTH {
			if c.has_range && c.range < SHIP_ASM_RANGE {
				level = max(level, 0.6)
				if text == "" { text = "SURFACE SHIP HAS YOU — GO DEEP" }
			}
		}
	}
	threat_level = level
	threat_text = text
	freq := f32(700.0)
	if level > 0.7 { freq = f32(950.0) }
	audio_set_threat(level, freq)
}

sensor_update :: proc(dt: f32) {
	frame_contact_count = 0
	p := player()
	if p == nil { return }

	// passive acoustic
	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if !e.active || e.id == p.id { continue }
		if !is_acoustic(e.kind) || e.team == .Player { continue }
		sl := acoustic_sl(e)
		if sl <= 0 { continue }
		r := vdist(p.pos, e.pos)
		floor := PLAYER_PASSIVE_FLOOR
		if cmd.towed_array && p.speed > TOWED_STREAM_SPEED { floor -= TOWED_NOISE_RELIEF }
		steer_rel := angle_norm(bearing_to(p.pos, e.pos) - cmd.sonar_bearing)
		ad := math.abs(steer_rel)
			cone := clamp(1.0 - ad/SONAR_CONE_HALF, 0.0, 1.0)
			steer := cone * SONAR_STEER_BONUS
			if cmd.towed_array && p.speed > TOWED_STREAM_SPEED { steer += cone * TOWED_DETECT_BONUS }
		sig := (sl - tl(r)) - floor + steer
		if sig <= 0 { continue }
		c := base_contact(e)
		c.by_passive = true
		c.signal = sig
		c.loudness = clamp01(0.12 + sig / 35.0)
		push_contact(c)
	}

	// ESM (continuous emitters: helos radar, missile seekers)
	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if !e.active || e.id == p.id { continue }
		if e.kind == .Helo {
			r := vdist(p.pos, e.pos)
			if r > ESM_RANGE { continue }
			c := base_contact(e)
			c.by_esm = true
			c.range = r; c.has_range = true
			c.loudness = clamp01(1 - r / ESM_RANGE) * 0.5 + 0.1
			push_contact(c)
		} else if e.kind == .AirToShipMissile || e.kind == .AirToAirMissile {
			r := vdist(p.pos, e.pos)
			if r > ESM_RANGE { continue }
			c := base_contact(e)
			c.by_esm = true
			c.range = r; c.has_range = true
			c.threat = true
			c.audio_on = false
			push_contact(c)
		}
	}

	// visual (periscope / surfaced)
	if p.depth <= PERISCOPE_DEPTH + 0.5 {
		for i in 0..<MAX_ENTITIES {
			e := &entities[i]
			if !e.active || e.id == p.id { continue }
			if e.depth > 1 && e.altitude <= 0 { continue }
			r := vdist(p.pos, e.pos)
			if r > VISUAL_RANGE { continue }
			c := base_contact(e)
			c.by_visual = true
			c.range = r; c.has_range = true
			c.loudness = max(c.loudness, clamp01(1 - r / VISUAL_RANGE) * 0.4 + 0.1)
			push_contact(c)
		}
	}

	if ping_requested {
		do_player_ping()
		ping_requested = false
	}

	// friendly datalink intel (MPA / own sonobuoys)
	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if !e.active || e.intel_timer <= 0 { continue }
		e.intel_timer -= dt
		c := base_contact(e)
		c.by_visual = true
		c.range = vdist(p.pos, e.pos)
		c.has_range = true
		c.loudness = max(c.loudness, 0.5)
		push_contact(c)
	}

	update_tracks()
	assess_threat()
	audio_update_contacts(frame_contacts[:frame_contact_count])
}
