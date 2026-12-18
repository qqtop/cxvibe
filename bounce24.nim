
import std/[math, random, strutils, strformat]
import uirelays

# ----------------------------------------------------------------------------
# color helpers
# ----------------------------------------------------------------------------

type
  RGB = tuple[r, g, b: float]
  Vec2 = tuple[x, y: float]

proc mix(a, b: RGB; k: float): RGB =
  result.r = a.r + (b.r - a.r) * k
  result.g = a.g + (b.g - a.g) * k
  result.b = a.b + (b.b - a.b) * k

proc toColor(c: RGB): Color =
  color(uint8(clamp(c.r, 0.0, 255.0)),
        uint8(clamp(c.g, 0.0, 255.0)),
        uint8(clamp(c.b, 0.0, 255.0)))

proc smooth(k: float): float = k * k * (3.0 - 2.0 * k)

proc frac(x: float): float {.inline.} =
  ## Fractional part of x, always in [0, 1) -- some Nim math modules
  ## don't export frac(), so we provide our own.
  result = x - floor(x)

proc hash01(n: int): float {.inline.} =
  ## Deterministic 0..1 noise for scenery layouts.
  frac(abs(sin(float(n) * 12.9898 + 78.233)) * 43758.5453)

proc fastDelete[T](s: var seq[T]; i: int) {.inline.} =
  s[i] = s[^1]
  s.setLen(s.len - 1)

const
  White = (r: 255.0, g: 255.0, b: 255.0)
  Black = (r: 0.0,   g: 0.0,   b: 0.0)
  RedFlash = (r: 255.0, g: 70.0, b: 70.0)
  GoldStar = (r: 255.0, g: 214.0, b: 92.0)

# NEW IN 22: HSV machinery for hue rotation + rainbow effects

proc rgb2hsv(c: RGB): tuple[h, s, v: float] =
  let mx = max(c.r, max(c.g, c.b))
  let mn = min(c.r, min(c.g, c.b))
  let dd = mx - mn
  result.v = mx / 255.0
  result.s = if mx <= 0.0: 0.0 else: dd / mx
  if dd <= 0.0:
    result.h = 0.0
  else:
    let rN = c.r / 255.0
    let gN = c.g / 255.0
    let bN = c.b / 255.0
    if mx == c.r:
      result.h = (gN - bN) / dd
    elif mx == c.g:
      result.h = 2.0 + (bN - rN) / dd
    else:
      result.h = 4.0 + (rN - gN) / dd
    result.h /= 6.0
    if result.h < 0.0: result.h += 1.0

proc hsv2rgb(h, s, v: float): RGB =
  var hh = h - floor(h)              # wrap into [0, 1)
  if s <= 0.0:
    let val = v * 255.0
    return (r: val, g: val, b: val)
  let sext = hh * 6.0
  var i = int(sext) mod 6
  if i < 0: i += 6
  let f = sext - floor(sext)
  let p = v * (1.0 - s)
  let q = v * (1.0 - f * s)
  let tt = v * (1.0 - (1.0 - f) * s)
  let rgb01 = case i
    of 0: (v, tt, p)
    of 1: (q, v, p)
    of 2: (p, v, tt)
    of 3: (p, q, v)
    of 4: (tt, p, v)
    else: (v, p, q)
  result.r = rgb01[0] * 255.0
  result.g = rgb01[1] * 255.0
  result.b = rgb01[2] * 255.0

proc hueRotate(c: RGB; deg: float): RGB =
  ## Rotate a color's hue by deg degrees; grays come out unchanged.
  if abs(deg) < 0.001:
    return c
  let hsv = rgb2hsv(c)
  if hsv.s < 0.02:
    return c
  var h = hsv.h + deg / 360.0
  h -= floor(h)
  result = hsv2rgb(h, hsv.s, hsv.v)

# ----------------------------------------------------------------------------
# dreams: SIXTEEN vivid sky phases, cycling forever
# ----------------------------------------------------------------------------

# NEW: four ground styles, one per dream (mapped in SceneryFor)
type
  SceneryKind = enum
    scHills, scCity, scCrystals, scSpires

const
  PhaseCount = 16

  DreamNames: array[PhaseCount, string] = [
    "lagoon", "orchid", "ember", "galaxy", "candy", "abyss",
    "aurora", "jungle", "sakura", "reef", "neon", "sunrise",
    "volcano", "glacier", "bubble", "solar"
  ]

  SkyTop: array[PhaseCount, RGB] = [
    (r: 4.0,   g: 22.0,  b: 40.0),   # lagoon
    (r: 44.0,  g: 10.0,  b: 64.0),   # orchid
    (r: 54.0,  g: 14.0,  b: 28.0),   # ember
    (r: 8.0,   g: 8.0,   b: 38.0),   # galaxy
    (r: 32.0,  g: 8.0,   b: 38.0),   # candy
    (r: 4.0,   g: 14.0,  b: 30.0),   # abyss
    (r: 2.0,   g: 26.0,  b: 34.0),   # aurora: arctic night
    (r: 6.0,   g: 30.0,  b: 16.0),   # jungle: canopy dark
    (r: 52.0,  g: 16.0,  b: 44.0),   # sakura: plum dusk
    (r: 2.0,   g: 20.0,  b: 48.0),   # reef: deep water
    (r: 18.0,  g: 4.0,   b: 40.0),   # neon: synthwave night
    (r: 40.0,  g: 20.0,  b: 60.0),   # sunrise: violet pre-dawn
    (r: 10.0,  g: 4.0,   b: 8.0),    # volcano: charred night
    (r: 6.0,   g: 20.0,  b: 40.0),   # glacier: polar twilight
    (r: 40.0,  g: 10.0,  b: 60.0),   # bubble: soap-dark violet
    (r: 30.0,  g: 10.0,  b: 50.0)    # solar: corona shadow
  ]

  SkyMid: array[PhaseCount, RGB] = [
    (r: 18.0,  g: 84.0,  b: 108.0),
    (r: 128.0, g: 42.0,  b: 148.0),
    (r: 168.0, g: 58.0,  b: 48.0),
    (r: 68.0,  g: 44.0,  b: 122.0),
    (r: 178.0, g: 58.0,  b: 118.0),
    (r: 34.0,  g: 96.0,  b: 118.0),
    (r: 16.0,  g: 110.0, b: 86.0),   # aurora: boreal green
    (r: 30.0,  g: 110.0, b: 52.0),   # jungle: leafy emerald
    (r: 180.0, g: 80.0,  b: 140.0),  # sakura: blossom pink
    (r: 18.0,  g: 90.0,  b: 150.0),  # reef: ocean blue
    (r: 70.0,  g: 20.0,  b: 130.0),  # neon: electric violet
    (r: 200.0, g: 90.0,  b: 80.0),   # sunrise: burning rose
    (r: 120.0, g: 30.0,  b: 18.0),   # volcano: lava haze
    (r: 70.0,  g: 140.0, b: 190.0),  # glacier: steel ice
    (r: 150.0, g: 90.0,  b: 200.0),  # bubble: iridescent film
    (r: 200.0, g: 120.0, b: 50.0)    # solar: flare amber
  ]

  SkyBot: array[PhaseCount, RGB] = [
    (r: 78.0,  g: 190.0, b: 200.0),
    (r: 238.0, g: 128.0, b: 196.0),
    (r: 255.0, g: 158.0, b: 64.0),
    (r: 148.0, g: 132.0, b: 220.0),
    (r: 255.0, g: 150.0, b: 200.0),
    (r: 56.0,  g: 180.0, b: 190.0),
    (r: 150.0, g: 255.0, b: 200.0),  # aurora: glassy mint
    (r: 140.0, g: 220.0, b: 110.0),  # jungle: sunlit fronds
    (r: 255.0, g: 196.0, b: 222.0),  # sakura: petal cream
    (r: 90.0,  g: 220.0, b: 230.0),  # reef: lagoon shimmer
    (r: 255.0, g: 60.0,  b: 180.0),  # neon: magenta grid haze
    (r: 255.0, g: 200.0, b: 120.0),  # sunrise: molten gold
    (r: 255.0, g: 120.0, b: 30.0),   # volcano: eruption glow
    (r: 200.0, g: 235.0, b: 250.0),  # glacier: ice sheen
    (r: 255.0, g: 180.0, b: 240.0),  # bubble: pearl pink
    (r: 255.0, g: 230.0, b: 140.0)   # solar: white-hot gold
  ]

  AccentKeys: array[PhaseCount, RGB] = [
    (r: 96.0,  g: 255.0, b: 214.0),
    (r: 255.0, g: 120.0, b: 232.0),
    (r: 255.0, g: 172.0, b: 76.0),
    (r: 142.0, g: 168.0, b: 255.0),
    (r: 255.0, g: 186.0, b: 232.0),
    (r: 120.0, g: 228.0, b: 255.0),
    (r: 170.0, g: 255.0, b: 120.0),  # aurora: lime flare
    (r: 220.0, g: 255.0, b: 140.0),  # jungle: pollen yellow-green
    (r: 255.0, g: 170.0, b: 210.0),  # sakura: petal glow
    (r: 110.0, g: 255.0, b: 220.0),  # reef: coral aqua
    (r: 90.0,  g: 255.0, b: 200.0),  # neon: cyan laser
    (r: 255.0, g: 220.0, b: 150.0),  # sunrise: dawn amber
    (r: 255.0, g: 220.0, b: 90.0),   # volcano: magma spark
    (r: 150.0, g: 240.0, b: 255.0),  # glacier: glacial cyan
    (r: 160.0, g: 255.0, b: 230.0),  # bubble: soap shimmer
    (r: 255.0, g: 250.0, b: 200.0)   # solar: corona white
  ]

  # NEW: which ground style each dream wears
  SceneryFor: array[PhaseCount, SceneryKind] = [
    scHills, scCrystals, scSpires, scSpires, scCity, scCrystals,
    scHills, scHills, scCity, scCrystals, scCity, scSpires,
    scCrystals, scSpires, scCrystals, scCity
  ]

  DreamPeriod = 5.5     # seconds per dream phase (was 12; was 10)

type
  Dream = object
    skyTop, skyMid, skyBot: RGB
    accent: RGB
    name: string
    scenery: SceneryKind     # NEW

proc dreamAtPhase(phase: float): Dream =
  let seg = phase mod PhaseCount.float
  let i0 = int(seg) mod PhaseCount
  let i1 = (i0 + 1) mod PhaseCount
  let kf = smooth(seg - floor(seg))
  result.name = if kf < 0.5: DreamNames[i0] else: DreamNames[i1]
  result.skyTop = mix(SkyTop[i0], SkyTop[i1], kf)
  result.skyMid = mix(SkyMid[i0], SkyMid[i1], kf)
  result.skyBot = mix(SkyBot[i0], SkyBot[i1], kf)
  result.accent = mix(AccentKeys[i0], AccentKeys[i1], kf)
  result.scenery = SceneryFor[i0]

# ----------------------------------------------------------------------------
# floaters & friends
# ----------------------------------------------------------------------------

type
  ShapeKind = enum
    skTabbyCat, skBlackCat, skCreamCat, skCalicoCat, skSiameseCat, skGingerCat,
    skShibaDog, skDalmatian, skCorgiDog, skHuskyDog, skPoodle, skBeagle

  # six distinct flight personalities
  PathKind = enum
    pkDrift,    # classic wander + bob
    pkOval,     # elliptical orbit around a moving anchor
    pkFigure8,  # lissajous infinity loop
    pkZigzag,   # relentless back-and-forth shuttling
    pkDiver,    # hovers, then swoops down in sharp dives
    pkBouncer   # gravity ball: falls, squish-bounces off the ground

  Floater = object
    baseX, baseY: float
    sweepVx: float
    wanderVy: float
    ampY, freqY: float
    phase: float
    ampX, freqX: float
    pulseFreq: float
    blinkRate: float
    size: float
    rgb: RGB
    shape: ShapeKind
    mirrored: bool
    pos: Vec2
    curVy, prevVy: float
    lean: float
    spawnK: float
    rotation: float
    rotSpeed: float
    depth: float
    mR1, mR2: float
    ms1, ms2: float
    hitFlash: float
    path: PathKind
    zigVy: float
    gravVy: float
    dashT: float
    dashing: float
    golden: bool          # NEW IN 22: rare golden variant

  HitEvent = object
    t: float
    travel: float
    isHigh: bool

  Spark = object
    x, y, vx, vy: float
    life, maxLife: float
    rgb: RGB

  Sparkle = object
    x, y, vx, vy: float
    life, maxLife: float
    ph: float
    tw: float
    rgb: RGB

  Comet = object
    x, y, vx, vy: float
    life: float

  Star = object
    u, v, tw, ph: float
    drift: float
    sizeK: float
    rgb: RGB

  Cloud = object
    x, y: float
    r: float
    drift: float
    ph: float
    tint: int

  Ring = object
    x, y: float
    r, vr: float
    life, maxLife: float
    rgb: RGB

  Popup = object
    x, y: float
    life, maxLife: float
    rgb: RGB
    text: string

  Confetti = object
    x, y, vx, vy: float
    ph: float
    life, maxLife: float
    rgb: RGB

  BonusStar = object
    x, y, vx: float
    ph: float
    life: float

  Gem = object           # NEW IN 22: rainbow gem pickup
    x, y, vx, vy: float
    ph: float
    life: float

