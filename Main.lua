if getgenv().RivalsCosmeticsCleanup then
	pcall(getgenv().RivalsCosmeticsCleanup)
end

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local rs = game:GetService("ReplicatedStorage")
local http = game:GetService("HttpService")
local starterGui = game:GetService("StarterGui")
local plr = game:GetService("Players").LocalPlayer

local LOGO_ID = "rbxassetid://109176645065256"

local function notify(title, text)
	pcall(function()
		starterGui:SetCore("SendNotification", {
			Title = title,
			Text = text,
			Duration = 3,
		})
	end)
end

local function logoIntro()
	if type(Drawing) ~= "table" or type(Drawing.new) ~= "function" then
		return
	end
	task.spawn(function()
		local ok, img = pcall(function()
			local d = Drawing.new("Image")
			d.Visible = false
			return d
		end)
		if not (ok and img) then return end

		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		local size = Vector2.new(96, 96)

		pcall(function()
			img.Data = game:HttpGet(LOGO_ID)
			img.Size = size
			img.Position = (vp - size) * 0.5
			img.Transparency = 0
			img.Visible = true
		end)

		task.wait(1.2)
		pcall(function()
			img.Visible = false
			img:Remove()
		end)
	end)
end

local function waitFor(getter)
	local deadline = os.clock() + 90
	while os.clock() < deadline do
		local ok, value = pcall(getter)
		if ok and value then
			return value
		end
		task.wait(0.5)
	end
end

local scripts = plr:WaitForChild("PlayerScripts")
local lib = waitFor(function() return require(rs.Modules.CosmeticLibrary) end)
local replicated = waitFor(function() return require(rs.Modules.ReplicatedClass) end)
local vmClass = waitFor(function() return require(scripts.Modules.ClientReplicatedClasses.ClientFighter.ClientItem.ClientViewModel) end)
local pdc = waitFor(function() return require(scripts.Controllers.PlayerDataController) end)
local viewModels = waitFor(function() return scripts.Assets.ViewModels end)
local classes = waitFor(function() return scripts.Modules.ViewModels end)
local equipRemote = waitFor(function() return rs.Remotes.Data.EquipCosmetic end)

if not (lib and replicated and vmClass and pdc and viewModels and classes and equipRemote) then
	warn("Rivals Cosmetics: game modules not ready")
	return
end

local folder = "Cryptic Hub"
local file = folder .. "/Rivals Cosmetics.json"
local slots = { Skin = true, Wrap = true, Charm = true, Finisher = true }
local scripted = { Wrap = true, Charm = true }
local added = {}
local saved = {}
local alive = true
local swaps = {}
local swapping = {}
local moduleCache = {}
local modelCache = {}
local oldGet = replicated.Get
local oldVmGet = rawget(vmClass, "Get")

local function get(key)
	local ok, v = pcall(pdc.CurrentData.Get, pdc.CurrentData, key)
	return ok and v or nil
end

waitFor(function() return get("CosmeticInventory") and get("WeaponInventory") end)

local function flush()
	pcall(function()
		if not isfolder(folder) then
			makefolder(folder)
		end
		writefile(file, http:JSONEncode(saved))
	end)
end

local function find(weapon)
	local list = get("WeaponInventory")
	if not list then return end
	for _, w in pairs(list) do
		if w.Name == weapon then
			return w
		end
	end
end

local inv = get("CosmeticInventory")
for name in pairs(lib.Cosmetics) do
	if inv and inv[name] == nil then
		inv[name] = true
		added[name] = true
	end
end

pcall(function()
	if isfile(file) then
		saved = http:JSONDecode(readfile(file))
	end
end)

for weapon, picks in pairs(saved) do
	local w = find(weapon)
	if w then
		for slot, entry in pairs(picks) do
			if slots[slot] and entry and lib.Cosmetics[entry.Name] then
				w[slot] = entry
			end
		end
	end
end

local function foreignFighter(object)
	if type(object) ~= "table" then return false end
	local item = rawget(object, "ClientItem") or object
	local fighter = type(item) == "table" and rawget(item, "ClientFighter")
	if type(fighter) ~= "table" then return false end
	local owner = rawget(fighter, "Player")
	return owner ~= nil and owner ~= plr
end

local function foreignArgs(...)
	for i = 1, math.min(select("#", ...), 3) do
		if foreignFighter((select(i, ...))) then
			return true
		end
	end
	return false
end

local function baseOf(name)
	local cosmetic = lib.Cosmetics[name]
	if cosmetic and cosmetic.Type == "Skin" and cosmetic.ItemName then
		return cosmetic.ItemName
	end
	return name
end

local function moduleOf(name)
	local cached = moduleCache[name]
	if cached == nil then
		local found = classes:FindFirstChild(name, true)
		cached = found and found:IsA("ModuleScript") and found or false
		moduleCache[name] = cached
	end
	return cached or nil
end

local function hasModel(name)
	local cached = modelCache[name]
	if cached == nil then
		cached = viewModels:FindFirstChild(name, true) ~= nil
		modelCache[name] = cached
	end
	return cached
end

local function skinClassFor(weapon, skin)
	local defaultModule = moduleOf(weapon)
	local skinModule = skin and moduleOf(skin.Name)
	if not (defaultModule and skinModule and hasModel(skin.Name)) then return end
	if skinModule.Parent ~= defaultModule.Parent and skinModule.Parent ~= defaultModule then return end
	local loaded, skinClass = pcall(require, skinModule)
	if loaded and type(skinClass) == "table" and type(skinClass.new) == "function" then
		return skinClass
	end
end

local function wantedSkin(weapon)
	local picks = saved[weapon]
	local skin = picks and picks.Skin
	if not skin then return false end
	if skinClassFor(weapon, skin) or (not moduleOf(skin.Name
