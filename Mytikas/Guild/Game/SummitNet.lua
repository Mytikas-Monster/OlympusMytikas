-- luacheck: read globals GetNumSubgroupMembers C_FriendList GetNumWhoResults GetWhoInfo RegisterAddonMessagePrefix
-- Guild traffic locally, targeted addon whispers for the merger. The WoW-provided
-- sender identifies the actor; a roll request contains no name or result.
local _, ns = ...
local S, Names = ns.Summit, ns.Names
-- A gold client must never interpret an item count as a gold wager.
local PREFIX = "MtkSummit2"
local Net = {}
Net.__index = Net
local hosted

function S.Notify(message)
  local show=ns.SayDirect or ns.Print
  if show then show("Summit Roll: "..message) end
end

local function displayed(name)
  return ns.Anon and ns.Anon.Name(name) or name
end

function S.Allowed()
  return ns.MergerGuildAllowed(ns.AccessGuildName()) and not ns.Stress.on
end

local function member(name)
  return type(name)=="string" and name~="" and ns.Roster.IsMember(name)
end

local function seat(room,name)
  for i,n in ipairs(room.names) do if Names.Same(n,name) then return i end end
end

local limits={Duel=2,Teams=40,Table=40}
-- Advertisements carry one-letter rule codes: full names contain spaces
-- ("High Roller") and digits ("Cursed 7") that would break the wire grammar.
local ruleCode={Climb="U",Classic="C",Avalanche="A",["Cursed 7"]="7",["High Roller"]="H",["Hot Potato"]="P",["Sudden Death"]="D"}
local ruleName={U="Climb",C="Classic",A="Avalanche",["7"]="Cursed 7",H="High Roller",P="Hot Potato",D="Sudden Death"}
local function valid(mode,rule,cap,lives)
  return limits[mode] and ruleCode[rule] and (rule~="Sudden Death" or mode=="Table")
    and (cap==100 or cap==1000 or cap==10000) and (lives==1 or lives==2 or lives==3)
end

function Net:Hosting()
  return self.room and Names.Same(self.room.host,ns.PlayerName()) or false
end

function Net:Ready()
  return S.Allowed() and member(ns.PlayerName()) and self.registered
end

-- WoW has no remote guild roster. Only trust guild names read from a
-- visible player, group unit or recent player-initiated Who result.
local function partner(guild)
  return not ns.IsSecret(guild) and ns.MergerGuildAllowed(guild) and guild~=ns.AccessGuildName()
end

local function groupSize()
  if IsInRaid and IsInRaid() then return GetNumGroupMembers(),"raid" end
  return GetNumSubgroupMembers and GetNumSubgroupMembers() or 0,"party"
end

function Net:Who()
  local api=C_FriendList or {}
  local count,info=api.GetNumWhoResults or GetNumWhoResults,api.GetWhoInfo or GetWhoInfo
  if not count or not info then return end
  local n=count()
  if ns.IsSecret(n) or type(n)~="number" then return end
  local only
  for i=1,math.min(n,50) do
    local name,guild=info(i)
    if not ns.IsSecret(name) and type(name)=="table" then
      guild,name=name.fullGuildName or name.guildName or name.guild,name.fullName or name.name
    end
    if not ns.IsSecret(name) and type(name)=="string" and name~="" then
      local key=Names.Key(name)
      self.who[key]=nil
      if partner(guild) then
        self.who[key]={name=Names.Normalize(name),guild=guild,expires=GetTime()+300}
        if n==1 then only=Names.Normalize(name) end
      end
    end
  end
  return only
end

-- Never issue a Who query or change Blizzard's routing. Keep a short-lived
-- record of guilds WoW shows us, including before a portrait menu opens.
function Net:Observe(unit)
  if not S.Allowed() or not UnitName or not GetGuildInfo then return end
  local first,last=UnitName(unit)
  if ns.IsSecret(first) or ns.IsSecret(last) or not first then return end
  local name=Names.FromUnit(first,last)
  if name=="" or member(name) then return end
  local guild=GetGuildInfo(unit)
  if ns.IsSecret(guild) or not guild then return end
  local key=Names.Key(name)
  self.who[key]=partner(guild) and {name=name,guild=guild,expires=GetTime()+300} or nil
end

