-- ===========================================================================
-- Mytikas 2.0 - Whitepaper.lua
-- The UI framework, written first-class for this addon. Every visible piece
-- is drawn by us on PLAIN frames: flat paper, the guild mountain's contour
-- lines, hairline edges and ink text. No game template is used for anything
-- visible, so there is no chrome to fight and nothing to strip.
--
-- Lessons from 1.x baked in here:
--   * every button calls RegisterForClicks (this client drops clicks otherwise)
--   * a button's label is our own FontString wired with SetFontString
--   * textures have no SetThickness - a hairline is four 1px strips
--   * one flat texture per surface, never sliced, never texcoord'd
-- ===========================================================================

local ADDON, MtkAddon = ...
_G.Mytikas = MtkAddon
-- KoS.lua reads this flag: the window owns the KoS on/off switch
-- (MytikasDB.kosEnabled) and the one minimap button.
MytikasLoaded = true

-- ---------------------------------------------------------------- theme
MtkAddon.PAPER = { 0.043, 0.071, 0.118 }
MtkAddon.INK = { 0.965, 0.933, 0.841 }
MtkAddon.BADGE = { 0.690, 0.506, 0.251 }
MtkAddon.SUB = { 0.745, 0.800, 0.855 }
MtkAddon.SOFT = { 0.680, 0.741, 0.816 }
MtkAddon.HAIR = { 0.565, 0.451, 0.290 }
MtkAddon.CARD = { 0.071, 0.125, 0.196 }
MtkAddon.ONINK = { 0.035, 0.059, 0.098 }
MtkAddon.LIVE = { 0.250, 0.650, 0.300 }
local gold = { 0.929, 0.761, 0.478 }
MtkAddon.PAPER_ART = "Interface\\AddOns\\Mytikas\\Media\\paper-topo-dark"
MtkAddon.LOGO_ART  = "Interface\\AddOns\\Mytikas\\Media\\mytikas-logo"
MtkAddon.WORDMARK_ART = "Interface\\AddOns\\Mytikas\\Media\\mytikas-wordmark-dark"
MtkAddon.PILL_ON = "Interface\\AddOns\\Mytikas\\Media\\pill-on-dark"
MtkAddon.PILL_OFF = "Interface\\AddOns\\Mytikas\\Media\\pill-off-dark"
MtkAddon.BODY_FONT = "Interface\\AddOns\\Mytikas\\Media\\Fonts\\mytikasInterMedium.ttf"
MtkAddon.BOLD_FONT = "Interface\\AddOns\\Mytikas\\Media\\Fonts\\mytikasInterBold.ttf"

-- ---------------------------------------------------------------- fonts
-- A font file this client refuses must never kill the window build. Probe
-- each candidate ONCE on a throwaway FontString: SetFont must succeed AND
-- GetFont must echo the path back. First winner wins; client faces are the
-- fallback. This is also the diagnostic for "the font did not load".
MtkAddon.fontUsed = nil
do
	local probeHost = CreateFrame("Frame", nil, UIParent)
	probeHost:Hide()
	local probe = probeHost:CreateFontString(nil, "OVERLAY")
	local function normPath(s)
		s = tostring(s or ""):lower():gsub("/", "\\")
		return (s:gsub("%.ttf$", ""))
	end
	local function fontWorks(path)
		if not probe or not probe.SetFont then return false end
		local ok, loaded, width = pcall(function()
			probe:SetFont(path, 12)
			probe:SetText("Ag")
			local w = probe.GetStringWidth and probe:GetStringWidth() or nil
			return probe:GetFont(), w
		end)
		if not ok or type(loaded) ~= "string" or loaded == "" then return false end
		local lowPath = path:lower()
		local want = lowPath:match("([%w_]+)%.ttf$") or lowPath:match("([%w_]+)$")
		if not want then return false end
		if normPath(loaded):find(want, 1, true) == nil then return false end
		-- a face that measured nothing did not really load
		if type(width) == "number" and width <= 0 then return false end
		return true
	end
	local function pick(candidates)
		for i = 1, #candidates do
			if fontWorks(candidates[i]) then return candidates[i] end
		end
		return nil
	end
	local body = pick({ "Interface\\AddOns\\Mytikas\\Media\\Fonts\\mytikasInterMedium.ttf", "Interface\\AddOns\\Mytikas\\Media\\Fonts\\mytikasInterMedium", "Fonts\\FRIZQT__.TTF" })
	local bold = pick({ "Interface\\AddOns\\Mytikas\\Media\\Fonts\\mytikasInterBold.ttf", "Interface\\AddOns\\Mytikas\\Media\\Fonts\\mytikasInterBold", "Fonts\\2002B.TTF" })
	if body then MtkAddon.BODY_FONT = body end
	if bold then MtkAddon.BOLD_FONT = bold end
	MtkAddon.fontUsed = bold or body
	probeHost:SetParent(nil)
