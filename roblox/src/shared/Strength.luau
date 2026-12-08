--!strict
--[[
	Strength (ModuleScript, ReplicatedStorage > SoSShared > Strength)

	Local password maths shared by the client meter and the server.
	It mirrors api/src/scoring.js for the parts that need no word lists:

	  (1) E     = L * log2(R)
	  (2) E_eff = (L - |p|) * log2(R) + log2(|D|)   when the password contains passphrase p

	The live meter uses this to give an instant estimate while the player types.
	It never calls the API, and it cannot see the dictionary lists, so the real
	verdict (and the strength label the player keeps) always comes from POST /analyze.
]]

local Strength = {}

Strength.DICT_SIZE = 1024 -- |D|: the 1,024 words in Passphrases.luau and api/data/passphrases.txt
Strength.MAX_LENGTH = 64
Strength.LABELS = { "Very Weak", "Weak", "Fair", "Strong", "Very Strong" }
Strength.CAPSULES_TOTAL = 10
Strength.CAPSULES_LOST_PER_FAILED_WAVE = 3

local WAVES = {
	{ wave = 1, attack = "dictionary" },
	{ wave = 2, attack = "rules" },
	{ wave = 3, attack = "brute_force" },
}
Strength.WAVES = WAVES

-- Player-facing messages, worded like the API's 400 messages (api/src/validate.js).
local MESSAGES = {
	EMPTY = "Password is empty.",
	TOO_LONG = "Password must be at most 64 characters.",
	BAD_CHARS = "Use only letters, digits, spaces and keyboard symbols.",
	PASSPHRASE_MISSING = 'Your password must contain the word "%s".',
}

local function log2(x: number): number
	return math.log(x) / math.log(2)
end

--- Character pool size R: 26 lower + 26 upper + 10 digits + 32 symbols, counting only classes present.
function Strength.poolSize(password: string): number
	local r = 0
	if string.find(password, "[a-z]") then
		r += 26
	end
	if string.find(password, "[A-Z]") then
		r += 26
	end
	if string.find(password, "[0-9]") then
		r += 10
	end
	if string.find(password, "[^a-zA-Z0-9]") then
		r += 32 -- symbols, space included
	end
	return r
end

--- Equation (1): baseline entropy in bits.
function Strength.baseEntropy(password: string): number
	local r = Strength.poolSize(password)
	if r == 0 then
		return 0
	end
	return #password * log2(r)
end

--- Case-insensitive substring match, no substitutions (same rule as the API).
function Strength.containsPassphrase(password: string, passphrase: string): boolean
	if #passphrase == 0 then
		return false
	end
	return string.find(string.lower(password), string.lower(passphrase), 1, true) ~= nil
end

--- Equation (2): effective entropy. Falls back to equation (1) without the passphrase.
function Strength.effectiveEntropy(password: string, passphrase: string, dictSize: number?): number
	if #password == 0 then
		return 0
	end
	if not Strength.containsPassphrase(password, passphrase) then
		return Strength.baseEntropy(password)
	end
	local rest = #password - #passphrase
	local bits = log2(dictSize or Strength.DICT_SIZE)
	if rest > 0 then
		bits += rest * log2(Strength.poolSize(password))
	end
	return bits
end

--- Label from entropy alone. The API may cap it lower after a dictionary match.
function Strength.label(bits: number): string
	if bits < 28 then
		return "Very Weak"
	elseif bits < 36 then
		return "Weak"
	elseif bits < 50 then
		return "Fair"
	elseif bits < 72 then
		return "Strong"
	end
	return "Very Strong"
end

