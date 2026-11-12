--!strict
-- #374：マークは絵だけ。保存した番号は変えず、以前の縁模様だけ消す。
local Visual = {}
function Visual.apply(label: TextLabel | TextButton, _id: number)
	local old = label:FindFirstChild("Heraldry")
	if old then
		old:Destroy()
	end
end
return Visual