const
  NumFloaters = 12
  OddIdx = 11
  TrailMax = 90
  MaxEvents = 6
  NumStars = 190
  NumClouds = 16
  BaseHitsPerLevel = 10
  ComboWindow = 2.5
  VarietyBonusPts = 3
  DiscoveryBonusPts = 10
  BonusStarPts = 25
  GemPts = 40                # NEW: rainbow gem reward
  GoldenCritterBonus = 15    # NEW: golden pet reward
  GoldenChance = 0.12        # NEW: ~1 in 8 respawns turns gold
  FeverThreshold = 8         # NEW: combo needed to ignite fever
  FeverSeconds = 6.0         # NEW: fever duration
  PartySeconds = 6.0         # NEW: rainbow party duration
  PnlMargin = 0
  EdgePadX = 40.0
  EdgePadTop = 50.0
  EdgePadBot = 60.0

  StarTints: array[6, RGB] = [
    (r: 255.0, g: 236.0, b: 170.0),
    (r: 255.0, g: 200.0, b: 220.0),
    (r: 190.0, g: 225.0, b: 255.0),
    (r: 180.0, g: 255.0, b: 214.0),
    (r: 214.0, g: 190.0, b: 255.0),
    (r: 255.0, g: 250.0, b: 205.0)
  ]

  CloudTints: array[6, RGB] = [
    (r: 190.0, g: 120.0, b: 255.0),
    (r: 120.0, g: 200.0, b: 255.0),
    (r: 255.0, g: 140.0, b: 190.0),
    (r: 140.0, g: 255.0, b: 210.0),
    (r: 255.0, g: 190.0, b: 130.0),
    (r: 175.0, g: 255.0, b: 125.0)
  ]

  ConfettiTints: array[8, RGB] = [
    (r: 255.0, g: 90.0,  b: 120.0), (r: 255.0, g: 170.0, b: 60.0),
    (r: 255.0, g: 230.0, b: 90.0),  (r: 120.0, g: 255.0, b: 150.0),
    (r: 110.0, g: 200.0, b: 255.0), (r: 190.0, g: 130.0, b: 255.0),
    (r: 255.0, g: 130.0, b: 230.0), (r: 255.0, g: 255.0, b: 255.0)
  ]

  objRGBs: array[NumFloaters, RGB] = [
    (r: 244.0, g: 170.0, b: 92.0),
    (r: 132.0, g: 128.0, b: 162.0),
    (r: 250.0, g: 232.0, b: 198.0),
    (r: 244.0, g: 198.0, b: 160.0),
    (r: 236.0, g: 220.0, b: 198.0),
    (r: 246.0, g: 150.0, b: 78.0),
    (r: 232.0, g: 156.0, b: 84.0),
    (r: 248.0, g: 248.0, b: 252.0),
    (r: 240.0, g: 178.0, b: 96.0),
    (r: 196.0, g: 206.0, b: 228.0),
    (r: 248.0, g: 230.0, b: 210.0),
    (r: 228.0, g: 178.0, b: 122.0)
  ]

proc hitsForLevel(lvl: int): int = BaseHitsPerLevel + (lvl - 1) * 5

proc shapeName(k: ShapeKind): string =
  case k
  of skTabbyCat:   "tabby cat"
  of skBlackCat:   "black cat"
  of skCreamCat:   "cream cat"
  of skCalicoCat:  "calico"
  of skSiameseCat: "siamese"
  of skGingerCat:  "ginger cat"
  of skShibaDog:   "shiba"
  of skDalmatian:  "dalmatian"
  of skCorgiDog:   "corgi"
  of skHuskyDog:   "husky"
  of skPoodle:     "poodle"
  of skBeagle:     "beagle"

proc pathName(k: PathKind): string =
  case k
  of pkDrift:   "drift"
  of pkOval:    "orbit"
  of pkFigure8: "figure-8"
  of pkZigzag:  "zigzag"
  of pkDiver:   "diver"
  of pkBouncer: "bouncer"

var
  fts: array[NumFloaters, Floater]
  trails: array[NumFloaters, seq[Vec2]]
  stars: seq[Star]
  clouds: seq[Cloud]
  sparks: seq[Spark]
  sparkles: seq[Sparkle]
  comets: seq[Comet]
  rings: seq[Ring]
  popups: seq[Popup]
  confetti: seq[Confetti]
  bonuses: seq[BonusStar]
  gems: seq[Gem]               # NEW
  clicks: int = 0
  events: seq[HitEvent]
  lastReversal: float = 0.0
  nextComet: float = 3.0
  nextBonus: float = 12.0
  nextGem: float = 20.0        # NEW
  bonusCaught: int = 0
  gemsCaught: int = 0          # NEW

  fxBlink = 0.0
  fxPupilX = 0.0
  fxPupilY = 0.0

  score: int = 0
  scoreShown: float = 0.0
  hits: int = 0
  misses: int = 0
  combo: int = 0
  bestCombo: int = 0
  level: int = 1
  levelBase: int = 0
  lastHitT: float = -1.0
  reactionSum: float = 0.0
  reactionCount: int = 0
  bestReaction: float = 0.0
  levelFlash: float = 0.0
  hudPulse: float = 0.0
  nameFlash: float = 0.0
  lastNamedIdx: int = -1
  hoverIdx = -1
  missFlash = 0.0

  feverT: float = 0.0          # NEW: seconds of fever remaining
  partyT: float = 0.0          # NEW: seconds of rainbow party remaining
  hueShift: float = 0.0        # NEW: live palette rotation (degrees)
  nextParty: float = 45.0      # NEW: first rainbow party

  hitsBy: array[NumFloaters, int]
  lastHitIdx: int = -1
  varietyStreak: int = 0
  bestVarietyStreak: int = 0

  bg: seq[uint32]
  vigTable: seq[uint16]
  bgW, bgH: int
  bgSupported = true
  bgPulse: float = 0.0
  bgFlash: float = 0.0
  dreamPhase: float = 0.0
  lastDreamInt: int = 0
  paused = false
  mouseX, mouseY: int = -1
  mouseSeen = false
  mouseDust: float = 0.0
  fps: float = 0.0
  fpsFrames: int = 0
  fpsClock: float = 0.0
  lastBgMs: int = 0
  lastRenderMs: int = 0
  lastBlitMs: int = 0
  msBase, msClouds, msStars, msHills, msAurora: int = 0
  skyTick: int = 0

# ----------------------------------------------------------------------------
# spawning
# ----------------------------------------------------------------------------

proc pickPath: PathKind =
  ## Weighted random personality; drift stays the most common.
  let r = rand(0 .. 9)
  case r
  of 0, 1, 2: pkDrift
  of 3, 4:    pkOval
  of 5:       pkFigure8
  of 6, 7:    pkZigzag
  of 8:       pkDiver
  else:       pkBouncer

proc respawn(i: int; f: var Floater; w, h: int) =
  f.depth = rand(0.6 .. 1.2)
  let loX = EdgePadX
  let hiX = max(w.float - EdgePadX, loX + 1.0)
  let loY = EdgePadTop
  let hiY = max(h.float - EdgePadBot, loY + 1.0)
  f.baseX = rand(loX .. hiX)
  f.baseY = rand(loY .. hiY)
  let sgn = if f.mirrored: -1.0 else: 1.0
  f.sweepVx = rand(15.0 .. 35.0) * sgn * f.depth
  f.wanderVy = rand(-14.0 .. 14.0)
  f.ampY = rand(25.0 .. 60.0)
  f.freqY = rand(0.25 .. 0.55)
  f.phase = rand(TAU)
  f.ampX = rand(10.0 .. 30.0)
  f.freqX = rand(0.15 .. 0.40)
  f.pulseFreq = rand(0.2 .. 0.45)
  f.blinkRate = rand(0.12 .. 0.30)
  let bigDog = f.shape in {skShibaDog, skDalmatian, skHuskyDog, skCorgiDog}
  f.size = (if bigDog: 30.0 + rand(8.0) else: 25.0 + rand(9.0)) * f.depth
  f.pos = (x: f.baseX, y: f.baseY)
  f.curVy = 0.0
  f.prevVy = 0.0
  f.lean = 0.0
  f.spawnK = 0.0
  f.rotation = rand(TAU)
  f.rotSpeed = rand(0.4 .. 1.2) * (if rand(1.0) > 0.5: 1.0 else: -1.0)
  f.mR1 = f.size * (0.9 + rand(0.4))
  f.ms1 = rand(0.8 .. 2.0) * (if rand(1.0) > 0.5: 1.0 else: -1.0)
  f.mR2 = f.mR1 * 1.6
  f.ms2 = -f.ms1 * 0.6
  f.hitFlash = 0.0
  f.path = if i == OddIdx: pkDrift else: pickPath()
  f.zigVy = rand(90.0 .. 170.0) * (if rand(1.0) > 0.5: 1.0 else: -1.0)
  f.gravVy = 0.0
  f.dashT = rand(3.0 .. 8.0)
  f.dashing = 0.0
  # NEW IN 22: some pets come out golden
  f.golden = rand(1.0) < GoldenChance

proc reseatAll(w, h: int) =
  for i in 0..<NumFloaters:
    if fts[i].baseX < EdgePadX or
       fts[i].baseX > w.float - EdgePadX or
       fts[i].baseY < EdgePadTop or
       fts[i].baseY > h.float - EdgePadBot:
      respawn(i, fts[i], w, h)
    trails[i].setLen(0)

proc restartRun(w, h: int) =
  for i in 0..<NumFloaters:
    trails[i].setLen(0)
    respawn(i, fts[i], w, h)
    hitsBy[i] = 0
  score = 0; hits = 0; misses = 0
  scoreShown = 0.0
  combo = 0; bestCombo = 0; level = 1; levelBase = 0
  lastHitT = -1.0
  lastHitIdx = -1
  varietyStreak = 0; bestVarietyStreak = 0
  reactionSum = 0.0; reactionCount = 0
  bestReaction = 0.0
  levelFlash = 0.0
  nameFlash = 0.0; lastNamedIdx = -1
  hoverIdx = -1
  missFlash = 0.0
  bgPulse = 0.0; bgFlash = 0.6
  dreamPhase = 0.0
  lastDreamInt = 0
  bonusCaught = 0
  bonuses.setLen(0)
  confetti.setLen(0)
  events.setLen(0)
  lastReversal = 0.0
  nextBonus = 12.0
  # NEW IN 22 resets
  feverT = 0.0
  partyT = 0.0
  hueShift = 0.0
  gems.setLen(0)
  gemsCaught = 0
  nextGem = 20.0
  nextParty = 45.0

proc spawnSparks(x, y: float; rgb: RGB; count: int; power: float) =
  for n in 0..<count:
    let a = rand(TAU)
    let sp = rand(0.2 .. 1.0) * power
    let life = rand(0.5 .. 1.3)
    sparks.add(Spark(x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp,
                     life: life, maxLife: life, rgb: rgb))

proc spawnSparkles(x, y: float; rgb: RGB; count: int) =
  for n in 0..<count:
    let a = rand(TAU)
    let sp = rand(10.0 .. 60.0)
    let life = rand(0.7 .. 1.7)
    sparkles.add(Sparkle(x: x, y: y,
                         vx: cos(a) * sp, vy: sin(a) * sp - 14.0,
                         life: life, maxLife: life,
                         ph: rand(TAU), tw: rand(5.0 .. 10.0),
                         rgb: rgb))

proc spawnRing(x, y: float; rgb: RGB; vr: float) =
  rings.add(Ring(x: x, y: y, r: 4.0, vr: vr,
                 life: 0.9, maxLife: 0.9, rgb: rgb))

proc spawnPopup(x, y: float; text: string; rgb: RGB) =
  popups.add(Popup(x: x, y: y, life: 1.1, maxLife: 1.1, rgb: rgb, text: text))

proc spawnComet(w, h: int) =
  comets.add(Comet(
    x: rand(-80.0 .. w.float * 0.6),
    y: rand(-40.0 .. 40.0),
    vx: rand(180.0 .. 340.0),
    vy: rand(60.0 .. 130.0),
    life: rand(2.0 .. 3.2)))

proc spawnConfetti(w, h: int; count: int) =
  ## Paper shower from the top of the screen.
  for n in 0..<count:
    let life = rand(1.6 .. 3.2)
    confetti.add(Confetti(
      x: rand(0.0 .. w.float),
      y: rand(-40.0 .. -5.0),
      vx: rand(-40.0 .. 40.0),
      vy: rand(90.0 .. 190.0),
      ph: rand(TAU),
      life: life, maxLife: life,
      rgb: ConfettiTints[rand(low(ConfettiTints) .. high(ConfettiTints))]))

proc spawnBonusStar(w, h: int) =
  let sgn = if rand(1.0) > 0.5: 1.0 else: -1.0
  bonuses.add(BonusStar(
    x: if sgn > 0: -30.0 else: w.float + 30.0,
    y: rand(70.0 .. max(90.0, h.float - 160.0)),
    vx: rand(90.0 .. 150.0) * sgn,
    ph: rand(TAU),
    life: 14.0))

proc spawnGem(w, h: int) =
  ## NEW IN 22: rainbow gem weaving across the sky.
  let sgn = if rand(1.0) > 0.5: 1.0 else: -1.0
  gems.add(Gem(
    x: if sgn > 0: -30.0 else: w.float + 30.0,
    y: rand(80.0 .. max(100.0, h.float - 180.0)),
    vx: rand(70.0 .. 120.0) * sgn,
    vy: rand(-15.0 .. 15.0),
    ph: rand(TAU),
    life: 16.0))

proc initStars =
  stars.setLen(0)
  for n in 0..<NumStars:
    stars.add(Star(u: rand(1.0), v: rand(0.9),
                   tw: rand(0.5 .. 3.0), ph: rand(TAU),
                   drift: rand(-0.004 .. 0.004),
                   sizeK: rand(1.0),
                   rgb: StarTints[rand(low(StarTints) .. high(StarTints))]))

