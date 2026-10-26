--!strict
local Net = require(game:GetService("ReplicatedStorage").Shared.Net)
local Ui = require(script.Parent.Ui)
local State = {}
State.profile = nil :: any
local changed = Instance.new("BindableEvent")
State.Changed = changed.Event
function State.getProfile(): any
	return State.profile or {}
end
function State.request(action: string, payload: any?): any
	local ok, result = pcall(function()
		return Net.func("EquipmentRequest"):InvokeServer(action, payload)
	end)
	if not ok or typeof(result) ~= "table" then
		Ui.toast("common.network", "error")
		return { ok = false }
	end
	if result.message then
		Ui.toast(result.message, if result.ok then "good" else "error")
	end
	if result.profile then
		State.profile = result.profile
		changed:Fire("profile")
	end
	return result
end
return State
