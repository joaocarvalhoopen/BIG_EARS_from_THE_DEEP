package main

// ============================================================================
//  Simulation: player control, enemy AI, weapons, events, win/lose
// ============================================================================

// helpers
pan_to :: proc(pos: Vec2) -> f32 {
	p := player()
	if p == nil { return 0 }
	return clamp(angle_norm(bearing_to(p.pos, pos) - p.heading) / PI, -1, 1)
}

clamp_to_world :: proc(e: ^Entity) {
	if e.pos.x < WORLD_MIN { e.pos.x = WORLD_MIN; e.heading = PI - e.heading }
	if e.pos.x > WORLD_MAX { e.pos.x = WORLD_MAX; e.heading = PI - e.heading }
	if e.pos.y < WORLD_MIN { e.pos.y = WORLD_MIN; e.heading = -e.heading }
	if e.pos.y > WORLD_MAX { e.pos.y = WORLD_MAX; e.heading = -e.heading }
	e.heading = angle_norm(e.heading)
}

move_entity :: proc(e: ^Entity, dt: f32) {
	e.pos = vadd(e.pos, vscale(heading_dir(e.heading), e.speed * dt))
	clamp_to_world(e)
}

random_patrol_point :: proc() -> Vec2 {
	return Vec2{ rand_range(WORLD_MIN * 0.8, WORLD_MAX * 0.8),
	             rand_range(WORLD_MIN * 0.8, WORLD_MAX * 0.8) }
}

weapon_max_speed :: proc(e: ^Entity) -> f32 {
#partial switch e.kind {
	case .Torpedo:          return TORPEDO_SPEED
	case .AirToShipMissile: return ASM_SPEED
	case .AirToAirMissile:  return AAM_SPEED
	case .SubToShipMissile: return SSL_SPEED
	case .SubToAirMissile:  return SAM_SPEED
	}
	return 0
}

enemy_passive_detects_player :: proc(e: ^Entity, floor: f32) -> bool {
	p := player()
	if p == nil { return false }
	r := vdist(e.pos, p.pos)
	return (player_SL(p) - tl(r) - floor) > 0
}

//  weapons
launch_torpedo :: proc(from: ^Entity, target_id: i32, team: Team) -> ^Entity {
	t := spawn_entity(.Torpedo, team, from.pos)
	if t == nil { return nil }
	t.team = team
	t.target = target_id
	t.heading = from.heading
	if tg := entity_by_id(target_id); tg != nil {
		t.heading = bearing_to(from.pos, tg.pos)
	}
	t.speed = TORPEDO_SPEED * 0.6
	t.depth = from.depth
	return t
}

launch_asm :: proc(from: ^Entity, target_id: i32) -> ^Entity {
	m := spawn_entity(.AirToShipMissile, from.team, from.pos)
	if m == nil { return nil }
	m.altitude = max(from.altitude, 60.0)
	m.target = target_id
	if tg := entity_by_id(target_id); tg != nil { m.heading = bearing_to(from.pos, tg.pos) }
	m.speed = ASM_SPEED * 0.5
	if target_id == player_id {
		add_message("ANTI-SHIP MISSILE LAUNCH DETECTED!", .Danger)
		audio_missile(pan_to(from.pos), 0.85, 0, true)
	}
	return m
}

launch_aam :: proc(from: ^Entity, target_id: i32) -> ^Entity {
	m := spawn_entity(.AirToAirMissile, from.team, from.pos)
	if m == nil { return nil }
	m.altitude = max(from.altitude, 120.0)
	m.target = target_id
	if tg := entity_by_id(target_id); tg != nil { m.heading = bearing_to(from.pos, tg.pos) }
	m.speed = AAM_SPEED * 0.5
	add_message("Air-to-air missile in flight.", .Warn)
	audio_missile(pan_to(from.pos), 0.7, 0, true)
	return m
}

launch_ssl :: proc(from: ^Entity, target_id: i32) -> ^Entity {
	m := spawn_entity(.SubToShipMissile, from.team, from.pos)
	if m == nil { return nil }
	m.altitude = max(from.altitude, 30.0)
	m.target = target_id
	if tg := entity_by_id(target_id); tg != nil { m.heading = bearing_to(from.pos, tg.pos) }
	m.speed = SSL_SPEED * 0.4
	audio_missile(pan_to(from.pos), 0.8, 0, true)
	add_message("TOMAHAWK launched — surface target.", .Good)
	return m
}

