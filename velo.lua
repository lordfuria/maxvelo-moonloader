--[[
    ============================================================
    MaxVelo v1.0 — MoonLoader SA-MP

    CREDITOS: criado por lord.furia
    Se for postar ou passar pra frente, mantenha os creditos.
    ============================================================

    Comando: /ss

    /ss          liga/desliga sem limite de velocidade
    /ss 120      liga com limite de 120 (troca o numero pelo que quiser)

    Com o Max Velo ligado, dentro do veiculo:
    - Segura o botao lateral da frente do mouse (X2): acelera forte
    - Segura o botao lateral de tras do mouse (X1): para na hora
    - Com limite definido, o veiculo nao passa dele nem soltando o botao

    Junto vai o que ja acompanhava o /ss no PlayerOps:
    - Trava de carreta: se a carreta soltar do caminhao, reengata na hora
    - Se o veiculo capotar e ficar quase parado por 1s, desvirar sozinho

    Funcao retirada do PlayerOps do lord.furia, sem painel e sem nuvem.
    Nao use junto com o PlayerOps: os dois registram o comando /ss.
]]

script_name("MaxVelo")
script_author("lord.furia")
script_version("1.0")
script_description("MaxVelo by lord.furia - /ss liga/desliga, /ss [limite] com teto de velocidade")

-- Evita compilar chamadas nativas que podem reentrar em callbacks Lua.
require('jit').off(true, true)
require "lib.moonloader"

local function notify(msg)
    if not msg or msg == "" then return end
    if type(sampAddChatMessage) == 'function' then
        sampAddChatMessage('[MaxVelo] ' .. tostring(msg), 0xFFB388FF)
    end
end

-- Leitura de teclas fisicas somente quando o GTA tem foco.
local function temFoco()
    if type(isGameWindowForeground) ~= 'function' then return false end
    local ok, foco = pcall(isGameWindowForeground)
    return ok and foco == true
end
local function teclaManual(key)
    return temFoco() and isKeyDown(key) or false
end

local function jogadorDisponivel()
    if not isSampAvailable() then return false end
    if type(sampGetGamestate) == 'function' and sampGetGamestate() ~= 3 then return false end
    if type(sampIsLocalPlayerSpawned) == "function" then
        local ok, spawned = pcall(sampIsLocalPlayerSpawned)
        if not ok or not spawned then return false end
    end
    return PLAYER_PED ~= nil and PLAYER_PED ~= 0 and doesCharExist(PLAYER_PED)
end

-- =====================================================================
--  Max Velo (o /ss)
-- =====================================================================
local maxVelo = {}
local MOUSE_BRAKE, MOUSE_ACCEL = 0x05, 0x06
local DISPLAY_SPEED_FACTOR = 2.8 * 127 / 120
local nextTick, enabled, speedLimit = 0, false, nil

function maxVelo.isEnabled() return enabled end
function maxVelo.enable(limit)
    enabled, speedLimit = true, tonumber(limit)
    return enabled
end
function maxVelo.disable()
    enabled, speedLimit, nextTick = false, nil, 0
    return enabled
end
function maxVelo.toggle()
    if enabled then return maxVelo.disable() end
    return maxVelo.enable()
end
function maxVelo.resolveSpeed(currentSpeed, accelerating, braking)
    if braking then return 0.0 end
    local speed = tonumber(currentSpeed) or 0.0
    local gameLimit = speedLimit and speedLimit / DISPLAY_SPEED_FACTOR or nil
    if gameLimit and speed >= gameLimit then return gameLimit end
    if not accelerating then return nil end
    local target = speed * 1.5 + 4.0
    return gameLimit and math.min(target, gameLimit) or target
end
function maxVelo.tick()
    if not enabled then return end
    local now = getGameTimer()
    if now < nextTick then return end
    nextTick = now + 100
    if not isCharInAnyCar(PLAYER_PED) then return end
    local vehicle = storeCarCharIsInNoSave(PLAYER_PED)
    if not vehicle or vehicle == 0 or not doesVehicleExist(vehicle) then return end
    local braking = teclaManual(MOUSE_BRAKE)
    local targetSpeed = maxVelo.resolveSpeed(getCarSpeed(vehicle),
        teclaManual(MOUSE_ACCEL), braking)
    if targetSpeed == nil then return end
    setCarForwardSpeed(vehicle, targetSpeed)
    if braking then setCarHeading(vehicle, getCarHeading(vehicle)) end
end

-- =====================================================================
--  Trava de carreta (ativa junto com o /ss)
--  Mantem somente a carreta que o proprio jogo confirmou como conectada
--  ao caminhao atual. O opcode local nao envia nem altera pacotes SA-MP.
-- =====================================================================
local travaCarreta = {
    cab = nil, trailer = nil, nextScan = 0, nextCheck = 0,
    status = 'Aguardando caminhao com carreta'
}
function travaCarreta.reset(status)
    travaCarreta.cab = nil
    travaCarreta.trailer = nil
    travaCarreta.nextScan = 0
    travaCarreta.nextCheck = 0
    travaCarreta.status = status or 'Aguardando caminhao com carreta'