--- The first rule the password breaks, as the API's error code, or nil if it would be accepted.
function Strength.problem(password: string, passphrase: string): (string?, string?)
	if #password == 0 then
		return "EMPTY", MESSAGES.EMPTY
	end
	if #password > Strength.MAX_LENGTH then
		return "TOO_LONG", MESSAGES.TOO_LONG
	end
	-- printable ASCII only: bytes 32 (space) to 126 (~)
	if string.find(password, "[^\32-\126]") then
		return "BAD_CHARS", MESSAGES.BAD_CHARS
	end
	if not Strength.containsPassphrase(password, passphrase) then
		return "PASSPHRASE_MISSING", string.format(MESSAGES.PASSPHRASE_MISSING, passphrase)
	end
	return nil, nil
end

export type Estimate = {
	bits: number,
	label: string,
	fraction: number, -- 0..1 fill for a meter bar (80 bits fills it)
	problem: string?,
	message: string?,
}

--- Everything the live meter needs, in one call.
function Strength.estimate(password: string, passphrase: string): Estimate
	local bits = Strength.effectiveEntropy(password, passphrase)
	local problem, message = Strength.problem(password, passphrase)
	return {
		bits = bits,
		label = Strength.label(bits),
		fraction = math.clamp(bits / 80, 0, 1),
		problem = problem,
		message = message,
	}
end

--- Secured at 3/3 segments, Damaged at 1-2 (3 capsules lost per failed wave), Breached at 0.
function Strength.vaultOutcome(waves: { any })
	local segmentsLeft = 0
	for _, w in waves do
		if w.survived then
			segmentsLeft += 1
		end
	end
	local failed = #waves - segmentsLeft
	local outcome = "damaged"
	if failed == 0 then
		outcome = "secured"
	end
	if segmentsLeft == 0 then
		outcome = "breached"
	end
	local kept = if outcome == "breached"
		then 0
		else Strength.CAPSULES_TOTAL - failed * Strength.CAPSULES_LOST_PER_FAILED_WAVE
	return {
		segments_left = segmentsLeft,
		outcome = outcome,
		capsules_kept = kept,
		capsules_lost = Strength.CAPSULES_TOTAL - kept,
	}
end

--[[
	The result the server uses WITHOUT calling the API: timer zero with empty input,
	or input that breaks the password rules. Zero entropy, every wave fails.
	Same shape as an /analyze response (see failAllResult() in api/src/scoring.js),
	minus password_hmac, which is sent as null.
]]
function Strength.failAllResult()
	local waves = {}
	for _, w in WAVES do
		table.insert(waves, {
			wave = w.wave,
			attack = w.attack,
			survived = false,
			cracked_by = "entropy",
			ttc_seconds = 0,
		})
	end
	return {
		entropy_bits = 0,
		strength_label = "Very Weak",
		ttc_seconds = 0,
		waves = waves,
		vault = Strength.vaultOutcome(waves),
	}
end

local UNITS: { { size: number, name: string } } = {
	{ size = 31_557_600 * 1e9, name = "billion years" },
	{ size = 31_557_600 * 1e6, name = "million years" },
	{ size = 31_557_600 * 1e3, name = "thousand years" },
	{ size = 31_557_600, name = "years" },
	{ size = 86_400, name = "days" },
	{ size = 3_600, name = "hours" },
	{ size = 60, name = "minutes" },
	{ size = 1, name = "seconds" },
}

--- Human-readable time-to-crack, e.g. "7 minutes", "3.2 thousand years", "instantly".
function Strength.formatDuration(seconds: number): string
	if seconds ~= seconds or seconds < 0.001 then
		return "instantly"
	end
	if seconds >= UNITS[1].size * 1000 then
		return "longer than the age of the universe"
	end
	for _, unit in UNITS do
		local size, name = unit.size, unit.name
		if seconds >= size then
			local n = seconds / size
			local text = if n < 10 then string.format("%.1f", n) else string.format("%d", math.floor(n))
			text = string.gsub(text, "%.0$", "")
			if text == "1" then
				name = string.gsub(name, "s$", "")
			end
			return text .. " " .. name
		end
	end
	return string.format("%.2f seconds", seconds)
end

return Strength
