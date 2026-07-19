package main

// ============================================================================
//  BIG EARS FROM THE DEEP — configuration & plausible naval / acoustic constants
//  All distances in METERS, speeds in m/s internally (display in knots).
// ============================================================================

import "core:math"

// ---- unit helpers ---------------------------------------------------------
MPS_PER_KNOT :: f32(0.514444)
NM            :: f32(1852.0)
SOUND_SPEED   :: f32(1500.0)   // speed of sound in seawater (m/s)

// ---- world ----------------------------------------------------------------
WORLD_MIN :: f32(-130000.0)
WORLD_MAX :: f32( 130000.0)

MAX_ENTITIES :: 256
MAX_VOICES   :: 64
MAX_TRACKS   :: 64
MAX_MESSAGES :: 24

// ---- acoustic / sonar model ----------------------------------------------
// Passive sonar equation (simplified, spherical spreading + tiny absorption):
//   RL = SL - TL,  TL = 20*log10(r) + ABS_COEFF*r
// Contact detected when  RL - NL + DI - DT > 0
//   i.e. RL > (NL - DI + DT)  == detection floor
AMBIENT_NOISE       :: f32(64.0)   // sea-state ~3 background (dB re 1 uPa)
PLAYER_DI           :: f32(12.0)   // hull array directivity index
PLAYER_DT_PASSIVE   :: f32(6.0)    // passive detection threshold
PLAYER_PASSIVE_FLOOR :: AMBIENT_NOISE - PLAYER_DI + PLAYER_DT_PASSIVE // 58 dB
SONAR_STEER_BONUS   :: f32(12.0)    // directional sonar-ear gain at the centre of the cone
TOWED_DETECT_BONUS  :: f32(10.0)   // towed hydrophone array passive sensitivity bonus
TOWED_NOISE_RELIEF  :: f32(8.0)    // towed array trails behind the screw -> less self-noise masking
TOWED_STREAM_SPEED  :: f32(2.0)    // must be moving to stream the array
SONAR_STEER_RATE    :: f32(35.0 * math.PI / 180.0)
TOWED_VIS_LEN       :: f32(3000.0) // drawn length of the towed array (world metres) on the map
TOWED_SPEED_FACTOR  :: f32(0.5)   // top speed is halved while the array is streamed behind the boat

// Enemy sensor floors
ENEMY_SHIP_FLOOR    :: f32(63.0)
ENEMY_SUB_FLOOR     :: f32(60.0)
BUOY_PASSIVE_FLOOR  :: f32(50.0)   // quiet hydrophone, good pre-amp

ABS_COEFF  :: f32(0.00003)         // absorption (dB/m, negligible at these ranges)
SPREADING :: f32(20.0)             // dB per decade of range (spherical)

// Player active sonar
PING_RANGE :: f32(20000.0)         // 20 km active hull sonar
PING_SL    :: f32(215.0)           // very loud transmit

// Enemy active sonars
SHIP_PING_RANGE :: f32(30000.0)    // 30 km
SHIP_PING_SL    :: f32(210.0)
HELO_PING_RANGE :: f32( 6000.0)    // dipping sonar
BUOY_PING_RANGE :: f32( 4000.0)

// ESM (emission detection) and visual (periscope) ranges
ESM_RANGE     :: f32(95000.0)      // detect active emitters by bearing
VISUAL_RANGE  :: f32(30000.0)      // periscope / surfaced optical sighting

// ---- player submarine performance ----------------------------------------
PLAYER_MAX_SPEED_SUB  :: f32(25.0 * MPS_PER_KNOT)   // ~25 kn submerged
PLAYER_MAX_SPEED_SURF :: f32(30.0 * MPS_PER_KNOT)   // ~30 kn surfaced
PLAYER_ACCEL          :: f32(0.35)                  // m/s^2
PLAYER_TURN_RATE      :: f32(14.0 * math.PI / 180.0)             // rad/s at full rudder (fast enough to out-turn a torpedo)
PERISCOPE_DEPTH      :: f32(15.0)
MAX_DEPTH            :: f32(420.0)
CRASH_DIVE_DEPTH     :: f32(220.0)