launch_sam :: proc(from: ^Entity, target_id: i32) -> ^Entity {
	m := spawn_entity(.SubToAirMissile, from.team, from.pos)
	if m == nil { return nil }
	m.altitude = max(from.altitude, 20.0)
	m.target = target_id
	if tg := entity_by_id(target_id); tg != nil { m.heading = bearing_to(from.pos, tg.pos) }
	m.speed = SAM_SPEED * 0.4
	audio_missile(pan_to(from.pos), 0.8, 0, true)
	add_message("Surface-to-air missile launched.", .Good)
	return m
}

detonate :: proc(e: ^Entity, pos: Vec2, hit: bool) {
	p := player()
	pan := f32(0.0)
	gain := f32(0.9)
	if p != nil {
		pan = pan_to(pos)
		gain = clamp01(1 - vdist(p.pos, pos)/40000.0)*0.8 + 0.15
	}
	audio_explosion(pan, gain, 0)
	e.active = false
}

apply_hit :: proc(target: ^Entity, weapon: EntityKind) {
	dmg := TORPEDO_DMG
	if weapon == .AirToShipMissile { dmg = ASM_DMG }
	if weapon == .AirToAirMissile { dmg = AAM_DMG }
	if weapon == .SubToShipMissile { dmg = SSL_DMG }
	if weapon == .SubToAirMissile  { dmg = SAM_DMG }
	target.hp -= dmg
	if target.hp <= 0 && target.active {
		detonate(target, target.pos, true)
		if target.kind == .PlayerSub { game_over(false); return }
		if target.team == .Enemy { kills += 1; score += 100; add_message(msg(classify(target, true), " destroyed."), .Good) }
		// friendly assets (e.g. the Noisemaker decoy) are simply destroyed - no game over
	}
}

weapon_update :: proc(e: ^Entity, dt: f32) {
	e.life -= dt
	if e.life <= 0 { detonate(e, e.pos, false); return }

	tg := entity_by_id(e.target)
	// a live player NoiseMaker (decoy) can seduce an incoming torpedo
	if e.kind == .Torpedo {
		bestd := DECOY_ACQUIRE_RANGE
		dec : ^Entity = nil
		for di in 0..<MAX_ENTITIES {
			d := &entities[di]
			if !d.active || d.kind != .Noisemaker || d.team != .Player { continue }
			if dd := vdist(e.pos, d.pos); dd < bestd { bestd = dd; dec = d }
		}
		if dec != nil { tg = dec }
		else if tg != nil && tg.kind == .Noisemaker && !tg.active { tg = entity_by_id(player_id) }
	}
	if tg != nil && tg.active {
		turn := TORPEDO_TURN
		if e.kind == .AirToShipMissile { turn = rad(3.0) }
		if e.kind == .AirToAirMissile { turn = rad(8.0) }
		e.heading = turn_toward(e.heading, bearing_to(e.pos, tg.pos), turn * dt)
	}
	e.speed = approach(e.speed, weapon_max_speed(e), 6.0 * dt)
	move_entity(e, dt)

	for i in 0..<MAX_ENTITIES {
		o := &entities[i]
		if !o.active || o.id == e.id || o.team == e.team { continue }
		valid := false
		if e.kind == .Torpedo {
			if o.kind == .PlayerSub {
				// once seduced by a decoy, the torpedo runs for the decoy and must not kill its own sub
				if !(tg != nil && tg.kind == .Noisemaker && tg.active) { valid = true }
			} else if o.kind == .EnemyShip || o.kind == .EnemySub || o.kind == .Whale || o.kind == .Noisemaker || o.kind == .SonarBuoy {
				valid = true
			}
		} else if e.kind == .AirToShipMissile && o.kind == .PlayerSub || o.kind == .EnemyShip {
			if o.kind == .PlayerSub && o.depth > PERISCOPE_DEPTH { continue }
			valid = true
		} else if e.kind == .AirToAirMissile && o.kind == .FriendlyAircraft || o.kind == .Helo {
			valid = true
		} else if e.kind == .SubToShipMissile && (o.kind == .EnemyShip || o.kind == .EnemySub) {
			valid = true
		} else if e.kind == .SubToAirMissile && o.kind == .Helo {
			valid = true
		}
		if !valid { continue }
		killr := TORPEDO_KILL_R
		if e.kind == .AirToShipMissile { killr = ASM_KILL_R }
		if e.kind == .AirToAirMissile  { killr = AAM_KILL_R }
		if e.kind == .SubToShipMissile { killr = SSL_KILL_R }
		if e.kind == .SubToAirMissile  { killr = SAM_KILL_R }
		if vdist(e.pos, o.pos) < killr {
			if e.kind == .Torpedo && o.kind == .Noisemaker {
				add_message("TORPEDO DECOYED - exploded on NoiseMaker!", .Good)
			}
			detonate(e, o.pos, true)
			apply_hit(o, e.kind)
			return
		}
	}
}

