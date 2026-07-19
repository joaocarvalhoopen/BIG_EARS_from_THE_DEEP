package main

// ============================================================================
//  World state: entities, contacts, tracks, messages, scenario setup
// ============================================================================

import "core:math"
import "core:math/rand"
import "core:fmt"

Team :: enum { Player, Enemy, Friendly, Neutral }

EntityKind :: enum {
	PlayerSub,
	EnemyShip,
	EnemySub,
	Helo,               // ASW helicopter (enemy)
	FriendlyAircraft,   // MPA
	Whale,
	SonarBuoy,
	Torpedo,
	AirToShipMissile,
	AirToAirMissile,
	SubToShipMissile,    // submarine-launched cruise missile (Tomahawk)
	SubToAirMissile,     // submarine-to-air missile (SAM)
	Noisemaker,         // player decoy
}

GameState :: enum { Playing, Paused, Won, Lost }

Entity :: struct {
	active:     bool,
	id:         i32,
	kind:       EntityKind,
	team:       Team,

	pos:        Vec2,
	heading:    f32,     // rad, 0=N cw
	speed:      f32,     // m/s along heading
	depth:      f32,     // submersion (m); 0 = surface
	altitude:   f32,     // height above sea (air units)

	hp:         f32,
	max_hp:     f32,

	source_level: f32,   // radiated noise (dB) — acoustic detectability

	// AI / weapon state
	state:      i32,
	target:     i32,     // entity id
	home:       i32,     // home ship id (helo)
	wp:         Vec2,     // current waypoint
	fuel:       f32,
	ammo_torps: i32,
	ammo_aaa:   i32,
	ammo_asm:   i32,
	ammo_buoys: i32,
	ammo_decoy: i32,
	ammo_ssl:    i32,
	ammo_sam:    i32,
	ping_timer: f32,
	buoy_timer: f32,
	attack_timer: f32,

	// sonar buoy specific
	buoy_type:  i32,     // 0 passive omni, 1 directional, 2 active
	battery:    f32,
	relay_to:   i32,     // ship id that receives buoy contacts

	// AI knowledge of the player
	alerted:      bool,
	player_known: bool,
	player_brg:   f32,   // last bearing to player
	player_range: f32,  // last estimated range to player
	last_player_seen: f64,
	intel_timer:  f32,   // >0 => friendly datalink has this contact

	// timers
	timer:      f32,
	born:       f32,
	life:       f32,     // max lifetime (s), <0 = infinite
	seed:       u32,
}

Contact :: struct {
	id:           i32,
	kind_est:     EntityKind,
	true_bearing: f32,
	rel_bearing:  f32,
	range:        f32,
	has_range:    bool,
	course_est:   f32,
	speed_est:    f32,   // knots
	class_text:   string,
	signal:       f32,   // dB excess
	loudness:     f32,   // 0..1
	pan:          f32,   // -1..1
	voice_kind:   VoiceKind,
	voice_freq:   f32,
	audio_on:     bool,
	by_passive:   bool,
	by_active:    bool,
	by_esm:       bool,
	by_visual:    bool,
	threat:       bool,
}

Track :: struct {
	active:       bool,
	id:           i32,        // = entity id
	true_bearing: f32,
	rel_bearing:  f32,
	range:        f32,
	has_range:    bool,
	course_est:   f32,
	speed_est:    f32,
	kind_est:     EntityKind,
	class_text:   string,
	conf:         f32,
	last_seen:    f64,
	team:         Team,
	depth_est:    f32,
	threat:       bool,
}

MessageKind :: enum { Info, Warn, Danger, Good }

Message :: struct {
	text: string,
	t:    f64,
	kind: MessageKind,
}

PlayerCmd :: struct {
	throttle:          f32,   // -1..1 ordered speed fraction
	rudder:            f32,   // -1..1
	target_depth:      f32,
	selected_target:   i32,   // entity id of targeted contact (-1 none)
	weapon:            int,   // 0 torpedo, 1 buoy, 2 decoy, 3 Tomahawk(SSL), 4 SAM
	active_armed:      bool,
	sonar_bearing:     f32,
	towed_array:       bool,
	time_compression:  f32,
}

