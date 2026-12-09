--!strict
--[[
	PlanetInfo (ModuleScript, ReplicatedStorage > SoSShared > PlanetInfo)

	The names the game shows for the planet's zones and the 10 Data Capsules.
	Rename anything here: the planet builder, the capsule counter and the
	messages all read their names from this one list.

	The capsule order follows the design doc: 1 is next to the spawn, 10 is the
	hardest, on the Sky Islet.
]]

local PlanetInfo = {}

PlanetInfo.ZONES = {
	meadow = "Landing Meadow",
	vault = "Vault Hill",
	woods = "Whisper Woods",
	pond = "Glowpond",
	cave = "Echo Cave",
	marsh = "Shroom Marsh",
	cliffs = "Breezy Cliffs",
	islet = "Sky Islet",
}

export type CapsuleInfo = { name: string, zone: string }

PlanetInfo.CAPSULES = {
	{ name = "Meadow Capsule", zone = "meadow" },
	{ name = "Stepping Stone Capsule", zone = "pond" },
	{ name = "Treetop Capsule", zone = "woods" },
	{ name = "Fuzzling Capsule", zone = "woods" },
	{ name = "Cave Capsule", zone = "cave" },
	{ name = "Mushroom Capsule", zone = "marsh" },
	{ name = "Waterfall Capsule", zone = "pond" },
	{ name = "Cliff Capsule", zone = "cliffs" },
	{ name = "Peekaboo Capsule", zone = "marsh" },
	{ name = "Sky Islet Capsule", zone = "islet" },
} :: { CapsuleInfo }

PlanetInfo.CAPSULES_TOTAL = #PlanetInfo.CAPSULES

--- "Treetop Capsule, Whisper Woods"
function PlanetInfo.describe(index: number): string
	local c = PlanetInfo.CAPSULES[index]
	if not c then
		return "Data Capsule"
	end
	return `{c.name}, {PlanetInfo.ZONES[c.zone] or c.zone}`
end

-- Device messages (design doc, "Phase 1 moments").
PlanetInfo.MESSAGES = {
	start = "Find the 10 glowing Data Capsules and bring them to the Vault on the hill.",
	controls = "Space twice to double jump. Shift to roll, then Space to long jump. Shift in the air to dash.",
	found = "Capsule found! %d / 10. Bring them to the Vault.",
	slotted = "%d capsule%s slotted into the Vault. %d / 10 home.",
	waiting = "The Vault hums softly. It is waiting for all 10 capsules.",
	allHome = "All 10 capsules are home. The Vault wakes.",
}

return PlanetInfo