end

-- ---------------------------------------------------------------- chat
function MtkAddon.Say(msg)
	local line = "|cffffffffMytikas|r: " .. tostring(msg)
	if MtkAddon.HoldLocal and MtkAddon.HoldLocal(line) then return end
	if DEFAULT_CHAT_FRAME then
		pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, line)
	end
end

-- A tooltip helper: hover any control and it says what the click does.
function MtkAddon.Tip(b, title, ...)
	if not b then return end
	local lines = { ... }
	b:SetScript("OnEnter", function(self)
		if type(GameTooltip) ~= "table" then return end
		pcall(function()
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(title, 1, 1, 1)
			for i = 1, #lines do
				if lines[i] then GameTooltip:AddLine(lines[i], 0.92, 0.93, 0.95, true) end
			end
			GameTooltip:Show()
		end)
	end)
	b:SetScript("OnLeave", function()
		if type(GameTooltip) == "table" then pcall(GameTooltip.Hide, GameTooltip) end
	end)
end

-- ---------------------------------------------------------------- text
-- An ink-on-paper label with an exact size, so nothing depends on the game's
-- gold template faces. Bold is the DEFAULT: the mockups were drawn entirely
-- in Arial Narrow Bold, and that is the look the guild approved.
function MtkAddon.Label(parent, size, text, r, g, b, justify, layer, bold)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	if bold == nil then bold = true end
	-- small text gets a lift: the client rasterises tiny sizes thin and soft,
	-- and the guild asked for larger, easier-to-read text
	if size and size <= 10 then size = size + 2
	elseif size and size <= 12 then size = size + 1 end
	-- plain rendering: MONOCHROME aliasing read as bitmap at these sizes
	local fontPath = bold and MtkAddon.BOLD_FONT or MtkAddon.BODY_FONT
	if not pcall(fs.SetFont, fs, fontPath, size or 12) then
		-- a face this client refuses must never kill the page build
		pcall(fs.SetFont, fs, bold and "Fonts\\2002B.TTF" or "Fonts\\FRIZQT__.TTF", size or 12)
	end
	if type(fs.SetLineSpacing) == "function" then pcall(fs.SetLineSpacing, fs, 2) end
	fs:SetJustifyH(justify or "LEFT")
	if text then fs:SetText(text) end
	if r then
		fs:SetTextColor(r, g, b)
	else
		fs:SetTextColor(MtkAddon.INK[1], MtkAddon.INK[2], MtkAddon.INK[3])
	end
	return fs
end

-- ---------------------------------------------------------------- surfaces
-- Four 1px strips along a frame's edges (textures have no SetThickness).
function MtkAddon.HairEdges(f, colour, level)
	local c = colour or MtkAddon.HAIR
	local edges = {
		{ "TOPLEFT", "TOPRIGHT", 0, 0, 0, -1 },
		{ "BOTTOMLEFT", "BOTTOMRIGHT", 0, 1, 0, 0 },
		{ "TOPLEFT", "BOTTOMLEFT", 0, 0, 1, 0 },
		{ "TOPRIGHT", "BOTTOMRIGHT", -1, 0, 0, 0 },
	}
	for i = 1, #edges do
		local e = edges[i]
		local line = f:CreateTexture(nil, "OVERLAY", nil, level or 3)
		line:SetColorTexture(c[1], c[2], c[3])
		line:SetPoint("TOPLEFT", f, e[1], e[3], e[4])
		line:SetPoint("BOTTOMRIGHT", f, e[2], e[5], e[6])
	end
	return f
end

-- The one window background: a flat paper base under the contour picture.
function MtkAddon.ApplyPaper(f)
	f.koFill = f:CreateTexture(nil, "BACKGROUND", nil, 0)
	f.koFill:SetAllPoints(f)
	f.koFill:SetColorTexture(MtkAddon.PAPER[1], MtkAddon.PAPER[2], MtkAddon.PAPER[3])
	f.koPage = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	f.koPage:SetAllPoints(f)
	pcall(f.koPage.SetTexture, f.koPage, MtkAddon.PAPER_ART)
	return f
end

