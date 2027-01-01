-- Summit Roll: match log and local guild records, newest match first.
local _, ns = ...
local W, S, Names = ns.Widgets, ns.Summit, ns.Names

local function label(parent, width, ink, align, bold)
  local f = W.Text(parent, bold and "GameFontNormal" or "GameFontHighlight", "")
  f:SetFont((bold and W.MTK_BOLD or W.MTK_BODY) or f:GetFont(), 12, "")
  f:SetTextColor(W.InkRGB(ink))
  f:SetJustifyH(align or "CENTER")
  f:SetWordWrap(false)
  f:SetWidth(width)
  return f
end

local function fill(parent, ink, alpha)
  local t = parent:CreateTexture(nil, "ARTWORK")
  local r,g,b = W.InkRGB(ink)
  t:SetColorTexture(r,g,b,alpha)
  return t
end

local function player(result, name)
  for _,p in ipairs(result.players) do
    if Names.Same(p.name,name) then return p end
  end
end

local function amountText(result,amount)
  if result.currency=="biscuits" then return (amount>0 and "+" or "")..amount.." MB" end
  return S.Money(amount)
end

local function settlement(result,p)
  if result.rolledOver then return "Rolled over" end
  local amount=S.Balance(result,p)
  if amount==0 then return "Nothing owed" end
  return amountText(result,amount)..(result.paid and "  Paid" or "  Open")
end

local function record(results, name)
  local wins, losses, streak, latest = 0,0,0,nil
  local net, biscuits, points, ties = 0,0,0,0
  for _,result in ipairs(results) do
    local p = player(result,name)
    if p then
      if wins+losses == 0 then latest = p.won end
      if streak == wins+losses and latest == p.won then streak = streak+1 end
      if p.won then wins = wins+1 else losses = losses+1 end
      if result.currency=="biscuits" then biscuits=biscuits+S.Balance(result,p)
      else net=net+S.NetCopper(result,p) end
      points = points + (p.points or 0)
      ties = ties + (result.tiebreaks or 0)
    end
  end
  local run = streak == 0 and "-" or (streak..(latest and "W" or "L"))
  return wins.." W   "..losses.." L     /     Streak: "..run,
    (biscuits>0 and "+" or "")..biscuits.." MB"..(net~=0 and (" / "..S.Money(net)) or "")
      .." / "..points.." pts / "..ties.." tiebreaks"
end

