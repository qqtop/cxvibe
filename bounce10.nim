## bounce10.nim -- "CHROMA DREAM" -- uirelays floating demo, vivid edition.
##
## Everything from bounce9, now with far richer color:
##   * SIX dreams the sky cycles through -- lagoon, orchid, ember,
##     galaxy, candy, abyss -- each a curved 3-stop gradient that
##     crossfades every ~14 seconds.
##   * Drifting nebula clouds in tint families bloom softly behind
##     the starfield, tinted by the current dream.
##   * Colored stars (gold, rose, ice, jade) twinkle in the dark.
##   * A luminous horizon glow breathes at the bottom of the sky.
##   * Floaters keep their halo, moons and tapered trails, but their
##     hues lean toward the current dream's accent so the whole
##     scene stays in harmony.
##   * Pinwheel (#11) reversals spark bursts; click = supernova +
##     respawn; Esc wakes you up.
##
## Compile:  nim c -r bounce10.nim
## (Default backend on Linux is X11; override with -d:sdl3, -d:sdl2, -d:gtk4)
## 2026-11-16 LUMO nim c -r -d:gtk4 bounce10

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

  HitEvent = object
    t: float
    travel: float
    isHigh: bool

  Spark = object
    x, y, vx, vy: float
    life, maxLife: float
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

const
  NumFloaters = 12
  OddIdx = 11
  TrailMax = 90
  MaxEvents = 6
  NumStars = 170
  NumClouds = 14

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

var
  fts: array[NumFloaters, Floater]
  trails: array[NumFloaters, seq[Vec2]]
  stars: seq[Star]
  clouds: seq[Cloud]
  sparks: seq[Spark]
  comets: seq[Comet]
  clicks: int = 0
  events: seq[HitEvent]
  lastReversal: float = 0.0
  nextComet: float = 3.0

# ----------------------------------------------------------------------------
# spawning
# ----------------------------------------------------------------------------

proc respawn(i: int; f: var Floater) =
  f.depth = rand(0.6 .. 1.2)
  f.baseX = rand(60.0 .. 580.0)
  f.baseY = rand(80.0 .. 400.0)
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

proc spawnSparks(x, y: float; rgb: RGB; count: int; power: float) =
  for n in 0..<count:
    let a = rand(TAU)
    let sp = rand(0.2 .. 1.0) * power
    let life = rand(0.5 .. 1.3)
    sparks.add(Spark(x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp,
                     life: life, maxLife: life, rgb: rgb))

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
  if f.baseX < -40.0: f.baseX = w.float + 40.0
  if f.baseX > w.float + 40.0: f.baseX = -40.0

  let mir = if f.mirrored: -1.0 else: 1.0
  f.pos.x = f.baseX + sin(t * f.freqX * TAU + f.phase) * f.ampX * mir
  f.pos.y = f.baseY + sin(t * f.freqY * TAU + f.phase * 1.7) * f.ampY

  # analytic vertical velocity for reversal detection
  f.curVy = cos(t * f.freqY * TAU + f.phase * 1.7) *
            f.ampY * f.freqY * TAU * mir

  f.rotation += f.rotSpeed * dt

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
    drawShape(f.shape, int(f.pos.x), int(f.pos.y), s,
              toColor(dim), f.rotation)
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

# ----------------------------------------------------------------------------
# main
# ----------------------------------------------------------------------------

proc main =
  let layout = createWindow(640, 480)
  var width = layout.width
  var height = layout.height

  var fm = FontMetrics()
  let font = openFont("", layout.scaled(13), fm)
  setWindowTitle("uirelays chroma dream")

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
    respawn(i, fts[i])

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
      of MouseDownEvent:
        # accent as of right now (ticks elapsed since start)
        let accentNow = dreamAt(float(getTicks() - t0) / 1000.0).accent
        if inResetButton(e.x, e.y, width, height):
          for i in 0..<NumFloaters:
            trails[i].setLen(0)
            respawn(i, fts[i])
        else:
          inc clicks
          # supernova at the click point -- sparks in every star tint
          for n in 0..<3:
            spawnSparks(float(e.x), float(e.y),
                        StarTints[rand(low(StarTints) .. high(StarTints))],
                        26, 220.0)
          spawnSparks(float(e.x), float(e.y),
                      mix(accentNow, White, 0.5), 30, 180.0)
          for i in 0..<NumFloaters:
            trails[i].setLen(0)
            respawn(i, fts[i])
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

    # comet schedule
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

    # Reset button, framed with the current accent
    fillRect(rect(width - 96, height - 46, 84, 34),
             toColor(mix(d.skyMid, d.accent, 0.45)))
    fillRect(rect(width - 92, height - 42, 76, 26), toColor(d.skyMid))
    discard drawText(font, width - 74, height - 36, "Reset",
                     color(255, 255, 255), toColor(d.skyMid))

    # HUD
    let lx = width div 2 + 20
    discard drawText(font, lx, 10,
      "dream: " & d.name & "  |  pinwheel wave log:",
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

    discard drawText(font, 12, height - 20,
      "click: supernova + new dream  |  esc: wake up  |  drifts: " & $clicks,
      color(230, 230, 230), toColor(d.skyMid))

    refresh()
    sleep(16)

  closeFont(font)
  echo(" ppTOP vibed with Nim 2.4.0 - 2026-11-15")
  shutdown()

main()
