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

local function syncInventoryAndSaved()
	local inv = get("CosmeticInventory")
	if inv then
		for name in pairs(lib.Cosmetics) do
			if inv[name] == nil then
				inv[name] = true
				added[name] = true
			end
		end
	end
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
end

pcall(function()
	if isfile(file) then
		saved = http:JSONDecode(readfile(file))
	end
end)

syncInventoryAndSaved()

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
	if skinClassFor(weapon, skin) or (not moduleOf(skin.Name) and hasModel(skin.Name)) then
		return skin.Name
	end
	return false
end

local function installSwap(weapon)
	if swaps[weapon] then return end
	local defaultModule = moduleOf(weapon)
	if not defaultModule then return end
	local ok, class = pcall(require, defaultModule)
	if not ok or type(class) ~= "table" or type(class.new) ~= "function" then return end
	local origNew = class.new
	swaps[weapon] = { class = class, origNew = origNew, own = rawget(class, "new") ~= nil }
	class.new = function(...)
		local thread = coroutine.running()
		local mine = alive and not swapping[thread] and not foreignArgs(...)
		local picks = mine and saved[weapon]
		local skin = picks and picks.Skin
		local skinClass = skin and skinClassFor(weapon, skin)
		if skinClass then
			swapping[thread] = { weapon = weapon, skin = skin.Name }
			local built, object = pcall(skinClass.new, ...)
			swapping[thread] = nil
			if built then
				if type(object) == "table" then
					rawset(object, "_rivalsSkin", skin.Name)
				end
				return object
			end
		end
		local object = origNew(...)
		if mine and type(object) == "table" then
			rawset(object, "_rivalsSkin", not skinClass and wantedSkin(weapon))
		end
		return object
	end
end

local function rebuildHeld(weapon)
	if not alive then return end
	local wanted = wantedSkin(weapon)
	for _, obj in ipairs(getgc(true)) do
		if type(obj) == "table" and type(rawget(obj, "Data")) == "table" and rawget(obj, "Model") and not rawget(obj, "_destroyed") then
			local item = rawget(obj, "ClientItem")
			if type(item) == "table" and rawget(item, "ViewModel") == obj and baseOf(obj.Data.Name) == weapon and not foreignFighter(obj)
				and (rawget(obj, "_rivalsSkin") or false) ~= wanted then
				local swap = swaps[weapon]
				local class = swap and swap.class or getmetatable(obj)
				local serial = rawget(obj, "_serial")
				if type(class) == "table" and type(class.new) == "function" and serial then
					pcall(function()
						if setthreadidentity then setthreadidentity(2) end
						local fresh = class.new(serial, item)
						if type(fresh) == "table" then
							if rawget(fresh, "_rivalsSkin") == nil then
								rawset(fresh, "_rivalsSkin", wanted)
							end
							item.ViewModel = fresh
							pcall(obj.Destroy, obj)
						end
					end)
				end
			end
		end
	end
end

for weapon, picks in pairs(saved) do
	if picks.Skin then
		installSwap(weapon)
	end
end

