## bounce19.nim -- "CHROMA ARCADE // CUDDLE DRIFT" -- uirelays demo.
##
## The meta-game from bounce16 (score, combos, variety, discovery, levels,
## roster, reaction times) and the living sky from bounce17 are all still
## here -- but the floating shapes are now a cast of cute cats and dogs.
##
## NEW IN 19 -- keyboard shortcuts are robust: Space / R / D also work when
## an input method reports the key as text instead of a key sym, and the X11
## driver now advertises keyboard input and claims focus on map and on click
## (previously a click could move the game while every key went elsewhere).
##
## NEW IN 18 -- a dozen hand-built critters (six cats, six dogs), each drawn
## as a composite of fillRects with ears, eyes, whiskers, muzzles and breed
## markings. Every breed still counts as its own "shape" for discovery and
## variety scoring, and the odd critter keeps doing its counter-phase drift.
##
## NEW IN 17 -- the background is a real renderer, not strips of rectangles:
##   * A per-pixel procedural sky is computed into a half-resolution RGBA
##     buffer and scaled up by the driver. That buys smooth 3-stop gradient
##     skies, soft radial nebula clouds, a coloured twinkling starfield,
##     flowing aurora curtains, horizon bloom and a vignette -- all at once,
##     with one blit per frame instead of hundreds of fillRects.
##   * The sky is REACTIVE: every hit pulses the nebula, a level-up flashes
##     the whole sky, and hot combos make the six dreams cycle faster.
##   * Cursor aura + stardust: a soft glow follows the mouse and leaves faint
##     twinkles in its wake.
##   * Dream control: D skips to the next dream instantly.
##   * Pause (Space) freezes the whole scene -- the clock, comets and combo
##     timer included -- while the HUD keeps drawing.
##   * R respawns the cast and restarts the run; Esc quits.
##   * Live FPS counter, best-combo / best-variety readouts, and a graceful
##     strip-rectangle fallback when a backend cannot take RGBA pixels.
##   * Real text measurement for right-aligned HUD bits (no more character
##     width guesses), and O(1) particle removal so big fireworks stay cheap.
##
## Compile:  nim c -r bounce19
## (Default backend on Linux is X11; override with -d:sdl3, -d:sdl2, -d:gtk4)
## 2026-11-29 enhancement pass
#Note: the keyboard-focus fix lives in src/uirelays/drivers/x11_driver.nim (WM_HINTS input flag, focus on MapNotify and on #mouse press). bounce19.nim carries the app-side half of the fix (text-event fallback). Any X11 app in the repo benefits from # #the rebuilt driver.

import std/[math, random, strutils, strformat]
import uirelays

# ----------------------------------------------------------------------------
# color helpers (we do our own blending; fillRect takes solid colors)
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

proc fastDelete[T](s: var seq[T]; i: int) {.inline.} =
  ## O(1) removal for order-independent particle lists: move the tail
  ## into the hole and shrink. Beats `delete(i)`, which shifts the rest.
  s[i] = s[^1]
  s.setLen(s.len - 1)

const
  White = (r: 255.0, g: 255.0, b: 255.0)
  Black = (r: 0.0,   g: 0.0,   b: 0.0)

# ----------------------------------------------------------------------------
# dreams: six vivid sky phases, cycling forever
# ----------------------------------------------------------------------------

const
  PhaseCount = 6

  DreamNames: array[PhaseCount, string] = [
    "lagoon", "orchid", "ember", "galaxy", "candy", "abyss"
  ]

  # top -> mid -> bottom gradient stops for each dream
  SkyTop: array[PhaseCount, RGB] = [
    (r: 4.0,   g: 22.0,  b: 40.0),   # lagoon
    (r: 44.0,  g: 10.0,  b: 64.0),   # orchid
    (r: 54.0,  g: 14.0,  b: 28.0),   # ember
    (r: 8.0,   g: 8.0,   b: 38.0),   # galaxy
    (r: 32.0,  g: 8.0,   b: 38.0),   # candy
    (r: 4.0,   g: 14.0,  b: 30.0)    # abyss
  ]

  SkyMid: array[PhaseCount, RGB] = [
    (r: 18.0,  g: 84.0,  b: 108.0),  # lagoon: tropical water
    (r: 128.0, g: 42.0,  b: 148.0),  # orchid: violet dusk
    (r: 168.0, g: 58.0,  b: 48.0),   # ember: dying fire
    (r: 68.0,  g: 44.0,  b: 122.0),  # galaxy: indigo haze
    (r: 178.0, g: 58.0,  b: 118.0),  # candy: bubblegum
    (r: 34.0,  g: 96.0,  b: 118.0)   # abyss: deep teal
  ]

  SkyBot: array[PhaseCount, RGB] = [
    (r: 78.0,  g: 190.0, b: 200.0),  # lagoon: glinting shallows
    (r: 238.0, g: 128.0, b: 196.0),  # orchid: fuchsia bloom
    (r: 255.0, g: 158.0, b: 64.0),   # ember: molten orange
    (r: 148.0, g: 132.0, b: 220.0),  # galaxy: distant nebulas
    (r: 255.0, g: 150.0, b: 200.0),  # candy: strawberry cream
    (r: 56.0,  g: 180.0, b: 190.0)   # abyss: bioluminescence
  ]

  AccentKeys: array[PhaseCount, RGB] = [
    (r: 96.0,  g: 255.0, b: 214.0),  # lagoon: aquamarine
    (r: 255.0, g: 120.0, b: 232.0),  # orchid: hot pink
    (r: 255.0, g: 172.0, b: 76.0),   # ember: gold
    (r: 142.0, g: 168.0, b: 255.0),  # galaxy: periwinkle
    (r: 255.0, g: 186.0, b: 232.0),  # candy: blush
    (r: 120.0, g: 228.0, b: 255.0)   # abyss: glacier
  ]

  DreamPeriod = 18.0    #14.0   # seconds per dream phase

type
  Dream = object
    skyTop, skyMid, skyBot: RGB
    accent: RGB
    name: string

