if not game:IsLoaded() then game.Loaded:Wait() end
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
while not player do
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    player = Players.LocalPlayer
end
local playerScripts = player:WaitForChild("PlayerScripts")
local controllers = playerScripts:WaitForChild("Controllers")
local UNLOCK_WEAPONS = true
local OVERRIDE_FINISHERS = true
local EnumLibrary = require(ReplicatedStorage.Modules:WaitForChild("EnumLibrary", 10))
if EnumLibrary then EnumLibrary:WaitForEnumBuilder() end
local CosmeticLibrary = require(ReplicatedStorage.Modules:WaitForChild("CosmeticLibrary", 10))
local ItemLibrary = require(ReplicatedStorage.Modules:WaitForChild("ItemLibrary", 10))
local DataController = require(controllers:WaitForChild("PlayerDataController", 10))
local equipped, favorites = {}, {}
local constructingWeapon, viewingProfile = nil, nil
local lastUsedWeapon = nil
local function cloneCosmetic(name, cosmeticType, options)
    local base = CosmeticLibrary.Cosmetics[name]
    if not base then return nil end
    local data = {}
    for key, value in pairs(base) do data[key] = value end
    data.Name = name
    data.Type = data.Type or cosmeticType
    data.Seed = data.Seed or math.random(1, 1000000)
    if EnumLibrary then
        local success, enumId = pcall(EnumLibrary.ToEnum, EnumLibrary, name)
        if success and enumId then data.Enum, data.ObjectID = enumId, data.ObjectID or enumId end
    end
    if options then
        if options.inverted ~= nil then data.Inverted = options.inverted end
        if options.favoritesOnly ~= nil then data.OnlyUseFavorites = options.favoritesOnly end
    end
    return data
end
local saveFile = "unlockall/config.json"
local function saveConfig()
    if not writefile then return end
    pcall(function()
        local config = {equipped = {}, favorites = favorites}
        for weapon, cosmetics in pairs(equipped) do
            config.equipped[weapon] = {}
            for cosmeticType, cosmeticData in pairs(cosmetics) do
                if cosmeticData and cosmeticData.Name then
                    config.equipped[weapon][cosmeticType] = {
                        name = cosmeticData.Name, seed = cosmeticData.Seed, inverted = cosmeticData.Inverted
                    }
                end
            end
        end
        makefolder("unlockall")
        writefile(saveFile, HttpService:JSONEncode(config))
    end)
end
local function loadConfig()
    if not readfile or not isfile or not isfile(saveFile) then return end
    pcall(function()
        local config = HttpService:JSONDecode(readfile(saveFile))
        if config.equipped then
            for weapon, cosmetics in pairs(config.equipped) do
                equipped[weapon] = {}
                for cosmeticType, cosmeticData in pairs(cosmetics) do
                    local cloned = cloneCosmetic(cosmeticData.name, cosmeticType, {inverted = cosmeticData.inverted})
                    if cloned then cloned.Seed = cosmeticData.seed equipped[weapon][cosmeticType] = cloned end
                end
            end
        end
        favorites = config.favorites or {}
    end)
end
local function isUnlockable(name, cosmetic)
    if not cosmetic then return false end
    local t = cosmetic.Type
    if t == "Skin" or t == "Charm" or t == "Dance" or t == "Emote" or t == "Wrap" or t == "Wrapping" or t == "Finisher" then
        return true
    end
    local n = name:lower()
    return (n:find("charm") or n:find("dance") or n:find("emote") or n:find("wrap") or n:find("finisher")) ~= nil
end
local originalOwnsCosmetic = CosmeticLibrary.OwnsCosmetic
CosmeticLibrary.OwnsCosmetic = function(self, inventory, name, weapon)
    if name:find("MISSING_") then return originalOwnsCosmetic(self, inventory, name, weapon) end
    if isUnlockable(name, CosmeticLibrary.Cosmetics[name]) then return true end
    return originalOwnsCosmetic(self, inventory, name, weapon)
end
for _, fnName in ipairs({"OwnsCosmeticNormally", "OwnsCosmeticUniversally", "OwnsCosmeticForWeapon"}) do
    local original = CosmeticLibrary[fnName]
    CosmeticLibrary[fnName] = function(self, inventory, name, weapon)
        if type(name) == "string" and not name:find("MISSING_") and isUnlockable(name, CosmeticLibrary.Cosmetics[name]) then
            return true
        end
        if original then return original(self, inventory, name, weapon) end
        return false
    end
