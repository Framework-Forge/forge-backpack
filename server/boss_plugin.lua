local boss = 'forge-boss'
local resource = GetCurrentResourceName()
local connected = false

local function register()
    if connected or GetResourceState(boss) ~= 'started' or GetResourceState(resource) ~= 'started' then return end

    local called, registered, reason = pcall(function()
        return exports[boss]:RegisterPlugin({
            id = 'forge-backpack',
            label = 'Forge Backpack',
            description = 'Gerencie perfis, modelos de item e configurações das mochilas.',
            icon = 'bi-backpack',
            category = 'inventario',
            categoryLabel = 'Inventário',
            requiredPerms = forgeBackpackAdminAces,
            context = { handler = 'ForgeBossContext' },
        })
    end)

    if called and registered then
        connected = true
        print('[forge-backpack] Plugin registrado no Forge Boss.')
    else
        print(('[forge-backpack] Plugin do Boss indisponível: %s'):format(tostring(reason or registered)))
    end
end

AddEventHandler('forge-boss:server:pluginsReady', register)
AddEventHandler('onServerResourceStart', function(name)
    if name == resource or name == boss then register() end
end)
AddEventHandler('onResourceStop', function(name)
    if name == boss then connected = false end
end)