proc dreamAtPhase(phase: float): Dream =
  ## Interpolated sky + accent colors at a fractional dream phase.
  ## `phase` counts dreams (1.0 = one full DreamPeriod) and may be advanced
  ## at whatever rate the combo decides, so the sky can speed up.
  let seg = phase mod PhaseCount.float
  let i0 = int(seg) mod PhaseCount
  let i1 = (i0 + 1) mod PhaseCount
  let kf = smooth(seg - floor(seg))
  result.name = if kf < 0.5: DreamNames[i0] else: DreamNames[i1]
  result.skyTop = mix(SkyTop[i0], SkyTop[i1], kf)
  result.skyMid = mix(SkyMid[i0], SkyMid[i1], kf)
  result.skyBot = mix(SkyBot[i0], SkyBot[i1], kf)
  result.accent = mix(AccentKeys[i0], AccentKeys[i1], kf)

proc dreamAt(t: float): Dream =
  ## Convenience: the dream phase reached at scene time `t` at normal speed.
  dreamAtPhase(t / DreamPeriod)

# ----------------------------------------------------------------------------
# floaters & friends
# ----------------------------------------------------------------------------

type
  ShapeKind = enum
    skTabbyCat, skBlackCat, skCreamCat, skCalicoCat, skSiameseCat, skGingerCat,
    skShibaDog, skDalmatian, skCorgiDog, skHuskyDog, skPoodle, skBeagle

  Floater = object
    baseX, baseY: float   # slow-drifting anchor point (wraps around screen)
    sweepVx: float        # horizontal sweep speed (scaled by depth)
    ampY, freqY: float    # vertical bobbing amplitude & frequency
    phase: float          # phase offset for the wave
    ampX, freqX: float    # gentle lateral sway
    pulseFreq: float      # breathing rate
    size: float
    rgb: RGB              # base color (as floats, so we can blend)
    shape: ShapeKind
    mirrored: bool        # the odd object: counter-phase, mirrored drift
    pos: Vec2             # current on-screen position (computed each frame)
    curVy, prevVy: float  # vertical velocity, for reversal detection
    rotation: float
    rotSpeed: float
    depth: float          # 0.6 (far, dim, slow) .. 1.2 (near, bright, fast)
    mR1, mR2: float       # moon orbit radii
    ms1, ms2: float       # moon angular speeds
    hitFlash: float       # counts down after a successful hit

  HitEvent = object
    t: float
    travel: float
    isHigh: bool

  Spark = object
    x, y, vx, vy: float
    life, maxLife: float
    rgb: RGB

  Sparkle = object       # four-pointed glint: flickers, drifts, fades
    x, y, vx, vy: float
    life, maxLife: float
    ph: float             # flicker phase
    tw: float             # flicker rate
    rgb: RGB

  Comet = object
    x, y, vx, vy: float
    life: float

  Star = object
    u, v, tw, ph: float   # normalized position + twinkle rate + phase
    drift: float          # slow horizontal parallax (normalized / second)
    sizeK: float          # 0..1 brightness / apparent size class
    rgb: RGB              # every star has its own color

  Cloud = object
    x, y: float           # anchor (pixels)
    r: float              # radius
    drift: float          # horizontal drift speed
    ph: float             # breathing phase
    tint: int             # index into cloud tints

  Ring = object          # expanding shock circle (made of dots)
    x, y: float
    r, vr: float
    life, maxLife: float
    rgb: RGB

  Popup = object         # floating score / name / time text
    x, y: float
    life, maxLife: float
    rgb: RGB
    text: string

const
  NumFloaters = 12
  OddIdx = 11
  TrailMax = 90
  MaxEvents = 6
  NumStars = 170
  NumClouds = 14
  BaseHitsPerLevel = 10  # level 1->2 needs 10; every level after: +5
  ComboWindow = 2.5      # seconds to land the next hit and keep the chain
  VarietyBonusPts = 3    # extra points for switching to a different object
  DiscoveryBonusPts = 10 # first-contact bonus for a brand-new shape
  PnlMargin = 0          # flush against the right edge (gap from window edge)
  EdgePadX = 40.0        # spawn/wrap padding from left/right edges
  EdgePadTop = 50.0      # spawn/wrap padding from the top edge
  EdgePadBot = 60.0      # spawn/wrap padding from the bottom edge

  # star color families -- the sky is no longer monochrome
  StarTints: array[4, RGB] = [
    (r: 255.0, g: 236.0, b: 170.0),  # warm gold
    (r: 255.0, g: 200.0, b: 220.0),  # soft rose
    (r: 190.0, g: 225.0, b: 255.0),  # ice blue
    (r: 180.0, g: 255.0, b: 214.0)   # jade
  ]

  # nebula cloud tint families (blended against the sky)
  CloudTints: array[5, RGB] = [
    (r: 190.0, g: 120.0, b: 255.0),  # violet
    (r: 120.0, g: 200.0, b: 255.0),  # cerulean
    (r: 255.0, g: 140.0, b: 190.0),  # rose
    (r: 140.0, g: 255.0, b: 210.0),  # seafoam
    (r: 255.0, g: 190.0, b: 130.0)   # peach
  ]

  # natural fur tones for the cast: six cats, then six dogs
  objRGBs: array[NumFloaters, RGB] = [
    (r: 244.0, g: 170.0, b: 92.0),   # tabby orange
    (r: 132.0, g: 128.0, b: 162.0),  # black cat, moonlit charcoal
    (r: 250.0, g: 232.0, b: 198.0),  # cream cat
    (r: 244.0, g: 198.0, b: 160.0),  # calico
    (r: 236.0, g: 220.0, b: 198.0),  # siamese
    (r: 246.0, g: 150.0, b: 78.0),   # ginger cat
    (r: 232.0, g: 156.0, b: 84.0),   # shiba
    (r: 248.0, g: 248.0, b: 252.0),  # dalmatian
    (r: 240.0, g: 178.0, b: 96.0),   # corgi
    (r: 196.0, g: 206.0, b: 228.0),  # husky
    (r: 248.0, g: 230.0, b: 210.0),  # poodle
    (r: 228.0, g: 178.0, b: 122.0)   # beagle
  ]

