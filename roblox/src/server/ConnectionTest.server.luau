--!strict
--[[
	ConnectionTest (Script, ServerScriptService > SoSServer > ConnectionTest)

	When the server starts (press Play in Studio), calls GET /health once and
	prints the result in the Output window, so you can see at a glance whether
	Roblox can reach the Security API. Turn it off with CHECK_CONNECTION_ON_START
	in Config.
]]

local Config = require(script.Parent.Config)
local SecurityApi = require(script.Parent.SecurityApi)

if not Config.CHECK_CONNECTION_ON_START then
	return
end

task.defer(function()
	print("[SoS] Checking the Security API at " .. Config.API_BASE_URL .. " ...")
	local response = SecurityApi.health()
	if response.ok and type(response.data) == "table" and response.data.status == "ok" then
		local lists = response.data.dictionaries_loaded or {}
		print(
			string.format(
				"[SoS] Connected to the Security API v%s (top1000=%s, rules=%s, passphrases=%s)",
				tostring(response.data.version),
				tostring(lists.top1000),
				tostring(lists.rules),
				tostring(lists.passphrases)
			)
		)
	else
		warn("[SoS] Could not connect to the Security API. See 'Troubleshooting' in roblox/README.md.")
		warn("[SoS] Reason (" .. tostring(response.kind) .. "): " .. tostring(response.message))
	end
end)