proc initClouds(w, h: int) =
  clouds.setLen(0)
  for n in 0..<NumClouds:
    clouds.add(Cloud(x: rand(w.float), y: rand(h.float * 0.7),
                     r: rand(30.0 .. 90.0),
                     drift: rand(-6.0 .. 6.0),
                     ph: rand(TAU),
                     tint: rand(low(CloudTints) .. high(CloudTints))))# ----------------------------------------------------------------------------
# motion -- the six flight paths, plus the dash action
# ----------------------------------------------------------------------------

proc update(f: var Floater; t, dt: float; w, h: int) =
  let botY = h.float - EdgePadBot
  # dash scheduler: every so often, zoom!
  f.dashT -= dt
  if f.dashT <= 0.0 and f.dashing <= 0.0:
    f.dashing = 0.45
    f.dashT = rand(4.0 .. 9.0)
    spawnSparks(f.pos.x, f.pos.y, mix(f.rgb, White, 0.5), 8, 120.0)
  # NEW IN 22: during a rainbow party everyone stays fired up
  if partyT > 0.0 and f.dashing <= 0.0 and f.dashT > 1.5:
    f.dashT = 1.5
  if f.dashing > 0.0:
    f.dashing -= dt
  let dashMul = if f.dashing > 0.0: 1.7 else: 1.0

  case f.path
  of pkDrift:
    f.baseX += f.sweepVx * dashMul * dt
    if f.baseX < -EdgePadX: f.baseX = w.float + EdgePadX
    if f.baseX > w.float + EdgePadX: f.baseX = -EdgePadX
    f.baseY += f.wanderVy * dt
    f.wanderVy += rand(-30.0 .. 30.0) * dt
    f.wanderVy = clamp(f.wanderVy, -22.0, 22.0)
    if f.baseY < EdgePadTop:
      f.baseY = EdgePadTop
      f.wanderVy = abs(f.wanderVy)
    if f.baseY > botY:
      f.baseY = botY
      f.wanderVy = -abs(f.wanderVy)
    let mir = if f.mirrored: -1.0 else: 1.0
    f.pos.x = f.baseX + sin(t * f.freqX * TAU + f.phase) * f.ampX * mir
    f.pos.y = f.baseY + sin(t * f.freqY * TAU + f.phase * 1.7) * f.ampY
    f.curVy = cos(t * f.freqY * TAU + f.phase * 1.7) *
              f.ampY * f.freqY * TAU * mir + f.wanderVy
  of pkOval:
    f.baseX += f.sweepVx * 0.5 * dashMul * dt
    if f.baseX < -EdgePadX: f.baseX = w.float + EdgePadX
    if f.baseX > w.float + EdgePadX: f.baseX = -EdgePadX
    let a = t * f.freqX * TAU * 1.6 + f.phase
    let mir = if f.mirrored: -1.0 else: 1.0
    f.pos.x = f.baseX + cos(a) * f.ampX * 2.0 * mir
    f.pos.y = f.baseY + sin(a) * f.ampY * 1.5
    f.curVy = cos(a) * f.ampY * 1.5 * f.freqX * TAU * 1.6
  of pkFigure8:
    f.baseX += f.sweepVx * 0.45 * dashMul * dt
    if f.baseX < -EdgePadX: f.baseX = w.float + EdgePadX
    if f.baseX > w.float + EdgePadX: f.baseX = -EdgePadX
    let a = t * f.freqY * TAU * 1.7 + f.phase
    let mir = if f.mirrored: -1.0 else: 1.0
    f.pos.x = f.baseX + sin(a) * f.ampX * 2.1 * mir
    f.pos.y = f.baseY + sin(a * 2.0) * f.ampY * 0.7
    f.curVy = cos(a * 2.0) * f.ampY * 0.7 * 2.0 * f.freqY * TAU * 1.7
  of pkZigzag:
    f.baseX += f.sweepVx * 1.5 * dashMul * dt
    if f.baseX < -EdgePadX: f.baseX = w.float + EdgePadX
    if f.baseX > w.float + EdgePadX: f.baseX = -EdgePadX
    f.baseY += f.zigVy * dashMul * dt
    if f.baseY < EdgePadTop:
      f.baseY = EdgePadTop
      f.zigVy = abs(f.zigVy)
    if f.baseY > botY:
      f.baseY = botY
      f.zigVy = -abs(f.zigVy)
    f.pos.x = f.baseX
    f.pos.y = f.baseY
    f.curVy = f.zigVy * dashMul
  of pkDiver:
    f.baseX += f.sweepVx * 0.8 * dashMul * dt
    if f.baseX < -EdgePadX: f.baseX = w.float + EdgePadX
    if f.baseX > w.float + EdgePadX: f.baseX = -EdgePadX
    let a = t * f.freqY * TAU + f.phase
    let dive = max(sin(a), 0.0)
    f.pos.x = f.baseX
    f.pos.y = f.baseY + dive * dive * f.ampY * 2.4
    f.curVy = sin(a) * cos(a) * f.ampY * 2.4 * f.freqY * TAU
  of pkBouncer:
    f.baseX += f.sweepVx * 1.1 * dashMul * dt
    if f.baseX < -EdgePadX: f.baseX = w.float + EdgePadX
    if f.baseX > w.float + EdgePadX: f.baseX = -EdgePadX
    f.gravVy += 240.0 * dt
    f.baseY += f.gravVy * dashMul * dt
    if f.baseY > botY:
      f.baseY = botY
      if abs(f.gravVy) > 40.0:
        # squishy landing puff
        spawnSparks(f.baseX, f.baseY, mix(f.rgb, White, 0.4), 5, 60.0)
      f.gravVy = -abs(f.gravVy) * 0.85 - 60.0
    if f.baseY < EdgePadTop:
      f.baseY = EdgePadTop
      f.gravVy = abs(f.gravVy)
    f.pos.x = f.baseX
    f.pos.y = f.baseY
    f.curVy = f.gravVy * dashMul

  let targetLean = clamp(f.curVy / 140.0, -1.0, 1.0)
  f.lean += (targetLean - f.lean) * clamp(dt * 6.0, 0.0, 1.0)
  if f.spawnK < 1.0:
    f.spawnK = min(1.0, f.spawnK + dt * 3.2)
  # dashes add wiggle to the spin
  f.rotation += f.rotSpeed * (if f.dashing > 0.0: 2.2 else: 1.0) * dt
  if f.hitFlash > 0.0: f.hitFlash -= dt

proc inResetButton(mx, my, w, h: int): bool =
  mx >= w - 96 and mx <= w - 12 and my >= h - 46 and my <= h - 12

proc resetTracking =
  events.setLen(0)
  lastReversal = 0.0

# ----------------------------------------------------------------------------
# critter drawing
# ----------------------------------------------------------------------------

proc drawTriangle(cx, cy, size: int; col: Color) =
  let h = max(size div 2, 1)
  for row in 0..<h:
    let w = (row * size) div h
    let yoff = h - row
    fillRect(rect(cx - w div 2, cy - yoff, w + 1, 2), col)

proc blk(cx, cy, w, h: int; c: RGB) {.inline.} =
  if w <= 0 or h <= 0: return
  fillRect(rect(cx, cy, w, h), toColor(c))

proc headBlock(cx, cy, size: int; c: RGB) =
  let h = size div 2
  blk(cx - h + 3, cy - h, size - 6, size, c)
  blk(cx - h, cy - h + 3, size, size - 6, c)

proc drawGlow(cx, cy, gw, gh: int; c: RGB) =
  const Rows = 9
  for i in 0..<Rows:
    let tt = (float(i) / float(Rows - 1)) * 2.0 - 1.0
    let ww = int(gw.float * sqrt(max(0.0, 1.0 - tt * tt)))
    let yy = cy + int(tt * gh.float * 0.5)
    blk(cx - ww div 2, yy, ww, max(gh div Rows, 1) + 1, c)

proc drawEyes(cx, cy, h: int; dark, glintC: RGB) =
  let ew = max(h div 4, 3)
  let eh = max(h div 3, 4)
  let off = max(h * 2 div 5, 4)
  if fxBlink > 0.6:
    blk(cx - off - ew div 2, cy + eh div 2, ew, 1, dark)
    blk(cx + off - ew div 2, cy + eh div 2, ew, 1, dark)
    return
  blk(cx - off - ew div 2, cy, ew, eh, glintC)
  blk(cx + off - ew div 2, cy, ew, eh, glintC)
  let pd = max(h div 10, 1)
  let pox = int(fxPupilX * float(max(ew div 2 - pd, 0)))
  let poy = int(fxPupilY * float(max(eh div 2 - pd, 0)))
  blk(cx - off - ew div 2 + max(ew div 2 - pd, 0) + pox,
      cy + max(eh div 2 - pd, 0) + poy,
      max(pd * 2, 2), max(pd * 2, 2), dark)
  blk(cx + off - ew div 2 + max(ew div 2 - pd, 0) + pox,
      cy + max(eh div 2 - pd, 0) + poy,
      max(pd * 2, 2), max(pd * 2, 2), dark)

proc drawCat(cx, cy, size: int; fur: RGB; style: ShapeKind) =
  let h = max(size div 2, 9)
  let s = h * 2
  let dark = mix(fur, Black, 0.52)
  let deeper = mix(fur, Black, 0.72)
  let light = mix(fur, White, 0.62)
  let pink = (r: 250.0, g: 150.0, b: 178.0)
  let top = cy - h
  let ear = max(h * 7 div 5, 10)
  let earY = top + h * 2 div 5
  drawTriangle(cx - h div 2, earY, ear, toColor(dark))
  drawTriangle(cx + h div 2, earY, ear, toColor(dark))
  blk(cx - h div 2 - max(h div 6, 2) div 2, top - h div 8,
      max(h div 6, 2), max(h div 4, 3), pink)
  blk(cx + h div 2 - max(h div 6, 2) div 2, top - h div 8,
      max(h div 6, 2), max(h div 4, 3), pink)
  headBlock(cx, cy, s + 4, deeper)
  headBlock(cx, cy, s, fur)
  case style
  of skTabbyCat, skGingerCat:
    for i in -1..1:
      blk(cx + i * (h div 3) - 1, top + h div 6, 3, max(h div 3, 3), dark)
  of skCalicoCat:
    blk(cx + h div 8, top + h div 8, h * 6 div 10, h div 3,
        mix(fur, Black, 0.36))
    blk(cx - h * 7 div 10, cy + h div 5, h div 3, h div 4,
        mix(fur, Black, 0.30))
  of skSiameseCat:
    blk(cx - h * 7 div 10, cy - h div 5, h * 7 div 5, h * 8 div 10,
        mix(fur, Black, 0.40))
  of skBlackCat:
    blk(cx - 2, top + 2, 4, 3, light)
    blk(cx - h div 3, cy + h div 3, h * 2 div 3, h div 3, light)
  else:
    discard
  let my = cy + h div 5
  let mw = max(h * 7 div 10, 8)
  blk(cx - mw div 2, my, mw, max(h div 4, 3), light)
  blk(cx - 1, my - 2, 3, 2, pink)
  blk(cx - 2, my + 2, 1, 2, dark)
  blk(cx + 2, my + 2, 1, 2, dark)
  drawEyes(cx, cy - h div 4, h, deeper, White)
  blk(cx - h * 3 div 5, cy + h div 8, 3, 2, mix(fur, pink, 0.55))
  blk(cx + h * 3 div 5, cy + h div 8, 3, 2, mix(fur, pink, 0.55))
  let wy = my + 1
  blk(cx - h + 2, wy, h div 2, 1, light)
  blk(cx + h div 2, wy, h div 2 - 2, 1, light)
  blk(cx - h + 4, wy + 3, h div 2 - 2, 1, light)
  blk(cx + h div 2 - 1, wy + 3, h div 2 - 1, 1, light)

proc drawDog(cx, cy, size: int; fur: RGB; style: ShapeKind) =
  let h = max(size div 2, 9)
  let s = h * 2
  let dark = mix(fur, Black, 0.48)
  let deeper = mix(fur, Black, 0.70)
  let light = mix(fur, White, 0.68)
  let pink = (r: 250.0, g: 148.0, b: 170.0)
  let top = cy - h
  let pricked = style in {skShibaDog, skCorgiDog, skHuskyDog}
  if pricked:
    let ear = max(h * 8 div 5, 10)
    let earY = top + h * 2 div 5
    drawTriangle(cx - h div 2, earY, ear, toColor(dark))
    drawTriangle(cx + h div 2, earY, ear, toColor(dark))
    blk(cx - h div 2 - max(h div 6, 2) div 2, top - h div 8,
        max(h div 6, 2), max(h div 4, 3), pink)
    blk(cx + h div 2 - max(h div 6, 2) div 2, top - h div 8,
        max(h div 6, 2), max(h div 4, 3), pink)
  else:
    let ew = max(h div 2, 5)
    blk(cx - h - ew div 2, top + h div 6, ew, h + h div 3, deeper)
    blk(cx + h - ew div 2, top + h div 6, ew, h + h div 3, deeper)
  headBlock(cx, cy, s + 4, deeper)
  headBlock(cx, cy, s, fur)
  case style
  of skDalmatian:
    blk(cx + h div 8, top + h div 6, h * 6 div 10, h * 5 div 10, deeper)
    blk(cx - h * 8 div 10, cy + h div 4, h div 3, h div 3, deeper)
  of skHuskyDog:
    blk(cx - h div 2, cy - h div 3, h div 2, h * 7 div 10, light)
    blk(cx + 1, cy - h div 3, h div 2, h * 7 div 10, light)
  of skCorgiDog:
    blk(cx - h div 8, top + 1, h div 4, h * 6 div 10, light)
  of skPoodle:
    blk(cx - h div 3, top - h div 3, h * 2 div 3, h div 2, light)
    blk(cx - h div 2, top - h div 8, h, h div 4, light)
  else:
    discard
  let my = cy + h div 5
  let mw = max(h * 8 div 10, 9)
  blk(cx - mw div 2, my, mw, max(h div 3, 4), light)
  blk(cx - 2, my - 2, 5, 3, deeper)
  blk(cx - 3, my + 2, 1, 2, dark)
  blk(cx + 3, my + 2, 1, 2, dark)
  if style in {skShibaDog, skBeagle, skPoodle, skCorgiDog}:
    blk(cx - 1, my + max(h div 3, 4), 3, max(h div 5, 2), pink)
  drawEyes(cx, cy - h div 4, h, deeper, White)
  if style in {skBeagle, skShibaDog}:
    blk(cx - h div 2 - 1, cy + h div 8, 2, 2, dark)
    blk(cx + h div 2 - 1, cy + h div 8, 2, 2, dark)

