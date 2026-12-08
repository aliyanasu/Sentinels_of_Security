--!strict
--[[
	SecurityApi (ModuleScript, ServerScriptService > SoSServer > SecurityApi)

	Talks to the Security API over HTTPS. Server only: HttpService does not work
	from LocalScripts, and the API key must never reach a player.

	Every function returns a Response table:
	  { ok = true,  status = 200, data = <decoded JSON> }
	  { ok = false, kind = "invalid",     status = 400, code = "PASSPHRASE_MISSING", message = "..." }
	  { ok = false, kind = "unreachable", message = "..." }   -- network, tunnel down, server error
	  { ok = false, kind = "auth",        message = "..." }   -- wrong or missing API key (401)
	  { ok = false, kind = "setup",       message = "..." }   -- HTTP disabled, secret missing, bad URL

	Network and 5xx failures are retried once after a short wait, as the plan requires.
	The password is never printed: warnings only carry the path and status.
]]

local HttpService = game:GetService("HttpService")

local Config = require(script.Parent.Config)

local SecurityApi = {}

export type Response = {
	ok: boolean,
	kind: string?,
	status: number?,
	code: string?,
	message: string?,
	data: any,
}

local RETRY_DELAY_SECONDS = 1

local cachedKey: any = nil

local function getApiKey(): (any, string?)
	if cachedKey then
		return cachedKey, nil
	end
	local ok, secretOrError = pcall(function()
		return HttpService:GetSecret(Config.API_KEY_SECRET_NAME)
	end)
	if not ok then
		return nil,
			`Could not read the secret "{Config.API_KEY_SECRET_NAME}": {secretOrError}. `
				.. "Add it under Creator Hub > Secrets (live game) or File > Experience Settings > Security > Local Secrets (Studio)."
	end
	cachedKey = secretOrError
	return cachedKey, nil
end

local function baseUrl(): string?
	local url = string.gsub(Config.API_BASE_URL, "/+$", "")
	if string.find(url, "PASTE%-YOUR") or not string.match(url, "^https://") then
		return nil
	end
	return url
end

local function decode(body: string?): any
	if not body or body == "" then
		return nil
	end
	local ok, data = pcall(function()
		return HttpService:JSONDecode(body)
	end)
	return if ok then data else nil
end

-- One attempt. Returns the Response and whether it is worth retrying.
local function send(method: string, path: string, body: any?): (Response, boolean)
	local url = baseUrl()
	if not url then
		return {
			ok = false,
			kind = "setup",
			message = "Set API_BASE_URL in ServerScriptService > SoSServer > Config to your tunnel address.",
		},
			false
	end

	local key, keyError = getApiKey()
	if not key then
		return { ok = false, kind = "setup", message = keyError }, false
	end

	local headers: { [string]: any } = { ["x-api-key"] = key }
	local request: { [string]: any } = { Url = url .. path, Method = method, Headers = headers }
	if body ~= nil then
		headers["Content-Type"] = "application/json"
		request.Body = HttpService:JSONEncode(body)
	end

	local ok, result = pcall(function()
		return HttpService:RequestAsync(request)
	end)

	if not ok then
		local err = tostring(result)
		if string.find(err, "not enabled") then
			return {
				ok = false,
				kind = "setup",
				message = "HTTP requests are off. In Studio: File > Experience Settings > Security > Allow HTTP Requests.",
			},
				false
		end
		if string.find(err, "unallowed character") then
			return {
				ok = false,
				kind = "setup",
				message = "The API key secret is not usable in a header. In Studio Local Secrets the value must be base64-encoded (see roblox/README.md).",
			},
				false
		end
		return { ok = false, kind = "unreachable", message = err }, true
	end

	local status = result.StatusCode
	local data = decode(result.Body)

	if result.Success then
		return { ok = true, status = status, data = data }, false
	end
	if status == 401 then
		return {
			ok = false,
			kind = "auth",
			status = status,
			message = "The API rejected the key. Check that the secret matches API_KEY in api/.env.",
		},
			false
	end
	if status == 400 and type(data) == "table" then
		return { ok = false, kind = "invalid", status = status, code = data.error, message = data.message }, false
	end
	-- 5xx (API crashed) and Cloudflare's 502/530 (laptop or tunnel down) are worth one retry.
	local retry = status >= 500 or status == 429
	return {
		ok = false,
		kind = if retry then "unreachable" else "error",
		status = status,
		message = if type(data) == "table" and data.message then data.message else `HTTP {status}`,
	},
		retry
end

local function call(method: string, path: string, body: any?): Response
	local response, retry = send(method, path, body)
	if retry then
		task.wait(RETRY_DELAY_SECONDS)
		response = send(method, path, body)
	end
	if not response.ok and response.kind ~= "invalid" then
		-- Path and reason only. Never the request body: it may hold a password.
		warn(`[SoS] {method} {path} failed ({response.kind}): {response.message}`)
	end
	return response
end

--- GET /health: { status, version, dictionaries_loaded }
function SecurityApi.health(): Response
	return call("GET", "/health")
end

--- POST /analyze: scores one password and returns all three waves plus password_hmac.
function SecurityApi.analyze(password: string, passphrase: string): Response
	return call("POST", "/analyze", { password = password, passphrase = passphrase })
end

--- POST /uat/score: saves one finished session. The record holds HMACs, never passwords.
function SecurityApi.saveSession(record: { [string]: any }): Response
	return call("POST", "/uat/score", record)
end

return SecurityApi