// ---- enemy ship -----------------------------------------------------------
SHIP_SPEED        :: f32(18.0 * MPS_PER_KNOT)
SHIP_SL           :: f32(150.0)   // loud screw signature
SHIP_TURN_RATE    :: f32(1.6 * math.PI / 180.0)
SHIP_HELOS        :: 2            // embarked helos
SHIP_ASM_RANGE    :: f32(80000.0)

// ---- enemy diesel submarine ----------------------------------------------
ENEMY_SUB_SPEED   :: f32(18.0 * MPS_PER_KNOT)
ENEMY_SUB_SLOW    :: f32(6.0  * MPS_PER_KNOT)
ENEMY_SUB_SL_SLOW :: f32(108.0)
ENEMY_SUB_SL_FAST :: f32(132.0)
ENEMY_SUB_TURN    :: f32(2.4 * math.PI / 180.0)

// ---- ASW helicopter -------------------------------------------------------
HELO_SPEED        :: f32(110.0 * MPS_PER_KNOT)
HELO_TURN         :: f32(4.0 * math.PI / 180.0)
HELO_FUEL         :: f32(7200.0)  // seconds of endurance (~2 h)
HELO_ALT          :: f32(120.0)

// ---- friendly maritime patrol aircraft (MPA) -----------------------------
MPA_SPEED         :: f32(250.0 * MPS_PER_KNOT)
MPA_TURN          :: f32(2.0 * math.PI / 180.0)
MPA_ALT           :: f32(300.0)
MPA_FUEL          :: f32(21600.0)

// ---- whales ---------------------------------------------------------------
WHALE_SPEED       :: f32(4.0 * MPS_PER_KNOT)
WHALE_SL          :: f32(165.0)   // long-range low-frequency song
WHALE_COUNT       :: 5

// ---- torpedoes ------------------------------------------------------------
TORPEDO_SPEED     :: f32(55.0 * MPS_PER_KNOT)  // ~55 kn
TORPEDO_RANGE     :: f32(25000.0)
DECOY_ACQUIRE_RANGE :: f32(4000.0) // an active NoiseMaker within this range seduces an inbound torpedo
TORPEDO_TURN      :: f32(12.0 * math.PI / 180.0)
TORPEDO_SL        :: f32(160.0)
TORPEDO_KILL_R    :: f32(35.0)
TORPEDO_FUEL      :: f32(420.0)    // seconds

// ---- anti-ship missile (air/ship launched) -------------------------------
ASM_SPEED         :: f32(270.0)   // ~0.8 Mach sea-skimming
ASM_RANGE         :: f32(80000.0)
ASM_KILL_R        :: f32(25.0)
ASM_FUEL          :: f32(320.0)

// ---- air-to-air missile (e.g. AIM-9) --------------------------------------
AAM_SPEED         :: f32(850.0)   // ~Mach 2.5
AAM_RANGE         :: f32(22000.0)
AAM_KILL_R        :: f32(20.0)
AAM_FUEL          :: f32(35.0)

// ---- damage ---------------------------------------------------------------
TORPEDO_DMG   :: f32(100.0)
ASM_DMG       :: f32(70.0)
AAM_DMG       :: f32(100.0)

// Submarine-launched missiles (player)
SSL_SPEED    :: f32(250.0 * MPS_PER_KNOT) // Tomahawk sub-to-ship ~250 m/s
SSL_FUEL     :: f32(900.0)                // long endurance
SSL_RANGE    :: f32(220000.0)             // ~220 km
SSL_DMG      :: f32(70.0)
SSL_KILL_R   :: f32(40.0)
SSL_SL       :: f32(150.0)
SAM_SPEED    :: f32(420.0 * MPS_PER_KNOT) // sub-to-air ~Mach 1.3
SAM_FUEL     :: f32(100.0)
SAM_RANGE    :: f32(28000.0)              // ~28 km
SAM_DMG      :: f32(100.0)
SAM_KILL_R   :: f32(30.0)
SAM_SL       :: f32(150.0)
SONAR_CONE_HALF :: f32(35.0 * math.PI / 180.0) // half-angle of the directional sonar ear

// ---- scenario sizes -------------------------------------------------------
ENEMY_SHIPS   :: 3
ENEMY_SUBS    :: 2