// globals
entities:        [MAX_ENTITIES]Entity
next_id:         i32 = 1
player_id:       i32 = -1
sim_time:        f64 = 0.0
game_state:      GameState = .Playing
score:           int = 0
kills:           int = 0

frame_contacts:  [MAX_TRACKS]Contact
frame_contact_count: int = 0

tracks:          [MAX_TRACKS]Track

messages:        [MAX_MESSAGES]Message
msg_idx:         int = 0

cam_pos:         Vec2 = {0, 0}
cam_zoom:        f32 = 0.02   // pixels per meter

cmd:             PlayerCmd
player_noise_boost: f32 = 0.0   // transient radiated boost from active ping

// rng helpers
msg :: proc(a, b: string) -> string {
	return fmt.aprintf("%s%s", a, b)
}
rnd      :: proc() -> f32 { return f32(rand.uint32()) / 4294967295.0 }
rand_u32 :: proc() -> u32 { return rand.uint32() }
rand_range :: proc(a, b: f32) -> f32 { return a + (b - a) * rnd() }
rand_heading :: proc() -> f32 { return rnd() * TAU }

//  entity helpers
entity_by_id :: proc(id: i32) -> ^Entity {
	if id < 0 { return nil }
	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if e.active && e.id == id { return e }
	}
	return nil
}

player :: proc() -> ^Entity {
	return entity_by_id(player_id)
}

add_message :: proc(text: string, kind: MessageKind = .Info) {
	messages[msg_idx] = Message{ text = text, t = sim_time, kind = kind }
	msg_idx = (msg_idx + 1) % MAX_MESSAGES
}

@(private)
init_entity_stats :: proc(e: ^Entity) {
	switch e.kind {
	case .EnemyShip:
		e.max_hp = 100; e.hp = 100
		e.source_level = SHIP_SL
		e.speed = SHIP_SPEED
		e.ammo_asm = 4; e.ammo_torps = 4
		e.ping_timer = rand_range(5, 20)
		e.buoy_timer = rand_range(10, 40)
		e.depth = 0
	case .EnemySub:
		e.max_hp = 60; e.hp = 60
		e.source_level = ENEMY_SUB_SL_SLOW
		e.speed = ENEMY_SUB_SLOW
		e.ammo_torps = 4
		e.depth = rand_range(80, 200)
	case .Helo:
		e.max_hp = 30; e.hp = 30
		e.speed = HELO_SPEED
		e.altitude = HELO_ALT
		e.fuel = HELO_FUEL
		e.ammo_torps = 2; e.ammo_aaa = 2
		e.state = 0
	case .FriendlyAircraft:
		e.max_hp = 40; e.hp = 40
		e.speed = MPA_SPEED
		e.altitude = MPA_ALT
		e.fuel = MPA_FUEL
		e.buoy_timer = rand_range(15, 45)
	case .Whale:
		e.max_hp = 1; e.hp = 1
		e.source_level = WHALE_SL
		e.speed = WHALE_SPEED
	case .SonarBuoy:
		e.max_hp = 5; e.hp = 5
		e.battery = 6 * 3600.0
		e.source_level = 0
		e.depth = 0
	case .Torpedo:
		e.max_hp = 1; e.hp = 1
		e.source_level = TORPEDO_SL
		e.speed = TORPEDO_SPEED
		e.life = TORPEDO_FUEL
	case .AirToShipMissile:
		e.max_hp = 1; e.hp = 1
		e.speed = ASM_SPEED
		e.life = ASM_FUEL
	case .AirToAirMissile:
		e.max_hp = 1; e.hp = 1
		e.speed = AAM_SPEED
		e.life = AAM_FUEL
	case .SubToShipMissile:
		e.max_hp = 1; e.hp = 1
		e.speed = SSL_SPEED
		e.life = SSL_FUEL
		e.source_level = SSL_SL
	case .SubToAirMissile:
		e.max_hp = 1; e.hp = 1
		e.speed = SAM_SPEED
		e.life = SAM_FUEL
		e.source_level = SAM_SL
	case .Noisemaker:
		e.max_hp = 1; e.hp = 1
		e.source_level = 182.0
		e.life = 600.0
	case .PlayerSub:
		e.max_hp = 100; e.hp = 100
		e.speed = 0
		e.depth = PERISCOPE_DEPTH
		e.ammo_torps = 14
		e.ammo_buoys = 8
		e.ammo_decoy = 4
		e.ammo_ssl = 6
		e.ammo_sam = 8
	}
}