end
local function getItemTable()
    return (type(ItemLibrary.Items) == "table" and ItemLibrary.Items)
        or (type(ItemLibrary.Weapons) == "table" and ItemLibrary.Weapons)
        or nil
end
local function isKnownWeapon(name)
    local items = getItemTable()
    return items ~= nil and items[name] ~= nil
end
local function stubWeapon(name)
    return {Name = name, Level = 1, XP = 0, Experience = 0, Kills = 0}
end
local invCache, invCacheFor, invCacheAt
local originalGet = DataController.Get
DataController.Get = function(self, key)
    local data = originalGet(self, key)
    if key == "CosmeticInventory" then
        if invCache and invCacheFor == data and os.clock() - invCacheAt < 0.25 then
            return invCache
        end
        local proxy = {}
        local sample
        if data then
            for k, v in pairs(data) do
                if CosmeticLibrary.Cosmetics[k] then proxy[k] = v end
                if sample == nil then sample = v end
            end
        end
        for name in pairs(CosmeticLibrary.Cosmetics) do
            if proxy[name] == nil then
                if type(sample) == "number" then proxy[name] = 1
                elseif type(sample) == "table" then proxy[name] = {}
                else proxy[name] = true end
            end
        end
        setmetatable(proxy, {__index = function(t, k)
            if CosmeticLibrary.Cosmetics[k] then return true end
            return nil
        end})
        invCache, invCacheFor, invCacheAt = proxy, data, os.clock()
        return proxy
    end
    if key == "FavoritedCosmetics" then
        local result = data and table.clone(data) or {}
        for weapon, favs in pairs(favorites) do
            result[weapon] = result[weapon] or {}
            for name, isFav in pairs(favs) do 
                result[weapon][name] = isFav
            end
        end
        return result
    end
    if key == "WeaponInventory" and type(data) == "table" then
        local result = table.clone(data)
        local items = UNLOCK_WEAPONS and getItemTable()
        if items then
            for name in pairs(items) do
                if type(name) == "string" and result[name] == nil then
                    result[name] = stubWeapon(name)
                end
            end
        end
        for weaponName, cosmetics in pairs(equipped) do
            local entry = result[weaponName]
            if weaponName ~= "Dances" and type(entry) == "table" then
                local merged = table.clone(entry)
                for cosmeticType, cosmeticData in pairs(cosmetics) do
                    merged[cosmeticType] = cosmeticData
                end
                result[weaponName] = merged
            end
        end
        return result
    end
    return data
end
local function reallyOwns(cosmeticName, weaponName)
    local ok, inventory = pcall(originalGet, DataController, "CosmeticInventory")
    if not ok or not inventory then return false end
    if rawget(inventory, cosmeticName) then return true end
    local ok2, owned = pcall(originalOwnsCosmetic, CosmeticLibrary, inventory, cosmeticName, weaponName)
    return ok2 and owned == true
end
local originalGetWeaponData = DataController.GetWeaponData
DataController.GetWeaponData = function(self, weaponName)
    local data = originalGetWeaponData(self, weaponName)
    if not data then
        if UNLOCK_WEAPONS and isKnownWeapon(weaponName) then
            data = stubWeapon(weaponName)
        else
            return nil
        end
    end
    local merged = {}
    for key, value in pairs(data) do merged[key] = value end
    merged.Name = weaponName
    if equipped[weaponName] then
        for cosmeticType, cosmeticData in pairs(equipped[weaponName]) do 
            merged[cosmeticType] = cosmeticData
        end
    end
    return merged
