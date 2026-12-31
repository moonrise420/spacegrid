-- SpaceGrid: the paint tool (sh_paint.lua holds the paint itself). Pick a look for the outside plates, the inside
-- walls, the ceilings and the floors (each apart) in the menu - a colour, a texture of the game or both; for each surface: keep what the part has, paint
-- it, or back to the kit's own look. "Same look everywhere" (on at first): the Outside page's look goes on every surface -
-- one click paints a part inside and out. Aim at a part: it
-- shows the new paint before the click. Left = paint the part, Sprint + left = the whole ship, right = take the
-- aimed part's paint into the menu, reload = the kit's own look (Sprint: the whole ship). The same
-- settings are in the context menu: hold C, right click a ship, "Paint ...".
TOOL.Tab = "SpaceGridKit"
TOOL.Category = "Build"
TOOL.Name = "#tool.spacegrid_paint.name"
TOOL.Command = nil
TOOL.ConfigName = ""
TOOL.ClientConVar["o_mode"] = "1"
TOOL.ClientConVar["o_r"] = "70"
TOOL.ClientConVar["o_g"] = "92"
TOOL.ClientConVar["o_b"] = "128"
TOOL.ClientConVar["i_mode"] = "0"
TOOL.ClientConVar["i_r"] = "200"
TOOL.ClientConVar["i_g"] = "196"
TOOL.ClientConVar["i_b"] = "184"
-- (ceilings and floors: kept until a look is picked; a light grey and a dark steel to start from)
TOOL.ClientConVar["c_mode"] = "0"
TOOL.ClientConVar["c_r"] = "214"
TOOL.ClientConVar["c_g"] = "214"
TOOL.ClientConVar["c_b"] = "208"
TOOL.ClientConVar["f_mode"] = "0"
TOOL.ClientConVar["f_r"] = "90"
TOOL.ClientConVar["f_g"] = "96"
TOOL.ClientConVar["f_b"] = "104"
for _, s in ipairs({ "o", "i", "c", "f" }) do
	TOOL.ClientConVar[s .. "_tint"] = "1"
	TOOL.ClientConVar[s .. "_tex"] = ""
	TOOL.ClientConVar[s .. "_size"] = "3"