function Net:QueryPartners()
  if self.room or self.joining or not self:Ready() then return end
  local batch={}
  self.discovery=batch
  local count=0
  for _,proof in pairs(self.who) do
    local name=proof.name
    if name and proof.expires>GetTime() and partner(proof.guild) and count<50 then
      C_Timer.After(count*0.2,function()
        if self.discovery==batch and not self.room and not self.joining and self:Ready() and self:Remote(name) then
          self:Deliver("Q","WHISPER",name)
        end
      end)
      count=count+1
    end
  end
end

function Net:ObservePlayers()
  if not UnitName then return end
  self:Observe("target")
  self:Observe("focus")
  self:Observe("mouseover")
  for _,task in pairs(self.verify) do task.check() end
end

-- Only hold one offer per sender. Neither a whisper nor an invite is proof
-- of guild membership. Verify both ends independently before using it.
function Net:Verify(name,line)
  if #name>64 or name:find('[%c|",;]') then return false end
  local key=Names.Key(name)
  local total=0
  for _ in pairs(self.verify) do total=total+1 end
  local prior=self.verify[key]
  if prior and line and prior.line then
    local id,epoch=line:match("^I (%x+) v4 (%d+) ")
    local old,previous=prior.line:match("^I (%x+) v4 (%d+) ")
    if epoch and previous and (old~=id or tonumber(epoch)>tonumber(previous)) then prior.line=line end
    return true
  end
  if total>=8 or prior then return false end
  local task={name=name,line=line,room=self.room}
  self.verify[key]=task
  local function check()
    if self.verify[key]~=task then return end
    if self.room~=task.room or not self:Ready() or self.joining or self.room and self.room.game then
      self.verify[key]=nil
    elseif self:Remote(name) or member(name) then
      self.verify[key]=nil
      if line then self:Receive(task.line,name)
      elseif not self:Invite(name) then S.Notify("Table changed. Invite again.") end
    end
  end
  task.check=check
  C_Timer.After(22,function()
    if self.verify[key]==task then
      self.verify[key]=nil
      if not line then S.Notify("Could not verify "..displayed(name)..". Join the same party and retry.") end
    end
  end)
  C_Timer.After(10.1,check)
  check()
  return true
end

function Net:WhoUpdated()
  if not S.Allowed() then return end
  self:Who()
  for _,task in pairs(self.verify) do task.check() end
  if self.finding and GetTime()<self.finding and not self.room and not self.joining then
    self:QueryPartners()
  end
end

function Net:Remote(name)
  if member(name) then return false end
  local key=Names.Key(name)
  local count,kind=groupSize()
  for i=1,count do
    local unit=kind..i
    if Names.Same(Names.FromUnit(UnitName(unit)),name) then
      local guild=GetGuildInfo(unit)
      if not ns.IsSecret(guild) and guild then return partner(guild) end
    end
  end
  local proof=self.who[key]
  return proof and proof.expires>GetTime() and partner(proof.guild) or false
end

function Net:Deliver(text,channel,target)
  if not self:Ready() or #text>250 then return false end
  local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
  local ok,code = pcall(send,PREFIX,text,channel,target and Names.ToServer(target))
  return ok and code ~= false and (type(code)~="number" or code==0)
end