proc hitsForLevel(lvl: int): int = BaseHitsPerLevel + (lvl - 1) * 5

proc shapeName(k: ShapeKind): string =
  ## Friendly roster name for each critter.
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
  clicks: int = 0
  events: seq[HitEvent]
  lastReversal: float = 0.0
  nextComet: float = 3.0

  # --- game state ---
  score: int = 0
  hits: int = 0
  misses: int = 0
  combo: int = 0
  bestCombo: int = 0
  level: int = 1
  levelBase: int = 0            # how many hits were banked when the level started
  lastHitT: float = -1.0        # scene time of the previous hit (-1 = none yet)
  reactionSum: float = 0.0
  reactionCount: int = 0
  bestReaction: float = 0.0
  levelFlash: float = 0.0       # 1 -> 0 glowing frame after a level-up
  hudPulse: float = 0.0         # brief highlight of the scoreboard after a hit
  nameFlash: float = 0.0        # brief highlight of the roster row last hit
  lastNamedIdx: int = -1        # which roster row to highlight

  # --- variety scoring ---
  hitsBy: array[NumFloaters, int]   # session click tally per object
  lastHitIdx: int = -1              # which object was hit last
  varietyStreak: int = 0            # consecutive switches between objects
  bestVarietyStreak: int = 0

  # --- living sky (bounce17) ---
  bg: seq[uint32]                   # RGBA frame for the procedural sky
  vigTable: seq[uint16]             # precomputed vignette per pixel (0..256)
  bgW, bgH: int                     # current buffer dimensions
  bgSupported = true                # set false once a driver refuses RGBA
  bgPulse: float = 0.0              # hit-triggered nebula bloom, decays
  bgFlash: float = 0.0              # level-up / dream-skip white flash, decays
  dreamPhase: float = 0.0           # fractional dream index (combo speeds it up)
  paused = false
  mouseX, mouseY: int = -1
  mouseSeen = false
  mouseDust: float = 0.0            # throttles stardust spawning
  fps: float = 0.0
  fpsFrames: int = 0
  fpsClock: float = 0.0
  lastBgMs: int = 0
  lastRenderMs: int = 0
  lastBlitMs: int = 0
  msBase, msClouds, msStars, msAurora: int = 0
  skyTick: int = 0

# ----------------------------------------------------------------------------
# spawning
# ----------------------------------------------------------------------------

proc respawn(i: int; f: var Floater; w, h: int) =
  ## Anchor point chosen from the CURRENT viewport, so objects roam the
  ## whole screen whatever its size is -- and keep doing so after resize.
  f.depth = rand(0.6 .. 1.2)
  let loX = EdgePadX
  let hiX = max(w.float - EdgePadX, loX + 1.0)
  let loY = EdgePadTop
  let hiY = max(h.float - EdgePadBot, loY + 1.0)
  f.baseX = rand(loX .. hiX)
  f.baseY = rand(loY .. hiY)
  # far things sweep slower, near things faster
  let sgn = if f.mirrored: -1.0 else: 1.0
  f.sweepVx = rand(15.0 .. 35.0) * sgn * f.depth
  f.ampY = rand(25.0 .. 60.0)
  f.freqY = rand(0.25 .. 0.55)      # one full bob every ~2-4 s
  f.phase = rand(TAU)
  f.ampX = rand(10.0 .. 30.0)
  f.freqX = rand(0.15 .. 0.40)
  f.pulseFreq = rand(0.2 .. 0.45)
  let bigDog = f.shape in {skShibaDog, skDalmatian, skHuskyDog, skCorgiDog}
  f.size = (if bigDog: 30.0 + rand(8.0) else: 25.0 + rand(9.0)) * f.depth
  f.pos = (x: f.baseX, y: f.baseY)
  f.curVy = 0.0
  f.prevVy = 0.0
  f.rotation = rand(TAU)
  f.rotSpeed = rand(0.4 .. 1.2) * (if rand(1.0) > 0.5: 1.0 else: -1.0)
  # two little moons, orbiting opposite ways
  f.mR1 = f.size * (0.9 + rand(0.4))
  f.ms1 = rand(0.8 .. 2.0) * (if rand(1.0) > 0.5: 1.0 else: -1.0)
  f.mR2 = f.mR1 * 1.6
  f.ms2 = -f.ms1 * 0.6
  f.hitFlash = 0.0

proc reseatAll(w, h: int) =
  ## After a resize, re-seat every floater that would now drift outside
  ## the new viewport; nearby ones keep gliding seamlessly.
  for i in 0..<NumFloaters:
    if fts[i].baseX < EdgePadX or
       fts[i].baseX > w.float - EdgePadX or
       fts[i].baseY < EdgePadTop or
       fts[i].baseY > h.float - EdgePadBot:
      respawn(i, fts[i], w, h)
    trails[i].setLen(0)

proc restartRun(w, h: int) =
  ## Fresh cast, fresh score, fresh dream. Used by Reset and the R key.
  for i in 0..<NumFloaters:
    trails[i].setLen(0)
    respawn(i, fts[i], w, h)
    hitsBy[i] = 0
  score = 0; hits = 0; misses = 0
  combo = 0; bestCombo = 0; level = 1; levelBase = 0
  lastHitT = -1.0
  lastHitIdx = -1
  varietyStreak = 0; bestVarietyStreak = 0
  reactionSum = 0.0; reactionCount = 0
  bestReaction = 0.0
  levelFlash = 0.0
  nameFlash = 0.0; lastNamedIdx = -1
  bgPulse = 0.0; bgFlash = 0.6
  dreamPhase = 0.0
  events.setLen(0)
  lastReversal = 0.0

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
                     tint: rand(low(CloudTints) .. high(CloudTints))))

# ----------------------------------------------------------------------------
# motion
# ----------------------------------------------------------------------------

