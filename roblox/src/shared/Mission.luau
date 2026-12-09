--!strict
--[[
	Mission (ModuleScript, ReplicatedStorage > SoSShared > Mission)

	The words and numbers the game shows during the mission: the briefing, what each
	attack wave does, why a wave got in, how many capsules are left after each wave,
	and the debrief tips. No Roblox objects, so it can be tested outside Studio
	(roblox/tests/mission.spec.luau).

	The verdicts themselves always come from the Security API (POST /analyze).
	This module only turns them into player-facing text.
]]

local Mission = {}

Mission.CAPSULES_TOTAL = 10
Mission.CAPSULES_LOST_PER_FAILED_WAVE = 3
Mission.SEGMENTS_TOTAL = 3

export type WaveInfo = {
	wave: number,
	attack: string,
	name: string,
	threshold: number, -- bits of effective entropy needed to hold
	rate: string, -- guesses per second, in words
	explain: string, -- one line shown while the wave runs
	realWorld: string, -- the real attack it stands for (debrief)
}

-- Same order and thresholds as api/src/scoring.js.
Mission.WAVES = {
	{
		wave = 1,
		attack = "dictionary",
		name = "Dictionary attack",
		threshold = 28,
		rate = "10,000 guesses a second",
		explain = "The attacker tries the 1,000 most common leaked passwords, one after another.",
		realWorld = "Attackers start with lists of passwords leaked from real websites, because so many people reuse them.",
	},
	{
		wave = 2,
		attack = "rules",
		name = "Rule-based attack",
		threshold = 36,
		rate = "1,000,000 guesses a second",
		explain = "The attacker tries 50,000 leaked passwords and undoes tricks like @ for a, 0 for o and numbers on the end.",
		realWorld = "Cracking tools apply the same small changes people make, like P@ssw0rd or Summer2024!.",
	},
	{
		wave = 3,
		attack = "brute_force",
		name = "Brute-force attack",
		threshold = 50,
		rate = "1,000,000,000 guesses a second",
		explain = "The attacker tries every possible combination of characters, starting with the shortest.",
		realWorld = "Graphics cards can test billions of guesses a second, so only long, varied passwords survive.",
	},
} :: { WaveInfo }

function Mission.waveInfo(wave: number): WaveInfo
	return Mission.WAVES[wave] or Mission.WAVES[1]
end

--[[
	Cosmetic guesses that scroll past while a wave runs. They are examples of what
	each attack tries. They never include the player's password, and the result
	does not depend on them.
]]
Mission.DEMO_GUESSES = {
	[1] = { "123456", "password", "qwerty", "iloveyou", "111111", "abc123", "dragon", "monkey", "letmein", "football", "sunshine", "princess", "admin", "welcome", "shadow", "master" },
	[2] = { "P@ssw0rd", "dr4gon!", "m0nkey1", "Sunshine2024", "qwerty123!", "l3tm31n", "Football#1", "iloveyou99", "Pr1ncess!", "$hadow7", "W3lcome2025", "Master!!" },
}
local BRUTE_CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#$%&*?"

