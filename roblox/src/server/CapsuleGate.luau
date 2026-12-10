--!strict
--[[
	CapsuleGate (ModuleScript, ServerScriptService > SoSServer > CapsuleGate)

	Some capsules are held back by a challenge until the player wins it:
	  4  the Fuzzlings hug it until they get a Glowberry
	  9  the Peeper has it until it is found three times (it stays hidden till then)

	HuntService only lets a player pick up a capsule this gate says is open, and
	only shows a hidden one once it opens. ChallengeService opens them.
]]

local Gate = {}

Gate.LOCKED = { [4] = "Fuzzlings", [9] = "Peeper" } :: { [number]: string }
Gate.HIDDEN = { [9] = true } :: { [number]: boolean }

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
