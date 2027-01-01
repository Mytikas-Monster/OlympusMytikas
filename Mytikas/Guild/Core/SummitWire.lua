-- Summit snapshots. The transport supplies identity, ordering and chunking.
local _, ns = ...
local S = ns.Summit
local modes = {D="Duel", T="Table", M="Teams"}
local rules = {C="Classic", A="Avalanche", S="Sudden Death", H="High Roller",
  P="Hot Potato", X="Cursed 7", U="Climb"}
local caps = {100, 1000, 10000}
local function code(list, value)
  for k,v in pairs(list) do if v == value then return k end end
end

-- Keep single-digit seats in small rooms. Larger rooms separate the seat
-- and value with a colon. Zero last roll means no roll yet.
function S.Encode(room)
  local names, g = room.names, room.game
  local m, r, c = code(modes,room.mode), code(rules,room.rule), code(caps,room.cap)
  if not m or not r or not c or (room.round == 0) ~= (not g)
      or #names < 1 or #names > (m == "D" and 2 or 40) or (r == "S" and m ~= "T") then return nil end
  local out = {m..r..c..room.lives..#names, room.round,room.stake or 0}
  local seats = {}
  for i,name in ipairs(names) do
    if #name > 128 or name:find("[,%c|%z]") then return nil end
    seats[name], out[#out+1] = i, name
  end
  if g then
    out[#out+1] = table.concat({g.first,g.turn,g.previous.Gold or 0,g.previous.Navy or 0},
      #names > 8 and ":" or "")
    out[#out+1] = g.rolls
    if r == "H" then
      out[#out+1] = g.tiebreaks
      for i,p in ipairs(g.players) do
        out[#out+1] = p.points..(g.tied and g.tied[i] and 1 or 0)..(g.contest[i] and 1 or 0)..(p.last or 0)
      end
    else
      for _,p in ipairs(g.players) do out[#out+1] = p.hp..(p.last or 0) end
    end
    if #g.log > 0 then
      out[#out+1] = g.log[#g.log].cap
      if r == "P" then out[#out+1] = g.log[#g.log].fuse end
      for i=#g.log,1,-1 do
        local entry = g.log[i]
        out[#out+1] = seats[entry.name]..(#names > 8 and ":" or "")..entry.value
      end
    end
  end
  local text = table.concat(out,",")..","
  if #text <= 8000 then return text end
end

local function integer(s, low, high)
  if not s or #s > 14 or not s:match("^%d+$") or (#s > 1 and s:sub(1,1) == "0") then return end
  local v = tonumber(s)
  if v >= low and v <= high then return v end
end

local function readRoll(data,n,cap)
  local seat,value = data:match(n > 8 and "^(%d+):(%d+)$" or "^(%d)(%d+)$")
  return integer(seat,1,n),integer(value,1,cap)
end

local function decodeHigh(room,field)
  local g = room.game
  local n, scores, awards, tiedSides = #g.players, {}, 0, {}
  g.tiebreaks = integer(field(),0,math.floor(g.rolls/2))
  if not g.tiebreaks or next(g.previous) then return end
  for i,p in ipairs(g.players) do
    local score,tied,rolled,last = field():match("^([012])([01])([01])(%d+)$")
    score,last = tonumber(score),integer(last,0,g.start)
    if not last or (last == 0 and (rolled == "1" or g.rolls >= n)) then return end
    if scores[p.side] and scores[p.side] ~= score then return end
    if not scores[p.side] then
      awards = awards+score
      if score == 2 then
        if g.winner then return end
        g.winner = p.side
      end
    end
    scores[p.side], p.points, p.last = score, score, last > 0 and last or nil
    if tied == "1" then
      g.tied = g.tied or {}
      g.tied[i], tiedSides[p.side] = true,true
    end
    if rolled == "1" then g.contest[i] = last end
  end
  g.points = scores
  if g.tied and (not next(tiedSides,next(tiedSides)) or g.tiebreaks == 0 or g.winner) then return end
  -- Contest rolls must be an unbroken prefix of the eligible seats.
  local expected, played = nil, 0
  for step=0,n-1 do
    local i = (g.first+step-1)%n+1
    local eligible = not g.tied or g.tied[i]
    if g.contest[i] then
      if expected or not eligible or g.winner then return end
      played = played+1
    elseif eligible and not expected then expected = i end
  end
  if not g.winner and g.turn ~= expected then return end
  local extra = g.rolls-awards*n-played
  if extra < 2*g.tiebreaks or extra > n*g.tiebreaks then return end
  local count = math.min(10,g.rolls)
  if count > 0 and integer(field(),g.start,g.start) ~= g.start then return end
  local last = {}
  for i=count,1,-1 do
    local seat,value = readRoll(field(),n,g.start)
    if not seat or not value or (i == 1 and g.winner and seat ~= g.turn) then return end
    last[seat] = value
    g.log[i] = {name=g.players[seat].name,value=value,cap=g.start}
  end
  if field() then return end
  for i,v in pairs(last) do if g.players[i].last ~= v then return end end
  -- With the whole log available, verify every turn and score by replay.
  if g.rolls <= 10 then
    local replay = S.New(room.names,g.mode,g.rule,g.start,g.lives,g.first)
    for i=count,1,-1 do
      if not S.Play(replay,g.log[i].name,g.log[i].value,1,g.start) then return end
    end
    local original = S.Encode(room)
    room.game,replay.stake = replay,room.stake
    if S.Encode(room) ~= original then return end
  end
  return room
end

local function decode(text, member)
  local field = text:gmatch("([^,]+),")
  local m,r,c,l,n = field():match("^([DTM])([A-Z])([123])([123])(%d+)$")
  n = integer(n,1,m == "D" and 2 or 40)
  if not n or not rules[r] or (r == "S" and m ~= "T") then return end
  local room = {names={}, mode=modes[m], rule=rules[r], cap=caps[tonumber(c)],
    lives=tonumber(l), round=integer(field(),0,99999999999999)}
  room.stake=integer(field(),0,99999)
  if not room.round or not room.stake then return end
  local seen = {}
  for i=1,n do
    local name = field()
    if not name or #name > 128 or name:find("^ ") or name:find(" $") or name:find("  ")
        or not member(name) then return end
    local key = ns.Names.Key(name)
    if key == "" or seen[key] then return end
    seen[key], room.names[i] = true, name
  end
  if room.round == 0 then
    if not field() then return room end
    return
  end

  local first,turn,gold,navy = field():match(n > 8 and "^(%d+):(%d+):(%d+):(%d+)$" or "^(%d)(%d)(%d)(%d)$")
  first,turn,gold,navy = integer(first,1,n),integer(turn,1,n),integer(gold,0,n),integer(navy,0,n)
  if not first or not turn or not gold or not navy then return end
  local g = S.New(room.names,room.mode,room.rule,room.cap,room.lives,first)
  if not g then return end
  room.game, g.turn, g.rolls = g, turn, integer(field(),0,99999999999999)
  g.stake=room.stake
  if not g.players[g.turn] or not g.rolls then return end
  for side,index in pairs({Gold=gold, Navy=navy}) do
    if index > 0 then
      local p = g.players[index]
      if g.mode ~= "Teams" or not p or p.side ~= side then return end
      g.previous[side] = index
    end
  end
  if r == "H" then return decodeHigh(room,field) end

  local alive, losses, last = {}, 0, {}
  for i,p in ipairs(g.players) do
    local data = field()
    local hp, value = integer(data:sub(1,1),0,g.lives), integer(data:sub(2),0,g.start)
    local fatal = value == (r=="U" and g.start or 1) or (r == "X" and value == 7)
    if not hp or not value or (hp == 0 and not fatal and r ~= "P")
        or (value == 0 and hp ~= g.lives) or (fatal and hp == g.lives)
        or (r == "S" and hp ~= (fatal and 0 or g.lives)) then return end
    p.hp, p.last = hp, value > 0 and value or nil
    if hp > 0 then alive[p.side] = true end
    losses = losses + (r == "S" and (hp == 0 and 1 or 0) or g.lives-hp)
  end
  local side = next(alive)
  if not side or losses > g.rolls then return end
  if r == "S" then
    if losses > 1 then return end
    if losses == 1 then g.winner = "Survivors" end
  elseif not next(alive,side) then g.winner = side end
  if (g.players[g.turn].hp == 0) ~= (g.winner ~= nil) then return end

  -- Only the oldest cap is independent. Read oldest first, restoring the
  -- newest-first display log without running turns or changing player hp.
  local count = math.min(10,g.rolls)
  if count > 0 then g.cap = integer(field(),r=="U" and 1 or 2,g.start) end
  if not g.cap or (g.rolls <= 10 and g.cap ~= g.start) then return end
  if count > 0 and r == "P" then
    g.fuse = integer(field(),1,6)
    if not g.fuse or g.cap ~= g.start or (g.rolls <= 10 and g.fuse ~= 6) then return end
  end
  local lost, previous, actor = {}, {}, nil
  local seats, cursor, hit = {}, {}, {}
  for i=count,1,-1 do
    local low,high=S.Range(g)
    local seat,value = readRoll(field(),n,high)
    if not value or value<low then return end
    local p = g.players[seat]
    if not p or not value or (actor and actor.side == p.side) then return end
    seats[i] = seat
    if g.rolls <= 10 and i == count and seat ~= g.first then return end
    hit[i] = value == (r=="U" and g.start or 1) or (r == "X" and value == 7) or g.fuse == 1
    if g.winner and i == 1 and (seat ~= g.turn or not hit[i]) then return end
    actor, last[seat] = p, value
    g.log[i] = {name=p.name, value=value, cap=g.cap, fuse=g.fuse}
    if hit[i] then
      lost[seat] = (lost[seat] or 0)+(r == "S" and g.lives or 1)
      losses = losses - 1
      g.cap = g.start
      if g.fuse then g.fuse = 6 end
    elseif g.fuse then
      g.fuse = g.fuse-1
    elseif r=="U" then
      g.cap=g.start-value
    elseif g.rule == "Avalanche" then
      g.cap = math.min(value, math.max(2,math.floor(g.cap/2)))
    else
      g.cap = value
    end
    -- The opposite team's cursor may predate a truncated history.
    if not (g.winner and i == 1) then
      local start = seat
      if g.mode == "Teams" then
        local other = p.side == "Gold" and "Navy" or "Gold"
        start = previous[other] or (g.rolls <= 10 and seat)
        previous[p.side] = seat
      end
      cursor[i] = start
    end
  end
  if field() or losses < 0 or losses > g.rolls-count or (count == 0 and g.turn ~= g.first)
      or (actor and not g.winner and actor.side == g.players[g.turn].side) then return end
  for i,p in ipairs(g.players) do
    local before = p.hp + (lost[i] or 0)
    if before > g.lives or (last[i] and last[i] ~= p.last) then return end
    if g.rolls <= 10 and (before ~= g.lives or last[i] ~= p.last) then return end
  end
  if previous.Gold ~= g.previous.Gold or previous.Navy ~= g.previous.Navy then return end
  -- Walk back from final hp to check turns against the survivors at each roll.
  local restored = {}
  for i=1,count do
    local seat, start = seats[i], cursor[i]
    if start then
      local expected = seats[i-1] or g.turn
      for step=1,#g.players do
        local j = (start+step-1) % #g.players + 1
        local p = g.players[j]
        if (p.hp > 0 or restored[j]) and p.side ~= g.players[seat].side then
          if j ~= expected then return end
          break
        end
      end
    end
    if hit[i] then restored[seat] = true end
    if g.players[seat].hp == 0 and not restored[seat] then return end
  end
  return room
end

function S.Decode(text, member)
  if type(text) ~= "string" or #text > 8000 or text:sub(-1) ~= ","
      or text:sub(1,1) == "," or text:find(",,") or text:find("[%c|%z]") then return nil end
  -- Truncated fields, invalid bytes in name helpers, or a failing roster
  -- lookup must never propagate errors to the addon message handler.
  local ok, room = pcall(decode,text,member)
  if ok then return room end
  return nil
end
