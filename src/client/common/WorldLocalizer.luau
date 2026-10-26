--!strict
-- 3D 空間の文字を、この人の言語にする（WorldText の属性を読む）。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local WorldText = require(Shared.WorldText)

local WorldLocalizer = {}

local function argsOf(inst: Instance): { [string]: any }
	local args: { [string]: any } = WorldText.decode(inst:GetAttribute("LocArgs") :: string?)
	if args.temporary == "1" and args.name then
		args.name = Locale.flagName(args.name, true)
	end
	return args
end

local function apply(inst: Instance)
	if inst:IsA("TextLabel") then
		local raw = inst:GetAttribute("LocRaw")
		local key = inst:GetAttribute("LocKey")
		if typeof(raw) == "string" then
			inst.Text = raw
		elseif typeof(key) == "string" then
			inst.Text = Locale.t(key, argsOf(inst))
		end
	elseif inst:IsA("ProximityPrompt") then
		local action = inst:GetAttribute("LocAction")
		local object = inst:GetAttribute("LocObject")
		local args = argsOf(inst)
		if typeof(action) == "string" then
			inst.ActionText = Locale.t(action, args)
		end
		if typeof(object) == "string" then
			inst.ObjectText = Locale.t(object, args)
		end
	end
end

local watched: { [Instance]: boolean } = {}

local function watch(inst: Instance)
	if not (inst:IsA("TextLabel") or inst:IsA("ProximityPrompt")) or watched[inst] then
		return
	end
	watched[inst] = true
	apply(inst)
	for _, name in { "LocKey", "LocArgs", "LocRaw", "LocAction", "LocObject" } do
		inst:GetAttributeChangedSignal(name):Connect(function()
			apply(inst)
		end)
	end
end

function WorldLocalizer.start()
	for _, d in workspace:GetDescendants() do
		watch(d)
	end
	workspace.DescendantAdded:Connect(watch)
	workspace.DescendantRemoving:Connect(function(d)
		watched[d] = nil
	end)
end

return WorldLocalizer
