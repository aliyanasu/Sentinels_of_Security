--!strict
--[[
	Tuning (ModuleScript, ReplicatedStorage > SoSShared > Tuning)

	Every number for how the Sentinel moves and animates. It lives in
	ReplicatedStorage (not in Config) because movement runs on the player's
	device, which cannot see ServerScriptService. Change a number, press Play,
	and feel the difference.

	Speeds are in studs per second. An avatar is about 5 studs tall.

	The moves (like the Roblox Platformer template):
	  Run          WASD / left stick / thumbstick
	  Jump         Space / A / Jump button. Hold for higher, tap for a hop.
	  Double jump  jump again in the air
	  Roll         Shift / X / Dash button on the ground: a quick roll forward
	  Long jump    jump during a roll: a big forward dive
	  Air dash     Shift / X / Dash button in the air (one per jump)
	  Slow fall    hold jump while falling
	  Wall bounce  jump at a wall, then press jump again while touching it
]]

return {
	-- Running
	WALK_SPEED = 26, -- top running speed (Roblox's default is 16)
	START_SPEED = 12, -- speed on the first frame of a step
	ACCEL_TIME = 0.14, -- seconds from START_SPEED to WALK_SPEED

	-- Jumping
	GRAVITY = 196.2, -- Workspace gravity (Roblox's default)
	JUMP_VELOCITY = 52, -- first jump: about 7 studs high when held
	DOUBLE_JUMP_VELOCITY = 48, -- second jump in the air: about 6 studs more
	JUMP_CUT = 0.45, -- letting go early keeps this share of the upward speed: a short hop
	FALL_EXTRA_GRAVITY = 70, -- extra pull while falling, so landings feel snappy
	MAX_FALL_SPEED = 140,
	COYOTE_TIME = 0.12, -- a jump still counts this long after walking off a ledge
	JUMP_BUFFER = 0.12, -- a jump pressed this long before landing happens on landing

	-- Roll (Shift on the ground): the ground dash
	ROLL_SPEED = 62,
	ROLL_TIME = 0.38, -- 62 x 0.38 = about 23 studs, 4 to 5 body lengths
	ROLL_COOLDOWN = 0.55,

	-- Long jump (jump during a roll)
	LONG_JUMP_FORWARD = 66,
	LONG_JUMP_UP = 42,

	-- Air dash (Shift in the air): the jump-dash
	AIR_DASH_SPEED = 92,
	AIR_DASH_TIME = 0.22, -- about 20 studs, held level
	AIR_DASH_LIFT = 3,
	DASH_EXIT_SPEED = 30, -- speed carried out of a roll or dash

	-- Updrafts (the wind column to the Sky Islet)
	UPDRAFT_SPEED = 55,

	-- Bouncy mushrooms
	BOUNCE_VELOCITY = 95,

	-- Slow fall: hold jump while falling (the forest's long glides)
	SLOW_FALL_SPEED = 11, -- the fastest you fall while holding jump

	-- Wall bounce: jump in the air next to a wall
	WALL_BOUNCE_UP = 55,
	WALL_BOUNCE_OUT = 32,
	WALL_BOUNCE_REACH = 3.6, -- how close the wall must be (studs from the body's centre)
	WALL_BOUNCE_PUSH_TIME = 0.2, -- seconds the outward kick is held against air steering

	-- Glitch Goo: immunity charges (shields) before being beamed to a lantern
	GOO_CHARGES = 3,

	-- Falling off the planet: you are put back where you last stood (no death, only reset)
	RESET_DEPTH = 70,

	-- Animation feel
	RUN_CYCLE = 11, -- steps per second at full speed (radians per second of the cycle)
	RUN_SWING = 1.1, -- how far arms and legs swing when running (radians)
	RUN_BOUNCE = 0.35, -- how much the body bobs up and down when running (studs)
	LAND_SQUASH = 0.9, -- how far the body dips on a hard landing (studs)
	HARD_LANDING_SPEED = 40, -- falls faster than this make a dust puff
	DASH_FOV_KICK = 8, -- the camera widens by this many degrees during a dash or long jump
	TRAIL_COLOR = Color3.fromRGB(255, 232, 186),
	DUST_COLOR = Color3.fromRGB(238, 226, 200),
}
