script_name("SA Mobile Tools")
script_author("SA Mobile")
script_version("2.0.1")
script_description("Hit markers, custom combat sounds, weather and time, field of view, chat tools and reconnect.")

-- Official SA Mobile companion script. It never hooks game functions: crosshair position,
-- aspect ratio, sensitivity and draw distance live in the game's own Settings instead.

local hasImgui, imgui = pcall(require, "mimgui")
local hasEvents, sampev = pcall(require, "samp.events")
local hasIcons, icons = pcall(require, "fAwesome6_solid")
local ffi = require("ffi")

local VERSION = "2.0.1"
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
    local menuOpen = imgui.new.bool(false)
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

            -- Sidebar: badge, name and page list.
            imgui.SetCursorPos(imgui.ImVec2(16 * scale, 18 * scale))
            local badge = imgui.GetCursorScreenPos()
            local mark = 32 * scale
            drawList:AddRectFilled(badge, imgui.ImVec2(badge.x + mark, badge.y + mark), u32(accent(1)), 9 * scale)
            local lettersSize = imgui.CalcTextSize("SA")
            drawList:AddText(imgui.ImVec2(badge.x + (mark - lettersSize.x) / 2, badge.y + (mark - lettersSize.y) / 2), u32(imgui.ImVec4(1, 1, 1, 1)), "SA")
            imgui.SetCursorPos(imgui.ImVec2(16 * scale + mark + 10 * scale, 16 * scale))
            imgui.BeginGroup()
            imgui.Text("Mobile Tools")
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
            -- Touch scrolling: dragging anywhere that is not a control scrolls the page.
            if imgui.IsWindowHovered() and imgui.IsMouseDragging(0, 4) and not imgui.IsAnyItemActive() then
                imgui.SetScrollY(imgui.GetScrollY() - imgui.GetIO().MouseDelta.y)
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
