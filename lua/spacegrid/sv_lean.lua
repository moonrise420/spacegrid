-- SpaceGrid: people in a flying ship stand upright. The game leans every person into the way they moved since their last
-- thought; a ship moves them 12 units a tick, so they leaned by 45 degrees in flight and 53 in boost. Who is carried by a
-- ship does not lean. What they walk themselves is far too slow to lean anybody.
local people, look = {}, 0
-- (the game sets it in the person's own thought: taken off right before the server sends the frame, or it is set again)
local done = -1
-- (who just came aboard, from the first moment: looked for only every quarter of a second, one lean got out to the players' games
-- and stayed there, 6 to 11 degrees until long after the flight -, rcpeople on a real server) (and
-- whoever is carried without his feet on the deck: one who landed on a barrel in a flying ship leaned 40 degrees for good, a
-- player's game never lets go of a lean it got -, leanwhy)
local function aboard(e)
	return IsValid(e.SGShownIn) or (e.SGAboard ~= nil and IsValid(e.SGAboard.hull))
end
function SpaceGrid.NoLean(e)
	if not table.HasValue(people, e) then people[#people + 1] = e end
end
hook.Add("SetupPlayerVisibility", "SpaceGrid.Lean", function()
	local tick = engine.TickCount()
	if done == tick then return end
	done = tick
	local now = CurTime()
	if now > look then
		look = now + 0.25
		people = {}
		for _, e in ipairs(ents.FindByClass("npc_*")) do
			if e:IsNPC() and aboard(e) then people[#people + 1] = e end
		end
	end
	for _, e in ipairs(people) do
		if IsValid(e) and aboard(e) then
			e:SetSaveValue("m_vecLean", vector_origin)
			e:SetSaveValue("m_vecShift", vector_origin)
		end
	end
end)
