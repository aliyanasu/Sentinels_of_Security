--!strict
--[[
	VaultService (Script, ServerScriptService > SoSServer > VaultService)

	Runs the vault part of the mission on the SERVER, so players cannot cheat:
	  1. The player types a participant code on the briefing screen.
	  2. Opening the vault picks a random passphrase and starts the timer.
	  3. While the player types, the client sends the current text (never to the API).
	  4. Confirm, or the timer reaching zero, sends ONE request to POST /analyze.
	  5. The server plays the three waves ONE AT A TIME: it tells the client when each
	     wave starts and ends, and makes the vault in the Workspace react (VaultWorld).
	     Then it announces the outcome (Secured, Damaged or Breached) and sends the
	     debrief. The client never gets the result before the waves have played.
	  6. The player can retry with a new passphrase (a new attempt, same session).
	  7. Finishing (or leaving) saves the session through POST /uat/score.

	It creates the RemoteFunctions and RemoteEvents the client UI uses in
	ReplicatedStorage > SoSRemotes.

	Rules from the plan that live here, not in the API:
	  - Timer zero with empty input, or input that breaks the rules, scores 0 bits,
	    fails every wave and skips the API (password_hmac is sent as null).
	  - HTTP failure: SecurityApi retries once; if that fails the player sees
	    "Can't reach the vault server" and can retry. No made-up result is ever shown.
	  - The timer stops once a password has been sent, so a slow network never costs the player.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent.Config)
local SecurityApi = require(script.Parent.SecurityApi)
local Passphrases = require(script.Parent.Passphrases)
local VaultWorld = require(script.Parent.VaultWorld)
local Planet = require(script.Parent.Planet)
local Shared = ReplicatedStorage:WaitForChild("SoSShared")
local Strength = require(Shared:WaitForChild("Strength"))
local Mission = require(Shared:WaitForChild("Mission"))

local UNREACHABLE_MESSAGE = "Can't reach the vault server. Check your connection and press Retry."
local MAX_DRAFT_LENGTH = 200

---------------------------------------------------------------------------
-- Remotes
---------------------------------------------------------------------------

local remotes = Instance.new("Folder")
remotes.Name = "SoSRemotes"

local function remote(className: string, name: string): any
	local r = Instance.new(className)
	r.Name = name
	r.Parent = remotes
	return r
end

local StartSession = remote("RemoteFunction", "StartSession") -- (participantCode) -> reply
local OpenVault = remote("RemoteFunction", "OpenVault") -- () -> reply
local UpdateDraft = remote("RemoteEvent", "UpdateDraft") -- (text), client -> server
local SubmitPassword = remote("RemoteFunction", "SubmitPassword") -- (text) -> reply
local RetrySubmit = remote("RemoteFunction", "RetrySubmit") -- () -> reply
local FinishSession = remote("RemoteFunction", "FinishSession") -- () -> reply
local VaultEvent = remote("RemoteEvent", "VaultEvent") -- server -> client: (kind, payload)
--[[ VaultEvent kinds, in the order the client sees them:
	"tick"        seconds left on the timer
	"timeUp"      the reply for a password submitted at timer zero
	"waveStart"   { wave, attack, index, count, seconds }       a wave begins
	"waveEnd"     { wave, attack, survived, cracked_by, ttc_seconds, segments_left, capsules_kept }
	"outcome"     { outcome, capsules_kept, capsules_lost, segments_left, timer_expired }
	"debrief"     the full result (no password_hmac), once playback is over
]]

remotes.Parent = ReplicatedStorage

-- The planet first, then the vault on top of Vault Hill. HuntService does the same;
-- whichever script runs first builds them, and the other gets the same ones.
VaultWorld.build(Planet.build().vault)

---------------------------------------------------------------------------
-- Per-player state (the plan uses 1 player per server, but this works for more)
---------------------------------------------------------------------------

type Vault = {
	attemptNo: number,
	passphrase: string,
	deadline: number,
	draft: string,
	locked: boolean, -- true once a password was sent: the timer stops
	finished: boolean, -- true once a result exists
	pending: { text: string, timerExpired: boolean }?, -- waiting for a Retry after a network failure
}

type Session = {
	participantCode: string,
	startedAt: string,
	attempts: { any },
	usedPassphrases: { [string]: boolean },
	vault: Vault?,
	busy: boolean,
	playing: boolean, -- true while the waves play: no retry or finish until the debrief
	saved: boolean,
}

-- Replies sent back to the client: { status = "ok" | "result" | "invalid" | "unreachable" | "busy" | "error", ... }
type Reply = { [string]: any }

local sessions: { [Player]: Session } = {}

local function nowIso(): string
	return DateTime.now():ToIsoDate()
end

local function capsulesCollected(player: Player): number
	local n = player:GetAttribute("CapsulesCollected")
	if type(n) == "number" then
		return math.clamp(math.floor(n), 0, Strength.CAPSULES_TOTAL)
	end
	-- No capsule system yet: count the vault as fully stocked.
	return if Config.REQUIRE_ALL_CAPSULES then 0 else Strength.CAPSULES_TOTAL
end

local function pickPassphrase(session: Session): string
	for _ = 1, 20 do
		local word = Passphrases[math.random(1, #Passphrases)]
		if not session.usedPassphrases[word] then
			session.usedPassphrases[word] = true
			return word
		end
	end
	return Passphrases[math.random(1, #Passphrases)]
end

-- What the client is allowed to see of a result: everything except password_hmac.
local function publicResult(result: any, timerExpired: boolean, passphrase: string)
	return {
		entropy_bits = result.entropy_bits,
		strength_label = result.strength_label,
		ttc_seconds = result.ttc_seconds,
		waves = result.waves,
		vault = result.vault,
		timer_expired = timerExpired,
		passphrase = passphrase,
	}
end

---------------------------------------------------------------------------
-- Wave playback: one wave at a time, driven by the server
---------------------------------------------------------------------------

local function waitSeconds(seconds: number, player: Player, session: Session): boolean
	task.wait(seconds)
	return player.Parent ~= nil and sessions[player] == session
end

local function playWaves(player: Player, session: Session, result: any, timerExpired: boolean, passphrase: string)
	local waves = result.waves
	local capsules = Mission.capsuleTimeline(waves, result.vault.capsules_kept)
	local segments = Mission.segmentTimeline(waves)

	-- A short pause so the client can switch to the wave screen first.
	if not waitSeconds(Config.WAVE_INTRO_SECONDS, player, session) then
		return
	end

	for i, w in waves do
		VaultEvent:FireClient(player, "waveStart", { wave = w.wave, attack = w.attack, index = i, count = #waves, seconds = Config.WAVE_ATTACK_SECONDS })
		VaultWorld.attackStart(w.wave)
		if not waitSeconds(Config.WAVE_ATTACK_SECONDS, player, session) then
			return
		end
		VaultWorld.attackEnd(w.wave, w.survived, segments[i], capsules.afterWave[i])
		VaultEvent:FireClient(player, "waveEnd", {
			wave = w.wave,
			attack = w.attack,
			survived = w.survived,
			cracked_by = w.cracked_by,
			ttc_seconds = w.ttc_seconds,
			segments_left = segments[i],
			capsules_kept = capsules.afterWave[i],
		})
		if not waitSeconds(Config.WAVE_RESULT_SECONDS, player, session) then
			return
		end
	end

	VaultWorld.outcome(result.vault.outcome, result.vault.capsules_kept)
	if result.vault.outcome == "secured" then
		-- Mission success: the Glitch Goo drains (ForestService watches this).
		local planet = workspace:FindFirstChild("SoSPlanet")
		if planet then
			planet:SetAttribute("GooDrained", true)
		end
	end
	VaultEvent:FireClient(player, "outcome", {
		outcome = result.vault.outcome,
		capsules_kept = result.vault.capsules_kept,
		capsules_lost = result.vault.capsules_lost,
		segments_left = result.vault.segments_left,
		timer_expired = timerExpired,
	})
	if not waitSeconds(Config.OUTCOME_SECONDS, player, session) then
		return
	end

	session.playing = false
	VaultEvent:FireClient(player, "debrief", publicResult(result, timerExpired, passphrase))
end

-- Stores the attempt in the shape POST /uat/score expects.
-- A nil password_hmac or cracked_by is left out of the JSON; the API reads a missing value as null.
local function recordAttempt(session: Session, vault: Vault, result: any, timerExpired: boolean)
	local waves = {}
	for _, w in result.waves do
		table.insert(waves, {
			wave = w.wave,
			survived = w.survived,
			cracked_by = w.cracked_by,
			ttc_seconds = w.ttc_seconds,
		})
	end
	table.insert(session.attempts, {
		attempt_no = vault.attemptNo,
		passphrase = vault.passphrase,
		password_hmac = result.password_hmac,
		entropy_bits = result.entropy_bits,
		strength_label = result.strength_label,
		timer_expired = timerExpired,
		waves = waves,
	})
end

---------------------------------------------------------------------------
-- Scoring one password
---------------------------------------------------------------------------

local function evaluate(player: Player, session: Session, text: string, timerExpired: boolean): Reply
	local vault = session.vault
	if not vault or vault.finished then
		return { status = "error", message = "The vault is not open." }
	end

	local problem, message = Strength.problem(text, vault.passphrase)

	if problem and not timerExpired then
		-- Let the player fix it; the timer keeps running. No API call needed.
		return { status = "invalid", code = problem, message = message }
	end

	local result
	if problem then
		-- Timer zero with empty input or a rule broken: fail every wave without the API.
		result = Strength.failAllResult()
	else
		vault.locked = true
		local response = SecurityApi.analyze(text, vault.passphrase)
		if response.ok then
			result = response.data
		elseif response.kind == "invalid" and not timerExpired then
			vault.locked = false
			return { status = "invalid", code = response.code, message = response.message }
		elseif response.kind == "invalid" then
			result = Strength.failAllResult()
		else
			vault.pending = { text = text, timerExpired = timerExpired }
			return { status = "unreachable", message = UNREACHABLE_MESSAGE }
		end
	end

	vault.finished = true
	vault.locked = true
	vault.pending = nil
	recordAttempt(session, vault, result, timerExpired)

	-- Don't send the result yet: the waves play first, one at a time.
	session.playing = true
	task.spawn(playWaves, player, session, result, timerExpired, vault.passphrase)
	return { status = "sealed", timerExpired = timerExpired }
end

-- One request at a time per player, so a double click cannot send two passwords.
local function guarded(player: Player, fn: (Session) -> Reply?): Reply?
	local session = sessions[player]
	if not session then
		return { status = "error", message = "Enter your participant code first." }
	end
	if session.busy then
		return { status = "busy", message = "Checking your password..." }
	end
	session.busy = true
	local ok, reply = pcall(fn, session)
	session.busy = false
	if not ok then
		warn(`[SoS] vault error: {reply}`)
		return { status = "error", message = "Something went wrong. Please try again." }
	end
	return reply
end

---------------------------------------------------------------------------
-- Timer
---------------------------------------------------------------------------

local function runTimer(player: Player, session: Session, vault: Vault)
	local lastSent = -1
	while session.vault == vault and player.Parent and not vault.finished do
		-- While a password is being checked, or waits for Retry, timer zero cannot fire.
		if not vault.locked and not session.busy then
			local left = math.max(0, math.ceil(vault.deadline - os.clock()))
			if left ~= lastSent then
				lastSent = left
				VaultEvent:FireClient(player, "tick", left)
			end
			if left <= 0 then
				local reply = guarded(player, function(s)
					if vault.locked or vault.finished then
						return nil
					end
					return evaluate(player, s, vault.draft, true)
				end)
				if reply and reply.status ~= "busy" then
					VaultEvent:FireClient(player, "timeUp", reply)
				end
			end
		end
		task.wait(0.25)
	end
end

---------------------------------------------------------------------------
-- Saving the session
---------------------------------------------------------------------------

local function saveSession(player: Player, session: Session): Reply
	if session.saved or #session.attempts == 0 or not Config.SAVE_SESSIONS then
		return { status = "ok", saved = false }
	end
	local record = {
		participant_code = session.participantCode,
		mission_id = Config.MISSION_ID,
		started_at = session.startedAt,
		ended_at = nowIso(),
		capsules_collected = capsulesCollected(player),
		attempts = session.attempts,
	}
	local response = SecurityApi.saveSession(record)
	if response.ok then
		session.saved = true
		print(`[SoS] Session saved for {session.participantCode} (session_id {response.data and response.data.session_id})`)
		return { status = "ok", saved = true }
	end
	return { status = "unreachable", message = "Couldn't save your results. Press Finish to try again." }
end

---------------------------------------------------------------------------
-- Remote handlers. Every argument from a client is checked: never trust the client.
---------------------------------------------------------------------------

StartSession.OnServerInvoke = function(player: Player, code: any): Reply?
	if type(code) ~= "string" then
		return { status = "invalid", message = "Type your participant code." }
	end
	code = string.gsub(code, "^%s+", "")
	code = string.gsub(code, "%s+$", "")
	if #code == 0 or #code > 32 or not string.match(code, "^[%w_%-]+$") then
		return { status = "invalid", message = "Participant codes use letters, digits, - or _ (up to 32)." }
	end
	local existing = sessions[player]
	if existing and #existing.attempts > 0 and not existing.saved then
		return { status = "invalid", message = "A session is already running." }
	end
	sessions[player] = {
		participantCode = code,
		startedAt = nowIso(),
		attempts = {},
		usedPassphrases = {},
		vault = nil,
		busy = false,
		playing = false,
		saved = false,
	}
	return { status = "ok" }
end

OpenVault.OnServerInvoke = function(player: Player)
	return guarded(player, function(session)
		if session.playing then
			return { status = "busy", message = "The attack waves are still running." }
		end
		local current = session.vault
		if current and not current.finished then
			if current.pending then
				return { status = "invalid", message = "Press Retry to send your password again." }
			end
			-- Already open: resend the details (e.g. after the UI reloads).
			return {
				status = "ok",
				passphrase = current.passphrase,
				secondsLeft = math.max(0, math.ceil(current.deadline - os.clock())),
				attemptNo = current.attemptNo,
			}
		end
		if Config.REQUIRE_ALL_CAPSULES and capsulesCollected(player) < Strength.CAPSULES_TOTAL then
			return { status = "invalid", message = "Recover all 10 Data Capsules before opening the vault." }
		end
		local vault: Vault = {
			attemptNo = #session.attempts + 1,
			passphrase = pickPassphrase(session),
			deadline = os.clock() + Config.ROUND_SECONDS,
			draft = "",
			locked = false,
			finished = false,
			pending = nil,
		}
		session.vault = vault
		VaultWorld.reset()
		task.spawn(runTimer, player, session, vault)
		return {
			status = "ok",
			passphrase = vault.passphrase,
			secondsLeft = Config.ROUND_SECONDS,
			attemptNo = vault.attemptNo,
		}
	end)
end

-- The latest text, kept in server memory only, so timer zero can submit it.
UpdateDraft.OnServerEvent:Connect(function(player: Player, text: any)
	local session = sessions[player]
	local vault = session and session.vault
	if not vault or vault.locked or vault.finished or type(text) ~= "string" then
		return
	end
	vault.draft = string.sub(text, 1, MAX_DRAFT_LENGTH)
end)

SubmitPassword.OnServerInvoke = function(player: Player, text: any): Reply?
	if type(text) ~= "string" then
		return { status = "invalid", message = "Type a password." }
	end
	text = string.sub(text, 1, MAX_DRAFT_LENGTH)
	return guarded(player, function(session)
		local vault = session.vault
		if not vault or vault.finished then
			return { status = "error", message = "The vault is not open." }
		end
		if vault.pending then
			return { status = "unreachable", message = UNREACHABLE_MESSAGE }
		end
		if vault.locked then
			return { status = "busy", message = "Checking your password..." }
		end
		local timerExpired = os.clock() >= vault.deadline
		vault.draft = text
		return evaluate(player, session, text, timerExpired)
	end)
end

RetrySubmit.OnServerInvoke = function(player: Player)
	return guarded(player, function(session)
		local vault = session.vault
		local pending = vault and vault.pending
		if not vault or not pending then
			return { status = "error", message = "Nothing to retry." }
		end
		vault.pending = nil
		return evaluate(player, session, pending.text, pending.timerExpired)
	end)
end

FinishSession.OnServerInvoke = function(player: Player)
	return guarded(player, function(session)
		if session.playing then
			return { status = "busy", message = "The attack waves are still running." }
		end
		return saveSession(player, session)
	end)
end

---------------------------------------------------------------------------
-- Leaving and shutdown: save anything not yet saved
---------------------------------------------------------------------------

Players.PlayerRemoving:Connect(function(player)
	local session = sessions[player]
	sessions[player] = nil
	if session then
		session.vault = nil -- stops the timer
		saveSession(player, session)
	end
end)

game:BindToClose(function()
	for player, session in sessions do
		saveSession(player, session)
	end
end)
