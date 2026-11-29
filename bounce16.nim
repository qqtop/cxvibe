## bounce16.nim -- "CHROMA ARCADE DELUXE" -- uirelays floating demo, game edition.
##
## Everything from before, now with a proper collection meta-game:
##   * Wide framed scoreboard panel pinned FLUSH to the RIGHT edge of
##     the window (tracks any resize) with a BIG score readout, combo
##     counter, play clock, average + best reaction times, per-object
##     tallies and a live combo-timer bar. The header lays itself out
##     dynamically, so growing numbers never cross the frame line.
##   * VARIETY BONUS: hitting a DIFFERENT object than your last hit pays
##     +3 extra points and keeps a variety streak alive; farming the
##     same object resets the streak.
##   * FIRST CONTACT: the first time you ever tag a shape you earn a
##     +10 discovery bonus with a "new!" popup and extra sparkles.
##   * Every hit pops the OBJECT NAME + its running session tally
##     ("hexagon x4") right at the impact point.
##   * A per-object ROSTER panel (left edge) lists all 12 shapes with
##     their current-session click counts, so you can hunt the zeros.
##   * Every successful hit erupts in SPARKLES: four-pointed twinkling
##     star glints that flicker, drift and fade -- plus the shock ring,
##     spark burst, white flash and floating score popup from before.
##   * Progressive levels: level 1 needs 10 hits, each later level
##     needs 5 more (10, 15, 20, ...). Level-ups flash a glowing
##     frame around the whole screen and rain extra comets.
##   * Hot combos (x3+) tint the scoreboard border and spawn extra rings.
##   * Objects roam the WHOLE window: spawn anchors are chosen from the
##     current viewport, and any resize re-seats floaters that would
##     drift outside the new bounds, so they always fill the screen.
##   * Six sky dreams, nebula clouds, colored stars, aurora ribbons,
##     horizon glow, comets, moons, tapered trails -- all kept.
##   * Pinwheel wave log at the TOP-LEFT; reversals spark bursts;
##     Esc wakes you up.
##
## Compile:  nim c -r -d:gtk4 bounce16
## (Default backend on Linux is X11; override with -d:sdl3, -d:sdl2, -d:gtk4)
## 2026-11-23 LUMO nim c -r -d:gtk4 bounce16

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

proc dreamAt(t: float): Dream =
  ## Interpolated sky + accent colors at scene time `t`.
  let seg = (t / DreamPeriod) mod PhaseCount.float
  let i0 = int(seg) mod PhaseCount
  let i1 = (i0 + 1) mod PhaseCount
  let kf = smooth(seg - floor(seg))
  result.name = if kf < 0.5: DreamNames[i0] else: DreamNames[i1]
  result.skyTop = mix(SkyTop[i0], SkyTop[i1], kf)
  result.skyMid = mix(SkyMid[i0], SkyMid[i1], kf)
  result.skyBot = mix(SkyBot[i0], SkyBot[i1], kf)
  result.accent = mix(AccentKeys[i0], AccentKeys[i1], kf)

# ----------------------------------------------------------------------------
# floaters & friends
# ----------------------------------------------------------------------------

type
  ShapeKind = enum
    skSquare, skDiamond, skTriangle, skStar, skZigzag,
    skBowtie, skHourglass, skChevron, skHexagon, skPacman,
    skCross, skPinwheel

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
  CharW = 9              # estimated width of one small-font character, px
  BigCharW = 17          # estimated width of one big-font character, px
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

  objRGBs: array[NumFloaters, RGB] = [
    (r: 120.0, g: 250.0, b: 120.0), (r: 80.0,  g: 170.0, b: 250.0),
    (r: 250.0, g: 120.0, b: 120.0), (r: 250.0, g: 230.0, b: 110.0),
    (r: 250.0, g: 130.0, b: 250.0), (r: 100.0, g: 240.0, b: 240.0),
    (r: 240.0, g: 240.0, b: 140.0), (r: 250.0, g: 140.0, b: 110.0),
    (r: 130.0, g: 130.0, b: 250.0), (r: 230.0, g: 230.0, b: 230.0),
    (r: 150.0, g: 250.0, b: 200.0), (r: 255.0, g: 80.0,  b: 200.0)
  ]

proc hitsForLevel(lvl: int): int = BaseHitsPerLevel + (lvl - 1) * 5

proc shapeName(k: ShapeKind): string =
  ## Human-readable shape name: "skStar" -> "star".
  var s = $k
  result = s.substr(2)   # strip the "sk" prefix

