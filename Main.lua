if getgenv().AveoraPcCleanup then
	pcall(getgenv().AveoraPcCleanup)
end

if not game:IsLoaded() then
	pcall(function() game.Loaded:Wait() end)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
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

		task.wait(1.1)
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
		task.wait(0.35)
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

local SLOTS = { Skin = true, Wrap = true, Charm = true, Finisher = true }
local SCRIPTED = { Wrap = true, Charm = true }

local alive = true
local added = {}
local saved = {}
local swaps = {}
local swapping = {}
local modCache = {}
local mdlCache = {}

local origRepGet = repClass.Get
local origVmGet = rawget(vmClass, "Get")

local function getData(key)
	local cur = pdCtrl and pdCtrl.CurrentData
	if not cur or type(cur.Get) ~= "function" then return nil end
	local ok, v = pcall(cur.Get, cur, key)
	return ok and v or nil
end

waitFor(function()
	return getData("CosmeticInventory") and getData("WeaponInventory")
end)

local function syncInventory()
	if not alive then return end
	local inv = getData("CosmeticInventory")
	if type(inv) == "table" and cosLib and type(cosLib.Cosmetics) == "table" then
		for name in pairs(cosLib.Cosmetics) do
			if inv[name] == nil then
				inv[name] = true
				added[name] = true
			end
		end
	end

	local weaps = getData("WeaponInventory")
	if type(weaps) == "table" and itemLib and type(itemLib.Items) == "table" then
		local seen = {}
		for _, w in pairs(weaps) do
			if type(w) == "table" and w.Name then
				seen[w.Name] = true
			end
		end
		for name in pairs(itemLib.Items) do
			if not seen[name] then
				table.insert(weaps, {
					Name = name,
					Level = 100,
					Prestige = 5,
					XP = 99999,
					IsFavorited = false,
				})
			end
		end
	end

	for weapon, picks in pairs(saved) do
		for _, w in pairs(weaps or {}) do
			if type(w) == "table" and w.Name == weapon then
				for slot, entry in pairs(picks) do
					if SLOTS[slot] then
						w[slot] = entry
					end
				end
			end
		end
	end
end

local function isForeign(obj)
	if type(obj) ~= "table" then return false end
	local item = rawget(obj, "ClientItem") or obj
	local fighter = type(item) == "table" and rawget(item, "ClientFighter")
	if type(fighter) ~= "table" then return false end
	local owner = rawget(fighter, "Player")
	return owner ~= nil and owner ~= LocalPlayer
end

local function baseWeapon(name)
	local c = cosLib and cosLib.Cosmetics and cosLib.Cosmetics[name]
	if c and c.Type == "Skin" and c.ItemName then
		return c.ItemName
	end
	return name
end

local function getModule(name)
	if modCache[name] == nil then
		local found = vmModules:FindFirstChild(name, true)
		modCache[name] = (found and found:IsA("ModuleScript")) and found or false
	end
	return modCache[name] or nil
end

local function hasModel(name)
	if mdlCache[name] == nil then
		mdlCache[name] = vmAssets:FindFirstChild(name, true) ~= nil
	end
	return mdlCache[name]
end

local function skinClass(weapon, skin)
	local defMod = getModule(weapon)
	local skMod = skin and getModule(skin.Name)
	if not (defMod and skMod and hasModel(skin.Name)) then return nil end
	if skMod.Parent ~= defMod.Parent and skMod.Parent ~= defMod then return nil end
	local ok, cls = pcall(require, skMod)
	if ok and type(cls) == "table" and type(cls.new) == "function" then
		return cls
	end
end

local function installSwap(weapon)
	if swaps[weapon] then return end
	local defMod = getModule(weapon)
	if not defMod then return end
	local ok, cls = pcall(require, defMod)
	if not ok or type(cls) ~= "table" or type(cls.new) ~= "function" then return end

	local oldNew = cls.new
	swaps[weapon] = { cls = cls, oldNew = oldNew, hadOwn = rawget(cls, "new") ~= nil }

	cls.new = function(...)
		local th = coroutine.running()
		local picks = alive and not swapping[th] and saved[weapon]
		local skin = picks and picks.Skin
		local skCls = skin and skinClass(weapon, skin)
		if skCls then
			swapping[th] = { weapon = weapon, skin = skin.Name }
			local built, obj = pcall(skCls.new, ...)
			swapping[th] = nil
			if built then
				if type(obj) == "table" then
					rawset(obj, "_aveoraSkin", skin.Name)
				end
				return obj
			end
		end
		return oldNew(...)
	end
