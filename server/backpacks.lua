local lang = pr_lib.locale()

local resourceName = GetCurrentResourceName()
local DATA_FILE = 'data/backpacks.json'
local boss = 'forge-boss'

BackpackProfiles = {}
ItemModels = {}
Backpacks = BackpackProfiles

local function deepCopy(value)
    return json.decode(json.encode(value))
end

local function defaultItemModelFallback(modelName)
    if Config.DefaultItemModels[modelName] then
        return Config.DefaultItemModels[modelName]
    end

    if Config.DefaultItemModels.backpack then
        return Config.DefaultItemModels.backpack
    end

    return Config.DefaultItemModels[Config.BackpackItems[1]]
end

local function isValidModelName(modelName)
    return type(modelName) == "string"
        and modelName ~= ""
        and modelName:match("^[%w_]+$") ~= nil
end

local function getFirstItemModel()
    for modelName in pairs(ItemModels) do
        return modelName
    end

    return Config.BackpackItems[1]
end

local function defaultProfileTemplate()
    return {
        label = lang("admin.default_label"),
        itemModel = getFirstItemModel(),
        price = 500,
        shopEnabled = false,
        slots = 30,
        weight = 100000,
        openTime = 5000,
        fixedCode = false,
        jobLock = false,
        allowCivilians = true,
    }
end

local function profileDefaultsForModel(itemModel)
    for _, profile in pairs(BackpackProfiles) do
        if profile.itemModel == itemModel then
            local copy = deepCopy(profile)
            local modelData = ItemModels[itemModel]
            if modelData and modelData.label then
                copy.label = modelData.label
            end
            return copy
        end
    end

    local template = defaultProfileTemplate()
    template.itemModel = itemModel

    local modelData = ItemModels[itemModel]
    if modelData and modelData.label then
        template.label = modelData.label
    end

    return template
end