// player
update_player :: proc(dt: f32) {
	p := player()
	if p == nil { return }
	maxsp := PLAYER_MAX_SPEED_SUB
	if p.depth <= PERISCOPE_DEPTH { maxsp = PLAYER_MAX_SPEED_SURF }
	if cmd.towed_array { maxsp *= TOWED_SPEED_FACTOR } // streaming the array caps top speed to half
	target_speed := cmd.throttle * maxsp
	p.speed = approach(p.speed, target_speed, PLAYER_ACCEL * dt)
	turn := PLAYER_TURN_RATE * cmd.rudder * clamp(0.35 + p.speed / (0.3 * maxsp), 0, 1)
	p.heading = angle_norm(p.heading + turn * dt)
	p.depth = clamp(approach(p.depth, cmd.target_depth, 9.0 * dt), 0, MAX_DEPTH)
	move_entity(p, dt)
}

player_fire_torpedo :: proc() {
	p := player()
	if p == nil { return }
	target_id := cmd.selected_target
	if target_id < 0 {
		best := i32(-1); bestr := f32(1e9)
		for i in 0..<MAX_TRACKS {
			t := &tracks[i]
			if !t.active { continue }
			o := entity_by_id(t.id)
			if o == nil || o.team != .Enemy { continue }
			r := vdist(p.pos, o.pos)
			if r < bestr { bestr = r; best = t.id }
		}
		target_id = best
	}
	if target_id < 0 { add_message("No target — ping or mark a contact (TAB).", .Warn); return }
	if p.ammo_torps <= 0 { add_message("No torpedoes left.", .Warn); return }
	t := launch_torpedo(p, target_id, .Player)
	if t != nil {
		p.ammo_torps -= 1
		add_message("Torpedo fired — target locked.", .Good)
	}
}

player_fire_ssl :: proc() {
	p := player()
	if p == nil { return }
	target_id := cmd.selected_target
	if target_id < 0 {
		best := i32(-1); bestr := f32(1e9)
		for i in 0..<MAX_TRACKS {
			t := &tracks[i]
			if !t.active { continue }
			o := entity_by_id(t.id)
			if o == nil || o.team != .Enemy { continue }
			if o.kind != .EnemyShip && o.kind != .EnemySub { continue }
			r := vdist(p.pos, o.pos)
			if r < bestr { bestr = r; best = t.id }
		}
		target_id = best
	}
	if target_id < 0 { add_message("No surface/sub target.", .Warn); return }
	tg := entity_by_id(target_id)
	if tg == nil { return }
	if vdist(p.pos, tg.pos) > SSL_RANGE { add_message("Target out of Tomahawk range.", .Warn); return }
	if p.ammo_ssl <= 0 { add_message("No Tomahawk missiles left.", .Warn); return }
	m := launch_ssl(p, target_id)
	if m != nil { p.ammo_ssl -= 1; add_message("TOMAHAWK launched.", .Good) }
}

player_fire_sam :: proc() {
	p := player()
	if p == nil { return }
	target_id := cmd.selected_target
	if target_id < 0 {
		best := i32(-1); bestr := f32(1e9)
		for i in 0..<MAX_TRACKS {
			t := &tracks[i]
			if !t.active { continue }
			o := entity_by_id(t.id)
			if o == nil || o.team != .Enemy { continue }
			if o.kind != .Helo { continue }
			r := vdist(p.pos, o.pos)
			if r < bestr { bestr = r; best = t.id }
		}
		target_id = best
	}
	if target_id < 0 { add_message("No air target (helicopter).", .Warn); return }
	tg := entity_by_id(target_id)
	if tg == nil { return }
	if vdist(p.pos, tg.pos) > SAM_RANGE { add_message("Target out of SAM range.", .Warn); return }
	if p.ammo_sam <= 0 { add_message("No SAM left.", .Warn); return }
	m := launch_sam(p, target_id)
	if m != nil { p.ammo_sam -= 1; add_message("SAM launched.", .Good) }
}