function Net:Send(text,target)
  local room=self.room or self.joining
  if not target and room and not self:Hosting() then target=room.host end
  if target then
    if not member(target) then return self:Remote(target) and self:Deliver(text,"WHISPER",target) end
    if self:Deliver(text,"WHISPER",target) then return true end
    -- Never broadcast an invitation or targeted dismissal.
    if text:match("^[IXYNC] ") then return false end
  end
  if not target and self:Hosting() and text:match("^[DBPX] ") then
    local locals,ok={},true
    local function route(name)
      if member(name) then locals[#locals+1]=name
      elseif self:Remote(name) and not self:Deliver(text,"WHISPER",name) then ok=false end
    end
    for i=2,#room.names do route(room.names[i]) end
    for _,name in pairs(room.watchers) do route(name) end
    if text:sub(1,1)=="X" then
      for _,name in pairs(room.invited) do
        if not member(name) and not seat(room,name) and not room.watchers[Names.Key(name)] then self:Send(text,name) end
      end
    elseif #locals<=2 then
      for _,name in ipairs(locals) do
        if not self:Deliver(text,"WHISPER",name) then return self:Deliver(text,"GUILD") and ok end
      end
      return ok
    end
    return self:Deliver(text,"GUILD") and ok
  end
  return self:Deliver(text,"GUILD")
end

function Net:Clear(msg)
  self.verify,self.accepted={},nil
  self.finding,self.discovery=nil,nil
  if hosted==self then hosted=nil end
  self.room,self.joining,self.parts,self.waiting = nil,nil,nil,nil
  self.paused,self.watching,self.doubleAccepted,self.doubleOffered=nil,nil,nil,nil
  self.ads = {}
  self.changed("clear",msg)
end

function Net:Check()
  if not S.Allowed() then self:Clear("Gaming requires guild membership."); return false end
  if not self:Ready() then return false end
  if self.room then
    -- The host verifies every seat. A guest only exchanges messages with
    -- the verified host and may not have the other guild's roster.
    for _,name in ipairs(self:Hosting() and self.room.names or {self.room.host}) do
      if not member(name) and not self:Remote(name) then
        if self.who[Names.Key(name)] then
          if not self.paused then
            self.paused=true
            self.changed("error","Paused. Join the same party, then click Sync.")
          end
          return false
        end
        if self:Hosting() then self:Send("X "..self.room.id) end
        self:Clear("Guild check failed. Join the same party and try again.")
        return false
      end
    end
  end
  self.paused=nil
  return true
end

function Net:Find()
  if self.room or self.joining then return end
  if not self:Check() then return self.changed("error","Waiting for Mytikas guild data or addon messaging.") end
  for id,ad in pairs(self.ads) do if not ad.invited then self.ads[id]=nil end end
  self:List()
  self.changed("list")
  if not self:Send("Q") then self.changed("error","Guild messaging unavailable. Try again.") end
  local count,kind=groupSize()
  if count>0 then self:Deliver("Q",kind=="raid" and "RAID" or "PARTY") end
  self.finding=GetTime()+20
  if GetTime()>=(self.nextPartnerQuery or 0) then
    self.nextPartnerQuery=GetTime()+5
    self:QueryPartners()
  end
end

function Net:FindWho()
  if self.room or self.joining or not self:Check() then return end
  local host=self:Who()
  if not host then return self.changed("error","Use /who to find just the other guild's host.") end
  self.changed("list")
  if not self:Send("Q",host) then self.changed("error","Could not reach the host.") end
end

function Net:List()
  local list = {}
  for id,ad in pairs(self.ads) do
    if GetTime()-ad.at>60 or not (member(ad.host) or self:Remote(ad.host)) then self.ads[id]=nil
    else list[#list+1]=ad end
  end
  table.sort(list,function(a,b) return a.host<b.host end)
  return list
end

function Net:Advertise(target,invite)
  local r=self.room
  local op=invite and "I" or (r.game or #r.names>=limits[r.mode]) and "W" or "A"
  -- The version field makes earlier gold and fixed-stake clients ignore this lobby.
  return self:Send(table.concat({op,r.id,"v4",r.epoch,r.mode,ruleCode[r.rule],r.cap,r.lives,#r.names,r.stake}," "),target)
end

local function hasSeat(net,name)
  local room=net.room
  return net:Hosting() and not room.game and #room.names<limits[room.mode] and not seat(room,name)
end

-- Bind a menu click to the lobby the player saw, even if another opens later.
function S.RosterInvite(name)
  if not hosted or type(name)~="string" then return end
  if not hosted:Ready() then return nil,"Summit Roll is waiting for guild data or addon messaging." end
  name=Names.Normalize(name)
  local net,room=hosted,hosted.room
  if not room or not net:Hosting() then return end
  if room.game then return nil,"The match has already started. Open a new table to invite players." end
  if seat(room,name) then return nil,"That player is already seated." end
  if #room.names>=limits[room.mode] then return nil,"Your Summit Roll table is full." end
  if name=="" then return end
  return function()
    local memberNow=ns.Roster.Find(name)
    if net.room~=room or memberNow and not memberNow.online then return S.Notify("Table changed or player offline.") end
    local ok,reason=net:Invite(name)
    if not ok then S.Notify(reason or "Invite not sent. Check the table or retry after 10 seconds.") end
  end
end

function Net:Invite(name)
  local r=self.room
  if type(name)~="string" or not self:Hosting() or not self:Check() then return false end
  name=Names.Normalize(name)
  if name=="" or not hasSeat(self,name) then return false end
  if not member(name) and not self:Remote(name) then
    if not self:Verify(name) then return false,"Check the name or wait for verification." end
    S.Notify("Waiting for guild verification. Join a party with "..displayed(name).." to send automatically.")
    return true
  end
  local key=Names.Key(name)
  if GetTime()<(self.nextInvite[key] or 0) then return false end
  if not self:Advertise(name,true) then return false end
  self.nextInvite[key]=GetTime()+10
  r.invited[key]=name
  r.expires[key]=GetTime()+60
  local token={}
  r.pendingInvites[key]=token
  S.Notify("Invitation sent to "..displayed(name)..".")
  C_Timer.After(25,function()
    if self.room==r and not r.game and r.pendingInvites[key]==token and not seat(r,name) then
      r.pendingInvites[key]=nil
      S.Notify("No reply from "..displayed(name)..". Check both players have 3.1.4 and try grouping up.")
    end
  end)
  return true
end

-- Fragments share a monotonically increasing revision. Apply a complete
-- snapshot at once, so dropped, late or reordered packets cannot mix turns.
local function audience(r)
  local list={}
  for _,name in pairs(r.watchers or {}) do list[#list+1]=name end
  table.sort(list)
  return list
end

function Net:People(party)
  if not party then return self.room and audience(self.room) or {} end
  local list={}
  local count,kind=groupSize()
  for i=1,count do
    local first,last=UnitName(kind..i)
    if not ns.IsSecret(first) and not ns.IsSecret(last) and first then
      local name=Names.FromUnit(first,last)
      if name~="" and not Names.Same(name,ns.PlayerName()) then list[#list+1]=name end
    end
  end
  return list
end

function Net:Pending(name)
  local r=self.room
  return r and not r.game and r.pending[Names.Key(name)]
end

function Net:Configure(mode,rule,cap,lives,stake)
  local r=self.room
  if not self:Hosting() or r.game and not r.game.winner or not self:Check()
      or not valid(mode,rule,cap,lives) or #r.names>limits[mode]
      or type(stake)~="number" or stake%1~=0 or stake<0 or stake>99999 then return false end
  if not r.game and r.mode==mode and r.rule==rule and r.cap==cap and r.lives==lives and r.stake==stake then return true end
  r.mode,r.rule,r.cap,r.lives,r.stake=mode,rule,cap,lives,stake
  r.game,r.round,r.originalWinner,r.epoch,r.pending=nil,0,nil,r.epoch+1,{}
  r.sequence=0
  self.doubleOffered,self.doubleAccepted=nil,nil
  for i=2,#r.names do r.pending[Names.Key(r.names[i])]=true end
  self:Publish()
  self:Advertise()
  for key,name in pairs(r.invited) do
    if not seat(r,name) and not r.watchers[key] and hasSeat(self,name) and GetTime()<(r.expires[key] or 0) then
      self:Advertise(name,true)
    end
  end
  return true
end

function Net:Accept()
  local r=self.room
  if self.watching or self:Hosting() or not self:Pending(ns.PlayerName()) or not self:Check() then return end
  self.accepted=r.epoch
  if not self:Send("C "..r.id.." "..r.epoch.." "..r.stake) then
    self.accepted=nil
    self.changed("error","Confirmation failed. Try again.")
  end
end

function Net:Publish(target)
  local r=self.room
  r.rev=r.rev+1
  local wire=S.Encode(r)
  local flags={}
  for i,name in ipairs(r.names) do flags[i]=r.pending[Names.Key(name)] and "1" or "0" end
  if wire then wire=r.epoch..";"..table.concat(flags)..";"..table.concat(audience(r),",")..";"..wire end
  if not wire or #wire>8000 then return self.changed("error","Could not sync the table.") end
  local total=math.ceil(#wire/200)
  local ok=true
  for i=1,total do
    local header=table.concat({r.originalWinner and "B" or "D",r.id,r.rev,i,total,""}," ")
    if r.originalWinner then header=header..seat(r,r.originalWinner).." " end
    if not self:Send(header..wire:sub((i-1)*200+1,i*200),target) then ok=false end
  end
  self.changed("state",not ok and "Update delayed. Click Sync to resend." or nil)
end

function Net:Host(mode,rule,cap,lives,stake)
  if self.room or self.joining or not valid(mode,rule,cap,lives) then return end
  stake=stake or 0
  if type(stake)~="number" or stake%1~=0 or stake<0 or stake>99999 then return end
  if not self:Check() then return self.changed("error","Waiting for Mytikas guild data or addon messaging.") end
  local me=ns.PlayerName()
  local id=("%x%06x"):format(time(),math.random(0,16777215))
  self.room={id=id,host=me,names={me},mode=mode,rule=rule,cap=cap,lives=lives,stake=stake,round=0,rev=0,
    watchers={},invited={},pendingInvites={},syncAt={},epoch=1,pending={},expires={}}
  if not self:Advertise() then return self:Clear("Could not open table. Try again.") end
  hosted=self
  self.finding=nil
  self:ObservePlayers()
  self.changed("state")
end

local function enter(self,ad,accepted,watch)
  if not self:Check() or self.room or self.joining or not ad or self.ads[ad.id]~=ad
      or not watch and (ad.watchOnly or ad.stake~=(accepted or 0))
      or not (member(ad.host) or self:Remote(ad.host)) or GetTime()-ad.at>60 then return end
  self.watching=watch
  self.joining=ad
  self.accepted=not watch and ad.epoch or nil
  self.changed("waiting",watch and "Connecting to watch..." or "Joining the table...")
  if not self:Send(watch and "T "..ad.id or "J "..ad.id.." "..ad.epoch.." "..ad.stake) then return self:Clear("Could not join. Try again.") end
  C_Timer.After(8,function()
    if self.joining==ad then
      self:Send("L "..ad.id)
      self:Clear("No answer. Find tables again.")
    end
  end)
end

function Net:Join(ad,accepted) enter(self,ad,accepted) end
function Net:Watch(ad) enter(self,ad,nil,true) end

function Net:Leave()
  local r=self.room or self.joining
  if r then self:Send((self:Hosting() and "X " or "L ")..r.id) end
  self:Clear()
end

function Net:Kick(index)
  if not self:Check() or not self:Hosting() or self.room.game or index==1 or not self.room.names[index] then return end
  local removed=table.remove(self.room.names,index)
  self.room.pending[Names.Key(removed)]=nil
  self.room.invited[Names.Key(removed)]=nil
  if not self:Send("X "..self.room.id,removed) and member(removed) then
    self:Deliver("K "..self.room.id.." "..removed,"GUILD")
  end
  self:Publish()
  self:Advertise()
end

function Net:Move(index,delta)
  local r=self.room
  if not self:Hosting() or r.game or not self:Check() or index==1 or not r.names[index] or type(delta)~="number" then return end
  local dest=index+delta
  if dest<=1 or dest==index or not r.names[dest] then return end
  table.insert(r.names,dest,table.remove(r.names,index))
  self:Publish()
end

function Net:Shuffle()
  local r=self.room
  if not self:Hosting() or r.game or #r.names<3 or not self:Check() then return end
  for i=#r.names,3,-1 do
    local j=math.random(2,i)
    r.names[i],r.names[j]=r.names[j],r.names[i]
  end
  self:Publish()
end

local function start(self,double)
  local r=self.room
  local first=r.game and r.game.first%#r.names+1 or 1
  local game=S.New(r.names,r.mode,r.rule,r.cap,r.lives,first)
  if not game then return end
  if double then r.originalWinner=r.game.winner end
  game.stake=r.stake
  r.sequence=(r.sequence or 0)+1
  r.game,r.round=game,r.sequence
  self:Advertise()
  self:Publish()
end

function Net:Begin()
  if not self:Check() or not self:Hosting() then return end
  local r=self.room
  if next(r.pending) then return self.changed("error","Waiting for everyone to confirm the new settings.") end
  if r.game and (not r.game.winner or r.stake>0) then return end
  start(self)
end

local function vote(r)
  if r and r.mode=="Duel" and r.stake>0 and r.round==1 and r.game and r.game.winner then
    return table.concat({r.epoch,r.stake,r.game.rolls,seat(r,r.game.winner)}," ")
  end
end

function Net:Double()
  if self.watching or not self:Check() then return end
  local r=self.room
  local terms=vote(r)
  if not terms then return end
  if self:Hosting() and self.doubleOffered then
    self.doubleAccepted=true
    return start(self,true)
  end
  if not self:Send("V "..r.id.." "..terms,self:Hosting() and r.names[2] or r.host) then
    return self.changed("error","Could not send agreement. Retry.")
  end
  self.doubleAccepted=true
  self.changed("state","Double or nothing accepted. Waiting for the other player.")
end

function Net:Advance(actor,round,rolls)
  if not self:Hosting() then return end
  local r=self.room
  local g=r.game
  if not g or g.winner or r.round~=round or g.rolls~=rolls or seat(r,actor)~=g.turn then return end
  local value=S.Random(g)
  if not S.Play(g,actor,value,S.Range(g)) then return end
  -- Large tables replay a single authoritative roll between checkpoints.
  if #r.names>8 and not g.winner and g.rolls%20~=0 then
    r.rev=r.rev+1
    local ok=self:Send(table.concat({"P",r.id,r.rev,r.round,g.rolls,value}," "))
    self.changed("state",not ok and "Update delayed. Click Sync to resend." or nil)
  else self:Publish() end
end

function Net:Roll()
  if self.watching or not self:Check() or self.waiting then return end
  local r=self.room
  local g=r and r.game
  if not g or g.winner or seat(r,ns.PlayerName())~=g.turn then return end
  if self:Hosting() then return self:Advance(ns.PlayerName(),r.round,g.rolls) end
  local token={}
  self.waiting=token
  self.changed("waiting","Waiting for the host's roll...")
  if not self:Send(("R %s %d %d"):format(r.id,r.round,g.rolls)) then
    self.waiting=nil
    return self.changed("error","Roll request failed. Try again.")
  end
  C_Timer.After(5,function()
    if self.waiting==token then
      self.waiting=nil
      self:Sync()
      self.changed("error","Checking the turn. Retry if needed.")
    end
  end)
end

function Net:Sync()
  if not self:Check() or not self.room then return end
  if self:Hosting() then
    self:ObservePlayers()
    if not self.room.game then self:Advertise() end
    self:Publish()
  elseif not self:Send("S "..self.room.id) then self.changed("error","Sync failed. Try again.") end
end

function Net:ReceiveState(sender,id,body,double)
  local old=self.room or self.joining
  if not old or id~=old.id or not Names.Same(old.host,sender) or self:Hosting() then return end
  local revision,i,total,chunk=body:match("^(%d+) (%d+) (%d+) (.+)$")
  revision,i,total=tonumber(revision),tonumber(i),tonumber(total)
  if not revision or revision>1e9 or revision<=(old.rev or 0) or i<1 or i>total or total>40 then return end
  local winner
  if double then winner,chunk=chunk:match("^([12]) (.+)$") end
  if not chunk or #chunk>200 then return end
  local parts=self.parts
  if parts and parts.rev>revision then return end
  if not parts or parts.rev~=revision then
    parts={rev=revision,total=total,winner=winner}
    self.parts=parts
  end
  if parts.total~=total or parts.winner~=winner then return end
  parts[i]=chunk
  for j=1,total do if not parts[j] then return end end
  self.parts=nil
  local epoch,flags,watchers,wire=table.concat(parts,"",1,total):match("^(%d+);([01]+);([^;]*);(.+)$")
  epoch=tonumber(epoch)
  if not epoch or epoch<old.epoch or epoch>1e9 or watchers:find("[%c|]") then return end
  local r=S.Decode(wire,function(name)
    return name~="" and name==Names.Normalize(name) and not name:find("[%c|]")
  end)
  if not r or not Names.Same(r.names[1],sender) or #flags~=#r.names then return end
  r.epoch,r.pending,r.watchers=epoch,{},{}
  for i,name in ipairs(r.names) do if flags:sub(i,i)=="1" then r.pending[Names.Key(name)]=true end end
  for name in watchers:gmatch("[^,]+") do
    if #name>64 or seat(r,name) then return end
    r.watchers[Names.Key(name)]=name
  end
  local revised=epoch>old.epoch
  if revised and not self.watching and (r.game or old.game and not old.game.winner) then return end
  if not self.watching and self.accepted~=epoch then
    if r.game then return end
    r.pending[Names.Key(ns.PlayerName())]=true
  end
  if double then
    if r.mode~="Duel" or r.round~=2 or r.stake==0 then return end
    r.originalWinner=r.names[tonumber(winner)]
  end
  local locked=r.stake>0 and not self.watching
  local agreed=double and self.doubleAccepted and
    (old.originalWinner==r.originalWinner or vote(old) and old.game.winner==r.originalWinner)
  if not revised and (r.stake~=old.stake or r.mode~=old.mode or r.rule~=old.rule or r.lives~=old.lives or r.cap~=old.cap
    or locked and (double and not agreed or not double and (r.round>1 or old.game and old.round~=r.round)
        or old.game and old.round==r.round and (not r.game or r.game.rolls<old.game.rolls
        or old.game.winner and old.game.winner~=r.game.winner))) then
    return self:Clear("The table terms changed. Rejoin to accept.")
  end
  if self.watching then
    if seat(r,ns.PlayerName()) then return self:Clear("Spectators cannot take a seat.") end
    if r.game then r.game.recorded=true end
  elseif not seat(r,ns.PlayerName()) then
    if self.room then self:Clear("You are no longer seated.") end
    return
  end
  r.host,r.id,r.rev=sender,id,revision
  self.room,self.joining,self.waiting=r,nil,nil
  if revised then
    self.doubleOffered,self.doubleAccepted=nil,nil
    if not self.watching then S.Notify("Table changed: "..S.Biscuits(r.stake).." each. Confirm in Gaming or leave.") end
  end
  self.changed("state")
end

function Net:ReceiveRoll(sender,id,body)
  local r=self.room
  if not r or id~=r.id or not Names.Same(sender,r.host) or self:Hosting() then return end
  local rev,round,rolls,value=body:match("^(%d+) (%d+) (%d+) (%d+)$")
  rev,round,rolls,value=tonumber(rev),tonumber(round),tonumber(rolls),tonumber(value)
  if not rev or rev<=r.rev or rev>1e9 then return end
  local g=r.game
  if g and r.round==round and g.rolls+1==rolls and S.Play(g,r.names[g.turn],value,S.Range(g)) then
    r.rev,self.waiting=rev,nil
    if self.parts and self.parts.rev<=rev then self.parts=nil end
    self.changed("state")
  elseif GetTime()>=(r.recoverAt or 0) then
    r.recoverAt=GetTime()+1
    self:Sync()
  end
end

function Net:Receive(line,sender)
  if line=="Q" then
    if self:Hosting() and GetTime()>=(self.nextAd[sender] or 0) then
      self.nextAd[sender]=GetTime()+0.5
      self:Advertise(sender)
    end
    return
  end
  local op,id,body=line:match("^(%u) (%x+) ?(.*)$")
  if not id or #id>20 then return end
  local r=self.room
  if (op=="A" or op=="I" or op=="W") and not r and not self.joining then
    local epoch,mode,code,cap,lives,count,stake=body:match("^v4 (%d+) (%a+) ([UAC7HPD]) (%d+) ([123]) (%d+) (%d+)$")
    epoch=tonumber(epoch)
    if not epoch or epoch<1 or epoch>1e9 or self.ads[id] and self.ads[id].epoch>epoch then return end
    cap,count,stake=tonumber(cap),tonumber(count),tonumber(stake)
    local rule=code and ruleName[code]
    if not stake or stake>99999 then return end
    if (mode~="Duel" and mode~="Teams" and mode~="Table") or not rule then return end
    if count<1 or count>limits[mode] or (mode=="Duel" and op=="A" and count~=1)
      or (rule=="Sudden Death" and mode~="Table") or (cap~=100 and cap~=1000 and cap~=10000) then return end
    for key,ad in pairs(self.ads) do if Names.Same(ad.host,sender) then self.ads[key]=nil end end
    local ad={id=id,host=sender,mode=mode,rule=rule,cap=cap,lives=tonumber(lives),count=count,stake=stake,at=GetTime()}
    if op=="W" then ad.watchOnly=true end
    self.ads[id]=ad
    ad.epoch=epoch
    if op=="I" then
      if count>=limits[mode] then self.ads[id]=nil;return end
      ad.invited=true
      self.changed("invite",nil,ad)
    else self.changed("list") end
  elseif op=="K" then
    local old=r or self.joining
    if old and old.id==id and Names.Same(sender,old.host) and Names.Same(body,ns.PlayerName()) then
      self:Clear("You were removed from the table.")
    end
  elseif op=="F" or op=="X" then
    local ad=self.ads[id]
    if ad and Names.Same(ad.host,sender) then self.ads[id]=nil; self.changed("list") end
    local old=r or self.joining
    if op=="X" and old and old.id==id and Names.Same(old.host,sender) then self:Clear("The host closed the table.") end
  elseif op=="D" or op=="B" then
    self:ReceiveState(sender,id,body,op=="B")
  elseif op=="P" then
    -- Incremental rolls for large tables; ReceiveRoll verifies the host and turn.
    self:ReceiveRoll(sender,id,body)
  elseif op=="V" and r and id==r.id and not self:Hosting() then
    -- The host accepted first; only this seated player's exact terms count.
    local index=seat(r,ns.PlayerName())
    if Names.Same(sender,r.host) and index and index>1 and vote(r)==body then
      self.doubleOffered=true
      self.changed("state","Double or nothing offered. Click it to accept.")
    end
  elseif r and id==r.id and self:Hosting() then
    local index=seat(r,sender)
    local key=Names.Key(sender)
    if op=="Y" and body=="" and r.pendingInvites[key] and not r.game then
      r.pendingInvites[key]=nil
      S.Notify(displayed(sender).." received the invitation.")
    elseif op=="C" and index and index>1 and not r.game and body==r.epoch.." "..r.stake then
      r.pending[key]=nil
      self:Publish()
    elseif op=="N" and not index and body==tostring(r.epoch) then
      r.invited[key],r.pendingInvites[key]=nil,nil
    elseif op=="J" and body==r.epoch.." "..r.stake and not r.game and not index and #r.names<limits[r.mode] then
      r.pendingInvites[key]=nil
      r.names[#r.names+1]=sender
      r.watchers[key]=nil
      self:Publish()
      self:Advertise()
    elseif op=="T" and not index and not r.watchers[key] and #audience(r)<40 and #sender<=64 and not sender:find("[,;|%c]") then
      r.watchers[key]=sender
      self:Publish()
    elseif op=="V" and index and index>1 and vote(r)==body then
      if self.doubleAccepted then return start(self,true) end
      self.doubleOffered=true
      self.changed("state","Double or nothing offered. Click it to accept.")
    elseif op=="L" and r.watchers[key] then
      r.watchers[key]=nil
      self:Publish()
    elseif op=="S" and (r.watchers[key] or index and index>1) and GetTime()>=(self.nextSync or 0) then
      self.nextSync=GetTime()+1
      self:Publish()
    elseif index and index>1 then
      if op=="L" then
        r.invited[key]=nil
        if r.stake>0 and r.game then
          self:Send("X "..r.id)
          return self:Clear("The table closed when a player left.")
        end
        table.remove(r.names,index)
        r.pending[key]=nil
        r.game,r.round=nil,0
        self:Publish()
        self:Advertise()
      elseif op=="R" then
        local round,rolls=body:match("^(%d+) (%d+)$")
        self:Advance(sender,tonumber(round),tonumber(rolls))
      end
    end
  end
end

function S.Network(changed)
  local register=C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
  local ok,result=pcall(register,PREFIX)
  local net=setmetatable({ads={},who={},nextAd={},nextInvite={},allowed=S.Allowed(),changed=changed,registered=ok and result~=false},Net)
  local f=CreateFrame("Frame")
  net.verify={}
  f:RegisterEvent("CHAT_MSG_ADDON")
  f:RegisterEvent("PLAYER_GUILD_UPDATE")
  f:RegisterEvent("GUILD_ROSTER_UPDATE")
  f:RegisterEvent("PLAYER_LOGOUT")
  f:RegisterEvent("WHO_LIST_UPDATE")
  f:RegisterEvent("PLAYER_TARGET_CHANGED")
  f:RegisterEvent("PLAYER_FOCUS_CHANGED")
  f:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
  f:RegisterEvent("GROUP_ROSTER_UPDATE")
  f:SetScript("OnEvent",function(_,event,prefix,line,channel,from)
    if event=="PLAYER_TARGET_CHANGED" or event=="PLAYER_FOCUS_CHANGED" or event=="UPDATE_MOUSEOVER_UNIT" or event=="GROUP_ROSTER_UPDATE" then
      net:ObservePlayers()
      return
    end
    if event=="WHO_LIST_UPDATE" then
      net:WhoUpdated()
      return
    elseif event=="PLAYER_LOGOUT" then
      if net.room or net.joining then net:Leave() end
      return
    end
    if event~="CHAT_MSG_ADDON" then
      local allowed=S.Allowed()
      if net.room or net.joining or not allowed and net.allowed~=false then net:Check() end
      if net.allowed~=allowed then net.changed("access") end
      net.allowed=allowed
      return
    end
    if ns.IsSecret(prefix) or prefix~=PREFIX or ns.IsSecret(channel)
      or ns.IsSecret(line) or type(line)~="string" or #line>250 or ns.IsSecret(from)
      or type(from)~="string" or not S.Allowed() or not net:Check() then return end
    local sender=Names.Normalize(from)
    if sender=="" or Names.Same(sender,ns.PlayerName()) then return end
    if channel~="WHISPER" and line:match("^[IY] ") then return end
    if channel=="GUILD" then
      if member(sender) then net:Receive(line,sender) end
    elseif channel=="WHISPER" or (line=="Q" and (channel=="PARTY" or channel=="RAID")) then
      -- Targeted sends whisper even to guildmates; trust the local roster for them.
      if member(sender) or net:Remote(sender) then net:Receive(line,sender)
      elseif channel=="WHISPER" and line:match("^I %x+ v4 ") and not net.room and not net.joining then
        net:Verify(sender,line)
      end
    end
  end)
  return net
end
