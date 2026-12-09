--[[
	Checks Mission.luau: capsule and shield timelines, outcome text and debrief tips,
	using the API README test vectors (passphrase froggy). Run outside Roblox:

	    luau roblox/tests/mission.spec.luau
]]

local Mission = require("../src/shared/Mission")

local failures = 0
local function check(name: string, got: any, want: any)
	if got ~= want then
		failures += 1
		print(string.format("FAIL %s: got %s, want %s", name, tostring(got), tostring(want)))
	end
end

local function waves(a: boolean, b: boolean, c: boolean)
	return {
		{ wave = 1, survived = a, cracked_by = if a then nil else "entropy", ttc_seconds = 1 },
		{ wave = 2, survived = b, cracked_by = if b then nil else "rules", ttc_seconds = 1 },
		{ wave = 3, survived = c, cracked_by = if c then nil else "entropy", ttc_seconds = 1 },
	}
end

-- Froggy!23: survives Wave 1 only -> damaged, 4 kept, 1 segment left.
local w = waves(true, false, false)
local caps = Mission.capsuleTimeline(w, 4)
check("damaged caps 1", caps.afterWave[1], 10)
check("damaged caps 2", caps.afterWave[2], 7)
check("damaged caps 3", caps.afterWave[3], 4)
local segs = Mission.segmentTimeline(w)
check("damaged segs", segs[3], 1)

-- Froggy_P@ssw0rd!: fails Wave 2 only -> damaged, 7 kept.
w = waves(true, false, true)
caps = Mission.capsuleTimeline(w, 7)
check("one fail caps 3", caps.afterWave[3], 7)
check("one fail segs", Mission.segmentTimeline(w)[3], 2)

-- froggy: fails all -> breached, the last capsule goes at the outcome.
w = waves(false, false, false)
caps = Mission.capsuleTimeline(w, 0)
check("breached caps 1", caps.afterWave[1], 7)
check("breached caps 3", caps.afterWave[3], 1)
check("breached final", caps.final, 0)
check("breached segs", Mission.segmentTimeline(w)[3], 0)

-- Secured.
w = waves(true, true, true)
check("secured caps", Mission.capsuleTimeline(w, 10).afterWave[3], 10)
check("secured first crack", Mission.firstCrack(w), nil)
check("damaged first crack", Mission.firstCrack(waves(true, false, false)).wave, 2)

check("outcome secured", Mission.outcomeText({ outcome = "secured", capsules_kept = 10 }).title, "VAULT SECURED")
check("outcome damaged", Mission.outcomeText({ outcome = "damaged", capsules_kept = 4 }).title, "VAULT DAMAGED")
check("outcome breached", Mission.outcomeText({ outcome = "breached", capsules_kept = 0 }).title, "VAULT BREACHED")

-- Tips
local secured = Mission.tips({ entropy_bits = 88.7, waves = waves(true, true, true) })
check("secured tips", #secured, 2)
local timeUp = Mission.tips({ entropy_bits = 0, timer_expired = true, waves = waves(false, false, false) })
check("time-up tips", #timeUp, 1)
local weak = Mission.tips({ entropy_bits = 29.66, waves = waves(true, false, false) })
check("weak tips mention length", string.find(weak[#weak - 2] or "", "longer", 1, true) ~= nil, true)

check("reason dictionary", string.find(Mission.crackReason(1, "dictionary"), "1,000", 1, true) ~= nil, true)
check("reason entropy wave 3", string.find(Mission.crackReason(3, "entropy"), "50 bits", 1, true) ~= nil, true)
check("demo guess wave 1", Mission.demoGuess(1, 1), "123456")
check("demo guess wraps", Mission.demoGuess(1, #Mission.DEMO_GUESSES[1] + 1), "123456")
check("demo guess wave 3 length", #Mission.demoGuess(3, 1), 3)

if failures == 0 then
	print("All Mission checks passed.")
else
	error(string.format("%d Mission check(s) failed", failures))
end
