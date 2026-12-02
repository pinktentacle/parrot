-- parrot
-- it learns what it hears
-- and sews it back together
--
-- E1 the teacher
-- K2 a lesson (the microphone:
--   hold K2 while you play)
-- K3 it talks
-- E2 faithful / fanciful
-- E3 how much it talks
-- K1+K2 play together
-- K1+K3 it repeats the last
-- K1+E1 page: room, memory
--
-- grid: teachers, its tape
-- midi: its words on the keys

engine.name = "Parrot"

local Lay = include("lib/layout")
local T = include("lib/teachers")
local M = include("lib/memory")

local g = grid.connect()
local m_in

local DATA = _path.data .. "parrot/"
local ECHO = 8              -- seconds of the teacher the engine keeps, to answer
local PAGES = { "room", "memory" }
-- Concat2's weights for its four features (zero crossings, loudness,
-- brightness, spectral tilt). Its zero-crossing feature is a log of the
-- count, so a semitone moves it by little more than two thousandths: it
-- needs a heavy weight to count for as much as loudness.
local MATCH = {
  { "everything", { 150, 1, 8, 0.5 } },
  { "loudness", { 15, 3, 1, 0 } },
  { "brightness", { 40, 0.5, 25, 2 } },
  { "pitch", { 400, 0.3, 2, 0 } },
}

local ready = false
local page = 1
local k1 = false
local msg, msg_until = nil, 0
local gauge, gauge_until = nil, 0

local in_amp, voice_amp, echo_sec, echo_t = 0, 0, 0, 0
local lesson_on = nil       -- the lesson being written
local lesson_by_key = false -- the microphone's lesson lasts while K2 is held
local together = false
local together_gen = 0
local speaking = nil        -- the stretch the parrot follows now
local talk_gen = 0
local talk_until = 0
local next_chatter = 0
local last_seed = {}
local last_lesson = nil
local selected = nil        -- the lesson chosen on the memory page
local particles = {}
local mic_phrase = nil
local confirm_forget = 0
local frame = 0

local function say(s, dur)
  msg = s
  msg_until = util.time() + (dur or 1.6)
end

local function show_gauge(left, right, v)
  gauge = { left, right, v }
  gauge_until = util.time() + 1.4
end

local function teacher() return T.LIST[params:get("teacher")] end
local function fidelity() return params:get("fidelity") / 100 end
local function debit() return params:get("debit") / 100 end
local function speech_rate() return 0.8 + 0.45 * debit() end

-- ------------------------------------------------------------------------
-- what has to happen at a moment, sent from the script's clock

local queue = {}
local function sched(t, f)
  local i = #queue
  while i > 0 and queue[i].t > t do i = i - 1 end
  table.insert(queue, i + 1, { t = t, f = f })
end

local function dispatcher()
  while true do
    local e = queue[1]
    if not e then
      clock.sleep(0.004)
    else
      local w = e.t - util.time()
      if w > 0.0012 then
        clock.sleep(math.min(w - 0.0008, 0.02))
      else
        table.remove(queue, 1)
        e.f()
      end
    end
  end
end

local function play_phrase(ev, t0)
  for _, e in ipairs(ev) do
    local cmd, args = e[2], { table.unpack(e, 3) }
    sched(t0 + e[1], function() engine[cmd](table.unpack(args)) end)
  end
end

-- ------------------------------------------------------------------------
-- the bird: where it looks, its crest, its beak, its wing

local B = { tilt = 1, crest = 0, eye = 0, beak = 0, wing = 0, bob = 0, look = 1, look_t = 0,
            blink_until = 0, next_blink = 2, happy_until = 0, shake_until = 0, stretch_until = 0, voice = 0 }

local function bird_happy() B.happy_until = util.time() + 1.0 end
local function bird_shake() B.shake_until = util.time() + 0.5 end