proc drawShape(kind: ShapeKind; cx, cy, size: int; rgb: RGB; angle: float;
               golden: bool) =
  discard angle
  # NEW IN 22: golden critters wear gilded fur
  var fur = rgb
  if golden:
    fur = mix(rgb, GoldStar, 0.55)
  case kind
  of skTabbyCat, skBlackCat, skCreamCat, skCalicoCat, skSiameseCat, skGingerCat:
    drawCat(cx, cy, size, fur, kind)
  else:
    drawDog(cx, cy, size, fur, kind)

# ----------------------------------------------------------------------------
# strip-rectangle fallback painters (drivers without RGBA)
# ----------------------------------------------------------------------------

proc drawSky(d: Dream; w, h: int) =
  const StripH = 6
  var y = 0
  while y < h:
    let k = float(y) / float(max(h, 1))
    let hh = if y + StripH <= h: StripH else: h - y
    let c = if k < 0.55:
              mix(d.skyTop, d.skyMid, smooth(k / 0.55))
            else:
              mix(d.skyMid, d.skyBot, smooth((k - 0.55) / 0.45))
    fillRect(rect(0, y, w, hh), toColor(c))
    inc y, StripH

proc drawMoonFallback(d: Dream; t: float; w, h: int) =
  let mcx = w.float * (0.76 + 0.03 * sin(t * 0.05))
  let mcy = h.float * (0.16 + 0.02 * sin(t * 0.07))
  let mr = min(w, h).float * 0.045
  drawGlow(int(mcx), int(mcy), int(mr * 4.4), int(mr * 4.4),
           mix(d.skyMid, d.accent, 0.22))
  drawGlow(int(mcx), int(mcy), int(mr * 2.8), int(mr * 2.8),
           mix(d.skyMid, White, 0.30))
  headBlock(int(mcx), int(mcy), int(mr * 1.7), mix(White, d.accent, 0.12))
  headBlock(int(mcx), int(mcy), int(mr * 1.3), mix(White, d.accent, 0.05))

proc hillProfile(u: float; layer: int; bgHf: float): float =
  let base = 0.34 + layer.float * 0.14
  let big = 0.030 + layer.float * 0.022
  let small = 0.012 + layer.float * 0.006
  result = bgHf * (base +
    sin(u * TAU * 2.0 + layer.float * 1.7) * big +
    sin(u * TAU * 5.0 + layer.float * 0.6) * small)

# NEW IN 22: fallback city skyline (drivers without RGBA)
proc drawCityFallback(d: Dream; t: float; w, h: int) =
  for layer in 0..<2:
    let colTop = mix(d.skyBot, Black, 0.58 - layer.float * 0.10)
    let bldW = if layer == 0: 26 else: 16
    let drift = int(t * (if layer == 0: 4.0 else: 9.0))
    let k0 = drift div bldW
    let count = w div bldW + 2
    for kk in 0..count:
      let bi = k0 + kk
      let bx = bi * bldW - drift
      let hh = 0.22 + 0.42 * hash01(bi * 13 + layer * 57)
      let bh = int(hh * float(h))
      fillRect(rect(bx, h - bh, bldW - 2, bh), toColor(colTop))
      if layer == 1:
        var wy = h - bh + 4
        while wy < h - 4:
          var wx = bx + 2
          while wx < bx + bldW - 4:
            if hash01(wx * 31 + wy * 17) > 0.45:
              fillRect(rect(wx, wy, 2, 2),
                       toColor(mix(d.accent, GoldStar, hash01(wx + wy))))
            wx += 4
          wy += 5

# NEW IN 22: fallback crystal peaks / spires (drivers without RGBA)
proc drawPeaksFallback(d: Dream; t: float; w, h: int) =
  for layer in 0..<2:
    let colTop = mix(d.skyBot, Black, 0.58 - layer.float * 0.12)
    let cell = if layer == 0: 34 else: 20
    let drift = int(t * (4.0 + layer.float * 7.0))
    let k0 = drift div cell
    let count = w div cell + 2
    for kk in 0..count:
      let ci = k0 + kk
      let bx = ci * cell - drift
      let peak = (0.34 + 0.44 * hash01(ci * 7 + layer * 41)) * float(h)
      let steps = 10
      for s in 0..<steps:
        let tri = 1.0 - abs((float(s) + 0.5) / float(steps) * 2.0 - 1.0)
        let colH = int(peak * tri)
        fillRect(rect(bx + s * (cell div steps), h - colH,
                      cell div steps + 1, colH), toColor(colTop))

proc drawHillsFallback(d: Dream; t: float; w, h: int) =
  # NEW IN 22: the dream picks the ground style
  if d.scenery == scCity:
    drawCityFallback(d, t, w, h)
    return
  if d.scenery == scCrystals or d.scenery == scSpires:
    drawPeaksFallback(d, t, w, h)
    return
  const Strip = 6
  for layer in 0..<3:
    let speed = 2.0 + layer.float * 6.0
    let colTop = mix(d.skyBot, Black, 0.55 - layer.float * 0.08)
    let rimC = mix(colTop, d.accent, 0.16 + bgPulse * 0.10)
    var x = 0
    while x < w:
      let u = (x.float + t * speed) / max(w, 1).float
      var y0 = int(hillProfile(u, layer, h.float))
      if layer == 2:
        let m = (x + int(t * speed)) mod 28
        if m <= 8 and ((x + int(t * speed)) div 28) mod 3 != 1:
          y0 -= (7 - abs(m - 4)) * 2
      y0 = clamp(y0, 0, h - 1)
      fillRect(rect(x, y0, Strip, h - y0), toColor(colTop))
      if layer == 2:
        fillRect(rect(x, y0, Strip, 2), toColor(rimC))
      inc x, Strip

proc drawClouds(skyMid: RGB; t: float; w, h: int) =
  for cl in clouds:
    let breathe = 0.55 + 0.45 * sin(t * 0.3 + cl.ph)
    let x = cl.x + t * cl.drift
    let cx = ((x mod w.float) + w.float) mod w.float
    let cy = cl.y + sin(t * 0.2 + cl.ph) * 6.0
    for ring in 0..<3:
      let rr = cl.r * (1.0 - ring.float * 0.28) * breathe
      if rr < 4.0: continue
      let c = mix(skyMid, CloudTints[cl.tint],
                  (0.30 - ring.float * 0.07) * breathe + 0.10)
      let steps = 7
      for i in 0..<steps:
        let a = TAU * float(i) / float(steps)
        let px = int(cx + cos(a) * rr * 0.55)
        let py = int(cy + sin(a) * rr * 0.35)
        let sz = int(rr * 0.55)
        if sz < 1: continue
        fillRect(rect(px - sz div 2, py - sz div 2, sz, sz), toColor(c))

proc drawStars(skyTop: RGB; t: float; w, h: int) =
  for s in stars:
    let tw = 0.5 + 0.5 * sin(t * s.tw + s.ph)
    let c = mix(skyTop, s.rgb, 0.30 + tw * 0.65)
    let sz = if tw > 0.80: 3 elif tw > 0.55: 2 else: 1
    fillRect(rect(int(s.u * w.float), int(s.v * h.float), sz, sz), toColor(c))

proc drawAurora(d: Dream; t: float; w, h: int) =
  for band in 0..<3:
    let baseY = h.float * (0.20 + band.float * 0.18)
    let speed = 0.35 + band.float * 0.22
    let translucency = 0.66 - band.float * 0.12
    let c = toColor(mix(d.accent, d.skyMid, translucency))
    var x = 0
    while x < w:
      let yy = baseY + sin(x.float * 0.015 + t * speed) * 26.0 +
               sin(x.float * 0.04 - t * speed * 0.7) * 10.0
      let hh = 22 + int(sin(x.float * 0.03 + t * speed * 1.3) * 12.0)
      fillRect(rect(x, int(yy), 10, hh), c)
      inc x, 10

# NEW IN 22: rainbow ribbons for the fallback painter too
proc drawRibbonsFallback(skyMid: RGB; t: float; w, h: int) =
  var x = 0
  while x < w:
    let nx = float(x) / float(max(w, 1))
    for band in 0..<3:
      let cy = h.float * (0.30 + band.float * 0.14) +
               sin(nx * 7.0 + t * (0.2 + band.float * 0.1) +
                   band.float * 2.1) * h.float * 0.05
      let rc = hsv2rgb(frac(nx * 0.9 + t * 0.02 + band.float * 0.33),
                       0.8, 1.0)
      let c = toColor(mix(skyMid, rc, 0.35))
      fillRect(rect(x, int(cy), 8, 7), c)
    inc x, 8

proc drawHorizonGlow(d: Dream; t: float; w, h: int) =
  let breathe = 0.75 + 0.25 * sin(t * 0.5)
  const Bands = 5
  for b in 0..<Bands:
    let bh = 10 + b * 5
    let k = (0.55 - b.float * 0.09) * breathe
    let c = toColor(mix(d.skyBot, d.accent, max(k, 0.05)))
    fillRect(rect(0, h - (Bands - b) * bh, w, bh + 2), c)

# ----------------------------------------------------------------------------
# living sky -- per-pixel procedural background
# ----------------------------------------------------------------------------

const BgShift = 0

proc bgPack(r, g, b: float): uint32 {.inline.} =
  uint32(clamp(r, 0.0, 255.0) + 0.5) shl 16 or
  uint32(clamp(g, 0.0, 255.0) + 0.5) shl 8 or
  uint32(clamp(b, 0.0, 255.0) + 0.5)

proc addPixel(i: int; r, g, b, k: float) {.inline.} =
  let v = bg[i]
  bg[i] = bgPack(float((v shr 16) and 0xFF) + r * k,
                 float((v shr 8) and 0xFF) + g * k,
                 float(v and 0xFF) + b * k)

proc ensureBg(w, h: int): bool =
  let nw = max(24, (w + (1 shl BgShift) - 1) shr BgShift)
  let nh = max(18, (h + (1 shl BgShift) - 1) shr BgShift)
  if nw != bgW or nh != bgH:
    result = true
    bgW = nw
    bgH = nh
    bg.setLen(nw * nh)
    vigTable.setLen(nw * nh)
    for y in 0..<nh:
      let ny = (float(y) + 0.5) / float(nh) * 2.0 - 1.0
      let row = y * nw
      for x in 0..<nw:
        let nx = (float(x) + 0.5) / float(nw) * 2.0 - 1.0
        let v = clamp(1.0 - 0.24 * (nx * nx + ny * ny), 0.52, 1.0)
        vigTable[row + x] = uint16(v * 256.0 + 0.5)