player_fire :: proc() {
	switch cmd.weapon {
	case 0: player_fire_torpedo()
	case 1: player_deploy_buoy()
	case 2: player_deploy_noisemaker()
	case 3: player_fire_ssl()
	case 4: player_fire_sam()
	}
}

player_deploy_buoy :: proc() {
	p := player()
	if p == nil { return }
	if p.ammo_buoys <= 0 { add_message("No sonobuoys left.", .Warn); return }
	b := spawn_entity(.SonarBuoy, .Friendly, vadd(p.pos, vscale(heading_dir(p.heading), 2000)))
	if b != nil {
		b.buoy_type = 0
		b.relay_to = -1
		p.ammo_buoys -= 1
		add_message("Sonobuoy deployed — passive sonar extended.", .Info)
	}
}

player_deploy_noisemaker :: proc() {
	p := player()
	if p == nil { return }
	if p.ammo_decoy <= 0 { add_message("No decoys left.", .Warn); return }
	d := spawn_entity(.Noisemaker, .Player, vadd(p.pos, vscale(heading_dir(p.heading + PI), 500)))
	if d != nil {
		d.speed = 0
		d.heading = p.heading
		p.ammo_decoy -= 1
		add_message("NoiseMaker deployed astern.", .Info)
	}
}

// ---- enemy ship -----------------------------------------------------------
ship_ping :: proc(e: ^Entity) {
	p := player()
	if p == nil { return }
	r := vdist(e.pos, p.pos)
	audio_ping(pan_to(e.pos), clamp01(1 - r/(SHIP_PING_RANGE*2))*0.7 + 0.2, 0, false)
	if r < SHIP_PING_RANGE {
		e.alerted = true; e.player_known = true
		e.player_brg = bearing_to(e.pos, p.pos)
		e.player_range = r
		e.last_player_seen = sim_time
	}
}

deploy_enemy_buoy :: proc(e: ^Entity) {
	b := spawn_entity(.SonarBuoy, .Enemy, vadd(e.pos, vscale(heading_dir(e.heading), 3000)))
	if b != nil {
		b.buoy_type = 0
		b.relay_to = e.id
		add_message("Enemy deployed sonobuoy.", .Warn)
	}
}

launch_helo :: proc(ship: ^Entity) {
	h := spawn_entity(.Helo, .Enemy, ship.pos)
	if h != nil {
		h.home = ship.id
		h.heading = rand_heading()
		h.wp = vadd(ship.pos, Vec2{ rand_range(-25000, 25000), rand_range(-25000, 25000) })
		h.state = 0
		add_message("Enemy launched ASW helicopter.", .Warn)
	}
}

enemy_ship_ai :: proc(e: ^Entity, dt: f32) {
	e.ping_timer -= dt
	if e.ping_timer <= 0 {
		e.ping_timer = rand_range(15, 28)
		ship_ping(e)
	}
	e.buoy_timer -= dt
	if e.buoy_timer <= 0 {
		e.buoy_timer = rand_range(45, 95)
		deploy_enemy_buoy(e)
	}
	e.attack_timer -= dt

	if enemy_passive_detects_player(e, ENEMY_SHIP_FLOOR) {
		p := player()
		e.alerted = true; e.player_known = true
		e.player_brg = bearing_to(e.pos, p.pos)
		e.player_range = vdist(e.pos, p.pos)
		e.last_player_seen = sim_time
	}

	if e.player_known {
		p := player()
		// launch helo if capacity allows
		count := 0
		for i in 0..<MAX_ENTITIES {
			o := &entities[i]
			if o.active && o.kind == .Helo && o.home == e.id { count += 1 }
		}
		if count < SHIP_HELOS && e.attack_timer <= 0 {
			launch_helo(e)
			e.attack_timer = 90
		}
		// fire ASM at surfaced player
		if p != nil && p.depth <= PERISCOPE_DEPTH && e.player_range < SHIP_ASM_RANGE && e.ammo_asm > 0 {
			launch_asm(e, player_id)
			e.ammo_asm -= 1
		}
		if p != nil {
			e.heading = turn_toward(e.heading, bearing_to(e.pos, p.pos), SHIP_TURN_RATE * dt)
		}
		e.speed = SHIP_SPEED
	} else {
		if vdist(e.pos, e.wp) < 5000 { e.wp = random_patrol_point() }
		e.heading = turn_toward(e.heading, bearing_to(e.pos, e.wp), SHIP_TURN_RATE * dt)
		e.speed = SHIP_SPEED * 0.7
	}
	move_entity(e, dt)
}

