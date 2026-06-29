--!strict
-- Areas.luau  (ReplicatedStorage.Shared.data.Areas)
--
-- Zones. The current playable map is the STARTER zone ("zone1") — free, no gate,
-- auto-unlocked on join. EXPANSION zones (added later, once they exist in-world)
-- get a force-field gate near spawn + a Region3 zone behind it + an unlock rule;
-- AreaService builds a gate ONLY for entries that have a `gateOffset`, and the
-- client tweens it open when the server reports it unlocked. Positions are
-- OFFSETS from spawn.

local Areas = {}

-- unlock kinds: { kind = "none" } (free) | { kind = "level"|"rebirths"|"fruits", value = n }
Areas.defs = {
	{ id = "zone1", name = "Starter Isle", unlock = { kind = "none" } }, -- starting area: free, no gate

	-- EXPANSION TEMPLATE (uncomment + position once the expansion is built in-world):
	-- {
	--   id = "highlands", name = "The Highlands",
	--   gateOffset = { 0, 4, -64 }, gateSize = { 44, 14, 3 },
	--   regionOffset = { 0, 30, -130 }, regionSize = { 140, 90, 130 },
	--   unlock = { kind = "level", value = 20 }, color = { 90, 160, 255 },
	-- },
}

local byId: { [string]: any } = {}
for _, a in ipairs(Areas.defs) do
	byId[a.id] = a
end

-- Look up an area def by id.
function Areas.get(id: string): any?
	return byId[id]
end

-- Does a profile satisfy an area's unlock condition right now?
function Areas.meets(def: any, profile: any): boolean
	local u = def.unlock
	if u.kind == "none" then
		return true
	elseif u.kind == "level" then
		return profile.Level >= u.value
	elseif u.kind == "rebirths" then
		return (profile.Rebirths or 0) >= u.value
	elseif u.kind == "fruits" then
		local n = 0
		for _ in pairs(profile.OwnedFruits or {}) do
			n += 1
		end
		return n >= u.value
	end
	return false
end

-- Human-readable requirement text (for "locked" hints in the UI / toasts).
function Areas.requirementText(def: any): string
	local u = def.unlock
	if u.kind == "level" then
		return "Reach level " .. u.value
	elseif u.kind == "rebirths" then
		return "Rebirth " .. u.value .. "x"
	elseif u.kind == "fruits" then
		return "Own " .. u.value .. " fruits"
	end
	return "Locked"
end

return Areas