end
-- (one look on every surface - the Outside page's - until switched off: sh_paint.lua, SpaceGrid.PaintLink)
TOOL.ClientConVar["same"] = "1"
-- (new parts start in the player's saved look: sh_paint.lua, SpaceGrid.PaintNew)
TOOL.ClientConVar["new"] = "0"
TOOL.Information = { { name = "left" }, { name = "left_ship" }, { name = "right" }, { name = "reload" } }

if CLIENT then
	local function words()
		for _, k in ipairs({ "name", "desc", "left", "left_ship", "right", "reload" }) do
			language.Add("tool.spacegrid_paint." .. k, SpaceGrid.T("tool.paint." .. k))
		end
	end
	SpaceGrid.OnLanguage("PaintToolWords", words)
end

local function settings(tool)
	local set = {}
	for _, s in ipairs(SpaceGrid.PaintSurfaces) do
		set[s .. "m"] = math.Clamp(math.floor(tool:GetClientNumber(s .. "_mode")), 0, 2)
		set[s .. "c"] = tool:GetClientNumber(s .. "_tint") ~= 0
			and SpaceGrid.ColorInt(tool:GetClientNumber(s .. "_r"), tool:GetClientNumber(s .. "_g"), tool:GetClientNumber(s .. "_b")) or nil
		set[s .. "t"] = SpaceGrid.PaintTexNorm(tool:GetClientInfo(s .. "_tex"))
		set[s .. "s"] = math.Clamp(math.floor(tool:GetClientNumber(s .. "_size")), 1, #SpaceGrid.PaintSizes)
	end
	if tool:GetClientNumber("same") ~= 0 then SpaceGrid.PaintLink(set) end
	return set
end

-- the ship and the part the aim is on
local function aimed(tr)
	local hull = SpaceGrid.PaintHullOf(tr.Entity)
	if not tr.Hit or not IsValid(hull) or not hull.SpaceGridHull or not hull.SG then return nil end
	return hull, SpaceGrid.PaintPartAt(hull, tr.HitPos, tr.HitNormal)
end

local function act(tool, tr, set)
	local ply = tool:GetOwner()
	local hull, part = aimed(tr)
	if not part then return false end
	if CLIENT then return true end
	if (ply.SGPaintNext or 0) > CurTime() then return false end
	ply.SGPaintNext = CurTime() + 0.1
	local whole = ply:KeyDown(IN_SPEED)
	local n = SpaceGrid.PaintAction(ply, hull, part.id, whole, set)
	if n > 0 then SpaceGrid.Play(tr.HitPos, SpaceGrid.PaintSound(set, whole), 65, 0.5) end
	return n > 0
end

function TOOL:LeftClick(tr)
	return act(self, tr, settings(self))
end

function TOOL:Reload(tr)
	return act(self, tr, SpaceGrid.PaintDefaultSet)
end

function TOOL:RightClick(tr)
	local _, part = aimed(tr)
	if not part then return false end
	if CLIENT then return false end
	SpaceGrid.PaintTake(self:GetOwner(), part.paint)
	SpaceGrid.Play(tr.HitPos, SpaceGrid.Sounds.tool.paint_take, 65, 0.5)
	SpaceGrid.Say(self:GetOwner(), "say.paint_taken")
	return false
end

if CLIENT then
	-- the preview: the aimed part in the paint a click would give it (not in a seat, not with another tool). It follows
	-- the aim at once - on a part it shows, off it the part is back to its own paint the same frame. Steady at edges by
	-- place, not by time: the part shown stays only while the aim is within NEAR pixels of it, so a hand resting on an
	-- edge or a seam does not flip it on and off, and every real move off it clears or moves it at once.
	-- (at an edge the aim went on and off the part every few frames. The first fix held the preview 0.3 s after the aim
	-- left and waited 0.08-0.12 s before showing.)
	--
	--
	local NEAR = 3
	local shown   -- (hull, pid) shown now
	local function showOn(hull, part)
		shown = { hull = hull, pid = part.id }
		SpaceGrid.SetPaintPreview(hull, part.id, SpaceGrid.PaintMix(part.paint, SpaceGrid.PaintSettings()))
	end
	local function clear()
		shown = nil
		SpaceGrid.SetPaintPreview(nil)
	end
	-- is the part shown within NEAR pixels of the aim? (four traces that far up, down, left and right of it)
	local function nearShown(ply, tr)
		local h = shown.hull
		if not IsValid(h) then return nil end
		local ang = tr.Normal:Angle()
		local px = math.tan(math.rad(ply:GetFOV() / 2)) * 1.5 / ScrH()   -- (one pixel, as a slope: GMod's fov is a 4:3 width)
		local r, u = ang:Right() * px * NEAR, ang:Up() * px * NEAR
		for _, off in ipairs({ r, -r, u, -u }) do
			local t2 = util.TraceLine({ start = tr.StartPos, endpos = tr.StartPos + (tr.Normal + off):GetNormalized() * 32768, filter = ply })
			local h2, p2 = aimed(t2)
			if h2 == h and p2 and p2.id == shown.pid then return p2 end
		end
		return nil
	end
	-- (each frame, one frame after the aim - the game takes the mouse after Think. In PreRender it was in the same frame,
	-- but there parts cannot be taken apart: "Entity:Remove cannot be called while rendering")
	hook.Add("Think", "SpaceGrid.PaintPreview", function()
		if IsValid(SpaceGrid.PaintFrame) then shown = nil return end   -- (the C menu's window shows its own part)
		local ply = LocalPlayer()
		local wep = IsValid(ply) and ply:GetActiveWeapon()
		if not IsValid(wep) or ply:InVehicle() or wep:GetClass() ~= "gmod_tool" or GetConVarString("gmod_toolmode") ~= "spacegrid_paint" then
			if shown then clear() end
			return
		end
		local tr = ply:GetEyeTrace()
		local hull, part = aimed(tr)
		if shown and not (part and shown.hull == hull and shown.pid == part.id) then
			-- (the aim is off the part shown: keep it only while the aim is a few pixels from it)
			local p = nearShown(ply, tr)
			if p then hull, part = shown.hull, p end
		end
		-- (the part shown is redrawn every frame: the settings may change while it is aimed at)
		if part then showOn(hull, part) elseif shown then clear() end
	end)
end

function TOOL.BuildCPanel(panel)
	local T = SpaceGrid.T
	panel:Help(T("paint.help"))
	panel:Help(T("paint.cmenu"))
	SpaceGrid.PaintNewControls(panel, true)
	SpaceGrid.PaintControls(panel)
	local b = panel:Button(T("paint.to_build"))
	b.DoClick = function() spawnmenu.ActivateTool("spacegrid_build") end
end