-- A white card with a hairline edge: the unit every list and box sits on.
-- l/t are offsets from the parent's TOPLEFT; r/b are offsets from the parent's
-- TOPRIGHT with b measured DOWN from the top - so a card at top t with height
-- h is Card(parent, l, t, -inset, -(t + h)). This keeps every card inside its
-- parent no matter how the parent is sized.
function MtkAddon.Card(parent, l, t, r, b)
	local box = CreateFrame("Frame", nil, parent)
	-- Explicit anchors AND an explicit size. This client drops the
	-- (point, x, y) shorthand outright and does not derive a rectangle from a
	-- TOPLEFT/TOPRIGHT pair - both left every card invisible in game.
	box:SetPoint("TOPLEFT", parent, "TOPLEFT", l, t)
	local w = (parent:GetWidth() or 0) + r - l
	local h = (-b) - (-t)
	if w > 0 then box:SetWidth(w) end
	if h > 0 then box:SetHeight(h) end
	box.card = true
	local fill = box:CreateTexture(nil, "BACKGROUND", nil, 1)
	fill:SetAllPoints(box)
	fill:SetColorTexture(MtkAddon.CARD[1], MtkAddon.CARD[2], MtkAddon.CARD[3], 1)
	box.mytikasCardFill = fill
	MtkAddon.HairEdges(box, MtkAddon.HAIR, 3)
	return box
end

-- The same card, but clickable: on this client ONLY a Button may carry an
-- OnClick handler - a plain Frame refuses SetScript("OnClick").
function MtkAddon.CardButton(parent, l, t, r, b)
	local box = CreateFrame("Button", nil, parent)
	-- explicit anchors AND an explicit size, like MtkAddon.Card
	box:SetPoint("TOPLEFT", parent, "TOPLEFT", l, t)
	local w = (parent:GetWidth() or 0) + r - l
	local h = (-b) - (-t)
	if w > 0 then box:SetWidth(w) end
	if h > 0 then box:SetHeight(h) end
	box.card = true
	box:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local fill = box:CreateTexture(nil, "BACKGROUND", nil, 1)
	fill:SetAllPoints(box)
	fill:SetColorTexture(MtkAddon.CARD[1], MtkAddon.CARD[2], MtkAddon.CARD[3], 1)
	MtkAddon.HairEdges(box, MtkAddon.HAIR, 3)
	return box
end

-- ---------------------------------------------------------------- buttons
-- A flat button drawn by us. Styles:
--   primary  ink fill, paper text           (the one main action of a page)
--   ghost    white fill, hairline, ink text (everything secondary)
--   tab      bare ink text + underline      (page tabs)
--   pill-on / pill-off                      (the KoS switch, textured pill)
--   chip / chip-on                          (sub-tab chips)
function MtkAddon.Button(parent, text, w, h, style, staticCaption)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w or 120, h or 24)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local styleNow = style or "ghost"
	b.bg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
	b.bg:SetAllPoints(b)
	local fs = MtkAddon.Label(b, 12, text or "", 0.98, 0.98, 0.99, "CENTER")
	fs:SetAllPoints(b)
	fs:SetJustifyV("MIDDLE")
	b.Label = fs
	if staticCaption then
		fs:ClearAllPoints()
		fs:SetPoint("CENTER", b, "CENTER", 0, 0)
		fs:SetWidth(w - 4)
		fs:SetHeight(h - 2)
		fs:SetWordWrap(false)
	else
		if b.SetFontString then pcall(b.SetFontString, b, fs) end
		b:SetText(text or "")
	end

	local edges = {
		{ "TOPLEFT", "TOPRIGHT", 0, 0, 0, -1 },
		{ "BOTTOMLEFT", "BOTTOMRIGHT", 0, 1, 0, 0 },
		{ "TOPLEFT", "BOTTOMLEFT", 0, 0, 1, 0 },
		{ "TOPRIGHT", "BOTTOMRIGHT", -1, 0, 0, 0 },
	}
	local edgeTex = {}
	for i = 1, #edges do
		local e = edges[i]
		local line = b:CreateTexture(nil, "OVERLAY", nil, 2)
		line:SetColorTexture(MtkAddon.HAIR[1], MtkAddon.HAIR[2], MtkAddon.HAIR[3])
		line:SetPoint("TOPLEFT", b, e[1], e[3], e[4])
		line:SetPoint("BOTTOMRIGHT", b, e[2], e[5], e[6])
		line:Hide()
		edgeTex[i] = line
	end

	local function paint(hover)
		local ink = MtkAddon.INK
		if styleNow == "pill-on" then
			b.bg:SetTexture(MtkAddon.PILL_ON)
			fs:SetTextColor(0.98, 0.98, 0.99)
			for i = 1, #edgeTex do edgeTex[i]:Hide() end
		elseif styleNow == "pill-off" then
			b.bg:SetTexture(MtkAddon.PILL_OFF)
			fs:SetTextColor(ink[1], ink[2], ink[3])
			for i = 1, #edgeTex do edgeTex[i]:Hide() end
		elseif styleNow == "primary" or styleNow == "chip-on" then
			if hover then
				b.bg:SetColorTexture(gold[1] + (1 - gold[1]) * 0.18, gold[2] + (1 - gold[2]) * 0.18,
					gold[3] + (1 - gold[3]) * 0.18)
			else
				b.bg:SetColorTexture(gold[1], gold[2], gold[3])
			end
			fs:SetTextColor(MtkAddon.ONINK[1], MtkAddon.ONINK[2], MtkAddon.ONINK[3])
			for i = 1, #edgeTex do edgeTex[i]:Hide() end
		elseif styleNow == "tab" then
			b.bg:SetColorTexture(1, 1, 1, 0)
			fs:SetTextColor(ink[1], ink[2], ink[3])
			for i = 1, #edgeTex do edgeTex[i]:Hide() end
		else
			b.bg:SetColorTexture(MtkAddon.CARD[1], MtkAddon.CARD[2], MtkAddon.CARD[3])
			fs:SetTextColor(ink[1], ink[2], ink[3])
			for i = 1, #edgeTex do edgeTex[i]:Show() end
		end
	end
	b.Paint = paint
	b.SetStyle = function(self, s)
		styleNow = s
		paint(false)
	end
	b:SetScript("OnEnter", function() paint(true) end)
	b:SetScript("OnLeave", function() paint(false) end)
	paint(false)
	return b
