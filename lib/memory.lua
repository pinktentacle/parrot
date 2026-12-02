-- the parrot's memory: sixteen seconds of tape, as the script sees it.
--
-- The engine's head reports where it is twenty times a second, with how
-- loud the teacher is; so the tape is kept here as 320 slots of a
-- twentieth of a second, each holding the lesson written there and how
-- loud it was. Lessons are written one after the other round the loop,
-- the newest over the oldest, as on a tape; a lesson written over
-- entirely is forgotten.

local M = {}

M.RATE = 20
M.SECONDS = 16
M.N = M.RATE * M.SECONDS

function M.clear()
  M.id, M.amp = {}, {}
  for i = 1, M.N do
    M.id[i] = 0
    M.amp[i] = 0
  end
  M.lessons = {}   -- by id: { id, who, label, tune, born, peak, at }
  M.order = {}     -- their ids, oldest first
  M.head = 1       -- the slot the next lesson starts at
  M.next = 1
end

M.clear()

function M.sec(i) return (i - 1) / M.RATE end
function M.slot(sec) return math.floor(sec * M.RATE) % M.N + 1 end
local function fwd(a, b) return (b - a) % M.N end
M.fwd = fwd
function M.at(i, k) return (i - 1 + k) % M.N + 1 end

-- a lesson begins at the head
function M.begin(who, label, tune)
  local L = { id = M.next, who = who, label = label, tune = tune or ("once" .. M.next),
              born = util.time(), t0 = util.time(), at = M.head, peak = 0 }
  M.next = M.next + 1
  M.lessons[L.id] = L
  M.order[#M.order + 1] = L.id
  return L
end

-- the head reported at sec with the teacher's loudness: only where the
-- head can be since the lesson began (a report sent before the head
-- jumped is not)
function M.write(L, sec, amp)
  local i = M.slot(sec)
  local span = fwd(L.at, i)
  if span > (util.time() - L.t0) * M.RATE + 4 then return end
  local j = L.last and (L.last % M.N + 1) or L.at
  local guard = 0
  while j ~= i and guard < 8 and fwd(L.at, j) <= span do
    M.id[j], M.amp[j] = L.id, amp
    j = j % M.N + 1
    guard = guard + 1
  end
  M.id[i], M.amp[i] = L.id, amp
  L.last = i
  if amp > L.peak then L.peak = amp end
end

function M.prune()
  local count = {}
  for i = 1, M.N do
    local id = M.id[i]
    if id > 0 then count[id] = (count[id] or 0) + 1 end
  end
  for k = #M.order, 1, -1 do
    local id = M.order[k]
    if not count[id] then
      M.lessons[id] = nil
      table.remove(M.order, k)
    end
  end
end

-- the lesson ends: the next one starts a slot after it
function M.finish(L)
  if L.last then M.head = M.at(L.last, 2) end
  M.prune()
end

-- a lesson's stretches of tape, in the order they were written
function M.runs(id)
  local runs = {}
  for i = 1, M.N do
    if M.id[i] == id and M.id[M.at(i, -1)] ~= id then
      local n, j = 0, i
      while M.id[j] == id and n < M.N do
        n = n + 1
        j = j % M.N + 1
      end
      runs[#runs + 1] = { from = i, n = n }
    end
  end
  local L = M.lessons[id]
  if L then table.sort(runs, function(a, b) return fwd(L.at, a.from) < fwd(L.at, b.from) end) end
  return runs
end

-- the stretch of the same lesson a slot lies in
function M.run_of(slot)
  local id = M.id[slot]
  if not id or id == 0 then return nil end
  local from, back = slot, 0
  while back < M.N and M.id[M.at(from, -1)] == id do
    from = M.at(from, -1)
    back = back + 1
  end
  local n, j = 0, from
  while n < M.N and M.id[j] == id do
    n = n + 1
    j = j % M.N + 1
  end
  return { from = from, n = n }
end

-- its words: the loud stretches, apart where it falls quiet for a fifth
-- of a second; a slot before each for the attack and two after for the ring
function M.words(id)
  local L = M.lessons[id]
  if not L then return {} end
  local th = math.max(0.012, 0.18 * L.peak)
  local words = {}
  for _, run in ipairs(M.runs(id)) do
    local w, quiet = nil, 0
    for k = 0, run.n - 1 do
      local i = M.at(run.from, k)
      if M.amp[i] >= th then
        if not w then w = { from = i, k0 = k, n = 1, id = id } end
        w.n = k - w.k0 + 1
        quiet = 0
      elseif w then
        quiet = quiet + 1
        if quiet >= 4 then
          words[#words + 1] = w
          w, quiet = nil, 0
        end
      end
    end
    if w then words[#words + 1] = w end
  end
  for _, w in ipairs(words) do
    w.from = M.at(w.from, -1)
    w.n = w.n + 3
  end
  return words
end

-- every word it knows, in the order they lie on the tape from the oldest
function M.vocabulary()
  local all = {}
  for _, id in ipairs(M.order) do
    for _, w in ipairs(M.words(id)) do all[#all + 1] = w end
  end
  return all
end

-- forget a lesson: its slots cleared, and erase(sec, dur) for each stretch
function M.erase(id, erase)
  for _, run in ipairs(M.runs(id)) do
    if erase then erase(M.sec(run.from), run.n / M.RATE) end
    for k = 0, run.n - 1 do
      local i = M.at(run.from, k)
      M.id[i], M.amp[i] = 0, 0
    end
  end
  M.lessons[id] = nil
  for k, v in ipairs(M.order) do
    if v == id then
      table.remove(M.order, k)
      break
    end
  end
end

-- the rank of a lesson among those it knows (1 the oldest), and how many
function M.rank(id)
  for k, v in ipairs(M.order) do if v == id then return k, #M.order end end
  return 0, #M.order
end

-- for saving and loading
function M.state()
  local lessons = {}
  for _, id in ipairs(M.order) do
    local L = M.lessons[id]
    lessons[#lessons + 1] = { id = L.id, who = L.who, label = L.label, tune = L.tune, peak = L.peak, at = L.at }
  end
  local amp = {}
  for i = 1, M.N do amp[i] = math.floor(M.amp[i] * 10000 + 0.5) / 10000 end
  return { version = 1, id = M.id, amp = amp, lessons = lessons, head = M.head, next = M.next }
end

function M.restore(s)
  if type(s) ~= "table" or s.version ~= 1 or type(s.id) ~= "table" then return false end
  M.clear()
  for i = 1, M.N do
    M.id[i] = tonumber(s.id[i]) or 0
    M.amp[i] = tonumber(s.amp and s.amp[i]) or 0
  end
  for _, l in ipairs(s.lessons or {}) do
    M.lessons[l.id] = { id = l.id, who = l.who, label = l.label, tune = l.tune, peak = l.peak or 0,
                        at = l.at or 1, born = 0, t0 = 0 }
    M.order[#M.order + 1] = l.id
  end
  M.head = s.head or 1
  M.next = s.next or (#M.order + 1)
  M.prune()
  return true
end

return M
