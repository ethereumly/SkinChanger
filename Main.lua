if getgenv().AveoraUnlockCleanup then
	pcall(getgenv().AveoraUnlockCleanup)
end

if not game:IsLoaded() then
	pcall(function() game.Loaded:Wait() end)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer

local LOGO_ID = "rbxassetid://109176645065256"

local function playLogoIntro()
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

		local okData, data = pcall(function()
			return game:HttpGet(LOGO_ID)
		end)
		if not (okData and type(data) == "string" and #data > 0) then
			pcall(function() img:Remove() end)
			return
		end

		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		local size = Vector2.new(96, 96)

		pcall(function()
			img.Data = data
			img.Size = size
			img.Position = (vp - size) * 0.5
			img.Transparency = 0
			img.Visible = true
		end)

		task.wait(1.15)
		pcall(function()
			img.Visible = false
			img:Remove()
		end)
	end)
end

local function waitFor(getter, timeout)
	local deadline = os.clock() + (timeout or 90)
	while os.clock() < deadline do
		local ok, val = pcall(getter)
		if ok and val then
			return val
		end
		task.wait(0.4)
	end
end

local PlayerScripts = LocalPlayer:WaitForChild("PlayerScripts")
local mods = ReplicatedStorage:WaitForChild("Modules")

local cosLib = waitFor(function() return require(mods:WaitForChild("CosmeticLibrary")) end)
local itemLib = waitFor(function() return require(mods:WaitForChild("ItemLibrary")) end)
local repClass = waitFor(function() return require(mods:WaitForChild("ReplicatedClass")) end)
local vmClass = waitFor(function() return require(PlayerScripts.Modules.ClientReplicatedClasses.ClientFighter.ClientItem.ClientViewModel) end)
local pdCtrl = waitFor(function() return require(PlayerScripts.Controllers.PlayerDataController) end)
local vmAssets = PlayerScripts:WaitForChild("Assets"):WaitForChild("ViewModels")
local vmModules = PlayerScripts:WaitForChild("Modules"):WaitForChild("ViewModels")

local EQUIP_SLOTS = { Skin = true, Wrap = true, Charm = true, Finisher = true }
local SCRIPTED_SLOTS = { Wrap = true, Charm = true }

local alive = true
local addedCosmetics = {}
local savedCosmetics = getgenv().AveoraSavedCosmetics or {}
getgenv().AveoraSavedCosmetics = savedCosmetics
local swaps = {}
local swapping = {}
local moduleCache = {}
local modelCache = {}

local oldRepGet = getgenv().AveoraOrigRepGet or repClass.Get
getgenv().AveoraOrigRepGet = oldRepGet
local oldVmGet = getgenv().AveoraOrigVmGet or rawget(vmClass, "Get")
getgenv().AveoraOrigVmGet = oldVmGet

local function getPlayerData(key)
	if not (pdCtrl and pdCtrl.CurrentData and type(pdCtrl.CurrentData.Get) == "function") then
		return nil
	end
	local ok, v = pcall(pdCtrl.CurrentData.Get, pdCtrl.CurrentData, key)
	return ok and v or nil
end

waitFor(function()
	return getPlayerData("CosmeticInventory") and getPlayerData("WeaponInventory")
end)

local function unlockAllInventory()
	if not alive then return end

	local inv = getPlayerData("CosmeticInventory")
	if type(inv) == "table" and cosLib and type(cosLib.Cosmetics) == "table" then
		for name in pairs(cosLib.Cosmetics) do
			if inv[name] == nil then
				inv[name] = true
				addedCosmetics[name] = true
			end
		end
	end

	local weapList = getPlayerData("WeaponInventory")
	if type(weapList) == "table" and itemLib and type(itemLib.Items) == "table" then
		local existing = {}
		for _, w in pairs(weapList) do
			if type(w) == "table" and w.Name then
				existing[w.Name] = true
			end
		end
		for name in pairs(itemLib.Items) do
			if not existing[name] then
				table.insert(weapList, {
					Name = name,
					Level = 100,
					Prestige = 5,
					XP = 99999,
					IsFavorited = false,
				})
			end
		end
	end

	pcall(function()
		LocalPlayer:SetAttribute("UnlockerEnabled", true)
		LocalPlayer:SetAttribute("UnlockAllSkins", true)
		LocalPlayer:SetAttribute("UnlockAll", true)
		LocalPlayer:SetAttribute("AllSkinsUnlocked", true)
	end)
