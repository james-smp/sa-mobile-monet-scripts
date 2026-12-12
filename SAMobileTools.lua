script_name("SA Mobile Tools")
script_author("SA Mobile")
script_version("3.1.0")
script_description("Hit markers, damage numbers, custom combat sounds, weather and time lock, field of view, aspect ratio, crosshair, sensitivity, draw distance, chat tools and reconnect.")

--[[
    SA Mobile Tools 3

    Companion script for the SA Mobile client (MonetLoader 3.8 + mimgui) with every GameFixer
    feature. Aspect ratio, crosshair position, aim sensitivity and draw distance stay off until
    turned on, because the client has its own settings for them; while on, the script's value
    wins. Their hooks are installed only when first needed and always call the saved original,
    never the hooked function, which is what made GameFixer recurse and crash.

    Settings live in monetloader/samobile/tools.json; v2 settings carry over.
]]

local has_imgui, imgui = pcall(require, "mimgui")
local has_events, sampev = pcall(require, "samp.events")
local has_icons, fa = pcall(require, "fAwesome6_solid")
local has_hook, monethook = pcall(require, "monethook")
local has_memory, samemory = pcall(require, "SAMemory")
local ffi = require("ffi")

local VERSION = "3.1.0"

local WORK_DIR = getWorkingDirectory()
local DATA_DIR = WORK_DIR .. "/samobile"
local CONFIG_FILE = DATA_DIR .. "/tools.json"
local SOUND_ROOTS = { DATA_DIR .. "/genrl", WORK_DIR .. "/gamefixer/genrl" }

local WIDGET_ZOOM_IN, WIDGET_ZOOM_OUT, WIDGET_RADAR = 0x32, 0x33, 0xA1

local CHAT_TAG = "{C2222A}[SA Mobile Tools]{FFFFFF} "
local CHAT_VALUE = "{FF6B70}"
local CHAT_MUTED = "{A8A0A2}"

local function say(text)
    if isSampAvailable() then sampAddChatMessage(CHAT_TAG .. text, -1) end
end

--[[ Themes ]]------------------------------------------------------------------------------------
-- Same order as GameFixer's list: red, green, blue, dark, cyan, neon purple, cyberpunk.
-- `ink` is the text colour drawn on top of the accent.

local THEMES = {
    { name = "Crimson",   accent = { 0.80, 0.15, 0.19 }, ink = { 1.00, 1.00, 1.00 }, base = { 0.070, 0.060, 0.065 } },
    { name = "Emerald",   accent = { 0.18, 0.68, 0.44 }, ink = { 1.00, 1.00, 1.00 }, base = { 0.055, 0.070, 0.062 } },
    { name = "Ocean",     accent = { 0.22, 0.49, 0.96 }, ink = { 1.00, 1.00, 1.00 }, base = { 0.055, 0.062, 0.085 } },
    { name = "Graphite",  accent = { 0.70, 0.71, 0.74 }, ink = { 0.08, 0.08, 0.09 }, base = { 0.050, 0.050, 0.055 } },
    { name = "Cyan",      accent = { 0.12, 0.74, 0.82 }, ink = { 0.03, 0.10, 0.12 }, base = { 0.045, 0.070, 0.078 } },
    { name = "Neon",      accent = { 0.70, 0.36, 1.00 }, ink = { 1.00, 1.00, 1.00 }, base = { 0.070, 0.050, 0.100 } },
    { name = "Cyberpunk", accent = { 0.99, 0.86, 0.12 }, ink = { 0.10, 0.08, 0.02 }, base = { 0.050, 0.065, 0.095 } },
}

-- v2 kept an accent index (red, blue, green, purple, orange, cyan) instead of a theme.
local ACCENT_TO_THEME = { 1, 3, 2, 6, 7, 5 }

--[[ Settings ]]----------------------------------------------------------------------------------

