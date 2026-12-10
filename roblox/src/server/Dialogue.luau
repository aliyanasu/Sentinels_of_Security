--!strict
--[[
	Dialogue (ModuleScript, ServerScriptService > SoSServer > Dialogue)

	Talking to characters, Animal Crossing style. A character gets a "Talk"
	prompt: walk up and press F (or tap the prompt on a phone). The lines show in
	a box at the bottom of the screen, typed out letter by letter with a little
	voice blip. Press F, Space or click to go on. The client side is
	DialogueUI.client.luau.

	  Dialogue.prompt(part, name, actionText, onTalk)  adds the F prompt to a part;
	                    onTalk(player) runs when someone presses it
	  Dialogue.talk(player, speaker, lines, onDone?)   shows the lines; onDone(player)
	                    runs after the last line is closed
	  Dialogue.busy(player)                            true while a box is open

	A speaker is { name, color, pitch }. A line is a string, said by the
	speaker, or { who = "You", text = "..." } for something the player says.
	Use this for every character that matters (Fuzzlings, the Peeper, Nutkin,
	Elder Rowan, the fun-fact critters): no speech bubbles over heads.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type Speaker = { name: string, color: Color3?, pitch: number? }
export type Line = string | { who: string?, text: string }

local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local remote = remotes:FindFirstChild("Dialogue") :: RemoteEvent?
if not remote then
	local r = Instance.new("RemoteEvent")
	r.Name = "Dialogue"
	r.Parent = remotes
	remote = r
end
local DialogueRemote = remote :: RemoteEvent

local M = {}

type Open = { id: number, onDone: ((Player) -> ())?, opened: number }
local open: { [Player]: Open } = {}
local nextId = 0

function M.busy(player: Player): boolean
	return open[player] ~= nil
end

function M.talk(player: Player, speaker: Speaker, lines: { Line }, onDone: ((Player) -> ())?)
	nextId += 1
	open[player] = { id = nextId, onDone = onDone, opened = os.clock() }
	local out = {}
	for _, l in lines do
		if type(l) == "string" then
			table.insert(out, { text = l })
		else
			table.insert(out, { who = l.who, text = l.text })
		end
	end
	DialogueRemote:FireClient(player, {
		id = nextId,
		name = speaker.name,
		color = speaker.color or Color3.fromRGB(232, 150, 120),
		pitch = speaker.pitch or 1,
		lines = out,
	})
end

DialogueRemote.OnServerEvent:Connect(function(player: Player, id: unknown)
	local o = open[player]
	if not o or o.id ~= id then
		return
	end
	open[player] = nil
	if o.onDone then
		task.spawn(o.onDone, player)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	open[player] = nil
end)

function M.prompt(part: BasePart, name: string, actionText: string, onTalk: (Player) -> ()): ProximityPrompt
	local old = part:FindFirstChild("TalkPrompt")
	if old then
		old:Destroy()
	end
	local p = Instance.new("ProximityPrompt")
	p.Name = "TalkPrompt"
	p.ObjectText = name
	p.ActionText = actionText
	p.KeyboardKeyCode = Enum.KeyCode.F
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	p.MaxActivationDistance = 11
	p.RequiresLineOfSight = false
	p.HoldDuration = 0
	p.Parent = part
	p.Triggered:Connect(function(player: Player)
		local o = open[player]
		if o and os.clock() - o.opened < 60 then
			return -- already talking (a box left open over a minute is stale)
		end
		onTalk(player)
	end)
	return p
end

return M