local function bird_update(now)
  if now > B.next_blink then
    B.blink_until = now + 0.13
    B.next_blink = now + 2 + math.random() * 5
  end
  B.eye = (now < B.blink_until) and 1 or 0
  B.voice = math.max(voice_amp, B.voice * 0.6)
  local v = B.voice
  local tilt, crest, beak, wing, bob = 1, 0, 0, 0, 0
  if lesson_on then
    -- it listens, its head down towards the teacher
    tilt = (math.floor(now * 0.8) % 3 == 2) and 1 or 0
    crest = (in_amp > 0.12) and 2 or 1
  elseif speaking or v > 0.015 then
    beak = (v > 0.07) and 2 or ((v > 0.015) and 1 or 0)
    tilt = (v > 0.1) and 2 or 1
    crest = (v > 0.12) and 2 or 1
    bob = (v > 0.15) and 1 or 0
  elseif together then
    tilt = (in_amp > 0.04) and 0 or 1
    crest = 1
    bob = (in_amp > 0.15) and 1 or 0
  else
    if now > B.look_t then
      B.look = ({ 0, 1, 1, 1, 2 })[math.random(5)]
      B.look_t = now + 1.5 + math.random() * 4
      if math.random() < 0.08 then B.stretch_until = now + 0.7 end
    end
    tilt = B.look
  end
  if now < B.stretch_until then wing = 1 end
  if now < B.happy_until then
    crest = 2
    wing = ({ 0, 0, 1, 2, 1, 2, 1, 2, 1, 0 })[math.floor((B.happy_until - now) * 10) % 10 + 1]
  end
  if now < B.shake_until then
    tilt = (math.floor(now * 14) % 2 == 0) and 0 or 2
    crest = 2
  end
  B.tilt, B.crest, B.beak, B.wing, B.bob = tilt, crest, beak, wing, bob
end

-- ------------------------------------------------------------------------
-- talking: a list of stretches of its memory (or of the echo) to follow,
-- one after the other, each a guide for Concat2

local function hush()
  talk_gen = talk_gen + 1
  speaking = nil
  engine.hush()
end

local function talk(segs, which)
  if #segs == 0 then return false end
  hush()
  local gen = talk_gen
  local t = util.time() + 0.03
  for _, s in ipairs(segs) do
    local span = s.n / M.RATE
    local dur = span / s.rate
    sched(t, function()
      if gen ~= talk_gen then return end
      engine.focus(s.ffrom or 0, s.flen or 0)
      engine.say(which or 0, s.sec or M.sec(s.from), span, s.rate, s.amp or 1, s.wob or 0, s.tr or 1)
      speaking = { from = s.from, n = s.n, t0 = util.time(), dur = dur }
    end)
    t = t + dur + (s.gap or 0)
  end
  talk_until = t
  sched(t, function() if gen == talk_gen then speaking = nil end end)
  return true
end

local function cursor_slot(now)
  if not speaking or not speaking.from then return nil end
  local k = math.floor((now - speaking.t0) / speaking.dur * speaking.n)
  if k < 0 or k >= speaking.n then return nil end
  return M.at(speaking.from, k)
end

-- what it says: the newest lessons most, and what it was taught again and again
local function choose_lesson(but)
  local n = #M.order
  if n == 0 then return nil end
  local total, w = 0, {}
  for k, id in ipairs(M.order) do
    local L = M.lessons[id]
    local same = 0
    for _, id2 in ipairs(M.order) do if M.lessons[id2].tune == L.tune then same = same + 1 end end
    w[k] = (id == but) and 0 or (0.5 + k / n) * same
    total = total + w[k]
  end
  if total <= 0 then return M.order[n] end
  local x = math.random() * total
  for k, id in ipairs(M.order) do
    x = x - w[k]
    if x <= 0 then return id end
  end
  return M.order[n]
end

-- Concat2 looks for its pieces only in the stretch of tape the segment
-- comes from (it says it with its own sounds), or everywhere
local function focus(seg, on)
  if on then
    local run = M.run_of(seg.from)
    if run then
      seg.ffrom, seg.flen = M.sec(run.from), run.n / M.RATE
    end
  end
  return seg
end

