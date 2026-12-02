-- the teachers: who plays to the parrot, and what they play.
--
-- A phrase is a list of { time, engine command, args... } and its length.
-- Each comes from a seed, so "the same again" plays the same phrase.

local T = {}

T.LIST = {
  { key = "mic", name = "you", long = "you, at the microphone" },
  { key = "whistler", name = "the whistler", long = "the whistler" },
  { key = "piano", name = "the piano", long = "the piano" },
  { key = "drums", name = "the drummer", long = "the drummer" },
  { key = "house", name = "the house", long = "the sounds of the house" },
}

function T.rng(seed)
  local s = math.floor(seed) % 2147483646 + 1
  local function r(a, b)
    s = (s * 16807) % 2147483647
    local u = (s - 1) / 2147483646
    if a then return a + (b - a) * u end
    return u
  end
  -- the first draws of a small seed are all near 0: let it run a little
  for _ = 1, 4 do r() end
  return r
end

local function pick(r, t) return t[math.floor(r() * #t) + 1] end

-- ------------------------------------------------------------------------
-- the whistler: a wolf whistle, a little tune, a call, a trill. Lips and
-- tongue: notes slurred (the pitch glides) or tongued (a gap first).

local function whistler(r)
  local ev = {}
  local function w(t, f, a, glide, vib) ev[#ev + 1] = { t, "whistle", f, a, glide or 0.03, vib or 0 } end
  local kind = pick(r, { "wolf", "tune", "tune", "tune", "call", "trill" })
  local key = pick(r, { 988, 1047, 1175, 1319, 1397 })
  local t = 0
  if kind == "wolf" then
    w(0, 900, 0, 0.005)
    w(0.02, 2600, 1, 0.12)
    w(0.22, 1300, 0.9, 0.18)
    w(0.42, 1300, 0, 0.03)
    w(0.60, 950, 0, 0.005)
    w(0.62, 2500, 1, 0.12)
    w(0.82, 700, 0.8, 0.45)
    w(1.38, 650, 0, 0.06)
    t = 1.45
  elseif kind == "tune" then
    local scale = { 0, 2, 4, 7, 9, 12, 14, 16 }
    local n = math.floor(r(5, 9.99))
    local deg = math.floor(r(1, 4.99))
    local f = key * 2 ^ (scale[deg] / 12)
    w(0, f, 0, 0.005)
    t = 0.02
    for i = 1, n do
      deg = math.max(1, math.min(#scale, deg + pick(r, { -2, -1, -1, 1, 1, 2, 0 })))
      local nf = key * 2 ^ (scale[deg] / 12)
      local last = i == n
      local d = last and r(0.5, 0.8) or pick(r, { 0.14, 0.14, 0.28, 0.28, 0.42 })
      if i > 1 and r() < 0.4 then
        w(t, nf, 0.9, 0.05)
      else
        w(t, f, 0, 0.02)
        w(t + 0.035, nf, 0.95, 0.008)
      end
      if last then w(t + 0.15, nf, 0.85, 0.05, 0.012) end
      t = t + d
      f = nf
    end
    w(t, f * 0.97, 0, 0.08)
    t = t + 0.1
  elseif kind == "call" then
    local hi, lo = key * 1.5, key * 1.19
    w(0, hi, 0, 0.005)
    for k = 0, math.floor(r(1, 2.99)) do
      local a = 0.02 + k * 0.62
      w(a, hi, 1, 0.01)
      w(a + 0.16, lo, 0.9, 0.12)
      w(a + 0.42, lo, 0, 0.03)
      w(a + 0.5, hi, 0, 0.005)
      t = a + 0.5
    end
  else
    local n1 = key * 1.335
    local n2 = n1 * 1.122
    w(0, n1, 0, 0.005)
    w(0.02, n1, 1, 0.01)
    t = 0.06
    for k = 1, 18 do
      w(t, (k % 2 == 1) and n2 or n1, 1, 0.015)
      t = t + 0.042
    end
    w(t, key * 0.9, 0.8, 0.3)
    w(t + 0.35, key * 0.88, 0, 0.05)
    t = t + 0.42
  end
  ev[#ev + 1] = { t, "whistle_end" }
  local names = { wolf = "a wolf whistle", tune = "a little tune", call = "a call", trill = "a trill" }
  return ev, t + 0.1, names[kind]
end

-- ------------------------------------------------------------------------
-- the piano: a melody over a bass note, an arpeggio, chords, a run

local MAJOR = { 0, 2, 4, 5, 7, 9, 11 }

local function piano(r)
  local ev = {}
  local tonic = pick(r, { 261.63, 293.66, 329.63, 349.23, 392.0 })
  local beat = 60 / r(96, 124)
  local function hz(deg)
    local o = math.floor(deg / 7)
    return tonic * 2 ^ ((MAJOR[deg % 7 + 1] + 12 * o) / 12)
  end
  local function note(t, deg, vel, dur) ev[#ev + 1] = { t, "piano", hz(deg), vel, dur } end
  local kind = pick(r, { "melody", "melody", "arpeggio", "chords", "run" })
  local t = 0
  if kind == "melody" then
    local deg = math.floor(r(0, 4.99))
    note(0, -7, 0.5, beat * 3)
    local n = math.floor(r(6, 9.99))
    for i = 1, n do
      local last = i == n
      local d = last and beat * 2 or beat * pick(r, { 0.5, 0.5, 1, 1, 1.5 })
      note(t, deg, r(0.55, 0.8), last and d or d * 0.9)
      t = t + d
      deg = math.max(-2, math.min(9, deg + pick(r, { -2, -1, -1, 1, 1, 2, 0 })))
      if i == n - 1 then deg = pick(r, { 0, 2, 4, 7 }) end
    end
  elseif kind == "arpeggio" then
    local degs = { 0, 2, 4, 7, 9, 11, 14 }
    for i, d in ipairs(degs) do note((i - 1) * beat / 2, d, 0.5 + i * 0.04, beat) end
    t = #degs * beat / 2
    for _, d in ipairs({ -7, 0, 4, 7 }) do note(t, d, 0.7, beat * 2.5) end
    t = t + beat * 2.5
  elseif kind == "chords" then
    local prog = pick(r, { { 0, 3, 4, 0 }, { 0, 5, 3, 4 }, { 0, 4, 5, 3 } })
    for i, root in ipairs(prog) do
      local at = (i - 1) * beat * 2
      local dur = (i == #prog) and beat * 3 or beat * 1.9
      note(at, root - 7, 0.55, dur)
      for _, k in ipairs({ 0, 2, 4 }) do note(at + 0.01 * k, root + k, 0.6, dur) end
    end
    t = (#prog - 1) * beat * 2 + beat * 3
  else
    local d = beat / 4
    for i = 0, 7 do note(i * d, i, 0.5 + i * 0.03, d * 1.2) end
    note(8 * d, 9, 0.8, beat * 2)
    note(8 * d, -7, 0.6, beat * 2)
    t = 8 * d + beat * 2
  end
  local names = { melody = "a melody", arpeggio = "an arpeggio", chords = "some chords", run = "a run" }
  return ev, t + 0.4, names[kind]
end

-- ------------------------------------------------------------------------
-- the drummer, on the 808: a beat, a fill, claps, a latin pattern. One
-- bar, then the downbeat that ends it.

local KIT = { BD = 1, SD = 2, CH = 3, OH = 4, CP = 5, LT = 6, MT = 7, HT = 8, RS = 9, CB = 10 }

local PATTERNS = {
  beat = {
    { BD = "x.....x...x.....", SD = "....x.......x...", CH = "x.x.x.x.x.x.x.o." },
    { BD = "x..x....x.x.....", SD = "....x.......x..o", CH = "xoxoxoxoxoxoxoxo" },
    { BD = "x.......x..x....", SD = "....x.......x...", CH = "x.x.x.x.x.x.x...", OH = "..............x." },
  },
  fill = {
    { BD = "x...............", SD = "x.x.x.x.oooox.x.", HT = "........xx......", MT = "..........xx....", LT = "............xxx." },
    { BD = "x.......x.......", SD = "....x.....x.xxxx", CH = "x.x.x.x.........", HT = "........x.......", LT = "..........x....." },
  },
  clap = {
    { BD = "x..x..x...x..x..", CP = "....x.......x...", CH = "..x...x...x...x." },
    { BD = "x.......x.......", CP = "....x.......x.xx", RS = "..x.....x..x...." },
  },
  latin = {
    { CB = "x.x.xx.x.x.xx.x.", RS = "x..x..x...x.x...", BD = "x.......x.......", LT = "...........x..x.", MT = "......x........." },
  },
}

local function drums(r)
  local ev = {}
  local step = 60 / r(100, 126) / 4
  local kind = pick(r, { "beat", "beat", "fill", "clap", "latin" })
  local pat = pick(r, PATTERNS[kind])
  for name, s in pairs(pat) do
    for i = 1, #s do
      local c = s:sub(i, i)
      if c ~= "." then ev[#ev + 1] = { (i - 1) * step, "drum", KIT[name], c == "x" and 0.9 or 0.5 } end
    end
  end
  ev[#ev + 1] = { 16 * step, "drum", KIT.BD, 1 }
  ev[#ev + 1] = { 16 * step, "drum", (kind == "latin") and KIT.CB or KIT.OH, 0.8 }
  table.sort(ev, function(a, b) return a[1] < b[1] end)
  local names = { beat = "a beat", fill = "a fill", clap = "claps", latin = "a latin beat" }
  return ev, 16 * step + 0.7, names[kind]
end

-- ------------------------------------------------------------------------
-- the house: the telephone, the doorbell, the microwave, the kettle, the
-- door (what parrots kept in a house are known to pick up)

local HOUSE = {
  { "the telephone", 1.7 },
  { "the doorbell", 3.3 },
  { "the microwave", 1.5 },
  { "the kettle", 3.1 },
  { "the door", 0 },
}

local function house(r)
  local kind = math.floor(r(1, 5.99))
  local x, len = 0, HOUSE[kind][2]
  if kind == 3 then x = pick(r, { 1800, 2000, 2400 }) end
  if kind == 5 then
    x = r(1.2, 2.0)
    len = x + 0.15
  end
  return { { 0, "house", kind, x } }, len, HOUSE[kind][1]
end

local MAKERS = { whistler = whistler, piano = piano, drums = drums, house = house }

-- the phrase a teacher plays from a seed: events, length (s), its name
function T.phrase(key, seed)
  local make = MAKERS[key]
  if not make then return {}, 0, "" end
  return make(T.rng(seed))
end

return T