end
pcall(function()
    local LootLibrary = require(ReplicatedStorage.Modules:WaitForChild("LootLibrary", 10))
    local originalReward = LootLibrary.GetNextWeaponLevelReward
    if originalReward then
        LootLibrary.GetNextWeaponLevelReward = function(self, ...)
            local ok, result = pcall(originalReward, self, ...)
            if ok then return result end
            return nil
        end
    end
end)
local FighterController
pcall(function() FighterController = require(controllers:WaitForChild("FighterController", 10)) end)
if hookmetamethod then
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local dataRemotes = remotes and remotes:FindFirstChild("Data")
    local equipRemote = dataRemotes and dataRemotes:FindFirstChild("EquipCosmetic")
    local favoriteRemote = dataRemotes and dataRemotes:FindFirstChild("FavoriteCosmetic")
    local replicationRemotes = remotes and remotes:FindFirstChild("Replication")
    local fighterRemotes = replicationRemotes and replicationRemotes:FindFirstChild("Fighter")
    local useItemRemote = fighterRemotes and fighterRemotes:FindFirstChild("UseItem")
    if not useItemRemote and remotes then
        for _, descendant in ipairs(remotes:GetDescendants()) do
            if descendant:IsA("BaseRemoteEvent") and descendant.Name:lower():find("useitem") then
                useItemRemote = descendant
                break
            end
        end
    end
    local oldNamecall
    oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
        if getnamecallmethod() ~= "FireServer" then return oldNamecall(self, ...) end
        local args = {...}
        if useItemRemote and self == useItemRemote then
            local objectID = args[1]
            if FighterController then
                pcall(function()
                    local fighter = FighterController:GetFighter(player)
                    if fighter and fighter.Items then
                        for _, item in pairs(fighter.Items) do
                            if item:Get("ObjectID") == objectID then
                                lastUsedWeapon = item.Name
                                break
                            end
                        end
                    end
                end)
            end
        end
        if self == equipRemote then
            local weaponName, cosmeticType, cosmeticName, options = args[1], args[2], args[3], args[4] or {}
            local isNone = not cosmeticName or cosmeticName == "None" or cosmeticName == ""
            local isDance = cosmeticType ~= "Finisher" and (cosmeticType == "Dance" or cosmeticType == "Emote" or (not isNone and (cosmeticName:lower():find("dance") or cosmeticName:lower():find("emote"))))
            local overrideTable
            if isDance then
                equipped.Dances = equipped.Dances or {}
                overrideTable = equipped.Dances
            else
                equipped[weaponName] = equipped[weaponName] or {}
                overrideTable = equipped[weaponName]
            end
            if isNone then
                overrideTable[cosmeticType] = nil
                if isDance then
                    if not next(equipped.Dances) then equipped.Dances = nil end
                elseif not next(equipped[weaponName]) then
                    equipped[weaponName] = nil
                end
                task.defer(saveConfig)
                return oldNamecall(self, ...)
            end
            local owned = reallyOwns(cosmeticName, weaponName)
            local cloned = cloneCosmetic(cosmeticName, cosmeticType, {inverted = options.IsInverted, favoritesOnly = options.OnlyUseFavorites})
            if cloned then overrideTable[cosmeticType] = cloned end
            task.defer(function()
                pcall(function() DataController.CurrentData:Replicate(isDance and "CosmeticInventory" or "WeaponInventory") end)
                task.wait(0.1)
                saveConfig()
            end)
            if owned then return oldNamecall(self, ...) end
            return
        end
        if self == favoriteRemote then
            local wName, cName, isFav = args[1], args[2], args[3]
            local cosmetic = CosmeticLibrary.Cosmetics[cName]
            if cosmetic then
                favorites[wName] = favorites[wName] or {}
                favorites[wName][cName] = isFav or nil
                saveConfig()
                task.spawn(function() pcall(function() DataController.CurrentData:Replicate("FavoritedCosmetics") end) end)
            end
            return
        end
        return oldNamecall(self, ...)
    end))
end
local ClientItem
pcall(function() ClientItem = require(player.PlayerScripts.Modules.ClientReplicatedClasses.ClientFighter.ClientItem) end)
if ClientItem and ClientItem._CreateViewModel then
    local originalCreateViewModel = ClientItem._CreateViewModel
    ClientItem._CreateViewModel = function(self, viewmodelRef)
        local weaponName = self.Name
        local weaponPlayer = self.ClientFighter and self.ClientFighter.Player
        constructingWeapon = (weaponPlayer == player) and weaponName or nil
        if weaponPlayer == player and equipped[weaponName] and viewmodelRef then
            local dataKey = self:ToEnum("Data")
            local targetTable = viewmodelRef[dataKey] or viewmodelRef.Data
            if targetTable then
                if equipped[weaponName].Skin then
                    targetTable[self:ToEnum("Skin") or "Skin"] = equipped[weaponName].Skin
                    targetTable[self:ToEnum("Name") or "Name"] = equipped[weaponName].Skin.Name
                end
                if equipped[weaponName].Charm then
                    targetTable[self:ToEnum("Charm") or "Charm"] = equipped[weaponName].Charm
                end
                if equipped[weaponName].Wrap then
                    targetTable[self:ToEnum("Wrap") or "Wrap"] = equipped[weaponName].Wrap
                end
            end
        end
        local result = originalCreateViewModel(self, viewmodelRef)
        constructingWeapon = nil
        return result
    end
