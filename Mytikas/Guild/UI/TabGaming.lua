-- luacheck: globals MytikasDB
-- Guild-only lobby and match view. Practice remains local.
local _, ns = ...
local W, S, Names = ns.Widgets, ns.Summit, ns.Names
local function text(parent, label, size, ink, bold, align)
  local f = W.Text(parent, bold and "GameFontNormal" or "GameFontHighlight", label)
  f:SetFont((bold and W.MTK_BOLD or W.MTK_BODY) or f:GetFont(), size, "")
  f:SetTextColor(W.InkRGB(ink))
  f:SetJustifyH(align or "LEFT")
  f:SetWordWrap(false)
  return f
end

local function line(parent, y, label, size, ink, bold)
  local f = text(parent,label,size,ink,bold,"CENTER")
  f:SetPoint("TOPLEFT",14,-y)
  f:SetPoint("TOPRIGHT",-14,-y)
  return f
end

local function strip(parent, color, alpha)
  local t = parent:CreateTexture(nil,"ARTWORK")
  local r,g,b = W.InkRGB(color)
  t:SetColorTexture(r,g,b,alpha or 1)
  return t
end

local function selectTab(group,value)
  group:SetValue(value)
  for _,button in ipairs(group.buttons) do
    if not button.selection then
      local bar=strip(button,"accent")
      bar:SetDrawLayer("OVERLAY",5)
      bar:SetPoint("BOTTOMLEFT",2,1)
      bar:SetPoint("BOTTOMRIGHT",-2,1)
      bar:SetHeight(3)
      button.selection=bar
    end
    button.selection:SetShown(value==button.value)
    button:GetFontString():SetTextColor(W.InkRGB(value==button.value and "accent" or "heading"))
  end
end

