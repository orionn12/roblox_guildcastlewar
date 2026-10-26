--!strict
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Panel = require(script.Parent.SystemLoadoutPanel)
local Catalog = require(Shared.SystemCatalog)
local Release = require(Shared.ContentRelease)
local Locale = require(Shared.Locale)
local LoadoutPanel = {}
function LoadoutPanel.open(screen: ScreenGui, source: any)
	Panel.open(screen, {
		catalog = Release.catalog(Catalog),
		getProfile = source.getProfile,
		Changed = source.Changed,
		request = source.request,
		itemName = Locale.itemName,
		itemDescription = Locale.itemDetail,
	})
end
return LoadoutPanel