proc update(f: var Floater; t, dt: float; w, h: int) =
  f.baseX += f.sweepVx * dt
  if f.baseX < -EdgePadX: f.baseX = w.float + EdgePadX
  if f.baseX > w.float + EdgePadX: f.baseX = -EdgePadX

  let mir = if f.mirrored: -1.0 else: 1.0
  f.pos.x = f.baseX + sin(t * f.freqX * TAU + f.phase) * f.ampX * mir
  f.pos.y = f.baseY + sin(t * f.freqY * TAU + f.phase * 1.7) * f.ampY

  # analytic vertical velocity for reversal detection
  f.curVy = cos(t * f.freqY * TAU + f.phase * 1.7) *
            f.ampY * f.freqY * TAU * mir

  f.rotation += f.rotSpeed * dt
  if f.hitFlash > 0.0: f.hitFlash -= dt

proc inResetButton(mx, my, w, h: int): bool =
  mx >= w - 96 and mx <= w - 12 and my >= h - 46 and my <= h - 12

proc resetTracking =
  events.setLen(0)
  lastReversal = 0.0

# ----------------------------------------------------------------------------
# critter drawing (cats & dogs, composites of fillRect)
# ----------------------------------------------------------------------------

proc drawTriangle(cx, cy, size: int; col: Color) =
  let h = max(size div 2, 1)
  for row in 0..<h:
    let w = (row * size) div h
    let yoff = h - row
    fillRect(rect(cx - w div 2, cy - yoff, w + 1, 2), col)

proc blk(cx, cy, w, h: int; c: RGB) {.inline.} =
  ## Solid pixel block; silently skips degenerate sizes.
  if w <= 0 or h <= 0: return
  fillRect(rect(cx, cy, w, h), toColor(c))

proc headBlock(cx, cy, size: int; c: RGB) =
  ## Rounded-square head: two crossed blocks with clipped corners.
  let h = size div 2
  blk(cx - h + 3, cy - h, size - 6, size, c)
  blk(cx - h, cy - h + 3, size, size - 6, c)

proc drawGlow(cx, cy, gw, gh: int; c: RGB) =
  ## Soft elliptical aura approximated with a handful of stacked bars.
  ## Cheaper than a per-pixel radial pass, and it never pokes out as a
  ## detached square the way a four-block diamond halo does.
  const Rows = 9
  for i in 0..<Rows:
    let t = (float(i) / float(Rows - 1)) * 2.0 - 1.0
    let w = int(gw.float * sqrt(max(0.0, 1.0 - t * t)))
    let y = cy + int(t * gh.float * 0.5)
    blk(cx - w div 2, y, w, max(gh div Rows, 1) + 1, c)

proc drawEyes(cx, cy, h: int; dark, glintC: RGB) =
  let ew = max(h div 4, 3)
  let eh = max(h div 3, 4)
  let off = max(h * 2 div 5, 4)
  blk(cx - off - ew div 2, cy, ew, eh, dark)
  blk(cx + off - ew div 2, cy, ew, eh, dark)
  blk(cx - off - ew div 2 + 1, cy + 1,
      max(ew div 2, 1), max(eh div 2, 1), glintC)
  blk(cx + off - ew div 2 + 1, cy + 1,
      max(ew div 2, 1), max(eh div 2, 1), glintC)

proc drawCat(cx, cy, size: int; fur: RGB; style: ShapeKind) =
  let h = max(size div 2, 9)
  let s = h * 2
  let dark = mix(fur, Black, 0.52)
  let deeper = mix(fur, Black, 0.72)
  let light = mix(fur, White, 0.62)
  let pink = (r: 250.0, g: 150.0, b: 178.0)
  let top = cy - h

  # pointy ears peeking above the head (most of each triangle hides behind it)
  let ear = max(h * 7 div 5, 10)
  let earY = top + h * 2 div 5
  drawTriangle(cx - h div 2, earY, ear, toColor(dark))
  drawTriangle(cx + h div 2, earY, ear, toColor(dark))
  blk(cx - h div 2 - max(h div 6, 2) div 2, top - h div 8,
      max(h div 6, 2), max(h div 4, 3), pink)
  blk(cx + h div 2 - max(h div 6, 2) div 2, top - h div 8,
      max(h div 6, 2), max(h div 4, 3), pink)

  # head, with a dark rim so the critter reads against any sky
  headBlock(cx, cy, s + 4, deeper)
  headBlock(cx, cy, s, fur)

  # breed markings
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
    blk(cx - 2, top + 2, 4, 3, light)                    # little white star
    blk(cx - h div 3, cy + h div 3, h * 2 div 3, h div 3, light) # tuxedo bib
  else:
    discard

  # muzzle, nose and "w" mouth
  let my = cy + h div 5
  let mw = max(h * 7 div 10, 8)
  blk(cx - mw div 2, my, mw, max(h div 4, 3), light)
  blk(cx - 1, my - 2, 3, 2, pink)
  blk(cx - 2, my + 2, 1, 2, dark)
  blk(cx + 2, my + 2, 1, 2, dark)

  drawEyes(cx, cy - h div 4, h, deeper, White)
  # blush
  blk(cx - h * 3 div 5, cy + h div 8, 3, 2, mix(fur, pink, 0.55))
  blk(cx + h * 3 div 5, cy + h div 8, 3, 2, mix(fur, pink, 0.55))
  # whiskers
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
    # floppy ears hanging past the sides of the head
    let ew = max(h div 2, 5)
    blk(cx - h - ew div 2, top + h div 6, ew, h + h div 3, deeper)
    blk(cx + h - ew div 2, top + h div 6, ew, h + h div 3, deeper)

  headBlock(cx, cy, s + 4, deeper)
  headBlock(cx, cy, s, fur)

  # breed markings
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

  # muzzle with a big dark nose and a "w" mouth
  let my = cy + h div 5
  let mw = max(h * 8 div 10, 9)
  blk(cx - mw div 2, my, mw, max(h div 3, 4), light)
  blk(cx - 2, my - 2, 5, 3, deeper)
  blk(cx - 3, my + 2, 1, 2, dark)
  blk(cx + 3, my + 2, 1, 2, dark)
  # tongue on the cheerful breeds
  if style in {skShibaDog, skBeagle, skPoodle, skCorgiDog}:
    blk(cx - 1, my + max(h div 3, 4), 3, max(h div 5, 2), pink)

  drawEyes(cx, cy - h div 4, h, deeper, White)

  # freckles
  if style in {skBeagle, skShibaDog}:
    blk(cx - h div 2 - 1, cy + h div 8, 2, 2, dark)
    blk(cx + h div 2 - 1, cy + h div 8, 2, 2, dark)