end

local function findWeaponEntry(weapon)
	local list = getPlayerData("WeaponInventory")
	if type(list) ~= "table" then return nil end
	for _, w in pairs(list) do
		if type(w) == "table" and w.Name == weapon then
			return w
		end
	end
end

local function isForeignFighter(object)
	if type(object) ~= "table" then return false end
	local item = rawget(object, "ClientItem") or object
	local fighter = type(item) == "table" and rawget(item, "ClientFighter")
	if type(fighter) ~= "table" then return false end
	local owner = rawget(fighter, "Player")
	return owner ~= nil and owner ~= LocalPlayer
end

local function hasForeignArgs(...)
	for i = 1, math.min(select("#", ...), 3) do
		if isForeignFighter((select(i, ...))) then
			return true
		end
	end
	return false
end

local function baseWeaponOf(name)
	local c = cosLib and cosLib.Cosmetics and cosLib.Cosmetics[name]
	if c and c.Type == "Skin" and c.ItemName then
		return c.ItemName
	end
	return name
end

local function moduleOf(name)
	if moduleCache[name] == nil then
		local found = vmModules:FindFirstChild(name, true)
		moduleCache[name] = (found and found:IsA("ModuleScript")) and found or false
	end
	return moduleCache[name] or nil
end

local function hasModel(name)
	if modelCache[name] == nil then
		modelCache[name] = vmAssets:FindFirstChild(name, true) ~= nil
	end
	return modelCache[name]
end

local function skinClassFor(weapon, skin)
	local defaultModule = moduleOf(weapon)
	local skinModule = skin and moduleOf(skin.Name)
	if not (defaultModule and skinModule and hasModel(skin.Name)) then return nil end
	local ok, skinClass = pcall(require, skinModule)
	if ok and type(skinClass) == "table" and type(skinClass.new) == "function" then
		return skinClass
	end
end