# NEW IN 22: parallax ground layer -- style picked by the dream
proc renderScenery(d: Dream; t, pulse: float) =
  let scale = float(1 shl BgShift)
  case d.scenery
  of scHills:
    for layer in 0..<3:
      let speed = 2.0 + layer.float * 6.0
      let colTop = mix(d.skyBot, Black, 0.55 - layer.float * 0.08)
      let crest = mix(colTop, d.accent, 0.14 + pulse * 0.10)
      let packedTop = bgPack(colTop.r, colTop.g, colTop.b)
      let packedCrest = bgPack(crest.r, crest.g, crest.b)
      for x in 0..<bgW:
        let u = (float(x) * scale + t * speed) / (float(bgW) * scale)
        var y0 = int(hillProfile(u, layer, float(bgH) * scale) / scale)
        if layer == 2:
          let m = (x + int(t * speed)) mod 28
          if m <= 8 and ((x + int(t * speed)) div 28) mod 3 != 1:
            y0 -= (7 - abs(m - 4)) * 2
        y0 = clamp(y0, 0, bgH - 1)
        for y in y0..<bgH:
          bg[y * bgW + x] = packedTop
        if layer == 2:
          bg[y0 * bgW + x] = packedCrest
  of scCity:
    for layer in 0..<2:
      let speed = if layer == 0: 3.0 else: 8.0
      let colTop = mix(d.skyBot, Black, 0.58 - layer.float * 0.10)
      let crest = mix(colTop, d.accent, 0.22 + pulse * 0.15)
      let packedTop = bgPack(colTop.r, colTop.g, colTop.b)
      let packedCrest = bgPack(crest.r, crest.g, crest.b)
      let bldW = if layer == 0: 16 else: 10
      let drift = int(t * speed)
      for x in 0..<bgW:
        let wx = x + drift
        let bi = wx div bldW
        let inB = wx mod bldW
        let hh = 0.24 + 0.46 * hash01(bi * 13 + layer * 57)
        var topY = int((1.0 - hh) * float(bgH))
        if inB == 0 and hash01(bi * 5 + layer * 11) < 0.25:
          topY = bgH                                 # alley gap
        topY = clamp(topY, 0, bgH)
        if topY < bgH:
          for y in topY..<bgH:
            bg[y * bgW + x] = packedTop
          bg[topY * bgW + x] = packedCrest
          if layer == 1 and inB == bldW div 2 and hash01(bi * 23) > 0.7:
            bg[max(topY - 2, 0) * bgW + x] = packedCrest   # antenna
          if layer == 1 and inB >= 2 and inB <= bldW - 3 and inB mod 3 != 0:
            var wy = topY + 3
            while wy < bgH - 2:
              if hash01(wx * 31 + wy * 17 + layer) > 0.42:
                let wc = mix(d.accent, GoldStar, hash01(wx * 3 + wy))
                let flick = 0.65 + 0.35 * sin(t * 2.0 + float(wy) * 0.9)
                addPixel(wy * bgW + x, wc.r, wc.g, wc.b, 1.1 * flick)
              wy += 4
  of scCrystals:
    for layer in 0..<2:
      let speed = 4.0 + layer.float * 7.0
      let colTop = mix(d.skyBot, Black, 0.50 - layer.float * 0.12)
      let crest = mix(colTop, d.accent, 0.30 + pulse * 0.20)
      let packedTop = bgPack(colTop.r, colTop.g, colTop.b)
      let packedCrest = bgPack(crest.r, crest.g, crest.b)
      let cell = if layer == 0: 26 else: 16
      let drift = int(t * speed)
      for x in 0..<bgW:
        let wx = x + drift
        let ci = wx div cell
        let f = float(wx mod cell) / float(cell)
        let peak = 0.34 + 0.44 * hash01(ci * 7 + layer * 41)
        let tri = 1.0 - abs(f * 2.0 - 1.0)
        let hh = peak * tri
        let topY = int((1.0 - hh) * float(bgH))
        if topY < bgH:
          for y in topY..<bgH:
            bg[y * bgW + x] = packedTop
          bg[topY * bgW + x] = packedCrest
          if layer == 1 and tri > 0.86:
            addPixel(topY * bgW + x, crest.r, crest.g, crest.b, 0.9)
  of scSpires:
    for layer in 0..<2:
      let speed = 5.0 + layer.float * 8.0
      let colTop = mix(d.skyBot, Black, 0.62 - layer.float * 0.14)
      let crest = mix(colTop, d.accent, 0.35 + pulse * 0.20)
      let packedTop = bgPack(colTop.r, colTop.g, colTop.b)
      let packedCrest = bgPack(crest.r, crest.g, crest.b)
      let cell = if layer == 0: 34 else: 20
      let drift = int(t * speed)
      let halfW = if layer == 0: 2 else: 1
      for x in 0..<bgW:
        let wx = x + drift
        let ci = wx div cell
        let inC = wx mod cell
        let dist = abs(inC - cell div 2)
        if dist <= halfW:
          let spireH = 0.40 + 0.38 * hash01(ci * 19 + layer * 7)
          let topY = clamp(int((1.0 - spireH) * float(bgH)), 0, bgH - 1)
          for y in topY..<bgH:
            bg[y * bgW + x] = packedTop
          bg[topY * bgW + x] = packedCrest
          if dist == 0:                       # glowing beacon tip
            let tipC = mix(d.accent, White,
                           0.45 + 0.35 * sin(t * 3.0 + float(ci)))
            addPixel(max(topY - 1, 0) * bgW + x, tipC.r, tipC.g, tipC.b, 1.3)

proc renderSkyPixels(d: Dream; t, pulse, flash: float) =
  let n = bg.len
  if n == 0: return
  let invW = 1.0 / float(bgW)
  let invH = 1.0 / float(bgH)
  let scale = float(1 shl BgShift)

  # ---- 1. gradient + horizon bloom + flash + vignette ----
  var secStart = getTicks()
  let horizonGain = 0.16 + 0.10 * sin(t * 0.7) + 0.22 * pulse
  for y in 0..<bgH:
    let k = (float(y) + 0.5) * invH
    var base =
      if k < 0.55: mix(d.skyTop, d.skyMid, smooth(k / 0.55))
      else: mix(d.skyMid, d.skyBot, smooth((k - 0.55) / 0.45))
    let hb = max(0.0, k - 0.70) / 0.30
    let glow = hb * hb * horizonGain
    base.r += d.accent.r * glow
    base.g += d.accent.g * glow
    base.b += d.accent.b * glow
    let lift = pulse * 0.10 + flash * 0.42
    let br = int(clamp(base.r + White.r * lift, 0.0, 255.0) + 0.5)
    let bgc = int(clamp(base.g + White.g * lift, 0.0, 255.0) + 0.5)
    let bbc = int(clamp(base.b + White.b * lift, 0.0, 255.0) + 0.5)
    let row = y * bgW
    for x in 0..<bgW:
      let v = int(vigTable[row + x])
      bg[row + x] = uint32((br * v + 128) shr 8) shl 16 or
                    uint32((bgc * v + 128) shr 8) shl 8 or
                    uint32((bbc * v + 128) shr 8)
  msBase = getTicks() - secStart
  secStart = getTicks()

  # ---- 2. nebula clouds ----
  for cl in clouds:
    let breathe = 0.55 + 0.45 * sin(t * 0.3 + cl.ph)
    let cx = cl.x / scale
    let cy = (cl.y + sin(t * 0.2 + cl.ph) * 6.0) / scale
    let rad = cl.r * breathe / scale
    if rad < 2.0: continue
    let tint = CloudTints[cl.tint]
    let amt = (0.20 + 0.12 * pulse) * breathe
    let x0 = max(0, int(cx - rad))
    let x1 = min(bgW - 1, int(cx + rad))
    let y0 = max(0, int(cy - rad))
    let y1 = min(bgH - 1, int(cy + rad))
    for yy in y0..y1:
      let dy = (float(yy) + 0.5 - cy) / rad
      let row = yy * bgW
      for xx in x0..x1:
        let dx = (float(xx) + 0.5 - cx) / rad
        let d2 = dx * dx + dy * dy
        if d2 < 1.0:
          let wgt = 1.0 - d2
          addPixel(row + xx, tint.r, tint.g, tint.b, wgt * wgt * amt)
  msClouds = getTicks() - secStart
  secStart = getTicks()

  # ---- 3. twinkling parallax starfield ----
  for s in stars:
    var u = s.u + t * s.drift
    u -= floor(u)
    let sx = clamp(int(u * float(bgW)), 0, bgW - 1)
    let sy = clamp(int(s.v * float(bgH)), 0, bgH - 1)
    let tw = 0.5 + 0.5 * sin(t * s.tw + s.ph)
    let k = (0.20 + 0.80 * tw) * (0.35 + 0.65 * s.sizeK) * (1.0 + 0.6 * pulse)
    let i = sy * bgW + sx
    addPixel(i, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.95)
    if tw > 0.92 and s.sizeK > 0.45:
      addPixel(i, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.35)
      if sx > 0: addPixel(i - 1, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.3)
      if sx < bgW - 1: addPixel(i + 1, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.3)
      if sy > 0: addPixel(i - bgW, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.3)
      if sy < bgH - 1: addPixel(i + bgW, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.3)
  msStars = getTicks() - secStart
  secStart = getTicks()

  # ---- 4. aurora curtains ----
  for band in 0..<3:
    let speed = 0.35 + band.float * 0.22
    let baseY = 0.20 + band.float * 0.17
    let tint = mix(d.accent, d.skyMid, 0.30 + band.float * 0.12)
    let power = (0.42 + 0.30 * pulse) * (1.0 - band.float * 0.12)
    for x in 0..<bgW:
      let nx = float(x) * invW
      let cy = baseY + sin(nx * 12.0 + t * speed) * 0.022 +
                       sin(nx * 29.0 - t * speed * 1.3) * 0.010
      let thick = 0.032 + 0.016 * sin(nx * 18.0 + t * speed * 0.8)
      if thick <= 0.0: continue
      let shimmer = 0.5 + 0.5 * sin(nx * 40.0 + t * (1.5 + band.float))
      let y0 = max(0, int((cy - thick) * float(bgH)))
      let y1 = min(bgH - 1, int((cy + thick) * float(bgH)))
      for y in y0..y1:
        let dy = abs((float(y) + 0.5) * invH - cy) / thick
        if dy < 1.0:
          let wgt = 1.0 - dy
          addPixel(y * bgW + x, tint.r, tint.g, tint.b,
                   wgt * wgt * shimmer * power)
  msAurora = getTicks() - secStart
  secStart = getTicks()

  # ---- 4.5 NEW IN 22: rainbow ribbons woven through the sky ----
  for band in 0..<3:
    let baseY = 0.32 + band.float * 0.14
    let power = (0.16 + 0.10 * pulse) * (1.0 - band.float * 0.15)
    for x in 0..<bgW:
      let nx = float(x) * invW
      let cy = baseY +
               sin(nx * 7.0 + t * (0.2 + band.float * 0.1) +
                   band.float * 2.1) * 0.045 +
               sin(nx * 17.0 - t * 0.3) * 0.012
      let thick = 0.010 + 0.006 * sin(nx * 11.0 + t * 0.5 + band.float)
      if thick <= 0.0: continue
      let rc = hsv2rgb(frac(nx * 0.9 + t * 0.02 + band.float * 0.33),
                       0.75, 1.0)
      let y0 = max(0, int((cy - thick) * float(bgH)))
      let y1 = min(bgH - 1, int((cy + thick) * float(bgH)))
      for y in y0..y1:
        let dy = abs((float(y) + 0.5) * invH - cy) / thick
        if dy < 1.0:
          let wgt = 1.0 - dy
          addPixel(y * bgW + x, rc.r, rc.g, rc.b, wgt * wgt * power)
  # (ribbon cost folded into msAurora window)
  msAurora = getTicks() - secStart
  secStart = getTicks()

  # ---- 5. moon + NEW IN 22: scenery ground layer ----
  let moonR = min(bgW, bgH).float * 0.045
  let mcx = bgW.float * (0.76 + 0.03 * sin(t * 0.05))
  let mcy = bgH.float * (0.16 + 0.02 * sin(t * 0.07))
  let hx0 = max(0, int(mcx - moonR * 2.6))
  let hx1 = min(bgW - 1, int(mcx + moonR * 2.6))
  let hy0 = max(0, int(mcy - moonR * 2.6))
  let hy1 = min(bgH - 1, int(mcy + moonR * 2.6))
  let moonTint = mix(White, d.accent, 0.10)
  for yy in hy0..hy1:
    let dy = float(yy) + 0.5 - mcy
    let row = yy * bgW
    for xx in hx0..hx1:
      let dx = float(xx) + 0.5 - mcx
      let dist = sqrt(dx * dx + dy * dy) / moonR
      if dist < 0.85:
        bg[row + xx] = bgPack(moonTint.r, moonTint.g, moonTint.b)
      elif dist < 2.6:
        let k = (1.0 - (dist - 0.85) / 1.75)
        addPixel(row + xx, moonTint.r, moonTint.g, moonTint.b, k * k * 0.22)
  renderScenery(d, t, pulse)
  msHills = getTicks() - secStart

proc drawLivingSky(d: Dream; t: float; w, h: int): bool =
  if not bgSupported: return false
  let resized = ensureBg(w, h)
  if bg.len == 0: return false
  inc skyTick
  let reacting = bgPulse > 0.02 or bgFlash > 0.02
  if resized or reacting or (skyTick and 1) == 0:
    let r0 = getTicks()
    renderSkyPixels(d, t, bgPulse, bgFlash)
    lastRenderMs = getTicks() - r0
  else:
    lastRenderMs = 0
  let b0 = getTicks()
  let ok = drawRGBA(cast[ptr UncheckedArray[uint32]](addr bg[0]),
                    bgW, bgH, rect(0, 0, w, h), RGBAFormat.rgbOpaque)
  lastBlitMs = getTicks() - b0
  if not ok: bgSupported = false
  result = ok

# ----------------------------------------------------------------------------
# game-layer painters
# ----------------------------------------------------------------------------

proc drawComets(skyMid: RGB) =
  for cm in comets:
    let spd = sqrt(cm.vx * cm.vx + cm.vy * cm.vy)
    if spd < 1.0: continue
    let ux = cm.vx / spd
    let uy = cm.vy / spd
    for seg in 0..<8:
      let fade = 1.0 - seg.float / 8.0
      let c = toColor(mix(skyMid, White, 0.85 * fade))
      let sz = if seg == 0: 4 elif seg < 3: 3 else: 2
      fillRect(rect(int(cm.x - ux * seg.float * 5.0) - sz div 2,
                    int(cm.y - uy * seg.float * 5.0) - sz div 2,
                    sz, sz), c)

proc drawTrails(skyMid: RGB; t: float) =
  for i in 0..<NumFloaters:
    let n = trails[i].len
    if n == 0: continue
    let half = fts[i].rgb
    # dashing critters leave a hotter trail
    let heat = if fts[i].dashing > 0.0: 1.0 else: 0.85
    for j, p in trails[i].pairs:
      let age = float(j) / float(n)
      var c: RGB
      if feverT > 0.0:
        # NEW IN 22: fever mode paints every trail as a rainbow
        let rc = hsv2rgb(frac(t * 0.25 + age * 0.6 + float(i) * 0.08),
                         0.85, 1.0)
        c = mix(skyMid, rc, age * age)
      else:
        c = mix(skyMid, half, age * age * heat)
      let sz = 1 + int(age * 3.0 * fts[i].depth)
      fillRect(rect(int(p.x) - sz div 2, int(p.y) - sz div 2, sz, sz),
               toColor(c))

