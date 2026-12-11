--!strict
--[[
	Config (ModuleScript, ServerScriptService > SoSServer > Config)

	The only file you need to edit to connect the game to your Security API.
	It lives in ServerScriptService, so players can never see it.

	Do NOT paste the API key here. The key lives in the Roblox Secrets Store
	(see roblox/README.md, step 5), because anything in a script ends up in Git.
]]

return {
	-- Your Cloudflare tunnel address, copied from the cloudflared window.
	-- A quick tunnel gets a NEW address every time you start it, so update this each time.
	-- Keep the https:// and leave off any slash at the end.
	API_BASE_URL = "https://PASTE-YOUR-TUNNEL-ADDRESS.trycloudflare.com",

	-- The name of the secret that holds the API key (Creator Hub > Secrets, and Studio Local Secrets).
	API_KEY_SECRET_NAME = "SOS_API_KEY",

	-- Seconds the player has to type a password before it is submitted automatically.
	ROUND_SECONDS = 60,

	-- How the attack waves play out, in seconds.
	WAVE_INTRO_SECONDS = 1.5, -- pause after the password is sealed, before Wave 1
	WAVE_ATTACK_SECONDS = 5, -- how long each wave attacks before its result shows
	WAVE_RESULT_SECONDS = 4, -- how long each wave's result stays up before the next wave
	OUTCOME_SECONDS = 5, -- how long Secured / Damaged / Breached shows before the debrief

	-- The planet (Stage 1). 1 matches the design doc: about 3 minutes to run straight across.
	-- Smaller numbers shrink everything (zones, paths, capsule spots) together. Try 0.6.
	PLANET_SCALE = 1,

	-- Removes the template's "Baseplate" part when you press Play, so it doesn't cut through the planet.
	-- Your saved place is not changed: this only happens in the running game.
	REMOVE_BASEPLATE = true,

	-- The game uses R15 avatars (File > Experience Settings > Avatar > Avatar Type: R15),
	-- which the Platformer template's animations are made for. Leave this false.
	-- true swaps R15 avatars for R6 ones when they spawn (only for the built-in movement).
	FORCE_R6 = false,

	-- The capsule hunt.
	CAPSULE_PICKUP_RADIUS = 7, -- how close (in studs) the player must get to pick a capsule up
	VAULT_SLOT_RADIUS = 20, -- how close to the Vault the carried capsules slot in
	CAPSULE_BEACONS = true, -- a faint column of light above each capsule, to spot it from far away

	-- Only used if the planet is turned off: where the vault would stand.
	VAULT_POSITION = Vector3.new(0, 0, -40),

	-- Sent to /uat/score so you can tell missions apart in the database.
	MISSION_ID = "mission-1",

	-- When true, the vault only opens once all 10 capsules are slotted in (the player's
	-- "CapsulesCollected" attribute, set by HuntService). Set false to test the lock screen
	-- without hunting first.
	REQUIRE_ALL_CAPSULES = true,

	-- When true, finished sessions are saved through POST /uat/score.
	SAVE_SESSIONS = true,

	-- When true, the server checks GET /health once at start-up and prints the result in Output.
	CHECK_CONNECTION_ON_START = true,
}
