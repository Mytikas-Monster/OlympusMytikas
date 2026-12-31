-- Let the initial redraw finish before changing the board. A startup refresh
-- or a manual /kos pins can otherwise mask a missed update.
local env, ns, fire, tick = assert(loadfile("scripts/map-fixture.lua"))(16001, 1429)
local pins, now = ns.MapPins, env.GetServerTime()
local library = env.LibStub("HereBeDragons-Pins-2.0")
local function check(x, message)
    tick(1)
    local count = x and 1 or 0
    assert(pins.pinCount == count and pins.worldCount == count and pins.miniCount == count, message)
    if x then
        local active = pins.active[1]
        assert(active and active.spot.x == x and active.spot.map == 1429, message)
        local placed = env.WorldMapFrame.placed[active.world]
        assert(placed and math.abs(placed.x - x / 1000) < 0.0001, message)
        assert(library.minimapPins[active.mini], message)
    else
        assert(not next(env.WorldMapFrame.placed) and not next(library.minimapPins), message)
    end
end
local function spot(x, kind)
    return {map=1429, x=x, y=300, at=now, kind=kind or "exact"}
end
local function row(id, name, stamp, point)
    return {guid=id, name=name, stamp=stamp, spot=point, kills=1, victims={}, claims={},
        at=now, killAt=now, quiet=true}
end

check(nil, "expected an empty board after login")
local guid = "Player-1-0A0B0C0D"
local entry = assert(ns.AddKill(guid, "Example", "MAGE", "death", nil, spot(200, "nearby")))
check(200, "local death did not draw a pin")

-- A bounty click while the killer is visible improves the nearby death spot.
local unitGUID = env.UnitGUID
env.UnitExists = function(unit) return unit == "target" or unit == "player" end
env.UnitGUID = function(unit) return unit == "target" and guid or unitGUID(unit) end
env.C_Map.GetPlayerMapPosition = function() return {GetXY=function() return 0.4, 0.5 end} end
ns.StartJob(entry, false)
check(400, "bounty sighting did not move the pin")
assert(pins.active[1].spot.kind == "exact", "bounty sighting still marked nearby")

ns.ApplyEntry(row(guid, "Example", entry.stamp, spot(600)), "Witness")
check(600, "equal stamp merge did not move the pin")
ns.ApplyEntry(row(guid, "Example", entry.stamp + 1), "Witness")
check(nil, "replacement without a sighting left a pin")
ns.ApplyEntry(row(guid, "Example", ns.Entry(guid).stamp, spot(700)), "Witness")
check(700, "equal stamp merge did not add the first pin")

now = now + 1800
env.GetServerTime = function() return now end
check(nil, "sighting still pinned after 30 minutes")

-- Retiring a name-only entry must drop its pin, including when a real row
-- already exists and a local kill does not supply a new location.
ns.ApplyEntry(row("n:loose", "Loose", 10, spot(800)), "Witness")
check(800, "name-only pin missing")
ns.ApplyEntry(row("Player-1-11112222", "Loose", 11), "Witness")
check(nil, "shared replacement kept the name-only pin")
ns.ApplyEntry(row("n:example", "Example", 12, spot(900)), "Witness")
check(900, "second name-only pin missing")
ns.AddKill(guid, "Example", "MAGE", "death")
check(nil, "local replacement kept the name-only pin")

-- Fill a board with ordinary rows. The oldest has the only recent sighting.
local store = ns.KosStore()
store.entries = {}
for i = 1, 120 do
    local key = ("Player-1-%08X"):format(1000 + i)
    local e = row(key, "Fixture" .. i, i, i == 1 and spot(350) or nil)
    e.killAt = now - 121 + i
    store.entries[key] = e
end
fire("PLAYER_ENTERING_WORLD")
check(350, "oldest pin missing before trim")
ns.AddKill("Player-1-11114444", "New", "MAGE", "death")
check(nil, "board trim left a pin")

-- Exercise the real map provider and minimap draw loop, not just registration.
store.entries = {}
local enemy = row(guid, "Example", 1001)
store.entries[guid] = enemy
local original = ns.RowFor(enemy)
local visible, hostile = false, true
env.UnitExists = function(unit) return unit == "player" or (visible and unit == "nameplate1") end
env.UnitIsVisible = env.UnitExists
env.UnitCanAttack = function() return hostile end
env.UnitGUID = function(unit) return unit == "nameplate1" and guid or unitGUID(unit) end
env.C_Map.GetPlayerMapPosition = function(_, unit)
    if unit == "player" then return {x=0.5, y=0.5} end