local media="Interface\\AddOns\\Mytikas\\Media\\"
local function makeTable(arena)
  local felt=arena:CreateTexture(nil,"ARTWORK",nil,-1)
  felt:SetTexture(media.."summit-table")
  felt:SetPoint("CENTER",arena,"CENTER",0,32)
  local crest=arena:CreateTexture(nil,"ARTWORK")
  crest:SetTexture(W.LOGO)
  crest:SetPoint("CENTER",felt,"CENTER",0,21)
  local number=text(arena,"",30,"heading",true,"CENTER")
  number:SetPoint("CENTER",felt,"CENTER",0,-12)
  local markers={}
  for i=1,8 do
    local f=ns.CreateFrame("Frame",nil,arena)
    markers[i]=f
    f.ring=f:CreateTexture(nil,"BACKGROUND")
    f.ring:SetAllPoints()
    f.face=f:CreateTexture(nil,"ARTWORK")
    f.face:SetPoint("CENTER")
    if f.CreateMaskTexture then
      local mask=f:CreateMaskTexture()
      mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
      mask:SetAllPoints(f.face)
      f.face:AddMaskTexture(mask)
    end
    f.num=text(f,tostring(i),14,"muted",true,"CENTER")
    f.num:SetPoint("CENTER")
    f.plate=strip(f,"ground",0.97)
    f.plate:SetPoint("TOP",f,"BOTTOM",0,4)
    f.name=text(f,"",11,"heading",true,"CENTER")
    f.name:SetPoint("CENTER",f.plate,"CENTER",0,1)
    f.hp={}
    for j=1,3 do
      local pip=strip(f,"accent")
      pip:SetSize(9,3)
      f.hp[j]=pip
    end
  end
  local total=2
  local function layout()
    local availW,availH=arena:GetWidth(),arena:GetHeight()
    if availW<1 or availH<1 then return end
    local h=math.max(1,math.min(availH-184,availW-104,550))
    local w=math.max(1,math.min(availW-102,h*1.31))
    felt:SetSize(w,h)
    local size=math.min(62,math.max(40,h*.145))
    crest:SetSize(size*.69,size*.69)
    local badge=math.min(102,math.floor(w*.255))
    for i,f in ipairs(markers) do
      if i<=total then
        local a=(i-1)*2*math.pi/total
        f:ClearAllPoints()
        f:SetPoint("CENTER",felt,"CENTER",-math.sin(a)*w*.444,-math.cos(a)*h*.429+5)
        f:SetSize(size,size)
        f.face:SetSize(size*.75,size*.75)
        f.plate:SetSize(badge,17)
        f.name:SetWidth(badge-4)
      end
    end
  end
  arena:SetScript("OnSizeChanged",layout)
  return function(roster,mode,game,lives,cap,shown,first)
    total=(mode=="Practice" or mode=="Duel") and 2 or game and math.min(8,math.max(2,#roster-first+1)) or 8
    number:SetText(game and game.rule=="Climb" and tostring(game.winner and game.start or S.Range(game))
      or game and game.winner and "1" or tostring(game and game.cap or cap))
    number:SetFont(W.MTK_BOLD or number:GetFont(),cap==10000 and 25 or 30,"")
    layout()
    for i,f in ipairs(markers) do
      f:SetShown(i<=total)
      if i<=total then
        local seat=first+i-1
        local name=roster[seat]
        local p=game and game.players[seat]
        local active=p and (game.winner and S.Won(game,p) or not game.winner and game.turn==seat)
        f.num:SetText(tostring(seat))
        local out=p and p.hp==0
        f.ring:SetTexture(media..(active and "summit-active" or "summit-seat"))
        f:SetAlpha(out and .55 or name and 1 or .68)
        f.face:SetShown(name~=nil)
        f.num:SetShown(not name)
        f.plate:SetShown(name~=nil)
        f.name:SetShown(name~=nil)
        if name then
          local me=Names.Same(name,ns.PlayerName())
          local bot=mode=="Practice" and i==2
          local info=ns.Roster.Find and ns.Roster.Find(name)
          if me and SetPortraitTexture and not ns.Anon.on then
            SetPortraitTexture(f.face,"player")
          elseif bot then f.face:SetTexture("Interface\\Icons\\INV_Helmet_06")
          elseif info and info.classFile and info.classFile~="" then
            f.face:SetTexture("Interface\\Icons\\ClassIcon_"..info.classFile)
          else f.face:SetTexture(W.LOGO) end
          f.name:SetText(out and "Out" or shown(name))
          f.name:SetTextColor(W.InkRGB(active and "accent" or "heading"))
        end
        for j,pip in ipairs(f.hp) do
          pip:ClearAllPoints()
          pip:SetPoint("TOP",f.plate,"BOTTOM",(j-(lives+1)/2)*11,1)
          pip:SetShown(name~=nil and j<=(p and p.hp or lives))
        end
      end
    end
  end
end

-- Listen at login, even if the player hasn't opened the lazy-loaded tab.
local network
local invitePanel
local function currentOffer(offer)
  local ad=network.ads[offer.id]
  if network.room or network.joining or not network:Ready() or not ad or ad.watchOnly
      or GetTime()-offer.at>=60 or not Names.Same(ad.host,offer.host)
      or ad.epoch~=offer.epoch or ad.stake~=offer.stake or ad.mode~=offer.mode or ad.rule~=offer.rule
      or ad.cap~=offer.cap or ad.lives~=offer.lives then return end
  return ad
end

local function showOffer(ad)
  if not invitePanel then
    local box=W.Box(UIParent)
    invitePanel=box
    box:SetSize(426,214)
    box:SetPoint("CENTER",UIParent,"CENTER",0,100)
    box:SetFrameStrata("DIALOG")
    box:SetClampedToScreen(true)
    box:EnableMouse(true)
    line(box,17,"SUMMIT ROLL INVITATION",17,"accent",true)
    box.host=line(box,49,"",15,"heading",true)
    box.rules=line(box,76,"",13,"muted")
    box.bet=line(box,103,"",15,"accent",true)
    box.note=line(box,127,"",12,"heading")
    local function dismiss()
      box.offer=nil
      box:Hide()
    end
    local decline=W.Button(box,"Decline",function()
      if box.offer then
        box.offer.invited=nil
        network:Send("N "..box.offer.id.." "..box.offer.epoch,box.offer.host)
      end
      dismiss()
    end,160)
    decline:SetPoint("BOTTOMRIGHT",-34,20)
    local join=W.Button(box,"Join Table",function()
      local offer=box.offer
      local current=offer and currentOffer(offer)
      dismiss()
      if not current then S.Notify("This invitation has expired. Find tables to refresh.");return end
      ns.UI.OpenGuildTab("gaming")
      network:Join(current,offer.stake)
      if not network.joining and not network.room then S.Notify("Could not join. Check membership and refresh the list.") end
    end,160)
    join:SetPoint("BOTTOMLEFT",34,20)
    join:SetHeight(32);decline:SetHeight(32)
    box:SetScript("OnUpdate",function()
      if box.offer and not currentOffer(box.offer) then dismiss() end
    end)
  end
  local box=invitePanel
  local host=ns.Anon.Name(ad.host)
  S.Notify(host.." invited you to a "..ad.mode.." table.")
  -- Never replace the offer underneath a pending click.
  if box.offer and currentOffer(box.offer) then
    S.Notify("Open Gaming to see additional invitations.")
    return
  end
  box.offer=ad
  box.host:SetText(host.." invited you to play")
  box.rules:SetText(ad.mode.." / "..S.RuleLabel(ad.mode,ad.rule,ad.lives)..(ad.rule=="Climb" and " / Goal: " or " / Start: ")..ad.cap.." / Lives: "..ad.lives)
  box.bet:SetText(ad.stake>0 and S.Biscuits(ad.stake).." per player" or "Free table")
  box.note:SetText(ad.stake>0 and "Join Table accepts this bet. Settle manually by trade." or "No bet required.")
  box:Show()
  network:Send("Y "..ad.id,ad.host)
end

local function connect()
  if not network then
    network=S.Network(function(reason,_,ad)
      if reason=="invite" then showOffer(ad) end
    end)
  end
  return network
end
local login=CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent",connect)

function S.ObservePortrait(unit)
  if network then network:Observe(unit) end
end

-- A menu opened before a lobby exists may create one, never reuse a later one.
function S.QuickInvite(name)
  local net=connect()
  local original=net.room
  return function()
    if original or net.room or net.joining or not net:Ready() or net.practice then
      return S.Notify("Check your current game and guild connection, then reopen the menu.")
    end
    local m=ns.Roster.Find(name)
    if m and not m.online then return S.Notify("This player is offline.") end
    ns.UI.OpenGuildTab("gaming")
    net:Host("Table","Climb",1000,1,0)
    local ok,reason=net:Invite(name)
    if not ok then S.Notify(reason or "Could not invite. Check the name and table.") end
  end
end

local function peopleWindow(parent,net,shown,invite)
  local box=W.Box(parent)
  box:SetSize(346,384)
  box:SetPoint("CENTER")
  box:SetFrameStrata("DIALOG")
  box:EnableMouse(true)
  box:Hide()
  local title=line(box,14,"",16,"accent",true)
  local hint=line(box,42,"",12,"muted")
  local rows,party,first={},false,1
  local function render()
    local list=net:People(party)
    if first>#list then first=1 end
    title:SetText((party and "Party / raid" or "Spectators").."  ("..#list..")")
    hint:SetText(#list==0 and (party and "Join a party or raid to see players." or "Nobody is watching yet.")
      or party and "Click a guildmate to invite them." or "Watching without betting")
    for i,b in ipairs(rows) do
      local name=list[first+i-1]
      b.name=name
      b:SetShown(name~=nil)
      if name then
        local seated=false
        for _,n in ipairs(net.room and net.room.names or {}) do
          if Names.Same(n,name) then seated=true end
        end
        b:SetText(shown(name)..(seated and "   /   Seated" or party and "   /   Invite" or ""))
        b:SetEnabled(party and not seated and not net.joining and (not net.room or net:Hosting() and not net.room.game))
      end
    end
    box.nextPage:SetShown(#list>8)
  end
  for i=1,8 do
    local b=W.Button(box,"",function()
      local name=rows[i].name
      if name and party then invite(name);render() end
    end,304)
    b:SetPoint("TOP",0,-64-(i-1)*33)
    rows[i]=b
  end
  box.nextPage=W.Button(box,"Next page",function() first=first+8;render() end,140)
  box.nextPage:SetPoint("BOTTOMLEFT",20,16)
  W.Button(box,"Close",function() box:Hide() end,140):SetPoint("BOTTOMRIGHT",-20,16)
  box:RegisterEvent("GROUP_ROSTER_UPDATE")
  box:SetScript("OnEvent",function() if box:IsVisible() then render() end end)
  return function(showParty)
    if showParty~=nil then first,party=1,showParty;box:Show() end
    if box:IsShown() then render() end
  end
end

local function Build(panel)
  local page = W.Page(panel)
  local body = page.Body
  local mode, rule, lives, cap = "Practice","Climb",1,1000
  local names = {Names.FromUnit(UnitName("player"))}
  local bot = Names.Same(names[1],"The Sentinel") and "Peak Guardian" or "The Sentinel"
  local game, notice, confirm, browsing,chosen
  local bet
  local ads, firstAd, lastRecorded = {}, 1, nil
  local records,firstSeat,lastTurn= nil,1,nil
  MytikasDB = MytikasDB or {}
  -- Keep older, unrestricted games out of the guild standings.
  MytikasDB.guildSummitHistory = MytikasDB.guildSummitHistory or {}
  local history = MytikasDB.guildSummitHistory
  local draw
  local function refresh(msg)
    notice,confirm = msg,nil
    draw()
  end
  local function shown(name)
    if mode == "Practice" and name == bot then return name end
    return ns.Anon.Name(name)
  end
  local function winner()
    if rule=="Sudden Death" then return "Survivors" end
    return mode == "Teams" and ("Team "..game.winner) or shown(game.winner)
  end
  local function live() return game and not game.winner end
  local function seats() return mode == "Practice" and {names[1],bot} or names end
  local function limit() return (mode == "Practice" or mode == "Duel") and 2 or 40 end
  local locked = text(panel,"Gaming requires membership in a participating guild.",16,"accent",true)
  locked:SetPoint("CENTER")
  local net=connect()
  for _,ad in ipairs(net:List()) do
    if ad.invited then browsing=true; break end
  end
  net.changed=function(reason,msg,ad)
    if reason=="invite" then showOffer(ad);return end
    local r = net.room
    if reason=="state" then
      chosen=nil
      local newGame = r.game and (not game or r.round~=game.roundNumber)
      names,mode,rule,cap,lives,game = r.names,r.mode,r.rule,r.cap,r.lives,r.game
      browsing = false
      if newGame then records:Reset(); lastTurn=nil end
      if game and lastTurn~=game.turn then
        lastTurn=game.turn
        firstSeat=math.floor((game.turn-1)/8)*8+1
      end
      if game then
        game.roundNumber=r.round
        local key=r.id..":"..r.epoch..":"..r.round
        if game.winner and not net.watching and lastRecorded~=key then
          S.Record(game,history)
          local result=history[1]
          result.when,result.match=time(),key
          if r.originalWinner then
            result.double=true
            result.totalDue=r.originalWinner==game.winner and result.stake*2 or 0
            local prior=history[2]
            if prior and prior.match==r.id..":"..r.epoch..":1" then prior.rolledOver,prior.paid=true,nil end
          end
          lastRecorded=key
        end
      end
    elseif reason=="clear" then
      game,names,browsing=nil,{ns.PlayerName()},false
      chosen,firstSeat,lastTurn=nil,1,nil
      if bet then bet:SetText("0") end
    elseif reason=="list" and not browsing then return
    elseif reason=="access" then
      if draw and panel:IsVisible() then draw() end
      return
    end
    if draw then
      if reason=="list" then draw() else refresh(msg) end
    end
  end

  -- Finished games must never trap the player on a disabled toolbar.
  local function configure(key)
    if net:Hosting() and not live() and key~="Practice" then
      if key=="Duel" and #names>2 then refresh("Duel has two seats. Remove extra players first.");return false end
      return true
    end
    if net.room and key~="Practice" then refresh("Only the host can edit a lobby between games.");return false end
    if net.room and not net.watching and #names>1 and not (game and game.winner) and confirm~=key then
      confirm=key
      notice="Click again to "..(net:Hosting() and "close" or "leave").." this table and change setup."
      draw()
      return false
    end
    if net.room or net.joining then net:Leave() end
    game,browsing,confirm,chosen=nil,false,nil,nil
    return true
  end
  local function apply(message)
    if net:Hosting() then
      if not net:Configure(mode,rule,cap,lives,net.room.stake) then net.changed("state","Could not update table.") end
    else refresh(message) end
  end
  local modes = page:Left(W.Segmented(page.Bar,{
    {text="Practice",value="Practice"},{text="Duel",value="Duel"},
    {text="Table",value="Table"},{text="Teams",value="Teams"},
  },function(value)
    if not configure(value) then return end
    mode = value
    if mode~="Table" and rule=="Sudden Death" then rule="Classic" end
    if mode=="Practice" then bet:SetText("0") end
    browsing=false
    apply()
  end))
  local descriptions={
    Climb="Roll above the previous number. Hitting the target costs a life and resets the range.",
    Classic="Each roll sets the next ceiling. A 1 costs a life and resets the range.",
    ["Two Lives"]="Start with two lives. Roll a 1 twice and you are out.",
    Elimination="One life per seat. A 1 knocks you out. Last player standing wins.",
    Avalanche="The next ceiling is at most half the previous ceiling, down to 2.",
    ["Cursed 7"]="A 1 or a 7 costs a life and resets the range.",
    ["High Roller"]="Highest roll earns a point. Tied leaders roll again. First to two points wins.",
    ["Hot Potato"]="Pass the roll before the fuse runs out. A 1 also costs a life.",
    ["Sudden Death"]="The first player to roll 1 loses. Everyone else wins.",
  }
  local rules=page:Left(W.MenuButton(page.Bar,"Classic",function()
    local items={}
    for _,v in ipairs({"Climb","Classic","Two Lives","Elimination","Cursed 7","High Roller","Hot Potato","Avalanche","Sudden Death"}) do
      local value=v
      if (v~="Sudden Death" and v~="Elimination") or mode=="Table" then
        items[#items+1]={text=value,onClick=function()
          if not configure(value) then return end
          rule=(value=="Two Lives" or value=="Elimination") and "Classic" or value
          lives=value=="Two Lives" and 2 or 1
          apply(descriptions[S.RuleLabel(mode,rule,lives)])
        end}
      end
    end
    return items
  end,145,145),12)
  W.Tooltip(rules,"Game rules",function() return descriptions[S.RuleLabel(mode,rule,lives)] end)
  local startCap = page:Left(W.Button(page.Bar,"",function()
    if not configure("cap") then return end
    cap = ({[100]=1000,[1000]=10000,[10000]=100})[cap]
    apply()
  end,112),18)
  local hearts = page:Left(W.Button(page.Bar,"",function()
    if not configure("lives") then return end
    lives = lives%3+1
    apply()
  end,86))
  W.Tooltip(startCap,"Roll limit","Choose 100, 1,000 or 10,000. In Climb, hitting this number costs a life.")
  W.Tooltip(hearts,"Lives per player","Click to cycle through one, two or three lives.")
  page:Left(text(page.Bar,"Mana Biscuits",13,"accent",true),12)
  bet=page:Left(W.EditBox(page.Bar,76,true),9)
  bet:SetMaxLetters(5)
  bet:SetText("0")
  bet:SetScript("OnEditFocusGained",function(self) self:HighlightText() end)
  W.Tooltip(bet,"Mana Biscuits per player","Enter a whole number and press Enter or Set bet. 0 means free. Changes require every player to confirm. Trade manually.")
  local function amount()
    return math.min(99999,math.max(0,math.floor(tonumber(bet:GetText()) or 0)))
  end
  local function setBet()
    bet:ClearFocus()
    if net:Hosting() and not live() then
      if not net:Configure(mode,rule,cap,lives,amount()) then refresh("Could not change bet.") end
      draw()
    end
  end
  bet:SetScript("OnEnterPressed",setBet)
  local reset = page:Right(W.Button(page.Bar,"Close table",function()
    if live() and not net.watching and confirm~=true then
      confirm = true
      notice = "End this match for everyone without saving a result?"
      draw()
      return
    end
    if not game then names = {Names.FromUnit(UnitName("player"))} end
    net:Leave()
  end,118))

  local left, arena, right = W.Box(body), W.Box(body), W.Box(body)
  left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(308)
  right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(312)
  arena:SetPoint("TOPLEFT",left,"TOPRIGHT",8,0)
  arena:SetPoint("BOTTOMRIGHT",right,"BOTTOMLEFT",-8,0)
  local heading = W.Heading(left,"Turn order",16,280)
  heading:SetPoint("TOPLEFT",14,-14)
  local count = text(left,"",12,"accent",true,"RIGHT")
  count:SetPoint("TOPRIGHT",-14,-16)
  local rowButtons = {}
  for i=1,8 do
    local row = ns.CreateFrame("Button",nil,left)
    rowButtons[i] = row
    row:SetPoint("TOPLEFT",10,-43-(i-1)*31)
    row:SetSize(288,30)
    W.MtkHover(row)
    row.wash = strip(row,"barfill",0.18)
    row.wash:SetAllPoints()
    row.mark = strip(row,"accent")
    row.mark:SetPoint("TOPLEFT"); row.mark:SetSize(3,30)
    row.index = text(row,tostring(i),12,"soft",true)
    row.index:SetPoint("LEFT",10,0)
    row.name = text(row,"",13,"heading",true)
    row.name:SetPoint("LEFT",34,0); row.name:SetWidth(160)
    row.stat = text(row,"",12,"muted",false,"RIGHT")
    row.stat:SetPoint("RIGHT",-8,0)
    row:SetScript("OnClick",function()
      if browsing then
        local ad=ads[firstAd+i-1]
        if ad then chosen=ad; refresh() end
      elseif not game and net:Hosting() then
        local index=i+firstSeat-1
        local name=names[index]
        local function act(method,delta)
          if names[index]==name and not game then method(net,index,delta) end
        end
        W.OpenMenu(row,{
          {text="Move up",disabled=index<=2,onClick=function() act(net.Move,-1) end},
          {text="Move down",disabled=index>=#names,onClick=function() act(net.Move,1) end},
          {text="Remove guest",onClick=function() act(net.Kick) end},
        },160)
      end
    end)
    W.Tooltip(row,function()
      if not browsing then return "Manage seat" end
      local ad=ads[firstAd+i-1]
      return ad and ("Join "..shown(ad.host)) or "Guild tables"
    end,function()
      if not browsing then return "Move a guest or remove them from the table." end
      local ad=ads[firstAd+i-1]
      if ad then return S.RuleLabel(ad.mode,ad.rule,ad.lives)..(ad.rule=="Climb" and " / Goal: " or " / Start: ")..ad.cap.." / Lives: "..ad.lives.." / Bet: "..S.Biscuits(ad.stake) end
    end)
  end
  local seatTip = line(left,298,"",12,"muted")
  local inviteName=W.EditBox(left,172,false)
  inviteName:SetPoint("BOTTOMLEFT",18,105)
  inviteName:SetMaxLetters(64)
  W.Tooltip(inviteName,"Invite a player","Enter a full character name, or leave blank to invite your target.")
  local function invitePlayer(player)
    local name=Names.Normalize(player or inviteName:GetText())
    if name=="" then name=Names.FromUnit(UnitName("target")) end
    if name=="" then refresh("Type a full name or target a player."); return end
    inviteName:ClearFocus()
    if not net.room and not net.joining and not live() then
      if mode=="Practice" then net:Host("Table","Climb",1000,1,0)
      else net:Host(mode,rule,cap,lives,amount()) end
    end
    local ok,reason=net:Invite(name)
    if not ok then refresh(reason or "Could not invite. Check the name or try again in 10 seconds.") end
  end
  local function invite() invitePlayer() end
  inviteName:SetScript("OnEnterPressed",invite)
  local inviteButton=W.Button(left,"Invite",invite,90)
  inviteButton:SetPoint("BOTTOMRIGHT",-14,104)
  W.Tooltip(inviteButton,"Invite","Invite the named player or your current target. They choose whether to join.")
  local people=peopleWindow(body,net,shown,invitePlayer)
  local party=W.Button(left,"Party / raid",function() people(true) end,136)
  party:SetPoint("BOTTOMLEFT",14,76)
  local viewers=W.Button(left,"Spectators",function() people(false) end,136)
  viewers:SetPoint("BOTTOMRIGHT",-14,76)
  local update=W.Button(left,"Set bet",setBet,136)
  update:SetPoint("BOTTOMLEFT",14,46)
  local shuffle=W.Button(left,"Shuffle seats",function() net:Shuffle() end,136)
  shuffle:SetPoint("BOTTOMRIGHT",-14,48)
  local function nextSeats()
    firstSeat=firstSeat+7<#names and firstSeat+8 or 1
    draw()
  end
  local find = W.Button(left,"Find tables",function()
    if net.room then net:Sync(); return end
    browsing,firstAd,chosen=true,1,nil
    net:Find()
  end,136)
  find:SetPoint("BOTTOMLEFT",14,16)
  W.Tooltip(find,"Guild games","Find tables in your guild, party or raid. Group up if a partner guild host is missing.")
  local back = W.Button(left,"Back to seats",function()
    if not browsing then nextSeats(); return end
    chosen=nil
    if browsing and firstAd+7<#ads then firstAd=firstAd+8
    else browsing=false end
    refresh()
  end,136)
  back:SetPoint("BOTTOMRIGHT",-14,16)
  local watch=W.Button(left,"Watch table",function()
    if chosen then net:Watch(chosen) end
  end,136)
  watch:SetPoint("BOTTOMRIGHT",-14,48)
  W.Tooltip(watch,"Spectate","Select a table to watch without playing or betting.")

  -- The crest, topo paper and hairlines come from the guild window.
  local art = arena:CreateTexture(nil,"ARTWORK",nil,-2)
  art:SetPoint("TOPLEFT",1,-1); art:SetPoint("BOTTOMRIGHT",-1,1)
  art:SetTexture(ns.PAPER_ART or "Interface\\AddOns\\Mytikas\\Media\\paper-topo-dark")
  art:SetAlpha(0.44)
  line(arena,10,"SUMMIT ROLL",18,"accent",true)
  local subtitle = line(arena,34,"",13,"muted")
  local paintTable=makeTable(arena)
  local middle=arena
  local turn = text(middle,"",16,"accent",true,"CENTER")
  turn:SetPoint("BOTTOMLEFT",10,84); turn:SetPoint("BOTTOMRIGHT",-10,84)
  local status = text(arena,"",13,"heading",false,"CENTER")
  status:SetPoint("BOTTOMLEFT",10,61); status:SetPoint("BOTTOMRIGHT",-10,61)

  local function scheduleBot()
    local current = game
    if mode ~= "Practice" or not live() or game.turn ~= 2 then return end
    C_Timer.After(0.85,function()
      if current ~= game or not live() or game.turn ~= 2 or not S.Allowed() then return end
      S.Play(game,bot,S.Random(game),S.Range(game))
      refresh()
    end)
  end
  local function begin()
    local first = game and (game.first % #game.players + 1) or 1
    game = S.New(seats(),mode,rule,cap,lives,first)
    if not game then return end
    records:Reset()
    refresh()
    scheduleBot()
  end
  local play = W.Button(arena,"Start",function()
    if not S.Allowed() then draw(); return end
    if browsing then
      if chosen then
        if GetTime()-chosen.at>60 or net.ads[chosen.id]~=chosen then
          chosen=nil
          refresh("That table changed. Refresh the list.")
        elseif chosen.watchOnly then net:Watch(chosen)
        else net:Join(chosen,chosen.stake) end
      else browsing=false; refresh() end
      return
    end
    if mode~="Practice" then
      if not net.room then
        bet:ClearFocus()
        net:Host(mode,rule,cap,lives,amount())
      elseif net:Pending(ns.PlayerName()) then net:Accept()
      elseif game and game.winner and net.room.stake>0 then
        if net:Hosting() then net:Configure(mode,rule,cap,lives,net.room.stake) else net:Leave() end
      elseif live() then net:Roll()
      else net:Begin() end
      return
    end
    if not live() then begin(); return end
    if game.turn == 1 then
      S.Play(game,names[1],S.Random(game),S.Range(game))
      refresh()
      scheduleBot()
    end
  end,168)
  play:SetHeight(36)
  play:SetPoint("BOTTOM",arena,"BOTTOM",0,14)
  W.Tooltip(play,"Summit Roll",function() return descriptions[S.RuleLabel(mode,rule,lives)] end)
  local double=W.Button(arena,"Double or nothing",function() net:Double() end,178)
  double:SetHeight(36)
  double:SetPoint("LEFT",play,"RIGHT",8,0)
  W.Tooltip(double,"Double or nothing","Both players must agree. Win twice and collect twice the bet. Split the wins and nobody owes biscuits.")

  records=S.Records(right,history,shown)

  draw = function()
    local allowed=S.Allowed()
    locked:SetShown(not allowed); body:SetShown(allowed); page.Bar:SetShown(allowed)
    if not allowed then return end
    local roster = seats()
    if names[1] == "" then names[1] = Names.FromUnit(UnitName("player")); roster = seats() end
    local ready = S.Valid(mode,#roster,rule) and names[1] ~= ""
    local solo, teams = mode=="Practice",mode=="Teams"
    local hosting = net:Hosting()
    net.practice=solo and live()
    local pending=net:Pending(ns.PlayerName())
    local waiting=hosting and next(net.room.pending)~=nil
    local busy = game~=nil or net.room~=nil or net.joining~=nil
    local ownTurn = live() and Names.Same(names[game.turn],ns.PlayerName())
    local guest = net.room and not hosting
    local open = not solo and not net.room
    if chosen and net.ads[chosen.id]~=chosen then chosen=nil end
    local stake=chosen and chosen.stake or net.room and net.room.stake or 0
    local settled=game and game.winner and stake>0
    local canDouble=settled and mode=="Duel" and not net.watching and not (net.room and net.room.originalWinner)
    double:SetShown(canDouble and true or false)
    play:ClearAllPoints()
    play:SetPoint("BOTTOM",arena,"BOTTOM",canDouble and -93 or 0,14)
    bet:SetEnabled((open or hosting and not live()) and not browsing and not net.joining)
    if net.room and (not hosting or live() or not bet:HasFocus()) then bet:SetText(tostring(stake)) end
    selectTab(modes,mode)
    rules:SetText(S.RuleLabel(mode,rule,lives))
    hearts:SetEnabled(rule~="High Roller" and rule~="Sudden Death")
    startCap:SetText((rule=="Climb" and "Goal: " or "Start: ")..cap); hearts:SetText(lives..(lives==1 and " life" or " lives"))
    reset:SetText(confirm==true and "Confirm end" or net.joining and "Cancel join" or guest and "Leave table"
      or hosting and "Close table" or "End practice")
    reset:SetEnabled(busy)
    heading:SetText(browsing and "Guild tables" or net.watching and "Spectating" or "Turn order")
    if firstSeat>#roster then firstSeat=1 end
    if browsing then
      ads=net:List()
      if firstAd>#ads then firstAd=1 end
    end
    count:SetText(browsing and (#ads.." open") or (#roster.." / "..limit()))
    for i,row in ipairs(rowButtons) do
      row.index:SetText(tostring((browsing and firstAd or firstSeat)+i-1))
      if browsing then
        local ad=ads[firstAd+i-1]
        row:SetShown(ad~=nil)
        row:SetEnabled(ad~=nil and not net.joining)
        row.mark:SetShown(false); row.wash:SetShown(false)
        if ad then
          row.name:SetWidth(140)
          row.name:SetText(shown(ad.host))
          row.name:SetTextColor(W.InkRGB("heading"))
          row.stat:SetText(ad.mode.."  "..ad.count.."  "..(ad.watchOnly and "Watch" or ad.stake>0 and ad.stake.." MB" or "Free"))
          row.mark:SetShown(chosen==ad); row.wash:SetShown(chosen==ad)
        end
      else
      local index=firstSeat+i-1
      local p = game and game.players[index]
      local active = live() and game.turn==index or false
      row:SetShown(index<=limit() and (not game or p~=nil))
      row.mark:SetShown(active); row.wash:SetShown(active)
      row:SetEnabled(hosting and not game and index>1 and roster[index]~=nil)
      row.name:SetWidth(160)
      row.name:SetText(roster[index] and shown(roster[index]) or "Open seat")
      row.name:SetTextColor(W.InkRGB((not roster[index] or p and p.hp==0) and "soft" or active and "accent" or "heading"))
      local side = teams and (index%2==1 and "Gold" or "Navy") or ""
      row.stat:SetText(p and (rule=="High Roller" and (side.." "..(p.points or 0).." pts") or p.hp==0 and "Out" or side.."  "..p.hp.." HP")
        or roster[index] and net:Pending(roster[index]) and "Confirm?"
        or teams and side or index==1 and "Host" or solo and "Bot" or roster[index] and (hosting and "Manage" or "Seated") or "")
      end
    end
    local lobby=hosting and not game
    local inviting=lobby or not net.room and not net.joining and not browsing and not live()
    inviteButton:SetShown(inviting); inviteName:SetShown(inviting)
    party:SetShown(not browsing)
    viewers:SetShown(net.room~=nil)
    viewers:SetText("Spectators ("..#net:People(false)..")")
    people()
    update:SetShown(hosting and not live())
    shuffle:SetShown(lobby); shuffle:SetEnabled(#names>2)
    watch:SetShown(browsing and chosen~=nil and not chosen.watchOnly or false)
    seatTip:SetText(browsing and (#ads==0 and "No tables yet. Try a party or raid." or "Choose a host to join or watch.")
      or #roster>8 and ("Seats "..firstSeat.." - "..math.min(firstSeat+7,#roster).." of "..#roster)
      or game and (rule=="High Roller" and "First to two points wins." or "HP shows remaining lives.") or hosting and "Invite by full name or target. Click a seat to edit."
      or guest and "Waiting for the host to start." or "Play with Mytikas across zones and layers.")
    find:SetText(net.room and "Sync" or browsing and "Refresh" or "Find tables")
    find:SetEnabled(not net.joining and (not live() or not solo))
    back:SetShown(browsing==true or #names>8)
    back:SetEnabled(not net.joining)
    back:SetText(not browsing and "Next seats" or firstAd+7<#ads and "More tables" or "Back to seats")
    local terms=chosen or net.room
    local label=terms and S.RuleLabel(terms.mode,terms.rule,terms.lives) or S.RuleLabel(mode,rule,lives)
    subtitle:SetText((terms and terms.mode or mode).."   /   "..label.."   /   "
      ..(stake>0 and (stake.." MB each   /   "..(chosen and "Trade manually" or stake*#names.." MB pot")) or solo and "Free play" or "Free table"))
    paintTable(roster,mode,game,lives,cap,shown,firstSeat)
    turn:SetText(chosen and ((chosen.watchOnly and "Watch " or "Join ")..shown(chosen.host).."'s table?") or browsing and "Choose a guild table" or open and "Host a guild game"
      or game and (game.winner and (winner()..(rule=="Sudden Death" and " win!" or " wins!")) or shown(game.players[game.turn].name).." to roll")
      or ready and "Ready to play" or teams and "Seat an even number of players, 4 to 40" or "Waiting for a guildmate")
    local last = game and game.log[1]
    status:SetText(notice or pending and ("Confirm "..S.Biscuits(stake).." each or leave the table.")
      or waiting and "Waiting for all players to confirm."
      or chosen and (chosen.watchOnly and "Spectators never bet." or stake==0 and "Free game. Join or watch." or "Bet "..S.Biscuits(stake).." for one game. Pay by trade.")
      or settled and net.room and net.room.originalWinner and (net.room.originalWinner==game.winner and ("Double win. Pay "..shown(game.winner).." "..S.Biscuits(stake*2).." total.") or "One win each. Nothing owed.")
      or settled and (teams and ("Each loser pays one winner "..S.Biscuits(stake)..".") or rule=="Sudden Death" and "Loser splits the biscuits. See Results for each share." or ("Each loser pays "..shown(game.winner).." "..S.Biscuits(stake).."."))
      or last and (shown(last.name).." rolled "..last.value..(game.fuse and "   /   Fuse: "..game.fuse or game.tied and "   /   Tiebreak" or "."))
      or browsing and "Hover over a host to check the rules."
      or solo and not game and "Invite a player to open a free lobby, or practise solo."
      or solo and "Practice is private and unranked." or open and "Set your bet above. Leave it at 0 for a free game."
      or live() and "Click Roll on your turn. The host generates each result."
      or guest and ("Hosted by "..shown(names[1])) or "Your table is open to Mytikas members.")
    local low,high=1,cap
    if game then low,high=S.Range(game) end
    play:SetText(chosen and (chosen.watchOnly and "Watch table" or stake==0 and "Join table" or "Accept "..stake.." MB bet") or browsing and "Back to setup" or open and "Open table" or net.watching and "Spectating" or pending and ("Confirm "..stake.." MB") or settled and (hosting and "New lobby" or "Leave table")
      or not live() and (guest and "Waiting for host" or game and "Rematch" or solo and "Start practice" or "Start match")
      or ownTurn and ("Roll "..low.." - "..high) or "Waiting for roll")
    play:SetEnabled(not net.watching and not net.joining and not net.waiting and
      (browsing or open or settled or pending or ready and not waiting and (live() and ownTurn or not live() and not guest)) or false)
    records:Draw(game)
  end
  return {Refresh=function(_,event)
    if not event then
      if not S.Allowed() then net:Clear(); return end
      draw()
      if net.room and not net:Hosting() then net:Sync() end
    end
  end}
end

ns.UI.RegisterTab("gaming",11.5,"Gaming",Build)