spawn_entity :: proc(kind: EntityKind, team: Team, pos: Vec2) -> ^Entity {
	for i in 0..<MAX_ENTITIES {
		e := &entities[i]
		if !e.active {
			e^ = Entity{}
			e.active = true
			e.id = next_id
			next_id += 1
			e.kind = kind
			e.team = team
			e.pos = pos
			e.heading = rand_heading()
			e.born = f32(sim_time)
			e.seed = rand_u32()
			e.target = -1
			e.home = -1
			init_entity_stats(e)
			return e
		}
	}
	return nil
}

clear_world :: proc() {
	for i in 0..<MAX_ENTITIES { entities[i].active = false }
	for i in 0..<MAX_TRACKS { tracks[i].active = false; frame_contacts[i].audio_on = false }
	for i in 0..<MAX_MESSAGES { messages[i].text = "" }
	next_id = 1
	player_id = -1
	sim_time = 0
	score = 0
	kills = 0
	msg_idx = 0
	frame_contact_count = 0
}

// ============================================================================
//  Scenario: the player's SSN vs an enemy surface action group + subs,
//  with whales, sonobuoys, ASW helos, friendly MPA and air engagements.
// ============================================================================
world_init :: proc() {
	clear_world()

	// Player SSN — start at periscope depth, north, slow
	p := spawn_entity(.PlayerSub, .Player, Vec2{0, -20000})
	player_id = p.id
	p.heading = 0.0
	p.speed = 0.0
	cam_pos = p.pos
	cam_zoom = 0.02

	// Enemy surface action group
	for i in 0..<ENEMY_SHIPS {
		b := rand_heading()
		r := rand_range(55000, 95000)
		pos := Vec2{f32(math.sin(f64(b)))*r, f32(math.cos(f64(b)))*r}
		s := spawn_entity(.EnemyShip, .Enemy, pos)
		s.heading = rand_heading()
		s.wp = Vec2{f32(math.sin(f64(s.heading)))*20000, f32(math.cos(f64(s.heading)))*20000}
	}

	// Enemy diesel submarines (quieter, closer)
	for i in 0..<ENEMY_SUBS {
		b := rand_heading()
		r := rand_range(25000, 55000)
		pos := Vec2{f32(math.sin(f64(b)))*r, f32(math.cos(f64(b)))*r}
		sub := spawn_entity(.EnemySub, .Enemy, pos)
		sub.heading = rand_heading()
		sub.wp = Vec2{f32(math.sin(f64(sub.heading)))*15000, f32(math.cos(f64(sub.heading)))*15000}
	}

	// Whales — wandering biological contacts
	for i in 0..<WHALE_COUNT {
		pos := Vec2{rand_range(WORLD_MIN*0.7, WORLD_MAX*0.7), rand_range(WORLD_MIN*0.7, WORLD_MAX*0.7)}
		spawn_entity(.Whale, .Neutral, pos)
	}

	// Friendly maritime patrol aircraft (gives air-to-air action & intel)
	m := spawn_entity(.FriendlyAircraft, .Friendly, Vec2{40000, 40000})
	m.heading = rand_heading()
	m.wp = m.pos

	add_message("SS Fleet Command: you are in command of SSN. Silent running.", .Good)
	add_message("Threat: enemy surface action group + diesel subs in the area.", .Warn)
	add_message("Put on headphones. Listen. The ocean will find them for you.", .Info)

	// reset command state
	cmd.throttle = 0
	cmd.rudder = 0
	cmd.target_depth = PERISCOPE_DEPTH
	cmd.selected_target = -1
	cmd.weapon = 0
	cmd.active_armed = false
	cmd.sonar_bearing = 0
	cmd.towed_array = false
	cmd.time_compression = 1
	cam_follow = true
}