end
local function draw()
    library.updateFrame:GetScript("OnUpdate")(library.updateFrame, 1.1)
end
visible, hostile = true, false
fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
check(nil, "friendly player produced a sighting")
hostile = true
fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
check(500, "visible KoS enemy did not create a nearby pin")
local pair = pins.active[1]
assert(pair.spot.kind == "nearby" and pair.spot.y == 500)
assert(pair.world.estimate:IsShown() and pair.mini.estimate:IsShown())
assert(ns.RowFor(enemy) == original and not enemy.spot, "observer position leaked into shared data")
draw()
assert(pair.mini:IsShown(), "nearby pin registered but invisible")
local lines = {}
env.GameTooltip.AddLine = function(_, line) lines[#lines+1] = line end
pair.mini:GetScript("OnEnter")(pair.mini)
assert(table.concat(lines):lower():find("approximate"), "missing approximate location label")
env.WorldMapFrame.id = 947
env.WorldMapFrame.provider:RefreshAllData()
assert(env.WorldMapFrame.placed[pair.world], "missing pin on Azeroth map")
env.WorldMapFrame.id = 1429
env.WorldMapFrame.provider:RefreshAllData()

env.C_Map.GetPlayerMapPosition = function() return {x=0.53, y=0.51} end
fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
check(530, "exact sighting did not replace nearby estimate")
assert(pins.active[1].spot.kind == "exact" and ns.RowFor(enemy) == original)
assert(not pair.world.estimate:IsShown() and not pair.mini.estimate:IsShown())
now = now + 120
fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
check(530, "repeat sighting missing")
assert(pins.active[1].spot.at == now, "same point did not renew expiry")
visible = false
now = now + 1799
check(530, "pin expired early")
now = now + 1
check(nil, "live sighting did not expire at 30 minutes")

-- A guild death report can arrive before its board row.
store.entries = {}
local report = {kguid=guid, kname="Example", vname="Witness", at=now, spot=spot(480, "nearby")}
assert(ns.ApplyDeath(ns.ParseDeath(ns.DeathRow(report))))
check(480, "guild death report missing from map")
assert(not store.entries[guid], "display-only report created a kill")
ns.ApplyEntry(row(guid, "Example", 1002, spot(750)), "Witness")
check(750, "duplicate or incorrect pin after board sync")
draw()
assert(not pins.active[1].mini:IsShown(), "out-of-range pin on minimap")
store.removed[guid] = 1003
store.entries[guid] = nil
fire("PLAYER_ENTERING_WORLD")
check(nil, "report restored a deleted pin")

-- Recover when just one of the map providers initially rejects a pin.
store.deaths, store.removed = {}, {}
local addWorld = library.AddWorldMapIconMap
library.AddWorldMapIconMap = function() return false end
ns.ApplyEntry(row(guid, "Example", 1100, spot(490)), "Witness")
tick(1)
assert(pins.worldCount == 0 and pins.miniCount == 1, "expected partial registration")
library.AddWorldMapIconMap = addWorld
env.GetTime = function() return 1006 end
check(490, "failed world map registration never retried")
local guild = env.GetGuildInfo
env.GetGuildInfo = function() return "Other Guild", "Member", 3 end
fire("GUILD_ROSTER_UPDATE")
check(nil, "access loss kept the pin")
env.GetGuildInfo = guild
fire("GUILD_ROSTER_UPDATE")
check(490, "restored guild access did not restore pins")

-- Check target and mouseover independently of nameplates. A fresh guild
-- estimate must supersede an old exact location, even on an equal stamp.
now = now + 1
ns.ApplyEntry(row(guid, "Example", 1100, spot(505, "nearby")), "Witness")
check(505, "older exact spot hid a newer estimate")
env.UnitExists = function() return true end
env.UnitIsVisible = function() return true end
env.UnitGUID = function(unit) return unit == "player" and unitGUID(unit) or guid end
local x = 0.55
env.C_Map.GetPlayerMapPosition = function() return {GetXY=function() return x, 0.5 end} end
fire("PLAYER_TARGET_CHANGED")
check(550, "target did not update the pin")
x = 0.6
fire("UPDATE_MOUSEOVER_UNIT")
check(600, "mouseover did not update the pin")
local wire = ns.RowFor(ns.Entry(guid))
assert(ns.ParseEntry(wire).spot.x == 505, "local sighting changed the guild report")
env.UnitIsVisible = function() return false end
x = 0.7
fire("PLAYER_TARGET_CHANGED")
check(600, "invisible target changed the pin")
print("PASS: automatic KoS pin updates, removal and expiry")