proc drawHaloAndBody(d: Dream; t: float; w, h: int) =
  for i in 0..<NumFloaters:
    let f = fts[i]
    let breathe = 1.0 + 0.12 * sin(t * f.pulseFreq * TAU + f.phase)
    let pop = 1.0 + 0.08 * sin(f.spawnK * PI) * (1.0 - f.spawnK)
    let s = (f.size * breathe * pop).int
    var tuned = mix(f.rgb, d.accent, 0.18)
    if f.golden:
      # NEW IN 22: golden critters get a gilded aura
      tuned = mix(tuned, GoldStar, 0.40)
    let dim = mix(d.skyMid, tuned, clamp(f.depth, 0.4, 1.0))
    for layer in 0..<3:
      let gk = 1.0 - layer.float * 0.20
      let gw = (f.size.float * 1.72 * gk).int
      let gh = (f.size.float * 1.62 * gk).int
      # dashing: the aura flares toward white
      let flare = if f.dashing > 0.0: 0.30 else: 0.0
      let gc = mix(d.skyMid, mix(tuned, White, flare), 0.16 + flare)
      drawGlow(int(f.pos.x), int(f.pos.y), gw, gh, gc)
    fxBlink = if sin(t * f.blinkRate * TAU + f.phase) > 0.93: 1.0 else: 0.0
    if mouseSeen and not paused:
      fxPupilX = clamp((mouseX.float - f.pos.x) / 260.0, -1.0, 1.0)
      fxPupilY = clamp((mouseY.float - f.pos.y) / 260.0, -1.0, 1.0)
    else:
      fxPupilX = clamp(f.lean, -1.0, 1.0) * 0.6
      fxPupilY = clamp(f.curVy / 150.0, -1.0, 1.0) * 0.6
    var bodyRGB = dim
    if f.golden:
      bodyRGB = mix(bodyRGB, GoldStar, 0.30)   # golden sheen on the fur
    if f.dashing > 0.0:
      bodyRGB = mix(bodyRGB, White, 0.35)         # dash glow on the fur
    if f.hitFlash > 0.0:
      bodyRGB = mix(bodyRGB, White, clamp(f.hitFlash * 1.6, 0.0, 1.0))
    let bankX = int(f.lean * 3.0)
    drawShape(f.shape, int(f.pos.x) + bankX, int(f.pos.y), s,
              bodyRGB, f.rotation, f.golden)
    let moonC = toColor(mix(tuned, White, 0.45))
    let m1x = f.pos.x + cos(t * f.ms1 + f.phase) * f.mR1
    let m1y = f.pos.y + sin(t * f.ms1 + f.phase) * f.mR1
    let m2x = f.pos.x + cos(t * f.ms2 + f.phase * 2.0) * f.mR2
    let m2y = f.pos.y + sin(t * f.ms2 + f.phase * 2.0) * f.mR2
    fillRect(rect(int(m1x) - 1, int(m1y) - 1, 3, 3), moonC)
    fillRect(rect(int(m2x), int(m2y), 2, 2), toColor(mix(d.skyMid, White, 0.5)))

proc drawSparks(skyMid: RGB) =
  for s in sparks:
    let k = s.life / s.maxLife
    let c = toColor(mix(skyMid, s.rgb, k))
    let sz = 1 + int(k * 3.0)
    fillRect(rect(int(s.x) - sz div 2, int(s.y) - sz div 2, sz, sz), c)

proc drawSparkles(skyMid: RGB) =
  for sp in sparkles:
    let k = sp.life / sp.maxLife
    let flicker = abs(sin(sp.ph + (sp.maxLife - sp.life) * sp.tw))
    let bright = k * (0.35 + 0.65 * flicker)
    let px = int(sp.x)
    let py = int(sp.y)
    let arm = 1 + int(4.0 * flicker * k)
    let c = toColor(mix(skyMid, sp.rgb, bright))
    fillRect(rect(px - arm, py, arm * 2, 1), c)
    fillRect(rect(px, py - arm, 1, arm * 2), c)
    if flicker > 0.7:
      fillRect(rect(px - 1, py - 1, 2, 2),
               toColor(mix(skyMid, White, bright)))

proc drawRings(skyMid: RGB) =
  for rg in rings:
    let k = rg.life / rg.maxLife
    let c = toColor(mix(skyMid, rg.rgb, k))
    let dots = 20
    for i in 0..<dots:
      let a = TAU * float(i) / float(dots)
      let px = int(rg.x + cos(a) * rg.r)
      let py = int(rg.y + sin(a) * rg.r)
      fillRect(rect(px - 1, py - 1, 3, 3), c)

proc drawConfetti =
  for cf in confetti:
    let k = cf.life / cf.maxLife
    let wob = abs(sin(cf.ph + (cf.maxLife - cf.life) * 6.0))
    let c = toColor(mix(cf.rgb, Black, (1.0 - k) * 0.3))
    let wide = 2 + int(3.0 * wob)         # tumbling paper flip
    fillRect(rect(int(cf.x), int(cf.y), wide, 3), c)

proc drawBonusStars(d: Dream; t: float) =
  for bn in bonuses:
    let pulse = 0.7 + 0.3 * sin(t * 6.0 + bn.ph)
    let c = toColor(mix(GoldStar, White, 0.25 * pulse))
    let px = int(bn.x)
    let py = int(bn.y)
    let arm = int(7.0 * pulse)
    # fat four-pointed star + halo + orbiting glints
    drawGlow(px, py, 26, 26, mix(d.skyMid, GoldStar, 0.30 * pulse))
    fillRect(rect(px - arm, py, arm * 2, 3), c)
    fillRect(rect(px, py - arm, 3, arm * 2), c)
    fillRect(rect(px - 2, py - 2, 5, 5),
             toColor(mix(GoldStar, White, 0.5)))
    for i in 0..<6:
      let a = TAU * float(i) / 6.0 + t * 2.5
      let gx = int(bn.x + cos(a) * 15.0)
      let gy = int(bn.y + sin(a) * 15.0)
      fillRect(rect(gx, gy, 2, 2),
               toColor(mix(GoldStar, White, 0.4 * pulse)))

# NEW IN 22: rainbow gems weave across the sky
proc drawGems(d: Dream; t: float) =
  for gm in gems:
    let pulse = 0.7 + 0.3 * sin(t * 7.0 + gm.ph)
    let hue = frac(t * 0.35 + gm.ph * 0.1)
    let c1 = hsv2rgb(hue, 0.8, 1.0)
    let c2 = hsv2rgb(frac(hue + 0.33), 0.8, 1.0)
    let px = int(gm.x)
    let py = int(gm.y)
    drawGlow(px, py, 26, 26, mix(d.skyMid, c1, 0.28 * pulse))
    # faceted diamond core: stacked bands of shifting rainbow
    blk(px - 3, py - 5, 6, 4, mix(c1, White, 0.2))
    blk(px - 5, py - 1, 10, 2, mix(c1, White, 0.35))
    blk(px - 3, py + 1, 6, 4, mix(c2, White, 0.1))
    for k2 in 0..<6:
      let a = TAU * float(k2) / 6.0 + t * 2.2
      let gx = int(gm.x + cos(a) * 15.0)
      let gy = int(gm.y + sin(a) * 15.0)
      fillRect(rect(gx, gy, 2, 2),
               toColor(mix(d.skyMid, c2, 0.8 * pulse)))

proc fmtClock(sec: float): string =
  let m = int(sec) div 60
  let s = int(sec) mod 60
  fmt"{m:02d}:{s:02d}"

# ----------------------------------------------------------------------------
# NEW IN 22: rainbow-party hue twist + fever kickers
# ----------------------------------------------------------------------------

proc applyHue(d: var Dream; deg: float) =
  ## Rotate the entire dream palette by deg degrees (rainbow party!).
  if abs(deg) < 0.001: return
  d.skyTop = hueRotate(d.skyTop, deg)
  d.skyMid = hueRotate(d.skyMid, deg)
  d.skyBot = hueRotate(d.skyBot, deg)
  d.accent = hueRotate(d.accent, deg)

proc startParty(w, h: int; big: bool) =
  partyT = PartySeconds
  bgFlash = max(bgFlash, 0.9)
  spawnConfetti(w, h, if big: 34 else: 20)
  spawnPopup(w.float / 2.0, h.float / 2.0 + 40.0,
             "RAINBOW PARTY!", dreamAtPhase(dreamPhase).accent)
  for n in 0..<3:
    spawnRing(w.float / 2.0, h.float / 2.0,
              ConfettiTints[rand(low(ConfettiTints) .. high(ConfettiTints))],
              200.0 + float(n) * 90.0)

# ----------------------------------------------------------------------------
# main
# ----------------------------------------------------------------------------

