script_name("SA Mobile Tools")
script_author("SA Mobile")
script_version("2.0.2")
script_description("Hit markers, custom combat sounds, weather and time, field of view, chat tools and reconnect.")

-- Official SA Mobile companion script. It never hooks game functions: crosshair position,
-- aspect ratio, sensitivity and draw distance live in the game's own Settings instead.

local hasImgui, imgui = pcall(require, "mimgui")
local hasEvents, sampev = pcall(require, "samp.events")
local hasIcons, icons = pcall(require, "fAwesome6_solid")
local ffi = require("ffi")

local VERSION = "2.0.2"
local PREFIX = "{C2222A}[SA Mobile]{FFFFFF} "
local MUTED = "{A8A0A2}"
local VALUE = "{FF6B70}"

local root = getWorkingDirectory() .. "/samobile"
local configPath = root .. "/tools.json"
local soundRoots = { root .. "/genrl", getWorkingDirectory() .. "/gamefixer/genrl" }

local WIDGET_ZOOM_IN, WIDGET_ZOOM_OUT, WIDGET_RADAR = 0x32, 0x33, 0xA1

-- Settings --------------------------------------------------------------------------------------

local defaults = {
    hitMarker = true,
    hitMarkerColor = { 1.0, 1.0, 1.0, 1.0 },
    damageNumbers = true,
    damageColor = { 1.0, 0.82, 0.25, 1.0 },
    sounds = false,
    ownShots = true,
    enemyShots = true,
    hitSound = true,
    painSound = true,
    weaponVolume = 0.5,
    hitVolume = 0.6,
    painVolume = 0.6,
    soundChoice = {},
    weather = -1,
    hour = -1,
    minute = 0,
    fov = 70,
    accent = 1,
    menuScale = 1.0,
    menuOpacity = 1.0,
    radarSwipe = true,
    commands = {
        menu = "/samtools",
        weather = "/sw",
        time = "/st",
        resetWeather = "/rw",
        resetTime = "/rt",
        clearChat = "/cc",
        toggleChat = "/tc",
        reconnect = "/rec",
        sounds = "/ugenrl",
        pistol = "/u9ms",
        deagle = "/uds",
        shotgun = "/uss",
        edc = "/uedc",
        smg = "/usmg",
        mp5 = "/umps",
        ak47 = "/uaks",
        m4 = "/ums",
        rifle = "/urs",
        sniper = "/usps",
        hit = "/uhits",
        pain = "/upns",
    },
}

local function copyTable(source)
    local result = {}
    for key, value in pairs(source) do
        result[key] = type(value) == "table" and copyTable(value) or value
    end
    return result
end

local function merge(base, saved)
    for key, value in pairs(saved) do
        if type(base[key]) == "table" and type(value) == "table" then
            if #base[key] > 0 then
                if #value == #base[key] then base[key] = value end
            else
                merge(base[key], value)
            end
        elseif base[key] == nil and type(value) == "string" then
            base[key] = value -- soundChoice entries
        elseif base[key] ~= nil and type(value) == type(base[key]) then
            base[key] = value
        end
    end
end

local function loadSettings()
    local settings = copyTable(defaults)
    local file = io.open(configPath, "r")
    if not file then return settings end
    local ok, saved = pcall(decodeJson, file:read("*a"))
    file:close()
    if ok and type(saved) == "table" then merge(settings, saved) end
    return settings
end

local settings = loadSettings()

local function saveSettings()
    if not doesDirectoryExist(root) then createDirectory(root) end
    local file = io.open(configPath, "w")
    if not file then return end
    file:write(encodeJson(settings))
    file:close()
end

local function message(text)
    if isSampAvailable() then sampAddChatMessage(PREFIX .. text, -1) end
end

-- Sounds ----------------------------------------------------------------------------------------
-- Each group is a folder of mp3/wav files in monetloader/samobile/genrl/<folder>.
-- Packs made for the gamefixer/genrl layout are picked up too.

local soundGroups = {
    { key = "pistol", label = "9mm pistol", folder = "9mm" },
    { key = "deagle", label = "Desert Eagle", folder = "Deagle" },
    { key = "shotgun", label = "Shotgun", folder = "Shotgun" },
    { key = "edc", label = "Combat shotgun", folder = "Edc" },
    { key = "smg", label = "Uzi / Tec-9", folder = "Smg" },
    { key = "mp5", label = "MP5", folder = "MP5" },
    { key = "ak47", label = "AK-47", folder = "AK-47" },
    { key = "m4", label = "M4", folder = "M4" },
    { key = "rifle", label = "Rifle", folder = "Rifle" },
    { key = "sniper", label = "Sniper", folder = "Sniper" },
    { key = "hit", label = "Hit", folder = "Hits" },
    { key = "pain", label = "Pain", folder = "Pain" },
}
local groupByKey = {}
for _, group in ipairs(soundGroups) do
    group.files = {}
    groupByKey[group.key] = group
end

local weaponGroup = {
    [22] = "pistol", [23] = "pistol", [24] = "deagle",
    [25] = "shotgun", [26] = "shotgun", [27] = "edc",
    [28] = "smg", [32] = "smg", [29] = "mp5",
    [30] = "ak47", [31] = "m4", [33] = "rifle", [34] = "sniper",
}

local soundCount = 0