end
local viewModelModule = player.PlayerScripts.Modules.ClientReplicatedClasses.ClientFighter.ClientItem:FindFirstChild("ClientViewModel")
if viewModelModule then
    local ClientViewModel = require(viewModelModule)
    if ClientViewModel.GetCharm then
        local originalGetCharmFunc = ClientViewModel.GetCharm
        ClientViewModel.GetCharm = function(self)
            local weaponName = self.ClientItem and self.ClientItem.Name
            local weaponPlayer = self.ClientItem and self.ClientItem.ClientFighter and self.ClientItem.ClientFighter.Player
            if weaponName and weaponPlayer == player and equipped[weaponName] and equipped[weaponName].Charm then
                return equipped[weaponName].Charm
            end
            return originalGetCharmFunc(self)
        end
    end
    if ClientViewModel.GetWrap then
        local originalGetWrapFunc = ClientViewModel.GetWrap
        ClientViewModel.GetWrap = function(self)
            local weaponName = self.ClientItem and self.ClientItem.Name
            local weaponPlayer = self.ClientItem and self.ClientItem.ClientFighter and self.ClientItem.ClientFighter.Player
            if weaponName and weaponPlayer == player and equipped[weaponName] and equipped[weaponName].Wrap then
                return equipped[weaponName].Wrap
            end
            return originalGetWrapFunc(self)
        end
    end
    local originalNew = ClientViewModel.new
    ClientViewModel.new = function(replicatedData, clientItem)
        local weaponPlayer = clientItem.ClientFighter and clientItem.ClientFighter.Player
        local weaponName = constructingWeapon or clientItem.Name
        if weaponPlayer == player and equipped[weaponName] then
            local ReplicatedClass = require(ReplicatedStorage.Modules.ReplicatedClass)
            local dataKey = ReplicatedClass:ToEnum("Data")
            replicatedData[dataKey] = replicatedData[dataKey] or {}
            local cosmetics = equipped[weaponName]
            if cosmetics.Skin then replicatedData[dataKey][ReplicatedClass:ToEnum("Skin")] = cosmetics.Skin end
            if cosmetics.Charm then replicatedData[dataKey][ReplicatedClass:ToEnum("Charm")] = cosmetics.Charm end
            if cosmetics.Wrap then replicatedData[dataKey][ReplicatedClass:ToEnum("Wrap")] = cosmetics.Wrap end
        end
        local result = originalNew(replicatedData, clientItem)
        if weaponPlayer == player and equipped[weaponName] and equipped[weaponName].Wrap and result._UpdateWrap then
            result:_UpdateWrap()
            task.delay(0.1, function() if not result._destroyed then result:_UpdateWrap() end end)
        end
        return result
    end
end
ItemLibrary.GetViewModelImageFromWeaponData = function(self, weaponData, highRes)
    if not weaponData then return nil end
    local weaponName = weaponData.Name
    local shouldShowSkin = (weaponData.Skin and equipped[weaponName] and weaponData.Skin == equipped[weaponName].Skin) or (viewingProfile == player and equipped[weaponName] and equipped[weaponName].Skin)
    if shouldShowSkin and equipped[weaponName] and equipped[weaponName].Skin then
        local skinInfo = self.ViewModels[equipped[weaponName].Skin.Name]
        if skinInfo then return skinInfo[highRes and "ImageHighResolution" or "Image"] or skinInfo.Image end
    end
    return nil
