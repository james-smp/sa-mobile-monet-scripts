script_name("SA Mobile Tools")
script_author("SA Mobile")
script_version("1.0.0")
script_description("Official SA Mobile companion script: hit markers, custom combat sounds, local weather and time, field of view.")

-- This script never hooks game functions. The crosshair position lives in the client
-- (Settings > Interface > Crosshair) so it cannot fight the client's own crosshair hook.

local hasImgui, imgui = pcall(require, "mimgui")
local hasEvents, sampev = pcall(require, "samp.events")

local VERSION = "1.0.0"
local COMMAND = "samtools"
local PREFIX = "{C2222A}[SA Mobile]{FFFFFF} "

local root = getWorkingDirectory() .. "/samobile"
local configPath = root .. "/tools.json"
local soundRoot = root .. "/sounds"

-- Settings --------------------------------------------------------------------------------------

local defaults = {
    hitMarker = true,
    hitMarkerColor = { 1.0, 1.0, 1.0, 1.0 },
    damageNumbers = true,
    damageColor = { 1.0, 0.85, 0.2, 1.0 },
    sounds = false,
    ownShots = true,
    enemyShots = true,
    hitSound = true,
    painSound = true,
    weaponVolume = 0.6,
    hitVolume = 0.8,
    painVolume = 0.8,
    lockWeather = false,
    weather = 1,
    lockTime = false,
    hour = 12,
    minute = 0,
    fovEnabled = false,
    fov = 70,
}

local function copyTable(source)
    local result = {}
    for key, value in pairs(source) do
        result[key] = type(value) == "table" and copyTable(value) or value
    end
    return result
end

local function loadSettings()
    local settings = copyTable(defaults)
    local file = io.open(configPath, "r")
    if not file then return settings end
    local ok, saved = pcall(decodeJson, file:read("*a"))
    file:close()
    if ok and type(saved) == "table" then
        for key, value in pairs(saved) do
            if defaults[key] ~= nil and type(value) == type(defaults[key]) then settings[key] = value end
        end
    end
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
-- Put mp3 files in monetloader/samobile/sounds: hit.mp3, pain.mp3 and weapons/<name>.mp3.

local weaponSounds = {
    [22] = "pistol", [23] = "pistol", [24] = "deagle",
    [25] = "shotgun", [26] = "shotgun", [27] = "shotgun",
    [28] = "smg", [32] = "smg", [29] = "mp5",
    [30] = "ak47", [31] = "m4", [33] = "rifle", [34] = "sniper",
}

local playing = {}

local function soundPath(name)
    local path = soundRoot .. "/" .. name .. ".mp3"
    return doesFileExist(path) and path or nil
end