end

-- ---------------------------------------------------------------- windows
-- A plain, chromeless window: paper, hairline edge, drag, ESC-close.
-- The caller adds its own header row (badge + title + close button).
function MtkAddon.Window(name, w, h, strata)
	local f = CreateFrame("Frame", name, UIParent)
	f:SetSize(w, h)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
	f:SetFrameStrata(strata or "DIALOG")
	if f.SetToplevel then pcall(f.SetToplevel, f, true) end
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	f:Hide()
	MtkAddon.ApplyPaper(f)
	MtkAddon.HairEdges(f, MtkAddon.HAIR, 2)
	if type(UISpecialFrames) == "table" then
		local exists = false
		for i = 1, #UISpecialFrames do
			if UISpecialFrames[i] == name then exists = true end
		end
		if not exists then UISpecialFrames[#UISpecialFrames + 1] = name end
	end
	return f
end

-- A standard header row inside a window: badge, ink title, grey subtitle and
-- a flat close button. Returns the close button so ESC-style hiding works.
function MtkAddon.Header(f, title, subtitle, emblemArt, wideArt)
	local close = MtkAddon.Button(f, "X", 26, 22, "ghost")
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -24)
	close:SetScript("OnClick", function() f:Hide() end)
	MtkAddon.Tip(close, "Close", "Escape also closes the window.")
	f.CloseButton = close
	if wideArt then
		-- the lockup logo: the wordmark over the faded mountains, with the
		-- subtitle baked in - no separate badge or title labels
		f.mtkLogo = f:CreateTexture(nil, "ARTWORK", nil, 2)
		f.mtkLogo:SetSize(312, 78)
		f.mtkLogo:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12)
		f.mtkLogo:SetTexture(wideArt)
	else
		if emblemArt then
			f.mtkLogo = f:CreateTexture(nil, "ARTWORK", nil, 2)
			f.mtkLogo:SetSize(48, 48)
			f.mtkLogo:SetPoint("CENTER", f, "TOPLEFT", 40, -42)
			f.mtkLogo:SetTexture(emblemArt)
		end
		f.mtkTitle = MtkAddon.Label(f, 24, title, MtkAddon.INK[1], MtkAddon.INK[2], MtkAddon.INK[3], "LEFT", nil, true)
		f.mtkTitle:SetPoint("TOPLEFT", f, "TOPLEFT", 70, -26)
		if subtitle then
			f.mtkSubtitle = MtkAddon.Label(f, 10, subtitle, MtkAddon.SUB[1], MtkAddon.SUB[2], MtkAddon.SUB[3])
			f.mtkSubtitle:SetPoint("TOPLEFT", f, "TOPLEFT", 70, -58)
		end
	end
	return close
end