--- One cosmetic guess for the scrolling ticker. `n` counts up while the wave runs.
function Mission.demoGuess(wave: number, n: number, random: Random?): string
	local list = Mission.DEMO_GUESSES[wave]
	if list then
		return list[(n - 1) % #list + 1]
	end
	local length = math.clamp(3 + n // 6, 3, 12)
	local chars = table.create(length)
	for i = 1, length do
		local k = if random then random:NextInteger(1, #BRUTE_CHARS) else math.random(1, #BRUTE_CHARS)
		chars[i] = string.sub(BRUTE_CHARS, k, k)
	end
	return table.concat(chars)
end

--- Why a wave got in, in words a player understands.
function Mission.crackReason(wave: number, crackedBy: string?): string
	if crackedBy == "dictionary" then
		return "Your password, or the part you added to the passphrase, is on the list of the 1,000 most common passwords."
	elseif crackedBy == "rules" then
		return "Once simple tricks were undone, your password matched one of 50,000 leaked passwords."
	end
	local info = Mission.waveInfo(wave)
	return string.format(
		"Your password was too short or too simple for this attack. Holding it needs at least %d bits.",
		info.threshold
	)
end

--[[
	Capsules left after each wave, for the playback. Each failed wave costs 3 capsules,
	and a breached vault loses the rest. `finalKept` is the API's vault.capsules_kept,
	which always wins.
	Returns { afterWave = {k1, k2, k3}, final = kept }.
]]
function Mission.capsuleTimeline(waves: { any }, finalKept: number)
	local kept = Mission.CAPSULES_TOTAL
	local afterWave = {}
	for i, w in waves do
		if not w.survived then
			kept = math.max(0, kept - Mission.CAPSULES_LOST_PER_FAILED_WAVE)
		end
		-- Never show fewer capsules mid-playback than the final count.
		afterWave[i] = math.max(kept, finalKept)
	end
	return { afterWave = afterWave, final = finalKept }
end

--- Shield segments left after each wave: one is lost per failed wave.
function Mission.segmentTimeline(waves: { any }): { number }
	local left = Mission.SEGMENTS_TOTAL
	local out = {}
	for i, w in waves do
		if not w.survived then
			left = math.max(0, left - 1)
		end
		out[i] = left
	end
	return out
end

-- rgb is {r, g, b} (0-255), so this module needs no Roblox types.
export type Outcome = { title: string, subtitle: string, rgb: { number } }

function Mission.outcomeText(vault: any): Outcome
	local kept = vault.capsules_kept or 0
	if vault.outcome == "secured" then
		return {
			title = "VAULT SECURED",
			subtitle = "All three attacks failed. All 10 Data Capsules are safe.",
			rgb = { 70, 210, 120 },
		}
	elseif vault.outcome == "damaged" then
		return {
			title = "VAULT DAMAGED",
			subtitle = string.format(
				"The vault held, but %d of 10 Data Capsules were stolen. %d are safe.",
				10 - kept,
				kept
			),
			rgb = { 240, 170, 50 },
		}
	end
	return {
		title = "VAULT BREACHED",
		subtitle = "Every attack got in. All 10 Data Capsules were stolen.",
		rgb = { 230, 70, 70 },
	}
end

--- The attack that got in first, or nil if none did.
function Mission.firstCrack(waves: { any }): any?
	for _, w in waves do
		if not w.survived then
			return w
		end
	end
	return nil
end

--[[
	Debrief tips, most useful first. Uses only the API result (never the password).
	Returns a list of short sentences.
]]
function Mission.tips(result: any): { string }
	local tips = {}
	local bits = result.entropy_bits or 0
	local sawDictionary, sawRules, sawEntropy = false, false, false
	for _, w in result.waves or {} do
		if w.cracked_by == "dictionary" then
			sawDictionary = true
		elseif w.cracked_by == "rules" then
			sawRules = true
		elseif w.cracked_by == "entropy" then
			sawEntropy = true
		end
	end

	if result.timer_expired and bits == 0 then
		table.insert(
			tips,
			"Time ran out and your password was empty or missing the passphrase, so every attack got in. Real websites reject passwords that break their rules too."
		)
		return tips
	end

	if sawDictionary then
		table.insert(
			tips,
			"Avoid common passwords and patterns like 123456, qwerty or password, even next to the passphrase. They are the very first guesses."
		)
	end
	if sawRules then
		table.insert(
			tips,
			"Swapping letters for symbols (@ for a, 0 for o) or adding 123! to the end are the first tricks cracking tools undo. Add unrelated words or random characters instead."
		)
	end
	if sawEntropy and bits < 50 then
		-- About 6.5 bits per extra character drawn from all four character types.
		local more = math.max(1, math.ceil((50 - bits) / 6.5))
		table.insert(
			tips,
			string.format(
				"Make it longer. Every extra character multiplies the guesses needed. About %d more mixed characters would reach 50 bits and hold against brute force.",
				more
			)
		)
		table.insert(tips, "Mix uppercase and lowercase letters, digits and symbols to give attackers more to guess.")
	end
	if #tips == 0 then
		table.insert(
			tips,
			"Great work: long and unpredictable beats clever. Use a different password for every account, and a password manager to remember them."
		)
	end
	table.insert(tips, "Remember: never reuse a game password, and never type your real password into a game.")
	return tips
end

return Mission
