--!strict
-- #355：表示順と吹き出しの色を実画面・管理者のテスト設備で共用する。
local Chat = {}
local Config = require(script.Parent.Config)
Chat.BubbleAdorneeName = "ChatBubbleAnchor"
function Chat.setBubbleVisible(model: Model, visible: boolean)
	local root = model:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local anchor = root:FindFirstChild(Chat.BubbleAdorneeName)
	if not anchor then
		local created = Instance.new("Attachment")
		created.Name = Chat.BubbleAdorneeName
		created.Parent = root
		anchor = created
	end
	if anchor and anchor:IsA("Attachment") then
		-- 標準の吹き出しはキャラの子でないため、姿を隠す処理だけでは消えない。
		-- 本文や配送は変えず、既存の吹き出し・入力中の印も描画距離の外へ移す。
		anchor.Position = if visible then Vector3.zero else Vector3.new(0, Config.Communication.BubbleMaxDistance * 4, 0)
	end
end
Chat.Order = { "public", "team", "guild" }
function Chat.kind(channel: Instance?): string?
	if not channel then
		return nil
	end
	if channel:GetAttribute("GuildId") then
		return "guild"
	end
	local mode = channel:GetAttribute("ChatDestination")
	return if mode == "public" or mode == "team" then mode else nil
end
function Chat.color(kind: string?): Color3
	-- 11/13 実機A/B：画面の暖色の補正（WorldWarmth）で、薄い青が灰色・薄い緑が黄色っぽく見え、全体の白と見分けにくかった。
	-- 補正のあとでも青・緑に見えるよう、少しだけ色を濃くする（どちらも「薄い」色のまま）。
	return if kind == "team" then Color3.fromRGB(186, 216, 255) elseif kind == "guild" then Color3.fromRGB(196, 242, 196) else Color3.new(1, 1, 1)
end
return Chat
