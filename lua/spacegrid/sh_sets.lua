-- SpaceGrid: ready-made rooms. A set is a list of parts that is chosen, shown and placed like one part: one click builds
-- the whole room, one undo takes it away. On the ship it is nothing but its parts - each can be painted, swapped or taken
-- off by itself, its beds, desks and lockers work as they always do, and no ship stores that they came as a set.
-- The rooms themselves: sh_sets_data.lua.
SpaceGrid.Sets = SpaceGrid.Sets or {}

-- def = { name, order, parts = { { "part id", x, y, z, yaw, pitch, roll }, ... } } - in the space of the set (cells of 128,
-- as the parts; pitch and roll only for what stands on a wall, a roof or a belly)
function SpaceGrid.RegisterSet(id, def)
	local st = SpaceGrid.NewState()
	def.set = {}
	def.boxes = {}
	for i, m in ipairs(def.parts) do
		local p = SpaceGrid.Parts[m[1]] and SpaceGrid.StateAdd(st, m[1], Vector(m[2], m[3], m[4]), Angle(m[6] or 0, m[5] or 0, m[7] or 0))
		if not p then ErrorNoHalt("SpaceGrid: the room " .. id .. " has no part " .. tostring(m[1]) .. "\n") return nil end
		def.set[i] = { t = m[1], pos = p.pos, ang = p.ang }
		def.boxes[i] = { p.mn, p.mx }
	end
	-- its openings: those its parts leave open (the doorways), the biggest first
	def.ports = {}
	for _, p in SortedPairs(st.parts) do
		for k, f in ipairs(p.ports) do
			if not p.links[k] and not SpaceGrid.IsMount(f.type) then
				def.ports[#def.ports + 1] = { pos = f.pos, dir = f.dir, up = f.up, type = f.type }
			end
		end
	end
	local function size(p) local t = SpaceGrid.PortTypes[p.type] return t and t.w * t.h or 0 end
	for i, p in ipairs(def.ports) do p.n = i end
	table.sort(def.ports, function(a, b) if size(a) ~= size(b) then return size(a) > size(b) end return a.n < b.n end)
	def.family, def.class, def.mass = "set", "R", 0
	def.model = SpaceGrid.Parts[def.parts[1][1]].model
	SpaceGrid.Sets[id] = def
	return SpaceGrid.RegisterPart(id, def)
end

-- the place of one of its parts when the set stands at pos, ang (hull space, or the world for a preview)
function SpaceGrid.SetPlace(m, pos, ang, free)
	local p, a = LocalToWorld(m.pos, m.ang, pos, ang)
	if free then return p, a end
	return SpaceGrid.SnapPos(p), SpaceGrid.Snap90(a)
end

-- does one of its parts sit in a part of the ship (sh_core.lua, StateOverlap)
function SpaceGrid.SetOverlap(st, def, pos, ang, ignore)
	local mn, mx = SpaceGrid.PartBounds(def, pos, ang)
	local near = false
	for _, o in pairs(st.parts) do
		if mn.x < o.mx.x and mx.x > o.mn.x and mn.y < o.mx.y and mx.y > o.mn.y and mn.z < o.mx.z and mx.z > o.mn.z then near = true break end
	end
	if not near then return nil end
	for _, m in ipairs(def.set) do
		local p, a = SpaceGrid.SetPlace(m, pos, ang)
		local o = SpaceGrid.StateOverlap(st, SpaceGrid.Parts[m.t], p, a, ignore)
		if o then return o end
	end
	return nil
end

if SERVER then
	-- add a part, or all parts of a set, with the paint of what it snaps on. Returns the list of the new parts, or nil
	-- (via: the walls between two sizes that come along, sh_core.lua BridgePlacement; they stand last in the list)
	function SpaceGrid.AddAny(hull, typ, lpos, lang, via)
		local def = SpaceGrid.Parts[typ]
		local list, walls = {}, {}
		for i, v in ipairs(via or {}) do
			walls[i] = SpaceGrid.AddPart(hull, v.t, v.pos, v.ang)
		end
		for _, m in ipairs(def and def.set or { { t = typ } }) do
			local p, a = lpos, lang
			if m.pos then p, a = SpaceGrid.SetPlace(m, lpos, lang) end
			local part, why = SpaceGrid.AddPart(hull, m.t, p, a)
			if not part then
				for _, q in ipairs(list) do SpaceGrid.StateRemove(hull.SG, q.id) end
				for _, q in ipairs(walls) do SpaceGrid.StateRemove(hull.SG, q.id) end
				return nil, why
			end
			list[#list + 1] = part
		end
		for _, q in ipairs(walls) do list[#list + 1] = q end
		if SpaceGrid.PaintInherit then
			for i = #list, 1, -1 do SpaceGrid.PaintInherit(hull, list[i]) end
			-- (a room takes the paint of the ship it is set on in all its parts, not only at the door)
			local paint
			for _, q in ipairs(list) do paint = paint or q.paint end
			if paint and list[2] then for _, q in ipairs(list) do q.paint = q.paint or paint end end
		end
		return list
	end
end