local function ensureHooks()
	if not alive then return end
	if replicated.Get ~= oldGet and not getgenv().RivalsRepHooked then
		oldGet = replicated.Get
	end
	replicated.Get = function(self, key)
		if alive and slots[key] and not foreignFighter(self) then
			local data = rawget(self, "Data")
			local picks = data and saved[baseOf(data.Name)]
			local entry = picks and picks[key]
			if entry ~= nil then
				return entry
			end
			if data and data.Name ~= nil and scripted[key] then
				return nil
			end
		end
		return oldGet(self, key)
	end
	getgenv().RivalsRepHooked = true

	local curVm = rawget(vmClass, "Get")
	if curVm and curVm ~= oldVmGet and not getgenv().RivalsVmHooked then
		oldVmGet = curVm
	end
	vmClass.Get = function(self, key)
		if alive and key == "Name" and not foreignFighter(self) then
			local data = rawget(self, "Data")
			if data then
				local weapon = baseOf(data.Name)
				local active = swapping[coroutine.running()]
				if active and active.weapon == weapon then
					return active.skin
				end
				local picks = saved[weapon]
				local skin = picks and picks.Skin
				if skin and not moduleOf(skin.Name) and hasModel(skin.Name) and (data.Name == weapon or not moduleOf(data.Name)) then
					return skin.Name
				end
			end
		end
		return (oldVmGet or replicated.Get)(self, key)
	end
	getgenv().RivalsVmHooked = true

	for weapon, swap in pairs(swaps) do
		if swap and swap.class and swap.origNew and swap.class.new ~= swap.origNew then
			local picks = saved[weapon]
			local skin = picks and picks.Skin
			if skin and type(swap.class.new) ~= "function" then
				swaps[weapon] = nil
				installSwap(weapon)
			end
		end
	end
end

ensureHooks()

local function refreshHeld(weapon, slot)
	if slot ~= "Wrap" and slot ~= "Charm" then return end
	for _, obj in ipairs(getgc(true)) do
		if type(obj) == "table" and type(rawget(obj, "Data")) == "table" and rawget(obj, "ClientItem") and rawget(obj, "Model") and not rawget(obj, "_destroyed") and not foreignFighter(obj) and baseOf(obj.Data.Name) == weapon then
			local entry = saved[weapon] and saved[weapon][slot]
			obj.Data[slot] = entry
			local signal = obj._value_changed_events and obj._value_changed_events[slot]
			if signal then
				pcall(signal.Fire, signal, entry)
			end
			if slot == "Wrap" and obj._UpdateWrap then
				pcall(obj._UpdateWrap, obj)
			end
		end
	end
end

local function equip(weapon, slot, name, extra)
	local w = find(weapon)
	if not w then return false end
	local entry
	if name then
		entry = { Name = name, Inverted = slot == "Wrap" and extra and extra.IsInverted or nil }
	end
	w[slot] = entry
	saved[weapon] = saved[weapon] or {}
	saved[weapon][slot] = entry
	if slot == "Skin" then
		installSwap(weapon)
		task.spawn(rebuildHeld, weapon)
	end
	flush()
	refreshHeld(weapon, slot)
	return true
end

getgenv().RivalsEquipHandler = function(self, ...)
	if not alive or self ~= equipRemote then return false end
	local weapon, slot, name, extra = ...
	return slots[slot] and (name == nil or lib.Cosmetics[name]) and equip(weapon, slot, name, extra) or false
end

if not getgenv().RivalsNamecallOriginal then
	getgenv().RivalsNamecallOriginal = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local handler = getgenv().RivalsEquipHandler
		if handler and not checkcaller() and getnamecallmethod() == "FireServer" and handler(self, ...) then
			return
		end
		return getgenv().RivalsNamecallOriginal(self, ...)
	end))
end

getgenv().RivalsCosmeticsCleanup = function()
	alive = false
	getgenv().RivalsEquipHandler = nil
	replicated.Get = oldGet
	vmClass.Get = oldVmGet
	for _, swap in pairs(swaps) do
		swap.class.new = swap.own and swap.origNew or nil
	end
	local cur = get("CosmeticInventory")
	if cur then
		for name in pairs(added) do
			cur[name] = nil
		end
	end
	getgenv().RivalsCosmeticsCleanup = nil
end

logoIntro()
notify("Aveorà.fun", "تم تفعيل السكربت")

task.spawn(function()
	while alive do
		syncInventoryAndSaved()
		ensureHooks()
		for weapon, picks in pairs(saved) do
			if picks.Skin then
				installSwap(weapon)
				rebuildHeld(weapon)
			end
			refreshHeld(weapon, "Wrap")
			refreshHeld(weapon, "Charm")
		end
		task.wait(2.5)
	end
end)