-- faithful: the lesson as it heard it, made of its own pieces. Fanciful:
-- words picked out of it (and out of others), put in another order, said
-- twice, cut short, faster or slower, higher or lower, made of pieces of
-- anything it knows; and Concat2 left more to chance in its choice
local function plan(id, faithful)
  local f, rate = fidelity(), speech_rate()
  local segs = {}
  if faithful or math.random() > f * 1.25 then
    for _, run in ipairs(M.runs(id)) do
      segs[#segs + 1] = focus({ from = run.from, n = run.n, rate = rate }, faithful or math.random() > f)
    end
    return segs
  end
  local pool = M.words(id)
  if math.random() < f then
    local other = choose_lesson(id)
    if other then for _, w in ipairs(M.words(other)) do pool[#pool + 1] = w end end
  end
  if #pool == 0 then return plan(id, true) end
  local count = math.random(1, 2 + math.floor(3 * f))
  local lastw
  for _ = 1, count do
    local w = pool[math.random(#pool)]
    if lastw and math.random() < 0.3 then w = lastw end
    local from, n = w.from, w.n
    if f > 0.5 and n > 8 and math.random() < f - 0.3 then
      local cut = math.random(4, n - 2)
      from = M.at(from, math.random(0, n - cut))
      n = cut
    end
    local tr = 1
    if f > 0.6 and math.random() < f - 0.5 then tr = ({ 0.75, 0.84, 1.19, 1.33, 1.5 })[math.random(5)] end
    segs[#segs + 1] = focus({ from = from, n = n, rate = rate * (1 + (math.random() - 0.5) * 0.5 * f),
                              wob = 0.01 + 0.08 * f, tr = tr, gap = 0.05 + math.random() * 0.25 * (1.2 - debit()) },
                            math.random() > f)
    lastw = w
  end
  return segs
end

local function chatter_gap()
  local d = debit()
  return 3 + 40 * (1 - d) ^ 2 + math.random() * 4
end

local function utter(id)
  if lesson_on then
    say("it is listening")
    return
  end
  if #M.order == 0 then
    say("it knows nothing yet: K2")
    bird_shake()
    return
  end
  talk(plan(id or choose_lesson()))
  next_chatter = util.time() + chatter_gap()
end

local function repeat_last()
  if lesson_on then return end
  local id = (last_lesson and M.lessons[last_lesson]) and last_lesson or M.order[#M.order]
  if not id then
    say("it knows nothing yet: K2")
    bird_shake()
    return
  end
  talk(plan(id, true))
  next_chatter = util.time() + chatter_gap()
end

local function say_from(slot)
  for k = 0, 10 do
    local i = M.at(slot, k)
    if M.id[i] > 0 then
      talk({ focus({ from = i, n = 15, rate = speech_rate() }, math.random() > fidelity()) })
      next_chatter = util.time() + chatter_gap()
      return
    end
  end
end

local function chatter(now)
  if lesson_on or together or speaking or #M.order == 0 or debit() < 0.02 then return end
  if now < talk_until + 0.5 or now < next_chatter then return end
  utter()
  next_chatter = now + chatter_gap()
end

-- ------------------------------------------------------------------------
-- lessons and playing together

local set_together

-- what it knows is written down after each lesson and each thing it
-- forgets (a write sent as the script closes does not get done: the engine
-- goes first)
local function save_memory()
  if not ready then return end
  if params:get("remember") ~= 2 or #M.order == 0 then
    os.remove(DATA .. "memory.wav")
    os.remove(DATA .. "memory.lua")
    return
  end
  util.make_dir(DATA)
  engine.keep(DATA .. "memory.wav")
  tab.save(M.state(), DATA .. "memory.lua")
end

-- which slots hold a lesson: the engine's head goes round only those
local function send_occ()
  local t = {}
  for i = 1, M.N do t[i] = (M.id[i] > 0) and "1" or "0" end
  engine.occ(table.concat(t))
end

local function lesson_end()
  local L = lesson_on
  if not L then return end
  lesson_on = nil
  lesson_by_key = false
  M.finish(L)
  if M.lessons[L.id] and L.peak < 0.008 then M.erase(L.id, engine.erase) end
  send_occ()
  engine.teach(0)
  if not together then engine.mic(0) end
  if not M.lessons[L.id] then
    say(teacher().key == "mic" and "it heard nothing: is the input on?" or "it heard nothing", 2.5)
    return
  end
  last_lesson = L.id
  selected = L.id
  bird_happy()
  next_chatter = util.time() + chatter_gap()
  save_memory()
end

local function lesson_begin()
  if lesson_on then return end
  if together then set_together(false) end
  hush()
  local tc = teacher()
  local seed = (params:get("lessons") == 2 and last_seed[tc.key]) or math.random(1, 999999999)
  last_seed[tc.key] = seed
  local ev, len, label = T.phrase(tc.key, seed)
  if tc.key == "mic" then label = "from the microphone" end
  local L = M.begin(params:get("teacher"), label, (tc.key ~= "mic") and (tc.key .. seed) or nil)
  lesson_on = L
  if tc.key == "mic" then engine.mic(1) end
  engine.lesson(M.sec(L.at))
  if tc.key == "mic" then
    lesson_by_key = true
    local id = L.id
    sched(util.time() + 8, function() if lesson_on and lesson_on.id == id then lesson_end() end end)
  else
    local t0 = util.time() + 0.06
    play_phrase(ev, t0)
    sched(t0 + len + 0.35, lesson_end)
  end
end

local function lesson_release()
  if not (lesson_on and lesson_by_key) then return end
  local id = lesson_on.id
  local t = math.max(util.time(), lesson_on.t0 + 0.4) + 0.15
  lesson_by_key = false
  sched(t, function() if lesson_on and lesson_on.id == id then lesson_end() end end)
end

local function together_loop(gen)
  clock.sleep(0.3)
  while together and gen == together_gen do
    local tc = teacher()
    if tc.key == "mic" then break end
    local ev, len = T.phrase(tc.key, math.random(1, 999999999))
    local t0 = util.time() + 0.05
    local e0 = echo_sec + (t0 - echo_t)
    play_phrase(ev, t0)
    clock.sleep(len + 0.05)
    if not (together and gen == together_gen) then break end
    if params:get("together") == 2 then
      -- it answers: the phrase it has just heard is its guide
      talk({ { sec = (e0 - 0.03) % ECHO, n = math.floor((len + 0.1) * M.RATE), rate = 1, wob = 0.02 } }, 1)
      clock.sleep(len + 0.6)
    else
      clock.sleep(0.4 + math.random() * 1.2)
    end
  end
end

set_together = function(on)
  if on == together then return end
  together = on
  together_gen = together_gen + 1
  local tc = teacher()
  if on then
    hush()
    if tc.key == "mic" then engine.mic(1) end
    engine.focus(0, 0)
    engine.along(params:get("together") == 1 and 1 or 0)
    if tc.key ~= "mic" then clock.run(together_loop, together_gen) end
    say(params:get("together") == 1 and "together: it sings along" or "together: it answers", 2)
  else
    engine.along(0)
    if not lesson_on then engine.mic(0) end
    engine.whistle_end()
    mic_phrase = nil
    say("on its own", 1.2)
  end
end

-- answering you: a phrase at the microphone ends when you have been quiet
-- for a while
local function mic_turns()
  if not (together and teacher().key == "mic" and params:get("together") == 2) then
    mic_phrase = nil
    return
  end
  local now = util.time()
  if speaking or now < talk_until + 0.5 then return end
  if in_amp > 0.02 then
    if not mic_phrase then mic_phrase = { start = (echo_sec - 0.15) % ECHO, t0 = now } end
    mic_phrase.last = now
  elseif mic_phrase and now - mic_phrase.last > 0.6 then
    local len = math.min(6, mic_phrase.last - mic_phrase.t0 + 0.4)
    talk({ { sec = mic_phrase.start, n = math.floor(len * M.RATE), rate = 1, wob = 0.02 } }, 1)
    mic_phrase = nil
  end
end

local function forget_all()
  hush()
  if lesson_on then lesson_end() end
  M.clear()
  engine.forget()
  send_occ()
  save_memory()
  last_lesson, selected = nil, nil
  bird_shake()
  say("it has forgotten everything", 2)
end

local function forget(id)
  if not id or not M.lessons[id] then return end
  local r = M.rank(id)
  M.erase(id, engine.erase)
  send_occ()
  save_memory()
  selected = M.order[math.min(r, #M.order)]
  if last_lesson == id then last_lesson = nil end
  bird_shake()
  say("forgotten")
end

-- ------------------------------------------------------------------------
-- drawing

local IMG = {}
local function img(name)
  if IMG[name] == nil then
    local ok, im = pcall(screen.load_png, norns.state.path .. "img/" .. name .. ".png")
    IMG[name] = ok and im or false
  end
  return IMG[name] or nil
end

local function lv(v) return util.clamp(math.floor(v + 0.5), 0, 15) end

local function lesson_level(id)
  local r, n = M.rank(id)
  if n <= 1 then return 11 end
  return lv(4 + 7 * (r - 1) / (n - 1))
end

local TX0, TX1 = Lay.memory.x0, Lay.memory.x1
local TWID = TX1 - TX0 + 1
local function tape_x(slot) return TX0 + math.floor((slot - 1) * TWID / M.N) end

local function draw_tape(now)
  local y1 = Lay.memory.y1
  for px = 0, TWID - 1 do
    local i0 = math.floor(px * M.N / TWID) + 1
    local i1 = math.floor((px + 1) * M.N / TWID)
    local a, id = 0, 0
    for i = i0, i1 do
      if M.id[i] > 0 and M.amp[i] >= a then a, id = M.amp[i], M.id[i] end
    end
    if id > 0 then
      local h = util.clamp(math.floor(a * 30 + 0.5), 1, 5)
      screen.level((id == selected and page == 2) and 15 or lesson_level(id))
      screen.rect(TX0 + px, y1 - h + 1, 1, h)
      screen.fill()
    end
  end
  local hs = lesson_on and (lesson_on.last or lesson_on.at) or M.head
  screen.level(lesson_on and ((math.floor(now * 6) % 2 == 0) and 15 or 6) or 2)
  screen.rect(tape_x(hs), Lay.memory.y0 - 1, 1, 7)
  screen.fill()
  local c = cursor_slot(now)
  if c then
    screen.level(15)
    screen.rect(tape_x(c), Lay.memory.y0 - 1, 1, 7)
    screen.fill()
  end
end

local function beak_at()
  local x, y = Lay.bird.beak_x, Lay.bird.beak_y + B.bob
  return x, y + (1 - B.tilt) * 2
end

-- the thread from the place on the tape it follows up to its beak
local function draw_thread(now)
  local c = cursor_slot(now)
  if not c then return end
  local x0, y0 = tape_x(c) + 0.5, Lay.memory.y0 - 2
  local x2, y2 = beak_at()
  x2, y2 = x2 + 1, y2 + 2
  local cx, cy = (x0 + x2) / 2 - 6, math.max(y0, y2) - 4
  screen.level(9)
  for k = 0, 40, 2 do
    local s = k / 40
    local x = (1 - s) ^ 2 * x0 + 2 * (1 - s) * s * cx + s * s * x2
    local y = (1 - s) ^ 2 * y0 + 2 * (1 - s) * s * cy + s * s * y2
    screen.pixel(math.floor(x), math.floor(y))
  end
  screen.fill()
end

-- its voice: rings going out from the beak
local function draw_voice(now)
  local v = B.voice
  if v < 0.01 then return end
  local x, y = beak_at()
  for k = 0, 2 do
    local r = 3 + ((now * 14 + k * 4) % 12)
    local l = lv(math.min(14, 4 + v * 90) * (1 - r / 16))
    if l > 0 then
      screen.level(l)
      local a1, a2 = math.pi - 0.55, math.pi + 0.55
      screen.move(x + r * math.cos(a1), y + r * math.sin(a1))
      screen.arc(x, y, r, a1, a2)
      screen.stroke()
    end
  end
end

-- what the teacher plays, going over to the parrot
local function spawn_particles(now)
  if not (lesson_on or together) or in_amp < 0.01 then return end
  if math.random() > math.min(1, in_amp * 10) then return end
  local tk = params:get("teacher")
  local x0 = Lay.teacher.x + ((tk == 1) and 14 or 22)
  local y0 = Lay.teacher.y + ((tk == 1) and 3 or 8) + math.random(-2, 2)
  particles[#particles + 1] = { x0 = x0, y0 = y0, t0 = now, life = 1.1 + math.random() * 0.4,
                                lvl = math.min(15, 9 + in_amp * 20), wob = math.random() * 6,
                                note = (tk == 2 or tk == 3) }
end

local function draw_particles(now)
  local tx, ty = Lay.bird.beak_x + 8, Lay.bird.beak_y - 3
  for k = #particles, 1, -1 do
    local p = particles[k]
    local s = (now - p.t0) / p.life
    if s >= 1 then
      table.remove(particles, k)
    else
      local x = p.x0 + (tx - p.x0) * s
      local y = p.y0 + (ty - p.y0) * s - 7 * math.sin(math.pi * s) + math.sin(s * 9 + p.wob)
      local px, py = math.floor(x), math.floor(y)
      screen.level(lv(p.lvl * (1 - s * 0.5)))
      if p.note then
        -- a little note: its head and its stem
        screen.rect(px, py, 2, 1)
        screen.rect(px + 1, py - 2, 1, 2)
      else
        screen.rect(px, py, 1, 1)
        screen.rect(px + 1, py + 1, 1, 1)
      end
      screen.fill()
    end
  end
end

local function draw_bird()
  local s, b = Lay.sprite, Lay.bird
  local body, head = img("body"), img("head")
  if body then screen.display_image_region(body, B.wing * s.bw, 0, s.bw, s.bh, b.bx, b.by + B.bob) end
  local k = (B.tilt * 3 + B.crest) * 6 + B.eye * 3 + B.beak
  if head then
    screen.display_image_region(head, (k % s.cols) * s.hw, (k // s.cols) * s.hh, s.hw, s.hh, b.hx, b.hy + B.bob)
  end
end

local function draw_room(now)
  local bg = img("room")
  if bg then screen.display_image(bg, 0, 0) end
  local tim = img("teacher")
  local tk = params:get("teacher")
  local shake = 0
  if tk == 4 and (lesson_on or together) and in_amp > 0.08 then shake = math.floor(now * 20) % 2 end
  if tim then
    local w, h = Lay.teacher_size.w, Lay.teacher_size.h
    screen.display_image_region(tim, (tk - 1) * w, 0, w, h, Lay.teacher.x + shake, Lay.teacher.y)
  end
  draw_particles(now)
  draw_thread(now)
  draw_bird()
  draw_voice(now)
  draw_tape(now)
end

-- the teachers' small signs on the memory page
local ICONS = {
  { ".###.", ".###.", ".###.", "..#..", ".###." },
  { "..##.", "..#.#", "..#..", "###..", "##..." },
  { "#####", "#.#.#", "#.#.#", "#####", "#####" },
  { "#...#", ".###.", "#####", "#####", ".###." },
  { "#####", "#...#", ".###.", "#####", "#####" },
}

local function icon(who, x, y, l)
  local ic = ICONS[who]
  if not ic then return end
  screen.level(l)
  for r = 1, 5 do
    for c = 1, 5 do
      if ic[r]:sub(c, c) == "#" then screen.pixel(x + c - 1, y + r - 1) end
    end
  end
  screen.fill()
end

local function mem_x(k) return 4 + math.floor(k * 1.5) end

local function draw_memory(now)
  local cur = cursor_slot(now)
  local hs = lesson_on and (lesson_on.last or lesson_on.at) or M.head
  for row = 0, 3 do
    local top = 1 + row * 14
    local mid = top + 9
    screen.level(1)
    screen.rect(4, mid, 120, 1)
    screen.fill()
    for k = 0, 79 do
      local i = row * 80 + k + 1
      local id = M.id[i]
      local x, w = mem_x(k), mem_x(k + 1) - mem_x(k)
      if id > 0 then
        local h = util.clamp(math.floor(M.amp[i] * 30 + 0.5), 1, 4)
        screen.level((id == selected) and 15 or lesson_level(id))
        screen.rect(x, mid - h + 1, w, 2 * h - 1)
        screen.fill()
        if M.id[M.at(i, -1)] ~= id then
          local L = M.lessons[id]
          if L then icon(L.who, x, top, (id == selected) and 15 or 6) end
        end
      end
      if i == cur then
        screen.level(15)
        screen.rect(x, top + 4, 1, 10)
        screen.fill()
      end
      if i == hs then
        screen.level(lesson_on and ((math.floor(now * 6) % 2 == 0) and 15 or 6) or 4)
        screen.rect(x, mid - 4, 1, 9)
        screen.fill()
      end
    end
  end
  local text
  local L = selected and M.lessons[selected]
  if L then
    local r, n = M.rank(selected)
    text = r .. "/" .. n .. "  " .. (L.label or "")
  elseif #M.order == 0 then
    text = "it knows nothing yet"
  else
    text = "E2 choose a lesson"
  end
  screen.level(10)
  screen.move(4, 63)
  screen.text(text)
end

local function draw_gauge(now)
  if not gauge or now > gauge_until then return end
  screen.level(0)
  screen.rect(4, 1, 120, 11)
  screen.fill()
  screen.level(8)
  screen.rect(4.5, 1.5, 119, 10)
  screen.stroke()
  screen.level(15)
  screen.move(8, 9)
  screen.text(gauge[1])
  screen.move(120, 9)
  screen.text_right(gauge[2])
  local wl = screen.text_extents(gauge[1])
  local wr = screen.text_extents(gauge[2])
  local a, b = 8 + wl + 5, 120 - wr - 5
  screen.level(4)
  screen.rect(a, 6, b - a, 1)
  screen.fill()
  screen.level(15)
  screen.rect(a + math.floor((b - a - 3) * gauge[3]), 4, 3, 5)
  screen.fill()
end

local function draw_msg(now)
  if not msg or now > msg_until then return end
  local w = screen.text_extents(msg)
  local x = 64 - w // 2
  local y = (page == 1) and 9 or 54
  screen.level(0)
  screen.rect(x - 3, y - 7, w + 6, 9)
  screen.fill()
  screen.level(15)
  screen.rect(x - 3, y - 7, w + 6, 9)
  screen.stroke()
  screen.move(x, y)
  screen.text(msg)
end

function redraw()
  screen.clear()
  screen.aa(0)
  screen.font_face(1)
  screen.font_size(8)
  local now = util.time()
  if page == 1 then draw_room(now) else draw_memory(now) end
  draw_gauge(now)
  draw_msg(now)
  for i = 1, #PAGES do
    screen.level(i == page and 15 or 3)
    screen.rect(127 - (#PAGES - i) * 3, 0, 2, 1)
    screen.fill()
  end
  screen.update()
end

-- ------------------------------------------------------------------------
-- the grid: the teachers, a lesson, together, talk and repeat on the top
-- row; its tape on rows 3 to 6 (press: it says what lies there); how much
-- it talks on row 7, faithful to fanciful on row 8

local function grid_redraw()
  if not g or not g.device then return end
  g:all(0)
  local tk = params:get("teacher")
  for i = 1, #T.LIST do g:led(i, 1, (i == tk) and 12 or 3) end
  g:led(7, 1, lesson_on and 15 or 6)
  g:led(9, 1, together and 12 or 4)
  g:led(11, 1, speaking and 15 or 6)
  g:led(13, 1, (#M.order > 0) and 5 or 1)
  for c = 0, 63 do
    local a, id = 0, 0
    for k = 1, 5 do
      local i = c * 5 + k
      if M.amp[i] > a then a, id = M.amp[i], M.id[i] end
    end
    if id > 0 then g:led(c % 16 + 1, 3 + c // 16, util.clamp(math.floor(2 + a * 40), 2, 10)) end
  end
  local cur = cursor_slot(util.time())
  if cur then
    local c = (cur - 1) // 5
    g:led(c % 16 + 1, 3 + c // 16, 15)
  end
  local d = math.floor(debit() * 15 + 0.5) + 1
  local f = math.floor(fidelity() * 15 + 0.5) + 1
  for x = 1, 16 do
    g:led(x, 7, (x <= d) and 3 or 1)
    g:led(x, 8, (x <= f) and 3 or 1)
  end
  g:led(d, 7, 12)
  g:led(f, 8, 12)
  g:refresh()
end

local function grid_key(x, y, z)
  if y == 1 then
    if x <= #T.LIST and z == 1 then
      params:set("teacher", x)
    elseif x == 7 then
      if z == 1 then lesson_begin() else lesson_release() end
    elseif x == 9 and z == 1 then
      set_together(not together)
    elseif x == 11 and z == 1 then
      if speaking then hush() else utter() end
    elseif x == 13 and z == 1 then
      repeat_last()
    end
  elseif y >= 3 and y <= 6 and z == 1 then
    say_from(((y - 3) * 16 + (x - 1)) * 5 + 1)
  elseif y == 7 and z == 1 then
    params:set("debit", math.floor((x - 1) / 15 * 100 + 0.5))
  elseif y == 8 and z == 1 then
    params:set("fidelity", math.floor((x - 1) / 15 * 100 + 0.5))
  end
end

-- ------------------------------------------------------------------------
-- MIDI: each key one of its words, from C3 up; the mod wheel (CC 1)
-- faithful to fanciful, CC 2 how much it talks

local function midi_event(data)
  local m = midi.to_msg(data)
  if params:get("midi_ch") > 1 and m.ch and m.ch ~= params:get("midi_ch") - 1 then return end
  if m.type == "note_on" and m.vel > 0 then
    if lesson_on then return end
    local voc = M.vocabulary()
    if #voc == 0 then return end
    local w = voc[(m.note - 48) % #voc + 1]
    talk({ focus({ from = w.from, n = w.n, rate = speech_rate(), amp = 0.6 + m.vel / 127 * 0.6 },
                 math.random() > fidelity()) })
    next_chatter = util.time() + chatter_gap()
  elseif m.type == "cc" then
    if m.cc == 1 then
      params:set("fidelity", math.floor(m.val / 127 * 100))
    elseif m.cc == 2 then
      params:set("debit", math.floor(m.val / 127 * 100))
    end
  end
end

-- ------------------------------------------------------------------------
-- controls

function enc(n, d)
  if k1 and n == 1 then
    page = util.clamp(page + d, 1, #PAGES)
    return
  end
  if n == 1 then
    if page == 1 then params:delta("teacher", d) end
  elseif n == 2 then
    if page == 1 then
      params:delta("fidelity", d * 2)
      show_gauge("faithful", "fanciful", fidelity())
    elseif #M.order > 0 then
      local r = selected and M.rank(selected) or #M.order
      if r == 0 then r = #M.order end
      selected = M.order[util.clamp(r + d, 1, #M.order)]
    end
  elseif n == 3 then
    params:delta("debit", d * 2)
    show_gauge("quiet", "chatterbox", debit())
  end
end

function key(n, z)
  if n == 1 then
    k1 = z == 1
    return
  end
  if page == 2 then
    if z == 0 then return end
    if n == 2 then
      if k1 then
        if util.time() < confirm_forget then
          forget_all()
          confirm_forget = 0
        else
          confirm_forget = util.time() + 2.5
          say("again: it forgets everything", 2.5)
        end
      else
        forget(selected)
      end
    elseif n == 3 and selected and M.lessons[selected] then
      utter(selected)
    end
    return
  end
  if n == 2 then
    if z == 1 then
      if k1 then set_together(not together) else lesson_begin() end
    else
      lesson_release()
    end
  elseif n == 3 and z == 1 then
    if k1 then
      repeat_last()
    elseif speaking then
      hush()
    else
      utter()
    end
  end
end

-- ------------------------------------------------------------------------
-- params and init

local function pct(p) return p:get() .. "%" end

local function update_match()
  local f = fidelity()
  engine.match(0.04 + 0.16 * f, 0.02 * f * f)
end

local function add_params()
  local names = {}
  for i, t in ipairs(T.LIST) do names[i] = t.long end
  params:add_separator("parrot", "the parrot")
  params:add_option("teacher", "the teacher", names, 2)
  params:set_action("teacher", function(v)
    if not ready then return end
    if lesson_on then lesson_end() end
    if together then
      set_together(false)
      set_together(true)
    end
    say(T.LIST[v].long, 1.4)
  end)
  params:add_option("lessons", "a lesson is", { "something new", "the same again" }, 1)
  params:add_number("fidelity", "faithful / fanciful", 0, 100, 25, pct)
  params:set_action("fidelity", function() update_match() end)
  params:add_number("debit", "how much it talks", 0, 100, 40, pct)
  params:set_action("debit", function() next_chatter = math.min(next_chatter, util.time() + chatter_gap()) end)
  params:add_option("together", "playing together", { "it sings along", "it answers" }, 1)
  params:set_action("together", function(v) if together then engine.along(v == 1 and 1 or 0) end end)
  local mnames = {}
  for i, m in ipairs(MATCH) do mnames[i] = m[1] end
  params:add_option("match", "it listens for", mnames, 1)
  params:set_action("match", function(v) engine.weights(table.unpack(MATCH[v][2])) end)
  params:add_option("remember", "it remembers", { "until it is switched off", "from one day to the next" }, 2)
  params:set_action("remember", function() save_memory() end)
  params:add_trigger("forget", "forget everything")
  params:set_action("forget", function() if ready then forget_all() end end)

  params:add_separator("parrot_sound", "the sound")
  params:add_control("beak", "its beak", controlspec.new(0, 1, "lin", 0.01, 0.35))
  params:set_action("beak", function(v) engine.beak(v) end)
  params:add_number("pitch", "its pitch (semitones)", -12, 12, 0)
  params:set_action("pitch", function(v) engine.pitch(v) end)
  params:add_control("mic_gain", "microphone gain", controlspec.new(0.5, 8, "exp", 0, 2))
  params:set_action("mic_gain", function(v) engine.micgain(v) end)
  params:add_control("teacher_level", "the teacher", controlspec.new(0, 1.5, "lin", 0.01, 0.8))
  params:set_action("teacher_level", function(v) engine.teacher_level(v) end)
  params:add_control("parrot_level", "the parrot", controlspec.new(0, 1.5, "lin", 0.01, 0.9))
  params:set_action("parrot_level", function(v) engine.parrot_level(v) end)
  params:add_control("room", "the room", controlspec.new(0, 1, "lin", 0.01, 0.2))
  params:set_action("room", function(v) engine.room(v) end)
  params:add_control("level", "level", controlspec.new(0, 1.5, "lin", 0.01, 1))
  params:set_action("level", function(v) engine.level(v) end)

  params:add_separator("parrot_midi", "midi")
  params:add_number("midi_in", "midi in", 1, 16, 1)
  params:set_action("midi_in", function(v)
    m_in = midi.connect(v)
    m_in.event = midi_event
  end)
  params:add_option("midi_ch", "channel", { "all", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16" }, 1)
end

local function start_polls()
  local function on(name, f)
    local ok, p = pcall(poll.set, name, f)
    if ok and p then p:start() end
  end
  on("in_amp", function(v) in_amp = v end)
  on("voice_amp", function(v) voice_amp = v end)
  on("head", function(v) if lesson_on then M.write(lesson_on, v, in_amp) end end)
  on("echo", function(v)
    echo_sec, echo_t = v, util.time()
    mic_turns()
  end)
end

local function life()
  while true do
    clock.sleep(1 / 20)
    local now = util.time()
    frame = frame + 1
    bird_update(now)
    chatter(now)
    if page == 1 then spawn_particles(now) end
    redraw()
    if frame % 2 == 0 then grid_redraw() end
  end
end

function init()
  M.clear()
  add_params()
  util.make_dir(DATA)
  if util.file_exists(DATA .. "state.pset") then params:read(DATA .. "state.pset") end
  params:bang()
  if params:get("remember") == 2 and util.file_exists(DATA .. "memory.wav") and util.file_exists(DATA .. "memory.lua") then
    local ok, s = pcall(tab.load, DATA .. "memory.lua")
    if ok and M.restore(s) then
      engine.recall(DATA .. "memory.wav")
      send_occ()
      last_lesson = M.order[#M.order]
      selected = last_lesson
    end
  end
  start_polls()
  m_in = midi.connect(params:get("midi_in"))
  m_in.event = midi_event
  g.key = grid_key
  next_chatter = util.time() + 6
  ready = true
  clock.run(dispatcher)
  clock.run(life)
  say((#M.order > 0) and "it remembers" or "K2: teach it something", 3)
end

function cleanup()
  util.make_dir(DATA)
  params:write(DATA .. "state.pset")
end