proc main =
  let layout = createWindow(900, 620)
  var width = layout.width
  var height = layout.height

  var fm = FontMetrics()
  let font = openFont("", layout.scaled(13), fm)
  var fmBig = FontMetrics()
  let bigFont = openFont("", layout.scaled(24), fmBig)
  setWindowTitle("uirelays chroma arcade // prism fever")

  randomize()
  initStars()
  initClouds(width, height)
  for i in 0..<NumFloaters:
    let shape = case i
                of 0: skTabbyCat
                of 1: skBlackCat
                of 2: skCreamCat
                of 3: skCalicoCat
                of 4: skSiameseCat
                of 5: skGingerCat
                of 6: skShibaDog
                of 7: skDalmatian
                of 8: skCorgiDog
                of 9: skHuskyDog
                of 10: skPoodle
                else: skBeagle
    fts[i] = Floater(rgb: objRGBs[i], shape: shape, mirrored: i == OddIdx)
    fts[i].spawnK = 1.0
    respawn(i, fts[i], width, height)

  var running = true
  var last = getTicks()
  var t = 0.0

  while running:
    let frameStart = getTicks()
    var e = Event()
    while pollEvent(e):
      case e.kind
      of QuitEvent, WindowCloseEvent:
        running = false
      of WindowResizeEvent, WindowMetricsEvent:
        width = e.x
        height = e.y
        reseatAll(width, height)
      of MouseDownEvent:
        let nowT = t
        let accentNow = dreamAtPhase(dreamPhase).accent
        if paused:
          discard
        elif inResetButton(e.x, e.y, width, height):
          restartRun(width, height)
        else:
          inc clicks
          # --- golden bonus star? checked first ---
          var starHit = -1
          for k, bn in bonuses.pairs:
            let dx = float(e.x) - bn.x
            let dy = float(e.y) - bn.y
            if dx * dx + dy * dy < 18.0 * 18.0:
              starHit = k
              break
          # --- NEW IN 22: rainbow gem? checked second ---
          var gemHit = -1
          for k, gm in gems.pairs:
            let dx = float(e.x) - gm.x
            let dy = float(e.y) - gm.y
            if dx * dx + dy * dy < 22.0 * 22.0:
              gemHit = k
              break
          if starHit >= 0:
            # ---------- BONUS STAR CATCH ----------
            score += BonusStarPts
            inc bonusCaught
            let bx = bonuses[starHit].x
            let by = bonuses[starHit].y
            spawnPopup(bx, by - 16.0, fmt"+{BonusStarPts} GOLD STAR!", GoldStar)
            spawnRing(bx, by, GoldStar, 150.0)
            spawnRing(bx, by, White, 100.0)
            spawnSparkles(bx, by, GoldStar, 18)
            spawnSparks(bx, by, GoldStar, 24, 280.0)
            spawnConfetti(width, height, 18)
            bgPulse = min(1.0, bgPulse + 0.7)
            hudPulse = 0.5
            fastDelete(bonuses, starHit)
          elif gemHit >= 0:
            # ---------- NEW IN 22: GEM CATCH ----------
            let mult = if feverT > 0.0: 2 else: 1
            let gpts = GemPts * mult
            score += gpts
            inc gemsCaught
            let gx = gems[gemHit].x
            let gy = gems[gemHit].y
            let hue = frac(t * 0.35 + gems[gemHit].ph * 0.1)
            let gc = hsv2rgb(hue, 0.8, 1.0)
            spawnPopup(gx, gy - 16.0, fmt"+{gpts} RAINBOW GEM!", gc)
            spawnRing(gx, gy, gc, 160.0)
            spawnRing(gx, gy, White, 110.0)
            for n in 0..<6:
              let gh = hsv2rgb(frac(hue + float(n) / 6.0), 0.8, 1.0)
              spawnSparkles(gx, gy, gh, 4)
            spawnSparks(gx, gy, gc, 22, 260.0)
            spawnConfetti(width, height, 16)
            bgPulse = min(1.0, bgPulse + 0.7)
            bgFlash = max(bgFlash, 0.4)
            hudPulse = 0.5
            fastDelete(gems, gemHit)
          else:
            # --- floater hit? closest under the cursor ---
            var hitIdx = -1
            var bestD2 = 1e12
            for i in 0..<NumFloaters:
              let dx = float(e.x) - fts[i].pos.x
              let dy = float(e.y) - fts[i].pos.y
              let rad = fts[i].size * 1.25 + 8.0
              let d2 = dx*dx + dy*dy
              if d2 < rad * rad and d2 < bestD2:
                bestD2 = d2
                hitIdx = i
            if hitIdx >= 0:
              # ---------- HIT ----------
              inc hits
              let prevHitT = lastHitT
              var reactionTxt = "first!"
              if prevHitT >= 0.0:
                let reaction = nowT - prevHitT
                reactionSum += reaction
                inc reactionCount
                reactionTxt = fmt"{reaction:4.2f}s"
                if bestReaction == 0.0 or reaction < bestReaction:
                  bestReaction = reaction
              lastHitT = nowT
              if prevHitT >= 0.0 and nowT - prevHitT <= ComboWindow:
                inc combo
              else:
                combo = 1
              if combo > bestCombo: bestCombo = combo

              # NEW IN 22: 8-combo ignites FEVER (x2 scoring)!
              if combo >= FeverThreshold and feverT <= 0.0:
                feverT = FeverSeconds
                bgFlash = 1.0
                spawnPopup(width.float / 2.0, height.float / 2.0 - 60.0,
                           "FEVER!  SCORES x2!", accentNow)
                spawnRing(width.float / 2.0, height.float / 2.0,
                          accentNow, 280.0)
                spawnConfetti(width, height, 30)
              elif combo >= FeverThreshold:
                feverT = FeverSeconds   # keep the fever burning

              let isNew = hitsBy[hitIdx] == 0
              inc hitsBy[hitIdx]
              var varietyBonus = 0
              if lastHitIdx >= 0 and hitIdx != lastHitIdx:
                varietyBonus = VarietyBonusPts
                inc varietyStreak
                if varietyStreak > bestVarietyStreak:
                  bestVarietyStreak = varietyStreak
              elif lastHitIdx == hitIdx:
                varietyStreak = 0
              lastHitIdx = hitIdx
              let wasGolden = fts[hitIdx].golden   # NEW IN 22
              var pts = combo + varietyBonus
              if isNew: pts += DiscoveryBonusPts
              if wasGolden: pts += GoldenCritterBonus
              if feverT > 0.0: pts *= 2
              score += pts

              fts[hitIdx].hitFlash = 0.6
              hudPulse = 0.5
              nameFlash = 0.9
              lastNamedIdx = hitIdx
              bgPulse = min(1.0, bgPulse + 0.55)

              let fx = fts[hitIdx].pos.x
              let fy = fts[hitIdx].pos.y
              let fcol = fts[hitIdx].rgb
              let nm = shapeName(fts[hitIdx].shape)
              let pn = pathName(fts[hitIdx].path)
              spawnRing(fx, fy, fcol, 90.0 + combo.float * 25.0)
              if combo >= 3:
                spawnRing(fx, fy, accentNow, 140.0)
              spawnSparks(fx, fy, fcol, 30, 260.0)
              spawnSparkles(fx, fy, fcol, 12)
              spawnSparkles(fx, fy, White, 5)
              spawnPopup(fx, fy - 18.0, fmt"+{pts}",
                         mix(fcol, White, 0.4))
              spawnPopup(fx, fy + 6.0,
                         fmt"{nm} x{hitsBy[hitIdx]} [{pn}]" &
                           (if wasGolden: " GOLD" else: ""),
                         mix(fcol, White, 0.6))
              spawnPopup(fx, fy + 22.0, reactionTxt,
                         mix(accentNow, White, 0.5))
              if wasGolden:
                # NEW IN 22: golden pet pays extra, with a gold shower
                spawnPopup(fx, fy - 52.0,
                           fmt"GOLDEN PET! +{GoldenCritterBonus}", GoldStar)
                spawnRing(fx, fy, GoldStar, 180.0)
                spawnSparkles(fx, fy, GoldStar, 14)
                spawnSparks(fx, fy, GoldStar, 14, 240.0)
              if varietyBonus > 0:
                spawnPopup(fx, fy + 38.0, fmt"variety! +{varietyBonus}",
                           accentNow)
                spawnSparkles(fx, fy, accentNow, 6)
                if varietyStreak >= 3:
                  spawnRing(fx, fy, White, 110.0)
              if isNew:
                spawnPopup(fx, fy - 36.0,
                           fmt"new! {nm} +{DiscoveryBonusPts}",
                           mix(StarTints[0], White, 0.3))
                spawnSparkles(fx, fy, StarTints[0], 14)
                spawnRing(fx, fy, StarTints[0], 160.0)
                spawnConfetti(width, height, 14)
              trails[hitIdx].setLen(0)
              respawn(hitIdx, fts[hitIdx], width, height)
              hoverIdx = -1

              # ---------- LEVEL UP? ----------
              while hits >= levelBase + hitsForLevel(level):
                levelBase += hitsForLevel(level)
                inc level
                levelFlash = 1.0
                bgFlash = 1.0
                spawnPopup(width.float / 2.0, height.float / 2.0 - 30.0,
                           fmt"LEVEL {level}!", accentNow)
                spawnRing(width.float / 2.0, height.float / 2.0,
                          accentNow, 320.0)
                spawnRing(width.float / 2.0, height.float / 2.0, White, 220.0)
                spawnSparkles(width.float / 2.0, height.float / 2.0,
                              accentNow, 24)
                for n in 0..<4:
                  spawnComet(width, height)
                for n in 0..<3:
                  spawnSparks(width.float / 2.0, height.float / 2.0,
                              StarTints[rand(low(StarTints) ..
                                             high(StarTints))],
                              30, 300.0)
                spawnConfetti(width, height, 60)
                # NEW IN 22: level-ups sometimes drop a free gem
                if rand(1.0) < 0.7:
                  spawnGem(width, height)
            else:
              # ---------- MISS ----------
              combo = 0
              inc misses
              missFlash = 0.6
              spawnSparks(float(e.x), float(e.y),
                          mix(dreamAtPhase(dreamPhase).skyMid, White, 0.35),
                          10, 90.0)
          resetTracking()
      of MouseMoveEvent:
        mouseX = e.x
        mouseY = e.y
        mouseSeen = true
        if not paused and mouseDust <= 0.0:
          spawnSparkles(float(e.x) + rand(-4.0 .. 4.0),
                        float(e.y) + rand(-4.0 .. 4.0),
                        dreamAtPhase(dreamPhase).accent, 1)
          mouseDust = 0.05
      of KeyDownEvent:
        case e.key
        of KeyEsc: running = false
        of KeySpace: paused = not paused
        of KeyR: restartRun(width, height)
        of KeyD:
          dreamPhase = float(int(dreamPhase) + 1)
          bgFlash = 0.7
        of KeyP:                  # NEW IN 22: instant rainbow party
          startParty(width, height, true)
        of KeyG:                  # NEW IN 22: summon a rainbow gem
          spawnGem(width, height)
        else: discard
      else: discard

    let now = getTicks()
    let realDt = clamp(float(now - last) / 1000.0, 0.0, 0.06)
    last = now
    var dt = realDt
    if not paused:
      t += realDt
      # NEW IN 22: fever & party make the dreams race
      let dreamRate = 1.0 + float(combo) * 0.12 + float(level - 1) * 0.05 +
                      (if feverT > 0.0 or partyT > 0.0: 1.0 else: 0.0)
      dreamPhase += realDt * dreamRate / DreamPeriod
      # confetti pop each time the dream rolls over
      let di = int(dreamPhase) mod PhaseCount
      if di != lastDreamInt:
        lastDreamInt = di
        bgFlash = 0.5
        spawnConfetti(width, height, 26)
        spawnPopup(width.float / 2.0, height.float / 2.0 + 40.0,
                   fmt"dream: {DreamNames[di]}",
                   dreamAtPhase(dreamPhase).accent)
      bgPulse = max(0.0, bgPulse - realDt * 1.8)
      bgFlash = max(0.0, bgFlash - realDt * 1.6)
      mouseDust -= realDt

      # NEW IN 22: fever countdown
      if feverT > 0.0:
        feverT -= realDt
        if feverT <= 0.0:
          feverT = 0.0
          spawnPopup(width.float / 2.0, height.float / 2.0 + 60.0,
                     "fever over...", dreamAtPhase(dreamPhase).accent)

      # NEW IN 22: rainbow party -- hue-rotate the whole palette live
      if partyT > 0.0:
        partyT -= realDt
        hueShift = (1.0 - partyT / PartySeconds) * 330.0
        if rand(1.0) < 0.35:
          spawnConfetti(width, height, 3)     # confetti drizzle
        if partyT <= 0.0:
          partyT = 0.0
          hueShift = 0.0
      if t >= nextParty and partyT <= 0.0:
        nextParty = t + rand(35.0 .. 60.0)
        startParty(width, height, false)
    else:
      dt = 0.0

    scoreShown += (score.float - scoreShown) * clamp(dt * 9.0, 0.0, 1.0)
    if abs(score.float - scoreShown) < 0.6: scoreShown = score.float

    hoverIdx = -1
    if mouseSeen and not paused:
      var bestD2 = 1e12
      for i in 0..<NumFloaters:
        let dx = mouseX.float - fts[i].pos.x
        let dy = mouseY.float - fts[i].pos.y
        let rad = fts[i].size * 1.25 + 8.0
        let d2 = dx * dx + dy * dy
        if d2 < rad * rad and d2 < bestD2:
          bestD2 = d2
          hoverIdx = i

    fpsFrames += 1
    fpsClock += realDt
    if fpsClock >= 0.5:
      fps = float(fpsFrames) / fpsClock
      fpsFrames = 0
      fpsClock = 0.0
      when defined(skyDebug):
        echo "fps ", fps, "  render ", lastRenderMs, " (base ", msBase,
             " clouds ", msClouds, " stars ", msStars,
             " aurora ", msAurora, " hills ", msHills, ")  blit ", lastBlitMs

    # NEW IN 22: apply live hue rotation during a rainbow party
    var d = dreamAtPhase(dreamPhase)
    applyHue(d, hueShift)

    # --- update floaters ---
    for i in 0..<NumFloaters:
      fts[i].update(t, dt, width, height)
      trails[i].add(fts[i].pos)
      if trails[i].len > TrailMax:
        trails[i].delete(0)

    # reversal fireworks for the odd critter
    let odd = addr fts[OddIdx]
    if (odd[].prevVy < 0 and odd[].curVy > 0) or
       (odd[].prevVy > 0 and odd[].curVy < 0):
      let ev = HitEvent(t: t, travel: t - lastReversal,
                        isHigh: odd[].curVy > 0)
      events.add(ev)
      if events.len > MaxEvents * 2: events.delete(0)
      lastReversal = t
      spawnSparks(odd[].pos.x, odd[].pos.y, objRGBs[OddIdx], 26, 120.0)
    odd[].prevVy = odd[].curVy

    # spark physics
    for k in countdown(sparks.len - 1, 0):
      sparks[k].x += sparks[k].vx * dt
      sparks[k].y += sparks[k].vy * dt
      sparks[k].vx *= 0.985
      sparks[k].vy *= 0.985
      sparks[k].life -= dt
      if sparks[k].life <= 0.0:
        fastDelete(sparks, k)
    if sparks.len > 900:
      sparks = sparks[sparks.len - 900 .. ^1]

    # sparkle physics
    for k in countdown(sparkles.len - 1, 0):
      sparkles[k].x += sparkles[k].vx * dt
      sparkles[k].y += sparkles[k].vy * dt
      sparkles[k].vx *= 0.97
      sparkles[k].vy *= 0.97
      sparkles[k].life -= dt
      if sparkles[k].life <= 0.0:
        fastDelete(sparkles, k)
    if sparkles.len > 500:
      sparkles = sparkles[sparkles.len - 500 .. ^1]

    # ring physics
    for k in countdown(rings.len - 1, 0):
      rings[k].r += rings[k].vr * dt
      rings[k].life -= dt
      if rings[k].life <= 0.0:
        fastDelete(rings, k)

    # popup physics
    for k in countdown(popups.len - 1, 0):
      popups[k].y -= 26.0 * dt
      popups[k].life -= dt
      if popups[k].life <= 0.0:
        fastDelete(popups, k)

    # confetti physics
    for k in countdown(confetti.len - 1, 0):
      confetti[k].x += confetti[k].vx * dt +
                       sin(t * 3.0 + confetti[k].ph) * 20.0 * dt
      confetti[k].y += confetti[k].vy * dt
      confetti[k].life -= dt
      if confetti[k].life <= 0.0 or confetti[k].y > height.float + 30.0:
        fastDelete(confetti, k)

    # golden bonus stars
    if t >= nextBonus and not paused:
      spawnBonusStar(width, height)
      nextBonus = t + rand(15.0 .. 30.0)
    for k in countdown(bonuses.len - 1, 0):
      bonuses[k].x += bonuses[k].vx * dt
      bonuses[k].life -= dt
      if bonuses[k].x < -60.0 or bonuses[k].x > width.float + 60.0 or
         bonuses[k].life <= 0.0:
        fastDelete(bonuses, k)

    # NEW IN 22: rainbow gems weave across the sky
    if t >= nextGem and not paused:
      spawnGem(width, height)
      nextGem = t + rand(18.0 .. 35.0)
    for k in countdown(gems.len - 1, 0):
      gems[k].x += gems[k].vx * dt
      gems[k].y += gems[k].vy * dt +
                   sin(t * 1.5 + gems[k].ph) * 18.0 * dt
      gems[k].life -= dt
      if gems[k].x < -60.0 or gems[k].x > width.float + 60.0 or
         gems[k].life <= 0.0:
        fastDelete(gems, k)

    # comet schedule
    if t >= nextComet and not paused:
      spawnComet(width, height)
      nextComet = t + rand(4.0 .. 10.0)
    for k in countdown(comets.len - 1, 0):
      comets[k].x += comets[k].vx * dt
      comets[k].y += comets[k].vy * dt
      comets[k].life -= dt
      if comets[k].life > 0.0 and rand(1.0) < 0.35:
        spawnSparkles(comets[k].x, comets[k].y,
                      mix(d.skyMid, White, 0.5), 1)
      if comets[k].life <= 0.0 or
         comets[k].x > width.float + 120.0 or comets[k].y > height.float + 120.0:
        fastDelete(comets, k)

    # drifting nebula clouds
    for cl in clouds.mitems:
      cl.x += cl.drift * dt
      if cl.x > width.float + 120.0: cl.x = -120.0
      if cl.x < -120.0: cl.x = width.float + 120.0

    # timers
    if levelFlash > 0.0: levelFlash -= dt * 0.8
    if hudPulse > 0.0: hudPulse -= dt
    if nameFlash > 0.0: nameFlash -= dt
    if missFlash > 0.0: missFlash -= dt

    # per-object tallies
    var uniqueShapes = 0
    var topCount = 0
    var topName = "--"
    for i in 0..<NumFloaters:
      if hitsBy[i] > 0:
        inc uniqueShapes
        if hitsBy[i] > topCount:
          topCount = hitsBy[i]
          topName = shapeName(fts[i].shape)

    # --- paint ---
    var skyDrawn = false
    when not defined(noSky):
      let bgStart = getTicks()
      skyDrawn = drawLivingSky(d, t, width, height)
      lastBgMs = getTicks() - bgStart
    if not skyDrawn:
      drawSky(d, width, height)
      drawMoonFallback(d, t, width, height)
      drawClouds(d.skyMid, t, width, height)
      drawStars(d.skyTop, t, width, height)
      drawAurora(d, t, width, height)
      drawRibbonsFallback(d.skyMid, t, width, height)   # NEW IN 22
      drawHillsFallback(d, t, width, height)            # now scenery-aware
      drawHorizonGlow(d, t, width, height)
    drawComets(d.skyMid)
    drawTrails(d.skyMid, t)                             # NEW: takes t now
    drawHaloAndBody(d, t, width, height)
    drawSparks(d.skyMid)
    drawRings(d.skyMid)
    drawBonusStars(d, t)
    drawGems(d, t)                                      # NEW IN 22
    drawConfetti()

    # hover-target ring + flight-path tag above the critter
    if hoverIdx >= 0:
      let f = fts[hoverIdx]
      let rad = f.size * 1.25 + 8.0
      let c = toColor(mix(d.accent, White, 0.5))
      for i in 0..<12:
        let a = TAU * float(i) / 12.0 + t * 2.0
        let pxx = f.pos.x + cos(a) * rad
        let pyy = f.pos.y + sin(a) * rad
        fillRect(rect(int(pxx) - 1, int(pyy) - 1, 3, 3), c)
      var tag = pathName(f.path)
      if f.golden: tag = tag & " [GOLD]"   # NEW IN 22
      discard drawText(font,
        int(f.pos.x) - measureText(font, tag).w div 2,
        int(f.pos.y) - int(rad) - 14, tag,
        toColor(mix(d.accent, White, 0.5)), toColor(d.skyMid))

    # cursor aura
    if mouseSeen and not paused:
      for layer in 0..<3:
        let rr = 7 + layer * 5
        let k = 0.55 - layer.float * 0.13
        let c = toColor(mix(d.skyMid, d.accent, k))
        fillRect(rect(mouseX - rr, mouseY - 1, 3, 3), c)
        fillRect(rect(mouseX + rr - 2, mouseY - 1, 3, 3), c)
        fillRect(rect(mouseX - 1, mouseY - rr, 3, 3), c)
        fillRect(rect(mouseX - 1, mouseY + rr - 2, 3, 3), c)
      fillRect(rect(mouseX - 1, mouseY - 1, 3, 3),
               toColor(mix(d.accent, White, 0.75)))

    # level-up frame
    if levelFlash > 0.0:
      let th = max(int(26.0 * levelFlash), 1)
      let cEdge = toColor(mix(d.skyMid, d.accent, clamp(levelFlash, 0.0, 1.0)))
      fillRect(rect(0, 0, width, th), cEdge)
      fillRect(rect(0, height - th, width, th), cEdge)
      fillRect(rect(0, 0, th, height), cEdge)
      fillRect(rect(width - th, 0, th, height), cEdge)

    # miss vignette
    if missFlash > 0.0:
      let th = max(int(18.0 * missFlash), 1)
      let cMiss = toColor(mix(d.skyMid, RedFlash,
                              clamp(missFlash, 0.0, 1.0) * 0.6))
      fillRect(rect(0, 0, width, th), cMiss)
      fillRect(rect(0, height - th, width, th), cMiss)
      fillRect(rect(0, 0, th, height), cMiss)
      fillRect(rect(width - th, 0, th, height), cMiss)

    # popups
    for p in popups:
      let k = p.life / p.maxLife
      let c = toColor(mix(d.skyMid, p.rgb, 0.35 + k * 0.65))
      let tx = int(p.x) - measureText(font, p.text).w div 2
      discard drawText(font, tx, int(p.y), p.text, c, toColor(d.skyMid))

    drawSparkles(d.skyMid)

    # Reset button
    fillRect(rect(width - 96, height - 46, 84, 34),
             toColor(mix(d.skyMid, d.accent, 0.45)))
    fillRect(rect(width - 92, height - 42, 76, 26), toColor(d.skyMid))
    discard drawText(font, width - 74, height - 36, "Reset",
                     color(255, 255, 255), toColor(d.skyMid))

    # ---- scoreboard panel, flush right ----
    let pnlW = min(clamp(width - 440, 320, 460), max(width - 40, 240))
    let pnlH = 126
    let px = width - pnlW - PnlMargin
    let py = 0
    let innerR = px + pnlW - 10
    let borderC = if feverT > 0.0:
                    # NEW IN 22: fever border strobes rainbow
                    hsv2rgb(frac(t * 0.9), 0.85, 1.0)
                  elif combo >= 3:
                    mix(d.accent, White, 0.3 + 0.3 * sin(t * 10.0))
                  else:
                    mix(d.skyMid, d.accent, 0.55 + hudPulse)
    fillRect(rect(px, py, pnlW, pnlH), toColor(borderC))
    fillRect(rect(px + 3, py + 3, pnlW - 6, pnlH - 6),
             toColor(mix(d.skyMid, Black, 0.62)))
    fillRect(rect(px + 3, py + 3, pnlW - 6, 2),
             toColor(mix(d.accent, White, 0.4)))
    let panelBg = mix(d.skyMid, Black, 0.62)

    let scoreTxt = fmt"{int(scoreShown + 0.5)}"
    discard drawText(bigFont, px + 16, py + 12, scoreTxt,
                     toColor(mix(d.accent, White, 0.55)),
                     toColor(panelBg))
    discard drawText(font, px + 16 + measureText(bigFont, scoreTxt).w + 10,
                     py + 22, "PTS",
                     toColor(mix(d.skyMid, White, 0.5)),
                     toColor(panelBg))
    let lvlTxt = fmt"LEVEL {level}"
    discard drawText(font, innerR - measureText(font, lvlTxt).w, py + 20,
                     lvlTxt,
                     toColor(mix(d.accent, White, 0.4)),
                     toColor(panelBg))
    # NEW IN 22: pulsing FEVER badge while it lasts
    if feverT > 0.0:
      let ft = "FEVER x2!"
      discard drawText(font, innerR - measureText(font, ft).w, py + 44, ft,
                       toColor(hsv2rgb(frac(t * 0.9), 0.9, 1.0)),
                       toColor(panelBg))

    let avgTxt = if reactionCount > 0:
                   fmt"{reactionSum / float(reactionCount):4.2f}s"
                 else: " -- "
    let bestTxt = if bestReaction > 0.0: fmt"{bestReaction:4.2f}s" else: " -- "
    discard drawText(font, px + 16, py + 44,
      fmt"hits {hits}  combo x{combo}  best x{bestCombo}" &
        (if combo >= FeverThreshold: "  FEVERTIME!" elif combo >= 3: "  ON FIRE!" else: ""),
      toColor(mix(objRGBs[OddIdx], White, 0.4)),
      toColor(panelBg))
    discard drawText(font, px + 16, py + 60,
      fmt"time {fmtClock(t)}  avg {avgTxt}  best {bestTxt}  {fps:2.0f}fps",
      color(240, 240, 240), toColor(panelBg))
    discard drawText(font, px + 16, py + 76,
      fmt"unique {uniqueShapes}/{NumFloaters}  var x{varietyStreak}" &
        fmt" best {bestVarietyStreak}  stars {bonusCaught}  gems {gemsCaught}",
      toColor(mix(d.accent, White, 0.25)),
      toColor(panelBg))
    let topTxt = fmt"top {topName} ({topCount})"
    discard drawText(font, innerR - measureText(font, topTxt).w, py + 76,
      topTxt,
      toColor(mix(d.skyMid, White, 0.6)),
      toColor(panelBg))
    discard drawText(font, px + 16, py + 92,
      fmt"new +{DiscoveryBonusPts}  switch +{VarietyBonusPts}" &
        fmt"  star +{BonusStarPts}  gem +{GemPts}  miss {misses}",
      toColor(mix(d.skyMid, White, 0.6)),
      toColor(panelBg))

    # combo-timer bar
    if combo > 0 and lastHitT >= 0.0:
      let remain = clamp(ComboWindow - (t - lastHitT), 0.0, ComboWindow)
      let bw = pnlW - 14
      fillRect(rect(px + 8, py + 114, bw, 6),
               toColor(mix(d.skyMid, Black, 0.5)))
      fillRect(rect(px + 8, py + 114, int(bw.float * remain / ComboWindow), 6),
               toColor(mix(d.accent, White, 0.35)))

    # NEW IN 22: fever countdown bar (rainbow, above the combo bar)
    if feverT > 0.0:
      let bw = pnlW - 14
      let fc = hsv2rgb(frac(t * 0.7), 0.9, 1.0)
      fillRect(rect(px + 8, py + 106, bw, 4),
               toColor(mix(d.skyMid, Black, 0.5)))
      fillRect(rect(px + 8, py + 106,
                    int(bw.float * feverT / FeverSeconds), 4),
               toColor(fc))

    # ---- critter wave log (top-left) ----
    let lx = 14
    discard drawText(font, lx, 10,
      "dream: " & d.name & "  |  critter log:",
      toColor(mix(objRGBs[OddIdx], d.skyMid, 0.1)), toColor(d.skyMid))
    let logged = min(events.len, MaxEvents)
    for k in 0..<logged:
      let ev = events[events.len - logged + k]
      let kind = if ev.isHigh: "crest" else: "trough"
      discard drawText(font, lx, 28 + k * 15,
        fmt"{kind} @{ev.t:5.2f}s  drift {ev.travel:4.2f}s",
        color(255, 255, 255), toColor(d.skyMid))
    if events.len == 0:
      discard drawText(font, lx, 28, "breathing calmly...",
                       toColor(mix(d.skyMid, White, 0.45)), toColor(d.skyMid))

    # ---- roster ----
    let ry = 134
    let rowH = 16
    discard drawText(font, lx, ry,
      fmt"session roster ({uniqueShapes}/{NumFloaters} found):",
      toColor(mix(d.skyMid, White, 0.5)), toColor(d.skyMid))
    for i in 0..<NumFloaters:
      let col = i div 6
      let row = i mod 6
      let rx = lx + col * 150
      let yy = ry + 20 + row * rowH
      let nm = shapeName(fts[i].shape)
      let cnt = hitsBy[i]
      var lineC = mix(d.skyMid, White, 0.22)
      var lineTxt = fmt"{nm:>9}  --"
      if cnt > 0:
        lineTxt = fmt"{nm:>9}  x{cnt}"
        if fts[i].golden:
          lineTxt = fmt"{nm:>9} *x{cnt}"   # NEW IN 22: gold asterisk
        lineC = mix(d.skyMid, objRGBs[i], 0.85)
        if i == lastNamedIdx and nameFlash > 0.0:
          lineC = mix(lineC, White, clamp(nameFlash, 0.0, 1.0))
      discard drawText(font, rx, yy, lineTxt, toColor(lineC),
                       toColor(d.skyMid))

    # ---- level progress bar ----
    let prog = clamp(float(hits - levelBase) /
                     float(hitsForLevel(level)), 0.0, 1.0)
    fillRect(rect(12, height - 46, 124, 10),
             toColor(mix(d.skyMid, d.accent, 0.22)))
    fillRect(rect(12, height - 46, int(124.0 * prog), 10),
             toColor(mix(d.accent, White, 0.30)))
    discard drawText(font, 142, height - 49,
      fmt"LV {level}: {hitsForLevel(level) - (hits - levelBase)} hits to go",
      color(230, 230, 230), toColor(d.skyMid))

    discard drawText(font, 12, height - 20,
      "pet the cats & dogs!  |  space: pause  R: restart  D: dream" &
      "  P: party!  G: gem  |  8-combo = FEVER x2  |  esc: quit",
      color(230, 230, 230), toColor(d.skyMid))

    # paused overlay
    if paused:
      let ptxt = "PAUSED"
      let ptw = measureText(bigFont, ptxt).w
      let bx = width div 2 - ptw div 2
      let boxC = mix(d.skyMid, Black, 0.55)
      fillRect(rect(bx - 20, height div 2 - 40, ptw + 40, 58), toColor(boxC))
      fillRect(rect(bx - 20, height div 2 - 40, ptw + 40, 3),
               toColor(mix(d.accent, White, 0.5)))
      discard drawText(bigFont, bx, height div 2 - 30, ptxt,
                       toColor(mix(d.accent, White, 0.7)), toColor(boxC))

    refresh()
    let spent = getTicks() - frameStart
    if spent < 16:
      sleep(int(16 - spent))

  closeFont(font)
  closeFont(bigFont)
  echo("bounce22: thanks for petting the cats & dogs - prism fever")
  shutdown()

main()
