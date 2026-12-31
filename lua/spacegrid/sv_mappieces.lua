-- SpaceGrid: how many pieces of the map lie round a ship. The physics lists every block of what moves with every piece in its reach
-- (sv_crowd.lua), and the map counts like a ship: each brush is a piece, each hill (a displacement) is made of single triangles,
-- up to 512 a hill - gm_construct has 2095 brushes and 20,992 triangles. A ship of 24 blocks among 1400 of them, and the game was gone
-- Measured: the reach is the ship's own radius and the way its tips move in a tenth of a second. The brushes
-- come from the world's body; the hills, and the solid static props, are only written in the map's file.
local places   -- { { x, y, z, radius, pieces }, ... }

-- a lump of the map's file as something numbers can be read from (packed ones too: LZMA)
local function lump(f, ofs, len, packed)
	if len <= 0 then return nil end
	if not packed then
		return {
			len = len,
			f32 = function(o) f:Seek(ofs + o) return f:ReadFloat() end,
			i32 = function(o) f:Seek(ofs + o) return f:ReadLong() end,
			u16 = function(o) f:Seek(ofs + o) return f:ReadUShort() end,
			u8 = function(o) f:Seek(ofs + o) return f:ReadByte() end,
		}
	end
	f:Seek(ofs)
	local raw = f:Read(len)
	if not raw or raw:sub(1, 4) ~= "LZMA" then return nil end
	local s1, s2, s3, s4 = raw:byte(9, 12)
	local size = s1 + s2 * 256 + s3 * 65536 + s4 * 16777216
	-- (Valve's head: "LZMA", size, packed size, 5 bytes of settings; the usual one: settings, size in 8 bytes)
	local d = util.Decompress(raw:sub(13, 17) .. raw:sub(5, 8) .. "\0\0\0\0" .. raw:sub(18, 17 + size))
	if not d or #d == 0 then return nil end
	local function u32(o) local a, b, c, e = d:byte(o + 1, o + 4) return a + b * 256 + c * 65536 + e * 16777216 end
	return {
		len = #d,
		i32 = function(o) local v = u32(o) return v >= 2147483648 and v - 4294967296 or v end,
		u16 = function(o) local a, b = d:byte(o + 1, o + 2) return a + b * 256 end,
		u8 = function(o) return d:byte(o + 1) end,
		f32 = function(o)
			local v = u32(o)
			if v == 0 or v == 2147483648 then return 0 end
			local sign = v >= 2147483648 and -1 or 1
			if sign < 0 then v = v - 2147483648 end
			return sign * math.ldexp(1 + (v % 8388608) / 8388608, math.floor(v / 8388608) - 127)
		end,
	}
end

local function place(out, pts, n)
	local x, y, z = 0, 0, 0
	for _, p in ipairs(pts) do x, y, z = x + p[1], y + p[2], z + p[3] end
	x, y, z = x / #pts, y / #pts, z / #pts
	local r = 0
	for _, p in ipairs(pts) do r = math.max(r, (p[1] - x) ^ 2 + (p[2] - y) ^ 2 + (p[3] - z) ^ 2) end
	out[#out + 1] = { x, y, z, math.sqrt(r), n }
end

local function hills(f, L, out)
	local info, verts, faces, edges, surf, dv = L(26), L(3), L(7), L(12), L(13), L(33)
	if not (info and verts and faces and edges and surf and dv) then return end
	for i = 0, math.floor(info.len / 176) - 1 do
		local b = 176 * i
		local sx, sy, sz = info.f32(b), info.f32(b + 4), info.f32(b + 8)
		local first, power, face = info.i32(b + 12), info.i32(b + 20), info.u16(b + 36)
		local e0, ne = faces.i32(56 * face + 4), faces.u16(56 * face + 8)
		if ne == 4 and power >= 2 and power <= 4 then
			local c, near, at = {}, math.huge, 1
			for k = 0, 3 do
				local s = surf.i32(4 * (e0 + k))
				local v = edges.u16(4 * math.abs(s) + (s >= 0 and 0 or 2))
				local p = { verts.f32(12 * v), verts.f32(12 * v + 4), verts.f32(12 * v + 8) }
				c[k + 1] = p
				local d = (p[1] - sx) ^ 2 + (p[2] - sy) ^ 2 + (p[3] - sz) ^ 2
				if d < near then near, at = d, k end
			end
			local q = {}
			for k = 0, 3 do q[k + 1] = c[(at + k) % 4 + 1] end
			-- 16 patches a hill, their corners at their real height
			local side = 2 ^ power
			local step, g = side / 4, {}
			for r = 0, 4 do
				g[r] = {}
				for k = 0, 4 do
					local u, w, p = r / 4, k / 4, {}
					local o = 20 * (first + r * step * (side + 1) + k * step)
					local far = dv.f32(o + 12)
					for a = 1, 3 do
						p[a] = (q[1][a] * (1 - u) + q[2][a] * u) * (1 - w) + (q[4][a] * (1 - u) + q[3][a] * u) * w + dv.f32(o + 4 * (a - 1)) * far
					end
					g[r][k] = p
				end
			end
			for r = 0, 3 do for k = 0, 3 do place(out, { g[r][k], g[r + 1][k], g[r][k + 1], g[r + 1][k + 1] }, 2 * step * step) end end
		end
	end
end

-- (static props: how many pieces one has is not known here, most have a few)
local function props(f, out)
	f:Seek(8 + 16 * 35)
	local ofs = f:ReadLong()
	f:Seek(ofs)
	for i = 0, math.Clamp(f:ReadLong(), 0, 64) - 1 do
		f:Seek(ofs + 4 + 16 * i)
		local id, flags, _, at, len = f:ReadLong(), f:ReadUShort(), f:ReadUShort(), f:ReadLong(), f:ReadLong()
		if id == 1936749168 then   -- (sprp)
			local d = lump(f, at, len, bit.band(flags, 1) > 0)
			if not d then return end
			local o = 4 + 128 * d.i32(0)
			o = o + 4 + 2 * d.i32(o)
			local n = d.i32(o)
			o = o + 4
			if n <= 0 or n > 65535 then return end
			local size = math.floor((d.len - o) / n)
			if size < 32 then return end
			for k = 0, n - 1 do
				local b = o + size * k
				if d.u8(b + 30) == 6 then out[#out + 1] = { d.f32(b), d.f32(b + 4), d.f32(b + 8), 64, 4 } end
			end
			return
		end
	end
end

local function read()
	local out = {}
	local w = game.GetWorld()
	w = IsValid(w) and w:GetPhysicsObject() or w and w.GetPhysicsObject and w:GetPhysicsObject()
	for _, tris in ipairs(IsValid(w) and w:GetMeshConvexes() or {}) do
		local pts = {}
		for i, v in ipairs(tris) do pts[i] = { v.pos.x, v.pos.y, v.pos.z } end
		if #pts > 0 then
			-- (the middle of its box: a floor of 16,000 units is near when its edge is)
			local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
			for _, p in ipairs(pts) do for a = 1, 3 do lo[a], hi[a] = math.min(lo[a], p[a]), math.max(hi[a], p[a]) end end
			out[#out + 1] = { (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2, (lo[3] + hi[3]) / 2, 0, 1, (hi[1] - lo[1]) / 2, (hi[2] - lo[2]) / 2, (hi[3] - lo[3]) / 2 }
		end
	end
	local brushes = #out
	local f = file.Open("maps/" .. game.GetMap() .. ".bsp", "rb", "GAME")
	if f then
		local function L(n)
			f:Seek(8 + 16 * n)
			local ofs, len = f:ReadLong(), f:ReadLong()
			f:ReadLong()
			return lump(f, ofs, len, f:ReadLong() ~= 0)
		end
		-- (a map in some other way: counted without)
		local ok, err = pcall(hills, f, L, out)
		if not ok then MsgN("[SpaceGrid] the map's hills could not be counted: " .. tostring(err)) end
		pcall(props, f, out)
		f:Close()
	end
	local all = 0
	for _, p in ipairs(out) do all = all + p[5] end
	return out, all, brushes
end

local total
function SpaceGrid.MapPieces()
	if not places then places, total = read() end
	return places, total
end

-- the pieces of the map within r of a place
function SpaceGrid.MapNear(pos, r)
	local n, x, y, z = 0, pos.x, pos.y, pos.z
	for _, p in ipairs(SpaceGrid.MapPieces()) do
		local a, b, c = p[1] - x, p[2] - y, p[3] - z
		if p[6] then
			a, b, c = math.max(math.abs(a) - p[6], 0), math.max(math.abs(b) - p[7], 0), math.max(math.abs(c) - p[8], 0)
			if a * a + b * b + c * c < r * r then n = n + 1 end
		else
			local e = r + p[4]
			if a * a + b * b + c * c < e * e then n = n + p[5] end
		end
	end
	return n
end
-- (read once while the map starts, not when the first ship is let go)
hook.Add("InitPostEntity", "SpaceGrid.MapPieces", function() timer.Simple(2, SpaceGrid.MapPieces) end)