local function normalizeProfile(data)
    data = type(data) == "table" and data or defaultProfileTemplate()
    data.label = data.label or lang("admin.default_label")
    data.itemModel = data.itemModel or Config.BackpackItems[1]
    data.slots = tonumber(data.slots) or 30
    data.weight = tonumber(data.weight) or 100000
    data.price = tonumber(data.price) or 0
    data.openTime = tonumber(data.openTime) or 5000
    data.shopEnabled = data.shopEnabled == true
    data.allowCivilians = data.allowCivilians ~= false

    if not ItemModels[data.itemModel] then
        data.itemModel = getFirstItemModel()
    end

    if data.fixedCode == "" or data.fixedCode == "false" then
        data.fixedCode = false
    end

    if data.jobLock == "" or data.jobLock == "false" or data.jobLock == false then
        data.jobLock = false
    elseif type(data.jobLock) == "string" then
        local jobs = {}
        for job in data.jobLock:gmatch("[^,%s]+") do
            jobs[#jobs + 1] = job
        end
        data.jobLock = #jobs > 0 and jobs or false
    end

    return data
end

local function normalizeItemModel(data, fallback)
    fallback = fallback or defaultItemModelFallback("backpack")
    data = type(data) == "table" and data or deepCopy(fallback)
    data.label = data.label or fallback.label or "Backpack Model"
    data.image = (data.image and data.image ~= "") and data.image or nil
    data.props = data.props or deepCopy(fallback.props)
    data.propSettings = data.propSettings or deepCopy(fallback.propSettings)
    data.clothing = data.clothing or deepCopy(fallback.clothing)
    data.anim = data.anim or deepCopy(fallback.anim)
    return data
end

local function migrateLegacyData(decoded)
    if decoded.profiles and decoded.itemModels then
        return decoded
    end

    local itemModels = deepCopy(Config.DefaultItemModels)
    local profiles = {}

    for key, data in pairs(decoded) do
        if key ~= "itemModels" and key ~= "profiles" and type(data) == "table" then
            profiles[key] = normalizeProfile({
                label = data.label,
                itemModel = forgeBackpack.IsItemModel(key) and key or Config.BackpackItems[1],
                price = data.price,
                shopEnabled = data.shopEnabled,
                slots = data.slots,
                weight = data.weight,
                openTime = data.openTime,
                fixedCode = data.fixedCode,
                jobLock = data.jobLock,
                allowCivilians = data.allowCivilians,
            })

            if forgeBackpack.IsItemModel(key) then
                itemModels[key] = normalizeItemModel({
                    label = data.label,
                    props = data.props,
                    propSettings = data.propSettings,
                    clothing = data.clothing,
                    anim = data.anim,
                }, Config.DefaultItemModels[key])
            end
        end
    end

    return {
        itemModels = itemModels,
        profiles = profiles,
    }
end

forgeBackpackAdminAces = { Config.AdminAce, ('command.%s'):format(Config.AdminCommand) }
if Config.ParentAdminAce then
    forgeBackpackAdminAces[#forgeBackpackAdminAces + 1] = Config.ParentAdminAce
end

function forgeBackpackIsAdmin(src)
    if src == 0 then return true end
    for _, ace in ipairs(forgeBackpackAdminAces) do
        if IsPlayerAceAllowed(src, ace) then return true end
    end
    return false
end

function forgeBackpackGetProfile(profileId)
    return BackpackProfiles[profileId]
end

function forgeBackpackGetResolved(profileId)
    return forgeBackpack.Resolve(profileId, BackpackProfiles, ItemModels)
end

function forgeBackpackGetResolvedFromItem(item)
    return forgeBackpack.ResolveFromItem(item, BackpackProfiles, ItemModels)
end

local function getCarryLimit()
    if Config.LimitBackpacks ~= true then return nil end

    local limit = math.floor(tonumber(Config.MaxBackpack) or 0)
    if limit < 1 then return nil end
    return limit
end

local function countInventoryBackpacks(inventory)
    local items = pr_lib.inventory.GetInventoryItems(inventory) or {}
    local count = 0

    for _, item in pairs(items) do
        if type(item) == "table" and forgeBackpack.IsItemModel(item.name, ItemModels) then
            count = count + math.max(0, math.floor(tonumber(item.count) or 1))
        end
    end

    return count
end

function forgeBackpackCanCarry(inventory, itemName, count, removingItem)
    local limit = getCarryLimit()
    if not limit or not forgeBackpack.IsItemModel(itemName, ItemModels) then
        return true, nil, limit
    end

    local current = countInventoryBackpacks(inventory)
    if type(removingItem) == "table" and forgeBackpack.IsItemModel(removingItem.name, ItemModels) then
        current = math.max(0, current - math.max(0, math.floor(tonumber(removingItem.count) or 1)))
    end

    local incoming = math.max(1, math.floor(tonumber(count) or 1))
    return current + incoming <= limit, current, limit
end

local function notifyCarryLimit(source, limit)
    source = tonumber(source)
    if not source or source <= 0 then return end

    pr_lib.notifications.Notify(source, {
        description = lang("notify.backpack_limit", { max = limit or Config.MaxBackpack }),
        type = "error"
    })
end

exports("CanCarryBackpack", function(inventory, itemName, count, removingItem)
    return forgeBackpackCanCarry(inventory, itemName, count, removingItem)
end)

local function registerCarryLimitHooks()
    if Config.LimitBackpacks ~= true or not pr_lib.inventory.RegisterHook then return end

    pr_lib.inventory.RegisterHook("swapItems", function(payload)
        if payload.toType ~= "player" or payload.fromInventory == payload.toInventory then return end

        local incoming = payload.fromSlot
        if type(incoming) ~= "table" or not forgeBackpack.IsItemModel(incoming.name, ItemModels) then return end

        local removing = payload.action == "swap" and type(payload.toSlot) == "table" and payload.toSlot or nil
        local allowed, _, limit = forgeBackpackCanCarry(payload.toInventory, incoming.name, payload.count, removing)
        if allowed then return end

        notifyCarryLimit(payload.source, limit)
        return false
    end)

    pr_lib.inventory.RegisterHook("buyItem", function(payload)
        if not forgeBackpack.IsItemModel(payload.itemName, ItemModels) then return end

        local allowed, _, limit = forgeBackpackCanCarry(payload.toInventory or payload.source, payload.itemName, payload.count)
        if allowed then return end

        notifyCarryLimit(payload.source, limit)
        return false
    end)
end
local function saveData()
    return SaveResourceFile(resourceName, DATA_FILE, json.encode({
        itemModels = ItemModels,
        profiles = BackpackProfiles,
    }, { indent = true }), -1)
end

local function persistEntry(entries, key, value, previousKey)
    local original = entries[key]
    local previous = previousKey and entries[previousKey]
    if previousKey then entries[previousKey] = nil end
    entries[key] = value

    local called, saved = pcall(saveData)
    if called and (saved == true or saved == 1) then return true end

    entries[key] = original
    if previousKey then entries[previousKey] = previous end
    return false
end

local function syncData(target)
    local data = {
        profiles = BackpackProfiles,
        itemModels = ItemModels,
    }
    if target and target > 0 then
        pr_lib.callback.trigger(target, 'forge-backpack:client:syncData', nil, data)
    else
        local players = GetPlayers()
        for i = 1, #players do
            local playerSrc = tonumber(players[i])
            if playerSrc then
                pr_lib.callback.trigger(playerSrc, 'forge-backpack:client:syncData', nil, data)
            end
        end
    end
end

local function sendInventorySnippet(src, modelName)
    if not src or src <= 0 then return end
    local modelData = ItemModels[modelName]
    if not modelData then return end

    pr_lib.callback.trigger(src, "forge-backpack:client:printInventorySnippet", nil, modelName, modelData)
end

local function registerUsableItem(itemName)
    local function onUse(source, itemData)
        pr_lib.callback.trigger(source, "forge-backpack:client:use", nil, {
            slot = itemData and itemData.slot
        })
    end

    if pr_lib.inventory.RegisterUsableItem then
        pr_lib.inventory.RegisterUsableItem(itemName, onUse)
    elseif pr_lib.framework.RegisterUsableItem then
        pr_lib.framework.RegisterUsableItem(itemName, onUse)
    end
end

local function registerAllUsableItems()
    local registered = {}

    for modelName in pairs(ItemModels) do
        if not registered[modelName] then
            registerUsableItem(modelName)
            registered[modelName] = true
        end
    end

    for i = 1, #Config.BackpackItems do
        local modelName = Config.BackpackItems[i]
        if not registered[modelName] then
            registerUsableItem(modelName)
            registered[modelName] = true
        end
    end
end

function forgeBackpackLoad()
    BackpackProfiles = {}
    ItemModels = deepCopy(Config.DefaultItemModels)

    local content = LoadResourceFile(resourceName, DATA_FILE)
    local decoded = content and content ~= "" and json.decode(content) or nil

    if type(decoded) == "table" then
        decoded = migrateLegacyData(decoded)

        for modelName, modelData in pairs(decoded.itemModels or {}) do
            ItemModels[modelName] = normalizeItemModel(
                modelData,
                defaultItemModelFallback(modelName)
            )
        end

        for profileId, profileData in pairs(decoded.profiles or {}) do
            BackpackProfiles[profileId] = normalizeProfile(profileData)
        end

        return
    end

    BackpackProfiles.small_civilian = normalizeProfile({
        label = "Small Backpack",
        itemModel = "backpack",
        price = 500,
        shopEnabled = true,
    })
    saveData()
end

function forgeBackpackSaveProfile(profileId, data, previousId)
    if type(profileId) ~= "string" or profileId == "" then
        return false, "invalid_name"
    end

    local previousKey = type(previousId) == 'string' and previousId ~= profileId and previousId or nil
    if not persistEntry(BackpackProfiles, profileId, normalizeProfile(data), previousKey) then
        return false, 'storage'
    end

    syncData()
    return true
end

function forgeBackpackDeleteProfile(profileId)
    if not BackpackProfiles[profileId] then
        return false, "not_found"
    end

    if not persistEntry(BackpackProfiles, profileId) then return false, 'storage' end
    syncData()
    return true
end

function forgeBackpackSaveItemModel(modelName, data)
    if not isValidModelName(modelName) then
        return false, "invalid_name"
    end

    local modelData = normalizeItemModel(data, defaultItemModelFallback(modelName))
    if not persistEntry(ItemModels, modelName, modelData) then return false, 'storage' end
    registerUsableItem(modelName)
    syncData()
    return true
end

function forgeBackpackCreateItemModel(modelName, data)
    if not isValidModelName(modelName) then
        return false, "invalid_name"
    end

    if ItemModels[modelName] then
        return false, "duplicate_item_name"
    end

    local modelData = normalizeItemModel(data or {}, defaultItemModelFallback(modelName))
    if not persistEntry(ItemModels, modelName, modelData) then return false, 'storage' end
    registerUsableItem(modelName)
    syncData()
    return true, modelData
end

function forgeBackpackDeleteItemModel(modelName)
    if not ItemModels[modelName] then
        return false, "not_found"
    end

    for _, profile in pairs(BackpackProfiles) do
        if profile.itemModel == modelName then
            return false, "model_in_use"
        end
    end

    if not persistEntry(ItemModels, modelName) then return false, 'storage' end
    syncData()
    return true
end

function forgeBackpackReload()
    forgeBackpackLoad()
    registerAllUsableItems()
    syncData()
    return {
        profiles = BackpackProfiles,
        itemModels = ItemModels,
    }
end

CreateThread(function()
    forgeBackpackLoad()
    registerAllUsableItems()
    registerCarryLimitHooks()
    syncData()
end)

pr_lib.callback.register('forge-backpack:server:requestSync', function(src)
    return {
        profiles = BackpackProfiles,
        itemModels = ItemModels,
    }
end)

pr_lib.callback.register('forge-backpack:server:isAdmin', function(src)
    return forgeBackpackIsAdmin(src)
end)

local adminActions = {}

local function registerAdminAction(operation, handler, auditLabel)
    adminActions[operation] = { run = handler, auditLabel = auditLabel }
    pr_lib.callback.register('forge-backpack:server:' .. operation, function(src, ...)
        if not forgeBackpackIsAdmin(src) then return false, 'no_permission' end
        return handler(src, ...)
    end)
end

registerAdminAction('getData', function()
    return {
        profiles = BackpackProfiles,
        itemModels = ItemModels,
    }
end)

registerAdminAction('saveProfile', function(_, profileId, data, previousId)
    return forgeBackpackSaveProfile(profileId, data, previousId)
end, 'Perfil de mochila salvo')

registerAdminAction('deleteProfile', function(_, profileId)
    return forgeBackpackDeleteProfile(profileId)
end, 'Perfil de mochila excluído')

registerAdminAction('saveItemModel', function(src, modelName, data)
    local ok, err = forgeBackpackSaveItemModel(modelName, data)
    if ok then
        sendInventorySnippet(src, modelName)
    end
    return ok, err
end, 'Modelo de mochila salvo')

registerAdminAction('reloadBackpacks', function()
    return forgeBackpackReload()
end, 'Configurações de mochilas recarregadas')

registerAdminAction('createProfileTemplate', function(_, itemModel)
    if itemModel and ItemModels[itemModel] then
        return profileDefaultsForModel(itemModel)
    end
    return defaultProfileTemplate()
end)

registerAdminAction('createItemModel', function(src, modelName, data)
    local ok, errOrData = forgeBackpackCreateItemModel(modelName, data)
    if ok then
        sendInventorySnippet(src, modelName)
    end
    return ok, errOrData
end, 'Modelo de mochila criado')

registerAdminAction('deleteItemModel', function(_, modelName)
    return forgeBackpackDeleteItemModel(modelName)
end, 'Modelo de mochila excluído')

registerAdminAction('createItemModelTemplate', function()
    return normalizeItemModel({}, defaultItemModelFallback("backpack"))
end)

pr_lib.callback.register('forge-backpack:server:bossAdmin', function(src, session, operation, ...)
    local called, allowed = pcall(function()
        return exports[boss]:CheckContextSession(src, resourceName, session)
    end)
    if not called or allowed ~= true then return false, 'no_permission' end

    local action = adminActions[operation]
    if not action then return false, 'invalid_action' end
    local result, detail = action.run(src, ...)
    if result and action.auditLabel then
        local message = action.auditLabel
        local key = ...
        if type(key) == 'string' and #key <= 140 and utf8.len(key) then
            message = message .. ' · ' .. key:gsub('%c', ' ')
        end
        local audited, recorded = pcall(function()
            return exports[boss]:RecordContextMutation(src, resourceName, message)
        end)
        if not audited or not recorded then
            print(('[forge-backpack] Não foi possível registrar no Boss (ID %d) · %s'):format(src, message))
        end
    end
    return result, detail
end)

-- Compatibilidade com callbacks antigos do menu
pr_lib.callback.register('forge-backpack:server:getBackpacks', function(src)
    if not forgeBackpackIsAdmin(src) then return false end
    return BackpackProfiles
end)

pr_lib.callback.register('forge-backpack:server:saveBackpack', function(src, profileId, data, previousId)
    if not forgeBackpackIsAdmin(src) then return false, "no_permission" end
    return forgeBackpackSaveProfile(profileId, data, previousId)
end)

pr_lib.callback.register('forge-backpack:server:deleteBackpack', function(src, profileId)
    if not forgeBackpackIsAdmin(src) then return false, "no_permission" end
    return forgeBackpackDeleteProfile(profileId)
end)

pr_lib.callback.register('forge-backpack:server:createTemplate', function(src)
    if not forgeBackpackIsAdmin(src) then return false end
    return defaultProfileTemplate()
end)