proc estW(s: string; big = false): int =
  ## Rough on-screen width of a rendered string, in pixels.
  (if big: BigCharW else: CharW) * s.len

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
  f.size = (case f.shape
            of skStar, skPinwheel, skZigzag: 22.0 + rand(8.0)
            of skTriangle, skChevron, skPacman: 30.0 + rand(8.0)
            else: 24.0 + rand(10.0)) * f.depth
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
    stars.add(Star(u: rand(1.0), v: rand(0.85),
                   tw: rand(0.5 .. 3.0), ph: rand(TAU),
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
# shape drawing (composites of fillRect, as before)
# ----------------------------------------------------------------------------

proc drawDiamond(cx, cy, size: int; col: Color) =
  let h = size div 2
  fillRect(rect(cx - h div 2, cy - h, h div 2, h div 2), col)
  fillRect(rect(cx - h div 2, cy, h div 2, h div 2), col)
  fillRect(rect(cx, cy - h, h div 2, h div 2), col)
  fillRect(rect(cx, cy, h div 2, h div 2), col)

proc drawTriangle(cx, cy, size: int; col: Color) =
  let h = size div 2
  for row in 0..<h:
    let w = (row * size) div h
    let yoff = h - row
    fillRect(rect(cx - w div 2, cy - yoff, w, 2), col)

proc drawStar(cx, cy, size: int; col: Color; angle: float) =
  let h = size div 2
  let spikes = 5
  let outerR = h.float
  let innerR = h.float / 2
  for i in 0..<spikes:
    let a1 = (i.float * 2.0 * PI / spikes.float) + angle
    let p1 = (x: cx.float + outerR * cos(a1), y: cy.float + outerR * sin(a1))
    let a2 = ((i.float * 2.0 + 1.0) * PI / spikes.float) + angle
    let p2 = (x: cx.float + innerR * cos(a2), y: cy.float + innerR * sin(a2))
    fillRect(rect(int(p1.x) - 2, int(p1.y) - 2, 5, 5), col)
    fillRect(rect(int(p2.x) - 2, int(p2.y) - 2, 3, 3), col)

proc drawZigzag(cx, cy, size: int; col: Color) =
  let h = size div 4
  fillRect(rect(cx - size div 2, cy - h, size, h), col)
  fillRect(rect(cx - size div 2 + 6, cy, size - 12, h), col)
  fillRect(rect(cx - size div 2 + 12, cy + h, size - 24, h), col)
  fillRect(rect(cx - size div 2 + 18, cy + h * 2, size - 36, h), col)

proc drawBowtie(cx, cy, size: int; col: Color) =
  let h = size div 2
  fillRect(rect(cx - h div 2, cy - h, h, h div 2), col)
  fillRect(rect(cx, cy - h div 2, h, h div 2), col)
  fillRect(rect(cx - h, cy + h div 2, h, h div 2), col)
  fillRect(rect(cx - h div 2, cy, h, h div 2), col)

proc drawHourglass(cx, cy, size: int; col: Color) =
  let h = size div 2
  fillRect(rect(cx - h, cy - h, h div 2, h div 2), col)
  fillRect(rect(cx - h div 4, cy - h div 4, h div 2, h div 2), col)
  fillRect(rect(cx + h div 4, cy + h div 4, h div 2, h div 2), col)
  fillRect(rect(cx + h div 2, cy, h div 2, h div 2), col)

proc drawChevron(cx, cy, size: int; col: Color) =
  let h = size div 2
  fillRect(rect(cx - h, cy - h div 2, h, h), col)
  fillRect(rect(cx - h div 2, cy - h div 4, h div 2, h div 2), col)
  fillRect(rect(cx + h div 4, cy - h div 4, h div 2, h div 2), col)
  fillRect(rect(cx + h div 2, cy - h div 2, h div 2, h), col)

proc drawHexagon(cx, cy, size: int; col: Color) =
  let h = size div 2
  fillRect(rect(cx - h div 2, cy - h, h, h div 3), col)
  fillRect(rect(cx - h, cy - h div 3, h, h div 3), col)
  fillRect(rect(cx - h, cy, h, h div 3), col)
  fillRect(rect(cx - h div 2, cy + h div 3, h, h div 3), col)
  fillRect(rect(cx, cy - h div 3, h, h div 3), col)
  fillRect(rect(cx, cy, h, h div 3), col)

proc drawPacman(cx, cy, size: int; col: Color) =
  let h = size div 2
  let mouth = 6
  for dy in -h..h:
    let w = int(sqrt(float(h*h - dy*dy)))
    if dy < -mouth or dy > mouth: continue
    fillRect(rect(cx - w div 2, cy + dy - 1, w, 2), col)

proc drawPinwheel(cx, cy, size: int; col: Color; angle: float) =
  let h = size div 2
  for arm in 0..<4:
    let a = angle + arm.float * (PI / 2.0)
    let armLen = h - 3
    let startX = int(cos(a) * 4)
    let startY = int(sin(a) * 4)
    let endX = int(cos(a) * armLen.float)
    let endY = int(sin(a) * armLen.float)
    fillRect(rect(cx + endX - 2, cy + endY - 2, 5, 5), col)
    fillRect(rect(cx + startX - 1, cy + startY - 1,
                  max(abs(endX - startX), 2), 3), col)
    fillRect(rect(cx + startX - 1, cy + startY - 1,
                  3, max(abs(endY - startY), 2)), col)

proc drawCross(cx, cy, size: int; col: Color) =
  let h = size div 2
  let thick = size div 4
  fillRect(rect(cx - thick div 2, cy - h, thick, size), col)
  fillRect(rect(cx - h, cy - thick div 2, size, thick), col)
  fillRect(rect(cx - thick div 4, cy - size div 3, thick div 2, size div 3), col)
  fillRect(rect(cx - size div 3, cy - thick div 4, size div 3, thick div 2), col)

proc drawShape(kind: ShapeKind; cx, cy, size: int; col: Color; angle: float) =
  case kind
  of skSquare:    fillRect(rect(cx - size div 2, cy - size div 2, size, size), col)
  of skDiamond:   drawDiamond(cx, cy, size, col)
  of skTriangle:  drawTriangle(cx, cy, size, col)
  of skStar:      drawStar(cx, cy, size, col, angle)
  of skZigzag:    drawZigzag(cx, cy, size, col)
  of skBowtie:    drawBowtie(cx, cy, size, col)
  of skHourglass: drawHourglass(cx, cy, size, col)
  of skChevron:   drawChevron(cx, cy, size, col)
  of skHexagon:   drawHexagon(cx, cy, size, col)
  of skPacman:    drawPacman(cx, cy, size, col)
  of skCross:     drawCross(cx, cy, size, col)
  of skPinwheel:  drawPinwheel(cx, cy, size, col, angle)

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
    # three-layer glow halo melting into the sky
    for layer in 0..<3:
      let gs = (f.size.float * (2.1 - layer.float * 0.55)).int
      let gc = toColor(mix(d.skyMid, tuned, 0.26 - layer.float * 0.06))
      fillRect(rect(int(f.pos.x) - gs div 2, int(f.pos.y) - gs div 2,
                    gs, gs), gc)
    # hot white flash overlay right after a successful hit
    var bodyCol = toColor(dim)
    if f.hitFlash > 0.0:
      bodyCol = toColor(mix(dim, White, clamp(f.hitFlash * 1.6, 0.0, 1.0)))
    drawShape(f.shape, int(f.pos.x), int(f.pos.y), s,
              bodyCol, f.rotation)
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
  let layout = createWindow(640, 480)
  var width = layout.width
  var height = layout.height

  var fm = FontMetrics()
  let font = openFont("", layout.scaled(13), fm)
  var fmBig = FontMetrics()
  let bigFont = openFont("", layout.scaled(24), fmBig)
  setWindowTitle("uirelays chroma arcade deluxe")

  randomize()
  initStars()
  initClouds(width, height)
  for i in 0..<NumFloaters:
    let shape = case i
                of 0: skSquare
                of 1: skDiamond
                of 2: skTriangle
                of 3: skStar
                of 4: skZigzag
                of 5: skBowtie
                of 6: skHourglass
                of 7: skChevron
                of 8: skHexagon
                of 9: skPacman
                of 10: skCross
                else: skPinwheel
    fts[i] = Floater(rgb: objRGBs[i], shape: shape, mirrored: i == OddIdx)
    respawn(i, fts[i], width, height)

  var running = true
  let t0 = getTicks()
  var last = getTicks()

  while running:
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
        # accent as of right now (ticks elapsed since start)
        let nowT = float(getTicks() - t0) / 1000.0
        let accentNow = dreamAt(nowT).accent
        if inResetButton(e.x, e.y, width, height):
          for i in 0..<NumFloaters:
            trails[i].setLen(0)
            respawn(i, fts[i], width, height)
            hitsBy[i] = 0
          # fresh game too
          score = 0; hits = 0; misses = 0
          combo = 0; bestCombo = 0; level = 1; levelBase = 0
          lastHitT = -1.0
          lastHitIdx = -1
          varietyStreak = 0; bestVarietyStreak = 0
          reactionSum = 0.0; reactionCount = 0
          bestReaction = 0.0
          levelFlash = 0.0
          nameFlash = 0.0; lastNamedIdx = -1
          resetTracking()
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
      of KeyDownEvent:
        if e.key == KeyEsc:
          running = false
      else: discard

    let now = getTicks()
    let dt = float(now - last) / 1000.0
    last = now
    let t = float(now - t0) / 1000.0   # scene time, starts at 0

    # --- which dream are we in? ---
    let d = dreamAt(t)

    # --- update ---
    for i in 0..<NumFloaters:
      fts[i].update(t, dt, width, height)
      trails[i].add(fts[i].pos)
      if trails[i].len > TrailMax:
        trails[i].delete(0)

    # reversal fireworks for the odd pinwheel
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
        sparks.delete(k)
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
        sparkles.delete(k)
    if sparkles.len > 500:
      sparkles = sparkles[sparkles.len - 500 .. ^1]

    # ring physics
    for k in countdown(rings.len - 1, 0):
      rings[k].r += rings[k].vr * dt
      rings[k].life -= dt
      if rings[k].life <= 0.0:
        rings.delete(k)

    # popup physics (drift upward, fade out)
    for k in countdown(popups.len - 1, 0):
      popups[k].y -= 26.0 * dt
      popups[k].life -= dt
      if popups[k].life <= 0.0:
        popups.delete(k)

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
        comets.delete(k)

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
      let tx = int(p.x) - (p.text.len * 4)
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
    let pnlW = 460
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
    discard drawText(font, px + 16 + estW(scoreTxt, true) + 10, py + 22, "PTS",
                     toColor(mix(d.skyMid, White, 0.5)),
                     toColor(panelBg))
    # level badge, RIGHT-ALIGNED against the inner frame edge
    let lvlTxt = fmt"LEVEL {level}"
    discard drawText(font, innerR - estW(lvlTxt), py + 20,
                     lvlTxt,
                     toColor(mix(d.accent, White, 0.4)),
                     toColor(panelBg))

    # stat lines
    let avgTxt = if reactionCount > 0:
                   fmt"{reactionSum / float(reactionCount):4.2f}s"
                 else: " -- "
    let bestTxt = if bestReaction > 0.0: fmt"{bestReaction:4.2f}s" else: " -- "
    discard drawText(font, px + 16, py + 44,
      fmt"hits {hits}   combo x{combo}" &
        (if combo >= 3: "  ON FIRE!" else: ""),
      toColor(mix(objRGBs[OddIdx], White, 0.4)),
      toColor(panelBg))
    discard drawText(font, px + 16, py + 60,
      fmt"time {fmtClock(t)}   avg {avgTxt}   best {bestTxt}",
      color(240, 240, 240), toColor(panelBg))
    # two columns in the wide panel: variety stats left, per-object right
    discard drawText(font, px + 16, py + 76,
      fmt"unique {uniqueShapes}/{NumFloaters}   variety x{varietyStreak}" &
        (if varietyStreak >= 3: "!" else: ""),
      toColor(mix(d.accent, White, 0.25)),
      toColor(panelBg))
    # right column, RIGHT-ALIGNED so long shape names cannot overflow
    let topTxt = fmt"most hit: {topName} ({topCount})"
    discard drawText(font, innerR - estW(topTxt), py + 76,
      topTxt,
      toColor(mix(d.skyMid, White, 0.6)),
      toColor(panelBg))
    discard drawText(font, px + 16, py + 92,
      fmt"new shape = +{DiscoveryBonusPts}   switching = +{VarietyBonusPts}" &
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

    # ---- pinwheel wave log (top-left, clears the right-side scoreboard) --
    let lx = 14
    discard drawText(font, lx, 10,
      "dream: " & d.name & "  |  pinwheel log:",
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

    # ---- per-object roster (below the pinwheel log, left edge) ----
    # Two columns of 6: each shape with its current-session click count.
    # Untagged shapes show as dim "--", hunted ones glow with their color.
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
      "hit objects! name + tally on every hit  |  miss = combo break  |  esc: quit",
      color(230, 230, 230), toColor(d.skyMid))
    refresh()
    sleep(16)

  closeFont(font)
  closeFont(bigFont)
  echo(" ppTOP vibed with Nim 2.4.0 - 2026-11-23")
  shutdown()
  echo(" Thats it goodbye ppTOP 2026-11-24")
main()