proc drawShape(kind: ShapeKind; cx, cy, size: int; rgb: RGB; angle: float) =
  discard angle   # critters are upright; kept for signature compatibility
  case kind
  of skTabbyCat, skBlackCat, skCreamCat, skCalicoCat, skSiameseCat, skGingerCat:
    drawCat(cx, cy, size, rgb, kind)
  else:
    drawDog(cx, cy, size, rgb, kind)

# ----------------------------------------------------------------------------
# painting the dream
# ----------------------------------------------------------------------------

proc drawSky(d: Dream; w, h: int) =
  # curved 3-stop vertical gradient built from horizontal strips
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

proc drawClouds(skyMid: RGB; t: float; w, h: int) =
  # soft nebula blobs, breathing slowly and drifting sideways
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
      # coarse blob: overlapping squares in a rough circle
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
  # three rippling ribbons at different depths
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

proc drawHorizonGlow(d: Dream; t: float; w, h: int) =
  # breathing luminous band along the bottom of the sky
  let breathe = 0.75 + 0.25 * sin(t * 0.5)
  const Bands = 5
  for b in 0..<Bands:
    let bh = 10 + b * 5
    let k = (0.55 - b.float * 0.09) * breathe
    let c = toColor(mix(d.skyBot, d.accent, max(k, 0.05)))
    fillRect(rect(0, h - (Bands - b) * bh, w, bh + 2), c)

# ----------------------------------------------------------------------------
# living sky -- per-pixel procedural background
#
# The whole sky is drawn into a half-resolution uint32 buffer (0x00RRGGBB)
# and handed to the driver in one `drawRGBA` call, which upscales it with
# bilinear filtering. That turns hundreds of fillRects into one blit while
# unlocking smooth radial light, real star twinkle and flowing curtains.
# ----------------------------------------------------------------------------

# Full resolution is actually *faster* than half: the X11 path bilinearly
# resamples any downscaled image on the CPU, which costs more than the extra
# pixels. One-to-one lets the driver blit straight through.
const BgShift = 0

proc bgPack(r, g, b: float): uint32 {.inline.} =
  uint32(clamp(r, 0.0, 255.0) + 0.5) shl 16 or
  uint32(clamp(g, 0.0, 255.0) + 0.5) shl 8 or
  uint32(clamp(b, 0.0, 255.0) + 0.5)

proc addPixel(i: int; r, g, b, k: float) {.inline.} =
  ## Additive blend into the background buffer.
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
    # vignette is static for a given size, so fold it into a LUT once
    vigTable.setLen(nw * nh)
    for y in 0..<nh:
      let ny = (float(y) + 0.5) / float(nh) * 2.0 - 1.0
      let row = y * nw
      for x in 0..<nw:
        let nx = (float(x) + 0.5) / float(nw) * 2.0 - 1.0
        let v = clamp(1.0 - 0.24 * (nx * nx + ny * ny), 0.52, 1.0)
        vigTable[row + x] = uint16(v * 256.0 + 0.5)

proc renderSkyPixels(d: Dream; t, pulse, flash: float) =
  let n = bg.len
  if n == 0: return
  let invW = 1.0 / float(bgW)
  let invH = 1.0 / float(bgH)
  let scale = float(1 shl BgShift)

  # ---- 1. vertical gradient + horizon bloom + hit flash + vignette ----
  var secStart = getTicks()
  let horizonGain = 0.16 + 0.10 * sin(t * 0.7) + 0.22 * pulse
  for y in 0..<bgH:
    let k = (float(y) + 0.5) * invH
    var base =
      if k < 0.55: mix(d.skyTop, d.skyMid, smooth(k / 0.55))
      else: mix(d.skyMid, d.skyBot, smooth((k - 0.55) / 0.45))
    # warm luminous band crawling along the horizon
    let hb = max(0.0, k - 0.70) / 0.30
    let glow = hb * hb * horizonGain
    base.r += d.accent.r * glow
    base.g += d.accent.g * glow
    base.b += d.accent.b * glow
    # every hit softly lifts the whole sky; level-ups flash it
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

  # ---- 2. nebula clouds: soft radial additive glows ----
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
    if tw > 0.92 and s.sizeK > 0.45:   # occasional cross-glint
      addPixel(i, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.35)
      if sx > 0: addPixel(i - 1, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.3)
      if sx < bgW - 1: addPixel(i + 1, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.3)
      if sy > 0: addPixel(i - bgW, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.3)
      if sy < bgH - 1: addPixel(i + bgW, s.rgb.r, s.rgb.g, s.rgb.b, k * 0.3)
  msStars = getTicks() - secStart
  secStart = getTicks()

  # ---- 4. aurora curtains: shimmering additive sine ribbons ----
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

proc drawLivingSky(d: Dream; t: float; w, h: int): bool =
  ## Render and blit the procedural sky. False means "driver declined";
  ## the caller then falls back to the strip-rectangle painter.
  if not bgSupported: return false
  let resized = ensureBg(w, h)
  if bg.len == 0: return false
  inc skyTick
  # The sky moves slowly: refresh it at ~half the frame rate (and immediately
  # whenever a hit/level reaction is live). Skipped frames reuse the buffer,
  # while the blit still clears the window for the moving game layer.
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

proc drawTrails(skyMid: RGB) =
  # trails taper and melt into the current sky color
  for i in 0..<NumFloaters:
    let n = trails[i].len
    if n == 0: continue
    let half = fts[i].rgb
    for j, p in trails[i].pairs:
      let age = float(j) / float(n)          # 0 = oldest, 1 = newest
      let c = mix(skyMid, half, age * age * 0.85)
      let sz = 1 + int(age * 3.0 * fts[i].depth)
      fillRect(rect(int(p.x) - sz div 2, int(p.y) - sz div 2, sz, sz),
               toColor(c))