// ---- enemy submarine ------------------------------------------------------
enemy_sub_ai :: proc(e: ^Entity, dt: f32) {
	kn := e.speed / MPS_PER_KNOT
	e.source_level = lerp(ENEMY_SUB_SL_SLOW, ENEMY_SUB_SL_FAST, clamp01((kn - 6.0) / (18.0 - 6.0)))

	if enemy_passive_detects_player(e, ENEMY_SUB_FLOOR) {
		p := player()
		e.alerted = true; e.player_known = true
		e.player_brg = bearing_to(e.pos, p.pos)
		e.player_range = vdist(e.pos, p.pos)
		e.last_player_seen = sim_time
	}

	if e.player_known && sim_time - e.last_player_seen < 20 {
		p := player()
		r := vdist(e.pos, p.pos)
		e.attack_timer -= dt
		if e.ammo_torps > 0 && e.attack_timer <= 0 && r < 12000 {
			launch_torpedo(e, player_id, .Enemy)
			e.ammo_torps -= 1
			e.attack_timer = 20
			add_message("Enemy submarine fired torpedo!", .Danger)
		}
		if p != nil { e.heading = turn_toward(e.heading, bearing_to(e.pos, p.pos), ENEMY_SUB_TURN * dt) }
		e.speed = approach(e.speed, ENEMY_SUB_SPEED, 0.3 * dt)
		e.depth = approach(e.depth, 120.0, 3.0 * dt)
	} else {
		if vdist(e.pos, e.wp) < 6000 { e.wp = random_patrol_point() }
		e.heading = turn_toward(e.heading, bearing_to(e.pos, e.wp), ENEMY_SUB_TURN * dt)
		e.speed = approach(e.speed, ENEMY_SUB_SLOW, 0.2 * dt)
		e.depth = approach(e.depth, 150.0, 2.0 * dt)
	}
	move_entity(e, dt)
}

// ASW helicopter
helo_ai :: proc(e: ^Entity, dt: f32) {
	e.fuel -= dt
	if e.fuel <= 0 {
		if home := entity_by_id(e.home); home != nil {
			e.heading = turn_toward(e.heading, bearing_to(e.pos, home.pos), HELO_TURN * dt)
			if vdist(e.pos, home.pos) < 2000 { e.active = false; return }
		}
		e.speed = HELO_SPEED
		move_entity(e, dt)
		return
	}

	if vdist(e.pos, e.wp) < 6000 { e.wp = random_patrol_point() }
	e.heading = turn_toward(e.heading, bearing_to(e.pos, e.wp), HELO_TURN * dt)

	e.ping_timer -= dt
	if e.ping_timer <= 0 {
		e.ping_timer = rand_range(8, 16)
		p := player()
		if p != nil {
			r := vdist(e.pos, p.pos)
			if r < HELO_PING_RANGE && p.depth > 0 {
				e.alerted = true; e.player_known = true
				e.player_brg = bearing_to(e.pos, p.pos)
				e.player_range = r
				e.last_player_seen = sim_time
			}
			if r < HELO_PING_RANGE * 3 {
				audio_ping(pan_to(e.pos), clamp01(1 - r/(HELO_PING_RANGE*3))*0.5 + 0.2, 0, false)
			}
		}
	}

	e.attack_timer -= dt
	if e.player_known && e.ammo_torps > 0 && e.attack_timer <= 0 {
		p := player()
		if p != nil && vdist(e.pos, p.pos) < 9000 {
			launch_torpedo(e, player_id, .Enemy)
			e.ammo_torps -= 1
			e.attack_timer = 10
			add_message("ASW helicopter attacked — torpedo in water!", .Danger)
		}
	}

	if e.ammo_aaa > 0 {
		for i in 0..<MAX_ENTITIES {
			o := &entities[i]
			if o.active && o.kind == .FriendlyAircraft {
				if vdist(e.pos, o.pos) < AAM_RANGE * 0.6 {
					launch_aam(e, o.id)
					e.ammo_aaa -= 1
					break
				}
			}
		}
	}

	e.speed = HELO_SPEED
	move_entity(e, dt)
}