end
function travaCarreta.capture(cab, now)
    if now < travaCarreta.nextScan then return false end
    travaCarreta.nextScan = now + 500
    if type(getAllVehicles) ~= 'function' or type(isTrailerAttachedToCab) ~= 'function' then
        travaCarreta.status = 'API de carreta indisponivel'
        return false
    end
    local ok, vehicles = pcall(getAllVehicles)
    if not ok or type(vehicles) ~= 'table' then return false end
    for _, trailer in ipairs(vehicles) do
        if trailer ~= cab and doesVehicleExist(trailer) then
            local checked, attached = pcall(isTrailerAttachedToCab, cab, trailer)
            if checked and attached then
                travaCarreta.trailer = trailer
                travaCarreta.status = 'Carreta protegida'
                return true
            end
        end
    end

    travaCarreta.status = 'Aguardando engate da carreta'
    return false
end
function travaCarreta.tick()
    if not maxVelo.isEnabled() then
        if travaCarreta.cab or travaCarreta.trailer then
            travaCarreta.reset('Ative o /ss para proteger a carreta')
        else
            travaCarreta.status = 'Ative o /ss para proteger a carreta'
        end
        return
    end
    if not jogadorDisponivel() or not isCharInAnyCar(PLAYER_PED) then
        if travaCarreta.cab or travaCarreta.trailer then
            travaCarreta.reset()
        end
        return
    end

    local cab = storeCarCharIsInNoSave(PLAYER_PED)
    if not cab or cab == 0 or not doesVehicleExist(cab) then
        travaCarreta.reset(); return
    end
    if type(getDriverOfCar) == 'function' then
        local okDriver, driver = pcall(getDriverOfCar, cab)
        if not okDriver or driver ~= PLAYER_PED then
            travaCarreta.reset('Disponivel somente para o motorista'); return
        end
    end
    if travaCarreta.cab ~= cab then
        travaCarreta.reset()
        travaCarreta.cab = cab
    end

    local now = getGameTimer()
    local trailer = travaCarreta.trailer
    if not trailer then
        travaCarreta.capture(cab, now); return
    end
    if not doesVehicleExist(trailer) then
        travaCarreta.reset('Carreta saiu de alcance'); return
    end
    if now < travaCarreta.nextCheck then return end
    travaCarreta.nextCheck = now + 25

    local okAttached, attached = pcall(isTrailerAttachedToCab, cab, trailer)
    if type(attachTrailerToCab) ~= 'function' then
        travaCarreta.status = 'API de reengate indisponivel'; return
    end

    local okCab, cx, cy, cz = pcall(getCarCoordinates, cab)
    local okTrailer, tx, ty, tz = pcall(getCarCoordinates, trailer)
    if not okCab or not okTrailer
        or getDistanceBetweenCoords3d(cx, cy, cz, tx, ty, tz) > 35.0 then
        travaCarreta.reset('Carreta distante; protecao liberada'); return
    end
    if okAttached and attached then
        travaCarreta.status = 'Engate protegido'
        return
    end
    local okAttach = pcall(attachTrailerToCab, trailer, cab)
    if okAttach then
        travaCarreta.status = okAttached and attached
            and 'Engate reforcado' or 'Reengate imediato aplicado'
    else
        travaCarreta.status = 'Falha temporaria ao reforcar engate'
    end
end

-- =====================================================================
--  Desvirar sozinho (com o /ss ligado): capotado e quase parado por 1s.
-- =====================================================================
local unflip = { nextCheck = 0, vehicle = nil, upsideSince = nil }
function unflip.reset()
    unflip.vehicle = nil
    unflip.upsideSince = nil
end
function unflip.tick()
    local now = getGameTimer()
    if now < unflip.nextCheck then return end
    unflip.nextCheck = now + 100

    if not maxVelo.isEnabled() then
        unflip.reset(); return
    end
    if not jogadorDisponivel() or not isCharInAnyCar(PLAYER_PED)
        or isCharInFlyingVehicle(PLAYER_PED) then
        unflip.reset(); return
    end
    local vehicle = storeCarCharIsInNoSave(PLAYER_PED)
    if not vehicle or vehicle == 0 or not doesVehicleExist(vehicle) then
        unflip.reset(); return
    end
    if not isCarUpsidedown(vehicle) then
        unflip.reset(); return
    end
    if unflip.vehicle ~= vehicle then
        unflip.vehicle = vehicle
        unflip.upsideSince = now
        return
    end
    if not unflip.upsideSince then
        unflip.upsideSince = now
        return
    end
    if now - unflip.upsideSince >= 1000 and getCarSpeed(vehicle) < 6.0 then
        setCarRoll(vehicle, 0.0)
        unflip.reset()
    end
end

function main()
    while not isSampAvailable() do
        wait(200)
    end
    sampRegisterChatCommand('ss', function(argumento)
        local texto = tostring(argumento or ''):gsub('^%s+', ''):gsub('%s+$', '')
        if texto ~= '' then
            local limite = tonumber((texto:gsub(',', '.')))
            if not limite or limite <= 0 or limite >= math.huge then
                notify('Use /ss [limite positivo]')
                return
            end
            maxVelo.enable(limite)
            notify(string.format('Max Velo ON | Limite: %g', limite))
            return
        end
        local ligado = maxVelo.toggle()
        if not ligado then travaCarreta.reset() end
        notify(ligado and 'Max Velo ON | Sem limite' or 'Max Velo OFF')
    end)
    while true do
        wait(0)
        maxVelo.tick()
        travaCarreta.tick()
        unflip.tick()
    end
end
