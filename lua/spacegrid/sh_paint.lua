-- SpaceGrid: paint (a player's wish on the Workshop page: colours for the parts, with a paint tool and the context
-- menu (hold C) both; then: "any texture ... combinable with color ... easy to choose from with preview visible for
-- each texture"; then: ceiling and floor as surfaces of their own). A part may carry paint for four surfaces apart:
-- o = its outside plates (the material sg_hull), i = its inside walls (sg_panel, and sg_inhull: hull plating seen
-- from inside), c = its ceilings (sg_ceil), f = its floors (sg_floor - all deck plating -, and sg_flooredge: the
-- strip of floor along the walls) - a colour, a texture or both. sg_ceil / sg_floor / sg_flooredge look like the hull / deck / hull until painted (tools/sg_models.py gives the rooms'
-- ceilings and floors these materials). Frames, the gold trim, glass, lights and screens keep their look. A
-- colour on the kit's own texture is drawn
--   on a light, grey copy of it (sg_hull_p / sg_panel_p, tools/sg_textures.py --paint) - the kit's texture is dark
--   bronze, and a colour laid on it came out near black. A texture: any material of the game
--   (its picture, $basetexture, and its bump map); the colour, if any, laid on it. It is drawn by a model material
--   made here from that picture - never the material itself (a glass, water or invisible material would make
--   ships see-through), and tiled by the chosen size.
--   part.paint = { o = 0xRRGGBB, i = ..., c = ..., f = ..., ot = "material/path", it = ..., ct = ..., ft = ...,
--   os = size, is = ..., cs = ..., fs = ... } or nil
--   (unpainted); each field nil when not used; a size is an index into SpaceGrid.PaintSizes (nil = 128 units).
-- Paint is saved, copied (duplicator, saves), carried when a ship is cut or joined, sent with the part list (the
-- textures as a palette: each name once per message), and a new part takes the paint of the part it snaps on (the
-- build tool). A change of paint alone goes out as its own message (SpaceGrid.Paint): no new body, no new revision.
SpaceGrid.PaintSurfaces = { "o", "i", "c", "f" }
-- (each surface's name in the menus)
SpaceGrid.PaintSurfaceText = { o = "paint.outside", i = "paint.inside", c = "paint.ceiling", f = "paint.floor" }
SpaceGrid.PaintSizes = { 32, 64, 128, 256, 512 }   -- (one picture of the texture covers this many units)
local SIZE_DEFAULT = 3

-- a material's name as it is stored: lower case, forward slashes, no "materials/" and no ".vmt"; nil if it is not a
-- plain name (too long, odd signs, "..")
function SpaceGrid.PaintTexNorm(t)
	if not isstring(t) or t == "" then return nil end
	t = string.lower(string.gsub(string.Trim(t), "\\", "/"))
	t = string.gsub(string.gsub(t, "^materials/", ""), "%.vmt$", "")
	if t == "" or #t > 120 or not string.match(t, "^[%w_%-%./]+$") or string.find(t, "..", 1, true) or string.sub(t, 1, 1) == "/" then return nil end
	return t
end
local texNorm = SpaceGrid.PaintTexNorm

-- a clean copy of a paint, or nil when it changes nothing
function SpaceGrid.PaintNorm(p)
	if not istable(p) then return nil end
	local q = {}
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		q[s] = isnumber(p[s]) and math.Clamp(math.floor(p[s]), 0, 0xFFFFFF) or nil
		local t = texNorm(p[s .. "t"])
		q[s .. "t"] = t
		local z = t and isnumber(p[s .. "s"]) and math.Clamp(math.floor(p[s .. "s"]), 1, #SpaceGrid.PaintSizes) or nil
		q[s .. "s"] = z ~= SIZE_DEFAULT and z or nil
	end
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		if q[s] or q[s .. "t"] then return q end
	end
	return nil
end

function SpaceGrid.PaintKey(p)
	if not p then return "" end
	local out = {}
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		out[#out + 1] = (p[s] and string.format("%06x", p[s]) or "-") .. (p[s .. "t"] and ("+" .. p[s .. "t"] .. "@" .. (p[s .. "s"] or SIZE_DEFAULT)) or "")
	end
	return table.concat(out, "/")
end

function SpaceGrid.PaintSame(a, b) return SpaceGrid.PaintKey(a) == SpaceGrid.PaintKey(b) end

-- the textures of some parts, each name once, at the head of a message that carries their paint (the part list):
-- a part then writes the texture's number only. parts = a list; from / to: a part of it.
function SpaceGrid.PaintWritePalette(parts, from, to)
	local pal = { idx = {}, list = {} }
	for k = from or 1, to or #parts do
		local q = parts[k] and parts[k].paint
		if q then
			for _, s in ipairs(SpaceGrid.PaintSurfaces) do
				local t = q[s .. "t"]
				if t and not pal.idx[t] and #pal.list < 255 then
					pal.list[#pal.list + 1] = t
					pal.idx[t] = #pal.list
				end
			end
		end
	end
	net.WriteUInt(#pal.list, 8)
	for _, t in ipairs(pal.list) do net.WriteString(t) end
	return pal
end
function SpaceGrid.PaintReadPalette()
	local list = {}
	for k = 1, net.ReadUInt(8) do list[k] = net.ReadString() end
	return list
end

-- on the wire: one bit for "unpainted"; else per surface the colour (a bit + 24) and the texture (a bit, then its
-- number in the palette or its name, and the size). pal: the message's palette (SpaceGrid.PaintWritePalette) or nil.
function SpaceGrid.WritePaint(p, pal)
	p = SpaceGrid.PaintNorm(p)
	net.WriteBool(p ~= nil)
	if not p then return end
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		net.WriteBool(p[s] ~= nil)
		if p[s] then net.WriteUInt(p[s], 24) end
		local t = p[s .. "t"]
		net.WriteBool(t ~= nil)
		if t then
			if pal then net.WriteUInt(pal.idx[t] or 0, 8) else net.WriteString(t) end
			net.WriteUInt(p[s .. "s"] or SIZE_DEFAULT, 3)
		end
	end
end

function SpaceGrid.ReadPaint(pal)
	if not net.ReadBool() then return nil end
	local p = {}
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		if net.ReadBool() then p[s] = net.ReadUInt(24) end
		if net.ReadBool() then
			if pal then p[s .. "t"] = pal[net.ReadUInt(8)] else p[s .. "t"] = net.ReadString() end
			p[s .. "s"] = net.ReadUInt(3)
		end
	end
	return SpaceGrid.PaintNorm(p)
end

-- What a paint action makes of a part's paint. set: per surface s ("o", "i") a mode set[s.."m"] (0 = keep what it has,
-- 1 = this look, 2 = the kit's own look), the colour set[s.."c"] (nil = no colour) and the texture set[s.."t"] (nil = the
-- kit's) with its size set[s.."s"].
function SpaceGrid.PaintMix(old, set)
	local p = table.Copy(old or {})
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		local m = set[s .. "m"]
		if m == 1 then
			p[s], p[s .. "t"], p[s .. "s"] = set[s .. "c"], set[s .. "t"], set[s .. "s"]
		elseif m == 2 then
			p[s], p[s .. "t"], p[s .. "s"] = nil, nil, nil
		end
	end
	return SpaceGrid.PaintNorm(p)
end
-- the kit's own look on both surfaces (the tool's R, the window's "Default" buttons)
SpaceGrid.PaintDefaultSet = { om = 2, im = 2, cm = 2, fm = 2 }

local function writeSet(set)
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		net.WriteUInt(set[s .. "m"] or 0, 2)
		net.WriteBool(set[s .. "c"] ~= nil)
		net.WriteUInt(set[s .. "c"] or 0, 24)
		net.WriteString(set[s .. "t"] or "")
		net.WriteUInt(set[s .. "s"] or SIZE_DEFAULT, 3)
	end
end
local function readSet()
	local set = {}
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		set[s .. "m"] = net.ReadUInt(2)
		local has = net.ReadBool()
		local c = net.ReadUInt(24)
		set[s .. "c"] = has and c or nil
		set[s .. "t"] = texNorm(net.ReadString())
		set[s .. "s"] = net.ReadUInt(3)
	end
	return set
end

function SpaceGrid.ColorInt(r, g, b) return bit.bor(bit.lshift(math.Clamp(math.floor(r), 0, 255), 16), bit.lshift(math.Clamp(math.floor(g), 0, 255), 8), math.Clamp(math.floor(b), 0, 255)) end
function SpaceGrid.IntColor(c) return bit.band(bit.rshift(c, 16), 255), bit.band(bit.rshift(c, 8), 255), bit.band(c, 255) end

-- a door, field or other ship's device hit by the aim stands for its ship (only the kit's own: a prop or another
-- addon's device parented to a ship is not a piece of it)
local function hullOf(ent)
	if not IsValid(ent) or ent.SpaceGridHull then return ent end
	local par = ent:GetParent()
	if IsValid(par) and par.SpaceGridHull and ent:GetClass():StartWith("spacegrid_") then return par end
	return ent
end
SpaceGrid.PaintHullOf = hullOf

-- the part a spot of the ship (world) belongs to: an end wall stands for the part it closes
function SpaceGrid.PaintPartAt(hull, wpos, normal)
	if not IsValid(hull) or not hull.SG then return nil end
	if normal then wpos = wpos - normal * 2 end
	local lp = hull:WorldToLocal(wpos)
	for _, e in pairs(hull.SG.ends or {}) do
		local def = SpaceGrid.Parts[e.t]
		if def then
			local mn, mx = SpaceGrid.PartBounds(def, e.pos, e.ang)
			if lp.x > mn.x - 2 and lp.x < mx.x + 2 and lp.y > mn.y - 2 and lp.y < mx.y + 2 and lp.z > mn.z - 2 and lp.z < mx.z + 2 then
				local p = hull.SG.parts[e.part]
				if p then return p end
			end
		end
	end
	return SpaceGrid.StatePartAt(hull.SG, lp)
end

-- the paint settings of a player's paint tool (its client ConVars: the tool and the C menu share them)
local CV, COL = {}, {}
for _, s in ipairs(SpaceGrid.PaintSurfaces) do
	CV[s .. "m"] = "spacegrid_paint_" .. s .. "_mode"
	COL[s] = { "spacegrid_paint_" .. s .. "_r", "spacegrid_paint_" .. s .. "_g", "spacegrid_paint_" .. s .. "_b" }
end
-- per surface: colour on (1) or off, the texture ("" = the kit's), its size (an index into SpaceGrid.PaintSizes)
local CVX = {}
for _, s in ipairs(SpaceGrid.PaintSurfaces) do
	CVX[s] = { tint = "spacegrid_paint_" .. s .. "_tint", tex = "spacegrid_paint_" .. s .. "_tex", size = "spacegrid_paint_" .. s .. "_size" }
end
SpaceGrid.PaintCV = { mode = CV, color = COL, extra = CVX }
-- "Same look everywhere" (spacegrid_paint_same, on at first): the Outside page's look goes on the inside walls, ceilings and
-- floors too - one click paints a part inside and out. (the tool painted the outside only unless the other pages were
-- switched to "Paint".) Off: each surface has its own page.
--
SpaceGrid.PaintSameCV = "spacegrid_paint_same"
-- "New parts in my look" (spacegrid_paint_new): the player's saved look, for every part he builds that takes no paint from the
-- ship it is joined to. Saved on his computer (data/spacegrid_paint_new.txt), told to the server when he joins and when he
-- saves it anew.
SpaceGrid.PaintNewCV = "spacegrid_paint_new"
function SpaceGrid.PaintLink(set)
	for _, s in ipairs({ "i", "c", "f" }) do
		set[s .. "m"], set[s .. "c"], set[s .. "t"], set[s .. "s"] = set.om, set.oc, set.ot, set.os
	end
	return set
end
-- does a paint carry one look on every surface? (the tool's right click / the window's "take": the switch follows it)
function SpaceGrid.PaintIsSame(p)
	if not p then return true end
	for _, s in ipairs({ "i", "c", "f" }) do
		if p[s] ~= p.o or p[s .. "t"] ~= p.ot or (p[s .. "s"] or SIZE_DEFAULT) ~= (p.os or SIZE_DEFAULT) then return false end
	end
	return true
end

-- the server's rules: textures of the whole game (1) or only those of the material tool's list (0); how many
-- different textures one ship may carry (each is a material and a share of the merged meshes more)
local cvAny = CreateConVar("spacegrid_paint_textures", "1", bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY), "SpaceGrid paint: any texture of the game (1) or only the material tool's list (0)")
local cvMax = CreateConVar("spacegrid_paint_maxtextures", "24", bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED), "SpaceGrid paint: different textures one ship may carry", 1, 200)
function SpaceGrid.PaintTexAllowed(t)
	if not t or cvAny:GetBool() then return true end
	for _, m in ipairs(list.Get("OverrideMaterials") or {}) do if SpaceGrid.PaintTexNorm(m) == t then return true end end
	return false
end

if SERVER then
	util.AddNetworkString("SpaceGrid.Paint")
	util.AddNetworkString("SpaceGrid.NewLook")
	net.Receive("SpaceGrid.NewLook", function(_, ply)
		local set = readSet()
		if IsValid(ply) then ply.SGNewLook = SpaceGrid.PaintMix(nil, set) end
	end)
	-- the saved look for the parts a player just built (the build tool, before its Commit): only where a part has no paint
	function SpaceGrid.PaintNew(ply, hull, list)
		local look = IsValid(ply) and ply:GetInfoNum(SpaceGrid.PaintNewCV, 0) ~= 0 and ply.SGNewLook
		if not look then return 0 end
		local allowed = GetConVar("toolmode_allow_spacegrid_paint")
		if allowed and not allowed:GetBool() then return 0 end
		local bare = {}
		for _, p in ipairs(list) do if not p.paint then bare[#bare + 1] = p end end
		if #bare == 0 then return 0 end
		-- (the server's rules for textures, as for the paint tool)
		look = table.Copy(look)
		for _, s in ipairs(SpaceGrid.PaintSurfaces) do
			if look[s .. "t"] and not SpaceGrid.PaintTexAllowed(look[s .. "t"]) then look[s .. "t"], look[s .. "s"] = nil, nil end
		end
		look = SpaceGrid.PaintNorm(look)
		if not look then return 0 end
		local texs, nt, more = {}, 0, false
		for _, p in pairs(hull.SG.parts) do
			for _, s in ipairs(SpaceGrid.PaintSurfaces) do
				local t = p.paint and p.paint[s .. "t"]
				if t and not texs[t] then texs[t] = true nt = nt + 1 end
			end
		end
		for _, s in ipairs(SpaceGrid.PaintSurfaces) do
			local t = look[s .. "t"]
			if t and not texs[t] then texs[t] = true nt = nt + 1 more = true end
		end
		if more and nt > cvMax:GetInt() then SpaceGrid.Say(ply, "say.paint_too_many", cvMax:GetInt()) return 0 end
		for _, p in ipairs(bare) do p.paint = look end
		return #bare
	end
	local CHUNK = 3000

	-- the new paint of some parts to every player (or one): the parts' numbers and the one paint they all have now
	function SpaceGrid.SendPaint(hull, pids, paint, ply)
		local at = 1
		repeat
			local n = math.min(CHUNK, #pids - at + 1)
			net.Start("SpaceGrid.Paint")
			net.WriteUInt(hull:EntIndex(), 16)
			SpaceGrid.WritePaint(paint)
			net.WriteUInt(n, 16)
			for k = at, at + n - 1 do net.WriteUInt(pids[k], 16) end
			if ply then net.Send(ply) else net.Broadcast() end
			at = at + n
		until at > #pids
	end

	-- give parts one paint (nil = the kit's own look); parts that have it already are left out
	function SpaceGrid.SetPaint(hull, pids, paint)
		if not IsValid(hull) or not hull.SG then return 0 end
		paint = SpaceGrid.PaintNorm(paint)
		local list = {}
		for _, pid in ipairs(pids) do
			local p = hull.SG.parts[pid]
			if p and not SpaceGrid.PaintSame(p.paint, paint) then
				p.paint = paint
				list[#list + 1] = pid
			end
		end
		if #list > 0 then SpaceGrid.SendPaint(hull, list, paint) end
		return #list
	end

	-- a paint action on one part or the whole ship (a mode per surface, sh above). Returns how many parts changed.
	-- The old paints go into the player's undo list.
	local function mayPaint(ply, hull)
		if hull.CPPICanTool and hull:CPPICanTool(ply, "spacegrid_paint") == false then return false end
		return true
	end
	function SpaceGrid.PaintAction(ply, hull, pid, whole, set)
		hull = hullOf(hull)
		if not IsValid(hull) or not hull.SpaceGridHull or not hull.SG or not mayPaint(ply, hull) then return 0 end
		set = table.Copy(set)
		for _, s in ipairs(SpaceGrid.PaintSurfaces) do
			if set[s .. "t"] and not SpaceGrid.PaintTexAllowed(set[s .. "t"]) then
				set[s .. "t"] = nil
				if IsValid(ply) then SpaceGrid.Say(ply, "say.paint_tex_off") end
			end
		end
		local pids = {}
		if whole then
			for id in pairs(hull.SG.parts) do pids[#pids + 1] = id end
		elseif hull.SG.parts[pid] then
			pids[1] = pid
		end
		-- each new paint once, with the parts that get it (a mode "keep" leaves each part's own colour of that surface)
		local groups, order, before = {}, {}, {}
		for _, id in ipairs(pids) do
			local p = hull.SG.parts[id]
			local new = SpaceGrid.PaintMix(p.paint, set)
			if not SpaceGrid.PaintSame(p.paint, new) then
				local k = SpaceGrid.PaintKey(new)
				if not groups[k] then groups[k] = { paint = new, pids = {} } order[#order + 1] = k end
				table.insert(groups[k].pids, id)
				before[id] = p.paint or false   -- (false: it had no paint - a nil would not be kept in the table)
			end
		end
		-- (no more different textures on the ship than the server allows - a change that does not add any is fine, so a
		-- ship that has more, from before a lower limit, can still be painted back)
		local function count(new)
			local texs, nt = {}, 0
			for id, p in pairs(hull.SG.parts) do
				local q = p.paint
				if new and before[id] ~= nil then q = SpaceGrid.PaintMix(p.paint, set) end
				for _, s in ipairs(SpaceGrid.PaintSurfaces) do
					local t = q and q[s .. "t"]
					if t and not texs[t] then texs[t] = true nt = nt + 1 end
				end
			end
			return nt
		end
		local nt = count(true)
		if nt > cvMax:GetInt() and nt > count(false) then
			if IsValid(ply) then SpaceGrid.Say(ply, "say.paint_too_many", cvMax:GetInt()) end
			return 0
		end
		local n = 0
		for _, k in ipairs(order) do n = n + SpaceGrid.SetPaint(hull, groups[k].pids, groups[k].paint) end
		if n == 0 then return 0 end
		undo.Create("SpaceGrid paint")
		undo.AddFunction(function()
			if not IsValid(hull) or not hull.SG then return false end
			local back, bo = {}, {}
			for id, old in pairs(before) do
				if hull.SG.parts[id] then
					old = old or nil
					local k = SpaceGrid.PaintKey(old)
					if not back[k] then back[k] = { paint = old, pids = {} } bo[#bo + 1] = k end
					table.insert(back[k].pids, id)
				end
			end
			for _, k in ipairs(bo) do SpaceGrid.SetPaint(hull, back[k].pids, back[k].paint) end
			return #bo > 0
		end)
		undo.SetPlayer(ply)
		undo.SetCustomUndoText("Undone paint")
		undo.Finish()
		return n
	end

	-- a new part takes the paint of the part it is joined to (the build tool calls this before its Commit)
	function SpaceGrid.PaintInherit(hull, part)
		if not part or part.paint then return end
		for _, l in pairs(part.links) do
			local o = hull.SG.parts[l[1]]
			if o and o.paint then part.paint = o.paint return end
		end
	end

	-- the paint of a part a player looks at, into his tool's settings (right click of the paint tool)
	function SpaceGrid.PaintTake(ply, paint)
		ply:ConCommand(SpaceGrid.PaintSameCV .. " " .. (SpaceGrid.PaintIsSame(paint) and 1 or 0))
		for _, s in ipairs(SpaceGrid.PaintSurfaces) do
			local c, t = paint and paint[s], paint and paint[s .. "t"]
			ply:ConCommand(CV[s .. "m"] .. " " .. ((c or t) and 1 or 2))
			ply:ConCommand(CVX[s].tint .. " " .. (c and 1 or 0))
			if c then
				local r, g, b = SpaceGrid.IntColor(c)
				ply:ConCommand(COL[s][1] .. " " .. r)
				ply:ConCommand(COL[s][2] .. " " .. g)
				ply:ConCommand(COL[s][3] .. " " .. b)
			end
			ply:ConCommand(CVX[s].tex .. " \"" .. (t or "") .. "\"")   -- (a texture name is plain: PaintTexNorm)
			ply:ConCommand(CVX[s].size .. " " .. (paint and paint[s .. "s"] or SIZE_DEFAULT))
		end
	end
end

-- the context menu (hold C, right click a ship): Paint ... opens a small window with the same settings as the tool
properties.Add("spacegrid_paint", {
	MenuLabel = "#spacegrid.prop.paint",
	MenuIcon = "icon16/palette.png",
	Order = 1650,
	Filter = function(self, ent, ply)
		local h = hullOf(ent)
		if not IsValid(h) or not h.SpaceGridHull then return false end
		return gamemode.Call("CanProperty", ply, "spacegrid_paint", h) ~= false
	end,
	Action = function(self, ent, tr)
		if SpaceGrid.OpenPaintWindow then SpaceGrid.OpenPaintWindow(self, hullOf(ent), tr) end
	end,
	-- (sent by the window: the hull, the part, whole ship or not, the settings)
	Receive = function(self, _, ply)
		local h, pid, whole = net.ReadEntity(), net.ReadUInt(16), net.ReadBool()
		local set = readSet()
		if not IsValid(ply) or not self:Filter(h, ply) then return end
		if (ply.SGPaintNext or 0) > CurTime() then return end
		ply.SGPaintNext = CurTime() + 0.1
		h = hullOf(h)
		local p = h.SG and h.SG.parts[pid]
		if SpaceGrid.PaintAction(ply, h, pid, whole, set) > 0 then
			SpaceGrid.Play(p and h:LocalToWorld(p.pos) or h:GetPos(), SpaceGrid.PaintSound(set, whole), 65, 0.5)
		end
	end,
})
SpaceGrid.PaintWriteSet = writeSet

-- the sound of a paint action (sh_sounds.lua; one not chosen = silence): back to the kit's look, the whole ship, one part
function SpaceGrid.PaintSound(set, whole)
	local S = SpaceGrid.Sounds.tool
	local default = true
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do if set[s .. "m"] ~= 2 then default = false end end
	if default then return S.paint_default end
	return whole and S.paint_ship or S.paint
end

if SERVER then return end

-- ===================================================================================================== client
-- The kit's looks a colour is laid on: the light grey copy of the kit's texture (o: the hull plates, i: the inside
-- walls, d: the deck plating), its bump map and shine. The grey copies average 174 / 153 / 158 of 255: the colour is
-- lifted by that much (lift), so a lit plate shows the colour picked.
local BASE = {
	o = { tex = "models/spacegrid/sg_hull_p", kit = "models/spacegrid/sg_hull", bump = "models/spacegrid/sg_hull_n", exp = "30", boost = "1.6", fres = "[0.4 0.7 1]", env = "[.03 .03 .03]", lift = 1.46 },
	i = { tex = "models/spacegrid/sg_panel_p", kit = "models/spacegrid/sg_panel", bump = "models/spacegrid/sg_panel_n", exp = "26", boost = "1.4", fres = "[0.4 0.7 1]", env = "[.025 .025 .025]", lift = 1.65, glow = 1.2 },   -- (glow: the wall's status light shines by itself)
	d = { tex = "models/spacegrid/sg_deck_p", kit = "models/spacegrid/sg_deck", bump = "models/spacegrid/sg_deck_n", exp = "22", boost = "1.0", fres = "[0.3 0.6 1]", env = "[.02 .02 .02]", lift = 1.6 },
}
-- the kit's materials that take paint: the surface each belongs to and the look a colour is laid on
local MATS = {
	["models/spacegrid/sg_hull"] = { s = "o", base = "o" },
	["models/spacegrid/sg_panel"] = { s = "i", base = "i" },
	["models/spacegrid/sg_ceil"] = { s = "c", base = "o" },
	["models/spacegrid/sg_floor"] = { s = "f", base = "d" },
	["models/spacegrid/sg_flooredge"] = { s = "f", base = "o" },
	-- (hull plating seen from inside a room - posts, beams, balconies, tanks, racks - is an inside wall; it took the
	-- outside paint before, and the deck plating took none: it is the floor's now, tools/sg_models.py surface_of)
	["models/spacegrid/sg_inhull"] = { s = "i", base = "o" },
}
-- the materials that look exactly like another kit material until painted (tools/sg_textures.py twin): a merged mesh
-- draws them with that one while unpainted - no more draw calls than before ceilings and floors were surfaces
local TWIN = { ["models/spacegrid/sg_ceil"] = "models/spacegrid/sg_hull", ["models/spacegrid/sg_flooredge"] = "models/spacegrid/sg_hull",
	["models/spacegrid/sg_inhull"] = "models/spacegrid/sg_hull",
	["models/spacegrid/sg_floor"] = "models/spacegrid/sg_deck" }
-- each surface's main material (its picture in the menu, the tests)
local MAIN = { o = "models/spacegrid/sg_hull", i = "models/spacegrid/sg_panel", c = "models/spacegrid/sg_ceil", f = "models/spacegrid/sg_floor" }
local function normName(n)
	n = string.lower(string.gsub(n or "", "\\", "/"))
	n = string.gsub(n, "%.vmt$", "")
	return n
end
-- a kit material that takes paint: its name as the key of MATS (nil: it keeps its look)
function SpaceGrid.PaintSurfaceOf(matName)
	local n = normName(matName)
	return MATS[n] and n or nil
end
function SpaceGrid.PaintTwinOf(matName) return TWIN[normName(matName)] end

-- the kit's own reflection (tools/sg_env.py), not the map's: that one changes from one frame to the next in flight
local ENVMAP = "models/spacegrid/sg_env"
local made = {}
-- A colour on the kit's texture: $color2 takes the colour as the picker gives it (the shader turns it into linear light
-- itself - turned here too, the colours came out twice as saturated: a royal blue as pure blue, measured). The grey
-- base's lift (BASE above); light colours are lifted less, so the bright worn spots do not burn out to white. bk =
-- the key of BASE.
local CAP = 1.35
local function kitName(bk, c)
	local name = "sgpaint_" .. bk .. "_" .. string.format("%06x", c)
	if made[name] then return name end
	local d = BASE[bk]
	local r, g, b = SpaceGrid.IntColor(c)
	r, g, b = r / 255, g / 255, b / 255
	local k = math.min(d.lift, CAP / math.max(r, g, b, 0.001))
	-- the wall's status light keeps its blue on a coloured wall: its glow is turned up by what the colour takes away
	-- (the shader takes a value up to 1 as a picker's, a bigger one as light)
	local glow
	if d.glow then
		local t = {}
		for i, v in ipairs({ r, g, b }) do
			v = math.max(v * k, 0.012)
			v = d.glow / (v > 1 and v or v ^ 2.2)
			t[i] = v > 1 and v or v ^ (1 / 2.2)
		end
		glow = string.format("[%.3f %.3f %.3f]", t[1], t[2], t[3])
		r, g, b = math.max(r, 0.012 / k), math.max(g, 0.012 / k), math.max(b, 0.012 / k)   -- (a pure black would leave nothing to turn up)
	end
	made[name] = CreateMaterial(name, "VertexLitGeneric", {
		["$basetexture"] = d.tex,
		["$bumpmap"] = d.bump,
		["$phong"] = "1",
		["$phongexponent"] = d.exp,
		["$phongboost"] = d.boost,
		["$phongfresnelranges"] = d.fres,
		["$phongtint"] = "[1 1 1]",
		["$envmap"] = ENVMAP,
		["$envmaptint"] = d.env,
		["$normalmapalphaenvmapmask"] = "1",
		["$color2"] = string.format("[%.4f %.4f %.4f]", r * k, g * k, b * k),
		["$selfillum"] = glow and "1" or nil,
		["$selfillumtint"] = glow,
	})
	return name
end

-- the picture and bump map of a game material (nil: none - not on this computer, a material without a picture, or one
-- drawn from a screen or effect picture: render targets, the missing-texture squares)
local srcCache = {}
local function realTex(tx)
	if not tx or tx:IsError() then return false end
	local n = string.lower(tx:GetName() or "")
	return n ~= "" and n ~= "error" and string.sub(n, 1, 4) ~= "_rt_" and string.sub(n, 1, 6) ~= "debug/" and string.sub(n, 1, 4) ~= "dev/"
end
function SpaceGrid.PaintTexSource(t)
	local c = srcCache[t]
	if c == nil then
		c = false
		local m = Material(t)
		if m and not m:IsError() then
			local b = m:GetTexture("$basetexture")
			if realTex(b) then
				local n = m:GetTexture("$bumpmap")
				c = { base = b:GetName(), bump = realTex(n) and n:GetName() or nil }
			end
		end
		srcCache[t] = c
	end
	return c or nil
end

-- The kit's finishes (tools/sg_finishes.py): light grey plates and walls made for a colour - lifted like the kit's own
-- grey copy, with its shine
local FINISH = "models/spacegrid/finish/"
SpaceGrid.PaintFinishes = { o = { "fo_sleek", "fo_riveted", "fo_ribbed", "fo_hex" }, i = { "fi_padded", "fi_perforated", "fi_lab" } }
local FIN_FIRST = { o = "o", i = "i", c = "i", f = "o" }   -- (whose finishes a surface's Kit list shows first)

-- A texture (with or without a colour): a model material made from the texture's picture, tiled by the size. A
-- texture this computer does not have: the kit's look (with the colour, if any) - not the black and purple squares.
local function texName(bk, c, t, z)
	local src = SpaceGrid.PaintTexSource(t)
	if not src then return c and kitName(bk, c) or nil end
	local name = "sgpaint_" .. bk .. "_t" .. util.CRC(t .. "|" .. (c or -1) .. "|" .. z)
	if made[name] then return name end
	local sc = 128 / SpaceGrid.PaintSizes[z]
	local tf = string.format("center 0 0 scale %g %g rotate 0 translate 0 0", sc, sc)
	local r, g, b = 255, 255, 255
	if c then r, g, b = SpaceGrid.IntColor(c) end
	r, g, b = r / 255, g / 255, b / 255
	local fin = string.sub(t, 1, #FINISH) == FINISH
	local k = (fin and c) and math.min(BASE.o.lift, CAP / math.max(r, g, b, 0.001)) or 1
	local kv = {
		["$basetexture"] = src.base,
		["$basetexturetransform"] = tf,
		["$color2"] = string.format("[%.4f %.4f %.4f]", r * k, g * k, b * k),
	}
	if fin and src.bump then
		local d = BASE[bk]
		kv["$bumpmap"] = src.bump
		kv["$bumptransform"] = tf
		kv["$phong"] = "1"
		kv["$phongexponent"] = d.exp
		kv["$phongboost"] = d.boost
		kv["$phongfresnelranges"] = d.fres
		kv["$envmap"] = ENVMAP
		kv["$envmaptint"] = d.env
		kv["$normalmapalphaenvmapmask"] = "1"
	elseif src.bump then
		kv["$bumpmap"] = src.bump
		kv["$bumptransform"] = tf
		kv["$phong"] = "1"
		kv["$phongexponent"] = "24"
		kv["$phongboost"] = "0.8"
		kv["$phongfresnelranges"] = "[0.3 0.6 1]"
	end
	made[name] = CreateMaterial(name, "VertexLitGeneric", kv)
	return name
end

-- the material a kit material of a part is drawn with in its paint (nil: the kit's own). m = a key of MATS, or a
-- surface ("o", "i", "c", "f": its main material)
function SpaceGrid.PaintSurfaceName(paint, m)
	if not paint then return nil end
	local d = MATS[MAIN[m] or m]
	if not d then return nil end
	local s = d.s
	local t = paint[s .. "t"]
	if t then return texName(d.base, paint[s], t, paint[s .. "s"] or SIZE_DEFAULT) end
	if paint[s] then return kitName(d.base, paint[s]) end
	return nil
end
function SpaceGrid.PaintSurfaceMaterial(paint, m)
	local n = SpaceGrid.PaintSurfaceName(paint, m)
	if n then return made[n], n end
end

-- the paint of a part as it is drawn (the paint tool's preview of the aimed part wins)
local preview
function SpaceGrid.PartPaint(hull, pid)
	if preview and preview.hull == hull and preview.pid == pid then return preview.paint end
	local p = hull.SG and hull.SG.parts[pid]
	return p and p.paint
end
function SpaceGrid.PaintPreviewPid(hull)
	return preview and preview.hull == hull and preview.pid or nil
end

-- a part model (or end wall model) in its paint: the painted surfaces get their material, the others their own
function SpaceGrid.PaintModel(m, paint)
	if not IsValid(m) then return end
	local key = SpaceGrid.PaintKey(paint)
	if m.SGPaintKey == key and m.SGPaintModel == m:GetModel() then return end
	m.SGPaintKey, m.SGPaintModel = key, m:GetModel()
	for idx, name in ipairs(m:GetMaterials() or {}) do
		local k = normName(name)
		if MATS[k] then
			local n = SpaceGrid.PaintSurfaceName(paint, k)
			if n then m:SetSubMaterial(idx - 1, "!" .. n) else m:SetSubMaterial(idx - 1) end
		end
	end
end

-- parts whose paint changed: a part drawn as its own model is painted at once; a block of a merged mesh (cl_mesh.lua)
-- goes back to single models when few parts are touched (shows at once), or is baked anew in place when many are
-- (the whole ship: the old look stays until the new block is ready - no thousands of models at once)
local FEW = 300
function SpaceGrid.Repaint(hull, pids)
	if not IsValid(hull) or not hull.SG then return end
	local keys, nk, nb, single = {}, 0, 0, false
	for _, pid in ipairs(pids) do
		local key = hull.SGBaked and hull.SGBaked[pid]
		if key then
			if not keys[key] then keys[key] = pid nk = nk + 1 end
			nb = nb + 1
		else
			single = true
			local m = hull.SGModels and hull.SGModels[pid]
			if IsValid(m) then SpaceGrid.PaintModel(m, SpaceGrid.PartPaint(hull, pid)) end
		end
	end
	-- (a part drawn as its own model may be in a block being baked right now, with the paint it had: that bake is
	-- dropped and done again - else the block came out in the old paint, seen with 100 ms lag after an undo)
	if single and hull.SGBaked then
		hull.SGChange = (hull.SGChange or 0) + 1
		hull.SGLoose = true
	end
	if nk > 0 then
		if nb <= FEW and SpaceGrid.MeshTouch then
			for _, pid in pairs(keys) do SpaceGrid.MeshTouch(hull, pid) end
		elseif SpaceGrid.MeshRebake then
			SpaceGrid.MeshRebake(hull, keys)
		end
	end
	if SpaceGrid.SyncEnds then SpaceGrid.SyncEnds(hull) end
	if SpaceGrid.PaintDevices then SpaceGrid.PaintDevices(hull) end
end

-- Weapons and other devices of a part (sv_devices.lua: their part's number as NW "SGPid") take that part's paint on
-- the same plates as the part (MATS: the hull plates outside...), on their own model and on the models they draw
-- (their fields, one table deep); trim, frames and lights keep their look, as on the part. A pod in its dock takes its
-- dock's paint; a launched pod keeps the last it had.
--
local function paintSource(e)
	local par = e:GetParent()
	local pid = e:GetNWInt("SGPid", -1)
	if pid >= 0 and IsValid(par) and par.SpaceGridHull then return par, pid end
	local pp = IsValid(par) and par:GetParent()
	pid = IsValid(par) and par:GetNWInt("SGPid", -1) or -1
	if pid >= 0 and IsValid(pp) and pp.SpaceGridHull then return pp, pid end
end
local function paintDrawn(v, paint)
	if isentity(v) and IsValid(v) and v:EntIndex() == -1 then SpaceGrid.PaintModel(v, paint) end
end
-- (doors and gates as well - on a painted ship a great gate stayed dark. Their treads and grips have the deck's plating and
-- keep it: the floor's paint is for floors)
local doorPaint = setmetatable({}, { __mode = "k" })
local function noFloor(paint)
	if not paint or not (paint.f or paint.ft) then return paint end
	local p, key = doorPaint[paint], SpaceGrid.PaintKey(paint)
	if not p or p.key ~= key then
		local q = {}
		for k, v in pairs(paint) do if k ~= "f" and k ~= "ft" and k ~= "fs" then q[k] = v end end
		p = { key = key, paint = q }
		doorPaint[paint] = p
	end
	return p.paint
end
local function paintDevice(e)
	local hull, pid = paintSource(e)
	if not hull or not hull.SG or not hull.SG.parts[pid] then return end
	local paint = SpaceGrid.PartPaint(hull, pid)
	if e:GetClass() == "spacegrid_door" then paint = noFloor(paint) end
	SpaceGrid.PaintModel(e, paint)
	for _, v in pairs(e:GetTable()) do
		if istable(v) then
			for _, w in pairs(v) do paintDrawn(w, paint) end
		else
			paintDrawn(v, paint)
		end
	end
end
function SpaceGrid.PaintDevices(hull)
	if not IsValid(hull) then return end
	for _, e in pairs(hull:GetChildren()) do
		if e:GetNWInt("SGPid", -1) >= 0 then
			paintDevice(e)
			for _, c in pairs(e:GetChildren()) do paintDevice(c) end
		end
	end
end
-- (a device draws its models when it first draws, and a pod docks later: looked at again now and then - a model in
-- its paint already is passed over at once, PaintModel)
timer.Create("SpaceGrid.PaintDevices", 0.5, 0, function()
	for _, h in ipairs(ents.FindByClass("spacegrid_hull")) do SpaceGrid.PaintDevices(h) end
end)

net.Receive("SpaceGrid.Paint", function()
	local idx = net.ReadUInt(16)
	local paint = SpaceGrid.ReadPaint()
	local n = net.ReadUInt(16)
	local hull = Entity(idx)
	local st = IsValid(hull) and hull.SpaceGridHull and hull.SG
	local changed = {}
	for _ = 1, n do
		local pid = net.ReadUInt(16)
		local p = st and st.parts[pid]
		if p then p.paint = paint changed[#changed + 1] = pid end
	end
	if #changed > 0 then SpaceGrid.Repaint(hull, changed) end
end)

-- the preview: the aimed part drawn in the paint it would get (nil hull = none)
function SpaceGrid.SetPaintPreview(hull, pid, paint)
	if not IsValid(hull) then hull, pid, paint = nil, nil, nil end
	if preview and preview.hull == hull and preview.pid == pid and SpaceGrid.PaintSame(preview.paint, paint) then return end
	if not preview and not hull then return end
	local old = preview
	preview = hull and { hull = hull, pid = pid, paint = paint } or nil
	if old and IsValid(old.hull) and old.hull.SG then
		SpaceGrid.Repaint(old.hull, { old.pid })
		old.hull.SGLoose = true   -- (it may be baked again now, cl_mesh.lua)
	end
	if preview then SpaceGrid.Repaint(hull, { pid }) end
end

-- ---- the settings: the same controls in the tool's panel and in the C menu's window
local function cvInt(name) local cv = GetConVar(name) return cv and cv:GetInt() or 0 end
local function cvStr(name) local cv = GetConVar(name) return cv and cv:GetString() or "" end
function SpaceGrid.PaintSettings()
	local set = {}
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		set[s .. "m"] = math.Clamp(cvInt(CV[s .. "m"]), 0, 2)
		set[s .. "c"] = cvInt(CVX[s].tint) ~= 0 and SpaceGrid.ColorInt(cvInt(COL[s][1]), cvInt(COL[s][2]), cvInt(COL[s][3])) or nil
		set[s .. "t"] = texNorm(cvStr(CVX[s].tex))
		set[s .. "s"] = math.Clamp(cvInt(CVX[s].size), 1, #SpaceGrid.PaintSizes)
	end
	if cvInt(SpaceGrid.PaintSameCV) ~= 0 then SpaceGrid.PaintLink(set) end
	return set
end
-- (a look picked in the menu means "use it": the surface's mode goes to "paint")
local function chosen(s) if cvInt(CV[s .. "m"]) ~= 1 then RunConsoleCommand(CV[s .. "m"], "1") end end

-- ---- the texture lists: the kit's, the material tool's (popular), the last used, and every texture of the game
local KIT = { "", "models/spacegrid/sg_hull", "models/spacegrid/sg_panel", "models/spacegrid/sg_deck", "models/spacegrid/sg_frame",
	"models/spacegrid/sg_trim", "models/spacegrid/sg_hazard", "models/spacegrid/sg_pad", "models/spacegrid/sg_solar" }
-- (each page: the kit's look, its own finishes, the other page's, then the kit's materials)
local function kitList(s)
	local l = { "" }
	local first = FIN_FIRST[s]
	for _, f in ipairs(SpaceGrid.PaintFinishes[first]) do l[#l + 1] = FINISH .. f end
	for _, f in ipairs(SpaceGrid.PaintFinishes[first == "o" and "i" or "o"]) do l[#l + 1] = FINISH .. f end
	for k = 2, #KIT do l[#l + 1] = KIT[k] end
	return l
end
-- a texture's name as shown: the kit's finishes by their name, the others by their path
local function texLabel(t)
	if t == "" then return SpaceGrid.T("paint.kit_look") end
	if string.sub(t, 1, #FINISH) == FINISH then return SpaceGrid.T("paint.fin." .. string.sub(t, #FINISH + 1)) end
	return t
end
local function popular()
	local out, seen = {}, {}
	for _, m in ipairs(list.Get("OverrideMaterials") or {}) do
		local t = texNorm(m)
		if t and not seen[t] then seen[t] = true out[#out + 1] = t end
	end
	return out
end
local RECENT_FILE = "spacegrid_paint_recent.txt"
local recent
local function recentList()
	if not recent then
		recent = {}
		for _, t in ipairs(util.JSONToTable(file.Read(RECENT_FILE, "DATA") or "") or {}) do
			t = texNorm(t)
			if t then recent[#recent + 1] = t end
		end
	end
	return recent
end
local function remember(t)
	if not t or t == "" then return end
	local l = recentList()
	table.RemoveByValue(l, t)
	table.insert(l, 1, t)
	while #l > 40 do table.remove(l) end
	file.Write(RECENT_FILE, util.TableToJSON(l))
end

-- every material of the game (its files: the game's, mounted games', addons'): found folder by folder in the background,
-- a few milliseconds per frame, the first time the list is opened. Folders of screen pictures, icons and effects are left
-- out (no wall textures there).
local SKIP = { vgui = true, console = true, hud = true, gui = true, icon16 = true, icon32 = true, icon64 = true, spawnicons = true,
	effects = true, particle = true, particles = true, sprites = true, decals = true, overlays = true, skybox = true, tools = true,
	engine = true, pp = true, voice = true, debug = true, editor = true, perftest = true, sun = true }
local index = { list = {}, done = false, running = false }
SpaceGrid.PaintIndex = index
function SpaceGrid.PaintIndexStart()
	if index.running or index.done then return end
	index.running = true
	index.t0 = SysTime()
	local queue, qi, seen = { "materials/" }, 1, {}
	hook.Add("Think", "SpaceGrid.PaintIndex", function()
		local t0 = SysTime()
		while SysTime() - t0 < 0.0015 do   -- (one folder can take 3-4 ms on its own)
			local dir = queue[qi]
			if not dir then
				hook.Remove("Think", "SpaceGrid.PaintIndex")
				table.sort(index.list)
				index.running, index.done = false, true
				index.ms = (SysTime() - index.t0) * 1000
				return
			end
			qi = qi + 1
			local files, dirs = file.Find(dir .. "*", "GAME")
			for _, f in ipairs(files or {}) do
				if string.lower(string.sub(f, -4)) == ".vmt" then
					local t = texNorm(string.sub(dir, 11) .. string.sub(f, 1, -5))
					if t and not seen[t] then seen[t] = true index.list[#index.list + 1] = t end
				end
			end
			for _, d in ipairs(dirs or {}) do
				if not (dir == "materials/" and SKIP[string.lower(d)]) then queue[#queue + 1] = dir .. d .. "/" end
			end
		end
	end)
end

-- a texture's small picture (an unlit copy of its picture); a few made per frame, so a page of them does not stall
local thumbs, budgetFrame = {}, -1
local slowFrame = -1
--
--
--
--
local origins, games = {}, nil
function SpaceGrid.PaintTexOrigin(t)
	if not t or t == "" or string.sub(t, 1, 17) == "models/spacegrid/" then return nil end
	local o = origins[t]
	if o == nil then
		o = false
		local p = "materials/" .. t .. ".vmt"
		if not file.Exists(p, "MOD") and not file.Exists(p, "hl2") then
			if not games then
				games = {}
				for _, g in ipairs(engine.GetGames() or {}) do
					if g.mounted and g.folder ~= "hl2" then games[#games + 1] = g end
				end
			end
			for _, g in ipairs(games) do
				if file.Exists(p, g.folder) then o = g.title break end
			end
			if not o and file.Exists(p, "THIRDPARTY") then o = "" end
		end
		origins[t] = o
	end
	return o or nil
end
-- the hint for such a texture (nil: everyone has it)
local function needText(t)
	local o = SpaceGrid.PaintTexOrigin(t)
	if not o then return nil end
	return o == "" and SpaceGrid.T("paint.needs_addon") or string.format(SpaceGrid.T("paint.needs"), o)
end
SpaceGrid.PaintNeedText = needText
-- The same for a picture in the list, spread over frames: where a texture comes from takes a few file lookups, and a
-- page of 120 pictures asked all at once stalled a frame for 75-150 ms (measured). A frame looks up at most 1 ms
-- worth; a picture not yet known shows its mark a moment later. Returns the hint, false (none) or nil (not yet).
local needFrame, needUsed = 0, 0
local function needTextSoon(t)
	if origins[t] ~= nil or t == "" or string.sub(t, 1, 17) == "models/spacegrid/" then return needText(t) or false end
	local f = FrameNumber()
	if f ~= needFrame then needFrame, needUsed = f, 0 end
	if needUsed > 0.001 then return nil end
	local t0 = SysTime()
	local r = needText(t) or false
	needUsed = needUsed + (SysTime() - t0)
	return r
end

local function thumbOf(t)
	local v = thumbs[t]
	if v ~= nil then return v or nil end
	-- One new picture a frame, and none in the frame after a slow one: the game reads each texture from disk the first
	-- time (measured: 10-30 ms each, three in one frame stalled it for 58 ms when the "All" list opened)
	local f = FrameNumber()
	if f == budgetFrame or f == slowFrame then return nil end
	budgetFrame = f
	local t0 = SysTime()
	local src = SpaceGrid.PaintTexSource(t)
	v = src and CreateMaterial("sgthumb_" .. util.CRC(t), "UnlitGeneric", { ["$basetexture"] = src.base, ["$vertexcolor"] = "1" }) or false
	if SysTime() - t0 > 0.008 then slowFrame = f + 1 end
	thumbs[t] = v
	return v or nil
end
-- the kit's look of a surface as a picture: its grey copy under a colour, else the kit's own
local function kitThumb(s, tinted)
	local key = "kit:" .. s .. (tinted and "p" or "")
	local v = thumbs[key]
	if v == nil then
		local d = BASE[MATS[MAIN[s]].base]
		v = CreateMaterial("sgthumb_" .. key:gsub("%W", "_"), "UnlitGeneric", { ["$basetexture"] = tinted and d.tex or d.kit, ["$vertexcolor"] = "1" })
		thumbs[key] = v
	end
	return v
end

-- The C menu's window draws itself (dark, light text), whatever Derma skin the player has: with some dark skins the
-- drop-down was a white field with white text
local WC = {
	bg = Color(14, 20, 30, 245), bar = Color(24, 32, 46, 255), field = Color(10, 14, 22, 255), edge = Color(44, 70, 110, 255),
	button = Color(36, 52, 76, 255), hover = Color(52, 80, 118, 255), accent = Color(56, 150, 240, 255),
	text = Color(225, 235, 245, 255), dim = Color(150, 165, 185, 255),
}
local function darkField(p)
	p.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, self.Hovered and WC.hover or WC.field)
		surface.SetDrawColor((self.HasFocus and self:HasFocus() or self.Hovered) and WC.accent or WC.edge)
		surface.DrawOutlinedRect(0, 0, w, h)
		if not self.DrawTextEntryText then return end
		local hint = self:GetText() == "" and self:GetPlaceholderText()
		if hint and hint ~= "" then draw.SimpleText(hint, "DermaDefault", 5, h / 2, WC.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER) end
		self:DrawTextEntryText(WC.text, WC.accent, WC.text)
	end
	if p.SetTextColor then p:SetTextColor(WC.text) end
end
local function darkButton(b)
	b:SetTextColor(WC.text)
	b.Paint = function(self, w, h)
		draw.RoundedBox(4, 0, 0, w, h, (self.Depressed or self.SGOn) and WC.accent or self.Hovered and WC.hover or WC.button)
	end
end
local function darkCombo(cb)
	darkField(cb)
	local open = cb.OpenMenu
	cb.OpenMenu = function(self, ...)
		open(self, ...)
		local m = self.Menu
		if not IsValid(m) then return end
		m.Paint = function(_, w, h) draw.RoundedBox(4, 0, 0, w, h, WC.bar) end
		for _, o in ipairs(m:GetCanvas():GetChildren()) do
			if o.SetTextColor then
				o:SetTextColor(WC.text)
				o.Paint = function(self2, w, h) if self2.Hovered then draw.RoundedBox(4, 0, 0, w, h, WC.hover) end end
			end
		end
	end
end
-- a label: light on the window, the skin's dark text in the tool's panel
local function label(parent, text, dark, bold)
	local l = vgui.Create("DLabel", parent)
	l:SetText(text)
	l:SetFont(bold and "DermaDefaultBold" or "DermaDefault")
	if dark then l:SetTextColor(WC.text) else l:SetDark(true) end
	return l
end
-- a drop-down that follows a ConVar (the tool's right click and the window's "take" change them)
local function cvCombo(parent, cvName, choices, dark)
	local cb = vgui.Create("DComboBox", parent)
	for k, text in ipairs(choices) do cb:AddChoice(text, k, cvInt(cvName) == choices.base + k - 1) end
	cb.OnSelect = function(_, idx) RunConsoleCommand(cvName, tostring(choices.base + idx - 1)) end
	local baseThink = cb.Think
	cb.Think = function(self)
		if baseThink then baseThink(self) end
		local v = math.Clamp(cvInt(cvName) - choices.base + 1, 1, #choices)
		if self.SGShown ~= v then
			self.SGShown = v
			self:ChooseOptionID(v)
		end
	end
	if dark then darkCombo(cb) end
	return cb
end

-- one surface's page: the look (keep / paint / original), a preview of it, the colour, the textures and their size.
-- wide: two columns (the C menu's window), else one under the other (the tool's panel). dark: the window's own look.
local MODES = { "paint.keep", "paint.paint", "paint.original" }
local CATS = { "kit", "popular", "recent", "all" }
local PAGE = 120   -- (pictures shown at once; "more" shows the next ones)
local function surfacePage(parent, s, wide, dark)
	local T = SpaceGrid.T
	local page = vgui.Create("DPanel", parent)
	page:SetPaintBackground(false)
	-- (with "Same look everywhere" on, the inside, ceiling and floor pages show the Outside page's look: a line says so,
	-- their own controls below it are dimmed and do nothing)
	local note
	if s ~= "o" then
		note = label(page, T("paint.same_on"), dark, true)
		note:Dock(TOP)
		note:SetTall(20)
		note:SetTextColor(Color(255, 150, 40))
	end
	local body = page
	if note then
		body = vgui.Create("DPanel", page)
		body:SetPaintBackground(false)
		body:Dock(FILL)
	end
	local left, right = body, body
	if wide then
		left = vgui.Create("DPanel", body)
		left:SetPaintBackground(false)
		left:Dock(LEFT)
		left:SetWide(250)
		left:DockMargin(0, 0, 8, 0)
		right = vgui.Create("DPanel", body)
		right:SetPaintBackground(false)
		right:Dock(FILL)
	end
	if note then
		page.Think = function(self)
			local same = cvInt(SpaceGrid.PaintSameCV) ~= 0
			if self.SGSame ~= same then
				self.SGSame = same
				note:SetVisible(same)
				body:SetAlpha(same and 70 or 255)
				body:SetMouseInputEnabled(not same)
				self:InvalidateLayout()
			end
		end
	end
	local function row(p, h, parentPanel)
		p:SetParent(parentPanel)
		p:Dock(TOP)
		p:DockMargin(0, 2, 0, 2)
		p:SetTall(h)
		return p
	end
	local function tinted() return cvInt(CVX[s].tint) ~= 0 end
	local function color() return Color(cvInt(COL[s][1]), cvInt(COL[s][2]), cvInt(COL[s][3])) end

	-- the look: keep / paint / original
	row(cvCombo(nil, CV[s .. "m"], { base = 0, T(MODES[1]), T(MODES[2]), T(MODES[3]) }, dark), 22, left)
	-- the preview: the look a click gives, with the texture's name
	local pv = row(vgui.Create("DPanel"), 64, left)
	pv.Paint = function(self, w, h)
		local t = texNorm(cvStr(CVX[s].tex))
		local c = tinted() and color() or color_white
		local m = t and thumbOf(t) or (not t and kitThumb(s, tinted())) or nil
		surface.SetDrawColor(dark and WC.field or Color(40, 40, 40))
		surface.DrawRect(0, 0, h, h)
		if m then
			surface.SetMaterial(m)
			surface.SetDrawColor(c)
			surface.DrawTexturedRect(2, 2, h - 4, h - 4)
		end
		local name = texLabel(t or "")
		if #name > 34 then name = "..." .. string.sub(name, -31) end
		draw.SimpleText(name, "DermaDefault", h + 8, h / 2 - 8, dark and WC.text or Color(30, 30, 30), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		local z = SpaceGrid.PaintSizes[math.Clamp(cvInt(CVX[s].size), 1, #SpaceGrid.PaintSizes)]
		draw.SimpleText(t and (T("paint.size") .. ": " .. z) or "", "DermaDefault", h + 8, h / 2 + 8, dark and WC.dim or Color(80, 80, 80), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end
	-- (a texture others may not have: which game or addon they need - else they see the kit's look)
	local need = row(label(nil, "", dark), 30, left)
	need:SetWrap(true)
	need:SetTextColor(Color(255, 170, 60))
	need.Think = function(self)
		local txt = needText(texNorm(cvStr(CVX[s].tex))) or ""
		if self:GetText() ~= txt then self:SetText(txt) end
	end
	-- the colour: on / off, and the mixer
	local tint = row(vgui.Create("DCheckBoxLabel"), 18, left)
	tint:SetText(T("paint.color"))
	tint:SetConVar(CVX[s].tint)
	if dark then tint:SetTextColor(WC.text) else tint:SetDark(true) end
	local mix = row(vgui.Create("DColorMixer"), wide and 196 or 170, left)
	mix:SetPalette(true)
	mix:SetAlphaBar(false)
	mix:SetWangs(true)
	mix:SetConVarR(COL[s][1])
	mix:SetConVarG(COL[s][2])
	mix:SetConVarB(COL[s][3])
	if dark then for _, w in ipairs({ mix.txtR, mix.txtG, mix.txtB }) do if IsValid(w) then darkField(w) end end end
	-- (picking a colour means painting with it: colour on, mode "paint". Only when the player works the mixer - it also
	-- says "changed" when it takes its colour from the ConVars, e.g. as it opens: that happens in its ConVarThink)
	local baseCVT = mix.ConVarThink
	mix.ConVarThink = function(self)
		self.SGSync = true
		baseCVT(self)
		self.SGSync = nil
	end
	mix.ValueChanged = function(self)
		if self.SGSync then return end
		if not tinted() then RunConsoleCommand(CVX[s].tint, "1") end
		chosen(s)
	end
	-- the size of the texture's tiles
	local sizes = { base = 1 }
	for k, z in ipairs(SpaceGrid.PaintSizes) do sizes[k] = T("paint.size") .. ": " .. z end
	row(cvCombo(nil, CVX[s].size, sizes, dark), 22, left)

	-- the textures: a row of lists, a search field, the pictures
	local tabs = row(vgui.Create("DPanel"), 24, right)
	tabs:SetPaintBackground(false)
	local search = row(vgui.Create("DTextEntry"), 22, right)
	search:SetPlaceholderText(T("paint.search"))
	search:SetUpdateOnType(true)
	if dark then darkField(search) end
	local status = row(label(nil, "", dark), 16, right)
	local scroll = vgui.Create("DScrollPanel", right)
	if wide then scroll:Dock(FILL) else row(scroll, 230, right) end
	local grid = vgui.Create("DIconLayout", scroll)
	grid:Dock(TOP)   -- (it grows with its pictures, the list scrolls; docked to fill, it stayed two rows high)
	grid:SetSpaceX(4)
	grid:SetSpaceY(4)
	local cat, shown, results = "kit", PAGE, {}

	local function tile(t)
		local b = grid:Add("DButton")
		b:SetText("")
		b:SetSize(t == "" and 120 or 58, 58)
		local nt = needTextSoon(t)
		b:SetTooltip(texLabel(t) .. (nt and ("\n" .. nt) or ""))
		-- (each picture as the texture is - under a dark colour most of them could not be told apart; the colour with
		-- the chosen texture shows in the preview above and on the part itself)
		b.Paint = function(self, w, h)
			local m = t == "" and kitThumb(s, false) or thumbOf(t)
			surface.SetDrawColor(dark and WC.field or Color(40, 40, 40))
			surface.DrawRect(0, 0, w, h)
			if m then
				surface.SetMaterial(m)
				surface.SetDrawColor(color_white)
				surface.DrawTexturedRect(2, 2, w - 4, h - 4)
			elseif thumbs[t] == false and t ~= "" then
				-- (a material without a picture of its own - water, a patch of another: it would only paint the kit's look)
				self:Remove()
				table.RemoveByValue(results, t)
				if page.SGStatus then page.SGStatus() end
				timer.Simple(0, function() if IsValid(grid) then grid:Layout() end end)
				return
			end
			if nt == nil then   -- (where it comes from: looked up when a frame has time, see needTextSoon)
				nt = needTextSoon(t)
				if nt then self:SetTooltip(texLabel(t) .. "\n" .. nt) end
			end
			if nt then   -- (an orange corner: others may not have it)
				surface.SetDrawColor(255, 150, 40)
				draw.NoTexture()
				surface.DrawPoly({ { x = w - 16, y = 2 }, { x = w - 2, y = 2 }, { x = w - 2, y = 16 } })
			end
			local on = (texNorm(cvStr(CVX[s].tex)) or "") == t
			if on or self.Hovered then
				surface.SetDrawColor(on and WC.accent or WC.hover)
				surface.DrawOutlinedRect(0, 0, w, h, on and 3 or 2)
			end
			if t == "" then
				surface.SetDrawColor(0, 0, 0, 170)
				surface.DrawRect(3, h - 19, w - 6, 16)
				draw.SimpleText(T("paint.kit_look"), "DermaDefault", w / 2, h - 11, WC.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
			end
		end
		b.DoClick = function()
			RunConsoleCommand(CVX[s].tex, t)
			if t == "" and cvInt(CVX[s].tint) == 0 then
				RunConsoleCommand(CV[s .. "m"], "2")   -- (the kit's texture without a colour: the original look)
			else
				chosen(s)
			end
			remember(t)
		end
		return b
	end
	local more
	local function fill()
		grid:Clear()
		for k = 1, math.min(#results, shown) do tile(results[k]) end
		if #results > shown then
			more = grid:Add("DButton")
			more:SetText(T("paint.more"))
			more:SetSize(120, 58)
			darkButton(more)
			more.DoClick = function() shown = shown + PAGE fill() end
		end
		grid:Layout()
	end
	local function refresh()
		local src
		if cat == "kit" then src = kitList(s)
		elseif cat == "popular" then src = popular()
		elseif cat == "recent" then src = recentList()
		else
			SpaceGrid.PaintIndexStart()
			src = index.list
		end
		local words = string.Explode(" ", string.lower(string.Trim(search:GetValue() or "")))
		results = {}
		for _, t in ipairs(src) do
			local ok = true
			for _, w in ipairs(words) do if w ~= "" and not string.find(t, w, 1, true) then ok = false break end end
			if ok then results[#results + 1] = t end
		end
		shown = PAGE
		fill()
		page.SGStatus()
	end
	page.SGStatus = function()
		if cat == "all" and not index.done then
			status:SetText(string.format(T("paint.indexing"), #index.list))
		else
			status:SetText(#results == 0 and T("paint.none_found") or string.format(T("paint.found"), #results))
		end
	end
	-- (typing: the list is made anew once the player pauses, not at every letter)
	search.OnValueChange = function() page.SGSearchDue = RealTime() + 0.25 end
	local btns = {}
	for k, c in ipairs(CATS) do
		local b = vgui.Create("DButton", tabs)
		b:SetText(T("paint.cat_" .. c))
		b:Dock(LEFT)
		b:DockMargin(0, 0, 3, 0)
		b:SetWide(wide and 86 or 64)
		darkButton(b)
		b.DoClick = function()
			cat = c
			for _, o in ipairs(btns) do o.SGOn = o == b end
			refresh()
		end
		btns[k] = b
	end
	btns[1].SGOn = true
	-- (while the whole game is searched, the list grows: shown anew every second)
	local baseThink = page.Think
	page.Think = function(self)
		if baseThink then baseThink(self) end
		if self.SGSearchDue and self.SGSearchDue < RealTime() then
			self.SGSearchDue = nil
			refresh()
		end
		if cat == "all" and (index.running or self.SGWasRunning) and (self.SGNext or 0) < RealTime() then
			self.SGNext = RealTime() + 1
			self.SGWasRunning = index.running
			refresh()
		end
	end
	refresh()
	page.SGRefresh = refresh
	return page
end

-- the two surfaces as tabs
local function surfaceSheet(parent, wide, dark)
	local T = SpaceGrid.T
	local sheet = vgui.Create("DPropertySheet", parent)
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		local page = surfacePage(sheet, s, wide, dark)
		local tab = sheet:AddSheet(T(SpaceGrid.PaintSurfaceText[s]), page)
		if dark and tab and IsValid(tab.Tab) then
			tab.Tab:SetTextColor(WC.text)
			tab.Tab.Paint = function(self, w, h) draw.RoundedBoxEx(4, 0, 0, w, h, self:IsActive() and WC.button or WC.bar, true, true, false, false) end
		end
	end
	if dark then sheet.Paint = function(_, w, h) draw.RoundedBox(4, 0, 20, w, h - 20, WC.bar) end end
	return sheet
end

-- ---- the saved look for new parts
local NEW_FILE = "spacegrid_paint_new.txt"
local newLook   -- (false: none saved yet; a table without entries: the kit's own look)
function SpaceGrid.PaintNewLook()
	if newLook == nil then
		local t = util.JSONToTable(file.Read(NEW_FILE, "DATA") or "")
		newLook = istable(t) and (SpaceGrid.PaintNorm(t) or {}) or false
	end
	return newLook
end
local function tellNew()
	local p = SpaceGrid.PaintNewLook()
	if not p then return end
	local set = {}
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		set[s .. "m"], set[s .. "c"], set[s .. "t"], set[s .. "s"] = 1, p[s], p[s .. "t"], p[s .. "s"]
	end
	net.Start("SpaceGrid.NewLook")
	writeSet(set)
	net.SendToServer()
end
hook.Add("InitPostEntity", "SpaceGrid.NewLook", tellNew)
if IsValid(LocalPlayer()) then tellNew() end   -- (this file read again in the game)
function SpaceGrid.PaintNewSave()
	newLook = SpaceGrid.PaintMix(nil, SpaceGrid.PaintSettings()) or {}
	file.Write(NEW_FILE, util.TableToJSON(newLook))
	tellNew()
end

-- the switch, the saved look as four small pictures (outside, inside, ceiling, floor) and the button that saves it.
-- save: with the button (where the look is chosen: the paint tool and the C menu's window)
local function newStrip(dark)
	local strip = vgui.Create("DPanel")
	strip:SetTall(44)
	strip.Paint = function(self, w, h)
		local p = SpaceGrid.PaintNewLook()
		if not p then return end
		for k, s in ipairs(SpaceGrid.PaintSurfaces) do
			local x = (k - 1) * (h + 4)
			local t, c = p[s .. "t"], p[s]
			local m = t and thumbOf(t) or (not t and kitThumb(s, c ~= nil)) or nil
			surface.SetDrawColor(dark and WC.field or Color(40, 40, 40))
			surface.DrawRect(x, 0, h, h)
			if m then
				surface.SetMaterial(m)
				if c then surface.SetDrawColor(SpaceGrid.IntColor(c)) else surface.SetDrawColor(color_white) end
				surface.DrawTexturedRect(x + 2, 2, h - 4, h - 4)
			end
		end
	end
	-- (which picture is which: the word under the mouse)
	strip.Think = function(self)
		local s = SpaceGrid.PaintSurfaces[math.floor(self:CursorPos() / (self:GetTall() + 4)) + 1]
		local tip = s and SpaceGrid.PaintNewLook() and SpaceGrid.T(SpaceGrid.PaintSurfaceText[s]) or ""
		if self.SGTip ~= tip then self.SGTip = tip self:SetTooltip(tip ~= "" and tip or false) end
	end
	return strip
end
-- (switched on with nothing saved yet: the look that is set now)
local function newSwitched(_, on) if on and not SpaceGrid.PaintNewLook() then SpaceGrid.PaintNewSave() end end
function SpaceGrid.PaintNewControls(form, save)
	local T = SpaceGrid.T
	form:CheckBox(T("paint.new"), SpaceGrid.PaintNewCV).OnChange = newSwitched
	form:ControlHelp(T("paint.new_help"))
	form:AddItem(newStrip(false))
	if save then form:Button(T("paint.new_save")).DoClick = SpaceGrid.PaintNewSave end
end

function SpaceGrid.PaintControls(form)
	form:CheckBox(SpaceGrid.T("paint.same"), SpaceGrid.PaintSameCV)
	form:ControlHelp(SpaceGrid.T("paint.same_help"))
	local sheet = surfaceSheet(form, false, false)
	sheet:SetTall(640)
	form:AddItem(sheet)
end

-- the C menu's window: the settings, then which part: this part / the whole ship / default look / take its paint
function SpaceGrid.OpenPaintWindow(prop, hull, tr)
	if not IsValid(hull) or not hull.SG or not tr then return end
	local part = SpaceGrid.PaintPartAt(hull, tr.HitPos, tr.HitNormal)
	if not part then return end
	local T = SpaceGrid.T
	local pid = part.id
	if IsValid(SpaceGrid.PaintFrame) then SpaceGrid.PaintFrame:Remove() end
	local f = vgui.Create("DFrame")
	SpaceGrid.PaintFrame = f
	f:SetTitle(T("paint.window") .. ": " .. SpaceGrid.PartName(SpaceGrid.Parts[part.t] or { id = part.t }))
	-- (movable and resizable; it opens where it was last left, at its last size - the first time beside the mouse)
	local W, H = math.min(680, ScrW() - 20), math.min(600, ScrH() - 20)
	local x, y
	local was = string.Explode(" ", cookie.GetString("spacegrid_paintwin", ""))
	if #was == 4 then
		W, H = math.Clamp(tonumber(was[3]) or W, 540, ScrW()), math.Clamp(tonumber(was[4]) or H, 540, ScrH())
		x, y = math.Clamp(tonumber(was[1]) or 0, 0, ScrW() - W), math.Clamp(tonumber(was[2]) or 0, 0, ScrH() - H)
	else
		local mx, my = input.GetCursorPos()
		x, y = math.Clamp(mx + 16, 0, ScrW() - W), math.Clamp(my - H / 2, 0, ScrH() - H)
	end
	f:SetSize(W, H)
	f:SetPos(x, y)
	f:SetSizable(true)
	f:SetMinWidth(math.min(540, ScrW()))    -- (smaller, the palette and the tile size were cut off)
	f:SetMinHeight(math.min(540, ScrH()))
	f:SetScreenLock(true)
	f:MakePopup()
	-- (its own look; no minimise / maximise buttons - they did nothing)
	f.btnMinim:SetVisible(false)
	f.btnMaxim:SetVisible(false)
	f.lblTitle:SetTextColor(WC.text)
	f.Paint = function(_, w, h)
		draw.RoundedBox(6, 0, 0, w, h, WC.bg)
		draw.RoundedBoxEx(6, 0, 0, w, 24, WC.bar, true, true, false, false)
	end
	local function send(whole, set)
		if not IsValid(hull) or not hull.SG or not hull.SG.parts[pid] then return end
		prop:MsgStart()
		net.WriteEntity(hull)
		net.WriteUInt(pid, 16)
		net.WriteBool(whole)
		writeSet(set or SpaceGrid.PaintSettings())
		prop:MsgEnd()
	end
	local bottom = vgui.Create("DPanel", f)
	bottom:SetPaintBackground(false)
	bottom:Dock(BOTTOM)
	bottom:SetTall(56)
	bottom:DockMargin(0, 4, 0, 0)
	local rows = {}
	local function buttons(by, defs)
		local btns = {}
		for _, d in ipairs(defs) do
			local b = vgui.Create("DButton", bottom)
			b:SetText(d[1])
			darkButton(b)
			b.DoClick = d[2]
			btns[#btns + 1] = b
		end
		rows[#rows + 1] = { y = by, list = btns }
	end
	-- (the buttons share the window's width, whatever its size)
	bottom.PerformLayout = function(self, bw)
		for _, r in ipairs(rows) do
			local n = #r.list
			local w = math.floor((bw - (n - 1) * 4) / n)
			for k, b in ipairs(r.list) do
				b:SetPos((k - 1) * (w + 4), r.y)
				b:SetSize(k == n and bw - (k - 1) * (w + 4) or w, 24)
			end
		end
	end
	buttons(0, {
		{ T("paint.this_part"), function() send(false) end },
		{ T("paint.whole_ship"), function() send(true) end },
	})
	buttons(28, {
		{ T("paint.default_part"), function() send(false, SpaceGrid.PaintDefaultSet) end },
		{ T("paint.default_ship"), function() send(true, SpaceGrid.PaintDefaultSet) end },
		{ T("paint.take"), function()
			local p = IsValid(hull) and hull.SG and hull.SG.parts[pid]
			if not p then return end
			if SpaceGrid.Sounds.tool.paint_take then SpaceGrid.Play(LocalPlayer(), SpaceGrid.Sounds.tool.paint_take, 65, 0.5) end
			RunConsoleCommand(SpaceGrid.PaintSameCV, SpaceGrid.PaintIsSame(p.paint) and "1" or "0")
			for _, s in ipairs(SpaceGrid.PaintSurfaces) do
				local q = p.paint
				local c, t = q and q[s], q and q[s .. "t"]
				RunConsoleCommand(CV[s .. "m"], (c or t) and "1" or "2")
				RunConsoleCommand(CVX[s].tint, c and "1" or "0")
				if c then
					local r, g, b = SpaceGrid.IntColor(c)
					RunConsoleCommand(COL[s][1], tostring(r))
					RunConsoleCommand(COL[s][2], tostring(g))
					RunConsoleCommand(COL[s][3], tostring(b))
				end
				RunConsoleCommand(CVX[s].tex, t or "")
				RunConsoleCommand(CVX[s].size, tostring(q and q[s .. "s"] or SIZE_DEFAULT))
			end
		end },
	})
	local same = vgui.Create("DCheckBoxLabel", f)
	same:Dock(TOP)
	same:DockMargin(2, 2, 0, 4)
	same:SetText(T("paint.same") .. "  -  " .. T("paint.same_help"))
	same:SetConVar(SpaceGrid.PaintSameCV)
	same:SetTextColor(WC.text)
	-- (new parts in the saved look: the switch, its pictures, the button that saves the look set here)
	local new = vgui.Create("DPanel", f)
	new:SetPaintBackground(false)
	new:Dock(TOP)
	new:SetTall(26)
	new:DockMargin(2, 2, 0, 6)
	local sw = vgui.Create("DCheckBoxLabel", new)
	sw:SetText(T("paint.new"))
	sw:SetConVar(SpaceGrid.PaintNewCV)
	sw:SetTextColor(WC.text)
	sw:SetTooltip(T("paint.new_help"))
	sw.OnChange = newSwitched
	sw:Dock(LEFT)
	sw:SetWide(200)
	local strip = newStrip(true)
	strip:SetParent(new)
	strip:Dock(LEFT)
	strip:SetWide(120)
	local keep = vgui.Create("DButton", new)
	keep:SetText(T("paint.new_save"))
	keep:SetTooltip(T("paint.new_help"))
	darkButton(keep)
	keep:Dock(FILL)
	keep:DockMargin(6, 0, 0, 0)
	keep.DoClick = SpaceGrid.PaintNewSave
	local sheet = surfaceSheet(f, true, true)
	sheet:Dock(FILL)
	-- the part the window is for, in the paint it would get, while the window is open
	local baseThink = f.Think
	f.Think = function(self)
		baseThink(self)
		if not IsValid(hull) or not hull.SG or not hull.SG.parts[pid] then self:Remove() return end
		SpaceGrid.SetPaintPreview(hull, pid, SpaceGrid.PaintMix(hull.SG.parts[pid].paint, SpaceGrid.PaintSettings()))
	end
	f.OnRemove = function(self)
		SpaceGrid.SetPaintPreview(nil)
		local px, py = self:GetPos()
		cookie.Set("spacegrid_paintwin", ("%d %d %d %d"):format(px, py, self:GetWide(), self:GetTall()))
	end
end

-- the menu word in the game's language
local function words() language.Add("spacegrid.prop.paint", SpaceGrid.T("prop.paint")) end
SpaceGrid.OnLanguage("PaintWords", words)
