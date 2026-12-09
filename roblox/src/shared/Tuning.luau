--!strict
--[[
	Tuning (ModuleScript, ReplicatedStorage > SoSShared > Tuning)

	Every number for how the Sentinel moves. It lives in ReplicatedStorage (not in
	Config) because movement runs on the player's device, which cannot see
	ServerScriptService. Change a number, press Play, and feel the difference.

	Speeds are in studs per second. A Roblox avatar is about 5 studs tall.
]]

return {
	-- Running
	WALK_SPEED = 24, -- top running speed (Roblox's default is 16)
	START_SPEED = 10, -- speed on the first frame of a step, so starting feels quick but not instant
	ACCEL_TIME = 0.15, -- seconds from START_SPEED to WALK_SPEED

	-- Jumping
	GRAVITY = 196.2, -- Workspace gravity (Roblox's default)
	JUMP_VELOCITY = 56, -- upward speed when the jump starts: about 8 studs high when held
	JUMP_CUT = 0.5, -- letting go of jump early keeps this share of the upward speed: a shorter hop
	FALL_EXTRA_GRAVITY = 80, -- extra pull while falling, so landings feel snappy instead of floaty
	MAX_FALL_SPEED = 140, -- falling never gets faster than this
	COYOTE_TIME = 0.12, -- seconds after walking off a ledge when a jump still counts
	JUMP_BUFFER = 0.12, -- a jump pressed this long before landing still happens on landing

	-- Dash (Shift, the gamepad X button, or the Dash button on mobile)
	DASH_SPEED = 125, -- speed during the burst
	DASH_TIME = 0.18, -- seconds the burst lasts: 125 x 0.18 = about 22 studs, 4 to 5 body lengths
	DASH_COOLDOWN = 0.6, -- seconds before the next dash
	AIR_DASH_LIFT = 4, -- a small upward speed during a jump-dash, so it carries you across a gap
	DASH_EXIT_SPEED = 30, -- speed carried out of a dash before normal running takes over

	-- Updrafts (the wind column to the Sky Islet)
	UPDRAFT_SPEED = 55, -- how fast an updraft lifts you

	-- Falling off the planet: you are put back where you last stood (no death, only reset)
	RESET_DEPTH = 70, -- studs below the planet surface that count as "fell off"

	-- Juice
	DASH_FOV_KICK = 8, -- the camera widens by this many degrees during a dash
	LAND_DIP = 0.7, -- how far the body dips on a hard landing, in studs
	HARD_LANDING_SPEED = 45, -- falls faster than this make a dust puff and a dip
	TRAIL_COLOR = Color3.fromRGB(255, 236, 196), -- the dash trail (cream)
	DUST_COLOR = Color3.fromRGB(232, 222, 200), -- the landing puff
}