local function wantedSkin(weapon)
	local picks = savedCosmetics[weapon]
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
		local mine = alive and not swapping[thread] and not hasForeignArgs(...)
		local picks = mine and savedCosmetics[weapon]
		local skin = picks and picks.Skin
		local skinClass = skin and skinClassFor(weapon, skin)

		if skinClass then
			swapping[thread] = { weapon = weapon, skin = skin.Name }
			local built, object = pcall(skinClass.new, ...)
			swapping[thread] = nil
			if built and type(object) == "table" then
				rawset(object, "_rivalsSkin", skin.Name)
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
	if not alive or type(getgc) ~= "function" then return end
	local wanted = wantedSkin(weapon)
	local okGc, list = pcall(getgc, true)
	if not okGc or type(list) ~= "table" then return end
	for _, obj in ipairs(list) do
		if type(obj) == "table" and type(rawget(obj, "Data")) == "table" and rawget(obj, "Model") and not rawget(obj, "_destroyed") then
			local item = rawget(obj, "ClientItem")
			if type(item) == "table" and rawget(item, "ViewModel") == obj and baseWeaponOf(obj.Data.Name) == weapon and not isForeignFighter(obj)
				and (rawget(obj, "_rivalsSkin") or false) ~= wanted then
				local swap = swaps[weapon]
				local class = (swap and swap.class) or getmetatable(obj)
				local serial = rawget(obj, "_serial")
				if type(class) == "table" and type(class.new) == "function" and serial then
					pcall(function()
						if type(setthreadidentity) == "function" then pcall(setthreadidentity, 2) end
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

local function refreshHeld(weapon, slot)
	if (slot ~= "Wrap" and slot ~= "Charm") or type(getgc) ~= "function" then return end
	local okGc, list = pcall(getgc, true)
	if not okGc or type(list) ~= "table" then return end
	for _, obj in ipairs(list) do
		if type(obj) == "table" and type(rawget(obj, "Data")) == "table" and rawget(obj, "ClientItem") and rawget(obj, "Model") and not rawget(obj, "_destroyed") and not isForeignFighter(obj) and baseWeaponOf(obj.Data.Name) == weapon then
			local entry = savedCosmetics[weapon] and savedCosmetics[weapon][slot]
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

local function equipCosmetic(weapon, slot, name, extra)
	if not alive or not EQUIP_SLOTS[slot] or type(weapon) ~= "string" then return false end
	unlockAllInventory()

	local entry = nil
	if name ~= nil and name ~= "" and name ~= "Default" and name ~= "None" then
		entry = {
			Name = name,
			Inverted = (slot == "Wrap" and type(extra) == "table" and extra.IsInverted) or nil,
		}
	end

	local w = findWeaponEntry(weapon)
	if w then
		w[slot] = entry
	end

	savedCosmetics[weapon] = savedCosmetics[weapon] or {}
	savedCosmetics[weapon][slot] = entry

	if slot == "Skin" then
		installSwap(weapon)
		task.spawn(rebuildHeld, weapon)
	else
		refreshHeld(weapon, slot)
	end
	return true
end

repClass.Get = function(self, key)
	if alive and EQUIP_SLOTS[key] and not isForeignFighter(self) then
		local data = rawget(self, "Data")
		local picks = data and savedCosmetics[baseWeaponOf(data.Name)]
		local entry = picks and picks[key]
		if entry ~= nil then
			return entry
		end
		if data and data.Name ~= nil and SCRIPTED_SLOTS[key] then
			return nil
		end
	end
	return oldRepGet(self, key)
end

vmClass.Get = function(self, key)
	if alive and key == "Name" and not isForeignFighter(self) then
		local data = rawget(self, "Data")
		if data then
			local weapon = baseWeaponOf(data.Name)
			local active = swapping[coroutine.running()]
			if active and active.weapon == weapon then
				return active.skin
			end
			local picks = savedCosmetics[weapon]
			local skin = picks and picks.Skin
			if skin and not moduleOf(skin.Name) and hasModel(skin.Name) and (data.Name == weapon or not moduleOf(data.Name)) then
				return skin.Name
			end
		end
	end
	local fallback = oldVmGet or repClass.Get
	if type(fallback) == "function" then
		return fallback(self, key)
	end
	return nil
end

local equipRem = ReplicatedStorage:FindFirstChild("Remotes")
equipRem = equipRem and equipRem:FindFirstChild("Data") and equipRem.Data:FindFirstChild("EquipCosmetic")

getgenv().AveoraEquipHandler = function(self, ...)
	if not alive or not equipRem or self ~= equipRem then return false end
	local weapon, slot, name, extra = ...
	if not EQUIP_SLOTS[slot] then return false end
	if name ~= nil and cosLib and type(cosLib.Cosmetics) == "table" and not cosLib.Cosmetics[name] then
		return false
	end
	return equipCosmetic(weapon, slot, name, extra)
end

if type(hookmetamethod) == "function" and type(newcclosure) == "function" and type(getnamecallmethod) == "function" and not getgenv().AveoraNamecallHook then
	local origNc
	origNc = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local handler = getgenv().AveoraEquipHandler
		local isCaller = false
		if type(checkcaller) == "function" then
			local okC, resC = pcall(checkcaller)
			if okC then isCaller = resC end
		end
		if handler and not isCaller and getnamecallmethod() == "FireServer" and handler(self, ...) then
			return
		end
		return origNc(self, ...)
	end))
	getgenv().AveoraNamecallHook = origNc
end

getgenv().AveoraUnlockCleanup = function()
	alive = false
	getgenv().AveoraEquipHandler = nil
	repClass.Get = oldRepGet
	if oldVmGet then vmClass.Get = oldVmGet end
	for _, swap in pairs(swaps) do
		pcall(function()
			swap.class.new = swap.own and swap.origNew or nil
		end)
	end
	table.clear(swaps)
	local inv = getPlayerData("CosmeticInventory")
	if type(inv) == "table" then
		for name in pairs(addedCosmetics) do
			inv[name] = nil
		end
	end
	getgenv().AveoraUnlockCleanup = nil
end

playLogoIntro()
unlockAllInventory()

for weapon, picks in pairs(savedCosmetics) do
	local w = findWeaponEntry(weapon)
	if w then
		for slot, entry in pairs(picks) do
			if EQUIP_SLOTS[slot] then
				w[slot] = entry
			end
		end
	end
	if picks.Skin then
		installSwap(weapon)
		task.spawn(rebuildHeld, weapon)
	end
	refreshHeld(weapon, "Wrap")
	refreshHeld(weapon, "Charm")
end
