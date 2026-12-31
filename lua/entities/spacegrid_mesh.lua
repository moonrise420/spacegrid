-- SpaceGrid: one merged mesh of a baked block of a ship (lua/spacegrid/cl_mesh.lua). Made on the client only, as a
-- child of the hull; the game lights and culls it like any model.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Mesh"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_BOTH

if CLIENT then
	function ENT:GetRenderMesh() return self.SGRender end

	-- (a wreck: drawn burnt dark, lua/spacegrid/cl_fx.lua)
	local function draw(self)
		local t = SpaceGrid.IsWreck and SpaceGrid.IsWreck(self:GetParent()) and SpaceGrid.WreckTint
		if t then render.SetColorModulation(t[1], t[2], t[3]) end
		-- (a ship with hull breaches in this view: the walls are cut open there, lua/spacegrid/cl_breach.lua)
		local h = self.SGBHull
		if not (h and h.SGHoles and SpaceGrid.BreachDraw(self, h)) then self:DrawModel() end
		if t then render.SetColorModulation(1, 1, 1) end
	end

	--
	--
	--
	local function drawMulti(self, trans)
		local hull = self.SGHull
		local paint = IsValid(hull) and SpaceGrid.PartPaint and SpaceGrid.PartPaint(hull, self.SGPid)
		for _, sub in ipairs(self.SGMulti) do
			if sub.trans == trans then
				local mat = sub.mat
				if paint and sub.surf and SpaceGrid.PaintSurfaceMaterial then
					local pm = SpaceGrid.PaintSurfaceMaterial(paint, sub.surf)
					if pm then mat = pm end
				end
				sub.r.Mesh, sub.r.Material = sub.im, mat
				self.SGRender = sub.r
				draw(self)
				self.SGDrawn = (self.SGDrawn or 0) + 1   -- (counted: the tests ask whether it draws)
			end
		end
		self.SGRender = nil
	end

	-- solid materials in the solid pass, glass in the see-through pass; the game lights the mesh like a model
	function ENT:Draw()
		if self.SGMulti then drawMulti(self, false) return end
		if self.SGRender and not self.SGTrans then draw(self) end
	end

	function ENT:DrawTranslucent()
		if self.SGMulti then drawMulti(self, true) return end
		if self.SGRender and self.SGTrans then draw(self) end
	end
end