proc drawHaloAndBody(d: Dream; t: float) =
  for i in 0..<NumFloaters:
    let f = fts[i]
    let breathe = 1.0 + 0.12 * sin(t * f.pulseFreq * TAU + f.phase)
    let s = (f.size * breathe).int
    # hue leans toward the current dream's accent -- keeps the scene in harmony
    let tuned = mix(f.rgb, d.accent, 0.18)
    let dim = mix(d.skyMid, tuned, clamp(f.depth, 0.4, 1.0)) # far = dimmer
    # three-layer soft aura melting into the sky
    for layer in 0..<3:
      let gk = 1.0 - layer.float * 0.20
      let gw = (f.size.float * 1.72 * gk).int
      let gh = (f.size.float * 1.62 * gk).int
      let gc = mix(d.skyMid, tuned, 0.16 - layer.float * 0.035)
      drawGlow(int(f.pos.x), int(f.pos.y), gw, gh, gc)
    # hot white flash overlay right after a successful hit
    var bodyRGB = dim
    if f.hitFlash > 0.0:
      bodyRGB = mix(dim, White, clamp(f.hitFlash * 1.6, 0.0, 1.0))
    drawShape(f.shape, int(f.pos.x), int(f.pos.y), s,
              bodyRGB, f.rotation)
    # two orbiting moons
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
  # four-pointed twinkling glints: flicker in and out as they drift
  for sp in sparkles:
    let k = sp.life / sp.maxLife
    let flicker = abs(sin(sp.ph + (sp.maxLife - sp.life) * sp.tw))
    let bright = k * (0.35 + 0.65 * flicker)
    let px = int(sp.x)
    let py = int(sp.y)
    let arm = 1 + int(4.0 * flicker * k)          # arm half-length in px
    let c = toColor(mix(skyMid, sp.rgb, bright))
    fillRect(rect(px - arm, py, arm * 2, 1), c)   # horizontal arm
    fillRect(rect(px, py - arm, 1, arm * 2), c)   # vertical arm
    if flicker > 0.7:                             # bright core when twinkling
      fillRect(rect(px - 1, py - 1, 2, 2),
               toColor(mix(skyMid, White, bright)))

proc drawRings(skyMid: RGB) =
  # shock circles: dots marching outward and fading
  for rg in rings:
    let k = rg.life / rg.maxLife
    let c = toColor(mix(skyMid, rg.rgb, k))
    let dots = 20
    for i in 0..<dots:
      let a = TAU * float(i) / float(dots)
      let px = int(rg.x + cos(a) * rg.r)
      let py = int(rg.y + sin(a) * rg.r)
      fillRect(rect(px - 1, py - 1, 3, 3), c)