end
local EmoteController
pcall(function() 
    EmoteController = require(controllers:WaitForChild("EmoteController", 10))
    if EmoteController and EmoteController.GetEmotes then
        local originalGetEmotes = EmoteController.GetEmotes
        EmoteController.GetEmotes = function(self)
            local emotes = originalGetEmotes(self)
            for name, cosmetic in pairs(CosmeticLibrary.Cosmetics) do
                if cosmetic and (cosmetic.Type == "Dance" or cosmetic.Type == "Emote" or name:lower():find("dance") or name:lower():find("emote")) then
                    if not emotes[name] then
                        emotes[name] = { Name = name, Type = cosmetic.Type, ObjectID = cosmetic.ObjectID, Enum = cosmetic.Enum }
                    end
                end
            end
            return emotes
        end
    end
end)
pcall(function()
    local ViewProfile = require(player.PlayerScripts.Modules.Pages.ViewProfile)
    if ViewProfile and ViewProfile.Fetch then
        local originalFetch = ViewProfile.Fetch
        ViewProfile.Fetch = function(self, targetPlayer)
            viewingProfile = targetPlayer
            return originalFetch(self, targetPlayer)
        end
    end
end)
if OVERRIDE_FINISHERS then
    task.spawn(function()
        local finishersFolder = ReplicatedStorage.Modules:WaitForChild("Finishers", 10)
        if not finishersFolder then return end
        local originals = {}
        local suppress = false
        local function isLocalEliminator(eliminator)
            if eliminator == nil then return false end
            if eliminator == player then return true end
            local character = player.Character
            local t = typeof(eliminator)
            if t == "Instance" then
                if character and (eliminator == character or eliminator:IsDescendantOf(character)) then return true end
                if eliminator:IsA("Player") then return eliminator == player end
                return false
            end
            if t == "number" then return eliminator == player.UserId end
            if t == "string" then return eliminator == player.Name end
            if t == "table" then
                if eliminator.Player == player then return true end
                local c = eliminator.Character
                return character ~= nil and c == character
            end
            return false
        end
        local function getHeldWeapon()
            if not FighterController then return nil end
            local ok, fighter = pcall(FighterController.GetFighter, FighterController, player)
            if not ok or type(fighter) ~= "table" then return nil end
            local function nameOf(item)
                if type(item) == "string" then return item end
                if type(item) == "table" or typeof(item) == "Instance" then
                    local okName, itemName = pcall(function() return item.Name end)
                    if okName and type(itemName) == "string" then return itemName end
                end
                return nil
            end
            for _, key in ipairs({"EquippedItem", "CurrentItem", "ActiveItem", "SelectedItem", "HeldItem"}) do
                local okKey, item = pcall(function() return fighter[key] end)
                if okKey and item then
                    local n = nameOf(item)
                    if n then return n end
                end
            end
            for _, method in ipairs({"GetEquippedItem", "GetCurrentItem", "GetActiveItem", "GetSelectedItem", "GetHeldItem"}) do
                local okMethod, item = pcall(function() return fighter[method](fighter) end)
                if okMethod and item then
                    local n = nameOf(item)
                    if n then return n end
                end
            end
            return nil
        end
        local function pickTarget()
            local weapon = getHeldWeapon() or lastUsedWeapon
            local finisher = weapon and equipped[weapon] and equipped[weapon].Finisher
            if finisher and finisher.Name and originals[finisher.Name] then
                return finisher.Name
            end
            return nil
        end
        local function build(name, ...)
            if name == "Every Finisher Ever" then
                suppress = true
                local ok, result = pcall(originals[name], ...)
                suppress = false
                if not ok then error(result, 0) end
                return result
            end
            return originals[name](...)
        end
        for _, moduleScript in ipairs(finishersFolder:GetChildren()) do
            if moduleScript:IsA("ModuleScript") then
                local name = moduleScript.Name
                local ok, class = pcall(require, moduleScript)
                if ok and type(class) == "table" and type(class.new) == "function" then
                    originals[name] = class.new
                    class.new = function(subject, isFinal, eliminator, ...)
                        if suppress then
                            return originals[name](subject, isFinal, eliminator, ...)
                        end
                        if isLocalEliminator(eliminator) then
                            local target = pickTarget()
                            if target and target ~= name then
                                local okBuild, object = pcall(build, target, subject, isFinal, eliminator, ...)
                                if okBuild and object then return object end
                            end
                        end
                        return build(name, subject, isFinal, eliminator, ...)
                    end
                end
            end
        end
    end)
end
loadConfig()