local function playSound(path, volume)
    if not path or volume <= 0 then return end
    local stream = loadAudioStream(path)
    if not stream then return end
    setAudioStreamVolume(stream, math.min(volume, 1))
    setAudioStreamState(stream, 1)
    playing[#playing + 1] = { stream = stream, started = os.time() }
end

-- Streams are released a few seconds after they start so repeated shots do not leak.
local function releaseFinishedSounds()
    local now = os.time()
    for index = #playing, 1, -1 do
        local sound = playing[index]
        if now - sound.started >= 4 then
            releaseAudioStream(sound.stream)
            table.remove(playing, index)
        end
    end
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
    if lastShot then
        x, y, z = lastShot.x, lastShot.y, lastShot.z
    else
        local found, ped = sampGetCharHandleBySampPlayerId(playerId)
        if not found or not doesCharExist(ped) then return end
        x, y, z = getCharCoordinates(ped)
        z = z + 0.4
    end
    hits[#hits + 1] = { x = x, y = y, z = z, damage = math.ceil(damage), started = nil }
end

-- Server events ---------------------------------------------------------------------------------

if hasEvents then
    function sampev.onSendBulletSync(data)
        if data.target then
            lastShot = { x = data.target.x, y = data.target.y, z = data.target.z }
        end
        if settings.sounds and settings.ownShots and weaponSounds[data.weaponId] then
            playSound(soundPath("weapons/" .. weaponSounds[data.weaponId]), settings.weaponVolume)
        end
    end

    function sampev.onBulletSync(playerId, data)
        if not (settings.sounds and settings.enemyShots and weaponSounds[data.weaponId]) then return end
        local found, ped = sampGetCharHandleBySampPlayerId(playerId)
        if not found or not doesCharExist(ped) then return end
        local px, py, pz = getCharCoordinates(PLAYER_PED)
        local ex, ey, ez = getCharCoordinates(ped)
        local volume = settings.weaponVolume * distanceVolume(getDistanceBetweenCoords3d(px, py, pz, ex, ey, ez))
        playSound(soundPath("weapons/" .. weaponSounds[data.weaponId]), volume)
    end

    function sampev.onSendGiveDamage(playerId, damage, weapon)
        if weapon >= 22 and weapon <= 34 and (settings.hitMarker or settings.damageNumbers) then
            addHit(playerId, damage)
        end
        lastShot = nil
        if settings.sounds and settings.hitSound then playSound(soundPath("hit"), settings.hitVolume) end
    end

    function sampev.onSendTakeDamage()
        if settings.sounds and settings.painSound then playSound(soundPath("pain"), settings.painVolume) end
    end

    function sampev.onSetWeather(weather)
        if settings.lockWeather then return false end
    end

    function sampev.onSetPlayerTime(hour, minute)
        if settings.lockTime then return false end
    end

    function sampev.onSetWorldTime(hour)
        if settings.lockTime then return false end
    end
end

-- World and camera ------------------------------------------------------------------------------

local SCOPED_WEAPONS = { [34] = true, [35] = true, [36] = true, [43] = true }

local function applyWorld()
    if settings.lockWeather then forceWeatherNow(settings.weather) end
    if settings.lockTime then setTimeOfDay(settings.hour, settings.minute) end
end

local function applyFov()
    if not settings.fovEnabled or settings.fov == 70 then return end
    -- Leave scopes, rocket launchers and the camera to the game so zoom keeps working.
    if not isCharInAnyCar(PLAYER_PED) and SCOPED_WEAPONS[getCurrentCharWeapon(PLAYER_PED)] then return end
    cameraSetLerpFov(settings.fov, settings.fov, 1000, true)
end

-- Interface -------------------------------------------------------------------------------------

if hasImgui then
    local menuOpen = imgui.new.bool(false)
    local ui = {}

    local function syncUi()
        ui.hitMarker = imgui.new.bool(settings.hitMarker)
        ui.hitMarkerColor = imgui.new.float[4](unpack(settings.hitMarkerColor))
        ui.damageNumbers = imgui.new.bool(settings.damageNumbers)
        ui.damageColor = imgui.new.float[4](unpack(settings.damageColor))
        ui.sounds = imgui.new.bool(settings.sounds)
        ui.ownShots = imgui.new.bool(settings.ownShots)
        ui.enemyShots = imgui.new.bool(settings.enemyShots)
        ui.hitSound = imgui.new.bool(settings.hitSound)
        ui.painSound = imgui.new.bool(settings.painSound)
        ui.weaponVolume = imgui.new.float(settings.weaponVolume)
        ui.hitVolume = imgui.new.float(settings.hitVolume)
        ui.painVolume = imgui.new.float(settings.painVolume)
        ui.lockWeather = imgui.new.bool(settings.lockWeather)
        ui.weather = imgui.new.int(settings.weather)
        ui.lockTime = imgui.new.bool(settings.lockTime)
        ui.hour = imgui.new.int(settings.hour)
        ui.minute = imgui.new.int(settings.minute)
        ui.fovEnabled = imgui.new.bool(settings.fovEnabled)
        ui.fov = imgui.new.float(settings.fov)
    end
    syncUi()

    local function color(red, green, blue, alpha) return imgui.ImVec4(red, green, blue, alpha or 1) end
    local function colorU32(values, alpha)
        return imgui.GetColorU32Vec4(imgui.ImVec4(values[1], values[2], values[3], values[4] * alpha))
    end

    imgui.OnInitialize(function()
        imgui.GetIO().IniFilename = nil
        local style = imgui.GetStyle()
        local _, height = getScreenResolution()
        local scale = math.max(1, height / 720)
        style:ScaleAllSizes(scale)
        imgui.GetIO().FontGlobalScale = scale
        style.WindowRounding = 14 * scale
        style.ChildRounding = 10 * scale
        style.FrameRounding = 8 * scale
        style.GrabRounding = 8 * scale
        style.TabRounding = 8 * scale
        style.WindowBorderSize = 1
        style.WindowTitleAlign = imgui.ImVec2(0.5, 0.5)
        local colors = style.Colors
        colors[imgui.Col.WindowBg] = color(0.07, 0.05, 0.06, 0.96)
        colors[imgui.Col.ChildBg] = color(1, 1, 1, 0.03)
        colors[imgui.Col.Border] = color(1, 1, 1, 0.08)
        colors[imgui.Col.TitleBg] = color(0.09, 0.06, 0.07, 1)
        colors[imgui.Col.TitleBgActive] = color(0.09, 0.06, 0.07, 1)
        colors[imgui.Col.FrameBg] = color(1, 1, 1, 0.06)
        colors[imgui.Col.FrameBgHovered] = color(1, 1, 1, 0.09)
        colors[imgui.Col.FrameBgActive] = color(1, 1, 1, 0.12)
        colors[imgui.Col.CheckMark] = color(0.76, 0.13, 0.16)
        colors[imgui.Col.SliderGrab] = color(0.76, 0.13, 0.16)
        colors[imgui.Col.SliderGrabActive] = color(0.88, 0.27, 0.3)
        colors[imgui.Col.Button] = color(0.76, 0.13, 0.16)
        colors[imgui.Col.ButtonHovered] = color(0.88, 0.27, 0.3)
        colors[imgui.Col.ButtonActive] = color(0.48, 0.06, 0.09)
        colors[imgui.Col.Tab] = color(1, 1, 1, 0.05)
        colors[imgui.Col.TabHovered] = color(0.76, 0.13, 0.16, 0.8)
        colors[imgui.Col.TabActive] = color(0.76, 0.13, 0.16)
        colors[imgui.Col.Separator] = color(1, 1, 1, 0.08)
        colors[imgui.Col.Text] = color(0.95, 0.94, 0.94)
        colors[imgui.Col.TextDisabled] = color(0.6, 0.57, 0.58)
    end)

    local function hint(text)
        imgui.PushTextWrapPos(0)
        imgui.TextDisabled(text)
        imgui.PopTextWrapPos()
    end

    local function checkbox(label, key)
        if imgui.Checkbox(label, ui[key]) then
            settings[key] = ui[key][0]
            saveSettings()
        end
    end

    local function sliderFloat(label, key, minimum, maximum, format)
        imgui.PushItemWidth(-1)
        imgui.Text(label)
        if imgui.SliderFloat("##" .. key, ui[key], minimum, maximum, format) then settings[key] = ui[key][0] end
        if imgui.IsItemDeactivatedAfterEdit() then saveSettings() end
        imgui.PopItemWidth()
    end

    local function sliderInt(label, key, minimum, maximum, format)
        imgui.PushItemWidth(-1)
        imgui.Text(label)
        if imgui.SliderInt("##" .. key, ui[key], minimum, maximum, format) then settings[key] = ui[key][0] end
        if imgui.IsItemDeactivatedAfterEdit() then saveSettings() end
        imgui.PopItemWidth()
    end

    local function colorPicker(label, key)
        if imgui.ColorEdit4(label, ui[key], imgui.ColorEditFlags.NoInputs) then
            settings[key] = { ui[key][0], ui[key][1], ui[key][2], ui[key][3] }
        end
        if imgui.IsItemDeactivatedAfterEdit() then saveSettings() end
    end

    local function combatTab()
        checkbox("Hit marker", "hitMarker")
        hint("Shows a cross where your bullet hit a player.")
        if settings.hitMarker then colorPicker("Marker colour", "hitMarkerColor") end
        imgui.Separator()
        checkbox("Damage numbers", "damageNumbers")
        hint("Shows the damage you dealt, rising from the hit.")
        if settings.damageNumbers then colorPicker("Number colour", "damageColor") end
    end

    local function soundsTab()
        checkbox("Custom combat sounds", "sounds")
        hint("Put mp3 files in monetloader/samobile/sounds: hit.mp3, pain.mp3 and weapons/pistol, deagle, shotgun, smg, mp5, ak47, m4, rifle, sniper.mp3.")
        if not settings.sounds then return end
        imgui.Separator()
        checkbox("Your shots", "ownShots")
        checkbox("Other players' shots", "enemyShots")
        sliderFloat("Weapon volume", "weaponVolume", 0, 1, "%.2f")
        imgui.Separator()
        checkbox("Hit sound", "hitSound")
        sliderFloat("Hit volume", "hitVolume", 0, 1, "%.2f")
        checkbox("Pain sound", "painSound")
        sliderFloat("Pain volume", "painVolume", 0, 1, "%.2f")
    end

    local function worldTab()
        checkbox("Lock weather", "lockWeather")
        hint("Only you see this. The server cannot change your weather while it is locked.")
        if settings.lockWeather then sliderInt("Weather", "weather", 0, 45, "%d") end
        imgui.Separator()
        checkbox("Lock time", "lockTime")
        if settings.lockTime then
            sliderInt("Hour", "hour", 0, 23, "%02d:00")
            sliderInt("Minute", "minute", 0, 59, "%02d")
        end
    end

    local function cameraTab()
        checkbox("Custom field of view", "fovEnabled")
        if settings.fovEnabled then sliderFloat("Field of view", "fov", 70, 110, "%.0f") end
        hint("Scopes and the camera keep the game's zoom. Sensitivity, draw distance, aspect ratio and crosshair position are in the game's Settings.")
    end

    imgui.OnFrame(function() return menuOpen[0] end, function()
        local width, height = getScreenResolution()
        local scale = math.max(1, height / 720)
        imgui.SetNextWindowPos(imgui.ImVec2(width / 2, height / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
        imgui.SetNextWindowSize(imgui.ImVec2(520 * scale, 440 * scale), imgui.Cond.FirstUseEver)
        if imgui.Begin("SA Mobile Tools " .. VERSION, menuOpen, imgui.WindowFlags.NoCollapse) then
            if imgui.BeginTabBar("##tabs") then
                if imgui.BeginTabItem("Combat") then combatTab(); imgui.EndTabItem() end
                if imgui.BeginTabItem("Sounds") then soundsTab(); imgui.EndTabItem() end
                if imgui.BeginTabItem("World") then worldTab(); imgui.EndTabItem() end
                if imgui.BeginTabItem("Camera") then cameraTab(); imgui.EndTabItem() end
                imgui.EndTabBar()
            end
        end
        imgui.End()
    end)

    local overlay = imgui.OnFrame(function() return #hits > 0 end, function()
        local now = imgui.GetTime()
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
                    local fade = colorU32(settings.hitMarkerColor, 1 - elapsed / MARKER_SECONDS)
                    drawList:AddLine(imgui.ImVec2(sx - size, sy - size), imgui.ImVec2(sx - size / 3, sy - size / 3), fade, 2.5)
                    drawList:AddLine(imgui.ImVec2(sx + size, sy - size), imgui.ImVec2(sx + size / 3, sy - size / 3), fade, 2.5)
                    drawList:AddLine(imgui.ImVec2(sx - size, sy + size), imgui.ImVec2(sx - size / 3, sy + size / 3), fade, 2.5)
                    drawList:AddLine(imgui.ImVec2(sx + size, sy + size), imgui.ImVec2(sx + size / 3, sy + size / 3), fade, 2.5)
                end
                if settings.damageNumbers then
                    local progress = elapsed / DAMAGE_SECONDS
                    local text = tostring(hit.damage)
                    local fontSize = imgui.GetFontSize() * 1.3
                    drawList:AddTextFontPtr(imgui.GetFont(), fontSize, imgui.ImVec2(sx + size, sy - size * 2 - progress * 60),
                        colorU32(settings.damageColor, 1 - progress), text)
                end
            end
        end
    end)
    overlay.HideCursor = true

    function toggleMenu()
        menuOpen[0] = not menuOpen[0]
        if menuOpen[0] then syncUi() end
    end
end

-- Main ------------------------------------------------------------------------------------------

function main()
    while not isSampAvailable() do wait(100) end
    if not hasImgui or not hasEvents then
        message("Missing MonetLoader libraries (mimgui, samp.events). Install the MonetLoader lib pack to use this script.")
        return
    end
    if not doesDirectoryExist(soundRoot .. "/weapons") then
        createDirectory(root)
        createDirectory(soundRoot)
        createDirectory(soundRoot .. "/weapons")
    end
    sampRegisterChatCommand(COMMAND, toggleMenu)
    while not sampIsLocalPlayerSpawned() do wait(100) end
    message("Loaded. Type {C2222A}/" .. COMMAND .. "{FFFFFF} to open the menu.")
    while true do
        wait(0)
        applyWorld()
        applyFov()
        releaseFinishedSounds()
    end
end

function onScriptTerminate(script)
    if script ~= thisScript() then return end
    for _, sound in ipairs(playing) do releaseAudioStream(sound.stream) end
    playing = {}
end