proc fmtClock(sec: float): string =
  let m = int(sec) div 60
  let s = int(sec) mod 60
  fmt"{m:02d}:{s:02d}"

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
  setWindowTitle("uirelays chroma arcade // cats & dogs")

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
    respawn(i, fts[i], width, height)

  var running = true
  var last = getTicks()
  var t = 0.0                    # scene time; frozen while paused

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
        # keep the whole cast inside the new viewport
        reseatAll(width, height)
      of MouseDownEvent:
        # accent as of right now (scene clock; frozen while paused)
        let nowT = t
        let accentNow = dreamAtPhase(dreamPhase).accent
        if paused:
          discard
        elif inResetButton(e.x, e.y, width, height):
          restartRun(width, height)
        else:
          inc clicks
          # --- did we hit a floater? pick the closest one under the cursor
          var hitIdx = -1
          var bestD2 = 1e12
          for i in 0..<NumFloaters:
            let dx = float(e.x) - fts[i].pos.x
            let dy = float(e.y) - fts[i].pos.y
            let rad = fts[i].size * 1.25 + 8.0   # forgiving grab radius
            let d2 = dx*dx + dy*dy
            if d2 < rad * rad and d2 < bestD2:
              bestD2 = d2
              hitIdx = i
          if hitIdx >= 0:
            # ---------- HIT ----------
            inc hits
            let prevHitT = lastHitT            # remember BEFORE updating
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
              inc combo   # quick hit extends the chain
            else:
              combo = 1   # first hit, or the chain expired: restart at 1
            if combo > bestCombo: bestCombo = combo

            # ---------- VARIETY BONUS (switch to a different object) --
            let isNew = hitsBy[hitIdx] == 0      # first contact with shape?
            inc hitsBy[hitIdx]
            var varietyBonus = 0
            if lastHitIdx >= 0 and hitIdx != lastHitIdx:
              varietyBonus = VarietyBonusPts
              inc varietyStreak
              if varietyStreak > bestVarietyStreak:
                bestVarietyStreak = varietyStreak
            elif lastHitIdx == hitIdx:
              varietyStreak = 0     # farming the same object: streak breaks
            lastHitIdx = hitIdx
            var pts = combo + varietyBonus
            if isNew: pts += DiscoveryBonusPts
            score += pts

            fts[hitIdx].hitFlash = 0.6
            hudPulse = 0.5
            nameFlash = 0.9
            lastNamedIdx = hitIdx
            bgPulse = min(1.0, bgPulse + 0.55)   # the nebula inhales

            let fx = fts[hitIdx].pos.x
            let fy = fts[hitIdx].pos.y
            let fcol = fts[hitIdx].rgb
            let nm = shapeName(fts[hitIdx].shape)
            # celebratory FX: rings + spark burst + SPARKLES + popups
            spawnRing(fx, fy, fcol, 90.0 + combo.float * 25.0)
            if combo >= 3:
              spawnRing(fx, fy, accentNow, 140.0)  # extra ring on hot streaks
            spawnSparks(fx, fy, fcol, 30, 260.0)
            spawnSparkles(fx, fy, fcol, 12)
            spawnSparkles(fx, fy, White, 5)
            spawnPopup(fx, fy - 18.0, fmt"+{pts}", mix(fcol, White, 0.4))
            # object name + running session tally, right at the impact
            spawnPopup(fx, fy + 6.0,
                       fmt"{nm} x{hitsBy[hitIdx]}",
                       mix(fcol, White, 0.6))
            spawnPopup(fx, fy + 22.0, reactionTxt,
                       mix(accentNow, White, 0.5))
            if varietyBonus > 0:
              spawnPopup(fx, fy + 38.0, fmt"variety! +{varietyBonus}",
                         accentNow)
              spawnSparkles(fx, fy, accentNow, 6)
              if varietyStreak >= 3:
                spawnRing(fx, fy, White, 110.0)
            if isNew:
              # FIRST CONTACT: discovery celebration
              spawnPopup(fx, fy - 36.0,
                         fmt"new! {nm} +{DiscoveryBonusPts}",
                         mix(StarTints[0], White, 0.3))
              spawnSparkles(fx, fy, StarTints[0], 14)
              spawnRing(fx, fy, StarTints[0], 160.0)
            # the caught object flees: respawn elsewhere (current viewport!)
            trails[hitIdx].setLen(0)
            respawn(hitIdx, fts[hitIdx], width, height)

            # ---------- LEVEL UP? (progressive: 10, then +5 each level) --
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
                            StarTints[rand(low(StarTints) .. high(StarTints))],
                            30, 300.0)
          else:
            # ---------- MISS ----------
            combo = 0
            inc misses
            spawnSparks(float(e.x), float(e.y),
                        mix(dreamAt(nowT).skyMid, White, 0.35), 10, 90.0)
          resetTracking()
      of MouseMoveEvent:
        mouseX = e.x
        mouseY = e.y
        mouseSeen = true
        # faint stardust in the cursor's wake (throttled)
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
          dreamPhase = float(int(dreamPhase) + 1)   # skip to next dream
          bgFlash = 0.7
        else: discard
      else: discard

    let now = getTicks()
    let realDt = clamp(float(now - last) / 1000.0, 0.0, 0.06)
    last = now
    var dt = realDt
    if not paused:
      t += realDt
      # hot combos pull the sky through its dreams faster
      let dreamRate = 1.0 + float(combo) * 0.12 + float(level - 1) * 0.05
      dreamPhase += realDt * dreamRate / DreamPeriod
      # let the sky's reactions cool off
      bgPulse = max(0.0, bgPulse - realDt * 1.8)
      bgFlash = max(0.0, bgFlash - realDt * 1.6)
      mouseDust -= realDt
    else:
      dt = 0.0

    # rolling FPS estimate (real time, so pause still reports the refresh rate)
    fpsFrames += 1
    fpsClock += realDt
    if fpsClock >= 0.5:
      fps = float(fpsFrames) / fpsClock
      fpsFrames = 0
      fpsClock = 0.0
      when defined(skyDebug):
        echo "fps ", fps, "  render ", lastRenderMs, " (base ", msBase,
             " clouds ", msClouds, " stars ", msStars, " aurora ", msAurora,
             ")  blit ", lastBlitMs

    # --- which dream are we in? ---
    let d = dreamAtPhase(dreamPhase)

    # --- update ---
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
      sparks = sparks[sparks.len - 900 .. ^1]   # keep only the newest 900

    # sparkle physics (slow drift upward)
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

    # popup physics (drift upward, fade out)
    for k in countdown(popups.len - 1, 0):
      popups[k].y -= 26.0 * dt
      popups[k].life -= dt
      if popups[k].life <= 0.0:
        fastDelete(popups, k)

    # comet schedule (a bit livelier on higher levels)
    if t >= nextComet:
      spawnComet(width, height)
      nextComet = t + rand(4.0 .. 10.0)
    for k in countdown(comets.len - 1, 0):
      comets[k].x += comets[k].vx * dt
      comets[k].y += comets[k].vy * dt
      comets[k].life -= dt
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

    # --- per-object tallies for the HUD ---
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
      # Driver cannot take RGBA pixels: paint the strip-rectangle sky.
      drawSky(d, width, height)
      drawClouds(d.skyMid, t, width, height)
      drawStars(d.skyTop, t, width, height)
      drawAurora(d, t, width, height)
      drawHorizonGlow(d, t, width, height)
    drawComets(d.skyMid)
    drawTrails(d.skyMid)
    drawHaloAndBody(d, t)
    drawSparks(d.skyMid)
    drawRings(d.skyMid)

    # cursor aura: three dotted diamond halos in the current accent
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

    # glowing level-up frame around the whole screen
    if levelFlash > 0.0:
      let th = max(int(26.0 * levelFlash), 1)
      let cEdge = toColor(mix(d.skyMid, d.accent, clamp(levelFlash, 0.0, 1.0)))
      fillRect(rect(0, 0, width, th), cEdge)
      fillRect(rect(0, height - th, width, th), cEdge)
      fillRect(rect(0, 0, th, height), cEdge)
      fillRect(rect(width - th, 0, th, height), cEdge)

    # floating popups
    for p in popups:
      let k = p.life / p.maxLife
      let c = toColor(mix(d.skyMid, p.rgb, 0.35 + k * 0.65))
      let tx = int(p.x) - measureText(font, p.text).w div 2
      discard drawText(font, tx, int(p.y), p.text, c, toColor(d.skyMid))

    # sparkles go on top of almost everything
    drawSparkles(d.skyMid)

    # Reset button, framed with the current accent
    fillRect(rect(width - 96, height - 46, 84, 34),
             toColor(mix(d.skyMid, d.accent, 0.45)))
    fillRect(rect(width - 92, height - 42, 76, 26), toColor(d.skyMid))
    discard drawText(font, width - 74, height - 36, "Reset",
                     color(255, 255, 255), toColor(d.skyMid))

    # ---- wide framed scoreboard panel, FLUSH to the RIGHT edge ----
    # All inner elements lay themselves out from measured/estimated text
    # widths, so ever-growing numbers never cross the frame line.
    # Narrower windows shrink the scoreboard so the left-hand log and roster
    # keep their own column instead of being overprinted.
    let pnlW = min(clamp(width - 440, 320, 460), max(width - 40, 240))
    let pnlH = 126
    let px = width - pnlW - PnlMargin
    let py = 0
    let innerR = px + pnlW - 10       # right boundary for any inner text
    let borderC = if combo >= 3:                    # hot streaks glow
                    mix(d.accent, White, 0.3 + 0.3 * sin(t * 10.0))
                  else:
                    mix(d.skyMid, d.accent, 0.55 + hudPulse)
    fillRect(rect(px, py, pnlW, pnlH), toColor(borderC))          # frame
    fillRect(rect(px + 3, py + 3, pnlW - 6, pnlH - 6),
             toColor(mix(d.skyMid, Black, 0.62)))                 # panel body
    fillRect(rect(px + 3, py + 3, pnlW - 6, 2),
             toColor(mix(d.accent, White, 0.4)))
    let panelBg = mix(d.skyMid, Black, 0.62)

    # big score readout -- the PTS tag follows the score's actual width
    let scoreTxt = fmt"{score}"
    discard drawText(bigFont, px + 16, py + 12, scoreTxt,
                     toColor(mix(d.accent, White, 0.55)),
                     toColor(panelBg))
    discard drawText(font, px + 16 + measureText(bigFont, scoreTxt).w + 10,
                     py + 22, "PTS",
                     toColor(mix(d.skyMid, White, 0.5)),
                     toColor(panelBg))
    # level badge, RIGHT-ALIGNED against the inner frame edge
    let lvlTxt = fmt"LEVEL {level}"
    discard drawText(font, innerR - measureText(font, lvlTxt).w, py + 20,
                     lvlTxt,
                     toColor(mix(d.accent, White, 0.4)),
                     toColor(panelBg))

    # stat lines
    let avgTxt = if reactionCount > 0:
                   fmt"{reactionSum / float(reactionCount):4.2f}s"
                 else: " -- "
    let bestTxt = if bestReaction > 0.0: fmt"{bestReaction:4.2f}s" else: " -- "
    discard drawText(font, px + 16, py + 44,
      fmt"hits {hits}  combo x{combo}  best x{bestCombo}" &
        (if combo >= 3: "  ON FIRE!" else: ""),
      toColor(mix(objRGBs[OddIdx], White, 0.4)),
      toColor(panelBg))
    discard drawText(font, px + 16, py + 60,
      fmt"time {fmtClock(t)}  avg {avgTxt}  best {bestTxt}  {fps:2.0f}fps",
      color(240, 240, 240), toColor(panelBg))
    # two columns in the wide panel: variety stats left, per-critter right
    discard drawText(font, px + 16, py + 76,
      fmt"unique {uniqueShapes}/{NumFloaters}  var x{varietyStreak} best {bestVarietyStreak}" &
        (if varietyStreak >= 3: "!" else: ""),
      toColor(mix(d.accent, White, 0.25)),
      toColor(panelBg))
    # right column, RIGHT-ALIGNED so long critter names cannot overflow
    let topTxt = fmt"top {topName} ({topCount})"
    discard drawText(font, innerR - measureText(font, topTxt).w, py + 76,
      topTxt,
      toColor(mix(d.skyMid, White, 0.6)),
      toColor(panelBg))
    discard drawText(font, px + 16, py + 92,
      fmt"new breed = +{DiscoveryBonusPts}   switching = +{VarietyBonusPts}" &
        fmt"   misses {misses}",
      toColor(mix(d.skyMid, White, 0.6)),
      toColor(panelBg))

    # live combo-timer bar: drains toward the next chain break
    if combo > 0 and lastHitT >= 0.0:
      let remain = clamp(ComboWindow - (t - lastHitT), 0.0, ComboWindow)
      let bw = pnlW - 14
      fillRect(rect(px + 8, py + 114, bw, 6),
               toColor(mix(d.skyMid, Black, 0.5)))
      fillRect(rect(px + 8, py + 114, int(bw.float * remain / ComboWindow), 6),
               toColor(mix(d.accent, White, 0.35)))

    # ---- critter wave log (top-left, clears the right-side scoreboard) ----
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

    # ---- per-critter roster (below the critter log, left edge) ----
    # Two columns of 6: each breed with its current-session click count.
    # Untagged critters show as dim "--", hunted ones glow with their color.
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
      var lineC = mix(d.skyMid, White, 0.22)          # untagged: dim
      var lineTxt = fmt"{nm:>9}  --"
      if cnt > 0:
        lineTxt = fmt"{nm:>9}  x{cnt}"
        lineC = mix(d.skyMid, objRGBs[i], 0.85)
        if i == lastNamedIdx and nameFlash > 0.0:     # just hit: pulse
          lineC = mix(lineC, White, clamp(nameFlash, 0.0, 1.0))
      discard drawText(font, rx, yy, lineTxt, toColor(lineC),
                       toColor(d.skyMid))

    # ---- level progress bar (bottom-left) ----
    let prog = clamp(float(hits - levelBase) / float(hitsForLevel(level)), 0.0, 1.0)
    fillRect(rect(12, height - 46, 124, 10),
             toColor(mix(d.skyMid, d.accent, 0.22)))
    fillRect(rect(12, height - 46, int(124.0 * prog), 10),
             toColor(mix(d.accent, White, 0.30)))
    discard drawText(font, 142, height - 49,
      fmt"LV {level}: {hitsForLevel(level) - (hits - levelBase)} hits to go",
      color(230, 230, 230), toColor(d.skyMid))

    discard drawText(font, 12, height - 20,
      "pet the cats & dogs!  |  space: pause  |  R: restart  |  D: next dream  |  esc: quit",
      color(230, 230, 230), toColor(d.skyMid))

    # paused overlay, centred and unmissable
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
    # adaptive pacing: aim for ~60 fps without oversleeping slow frames
    let spent = getTicks() - frameStart
    if spent < 16:
      sleep(int(16 - spent))

  closeFont(font)
  closeFont(bigFont)
  echo(" ppTOP vibed with Nim 2.4.0 - 2026-11-30")
  shutdown()
  echo(" Thats it goodbye ppTOP 2026-11-30")
main()
