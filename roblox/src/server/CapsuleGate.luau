--!strict
--[[
	CapsuleGate (ModuleScript, ServerScriptService > SoSServer > CapsuleGate)

	Some capsules are held back by a challenge until the player wins it:
	  4  the Fuzzlings hug it until they get a Glowberry
	  7  appears in the middle of the Burrow when you win the Echo Stones
	  8  appears on the top terrace when you beat Breezy up Cliffside
	  9  the Peeper has it until it is found three times
	7, 8 and 9 stay hidden until they open.

	HuntService only lets a player pick up a capsule this gate says is open, and
	only shows a hidden one once it opens. ChallengeService opens 4 and 9,
	SideChallengeService opens 7 and 8.
]]

local Gate = {}

Gate.LOCKED = { [4] = "Fuzzlings", [7] = "EchoStones", [8] = "BreezeRace", [9] = "Peeper" } :: { [number]: string }
Gate.HIDDEN = { [7] = true, [8] = true, [9] = true } :: { [number]: boolean }

-- Fired with (player, index) when a capsule opens, and (player) when a hunt restarts.
Gate.Opened = Instance.new("BindableEvent")
Gate.Reset = Instance.new("BindableEvent")

local opened: { [Player]: { [number]: boolean } } = {}

function Gate.isOpen(player: Player, index: number): boolean
	if Gate.LOCKED[index] == nil then
		return true
	end
	local o = opened[player]
	return o ~= nil and o[index] == true
end

function Gate.isShown(player: Player, index: number): boolean
	return not Gate.HIDDEN[index] or Gate.isOpen(player, index)
end

function Gate.open(player: Player, index: number)
	local o = opened[player]
	if not o then
		o = {}
		opened[player] = o
	end
	if not o[index] then
		o[index] = true
		Gate.Opened:Fire(player, index)
	end
end

function Gate.reset(player: Player)
	opened[player] = {}
	Gate.Reset:Fire(player)
end

function Gate.forget(player: Player)
	opened[player] = nil
end

return Gate
