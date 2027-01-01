-- Summit Roll. Only the host advances multiplayer games.
local _, ns = ...
local S, Names = {}, ns.Names
ns.Summit = S

-- Presets share the Classic wire code. Old records contain mode and lives.
function S.RuleLabel(mode,rule,lives)
  if rule=="Classic" then
    if lives==2 then return "Two Lives" end
    if mode=="Table" and lives==1 then return "Elimination" end
  end
  return rule
end

-- Keep legacy gold records in copper. New games use indivisible biscuits.
-- Use the player's own seat, since alts share the saved history.
function S.Balance(result,player)
  if not player or result.rolledOver then return 0 end
  local stake=(result.stake or 0)*(result.currency=="biscuits" and 1 or 10000)
  if result.double then
    if result.totalDue==0 then return 0 end
    stake=stake*2
  end
  if not player.won then return -stake end
  if result.mode=="Teams" then return stake end
  if result.rule=="Sudden Death" then
    local count,index=0,0
    for _,p in ipairs(result.players) do
      if p.won then
        count=count+1
        if p==player then index=count end
      end
    end
    if count==0 then return 0 end
    return math.floor(stake/count)+(index<=stake%count and 1 or 0)
  end
  return stake*(#result.players-1)
end

function S.NetCopper(result,player)
  if result.currency=="biscuits" then return 0 end
  return S.Balance(result,player)
end

function S.Biscuits(n)
  return n..(n==1 and " Mana Biscuit" or " Mana Biscuits")
end

function S.Money(copper)
  local n=math.abs(copper)
  local gold,silver,coins=math.floor(n/10000),math.floor(n/100)%100,n%100
  local amount=gold.."g"
  if silver>0 or coins>0 then amount=amount.." "..silver.."s" end
  if coins>0 then amount=amount.." "..coins.."c" end
  return (copper<0 and "-" or copper>0 and "+" or "")..amount
end

function S.Valid(mode,n,rule)
  if type(n) ~= "number" or n%1 ~= 0 or (rule == "Sudden Death" and mode ~= "Table") then return false end
  if mode == "Teams" then return n >= 4 and n <= 40 and n % 2 == 0 end
  if mode == "Table" then return n >= 2 and n <= 40 end
  return (mode == "Duel" or mode == "Practice") and n == 2
end

function S.New(names,mode,rule,cap,lives,first)
  if not S.Valid(mode,#names,rule) then return end
  first = first or 1
  if not names[first] or type(lives) ~= "number" or lives < 1 or lives%1 ~= 0
      or type(cap) ~= "number" or cap < 2 or cap%1 ~= 0 then return end
  local seen = {}
  local g = { mode=mode, rule=rule, start=cap, cap=cap, lives=lives, turn=first or 1,
    first=first, players={}, log={}, rolls=0, previous={}, tiebreaks=0 }
  if rule == "Hot Potato" then g.fuse = 6 end
  if rule == "High Roller" then g.points, g.contest = {}, {} end
  for i,name in ipairs(names) do
    local side = mode == "Teams" and (i%2 == 1 and "Gold" or "Navy") or name
    local key = Names.Key(name)
    if key == "" or seen[key] then return end
    seen[key] = true
    g.players[i] = { name=name, key=key, side=side, hp=lives, points=0 }
    if g.points then g.points[side] = 0 end
  end
  return g
end

-- Each pass starts at the original opener, skipping seats outside a tie.
-- Keep the display's last rolls separate from this pass's eligible rolls.
local function highRoll(g,value)
  g.contest[g.turn] = value
  local best, leaders, side, split = 0, {}
  for step=0,#g.players-1 do
    local seat = (g.first+step-1)%#g.players+1
    if not g.tied or g.tied[seat] then
      local roll = g.contest[seat]
      if not roll then g.turn = seat; return end
      if roll > best then
        best, leaders, side, split = roll, {}, g.players[seat].side, false
      end
      if roll == best then
        leaders[seat] = true
        if side ~= g.players[seat].side then split = true end
      end
    end
  end
  g.contest = {}
  if split then
    g.tiebreaks, g.tied = g.tiebreaks+1, leaders
    for step=0,#g.players-1 do
      local seat = (g.first+step-1)%#g.players+1
      if leaders[seat] then g.turn = seat; return end
    end
  else
    g.tied = nil
    g.points[side] = g.points[side]+1
    for _,p in ipairs(g.players) do
      if p.side == side then p.points = g.points[side] end
    end
    if g.points[side] == 2 then g.winner = side else g.turn = g.first end
  end
end

-- cap counts the remaining outcomes. Climb removes low outcomes after every roll.
function S.Range(g)
  if g.rule=="Climb" then return g.start-g.cap+1,g.start end
  return 1,g.cap
end

function S.Random(g)
  local low=S.Range(g)
  return low-1+math.random(g.cap)
end

function S.Play(g,name,value,low,high)
  local minimum,maximum=S.Range(g)
  if g.winner or low ~= minimum or high ~= maximum or type(value) ~= "number"
      or value%1 ~= 0 or value < low or value > high then return false end
  local p = g.players[g.turn]
  if Names.Key(name) ~= p.key then return false end
  p.last = value
  g.rolls = g.rolls+1
  table.insert(g.log,1,{name=p.name, value=value, cap=g.cap, fuse=g.fuse})
  if #g.log > 10 then table.remove(g.log) end
  if g.rule == "High Roller" then highRoll(g,value); return true end
  if g.fuse then g.fuse = g.fuse-1 end
  if value == (g.rule=="Climb" and g.start or 1) or (g.rule == "Cursed 7" and value == 7) or g.fuse == 0 then
    p.hp = p.hp-1
    g.cap = g.start
    if g.fuse then g.fuse = 6 end
    if g.rule == "Sudden Death" then
      p.hp, g.winner = 0, "Survivors"
      return true
    end
    local side, multiple
    for _,other in ipairs(g.players) do
      if other.hp > 0 then
        if side and side ~= other.side then multiple = true end
        side = other.side
      end
    end
    if not multiple then g.winner = side; return true end
  elseif g.rule=="Climb" then
    g.cap=g.start-value
  elseif g.rule == "Avalanche" then
    g.cap = math.min(value, math.max(2,math.floor(high/2)))
  elseif not g.fuse then
    g.cap = value
  end
  -- Alternate teams even after a knockout. Rotate through surviving teammates.
  local cursor = g.turn
  if g.mode == "Teams" then
    g.previous[p.side] = g.turn
    cursor = g.previous[p.side == "Gold" and "Navy" or "Gold"] or cursor
  end
  for step=1,#g.players do
    local seat = (cursor+step-1) % #g.players + 1
    local nextPlayer = g.players[seat]
    if nextPlayer.hp > 0 and (g.mode ~= "Teams" or nextPlayer.side ~= p.side) then
      g.turn = seat
      break
    end
  end
  return true
end

function S.Won(g,p)
  if not g.winner then return false end
  if g.rule == "Sudden Death" then return p.hp > 0 end
  return p.side == g.winner
end

function S.Record(g,history)
  if not g.winner or g.mode == "Practice" or g.recorded then return end
  g.recorded = true
  local result = {winner=g.winner,mode=g.mode,rule=g.rule,rolls=g.rolls,players={},stake=g.stake or 0,currency="biscuits",
    tiebreaks=g.tiebreaks, lives=g.lives, cap=g.start, first=g.first}
  for i,p in ipairs(g.players) do
    result.players[i] = {name=p.name, won=S.Won(g,p), points=p.points, side=p.side}
  end
  table.insert(history,1,result)
  if #history > 50 then table.remove(history) end
end

function S.Standings(history)
  local rows, lookup = {}, {}
  for _,game in ipairs(history) do
    for _,p in ipairs(game.players) do
      local key = Names.Key(p.name)
      local row = lookup[key]
      if not row then
        row = {name=p.name,wins=0,losses=0}
        rows[#rows+1], lookup[key] = row,row
      end
      if p.won then row.wins = row.wins+1 else row.losses = row.losses+1 end
    end
  end
  table.sort(rows,function(a,b)
    if a.wins ~= b.wins then return a.wins > b.wins end
    if a.losses ~= b.losses then return a.losses < b.losses end
    return a.name < b.name
  end)
  return rows
end
