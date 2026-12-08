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

	-- Sent to /uat/score so you can tell missions apart in the database.
	MISSION_ID = "mission-1",

	-- When true, the vault only opens once the player's "CapsulesCollected" attribute reaches 10.
	-- Leave false until the capsule pickup script sets that attribute.
	REQUIRE_ALL_CAPSULES = false,

	-- When true, finished sessions are saved through POST /uat/score.
	SAVE_SESSIONS = true,

	-- When true, the server checks GET /health once at start-up and prints the result in Output.
	CHECK_CONNECTION_ON_START = true,
}