local function matches(history, mode, rule, rival, me)
  local results = {}
  for _,r in ipairs(history) do
    local group = r.mode == "Table" or r.mode == "Teams"
    if (mode == "All modes" or mode == r.mode or mode == "Group" and group)
        and (rule == "All rules" or rule == S.RuleLabel(r.mode,r.rule,r.lives)) then
      local keep = true
      if rival then
        local a,b = player(r,me), player(r,rival)
        -- In Teams the win flag identifies teammates even in older records.
        keep = a and b and (Names.Same(me,rival) or r.mode ~= "Teams" or a.won ~= b.won)
      end
      if keep then results[#results+1] = r end
    end
  end
  return results
end

function S.Records(right, history, shown)
  local view = {}
  local game, rival, detail, returnPage
  local seatPage=1
  local board, page = "Roll log", 1
  local mode, rule = "All modes", "All rules"
  local function refresh() view:Draw(game) end
  local function selectBoard(value)
    board, page, rival, detail = value, 1, nil, nil
    refresh()
  end
  local tabs = W.Segmented(right, {
    {text="Roll log",value="Roll log"}, {text="Rivals",value="Rivals"},
    {text="Results",value="Results"},
  },selectBoard)
  tabs:SetPoint("TOP",0,-12)
  for _,button in ipairs(tabs.buttons) do
    local bar = fill(button,"accent",1)
    bar:SetDrawLayer("OVERLAY",5)
    bar:SetPoint("BOTTOMLEFT",2,1)
    bar:SetPoint("BOTTOMRIGHT",-2,1)
    bar:SetHeight(3)
    button.selection = bar
  end

  local function button(text, width, click)
    return W.Button(right,text,click,width,{small=true,maxWidth=width})
  end
  local modes = button(mode,138,function()
    mode = ({["All modes"]="Duel", Duel="Group", Group="All modes"})[mode]
    page = 1
    refresh()
  end)
  modes:SetPoint("TOPLEFT",14,-46)
  W.Tooltip(modes,"Match type","Cycle through all modes, Duel and Group. Group includes Table and Teams.")
  local rules = button(rule,138,function()
    rule = ({["All rules"]="Classic", Classic="Cursed 7", ["Cursed 7"]="High Roller",
      ["High Roller"]="Hot Potato", ["Hot Potato"]="Avalanche", Avalanche="Sudden Death",
      ["Sudden Death"]="Two Lives", ["Two Lives"]="Elimination", Elimination="Climb", Climb="All rules"})[rule]
    page = 1
    refresh()
  end)
  rules:SetPoint("TOPRIGHT",-14,-46)
  W.Tooltip(rules,"Rules","Cycle through all rules, then each rule in turn.")

  local function line(y, ink, bold)
    local f = label(right,284,ink,"CENTER",bold)
    f:SetPoint("TOP",0,-y)
    return f
  end
  local title = line(80,"accent",true)
  local summary = line(101,"heading")
  local totals = line(121,"muted")
  local logTitle = line(49,"accent",true)
  local empty = line(218,"soft")
  local previous = button("Back",74,function() page = math.max(1,page-1); refresh() end)
  previous:SetPoint("BOTTOMLEFT",14,16)
  local forward = button("Next",74,function() page = page+1; refresh() end)
  forward:SetPoint("BOTTOMRIGHT",-14,16)
  local pages = label(right,128,"muted")
  pages:SetPoint("BOTTOM",0,20)
  local exit = button("All rivals",120,function()
    if detail then detail = nil
    else rival, page = nil, returnPage or 1 end
    refresh()
  end)
  exit:SetPoint("TOPLEFT",14,-46)
  local opponent = label(right,154,"heading","RIGHT",true)
  opponent:SetPoint("TOPRIGHT",-14,-51)
  local nextSeats=button("Next seats",154,function()
    if not detail then return end
    seatPage=seatPage%math.ceil(#detail.players/8)+1
    refresh()
  end)
  nextSeats:SetPoint("TOPRIGHT",-14,-46)
  W.Tooltip(nextSeats,"Match seats","Show the next eight seats. After the last page, return to the first.")
  local paid = button("Mark paid",138,function()
    if detail and S.Balance(detail,player(detail,ns.PlayerName()))~=0 then
      detail.paid = not detail.paid
      refresh()
    end
  end)
  paid:SetPoint("BOTTOMRIGHT",14 * -1,16)
  W.Tooltip(paid,"Local payment note","MB = Mana Biscuits. Toggle after settling by trade. This only changes your records.")
  local balance = label(right,140,"accent","LEFT",true)
  balance:SetPoint("BOTTOMLEFT",14,20)

  local rows = {}
  for i=1,10 do
    local row = ns.CreateFrame("Button",nil,right)
    rows[i] = row
    row:SetSize(284,29)
    if i%2 == 1 then fill(row,"ground",.48):SetAllPoints() end
    W.MtkHover(row)
    row.name = label(row,152,"heading","LEFT")
    row.name:SetPoint("LEFT",6,0)
    row.score = label(row,116,"accent","RIGHT",true)
    row.score:SetPoint("RIGHT",-6,0)
    row:SetScript("OnClick",function()
      if not row.item then return end
      if board == "Rivals" and not rival then
        rival, returnPage, page = row.item.name, page, 1
      else
        detail,seatPage = row.item,1
      end
      refresh()
    end)
  end

  local function winner(r)
    return r.mode == "Teams" and ("Team "..r.winner) or shown(r.winner)
  end

  function view:Draw(current)
    game = current
    local me = ns.PlayerName()
    local log = board == "Roll log"
    local ranking = board == "Rivals" and not rival
    local list = not log and not detail
    tabs:SetValue(board)
    for _,b in ipairs(tabs.buttons) do
      b.selection:SetShown(b.value == board)
      b:GetFontString():SetTextColor(W.InkRGB(b.value == board and "accent" or "heading"))
    end
    modes:SetShown(list and not rival)
    rules:SetShown(list and not rival)
    modes:SetText(mode)
    rules:SetText(rule)
    exit:SetShown(detail ~= nil or rival ~= nil)
    exit:SetText(detail and "Back to list" or "All rivals")
    opponent:SetText("")
    nextSeats:SetShown(detail~=nil and #detail.players>8)
    logTitle:SetText(log and "Latest rolls   /   newest at bottom" or "")
    title:SetShown(not log)
    summary:SetShown(not log)
    totals:SetShown(not log)
    paid:Hide()
    balance:SetText("")

    local data
    if log then
      data = game and game.log or {}
    elseif detail then
      data = detail.players
      local p = player(detail,me)
      if #data>8 then
        nextSeats:SetText("Next seats  "..seatPage.."/"..math.ceil(#data/8))
      else
        opponent:SetText(detail.when and date("%d %b %Y  %H:%M",detail.when) or "Match details")
      end
      title:SetText(detail.mode.." / "..S.RuleLabel(detail.mode,detail.rule,detail.lives).." / "..(detail.stake or 0)..(detail.currency=="biscuits" and " MB each" or "g each"))
      summary:SetText("Winner: "..winner(detail))
      totals:SetText((detail.rolls or 0).." rolls   /   "..(detail.tiebreaks or 0).." tiebreaks"
        ..(detail.lives and ("   /   "..detail.lives.." HP") or "")
        ..(detail.cap and ("   /   "..detail.cap.." max") or ""))
      if p and (detail.stake or 0)>0 then
        balance:SetText(settlement(detail,p))
        paid:SetText(detail.paid and "Mark unpaid" or "Mark paid")
        paid:SetShown(S.Balance(detail,p)~=0)
      end
    else
      local filtered = matches(history,mode,rule,rival,me)
      data = ranking and S.Standings(filtered) or filtered
      local wl, stats = record(filtered,me)
      if rival then
        opponent:SetText(Names.Same(me,rival) and "My matches" or ("vs "..shown(rival)))
        title:SetText(mode.."   /   "..rule.."   /   Your record")
      else
        title:SetText(ranking and "Select a player   /   Your record below" or "Select a result   /   Your record below")
      end
      summary:SetText(wl)
      totals:SetText(stats)
    end

    local size = log and 10 or 8
    local count = math.max(1,math.ceil(#data/size))
    if list then page = math.min(page,count) end
    local offset = list and (page-1)*size or detail and (seatPage-1)*size or 0
    previous:SetShown(list)
    forward:SetShown(list)
    previous:SetEnabled(page>1)
    forward:SetEnabled(page<count)
    pages:SetText(log and ((game and game.rolls or 0).." rolls this match")
      or list and (page.." / "..count) or "")
    empty:SetText(#data>0 and "" or log and "Rolls will appear here."
      or #history==0 and "Finish a multiplayer match to begin." or "No matching games.")
    for i,row in ipairs(rows) do
      local item = i<=size and data[log and size-i+1 or offset+i] or nil
      row:SetShown(item ~= nil)
      row.item = list and item or nil
      row:EnableMouse(row.item ~= nil)
      if item then
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT",14,-(log and 73 or 149)-(i-1)*31)
        local name, score, ink
        if log then
          name = shown(item.name)
          score = item.value.." / "..(game.rule=="Climb" and game.start or item.cap)
          ink = item.value == (game.rule=="Climb" and game.start or 1) and "accent" or "muted"
        elseif detail then
          local seat=offset+i
          local side = detail.mode == "Teams" and (item.side or (seat%2==1 and "Gold" or "Navy"))
          name = (detail.first == seat and "1st: " or "")..shown(item.name)
          score = (side and (side.."  ") or "")..(item.won and "W" or "L")
            ..(item.points and ("   "..item.points.." pts") or "")
          if detail.rule=="Sudden Death" and (detail.stake or 0)>0 then
            score=amountText(detail,S.Balance(detail,item))
          end
          ink = item.won and "accent" or "muted"
        elseif ranking then
          name = (offset+i)..".  "..shown(item.name)
          score = item.wins.." W   "..item.losses.." L"
        else
          local p = player(item,me)
          name = (p and (p.won and "W   " or "L   ") or "")..winner(item)
          if p and (item.stake or 0)>0 then
            score = settlement(item,p)
          else
            score = S.RuleLabel(item.mode,item.rule,item.lives).."  /  "..(item.rolls or 0)
          end
        end
        row.name:SetText(name)
        row.score:SetText(score)
        row.score:SetTextColor(W.InkRGB(ink or "accent"))
      end
    end
  end

  function view:Reset()
    selectBoard("Roll log")
  end
  return view
end