local DEFAULTS = {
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
    aspect = 1.0,
    crosshair = 0,
    crosshairX = 0.5185,
    crosshairY = 0.438,
    sensitivityOn = false,
    sensitivity = 100,
    drawDistanceOn = false,
    drawDistance = 900,
    reconnectDelay = 0,
    theme = 1,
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

local cfg
local config = {}

function config.copy(source)
    local out = {}
    for key, value in pairs(source) do
        out[key] = type(value) == "table" and config.copy(value) or value
    end
    return out
end

-- Takes saved values whose type matches the default. Lists (colours) must keep their length;
-- maps (commands, sound choices) merge key by key.
function config.absorb(into, saved)
    for key, value in pairs(saved) do
        local current = into[key]
        if type(current) == "table" and type(value) == "table" then
            if #current > 0 then
                if #value == #current then into[key] = value end
            else
                config.absorb(current, value)
            end
        elseif current == nil then
            if type(value) == "string" then into[key] = value end
        elseif type(value) == type(current) then
            into[key] = value
        end
    end
end

function config.load()
    local loaded = config.copy(DEFAULTS)
    local file = io.open(CONFIG_FILE, "r")
    if file then
        local ok, saved = pcall(decodeJson, file:read("*a"))
        file:close()
        if ok and type(saved) == "table" then
            if saved.theme == nil and type(saved.accent) == "number" then
                saved.theme = ACCENT_TO_THEME[saved.accent]
            end
            saved.accent = nil
            config.absorb(loaded, saved)
        end
    end
    if not THEMES[loaded.theme] then loaded.theme = 1 end
    return loaded
end

function config.save()
    if not doesDirectoryExist(DATA_DIR) then createDirectory(DATA_DIR) end
    local file = io.open(CONFIG_FILE, "w")
    if not file then return end
    file:write(encodeJson(cfg))
    file:close()
end

cfg = config.load()

--[[ Audio ]]-------------------------------------------------------------------------------------
-- One folder of mp3/wav/ogg files per group under samobile/genrl; gamefixer/genrl packs work too.

local audio = {
    groups = {
        { key = "pistol", label = "9mm pistol",     folder = "9mm" },
        { key = "deagle", label = "Desert Eagle",   folder = "Deagle" },
        { key = "shotgun", label = "Shotgun",       folder = "Shotgun" },
        { key = "edc",    label = "Combat shotgun", folder = "Edc" },
        { key = "smg",    label = "Uzi / Tec-9",    folder = "Smg" },
        { key = "mp5",    label = "MP5",            folder = "MP5" },
        { key = "ak47",   label = "AK-47",          folder = "AK-47" },
        { key = "m4",     label = "M4",             folder = "M4" },
        { key = "rifle",  label = "Rifle",          folder = "Rifle" },
        { key = "sniper", label = "Sniper",         folder = "Sniper" },
        { key = "hit",    label = "Hit",            folder = "Hits" },
        { key = "pain",   label = "Pain",           folder = "Pain" },
    },
    by_key = {},
    live = {},
    found = 0,
}

for _, group in ipairs(audio.groups) do
    group.files = {}
    audio.by_key[group.key] = group
end

local WEAPON_SOUND = {
    [22] = "pistol", [23] = "pistol", [24] = "deagle",
    [25] = "shotgun", [26] = "shotgun", [27] = "edc",
    [28] = "smg", [32] = "smg", [29] = "mp5",
    [30] = "ak47", [31] = "m4", [33] = "rifle", [34] = "sniper",
}

function audio.list_dir(dir)
    local files = {}
    if not doesDirectoryExist(dir) then return files end
    local ok, listing = pcall(io.popen, 'ls "' .. dir .. '"')
    if not ok or not listing then return files end
    for name in listing:lines() do
        local lower = name:lower()
        if lower:match("%.mp3$") or lower:match("%.wav$") or lower:match("%.ogg$") then
            files[#files + 1] = { name = name, path = dir .. "/" .. name }
        end
    end
    listing:close()
    table.sort(files, function(a, b) return a.name:lower() < b.name:lower() end)
    return files
end

function audio.scan()
    local total = 0
    for _, group in ipairs(audio.groups) do
        local seen, files = {}, {}
        for _, root in ipairs(SOUND_ROOTS) do
            for _, file in ipairs(audio.list_dir(root .. "/" .. group.folder)) do
                if not seen[file.name] then
                    seen[file.name] = true
                    files[#files + 1] = file
                end
            end
        end
        group.files = files
        total = total + #files
    end
    audio.found = total
    return total
end

-- The chosen file of a group and its 1-based position; the first file when none was chosen.
function audio.selected(key)
    local group = audio.by_key[key]
    if not group or #group.files == 0 then return nil, 0 end
    local wanted = cfg.soundChoice[key]
    for index, file in ipairs(group.files) do
        if file.name == wanted then return file, index end
    end
    return group.files[1], 1
end

function audio.play_path(path, volume)
    if not path or volume <= 0 then return end
    local stream = loadAudioStream(path)
    if not stream then return end
    setAudioStreamVolume(stream, math.min(volume, 1))
    setAudioStreamState(stream, 1)
    audio.live[#audio.live + 1] = { stream = stream, started = os.clock() }
end

function audio.play(key, volume)
    local file = audio.selected(key)
    if file then audio.play_path(file.path, volume) end
end

function audio.volume_of(key)
    if key == "hit" then return cfg.hitVolume end
    if key == "pain" then return cfg.painVolume end
    return cfg.weaponVolume
end

function audio.choose(key, index)
    local group = audio.by_key[key]
    local file = group and group.files[index]
    if not file then return false end
    cfg.soundChoice[key] = file.name
    config.save()
    audio.play_path(file.path, audio.volume_of(key))
    return true
end

-- GameFixer's distance curve for other players' shots: full at 8 m, fading out by 60 m.
function audio.falloff(distance)
    if distance <= 8 then return 0.7 end
    if distance <= 20 then return 0.5 + 0.2 * (1 - (distance - 8) / 12) end
    if distance <= 60 then return math.max(0.05, 0.05 + 0.3 * (1 - (distance - 20) / 40)) end
    return 0
end

-- Streams are released once they finish, so rapid fire does not pile up.
function audio.sweep()
    local now = os.clock()
    for index = #audio.live, 1, -1 do
        local sound = audio.live[index]
        local age = now - sound.started
        if (age > 0.3 and getAudioStreamState(sound.stream) ~= 1) or age > 15 then
            releaseAudioStream(sound.stream)
            table.remove(audio.live, index)
        end
    end
end

function audio.stop_all()
    for _, sound in ipairs(audio.live) do releaseAudioStream(sound.stream) end
    audio.live = {}
end

--[[ Hit effects ]]-------------------------------------------------------------------------------

local MARKER_TIME = 0.8
local NUMBER_TIME = 2.5

local fx = { hits = {}, last_shot = nil }

function fx.add(player_id, damage)
    local x, y, z
    local shot = fx.last_shot
    if shot and os.clock() - shot.time < 1 then
        x, y, z = shot.x, shot.y, shot.z
    else
        local found, ped = sampGetCharHandleBySampPlayerId(player_id)
        if not found or not doesCharExist(ped) then return end
        x, y, z = getCharCoordinates(ped)
        z = z + 0.4
    end
    fx.hits[#fx.hits + 1] = { x = x, y = y, z = z, damage = math.ceil(damage) }
end

--[[ World ]]-------------------------------------------------------------------------------------

local world = { server_weather = nil, server_hour = nil, server_minute = 0 }

function world.apply()
    if cfg.weather >= 0 then forceWeatherNow(cfg.weather) end
    if cfg.hour >= 0 then setTimeOfDay(cfg.hour, cfg.minute) end
end

function world.lock_weather(id)
    cfg.weather = id
    config.save()
    forceWeatherNow(id)
end

function world.release_weather()
    cfg.weather = -1
    config.save()
    forceWeatherNow(world.server_weather or 0)
end

function world.lock_time(hour, minute)
    cfg.hour, cfg.minute = hour, minute
    config.save()
    setTimeOfDay(hour, minute)
end

function world.release_time()
    cfg.hour = -1
    config.save()
    if world.server_hour then setTimeOfDay(world.server_hour, world.server_minute) else setTimeOfDay(12, 0) end
end

--[[ Chat and connection ]]-----------------------------------------------------------------------

local chat = { muted = false }

function chat.clear()
    for _ = 1, 20 do sampAddChatMessage(" ", -1) end
end

function chat.toggle_mute()
    chat.muted = not chat.muted
    say("Server messages " .. CHAT_VALUE .. (chat.muted and "hidden" or "shown") .. "{FFFFFF}.")
end

local net = {}

-- Tells the server we left, then makes the client believe the connection dropped so it
-- reconnects on its own.
function net.reconnect(delay_seconds)
    lua_thread.create(function()
        local left = 500 + math.max(0, math.floor(tonumber(delay_seconds) or 0)) * 1000
        local notified = false
        while left > 0 do
            if left <= 500 and not notified then
                local bs = raknetNewBitStream()
                raknetBitStreamWriteInt8(bs, 32) -- PACKET_DISCONNECTION_NOTIFICATION
                raknetSendBitStreamEx(bs, 0, 8, 0) -- SYSTEM_PRIORITY, RELIABLE
                raknetDeleteBitStream(bs)
                notified = true
            end
            printStringNow(string.format("Reconnecting in ~r~%.1fs", left / 1000), 100)
            wait(100)
            left = left - 100
        end
        local bs = raknetNewBitStream()
        raknetEmulPacketReceiveBitStream(33, bs) -- PACKET_CONNECTION_LOST
        raknetDeleteBitStream(bs)
    end)
end

--[[ Camera ]]------------------------------------------------------------------------------------

local camera = { zoom = 0, active = false }

-- A wider view than the game's 70; the sniper scope's zoom buttons still work on top of it.
function camera.update()
    if cfg.fov <= 70 then
        if camera.active then
            cameraSetLerpFov(70, 70, 1000, true)
            camera.active = false
        end
        camera.zoom = 0
        return
    end
    local scoped = getCurrentCharWeapon(PLAYER_PED) == 34 and isCharPlayingAnim(PLAYER_PED, "gun_stand")
    if scoped and isWidgetPressed(WIDGET_ZOOM_IN) then
        camera.zoom = math.min(camera.zoom + 6, cfg.fov - 10)
    elseif scoped and isWidgetPressed(WIDGET_ZOOM_OUT) then
        camera.zoom = math.max(camera.zoom - 4.5, 0)
    elseif not scoped then
        camera.zoom = math.max(camera.zoom - camera.zoom / 10, 0)
    end
    local fov = cfg.fov - camera.zoom
    cameraSetLerpFov(fov, fov, 1000, true)
    camera.active = true
end

function camera.restore()
    if cfg.fov > 70 then cameraSetLerpFov(70, 70, 1000, true) end
end

--[[ Game overrides ]]----------------------------------------------------------------------------
-- Aspect ratio, crosshair position, aim sensitivity and draw distance. Each one is untouched
-- until turned on. Hooks go in on first use and call the saved original pointer.

local game = rawget(_G, "gta")

if game then
    pcall(ffi.cdef, [[
        typedef struct RwRect RwRect;
        typedef struct RwCamera RwCamera;
        void _Z10CameraSizeP8RwCameraP6RwRectff(RwCamera *camera, RwRect *rect, float unk, float aspect);
        float _ZN7CCamera22m_f3rdPersonCHairMultXE;
        float _ZN7CCamera22m_f3rdPersonCHairMultYE;
        void _ZN4CHud14DrawCrossHairsEv();
        float AIMWEAPON_STICK_SENS;
    ]])
end

local function symbol_ok(name)
    return game ~= nil and (pcall(function() return game[name] end))
end

local tweak = {
    can_aspect = has_hook and symbol_ok("_Z10CameraSizeP8RwCameraP6RwRectff"),
    can_crosshair = has_hook and symbol_ok("_ZN4CHud14DrawCrossHairsEv") and symbol_ok("_ZN7CCamera22m_f3rdPersonCHairMultXE"),
    can_sensitivity = symbol_ok("AIMWEAPON_STICK_SENS"),
    can_draw_distance = false,
    aspect_original = nil,
    crosshair_original = nil,
    game_far_plane = nil,
}

local GAME_CROSSHAIR_X, GAME_CROSSHAIR_Y = 0.5185, 0.438
local CROSSHAIR_OFF, CROSSHAIR_AUTO, CROSSHAIR_CUSTOM = 0, 1, 2

-- Crosshair height that lines up with the aim point at each aspect ratio (GameFixer's table).
local AUTO_CROSSHAIR_Y = {
    [10] = 0.438, [11] = 0.448, [12] = 0.452, [13] = 0.455, [14] = 0.460, [15] = 0.463,
    [16] = 0.465, [17] = 0.467, [18] = 0.470, [19] = 0.470, [20] = 0.472, [21] = 0.474,
    [22] = 0.475, [23] = 0.476, [24] = 0.477, [25] = 0.478, [26] = 0.478, [27] = 0.478,
    [28] = 0.479, [29] = 0.480, [30] = 0.481,
}

if has_memory then
    tweak.can_draw_distance = pcall(function()
        samemory.require("CCamera")
        assert(samemory.camera ~= nil)
    end)
end

function tweak.crosshair_target()
    if cfg.crosshair == CROSSHAIR_CUSTOM then return cfg.crosshairX, cfg.crosshairY end
    if cfg.crosshair == CROSSHAIR_AUTO then
        local step = math.max(10, math.min(30, math.floor(cfg.aspect * 10 + 0.5)))
        return step == 30 and 0.519 or GAME_CROSSHAIR_X, AUTO_CROSSHAIR_Y[step]
    end
    return nil
end

function tweak.hook_aspect()
    if tweak.aspect_original or not tweak.can_aspect then return end
    local ok, original = pcall(function()
        local saved
        saved = monethook.new("void(*)(RwCamera *camera, RwRect *rect, float unk, float aspect)",
            function(camera_ptr, rect, unk, aspect)
                local ratio = cfg.aspect
                if ratio > 1.001 then aspect = 2.1 / ratio end
                return saved(camera_ptr, rect, unk, aspect)
            end,
            ffi.cast("uintptr_t", ffi.cast("void*", game._Z10CameraSizeP8RwCameraP6RwRectff)))
        return saved
    end)
    if ok then tweak.aspect_original = original else tweak.can_aspect = false end
end

function tweak.hook_crosshair()
    if tweak.crosshair_original or not tweak.can_crosshair then return end
    local ok, original = pcall(function()
        local saved
        saved = monethook.new("void(*)()", function()
            local x, y = tweak.crosshair_target()
            if not x then return saved() end
            local old_x, old_y = game._ZN7CCamera22m_f3rdPersonCHairMultXE, game._ZN7CCamera22m_f3rdPersonCHairMultYE
            game._ZN7CCamera22m_f3rdPersonCHairMultXE = x
            game._ZN7CCamera22m_f3rdPersonCHairMultYE = y
            saved()
            game._ZN7CCamera22m_f3rdPersonCHairMultXE = old_x
            game._ZN7CCamera22m_f3rdPersonCHairMultYE = old_y
        end, ffi.cast("uintptr_t", ffi.cast("void*", game._ZN4CHud14DrawCrossHairsEv)))
        return saved
    end)
    if ok then tweak.crosshair_original = original else tweak.can_crosshair = false end
end

-- Installs the hooks the saved settings need. Called once at start and after each change.
function tweak.refresh()
    if cfg.aspect > 1.001 then tweak.hook_aspect() end
    if cfg.crosshair ~= CROSSHAIR_OFF then tweak.hook_crosshair() end
end

-- Values the game may reset on its own are written every frame while their option is on.
function tweak.tick()
    if cfg.sensitivityOn and tweak.can_sensitivity then
        game.AIMWEAPON_STICK_SENS = 0.001 + cfg.sensitivity / 3000
    end
    if tweak.can_draw_distance then
        local rw = samemory.camera.pRwCamera
        if rw == nil then return end -- no RenderWare camera yet (NULL pointer)
        if cfg.drawDistanceOn then
            if not tweak.game_far_plane then tweak.game_far_plane = rw.farplane end
            rw.farplane = cfg.drawDistance
        elseif tweak.game_far_plane then
            rw.farplane = tweak.game_far_plane
            tweak.game_far_plane = nil
        end
    end
end

function tweak.restore()
    if tweak.can_draw_distance and tweak.game_far_plane then
        local rw = samemory.camera.pRwCamera
        if rw ~= nil then rw.farplane = tweak.game_far_plane end
    end
    -- Take the hooks out so a reload does not leave the game calling into a closed script.
    for _, original in ipairs({ tweak.aspect_original, tweak.crosshair_original }) do
        if original and type(original.stop) == "function" then pcall(original.stop, original) end
    end
end

--[[ Server events ]]-----------------------------------------------------------------------------

if has_events then
    function sampev.onSendBulletSync(data)
        if data.target then
            fx.last_shot = { x = data.target.x, y = data.target.y, z = data.target.z, time = os.clock() }
        end
        local key = WEAPON_SOUND[data.weaponId]
        if cfg.sounds and cfg.ownShots and key then audio.play(key, cfg.weaponVolume) end
    end

    function sampev.onBulletSync(player_id, data)
        local key = WEAPON_SOUND[data.weaponId]
        if not (cfg.sounds and cfg.enemyShots and key) then return end
        local found, ped = sampGetCharHandleBySampPlayerId(player_id)
        if not found or not doesCharExist(ped) then return end
        local px, py, pz = getCharCoordinates(PLAYER_PED)
        local ex, ey, ez = getCharCoordinates(ped)
        audio.play(key, cfg.weaponVolume * audio.falloff(getDistanceBetweenCoords3d(px, py, pz, ex, ey, ez)))
    end

    function sampev.onSendGiveDamage(player_id, damage, weapon)
        if weapon >= 22 and weapon <= 34 and (cfg.hitMarker or cfg.damageNumbers) then
            fx.add(player_id, damage)
        end
        fx.last_shot = nil
        if cfg.sounds and cfg.hitSound then audio.play("hit", cfg.hitVolume) end
    end

    function sampev.onSendTakeDamage()
        if cfg.sounds and cfg.painSound then audio.play("pain", cfg.painVolume) end
    end

    function sampev.onSetWeather(weather)
        world.server_weather = weather
        if cfg.weather >= 0 then return false end
    end

    function sampev.onSetPlayerTime(hour, minute)
        world.server_hour, world.server_minute = hour, minute
        if cfg.hour >= 0 then return false end
    end

    function sampev.onSetWorldTime(hour)
        world.server_hour, world.server_minute = hour, 0
        if cfg.hour >= 0 then return false end
    end

    function sampev.onServerMessage()
        if chat.muted then return false end
    end
end

--[[ Chat commands ]]-----------------------------------------------------------------------------

local open_menu = function() end -- replaced once the interface is built

local cmd = { registered = {} }

function cmd.valid(text)
    return type(text) == "string" and text:match("^/[%w_%-]+$") ~= nil
end

local function sound_command(key)
    return function(argument)
        local group = audio.by_key[key]
        local _, current = audio.selected(key)
        local pick = tonumber((argument or ""):match("%d+"))
        if #group.files == 0 then
            say("No " .. group.label .. " sounds yet. Put mp3 files in " .. CHAT_MUTED .. "samobile/genrl/" .. group.folder .. "{FFFFFF}.")
        elseif pick and audio.choose(key, pick) then
            say(group.label .. " sound: " .. CHAT_VALUE .. pick .. "{FFFFFF} (" .. group.files[pick].name .. ")")
        else
            say("Usage: " .. CHAT_VALUE .. cfg.commands[key] .. " [1-" .. #group.files .. "]{FFFFFF}. Now: " .. CHAT_VALUE .. current)
        end
    end
end

cmd.list = {
    { key = "menu", label = "Open the menu", run = function() open_menu() end },
    { key = "weather", label = "Lock the weather [0-45]", run = function(argument)
        local id = tonumber(argument)
        if not id or id < 0 or id > 45 then
            say("Usage: " .. CHAT_VALUE .. cfg.commands.weather .. " [0-45]{FFFFFF}. Now: " .. CHAT_VALUE .. (cfg.weather >= 0 and cfg.weather or "server"))
            return
        end
        world.lock_weather(math.floor(id))
        say("Weather locked to " .. CHAT_VALUE .. cfg.weather .. "{FFFFFF}.")
    end },
    { key = "time", label = "Lock the time [hour] [minute]", run = function(argument)
        local hour, minute = (argument or ""):match("^%s*(%d+)%s*[:%s]?%s*(%d*)")
        hour, minute = tonumber(hour), tonumber(minute) or 0
        if not hour or hour > 23 or minute > 59 then
            local now = cfg.hour >= 0 and string.format("%02d:%02d", cfg.hour, cfg.minute) or "server"
            say("Usage: " .. CHAT_VALUE .. cfg.commands.time .. " [0-23] [0-59]{FFFFFF}. Now: " .. CHAT_VALUE .. now)
            return
        end
        world.lock_time(hour, minute)
        say(string.format("Time locked to " .. CHAT_VALUE .. "%02d:%02d{FFFFFF}.", hour, minute))
    end },
    { key = "resetWeather", label = "Follow the server's weather", run = function()
        world.release_weather()
        say("Weather follows the server again.")
    end },
    { key = "resetTime", label = "Follow the server's time", run = function()
        world.release_time()
        say("Time follows the server again.")
    end },
    { key = "clearChat", label = "Clear the chat", run = function() chat.clear() end },
    { key = "toggleChat", label = "Hide or show server messages", run = function() chat.toggle_mute() end },
    { key = "reconnect", label = "Reconnect [seconds]", run = function(argument) net.reconnect(argument) end },
    { key = "sounds", label = "Combat sounds on or off", run = function()
        cfg.sounds = not cfg.sounds
        config.save()
        say("Combat sounds " .. CHAT_VALUE .. (cfg.sounds and "on" or "off") .. "{FFFFFF}.")
    end },
}
for _, group in ipairs(audio.groups) do
    cmd.list[#cmd.list + 1] = { key = group.key, label = group.label .. " sound [number]", run = sound_command(group.key) }
end

function cmd.register_all()
    for _, name in ipairs(cmd.registered) do sampUnregisterChatCommand(name) end
    cmd.registered = {}
    for _, entry in ipairs(cmd.list) do
        local text = cfg.commands[entry.key]
        if cmd.valid(text) then
            local name = text:sub(2)
            sampRegisterChatCommand(name, entry.run)
            cmd.registered[#cmd.registered + 1] = name
        end
    end
end

--[[ Interface ]]---------------------------------------------------------------------------------
-- A centred card with the logo on top, a pill tab strip under it and the page below.
-- Pages are stacks of rounded cards; a drag on empty space or text scrolls the page.

local LOGO_PNG = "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"

local function decode_base64(data)
    local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local lookup = {}
    for index = 1, #alphabet do lookup[alphabet:byte(index)] = index - 1 end
    local out, bits, count = {}, 0, 0
    for index = 1, #data do
        local value = lookup[data:byte(index)]
        if value then
            bits = bits * 64 + value
            count = count + 6
            if count >= 8 then
                count = count - 8
                local divisor = 2 ^ count
                out[#out + 1] = string.char(math.floor(bits / divisor) % 256)
                bits = bits % divisor
            end
        end
    end
    return table.concat(out)
end

if has_imgui then
    local V2, V4 = imgui.ImVec2, imgui.ImVec4

    local ui = {
        open = imgui.new.bool(false),
        tab = 1,
        drag = nil,     -- touch scroll in progress
        knobs = {},     -- switch animation state
        peek = false,   -- a crosshair slider is being dragged
        cards = {},     -- card heights from the last frame
        inputs = {},    -- command text buffers
        width = 0,      -- usable width inside the current card
        logo = nil,
        logo_bytes = nil,
    }
    local float_box = imgui.new.float(0)
    local int_box = imgui.new.int(0)
    local color_box = imgui.new.float[4](0, 0, 0, 0)

    local function theme() return THEMES[cfg.theme] or THEMES[1] end
    local function rgba(rgb, alpha) return V4(rgb[1], rgb[2], rgb[3], alpha or 1) end
    local function u32(vec) return imgui.GetColorU32Vec4(vec) end
    local function glyph(name) return has_icons and fa[name] or nil end
    local function with_icon(name, text)
        local g = glyph(name)
        return g and (g .. "  " .. text) or text
    end

    local function scale()
        local _, height = getScreenResolution()
        return math.max(1, height / 720) * cfg.menuScale
    end

    local function paint()
        local t = theme()
        local base = t.base
        local colors = imgui.GetStyle().Colors
        local C = imgui.Col
        colors[C.WindowBg] = rgba(base, 0.97)
        colors[C.ChildBg] = V4(0, 0, 0, 0)
        colors[C.PopupBg] = V4(base[1] + 0.03, base[2] + 0.03, base[3] + 0.03, 0.99)
        colors[C.Border] = V4(1, 1, 1, 0.08)
        colors[C.Separator] = V4(1, 1, 1, 0.06)
        colors[C.FrameBg] = V4(1, 1, 1, 0.07)
        colors[C.FrameBgHovered] = V4(1, 1, 1, 0.10)
        colors[C.FrameBgActive] = V4(1, 1, 1, 0.13)
        colors[C.SliderGrab] = rgba(t.accent)
        colors[C.SliderGrabActive] = rgba(t.accent, 0.8)
        colors[C.CheckMark] = rgba(t.accent)
        colors[C.Button] = V4(1, 1, 1, 0.08)
        colors[C.ButtonHovered] = V4(1, 1, 1, 0.12)
        colors[C.ButtonActive] = V4(1, 1, 1, 0.16)
        colors[C.Header] = rgba(t.accent, 0.25)
        colors[C.HeaderHovered] = rgba(t.accent, 0.33)
        colors[C.HeaderActive] = rgba(t.accent, 0.42)
        colors[C.ScrollbarBg] = V4(0, 0, 0, 0)
        colors[C.ScrollbarGrab] = V4(1, 1, 1, 0.12)
        colors[C.ScrollbarGrabHovered] = V4(1, 1, 1, 0.18)
        colors[C.ScrollbarGrabActive] = rgba(t.accent, 0.6)
        colors[C.Text] = V4(0.95, 0.95, 0.96, 1)
        colors[C.TextDisabled] = V4(0.60, 0.60, 0.64, 1)
        colors[C.TextSelectedBg] = rgba(t.accent, 0.35)
    end

    imgui.OnInitialize(function()
        imgui.GetIO().IniFilename = nil
        if has_icons and fa.Init then pcall(fa.Init, 14) end
        ui.logo_bytes = decode_base64(LOGO_PNG)
        local ok, texture = pcall(imgui.CreateTextureFromFileInMemory, ui.logo_bytes, #ui.logo_bytes)
        if ok then ui.logo = texture end
        local style = imgui.GetStyle()
        style.WindowRounding = 20
        style.ChildRounding = 0
        style.FrameRounding = 10
        style.PopupRounding = 12
        style.GrabRounding = 10
        style.ScrollbarRounding = 10
        style.WindowBorderSize = 0
        style.FrameBorderSize = 0
        style.WindowPadding = V2(0, 0)
        style.FramePadding = V2(12, 9)
        style.ItemSpacing = V2(10, 10)
        style.ItemInnerSpacing = V2(8, 6)
        style.ScrollbarSize = 8
        style.GrabMinSize = 22
        paint()
    end)

    --[[ Building blocks ]]-----------------------------------------------------------------------

    local function note(text)
        imgui.PushTextWrapPos(imgui.GetCursorPosX() + ui.width)
        imgui.TextDisabled(text)
        imgui.PopTextWrapPos()
    end

    -- A rounded panel. Its surface is drawn from last frame's height so it sits behind the
    -- content without draw-list channels; the first frame after a change shows it a frame late.
    local function card(id, title, body)
        local s = scale()
        local pad = 16 * s
        local draw = imgui.GetWindowDrawList()
        local x0, y0 = imgui.GetCursorPosX(), imgui.GetCursorPosY()
        local top = imgui.GetCursorScreenPos()
        local width = imgui.GetContentRegionAvail().x
        local height = ui.cards[id]
        if height then
            draw:AddRectFilled(top, V2(top.x + width, top.y + height), u32(V4(1, 1, 1, 0.04)), 16 * s)
        end
        imgui.SetCursorPos(V2(x0 + pad, y0 + pad))
        local outer = ui.width
        ui.width = width - pad * 2
        imgui.BeginGroup()
        if title then
            imgui.TextColored(rgba(theme().accent), title)
        end
        body()
        imgui.EndGroup()
        ui.width = outer
        ui.cards[id] = imgui.GetItemRectMax().y - top.y + pad
        imgui.SetCursorPos(V2(x0, y0 + ui.cards[id] + 12 * s))
        imgui.Dummy(V2(0, 0))
    end

    -- Label (and optional note) on the left, a control on the right.
    local function row(label, detail, control_width, control)
        local s = scale()
        local x, y = imgui.GetCursorPosX(), imgui.GetCursorPosY()
        imgui.BeginGroup()
        imgui.PushTextWrapPos(x + ui.width - control_width - 14 * s)
        imgui.Text(label)
        if detail and detail ~= "" then imgui.TextDisabled(detail) end
        imgui.PopTextWrapPos()
        imgui.EndGroup()
        local text_height = imgui.GetItemRectSize().y
        local frame_height = imgui.GetFrameHeight()
        imgui.SetCursorPos(V2(x + ui.width - control_width, y + math.max(0, (text_height - frame_height) / 2)))
        control()
        local next_y = y + math.max(text_height, frame_height) + imgui.GetStyle().ItemSpacing.y
        imgui.SetCursorPos(V2(x, math.max(imgui.GetCursorPosY(), next_y)))
    end

    -- An animated switch; returns true when tapped.
    local function switch(id, on)
        local s = scale()
        local width, height = 48 * s, 28 * s
        local at = imgui.GetCursorScreenPos()
        local tapped = imgui.InvisibleButton(id, V2(width, height))
        local goal = on and 1 or 0
        local k = ui.knobs[id] or goal
        k = k + (goal - k) * math.min(1, imgui.GetIO().DeltaTime * 14)
        ui.knobs[id] = k
        local t = theme()
        local off = V4(1, 1, 1, 0.14)
        local track = V4(off.x + (t.accent[1] - off.x) * k, off.y + (t.accent[2] - off.y) * k,
            off.z + (t.accent[3] - off.z) * k, off.w + (1 - off.w) * k)
        local draw = imgui.GetWindowDrawList()
        draw:AddRectFilled(at, V2(at.x + width, at.y + height), u32(track), height / 2)
        local knob_x = at.x + height / 2 + (width - height) * k
        draw:AddCircleFilled(V2(knob_x, at.y + height / 2), height / 2 - 4 * s, u32(V4(1, 1, 1, 1)), 24)
        return tapped
    end

    local function toggle(id, label, detail, on, on_change)
        row(label, detail, 48 * scale(), function()
            if switch("##" .. id, on) then on_change(not on) end
        end)
    end

    local function option(id, label, detail, key)
        toggle(id, label, detail, cfg[key], function(value)
            cfg[key] = value
            config.save()
        end)
    end

    local function slider(label, key, low, high, format, whole, on_change)
        imgui.Text(label)
        imgui.PushItemWidth(ui.width)
        local changed
        if whole then
            int_box[0] = cfg[key]
            changed = imgui.SliderInt("##" .. key, int_box, low, high, format)
            if changed then cfg[key] = int_box[0] end
        else
            float_box[0] = cfg[key]
            changed = imgui.SliderFloat("##" .. key, float_box, low, high, format)
            if changed then cfg[key] = float_box[0] end
        end
        local released = imgui.IsItemDeactivatedAfterEdit()
        imgui.PopItemWidth()
        if changed and on_change then on_change(cfg[key]) end
        if released then config.save() end
    end

    local function color_picker(label, key)
        row(label, nil, imgui.GetFrameHeight(), function()
            local c = cfg[key]
            color_box[0], color_box[1], color_box[2], color_box[3] = c[1], c[2], c[3], c[4]
            if imgui.ColorEdit4("##" .. key, color_box, imgui.ColorEditFlags.NoInputs + imgui.ColorEditFlags.NoLabel) then
                cfg[key] = { color_box[0], color_box[1], color_box[2], color_box[3] }
            end
            if imgui.IsItemDeactivatedAfterEdit() then config.save() end
        end)
    end

    local function button(label, width, primary)
        local s = scale()
        local pushed = 0
        if primary then
            local t = theme()
            imgui.PushStyleColor(imgui.Col.Button, rgba(t.accent))
            imgui.PushStyleColor(imgui.Col.ButtonHovered, rgba(t.accent, 0.88))
            imgui.PushStyleColor(imgui.Col.ButtonActive, rgba(t.accent, 0.75))
            imgui.PushStyleColor(imgui.Col.Text, rgba(t.ink))
            pushed = 4
        end
        local tapped = imgui.Button(label, V2(width or 0, 40 * s))
        if pushed > 0 then imgui.PopStyleColor(pushed) end
        return tapped
    end

    --[[ Pages ]]---------------------------------------------------------------------------------

    local function page_combat()
        card("marker", "Hit marker", function()
            option("marker", "Show hit marker", "A cross where your bullet landed on a player.", "hitMarker")
            if cfg.hitMarker then color_picker("Marker colour", "hitMarkerColor") end
        end)
        card("numbers", "Damage numbers", function()
            option("numbers", "Show damage numbers", "The damage you dealt floats up from the hit.", "damageNumbers")
            if cfg.damageNumbers then color_picker("Number colour", "damageColor") end
        end)
    end

    local function sound_picker(group)
        local file, index = audio.selected(group.key)
        local preview = file and (index .. ". " .. file.name) or "No files"
        local width = math.min(260 * scale(), ui.width * 0.55)
        row(group.label, cfg.commands[group.key], width, function()
            imgui.PushItemWidth(width)
            if imgui.BeginCombo("##pick_" .. group.key, preview) then
                for position, entry in ipairs(group.files) do
                    if imgui.Selectable(position .. ". " .. entry.name, position == index) then
                        audio.choose(group.key, position)
                    end
                end
                imgui.EndCombo()
            end
            imgui.PopItemWidth()
        end)
    end

    local function page_sounds()
        card("sounds", nil, function()
            option("sounds", "Custom combat sounds", "Play your own mp3 files for guns, hits and pain.", "sounds")
            if not cfg.sounds then
                note("Sound packs go in monetloader/samobile/genrl, one folder each: 9mm, Deagle, Shotgun, Edc, Smg, MP5, AK-47, M4, Rifle, Sniper, Hits and Pain. Packs in gamefixer/genrl work too.")
            end
        end)
        if not cfg.sounds then return end
        card("triggers", "Play a sound for", function()
            option("own", "Your shots", nil, "ownShots")
            option("enemy", "Other players' shots", "Quieter the further away they are.", "enemyShots")
            option("hit", "Hitting someone", nil, "hitSound")
            option("pain", "Taking damage", nil, "painSound")
        end)
        card("volume", "Volume", function()
            slider("Guns", "weaponVolume", 0, 1, "%.2f")
            slider("Hit", "hitVolume", 0, 1, "%.2f")
            slider("Pain", "painVolume", 0, 1, "%.2f")
        end)
        card("packs", "Sounds", function()
            if audio.found == 0 then
                note("No sound files yet. Add mp3 files to monetloader/samobile/genrl/<weapon>, then tap Rescan.")
            else
                note("Picking a sound plays it once. The grey text is its chat command.")
                for _, group in ipairs(audio.groups) do sound_picker(group) end
            end
            if button(with_icon("ROTATE_RIGHT", "Rescan folders")) then audio.scan() end
        end)
    end

    local function page_world()
        card("weather", "Weather", function()
            toggle("weather", "Lock the weather", "Only you see it. The server can't change it while this is on.", cfg.weather >= 0, function(on)
                if on then world.lock_weather(world.server_weather or 1) else world.release_weather() end
            end)
            if cfg.weather >= 0 then
                slider("Weather ID", "weather", 0, 45, "%d", true, function(id) forceWeatherNow(id) end)
            end
        end)
        card("time", "Time", function()
            toggle("time", "Lock the time", "Keep the clock at a time of your choice.", cfg.hour >= 0, function(on)
                if on then world.lock_time(world.server_hour or 12, world.server_hour and world.server_minute or 0) else world.release_time() end
            end)
            if cfg.hour >= 0 then
                local apply = function() setTimeOfDay(cfg.hour, cfg.minute) end
                slider("Hour", "hour", 0, 23, "%02d h", true, apply)
                slider("Minute", "minute", 0, 59, "%02d min", true, apply)
            end
        end)
    end

    local function unavailable(what)
        note(what .. " is not available: this MonetLoader build is missing the library it needs.")
    end

    -- A row of equal buttons; returns the index tapped, if any.
    local function choice(id, labels, current)
        local s = scale()
        local gap = imgui.GetStyle().ItemSpacing.x
        local width = (ui.width - gap * (#labels - 1)) / #labels
        local picked
        for index, label in ipairs(labels) do
            if index > 1 then imgui.SameLine(0, gap) end
            if button(label .. "##" .. id .. index, width, index == current) then picked = index end
        end
        return picked
    end

    -- Slider with fine -/+ steps. Dragging it fades the menu so the crosshair stays visible.
    local function fine_slider(label, key, low, high, step)
        local s = scale()
        local gap = imgui.GetStyle().ItemSpacing.x
        local small = 48 * s
        imgui.Text(label)
        imgui.PushItemWidth(ui.width - small * 2 - gap * 2)
        float_box[0] = cfg[key]
        if imgui.SliderFloat("##" .. key, float_box, low, high, "%.3f") then cfg[key] = float_box[0] end
        if imgui.IsItemActive() then ui.peek = true end
        if imgui.IsItemDeactivatedAfterEdit() then config.save() end
        imgui.PopItemWidth()
        imgui.SameLine(0, gap)
        if imgui.Button((glyph("MINUS") or "-") .. "##less_" .. key, V2(small, imgui.GetFrameHeight())) then
            cfg[key] = math.max(low, cfg[key] - step)
            config.save()
        end
        imgui.SameLine(0, gap)
        if imgui.Button((glyph("PLUS") or "+") .. "##more_" .. key, V2(small, imgui.GetFrameHeight())) then
            cfg[key] = math.min(high, cfg[key] + step)
            config.save()
        end
    end

    local function page_camera()
        card("fov", "Field of view", function()
            slider("Field of view", "fov", 70, 120, cfg.fov <= 70 and "Default (70)" or "%.0f")
            note("70 is the game's normal view. The sniper scope still zooms.")
        end)
        card("aspect", "Aspect ratio", function()
            if not tweak.can_aspect then unavailable("Aspect ratio") return end
            slider("Stretch", "aspect", 1, 3, cfg.aspect <= 1.001 and "Default" or "%.1f", false, function()
                tweak.refresh()
            end)
            note("Default leaves it to the game. While changed, it overrides the game's own setting.")
        end)
        card("sensitivity", "Aim sensitivity", function()
            if not tweak.can_sensitivity then unavailable("Aim sensitivity") return end
            option("sensitivity", "Use this sensitivity", "Overrides the game's own sensitivity while on.", "sensitivityOn")
            if cfg.sensitivityOn then slider("Sensitivity", "sensitivity", 0, 100, "%.0f") end
        end)
        card("crosshair", "Crosshair position", function()
            if not tweak.can_crosshair then unavailable("Crosshair position") return end
            local picked = choice("crosshair", { "Game", "Auto", "Custom" }, cfg.crosshair + 1)
            if picked then
                cfg.crosshair = picked - 1
                config.save()
                tweak.refresh()
            end
            if cfg.crosshair == CROSSHAIR_OFF then
                note("The game places the crosshair.")
            elseif cfg.crosshair == CROSSHAIR_AUTO then
                note("Moves the crosshair to match the aspect ratio above.")
            else
                note("Drag a slider and the menu fades so you can line it up.")
                fine_slider("Horizontal", "crosshairX", 0.371, 0.671, 0.001)
                fine_slider("Vertical", "crosshairY", 0.285, 0.585, 0.001)
                if button("Back to default position") then
                    cfg.crosshairX, cfg.crosshairY = GAME_CROSSHAIR_X, GAME_CROSSHAIR_Y
                    config.save()
                end
            end
        end)
    end

    local function page_performance()
        card("distance", "Draw distance", function()
            if not tweak.can_draw_distance then unavailable("Draw distance") return end
            option("distance", "Limit draw distance", "A shorter distance draws less of the city and raises FPS. Overrides the game's own setting while on.", "drawDistanceOn")
            if cfg.drawDistanceOn then slider("Distance", "drawDistance", 50, 900, "%.0f m") end
        end)
    end

    local function page_chat()
        local s = scale()
        card("chat", "Chat", function()
            toggle("muted", "Hide server messages", "Until you turn it back on or the script reloads.", chat.muted, function() chat.toggle_mute() end)
            row("Clear the chat", "Pushes old messages out of view.", 130 * s, function()
                if button("Clear", 130 * s) then chat.clear() end
            end)
        end)
        card("connection", "Connection", function()
            slider("Wait before reconnecting", "reconnectDelay", 0, 30, cfg.reconnectDelay == 0 and "Right away" or "%d s", true)
            row("Reconnect", "Leave and join this server again.", 130 * s, function()
                if button("Reconnect", 130 * s, true) then
                    ui.open[0] = false
                    net.reconnect(cfg.reconnectDelay)
                end
            end)
        end)
    end

    local function page_commands()
        card("commands", "Chat commands", function()
            note("Rename any command. It has to start with / and have no spaces.")
            local width = math.min(200 * scale(), ui.width * 0.45)
            for _, entry in ipairs(cmd.list) do
                local buffer = ui.inputs[entry.key]
                if not buffer then
                    buffer = imgui.new.char[48](cfg.commands[entry.key] or "")
                    ui.inputs[entry.key] = buffer
                end
                local valid = cmd.valid(ffi.string(buffer))
                row(entry.label, (not valid) and "Start with / and leave out spaces." or nil, width, function()
                    imgui.PushItemWidth(width)
                    if not valid then imgui.PushStyleColor(imgui.Col.FrameBg, V4(0.8, 0.15, 0.18, 0.35)) end
                    imgui.InputText("##cmd_" .. entry.key, buffer, ffi.sizeof(buffer))
                    if not valid then imgui.PopStyleColor() end
                    imgui.PopItemWidth()
                    if imgui.IsItemDeactivatedAfterEdit() then
                        local text = ffi.string(buffer)
                        if cmd.valid(text) then
                            cfg.commands[entry.key] = text
                            config.save()
                            cmd.register_all()
                        end
                    end
                end)
            end
            if button(with_icon("ROTATE_RIGHT", "Restore default commands")) then
                cfg.commands = config.copy(DEFAULTS.commands)
                ui.inputs = {}
                config.save()
                cmd.register_all()
            end
        end)
    end

    local function theme_tiles()
        local s = scale()
        local tile_w, tile_h, gap = 132 * s, 58 * s, 10 * s
        local per_row = math.max(1, math.floor((ui.width + gap) / (tile_w + gap)))
        local draw = imgui.GetWindowDrawList()
        for index, t in ipairs(THEMES) do
            if (index - 1) % per_row ~= 0 then imgui.SameLine(0, gap) end
            local at = imgui.GetCursorScreenPos()
            if imgui.InvisibleButton("##theme" .. index, V2(tile_w, tile_h)) then
                cfg.theme = index
                config.save()
                paint()
            end
            local far = V2(at.x + tile_w, at.y + tile_h)
            draw:AddRectFilled(at, far, u32(rgba(t.base)), 12 * s)
            draw:AddCircleFilled(V2(at.x + 22 * s, at.y + tile_h / 2), 10 * s, u32(rgba(t.accent)), 24)
            draw:AddText(V2(at.x + 40 * s, at.y + (tile_h - imgui.GetFontSize()) / 2), u32(V4(0.95, 0.95, 0.96, 1)), t.name)
            if cfg.theme == index then
                draw:AddRect(at, far, u32(rgba(t.accent)), 12 * s, 15, 2 * s)
            end
        end
    end

    local function page_settings()
        card("theme", "Theme", theme_tiles)
        card("menu", "Menu", function()
            slider("Size", "menuScale", 0.7, 1.4, "%.2f")
            slider("Opacity", "menuOpacity", 0.4, 1, "%.2f")
            option("swipe", "Swipe the radar to open", "Swipe right on the minimap to open or close this menu.", "radarSwipe")
            note("Or type " .. cfg.commands.menu .. " in chat.")
        end)
        card("script", "Script", function()
            if button(with_icon("ROTATE_RIGHT", "Reload script")) then thisScript():reload() end
            imgui.SameLine()
            if button("Reset all settings") then
                cfg = config.copy(DEFAULTS)
                ui.inputs = {}
                config.save()
                paint()
                cmd.register_all()
                tweak.refresh()
            end
            imgui.TextDisabled("SA Mobile Tools " .. VERSION)
        end)
    end

    local PAGES = {
        { name = "Combat",   icon = "CROSSHAIRS",  draw = page_combat },
        { name = "Sounds",   icon = "VOLUME_HIGH", draw = page_sounds },
        { name = "World",    icon = "CLOUD_SUN",   draw = page_world },
        { name = "Camera",   icon = "CAMERA",      draw = page_camera },
        { name = "Boost FPS", icon = "ROCKET",     draw = page_performance },
        { name = "Chat",     icon = "COMMENTS",    draw = page_chat },
        { name = "Commands", icon = "TERMINAL",    draw = page_commands },
        { name = "Settings", icon = "GEAR",        draw = page_settings },
    }

    --[[ Window ]]--------------------------------------------------------------------------------

    -- Pill tabs. Labels shrink to their icon when the screen is too narrow for both.
    local function tab_strip(x, y, width, height)
        local s = scale()
        local t = theme()
        local draw = imgui.GetWindowDrawList()
        imgui.SetCursorPos(V2(x, y))
        local origin = imgui.GetCursorScreenPos()
        draw:AddRectFilled(origin, V2(origin.x + width, origin.y + height), u32(V4(1, 1, 1, 0.05)), height / 2)
        local inset = 4 * s
        local tab_width = (width - inset * 2) / #PAGES
        local tab_height = height - inset * 2
        for index, page in ipairs(PAGES) do
            imgui.SetCursorPos(V2(x + inset + (index - 1) * tab_width, y + inset))
            local at = imgui.GetCursorScreenPos()
            if imgui.InvisibleButton("##tab" .. index, V2(tab_width, tab_height)) and ui.tab ~= index then
                ui.tab = index
                ui.drag = nil
            end
            local active = ui.tab == index
            if active then
                draw:AddRectFilled(at, V2(at.x + tab_width, at.y + tab_height), u32(rgba(t.accent)), tab_height / 2)
            end
            local g = glyph(page.icon)
            local text = g and (g .. "  " .. page.name) or page.name
            if g and imgui.CalcTextSize(text).x > tab_width - 12 * s then text = g end
            local size = imgui.CalcTextSize(text)
            local ink = active and rgba(t.ink) or V4(0.72, 0.72, 0.76, 1)
            draw:AddText(V2(at.x + (tab_width - size.x) / 2, at.y + (tab_height - size.y) / 2), u32(ink), text)
        end
    end

    local function header(margin, window_width)
        local s = scale()
        local draw = imgui.GetWindowDrawList()
        local logo_h = 40 * s
        local logo_w = logo_h * 98 / 112
        imgui.SetCursorPos(V2(margin, margin))
        local at = imgui.GetCursorScreenPos()
        if ui.logo then
            draw:AddImage(ui.logo, at, V2(at.x + logo_w, at.y + logo_h))
        else
            draw:AddRectFilled(at, V2(at.x + logo_w, at.y + logo_h), u32(rgba(theme().accent)), 10 * s)
        end
        local line = imgui.GetTextLineHeight()
        imgui.SetCursorPos(V2(margin + logo_w + 12 * s, margin + math.max(0, (logo_h - line * 2 - 2 * s) / 2)))
        imgui.BeginGroup()
        imgui.Text("SA Mobile Tools")
        imgui.TextDisabled("Version " .. VERSION)
        imgui.EndGroup()

        local size = 40 * s
        imgui.SetCursorPos(V2(window_width - margin - size, margin))
        local close_at = imgui.GetCursorScreenPos()
        if imgui.InvisibleButton("##close", V2(size, size)) then ui.open[0] = false end
        local center = V2(close_at.x + size / 2, close_at.y + size / 2)
        draw:AddCircleFilled(center, size / 2, u32(V4(1, 1, 1, imgui.IsItemHovered() and 0.12 or 0.07)), 32)
        local mark = glyph("XMARK") or "X"
        local mark_size = imgui.CalcTextSize(mark)
        draw:AddText(V2(center.x - mark_size.x / 2, center.y - mark_size.y / 2), u32(V4(0.9, 0.9, 0.92, 1)), mark)
        return logo_h
    end

    -- Touch scrolling: a drag that starts on text or empty space moves the page.
    local function touch_scroll()
        local mouse = imgui.GetIO().MousePos
        if imgui.IsMouseClicked(0) then
            ui.drag = (imgui.IsWindowHovered() and not imgui.IsAnyItemHovered()) and { y = mouse.y, scroll = imgui.GetScrollY() } or nil
        end
        if ui.drag and imgui.IsMouseDown(0) then
            imgui.SetScrollY(ui.drag.scroll - (mouse.y - ui.drag.y))
        elseif not imgui.IsMouseDown(0) then
            ui.drag = nil
        end
    end

    imgui.OnFrame(function() return ui.open[0] end, function()
        local screen_w, screen_h = getScreenResolution()
        local s = scale()
        imgui.GetIO().FontGlobalScale = s
        imgui.GetStyle().Alpha = ui.peek and 0.05 or cfg.menuOpacity
        ui.peek = false
        local width = math.min(900 * s, screen_w * 0.94)
        local height = math.min(580 * s, screen_h * 0.9)
        imgui.SetNextWindowPos(V2(screen_w / 2, screen_h / 2), imgui.Cond.Always, V2(0.5, 0.5))
        imgui.SetNextWindowSize(V2(width, height), imgui.Cond.Always)
        local flags = imgui.WindowFlags.NoTitleBar + imgui.WindowFlags.NoResize + imgui.WindowFlags.NoCollapse
            + imgui.WindowFlags.NoScrollbar + imgui.WindowFlags.NoMove + imgui.WindowFlags.NoScrollWithMouse
        if imgui.Begin("##samobile_tools", ui.open, flags) then
            local margin = 20 * s
            local logo_h = header(margin, width)
            local tabs_y = margin + logo_h + 16 * s
            local tabs_h = 48 * s
            tab_strip(margin, tabs_y, width - margin * 2, tabs_h)
            local page_y = tabs_y + tabs_h + 14 * s
            imgui.SetCursorPos(V2(margin, page_y))
            imgui.BeginChild("##page", V2(width - margin * 2, height - page_y - margin / 2), false)
            ui.width = imgui.GetContentRegionAvail().x
            PAGES[ui.tab].draw()
            imgui.Dummy(V2(0, 8 * s))
            touch_scroll()
            imgui.EndChild()
        end
        imgui.End()
    end)

    -- Hit markers and damage numbers, drawn over the game without a cursor.
    local overlay = imgui.OnFrame(function() return #fx.hits > 0 end, function()
        local now = os.clock()
        local draw = imgui.GetBackgroundDrawList()
        local _, screen_h = getScreenResolution()
        local unit = math.max(1, screen_h / 720)
        local arm = 9 * unit
        for index = #fx.hits, 1, -1 do
            local hit = fx.hits[index]
            hit.started = hit.started or now
            local age = now - hit.started
            if age > math.max(MARKER_TIME, NUMBER_TIME) then
                table.remove(fx.hits, index)
            elseif isPointOnScreen(hit.x, hit.y, hit.z, 0.5) then
                local sx, sy = convert3DCoordsToScreen(hit.x, hit.y, hit.z)
                if cfg.hitMarker and age < MARKER_TIME then
                    local c = cfg.hitMarkerColor
                    local color = u32(V4(c[1], c[2], c[3], c[4] * (1 - age / MARKER_TIME)))
                    local gap = arm / 3
                    draw:AddLine(V2(sx - arm, sy - arm), V2(sx - gap, sy - gap), color, 2.5)
                    draw:AddLine(V2(sx + arm, sy - arm), V2(sx + gap, sy - gap), color, 2.5)
                    draw:AddLine(V2(sx - arm, sy + arm), V2(sx - gap, sy + gap), color, 2.5)
                    draw:AddLine(V2(sx + arm, sy + arm), V2(sx + gap, sy + gap), color, 2.5)
                end
                if cfg.damageNumbers then
                    local progress = age / NUMBER_TIME
                    local c = cfg.damageColor
                    draw:AddTextFontPtr(imgui.GetFont(), imgui.GetFontSize() * 1.4,
                        V2(sx + arm, sy - arm * 2 - progress * 120 * unit),
                        u32(V4(c[1], c[2], c[3], c[4] * (1 - progress))), tostring(hit.damage))
                end
            end
        end
    end)
    overlay.HideCursor = true

    open_menu = function()
        ui.open[0] = not ui.open[0]
        if ui.open[0] then
            ui.inputs = {}
            paint()
        end
    end
end

--[[ Main ]]--------------------------------------------------------------------------------------

function main()
    while not isSampAvailable() do wait(100) end
    if not has_imgui or not has_events then
        say("MonetLoader libraries are missing. Download them in the launcher under Settings > Scripts.")
        return
    end
    for _, folder in ipairs({ DATA_DIR, DATA_DIR .. "/genrl" }) do
        if not doesDirectoryExist(folder) then createDirectory(folder) end
    end
    for _, group in ipairs(audio.groups) do
        local folder = DATA_DIR .. "/genrl/" .. group.folder
        if not doesDirectoryExist(folder) then createDirectory(folder) end
    end
    audio.scan()
    cmd.register_all()
    tweak.refresh()
    while not sampIsLocalPlayerSpawned() do wait(100) end
    say("Ready. Type " .. CHAT_VALUE .. cfg.commands.menu .. "{FFFFFF} or swipe the radar to open the menu.")
    while true do
        wait(0)
        if cfg.radarSwipe and isWidgetSwipedRight(WIDGET_RADAR) then open_menu() end
        world.apply()
        camera.update()
        tweak.tick()
        audio.sweep()
    end
end

function onScriptTerminate(script)
    if script ~= thisScript() then return end
    audio.stop_all()
    camera.restore()
    tweak.restore()
end
