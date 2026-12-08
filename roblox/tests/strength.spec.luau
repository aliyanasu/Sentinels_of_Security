--[[
	Checks Strength.luau against the test vectors in the API README and plan
	(passphrase froggy, |D| = 1,024). Run outside Roblox with the Luau CLI:

	    luau roblox/tests/strength.spec.luau

	Get the CLI from https://github.com/luau-lang/luau/releases. This file is
	not synced into Studio.
]]

local Strength = require("../src/shared/Strength")

local failures = 0
local function check(name: string, got: any, want: any)
	if got ~= want then
		failures += 1
		print(string.format("FAIL %s: got %s, want %s", name, tostring(got), tostring(want)))
	end
end
local function round(n: number): number
	return math.floor(n * 100 + 0.5) / 100
end

-- E_eff and the entropy-only label (the API caps labels after list matches; the meter cannot).
local vectors = {
	{ "froggy", 10.0, "Very Weak" },
	{ "Froggy!23", 29.66, "Weak" },
	{ "froggy123456", 41.02, "Fair" },
	{ "froggypassword", 47.6, "Fair" },
	{ "Froggy_P@ssw0rd!", 75.55, "Very Strong" },
	{ "froggyK7#mQ2!xLp9&", 88.66, "Very Strong" },
	{ "FROGGY", 10.0, "Very Weak" },
}
for _, v in vectors do
	local bits = Strength.effectiveEntropy(v[1], "froggy")
	check(v[1] .. " bits", round(bits), v[2])
	check(v[1] .. " label", Strength.label(bits), v[3])
end

check("pool lower", Strength.poolSize("abc"), 26)
check("pool all", Strength.poolSize("aA1 "), 94)
check("space is a symbol", Strength.poolSize(" "), 32)
check("no passphrase uses eq 1", round(Strength.effectiveEntropy("abcdef", "froggy")), round(6 * math.log(26) / math.log(2)))
check("empty", Strength.effectiveEntropy("", "froggy"), 0)

check("problem empty", (Strength.problem("", "froggy")), "EMPTY")
check("problem long", (Strength.problem("froggy" .. string.rep("x", 59), "froggy")), "TOO_LONG")
check("problem chars", (Strength.problem("froggy\t1", "froggy")), "BAD_CHARS")
check("problem unicode", (Strength.problem("froggyé", "froggy")), "BAD_CHARS")
check("problem missing", (Strength.problem("Fr0ggy!23", "froggy")), "PASSPHRASE_MISSING")
check("problem ok", (Strength.problem("Froggy!23", "froggy")), nil)
local _, msg = Strength.problem("abc", "froggy")
check("missing message", msg, 'Your password must contain the word "froggy".')

local fail = Strength.failAllResult()
check("failAll outcome", fail.vault.outcome, "breached")
check("failAll kept", fail.vault.capsules_kept, 0)
check("failAll waves", #fail.waves, 3)
check("damaged 1", Strength.vaultOutcome({ { survived = true }, { survived = false }, { survived = false } }).capsules_kept, 4)
check("damaged 2", Strength.vaultOutcome({ { survived = true }, { survived = true }, { survived = false } }).capsules_kept, 7)
check("secured", Strength.vaultOutcome({ { survived = true }, { survived = true }, { survived = true } }).outcome, "secured")

check("fmt instant", Strength.formatDuration(0), "instantly")
check("fmt sec", Strength.formatDuration(0.43), "0.43 seconds")
check("fmt min", Strength.formatDuration(425.26), "7.1 minutes")
check("fmt one", Strength.formatDuration(60), "1 minute")
check("fmt hours", Strength.formatDuration(42525.9), "11 hours")

if failures == 0 then
	print("All Strength checks passed.")
else
	error(failures .. " Strength check(s) failed")
end
