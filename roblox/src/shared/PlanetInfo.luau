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
	-- Stage 1's deep forest (tools/ForestBuilder.luau)
	landing = "Landing Ledge",
	roots = "The Roots",
	lanternWalk = "Lantern Walk",
	mushroom = "Mushroom Shelf",
	cliffside = "Cliffside",
	clearing = "Vault Clearing",
	crossing = "Mossy Crossing",
	canopy = "The Canopy",
	rock = "Inside the Cliff",
	hollow = "Inside the Hollow Tree",
	tunnels = "The Burrow",
	shroomHop = "Shroom Hop",
}

export type CapsuleInfo = { name: string, zone: string }

PlanetInfo.CAPSULES = {
	{ name = "Ship Capsule", zone = "landing" },
	{ name = "Spring Capsule", zone = "roots" },
	{ name = "Lantern Capsule", zone = "lanternWalk" },
	{ name = "Fuzzling Capsule", zone = "mushroom" },
	{ name = "Ledge Capsule", zone = "cliffside" },
	{ name = "Hollow Capsule", zone = "hollow" },
	{ name = "Echo Capsule", zone = "tunnels" },
	{ name = "Breezy Capsule", zone = "cliffside" },
	{ name = "Peekaboo Capsule", zone = "clearing" },
	{ name = "Shroom Capsule", zone = "shroomHop" },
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
	start = "Find the 10 glowing Data Capsules hidden in the forest and bring them to the Vault in the clearing. Stay out of the Glitch Goo!",
	controls = "Space twice to double jump. Shift to dash. Hold Space while falling to slow fall. Jump at a wall to bounce off it.",
	found = "Capsule found! %d / 10. Bring them to the Vault.",
	slotted = "%d capsule%s slotted into the Vault. %d / 10 home.",
	waiting = "The Vault hums softly. It is waiting for all 10 capsules.",
	allHome = "All 10 capsules are home. The Vault wakes.",
}

return PlanetInfo