// friendly MPA
mpa_ai :: proc(e: ^Entity, dt: f32) {
	e.fuel -= dt
	if e.fuel <= 0 { e.active = false; return }
	e.buoy_timer -= dt
	if e.buoy_timer <= 0 {
		e.buoy_timer = rand_range(35, 75)
		b := spawn_entity(.SonarBuoy, .Friendly, vadd(e.pos, vscale(heading_dir(e.heading), 1500)))
		if b != nil { b.buoy_type = 0; b.relay_to = -1 }
	}
	if vdist(e.pos, e.wp) < 8000 { e.wp = random_patrol_point() }
	e.heading = turn_toward(e.heading, bearing_to(e.pos, e.wp), MPA_TURN * dt)
	e.speed = MPA_SPEED
	move_entity(e, dt)

	for i in 0..<MAX_ENTITIES {
		o := &entities[i]
		if o.active && o.team == .Enemy && o.altitude <= 0 {
			if vdist(e.pos, o.pos) < VISUAL_RANGE {
				o.intel_timer = 12.0
			}
		}
	}
}

// whale
whale_ai :: proc(e: ^Entity, dt: f32) {
	e.timer -= dt
	if e.timer <= 0 {
		e.timer = rand_range(8, 20)
		e.heading += rand_range(-0.6, 0.6)
	}
	e.speed = approach(e.speed, WHALE_SPEED * rand_range(0.3, 1.0), 0.2 * dt)
	move_entity(e, dt)
}

// ---- sonobuoy -------------------------------------------------------------
buoy_update :: proc(e: ^Entity, dt: f32) {
	e.battery -= dt
	if e.battery <= 0 { e.active = false; return }
	if e.team == .Friendly {
		for i in 0..<MAX_ENTITIES {
			o := &entities[i]
			if o.active && o.team == .Enemy && is_acoustic(o.kind) {
				r := vdist(e.pos, o.pos)
				if (acoustic_sl(o) - tl(r) - BUOY_PASSIVE_FLOOR) > 0 { o.intel_timer = 12.0 }
			}
		}
	} else if e.team == .Enemy {
		p := player()
		if p != nil {
			r := vdist(e.pos, p.pos)
			if (player_SL(p) - tl(r) - BUOY_PASSIVE_FLOOR) > 0 {
				if owner := entity_by_id(e.relay_to); owner != nil {
					owner.alerted = true; owner.player_known = true
					owner.player_brg = bearing_to(owner.pos, p.pos)
					owner.player_range = vdist(owner.pos, p.pos)
					owner.last_player_seen = sim_time
				}
			}
		}
	}
	if e.buoy_type == 2 {
		e.ping_timer -= dt
		if e.ping_timer <= 0 {
			e.ping_timer = rand_range(20, 40)
			p := player()
			if p != nil {
				r := vdist(e.pos, p.pos)
				if r < BUOY_PING_RANGE * 4 {
					audio_buoy_ping(pan_to(e.pos), clamp01(1 - r/(BUOY_PING_RANGE*4))*0.5 + 0.2)
				}
			}
		}
	}
}

//  game over / win
game_over :: proc(win: bool) {
	if game_state != .Playing { return }
	game_state = .Won if win else .Lost
	if win { add_message("VICTORY — enemy force neutralised.", .Good) }
	else    { add_message("SS LOST — hull breach, all hands lost.", .Danger) }
}

// main step
sim_update :: proc(dt: f32) {
	if game_state != .Playing { return }
	sim_time += f64(dt)

	update_player(dt)
	player_noise_boost = approach(player_noise_boost, 0, 8.0 * dt)

	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if !e.active { continue }
		switch e.kind {
		case .EnemyShip:          enemy_ship_ai(e, dt)
		case .EnemySub:           enemy_sub_ai(e, dt)
		case .Helo:               helo_ai(e, dt)
		case .FriendlyAircraft:   mpa_ai(e, dt)
			case .PlayerSub, .Noisemaker:
		case .Whale:              whale_ai(e, dt)
		case .SonarBuoy:          buoy_update(e, dt)
		case .Torpedo, .AirToShipMissile, .AirToAirMissile, .SubToShipMissile, .SubToAirMissile: weapon_update(e, dt)
		}
	}

	enemy_left := 0
	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if e.active && e.team == .Enemy && e.kind == .EnemyShip || e.kind == .EnemySub || e.kind == .Helo { enemy_left += 1 }
	}
	if enemy_left == 0 { game_over(true) }
}