local function listSoundFiles(directory)
    local files = {}
    if not doesDirectoryExist(directory) then return files end
    local ok, listing = pcall(io.popen, 'ls "' .. directory .. '"')
    if not ok or not listing then return files end
    for name in listing:lines() do
        local lower = name:lower()
        if lower:match("%.mp3$") or lower:match("%.wav$") or lower:match("%.ogg$") then
            files[#files + 1] = { name = name, path = directory .. "/" .. name }
        end
    end
    listing:close()
    table.sort(files, function(a, b) return a.name:lower() < b.name:lower() end)
    return files
end

local function scanSounds()
    local total = 0
    for _, group in ipairs(soundGroups) do
        group.files = {}
        local seen = {}
        for _, soundRoot in ipairs(soundRoots) do
            for _, file in ipairs(listSoundFiles(soundRoot .. "/" .. group.folder)) do
                if not seen[file.name] then
                    seen[file.name] = true
                    group.files[#group.files + 1] = file
                end
            end
        end
        total = total + #group.files
    end
    soundCount = total
    return total
end

local function chosenFile(key)
    local group = groupByKey[key]
    if not group or #group.files == 0 then return nil, 0 end
    local wanted = settings.soundChoice[key]
    for index, file in ipairs(group.files) do
        if file.name == wanted then return file, index end
    end
    return group.files[1], 1
end

local playing = {}

local function playSound(path, volume)
    if not path or volume <= 0 then return end
    local stream = loadAudioStream(path)
    if not stream then return end
    setAudioStreamVolume(stream, math.min(volume, 1))
    setAudioStreamState(stream, 1)
    playing[#playing + 1] = { stream = stream, started = os.clock() }
end

local function playGroup(key, volume)
    local file = chosenFile(key)
    if file then playSound(file.path, volume) end
end

-- Streams are released once they stop, so rapid fire does not leak memory.
local function releaseFinishedSounds()
    local now = os.clock()
    for index = #playing, 1, -1 do
        local sound = playing[index]
        local age = now - sound.started
        if (age > 0.3 and getAudioStreamState(sound.stream) ~= 1) or age > 15 then
            releaseAudioStream(sound.stream)
            table.remove(playing, index)
        end
    end
end

local function groupVolume(key)
    if key == "hit" then return settings.hitVolume end
    if key == "pain" then return settings.painVolume end
    return settings.weaponVolume
end

local function chooseSound(key, index)
    local group = groupByKey[key]
    local file = group and group.files[index]
    if not file then return false end
    settings.soundChoice[key] = file.name
    saveSettings()
    playSound(file.path, groupVolume(key))
    return true
end

local function distanceVolume(distance)
    if distance <= 8 then return 0.7 end
    if distance >= 60 then return 0 end
    return 0.7 * (1 - (distance - 8) / 52)
end

-- Hit markers and damage numbers ----------------------------------------------------------------

local MARKER_SECONDS = 0.6
local DAMAGE_SECONDS = 1.4
local hits = {}
local lastShot = nil

local function addHit(playerId, damage)
    local x, y, z
    if lastShot and os.clock() - lastShot.time < 1 then
        x, y, z = lastShot.x, lastShot.y, lastShot.z
    else
        local found, ped = sampGetCharHandleBySampPlayerId(playerId)
        if not found or not doesCharExist(ped) then return end
        x, y, z = getCharCoordinates(ped)
        z = z + 0.4
    end
    hits[#hits + 1] = { x = x, y = y, z = z, damage = math.ceil(damage) }
end

-- Weather, time and chat ------------------------------------------------------------------------

local server = { weather = nil, hour = nil, minute = 0 }
local chatHidden = false

local function applyWorld()
    if settings.weather >= 0 then forceWeatherNow(settings.weather) end
    if settings.hour >= 0 then setTimeOfDay(settings.hour, settings.minute) end
end

local function resetWeather()
    settings.weather = -1
    saveSettings()
    if server.weather then forceWeatherNow(server.weather) end
end

local function resetTime()
    settings.hour = -1
    saveSettings()
    if server.hour then setTimeOfDay(server.hour, server.minute) end
end

local function clearChat()
    for _ = 1, 20 do sampAddChatMessage(" ", -1) end
end

local function toggleChat()
    chatHidden = not chatHidden
    message("Server messages " .. VALUE .. (chatHidden and "hidden" or "shown") .. "{FFFFFF}.")
end

-- Reconnect: tell the server we left, then make the client think the connection dropped
-- so it reconnects by itself.
local function reconnect(delaySeconds)
    lua_thread.create(function()
        local remaining = 500 + math.max(0, math.floor(tonumber(delaySeconds) or 0)) * 1000
        local notified = false
        while remaining > 0 do
            if remaining <= 500 and not notified then
                local bitStream = raknetNewBitStream()
                raknetBitStreamWriteInt8(bitStream, 32) -- PACKET_DISCONNECTION_NOTIFICATION
                raknetSendBitStreamEx(bitStream, 0, 8, 0) -- SYSTEM_PRIORITY, RELIABLE
                raknetDeleteBitStream(bitStream)
                notified = true
            end
            printStringNow(string.format("Reconnecting in ~r~%.1fs", remaining / 1000), 100)
            wait(100)
            remaining = remaining - 100
        end
        local bitStream = raknetNewBitStream()
        raknetEmulPacketReceiveBitStream(33, bitStream) -- PACKET_CONNECTION_LOST
        raknetDeleteBitStream(bitStream)
    end)
end

-- Server events ---------------------------------------------------------------------------------

if hasEvents then
    function sampev.onSendBulletSync(data)
        if data.target then
            lastShot = { x = data.target.x, y = data.target.y, z = data.target.z, time = os.clock() }
        end
        if settings.sounds and settings.ownShots and weaponGroup[data.weaponId] then
            playGroup(weaponGroup[data.weaponId], settings.weaponVolume)
        end
    end

    function sampev.onBulletSync(playerId, data)
        if not (settings.sounds and settings.enemyShots and weaponGroup[data.weaponId]) then return end
        local found, ped = sampGetCharHandleBySampPlayerId(playerId)
        if not found or not doesCharExist(ped) then return end
        local px, py, pz = getCharCoordinates(PLAYER_PED)
        local ex, ey, ez = getCharCoordinates(ped)
        local volume = settings.weaponVolume * distanceVolume(getDistanceBetweenCoords3d(px, py, pz, ex, ey, ez))
        playGroup(weaponGroup[data.weaponId], volume)
    end

    function sampev.onSendGiveDamage(playerId, damage, weapon)
        if weapon >= 22 and weapon <= 34 and (settings.hitMarker or settings.damageNumbers) then
            addHit(playerId, damage)
        end
        lastShot = nil
        if settings.sounds and settings.hitSound then playGroup("hit", settings.hitVolume) end
    end

    function sampev.onSendTakeDamage()
        if settings.sounds and settings.painSound then playGroup("pain", settings.painVolume) end
    end

    function sampev.onSetWeather(weather)
        server.weather = weather
        if settings.weather >= 0 then return false end
    end

    function sampev.onSetPlayerTime(hour, minute)
        server.hour, server.minute = hour, minute
        if settings.hour >= 0 then return false end
    end

    function sampev.onSetWorldTime(hour)
        server.hour, server.minute = hour, 0
        if settings.hour >= 0 then return false end
    end

    function sampev.onServerMessage()
        if chatHidden then return false end
    end
end

-- Camera ----------------------------------------------------------------------------------------

local zoomOffset = 0
local fovApplied = false

local function applyFov()
    if settings.fov <= 70 then
        if fovApplied then
            cameraSetLerpFov(70, 70, 1000, true)
            fovApplied = false
        end
        zoomOffset = 0
        return
    end
    -- Keep the sniper scope's zoom buttons working on top of the wider view.
    local scoped = getCurrentCharWeapon(PLAYER_PED) == 34 and isCharPlayingAnim(PLAYER_PED, "gun_stand")
    if scoped and isWidgetPressed(WIDGET_ZOOM_IN) then
        zoomOffset = math.min(zoomOffset + 6, settings.fov - 10)
    elseif scoped and isWidgetPressed(WIDGET_ZOOM_OUT) then
        zoomOffset = math.max(zoomOffset - 4.5, 0)
    elseif not scoped then
        zoomOffset = math.max(zoomOffset - zoomOffset / 10, 0)
    end
    local fov = settings.fov - zoomOffset
    cameraSetLerpFov(fov, fov, 1000, true)
    fovApplied = true
end

-- Commands --------------------------------------------------------------------------------------

local toggleMenu = function() end
local registered = {}

local function soundCommand(key)
    return function(argument)
        local group = groupByKey[key]
        local _, current = chosenFile(key)
        local index = tonumber((argument or ""):match("%d+"))
        if #group.files == 0 then
            message("No " .. group.label .. " sounds. Add mp3 files to " .. MUTED .. "samobile/genrl/" .. group.folder .. "{FFFFFF}.")
        elseif not index or not chooseSound(key, index) then
            message("Use " .. VALUE .. settings.commands[key] .. " [1-" .. #group.files .. "]{FFFFFF}. Current: " .. VALUE .. current)
        else
            message(group.label .. " sound set to " .. VALUE .. index .. " {FFFFFF}(" .. group.files[index].name .. ").")
        end
    end
end

local commandList = {
    { key = "menu", label = "Open this menu", run = function() toggleMenu() end },
    { key = "weather", label = "Set weather [0-45]", run = function(argument)
        local weather = tonumber(argument)
        if not weather or weather < 0 or weather > 45 then
            message("Use " .. VALUE .. settings.commands.weather .. " [0-45]{FFFFFF}. Current: " .. VALUE .. (settings.weather >= 0 and settings.weather or "server"))
            return
        end
        settings.weather = math.floor(weather)
        saveSettings()
        forceWeatherNow(settings.weather)
        message("Weather locked to " .. VALUE .. settings.weather .. "{FFFFFF}.")
    end },
    { key = "time", label = "Set time [hour] [minute]", run = function(argument)
        local hour, minute = (argument or ""):match("^%s*(%d+)%s*[:%s]?%s*(%d*)")
        hour, minute = tonumber(hour), tonumber(minute) or 0
        if not hour or hour > 23 or minute > 59 then
            local current = settings.hour >= 0 and string.format("%02d:%02d", settings.hour, settings.minute) or "server"
            message("Use " .. VALUE .. settings.commands.time .. " [0-23] [0-59]{FFFFFF}. Current: " .. VALUE .. current)
            return
        end
        settings.hour, settings.minute = hour, minute
        saveSettings()
        setTimeOfDay(hour, minute)
        message(string.format("Time locked to " .. VALUE .. "%02d:%02d{FFFFFF}.", hour, minute))
    end },
    { key = "resetWeather", label = "Use the server's weather", run = function() resetWeather(); message("Weather follows the server again.") end },
    { key = "resetTime", label = "Use the server's time", run = function() resetTime(); message("Time follows the server again.") end },
    { key = "clearChat", label = "Clear chat", run = clearChat },
    { key = "toggleChat", label = "Hide or show server messages", run = toggleChat },
    { key = "reconnect", label = "Reconnect [seconds]", run = reconnect },
    { key = "sounds", label = "Turn combat sounds on or off", run = function()
        settings.sounds = not settings.sounds
        saveSettings()
        message("Combat sounds " .. VALUE .. (settings.sounds and "on" or "off") .. "{FFFFFF}.")
    end },
}
for _, group in ipairs(soundGroups) do
    commandList[#commandList + 1] = { key = group.key, label = group.label .. " sound [number]", run = soundCommand(group.key) }
end

local function validCommand(command)
    return type(command) == "string" and command:match("^/[%w_%-]+$") ~= nil
end

local function registerCommands()
    for _, name in ipairs(registered) do sampUnregisterChatCommand(name) end
    registered = {}
    for _, entry in ipairs(commandList) do
        local command = settings.commands[entry.key]
        if validCommand(command) then
            local name = command:sub(2)
            sampRegisterChatCommand(name, entry.run)
            registered[#registered + 1] = name
        end
    end
end

-- Interface -------------------------------------------------------------------------------------

local accents = {
    { name = "Red", color = { 0.76, 0.13, 0.16 } },
    { name = "Blue", color = { 0.20, 0.47, 0.95 } },
    { name = "Green", color = { 0.16, 0.66, 0.42 } },
    { name = "Purple", color = { 0.56, 0.33, 0.93 } },
    { name = "Orange", color = { 0.93, 0.48, 0.12 } },
    { name = "Cyan", color = { 0.10, 0.68, 0.78 } },
}

if hasImgui then
    -- SA Mobile logo (98x112 PNG), embedded so the script stays one file.
    local LOGO_PNG = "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"
    local logoBytes, logoTexture = nil, nil

    local function decodeBase64(data)
        local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        local lookup = {}
        for index = 1, #alphabet do lookup[alphabet:byte(index)] = index - 1 end
        local output, bits, count = {}, 0, 0
        for index = 1, #data do
            local value = lookup[data:byte(index)]
            if value then
                bits = bits * 64 + value
                count = count + 6
                if count >= 8 then
                    count = count - 8
                    local divisor = 2 ^ count
                    output[#output + 1] = string.char(math.floor(bits / divisor) % 256)
                    bits = bits % divisor
                end
            end
        end
        return table.concat(output)
    end

    local menuOpen = imgui.new.bool(false)
    local scrollDrag = nil
    local page = 1
    local toggleAnimation = {}
    local commandBuffers = {}
    local floatValue = imgui.new.float(0)
    local intValue = imgui.new.int(0)
    local colorValue = imgui.new.float[4](0, 0, 0, 0)

    local function icon(name)
        if not hasIcons then return "" end
        local glyph = icons[name]
        return glyph and (glyph .. "  ") or ""
    end

    local function screenScale()
        local _, height = getScreenResolution()
        return math.max(1, height / 720) * settings.menuScale
    end

    local function accent(alpha)
        local color = (accents[settings.accent] or accents[1]).color
        return imgui.ImVec4(color[1], color[2], color[3], alpha or 1)
    end

    local function u32(vec) return imgui.GetColorU32Vec4(vec) end

    local function applyTheme()
        local colors = imgui.GetStyle().Colors
        local vec = imgui.ImVec4
        colors[imgui.Col.WindowBg] = vec(0.075, 0.065, 0.07, 0.97)
        colors[imgui.Col.ChildBg] = vec(0, 0, 0, 0)
        colors[imgui.Col.PopupBg] = vec(0.1, 0.09, 0.095, 0.98)
        colors[imgui.Col.Border] = vec(1, 1, 1, 0.07)
        colors[imgui.Col.Separator] = vec(1, 1, 1, 0.06)
        colors[imgui.Col.FrameBg] = vec(1, 1, 1, 0.06)
        colors[imgui.Col.FrameBgHovered] = vec(1, 1, 1, 0.09)
        colors[imgui.Col.FrameBgActive] = vec(1, 1, 1, 0.12)
        colors[imgui.Col.SliderGrab] = accent(1)
        colors[imgui.Col.SliderGrabActive] = accent(0.8)
        colors[imgui.Col.CheckMark] = accent(1)
        colors[imgui.Col.Button] = vec(1, 1, 1, 0.07)
        colors[imgui.Col.ButtonHovered] = vec(1, 1, 1, 0.11)
        colors[imgui.Col.ButtonActive] = vec(1, 1, 1, 0.15)
        colors[imgui.Col.Header] = accent(0.22)
        colors[imgui.Col.HeaderHovered] = accent(0.3)
        colors[imgui.Col.HeaderActive] = accent(0.4)
        colors[imgui.Col.ScrollbarBg] = vec(0, 0, 0, 0)
        colors[imgui.Col.ScrollbarGrab] = vec(1, 1, 1, 0.12)
        colors[imgui.Col.ScrollbarGrabHovered] = vec(1, 1, 1, 0.18)
        colors[imgui.Col.ScrollbarGrabActive] = vec(1, 1, 1, 0.24)
        colors[imgui.Col.Text] = vec(0.95, 0.94, 0.94, 1)
        colors[imgui.Col.TextDisabled] = vec(0.6, 0.57, 0.58, 1)
        colors[imgui.Col.TextSelectedBg] = accent(0.35)
    end

    imgui.OnInitialize(function()
        imgui.GetIO().IniFilename = nil
        if hasIcons and icons.Init then pcall(icons.Init, 14) end
        logoBytes = decodeBase64(LOGO_PNG)
        local loaded, texture = pcall(imgui.CreateTextureFromFileInMemory, logoBytes, #logoBytes)
        if loaded then logoTexture = texture end
        local style = imgui.GetStyle()
        style.WindowRounding = 18
        style.ChildRounding = 12
        style.FrameRounding = 10
        style.PopupRounding = 12
        style.GrabRounding = 10
        style.ScrollbarRounding = 10
        style.WindowBorderSize = 1
        style.FrameBorderSize = 0
        style.WindowPadding = imgui.ImVec2(0, 0)
        style.FramePadding = imgui.ImVec2(12, 9)
        style.ItemSpacing = imgui.ImVec2(10, 10)
        style.ItemInnerSpacing = imgui.ImVec2(8, 6)
        style.ScrollbarSize = 10
        style.GrabMinSize = 22
        applyTheme()
    end)

    -- Widgets -------------------------------------------------------------------------------

    local function hint(text)
        imgui.PushTextWrapPos(0)
        imgui.TextDisabled(text)
        imgui.PopTextWrapPos()
    end

    local function section(title)
        imgui.Dummy(imgui.ImVec2(0, 6))
        imgui.TextColored(accent(1), title)
    end

    local function divider()
        local drawList = imgui.GetWindowDrawList()
        local position = imgui.GetCursorScreenPos()
        local width = imgui.GetContentRegionAvail().x
        drawList:AddLine(position, imgui.ImVec2(position.x + width, position.y), u32(imgui.ImVec4(1, 1, 1, 0.06)), 1)
        imgui.Dummy(imgui.ImVec2(0, 2))
    end

    -- An animated on/off switch; returns true when it was tapped.
    local function switch(id, value)
        local scale = screenScale()
        local width, height = 46 * scale, 26 * scale
        local position = imgui.GetCursorScreenPos()
        local clicked = imgui.InvisibleButton(id, imgui.ImVec2(width, height))
        local target = value and 1 or 0
        local t = toggleAnimation[id] or target
        t = t + (target - t) * math.min(1, imgui.GetIO().DeltaTime * 14)
        toggleAnimation[id] = t
        local off, on = imgui.ImVec4(1, 1, 1, 0.14), accent(1)
        local track = imgui.ImVec4(off.x + (on.x - off.x) * t, off.y + (on.y - off.y) * t, off.z + (on.z - off.z) * t, off.w + (on.w - off.w) * t)
        local drawList = imgui.GetWindowDrawList()
        drawList:AddRectFilled(position, imgui.ImVec2(position.x + width, position.y + height), u32(track), height / 2)
        local x = position.x + height / 2 + (width - height) * t
        drawList:AddCircleFilled(imgui.ImVec2(x, position.y + height / 2), height / 2 - 3 * scale, u32(imgui.ImVec4(1, 1, 1, 1)), 24)
        return clicked
    end

    -- A labelled row with its control on the right and a hairline below.
    local function row(label, description, controlWidth, control)
        local startX = imgui.GetCursorPosX()
        local startY = imgui.GetCursorPosY()
        local available = imgui.GetContentRegionAvail().x
        imgui.BeginGroup()
        imgui.PushTextWrapPos(startX + available - controlWidth - 16 * screenScale())
        imgui.Text(label)
        if description and description ~= "" then imgui.TextDisabled(description) end
        imgui.PopTextWrapPos()
        imgui.EndGroup()
        local textHeight = imgui.GetItemRectSize().y
        imgui.SameLine(startX + available - controlWidth)
        local controlHeight = imgui.GetFrameHeight()
        imgui.SetCursorPosY(startY + math.max(0, (textHeight - controlHeight) / 2))
        control()
        imgui.SetCursorPosY(math.max(imgui.GetCursorPosY(), startY + textHeight + imgui.GetStyle().ItemSpacing.y))
        divider()
    end

    local function switchRow(label, description, key)
        row(label, description, 46 * screenScale(), function()
            if switch("##" .. key, settings[key]) then
                settings[key] = not settings[key]
                saveSettings()
            end
        end)
    end

    local function sliderRow(label, key, minimum, maximum, format, isInteger)
        imgui.Text(label)
        imgui.PushItemWidth(-1)
        if isInteger then
            intValue[0] = settings[key]
            if imgui.SliderInt("##" .. key, intValue, minimum, maximum, format) then settings[key] = intValue[0] end
        else
            floatValue[0] = settings[key]
            if imgui.SliderFloat("##" .. key, floatValue, minimum, maximum, format) then settings[key] = floatValue[0] end
        end
        imgui.PopItemWidth()
        if imgui.IsItemDeactivatedAfterEdit() then saveSettings() end
        divider()
    end

    local function colorRow(label, key)
        row(label, nil, imgui.GetFrameHeight(), function()
            local color = settings[key]
            colorValue[0], colorValue[1], colorValue[2], colorValue[3] = color[1], color[2], color[3], color[4]
            if imgui.ColorEdit4("##" .. key, colorValue, imgui.ColorEditFlags.NoInputs + imgui.ColorEditFlags.NoLabel) then
                settings[key] = { colorValue[0], colorValue[1], colorValue[2], colorValue[3] }
            end
            if imgui.IsItemDeactivatedAfterEdit() then saveSettings() end
        end)
    end

    local function primaryButton(label, width)
        imgui.PushStyleColor(imgui.Col.Button, accent(1))
        imgui.PushStyleColor(imgui.Col.ButtonHovered, accent(0.88))
        imgui.PushStyleColor(imgui.Col.ButtonActive, accent(0.75))
        local clicked = imgui.Button(label, imgui.ImVec2(width or 0, 0))
        imgui.PopStyleColor(3)
        return clicked
    end

    -- Pages ---------------------------------------------------------------------------------

    local function combatPage()
        section("Hit marker")
        switchRow("Show hit marker", "A cross where your bullet hit a player.", "hitMarker")
        if settings.hitMarker then colorRow("Marker colour", "hitMarkerColor") end
        section("Damage numbers")
        switchRow("Show damage numbers", "The damage you dealt rises from the hit.", "damageNumbers")
        if settings.damageNumbers then colorRow("Number colour", "damageColor") end
    end

    local function soundPicker(group)
        local file, index = chosenFile(group.key)
        local preview = file and string.format("%d. %s", index, file.name) or "No files"
        local width = math.min(260 * screenScale(), imgui.GetContentRegionAvail().x * 0.55)
        row(group.label, settings.commands[group.key], width, function()
            imgui.PushItemWidth(width)
            if imgui.BeginCombo("##sound_" .. group.key, preview) then
                for fileIndex, entry in ipairs(group.files) do
                    if imgui.Selectable(string.format("%d. %s", fileIndex, entry.name), fileIndex == index) then
                        chooseSound(group.key, fileIndex)
                    end
                end
                imgui.EndCombo()
            end
            imgui.PopItemWidth()
        end)
    end

    local function soundsPage()
        section("Combat sounds")
        switchRow("Custom combat sounds", "Replaces gun, hit and pain sounds with your own mp3 files.", "sounds")
        if not settings.sounds then
            hint("Put sound packs in monetloader/samobile/genrl, one folder per weapon: 9mm, Deagle, Shotgun, Edc, Smg, MP5, AK-47, M4, Rifle, Sniper, Hits and Pain. Packs in gamefixer/genrl work too.")
            return
        end
        switchRow("Your shots", nil, "ownShots")
        switchRow("Other players' shots", "Quieter the further away they are.", "enemyShots")
        switchRow("Hit sound", "Plays when you damage someone.", "hitSound")
        switchRow("Pain sound", "Plays when you take damage.", "painSound")
        section("Volume")
        sliderRow("Weapons", "weaponVolume", 0, 1, "%.2f")
        sliderRow("Hit", "hitVolume", 0, 1, "%.2f")
        sliderRow("Pain", "painVolume", 0, 1, "%.2f")
        section("Sound choice")
        if soundCount == 0 then
            hint("No sound files found yet. Add mp3 files to monetloader/samobile/genrl/<weapon> and tap Rescan.")
        else
            hint("Picking a sound plays it so you can hear it.")
            for _, group in ipairs(soundGroups) do soundPicker(group) end
        end
        if imgui.Button(icon("ROTATE_RIGHT") .. "Rescan sound folders") then scanSounds() end
    end

    local function worldPage()
        section("Weather")
        local customWeather = settings.weather >= 0
        row("Custom weather", "Only you see it. The server cannot change it while this is on.", 46 * screenScale(), function()
            if switch("##weather", customWeather) then
                if customWeather then resetWeather() else settings.weather = server.weather or 1; saveSettings() end
            end
        end)
        if settings.weather >= 0 then sliderRow("Weather", "weather", 0, 45, "%d", true) end
        section("Time")
        local customTime = settings.hour >= 0
        row("Custom time", "Lock the clock to a time of your choice.", 46 * screenScale(), function()
            if switch("##time", customTime) then
                if customTime then resetTime() else settings.hour = server.hour or 12; saveSettings() end
            end
        end)
        if settings.hour >= 0 then
            sliderRow("Hour", "hour", 0, 23, "%02d:00", true)
            sliderRow("Minute", "minute", 0, 59, "%02d", true)
        end
    end

    local function cameraPage()
        section("Field of view")
        sliderRow("Field of view", "fov", 70, 120, settings.fov <= 70 and "Default" or "%.0f")
        hint("70 is the game's default. The sniper scope's zoom still works.")
        section("Also in the game's Settings")
        hint("Crosshair position, aspect ratio, aim sensitivity and draw distance are built into SA Mobile under Settings, so they are not repeated here.")
    end

    local function chatPage()
        section("Chat")
        row("Hide server messages", "Mutes the chat until you turn it back on. Resets when the script reloads.", 46 * screenScale(), function()
            if switch("##chatHidden", chatHidden) then toggleChat() end
        end)
        row("Clear chat", "Pushes old messages out of view.", 120 * screenScale(), function()
            if imgui.Button("Clear##chat", imgui.ImVec2(120 * screenScale(), 0)) then clearChat() end
        end)
        section("Connection")
        row("Reconnect", "Leave and rejoin this server.", 120 * screenScale(), function()
            if primaryButton("Reconnect", 120 * screenScale()) then
                menuOpen[0] = false
                reconnect(0)
            end
        end)
    end

    local function commandsPage()
        section("Chat commands")
        hint("Rename any command. It must start with / and have no spaces.")
        local width = math.min(200 * screenScale(), imgui.GetContentRegionAvail().x * 0.45)
        for _, entry in ipairs(commandList) do
            local buffer = commandBuffers[entry.key]
            if not buffer then
                buffer = imgui.new.char[48](settings.commands[entry.key] or "")
                commandBuffers[entry.key] = buffer
            end
            local valid = validCommand(ffi.string(buffer))
            row(entry.label, (not valid) and "Must start with / and have no spaces." or nil, width, function()
                imgui.PushItemWidth(width)
                if not valid then imgui.PushStyleColor(imgui.Col.FrameBg, imgui.ImVec4(0.8, 0.15, 0.18, 0.35)) end
                imgui.InputText("##cmd_" .. entry.key, buffer, ffi.sizeof(buffer))
                if not valid then imgui.PopStyleColor() end
                imgui.PopItemWidth()
                if imgui.IsItemDeactivatedAfterEdit() then
                    local value = ffi.string(buffer)
                    if validCommand(value) then
                        settings.commands[entry.key] = value
                        saveSettings()
                        registerCommands()
                    end
                end
            end)
        end
        if imgui.Button(icon("ROTATE_RIGHT") .. "Restore default commands") then
            settings.commands = copyTable(defaults.commands)
            commandBuffers = {}
            saveSettings()
            registerCommands()
        end
    end

    local function settingsPage()
        section("Look")
        imgui.Text("Accent colour")
        local size = 34 * screenScale()
        local drawList = imgui.GetWindowDrawList()
        for index, choice in ipairs(accents) do
            if index > 1 then imgui.SameLine() end
            local position = imgui.GetCursorScreenPos()
            if imgui.InvisibleButton("##accent" .. index, imgui.ImVec2(size, size)) then
                settings.accent = index
                saveSettings()
                applyTheme()
            end
            local center = imgui.ImVec2(position.x + size / 2, position.y + size / 2)
            local c = choice.color
            drawList:AddCircleFilled(center, size / 2 - 3, u32(imgui.ImVec4(c[1], c[2], c[3], 1)), 32)
            if settings.accent == index then
                drawList:AddCircle(center, size / 2, u32(imgui.ImVec4(1, 1, 1, 0.9)), 32, 2)
            end
        end
        divider()
        sliderRow("Menu size", "menuScale", 0.7, 1.4, "%.2f")
        sliderRow("Menu opacity", "menuOpacity", 0.4, 1, "%.2f")
        section("Opening the menu")
        switchRow("Swipe the radar to open", "Swipe right on the minimap to open or close this menu.", "radarSwipe")
        hint("You can also type " .. settings.commands.menu .. " in chat.")
        section("Script")
        if imgui.Button(icon("ROTATE_RIGHT") .. "Reload script") then thisScript():reload() end
        imgui.SameLine()
        if imgui.Button("Reset all settings") then
            settings = copyTable(defaults)
            commandBuffers = {}
            saveSettings()
            applyTheme()
            registerCommands()
        end
        imgui.Dummy(imgui.ImVec2(0, 4))
        imgui.TextDisabled("SA Mobile Tools " .. VERSION)
    end

    local pages = {
        { title = "Combat", subtitle = "Hit markers and damage numbers", icon = "CROSSHAIRS", draw = combatPage },
        { title = "Sounds", subtitle = "Your own gun, hit and pain sounds", icon = "VOLUME_HIGH", draw = soundsPage },
        { title = "World", subtitle = "Weather and time only you see", icon = "CLOUD_SUN", draw = worldPage },
        { title = "Camera", subtitle = "Field of view", icon = "CAMERA", draw = cameraPage },
        { title = "Chat", subtitle = "Chat and connection tools", icon = "COMMENTS", draw = chatPage },
        { title = "Commands", subtitle = "Rename chat commands", icon = "TERMINAL", draw = commandsPage },
        { title = "Settings", subtitle = "Look and behaviour of this menu", icon = "GEAR", draw = settingsPage },
    }

    local function navItem(index, entry, width)
        local scale = screenScale()
        local height = 42 * scale
        local position = imgui.GetCursorScreenPos()
        local clicked = imgui.InvisibleButton("##nav" .. index, imgui.ImVec2(width, height))
        local drawList = imgui.GetWindowDrawList()
        local selected = page == index
        if selected then
            drawList:AddRectFilled(position, imgui.ImVec2(position.x + width, position.y + height), u32(accent(0.18)), 10 * scale)
            drawList:AddRectFilled(position, imgui.ImVec2(position.x + 3 * scale, position.y + height), u32(accent(1)), 2 * scale)
        elseif imgui.IsItemHovered() then
            drawList:AddRectFilled(position, imgui.ImVec2(position.x + width, position.y + height), u32(imgui.ImVec4(1, 1, 1, 0.04)), 10 * scale)
        end
        local text = icon(entry.icon) .. entry.title
        local textSize = imgui.CalcTextSize(text)
        local color = selected and imgui.ImVec4(1, 1, 1, 1) or imgui.ImVec4(0.72, 0.69, 0.7, 1)
        drawList:AddText(imgui.ImVec2(position.x + 14 * scale, position.y + (height - textSize.y) / 2), u32(color), text)
        if clicked then page = index end
    end

    imgui.OnFrame(function() return menuOpen[0] end, function()
        local width, height = getScreenResolution()
        local scale = screenScale()
        imgui.GetIO().FontGlobalScale = scale
        imgui.GetStyle().Alpha = settings.menuOpacity
        local windowWidth = math.min(820 * scale, width * 0.94)
        local windowHeight = math.min(520 * scale, height * 0.9)
        imgui.SetNextWindowPos(imgui.ImVec2(width / 2, height / 2), imgui.Cond.Appearing, imgui.ImVec2(0.5, 0.5))
        imgui.SetNextWindowSize(imgui.ImVec2(windowWidth, windowHeight), imgui.Cond.Always)
        if imgui.Begin("##samobile_tools", menuOpen, imgui.WindowFlags.NoTitleBar + imgui.WindowFlags.NoResize + imgui.WindowFlags.NoCollapse + imgui.WindowFlags.NoScrollbar + imgui.WindowFlags.NoMove) then
            local sidebarWidth = 190 * scale
            local drawList = imgui.GetWindowDrawList()
            local origin = imgui.GetWindowPos()
            -- 5 = top-left and bottom-left corners only.
            drawList:AddRectFilled(origin, imgui.ImVec2(origin.x + sidebarWidth, origin.y + windowHeight), u32(imgui.ImVec4(1, 1, 1, 0.025)), 18, 5)
            drawList:AddLine(imgui.ImVec2(origin.x + sidebarWidth, origin.y), imgui.ImVec2(origin.x + sidebarWidth, origin.y + windowHeight), u32(imgui.ImVec4(1, 1, 1, 0.06)), 1)

            -- Sidebar: logo, name and page list.
            imgui.SetCursorPos(imgui.ImVec2(18 * scale, 18 * scale))
            local badge = imgui.GetCursorScreenPos()
            local markHeight = 36 * scale
            local mark = markHeight * 98 / 112
            if logoTexture then
                drawList:AddImage(logoTexture, badge, imgui.ImVec2(badge.x + mark, badge.y + markHeight))
            else
                drawList:AddRectFilled(badge, imgui.ImVec2(badge.x + mark, badge.y + markHeight), u32(accent(1)), 8 * scale)
            end
            imgui.SetCursorPos(imgui.ImVec2(18 * scale + mark + 12 * scale, 18 * scale))
            imgui.BeginGroup()
            imgui.Text("SA Mobile Tools")
            imgui.TextDisabled("v" .. VERSION)
            imgui.EndGroup()
            imgui.SetCursorPos(imgui.ImVec2(10 * scale, 76 * scale))
            imgui.BeginChild("##nav", imgui.ImVec2(sidebarWidth - 20 * scale, windowHeight - 86 * scale), false)
            for index, entry in ipairs(pages) do navItem(index, entry, sidebarWidth - 20 * scale) end
            imgui.EndChild()

            -- Page header with close button.
            local entry = pages[page]
            local contentX = sidebarWidth + 24 * scale
            imgui.SetCursorPos(imgui.ImVec2(contentX, 18 * scale))
            imgui.BeginGroup()
            imgui.SetWindowFontScale(1.25)
            imgui.Text(entry.title)
            imgui.SetWindowFontScale(1)
            imgui.TextDisabled(entry.subtitle)
            imgui.EndGroup()
            local close = 36 * scale
            imgui.SetCursorPos(imgui.ImVec2(windowWidth - close - 16 * scale, 18 * scale))
            if imgui.Button((hasIcons and icons.XMARK or "X") .. "##close", imgui.ImVec2(close, close)) then menuOpen[0] = false end

            -- Page content.
            imgui.SetCursorPos(imgui.ImVec2(contentX, 78 * scale))
            imgui.BeginChild("##content", imgui.ImVec2(windowWidth - contentX - 16 * scale, windowHeight - 92 * scale), false)
            entry.draw()
            imgui.Dummy(imgui.ImVec2(0, 12 * scale))
            -- Touch scrolling: a drag that starts on text or empty space scrolls the page.
            local mouse = imgui.GetIO().MousePos
            if imgui.IsMouseClicked(0) then
                scrollDrag = imgui.IsWindowHovered() and not imgui.IsAnyItemHovered() and { y = mouse.y, scroll = imgui.GetScrollY() } or nil
            end
            if scrollDrag and imgui.IsMouseDown(0) then
                imgui.SetScrollY(scrollDrag.scroll - (mouse.y - scrollDrag.y))
            elseif not imgui.IsMouseDown(0) then
                scrollDrag = nil
            end
            imgui.EndChild()
        end
        imgui.End()
    end)

    -- Hit markers and damage numbers float over the game without a cursor.
    local overlay = imgui.OnFrame(function() return #hits > 0 end, function()
        local now = os.clock()
        local drawList = imgui.GetBackgroundDrawList()
        local _, height = getScreenResolution()
        local size = 9 * math.max(1, height / 720)
        for index = #hits, 1, -1 do
            local hit = hits[index]
            hit.started = hit.started or now
            local elapsed = now - hit.started
            if elapsed > math.max(MARKER_SECONDS, DAMAGE_SECONDS) then
                table.remove(hits, index)
            elseif isPointOnScreen(hit.x, hit.y, hit.z, 0.5) then
                local sx, sy = convert3DCoordsToScreen(hit.x, hit.y, hit.z)
                if settings.hitMarker and elapsed < MARKER_SECONDS then
                    local c = settings.hitMarkerColor
                    local color = u32(imgui.ImVec4(c[1], c[2], c[3], c[4] * (1 - elapsed / MARKER_SECONDS)))
                    local inner = size / 3
                    drawList:AddLine(imgui.ImVec2(sx - size, sy - size), imgui.ImVec2(sx - inner, sy - inner), color, 2.5)
                    drawList:AddLine(imgui.ImVec2(sx + size, sy - size), imgui.ImVec2(sx + inner, sy - inner), color, 2.5)
                    drawList:AddLine(imgui.ImVec2(sx - size, sy + size), imgui.ImVec2(sx - inner, sy + inner), color, 2.5)
                    drawList:AddLine(imgui.ImVec2(sx + size, sy + size), imgui.ImVec2(sx + inner, sy + inner), color, 2.5)
                end
                if settings.damageNumbers then
                    local progress = elapsed / DAMAGE_SECONDS
                    local c = settings.damageColor
                    local fontSize = imgui.GetFontSize() * 1.4
                    drawList:AddTextFontPtr(imgui.GetFont(), fontSize, imgui.ImVec2(sx + size, sy - size * 2 - progress * 60),
                        u32(imgui.ImVec4(c[1], c[2], c[3], c[4] * (1 - progress))), tostring(hit.damage))
                end
            end
        end
    end)
    overlay.HideCursor = true

    toggleMenu = function()
        menuOpen[0] = not menuOpen[0]
        if menuOpen[0] then
            commandBuffers = {}
            applyTheme()
        end
    end
end

-- Main ------------------------------------------------------------------------------------------

function main()
    while not isSampAvailable() do wait(100) end
    if not hasImgui or not hasEvents then
        message("Missing MonetLoader libraries. Download them in the launcher under Settings > Scripts.")
        return
    end
    for _, folder in ipairs({ root, root .. "/genrl" }) do
        if not doesDirectoryExist(folder) then createDirectory(folder) end
    end
    for _, group in ipairs(soundGroups) do
        local folder = root .. "/genrl/" .. group.folder
        if not doesDirectoryExist(folder) then createDirectory(folder) end
    end
    scanSounds()
    registerCommands()
    while not sampIsLocalPlayerSpawned() do wait(100) end
    message("Loaded. Type " .. VALUE .. settings.commands.menu .. "{FFFFFF} or swipe the radar to open the menu.")
    while true do
        wait(0)
        if settings.radarSwipe and isWidgetSwipedRight(WIDGET_RADAR) then toggleMenu() end
        applyWorld()
        applyFov()
        releaseFinishedSounds()
    end
end

function onScriptTerminate(script)
    if script ~= thisScript() then return end
    for _, sound in ipairs(playing) do releaseAudioStream(sound.stream) end
    playing = {}
    if settings.fov > 70 then cameraSetLerpFov(70, 70, 1000, true) end
end