end

local function reapplyHeld()
	if not alive or type(getgc) ~= "function" then return end
	local okGc, list = pcall(getgc, true)
	if not okGc or type(list) ~= "table" then return end

	for _, obj in ipairs(list) do
		if type(obj) == "table" and type(rawget(obj, "Data")) == "table" and rawget(obj, "Model") and not rawget(obj, "_destroyed") and not isForeign(obj) then
			local wName = baseWeapon(obj.Data.Name)
			local picks = saved[wName]
			if picks then
				for slot, entry in pairs(picks) do
					if slot == "Wrap" or slot == "Charm" then
						obj.Data[slot] = entry
						local sig = obj._value_changed_events and obj._value_changed_events[slot]
						if sig then pcall(sig.Fire, sig, entry) end
						if slot == "Wrap" and obj._UpdateWrap then pcall(obj._UpdateWrap, obj) end
					end
				end
			end
		end
	end
end

local function applyHooks()
	if repClass.Get ~= origRepGet and getgenv().AveoraRepHooked then return end
	origRepGet = repClass.Get
	repClass.Get = function(self, key)
		if alive and SLOTS[key] and not isForeign(self) then
			local data = rawget(self, "Data")
			local picks = data and saved[baseWeapon(data.Name)]
			local entry = picks and picks[key]
			if entry ~= nil then
				return entry
			end
			if data and data.Name ~= nil and SCRIPTED[key] then
				return nil
			end
		end
		return origRepGet(self, key)
	end

	local curVmGet = rawget(vmClass, "Get")
	if curVmGet then
		origVmGet = curVmGet
		vmClass.Get = function(self, key)
			if alive and key == "Name" and not isForeign(self) then
				local data = rawget(self, "Data")
				if data then
					local wName = baseWeapon(data.Name)
					local act = swapping[coroutine.running()]
					if act and act.weapon == wName then
						return act.skin
					end
					local picks = saved[wName]
					local skin = picks and picks.Skin
					if skin and not getModule(skin.Name) and hasModel(skin.Name) then
						return skin.Name
					end
				end
			end
			return origVmGet(self, key)
		end
	end
	getgenv().AveoraRepHooked = true
end

local remotes = ReplicatedStorage:FindFirstChild("Remotes")
local equipRem = remotes and remotes:FindFirstChild("Data") and remotes.Data:FindFirstChild("EquipCosmetic")

if type(hookmetamethod) == "function" and type(newcclosure) == "function" and type(getnamecallmethod) == "function" and equipRem and not getgenv().AveoraPcNc then
	local oldNc
	oldNc = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		if alive and self == equipRem and getnamecallmethod() == "FireServer" then
			local isCaller = false
			if type(checkcaller) == "function" then
				local okC, resC = pcall(checkcaller)
				if okC then isCaller = resC end
			end
			if not isCaller then
				local weapon, slot, name, extra = ...
				if SLOTS[slot] and type(weapon) == "string" then
					saved[weapon] = saved[weapon] or {}
					local entry = (name and name ~= "" and name ~= "Default" and name ~= "None")
						and { Name = name, Inverted = (slot == "Wrap" and type(extra) == "table" and extra.IsInverted) or nil }
						or nil
					saved[weapon][slot] = entry
					if slot == "Skin" then
						installSwap(weapon)
					end
					syncInventory()
					reapplyHeld()
					return
				end
			end
		end
		return oldNc(self, ...)
	end))
	getgenv().AveoraPcNc = oldNc
end

getgenv().AveoraPcCleanup = function()
	alive = false
	repClass.Get = origRepGet
	if origVmGet then vmClass.Get = origVmGet end
	for _, s in pairs(swaps) do
		pcall(function()
			s.cls.new = s.hadOwn and s.oldNew or nil
		end)
	end
	table.clear(swaps)
	local inv = getData("CosmeticInventory")
	if type(inv) == "table" then
		for name in pairs(added) do
			inv[name] = nil
		end
	end
	getgenv().AveoraPcCleanup = nil
end

playLogoIntro()
syncInventory()
applyHooks()

task.spawn(function()
	local elapsed = 0
	while alive and elapsed < 60 do
		task.wait(2.5)
		elapsed += 2.5
		pcall(syncInventory)
		pcall(applyHooks)
		pcall(reapplyHeld)
	end
end
