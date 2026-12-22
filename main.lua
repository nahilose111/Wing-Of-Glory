
if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")
local Stats = game:GetService("Stats")

local LP = Players.LocalPlayer
if not LP then warn("[WOG] LocalPlayer missing"); return end
if game.GameId ~= 125223108 then warn("[WOG] Wrong experience:", game.GameId, game.PlaceId); return end

local PlayerScripts = LP:WaitForChild("PlayerScripts")
local ClientCore = PlayerScripts:WaitForChild("ClientCore", 10)
local Framework = ClientCore and ClientCore:WaitForChild("Framework", 10)
local Modules = Framework and Framework:WaitForChild("Modules", 10)
if not Modules then warn("[WOG] Framework modules missing"); return end

local function safeRequire(obj, name)
    if not obj then warn("[WOG] Missing module:", name); return nil end
    local ok, result = pcall(require, obj)
    if not ok then warn("[WOG] Failed require:", name, result); return nil end
    return result
end

local Weapon = safeRequire(Modules:FindFirstChild("Weapon"), "Weapon")
local Controls = safeRequire(Modules:FindFirstChild("Controls"), "Controls")
local CameraModule = safeRequire(Modules:FindFirstChild("Camera"), "Camera")
local Plane = safeRequire(Modules:FindFirstChild("Plane"), "Plane")
local ProjectileCompute = safeRequire(ReplicatedStorage.Shared:FindFirstChild("ProjectileParallelCompute"), "ProjectileParallelCompute")
local ArmamentData = safeRequire(ReplicatedStorage.Assets.Modules.Essentials:FindFirstChild("ArmamentData"), "ArmamentData")

if not (Weapon and Controls and CameraModule and Plane and ProjectileCompute and ArmamentData) then return end
if type(Weapon.new_bullet) ~= "function" then warn("[WOG] Weapon.new_bullet unavailable"); return end
if type(Controls.lock_on_plane) ~= "function" then warn("[WOG] Controls.lock_on_plane unavailable"); return end

local ConditionService
do
    local ok, cs = pcall(require, "ConditionService")
    if ok and type(cs) == "table" then ConditionService = cs
    else
        local ok2, cs2 = pcall(function() return _G.require("ConditionService") end)
        if ok2 and type(cs2) == "table" then ConditionService = cs2 end
    end
end

local ENV = getgenv and getgenv() or _G
if ENV.WOG_TRACER and ENV.WOG_TRACER.Unload then pcall(ENV.WOG_TRACER.Unload) end

-- MODULE 02: DRAWING CORE

local DrawPool = { lines = {}, circles = {}, squares = {}, texts = {} }
local DrawIdx = { lines = 1, circles = 1, squares = 1, texts = 1 }

local function GetLine(from, to, color, thickness, transparency)
    local idx = DrawIdx.lines; DrawIdx.lines = idx + 1
    local obj = DrawPool.lines[idx]
    if not obj then
        local ok, created = pcall(function() return Drawing.new("Line") end)
        if not ok or not created then return nil end
        obj = created; DrawPool.lines[idx] = obj
    end
    obj.From = from; obj.To = to; obj.Color = color; obj.Thickness = thickness; obj.Transparency = transparency; obj.Visible = true
    return obj
end

local function GetCircle(position, radius, color, filled, thickness, transparency)
    local idx = DrawIdx.circles; DrawIdx.circles = idx + 1
    local obj = DrawPool.circles[idx]
    if not obj then
        local ok, created = pcall(function() return Drawing.new("Circle") end)
        if not ok or not created then return nil end
        obj = created; DrawPool.circles[idx] = obj
    end
    obj.Position = position; obj.Radius = radius; obj.Color = color; obj.Filled = filled; obj.Thickness = thickness; obj.Transparency = transparency; obj.Visible = true
    return obj
end

local function GetSquare(position, size, color, filled, thickness, transparency)
    local idx = DrawIdx.squares; DrawIdx.squares = idx + 1
    local obj = DrawPool.squares[idx]
    if not obj then
        local ok, created = pcall(function() return Drawing.new("Square") end)
        if not ok or not created then return nil end
        obj = created; DrawPool.squares[idx] = obj
    end
    obj.Position = position; obj.Size = size; obj.Color = color; obj.Filled = filled; obj.Thickness = thickness; obj.Transparency = transparency; obj.Visible = true
    return obj
end

local function GetText(position, text, color, size, center, outline, transparency)
    local idx = DrawIdx.texts; DrawIdx.texts = idx + 1
    local obj = DrawPool.texts[idx]
    if not obj then
        local ok, created = pcall(function() return Drawing.new("Text") end)
        if not ok or not created then return nil end
        obj = created; DrawPool.texts[idx] = obj
    end
    obj.Position = position; obj.Text = text; obj.Color = color; obj.Size = size
    obj.Center = center; obj.Outline = (outline == nil) and true or outline
    obj.Transparency = (transparency == nil) and 1 or transparency; obj.Visible = true
    return obj
end

local function BeginFrame()
    DrawIdx.lines = 1; DrawIdx.circles = 1; DrawIdx.squares = 1; DrawIdx.texts = 1
end

local function EndFrame()
    for i = DrawIdx.lines, #DrawPool.lines do DrawPool.lines[i].Visible = false end
    for i = DrawIdx.circles, #DrawPool.circles do DrawPool.circles[i].Visible = false end
    for i = DrawIdx.squares, #DrawPool.squares do DrawPool.squares[i].Visible = false end
    for i = DrawIdx.texts, #DrawPool.texts do DrawPool.texts[i].Visible = false end
end

local function RemoveAllDrawings()
    for _, list in pairs(DrawPool) do
        for _, obj in ipairs(list) do pcall(function() if obj and obj.Remove then obj:Remove() end end) end
        table.clear(list)
    end
    DrawIdx.lines = 1; DrawIdx.circles = 1; DrawIdx.squares = 1; DrawIdx.texts = 1
end

local function FormatDistance(m)
    m = math.abs(tonumber(m) or 0)
    if m >= 1000 then return string.format("%.1fk", m / 1000) end
    return string.format("%.0f", m)
end

local function clipSegmentToCamera(p1, p2, cam)
    local cf = cam.CFrame
    local o1 = cf:PointToObjectSpace(p1)
    local o2 = cf:PointToObjectSpace(p2)
    if o1.Z >= -0.2 and o2.Z >= -0.2 then return nil, nil end
    if o1.Z < -0.2 and o2.Z < -0.2 then return p1, p2 end
    local denom = o2.Z - o1.Z
    if math.abs(denom) < 1e-4 then return nil, nil end
    local t = math.clamp((-0.25 - o1.Z) / denom, 0, 1)
    local clipped = cf:PointToWorldSpace(o1:Lerp(o2, t))
    return o1.Z >= -0.2 and clipped or p1, o1.Z >= -0.2 and p2 or clipped
end

-- MODULE 03: CONFIG AND STATE

local Config = {
    SilentAimEnabled = true, PredictionEnabled = true, DynamicFOV = true,
    FOVRadius = 100, MaxDistance = 100000, BallisticCompensation = true,
    TeamCheck = true, VisibilityCheck = false, TargetMode = "Nearest Center",
    HitPart = "Fuselage", TargetHoldTime = 1.25, TargetSwitchCooldown = 0.35, DrawFOV = true,

    -- Bullet Tracer
    TracerEnabled = true, TracerStyle = "Neon",
    TracerColorA = Color3.fromRGB(0, 255, 230),
    TracerColorB = Color3.fromRGB(160, 80, 255),
    TracerImpactEffect = true,
    TracerLifetime = 0.75, TracerThickness = 1.2,
    MaxTracers = 25, TracerTarget = "Local Only",

    -- Hitbox Expander
    MasterHitbox = false, SmartHitbox = false, HitboxDebug = false,
    HitboxMethod = "Scale",
    HitboxScaleMul = 2, HitboxFuselageMul = 2, HitboxWingMul = 2,

    -- Ammo
    InfiniteAmmo = false,

    -- Countermeasures
    AutoFlare = false,

    -- Firesound (triggers with Bullet Tracer)
    FiresoundEnabled = false,
    FiresoundPlaySound = true,
    FiresoundSound = "Hitmarker",
    FiresoundCustomSound = "",
    FiresoundVolume = 1.0,

    -- Plane ESP
    ESPEnabled = true,
    ESPBox = true,
    ESPBoxFill = false,
    ESPBoxStyle = "Corner", -- "Corner", "Box"
    ESPName = true,
    ESPDistance = true,
    ESPSpeed = true,
    ESPMiniArrow = true,
    ESPCount = true,
    ESPPredictionDot = false,
    ESPTracer = false,
    ESPTracerOrigin = "Bottom", -- "Bottom", "Center", "Top"
    ESPTeamCheck = true,
    ESPShowBots = true,
    ESPMaxDistance = 50000,
    ESPColor = Color3.fromRGB(255, 55, 55),
    ESPTeamColor = Color3.fromRGB(80, 220, 120),
    ESPBotColor = Color3.fromRGB(255, 255, 255),

    -- Radar ESP
    ESPRadar = true,
    ESPRadarRange = 15000,
    ESPRadarSize = 115,

    -- World & Camera
    RemoveFogEnabled = false,
    RemoveFogDistance = 50000,
    CameraFOV = 0, -- 0 leaves the game's own FOV alone

    -- HUD
    WatermarkEnabled = true,
    ActiveListEnabled = true,

    AutoApplyConfig = true,
}

local State = {
    Running = true,
    CurrentTarget = nil, CurrentTargetModel = nil,
    LastTargetChange = 0, LastAcquire = 0,
    TargetDistance = math.huge, ScreenDistance = math.huge,
    LastInterceptTime = 0, LastProjectileSpeed = 0, LastTargetSpeed = 0,
    LastPredictedPosition = nil, LastShotDirection = nil, LastAimPoint = nil,
    RedirectedShots = 0, RejectedReason = "None",
    Connections = {}, History = {}, ActiveTracers = {},
    OriginalSizes = setmetatable({}, { __mode = "k" }),
    FOVPosition = nil, FOVRadius = 100, FOVColor = Color3.fromRGB(255, 60, 60),
    FOVAngle = 0, FOVLockBlend = 0,
    CameraPlus = nil,
    LastCameraPlusScan = 0,
    FOVHeld = nil,
    Keybinds = nil,
    LastKeybindsScan = 0,
    OrigKeybindsIsDown = nil,
    FlareUntil = 0,
    LastFlare = 0,
    OrigFogStart = nil, OrigFogEnd = nil,
    OrigAtmoDensity = setmetatable({}, { __mode = "k" }),
    OrigAtmoHaze = setmetatable({}, { __mode = "k" }),

    -- Plane ESP state
    ESPHistory = {},
}

local OriginalNewBullet = Weapon.new_bullet

local ConfigFolder = "WOG_Configs"
pcall(function() if not isfolder(ConfigFolder) then makefolder(ConfigFolder) end end)
local ConfigPath = function(name) return ConfigFolder .. "/" .. name .. ".json" end
local LatestConfigPath = ConfigFolder .. "/latest_config.json"
local LatestNamePath = ConfigFolder .. "/latest_name.txt"

local function SerializeColor(c) return { __type = "Color3", r = c.R, g = c.G, b = c.B } end

local function SerializeConfig()
    local out = {}
    for k, v in pairs(Config) do out[k] = (typeof(v) == "Color3") and SerializeColor(v) or v end
    local ok, json = pcall(function() return HttpService:JSONEncode(out) end)
    if ok then return json end
    return nil
end

local LegacyConfigMap = {
    HitsoundEnabled = "FiresoundEnabled",
    HitsoundPlaySound = "FiresoundPlaySound",
    HitsoundBodySound = "FiresoundSound",
    HitsoundCustomBody = "FiresoundCustomSound",
    HitsoundBodyVolume = "FiresoundVolume",
}

local function DeserializeInto(target, json)
    local ok, data = pcall(function() return HttpService:JSONDecode(json) end)
    if not ok or type(data) ~= "table" then return false end
    for k, v in pairs(data) do
        local key = LegacyConfigMap[k] or k
        if type(v) == "table" and v.__type == "Color3" then target[key] = Color3.new(v.r, v.g, v.b)
        else target[key] = v end
    end
    return true
end

local function SaveLatestConfig(sourceName)
    pcall(function()
        local json = SerializeConfig()
        if json then
            writefile(LatestConfigPath, json)
            if sourceName and sourceName ~= "" then
                writefile(LatestNamePath, tostring(sourceName))
            end
        end
    end)
end

local function LoadLatestConfig()
    local exists = false
    pcall(function() exists = isfile(LatestConfigPath) end)
    if not exists then return false, nil end
    local ok, data = pcall(function() return readfile(LatestConfigPath) end)
    if not ok or not data then return false, nil end
    local success = DeserializeInto(Config, data)
    local lastName = "Latest AutoSave"
    pcall(function()
        if isfile(LatestNamePath) then lastName = readfile(LatestNamePath) end
    end)
    return success, lastName
end

local function SaveConfig(name)
    if not name or name == "" then return false end
    local json = SerializeConfig()
    if not json then return false end
    local ok = pcall(function() writefile(ConfigPath(name), json) end)
    if ok then SaveLatestConfig(name) end
    return ok
end

local function LoadConfig(name)
    if not name or name == "" then return false end
    local path = ConfigPath(name)
    local exists = false
    pcall(function() exists = isfile(path) end)
    if not exists then return false end
    local ok, data = pcall(function() return readfile(path) end)
    if not ok or not data then return false end
    local success = DeserializeInto(Config, data)
    if success then SaveLatestConfig(name) end
    return success
end

local function DeleteConfig(name)
    if not name or name == "" then return false end
    local ok = pcall(function() delfile(ConfigPath(name)) end)
    return ok
end

local function ListConfigs()
    local names = {}
    pcall(function()
        for _, path in ipairs(listfiles(ConfigFolder)) do
            local n = path:match("([^/\\]+)%.json$")
            if n and n ~= "latest_config" then table.insert(names, n) end
        end
    end)
    table.sort(names)
    return names
end

-- MODULE 04: NOTIFICATION

local notifGui = Instance.new("ScreenGui")
notifGui.Name = "WOG_Notify"
notifGui.ResetOnSpawn = false
notifGui.IgnoreGuiInset = true
notifGui.DisplayOrder = 9999
local notifParent = LP:FindFirstChild("PlayerGui")
if notifParent then notifGui.Parent = notifParent
else pcall(function() notifGui.Parent = CoreGui end) end

local notifHolder = Instance.new("Frame")
notifHolder.AnchorPoint = Vector2.new(0.5, 0)
notifHolder.Position = UDim2.new(0.5, 0, 0, 18)
notifHolder.Size = UDim2.new(0, 320, 0, 260)
notifHolder.BackgroundTransparency = 1
notifHolder.Parent = notifGui

local notifList = Instance.new("UIListLayout", notifHolder)
notifList.SortOrder = Enum.SortOrder.LayoutOrder
notifList.HorizontalAlignment = Enum.HorizontalAlignment.Center
notifList.VerticalAlignment = Enum.VerticalAlignment.Top
notifList.Padding = UDim.new(0, 6)

local _lastNotifyAt = 0

local function Notify(title, subtitle, color)
    if not State or not State.Running then return end
    local now = os.clock()
    if now - _lastNotifyAt < 0.2 then return end
    _lastNotifyAt = now
    color = color or Color3.fromRGB(0, 148, 255)

    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, 0, 0, 48)
    card.BackgroundColor3 = Color3.fromRGB(9, 10, 14)
    card.BackgroundTransparency = 0.04
    card.BorderSizePixel = 0
    card.ClipsDescendants = true
    card.Parent = notifHolder

    local cardScale = Instance.new("UIScale", card)
    cardScale.Scale = 0.88

    local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 6); corner.Parent = card
    local stroke = Instance.new("UIStroke"); stroke.Color = Color3.fromRGB(32, 36, 48); stroke.Thickness = 1; stroke.Transparency = 0; stroke.Parent = card

    local badge = Instance.new("Frame", card)
    badge.Size = UDim2.fromOffset(22, 22); badge.Position = UDim2.new(0, 10, 0.5, -11)
    badge.BackgroundColor3 = color; badge.BackgroundTransparency = 0.82; badge.BorderSizePixel = 0
    local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 5); bc.Parent = badge

    local star = Instance.new("TextLabel", badge)
    star.Size = UDim2.new(1, 0, 1, 0)
    star.BackgroundTransparency = 1; star.Text = "!"; star.TextColor3 = color; star.TextSize = 13
    star.Font = Enum.Font.GothamBold

    local titleLbl = Instance.new("TextLabel", card)
    titleLbl.Size = UDim2.new(1, -50, 0, 16); titleLbl.Position = UDim2.new(0, 40, 0, 7)
    titleLbl.BackgroundTransparency = 1; titleLbl.Text = tostring(title); titleLbl.TextColor3 = Color3.fromRGB(241, 245, 249)
    titleLbl.TextSize = 12; titleLbl.Font = Enum.Font.GothamBold; titleLbl.TextXAlignment = Enum.TextXAlignment.Left
    titleLbl.TextTruncate = Enum.TextTruncate.AtEnd

    local subLbl = Instance.new("TextLabel", card)
    subLbl.Size = UDim2.new(1, -50, 0, 14); subLbl.Position = UDim2.new(0, 40, 0, 24)
    subLbl.BackgroundTransparency = 1; subLbl.Text = tostring(subtitle); subLbl.TextColor3 = Color3.fromRGB(148, 163, 184)
    subLbl.TextSize = 10; subLbl.Font = Enum.Font.Code; subLbl.TextXAlignment = Enum.TextXAlignment.Left
    subLbl.TextTruncate = Enum.TextTruncate.AtEnd

    local prog = Instance.new("Frame", card)
    prog.Size = UDim2.new(1, 0, 0, 2); prog.Position = UDim2.new(0, 0, 1, -2)
    prog.BackgroundColor3 = color; prog.BorderSizePixel = 0

    TweenService:Create(cardScale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
    TweenService:Create(prog, TweenInfo.new(2.6, Enum.EasingStyle.Linear, Enum.EasingDirection.In), { Size = UDim2.new(0, 0, 0, 2) }):Play()

    local dismissed = false
    local function dismiss()
        if dismissed or not card or not card.Parent then return end
        dismissed = true
        TweenService:Create(cardScale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.88 }):Play()
        TweenService:Create(card, TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.In), { BackgroundTransparency = 1 }):Play()
        TweenService:Create(stroke, TweenInfo.new(0.2), { Transparency = 1 }):Play()
        TweenService:Create(titleLbl, TweenInfo.new(0.2), { TextTransparency = 1 }):Play()
        TweenService:Create(subLbl, TweenInfo.new(0.2), { TextTransparency = 1 }):Play()
        TweenService:Create(star, TweenInfo.new(0.2), { TextTransparency = 1 }):Play()
        TweenService:Create(badge, TweenInfo.new(0.2), { BackgroundTransparency = 1 }):Play()
        task.delay(0.22, function() if card and card.Parent then card:Destroy() end end)
    end

    local clickBtn = Instance.new("TextButton", card)
    clickBtn.Size = UDim2.new(1, 0, 1, 0); clickBtn.BackgroundTransparency = 1
    clickBtn.Text = ""; clickBtn.AutoButtonColor = false
    clickBtn.MouseButton1Click:Connect(dismiss)

    task.delay(2.6, dismiss)
end

-- MODULE 04B: FIRESOUND SYSTEM
local FiresoundSystem = (function()
    local FS = {}
    FS.Presets = {
        { Name = "AR2 Head", SoundId = "rbxassetid://2062016772" },
        { Name = "AR2 Body", SoundId = "rbxassetid://2062015952" },
        { Name = "AR2 Limb", SoundId = "rbxassetid://6659353525" },
        { Name = "BB HitM", SoundId = "rbxassetid://4645745735" },
        { Name = "BB Kill", SoundId = "rbxassetid://2636743632" },
        { Name = "PD Head", SoundId = "rbxassetid://4585351098" },
        { Name = "PD Body", SoundId = "rbxassetid://4585364605" },
        { Name = "Neverlose", SoundId = "rbxassetid://6607204501" },
        { Name = "Gamesense", SoundId = "rbxassetid://4817809188" },
        { Name = "Baimware", SoundId = "rbxassetid://3124331820" },
        { Name = "Steve", SoundId = "rbxassetid://4965083997" },
        { Name = "Body", SoundId = "rbxassetid://3213738472" },
        { Name = "Ding", SoundId = "rbxassetid://7149516994" },
        { Name = "Mario", SoundId = "rbxassetid://2815207981" },
        { Name = "Mario 2", SoundId = "rbxassetid://5709456554" },
        { Name = "Minecraft", SoundId = "rbxassetid://4018616850" },
        { Name = "Among Us", SoundId = "rbxassetid://5700183626" },
        { Name = "Button", SoundId = "rbxassetid://12221967" },
        { Name = "Oof", SoundId = "rbxassetid://4792539171" },
        { Name = "Sparkle", SoundId = "rbxassetid://132463144859699" },
        { Name = "Osu", SoundId = "rbxassetid://7149919358" },
        { Name = "Osu Combobreak", SoundId = "rbxassetid://3547118594" },
        { Name = "Bambi", SoundId = "rbxassetid://8437203821" },
        { Name = "Click", SoundId = "rbxassetid://8053704437" },
        { Name = "Snow", SoundId = "rbxassetid://6455527632" },
        { Name = "Stone", SoundId = "rbxassetid://3581383408" },
        { Name = "Rust", SoundId = "rbxassetid://5043539486" },
        { Name = "Splat", SoundId = "rbxassetid://12222152" },
        { Name = "Bell", SoundId = "rbxassetid://6534947240" },
        { Name = "Slime", SoundId = "rbxassetid://6916371803" },
        { Name = "Saber", SoundId = "rbxassetid://8415678813" },
        { Name = "Bat", SoundId = "rbxassetid://3333907347" },
        { Name = "Bubble", SoundId = "rbxassetid://6534947588" },
        { Name = "Pick", SoundId = "rbxassetid://1347140027" },
        { Name = "Pop", SoundId = "rbxassetid://18803667669" },
        { Name = "EmptyGun", SoundId = "rbxassetid://203691822" },
        { Name = "Bamboo", SoundId = "rbxassetid://3769434519" },
        { Name = "Stomp", SoundId = "rbxassetid://200632875" },
        { Name = "Bag", SoundId = "rbxassetid://364942410" },
        { Name = "Hitmarker", SoundId = "rbxassetid://1129547534" },
        { Name = "LaserSlash", SoundId = "rbxassetid://199145497" },
        { Name = "RailGunF", SoundId = "rbxassetid://199145534" },
        { Name = "Bruh", SoundId = "rbxassetid://4275842574" },
        { Name = "Crit", SoundId = "rbxassetid://296102734" },
        { Name = "Bonk", SoundId = "rbxassetid://3765689841" },
        { Name = "Clink", SoundId = "rbxassetid://711751971" },
        { Name = "CoD", SoundId = "rbxassetid://160432334" },
        { Name = "Lazer Beam", SoundId = "rbxassetid://130791043" },
        { Name = "Windows", SoundId = "rbxassetid://9066167010" },
        { Name = "HL Med Kit", SoundId = "rbxassetid://4720445506" },
        { Name = "HL Door", SoundId = "rbxassetid://4996094887" },
        { Name = "HL Crowbar", SoundId = "rbxassetid://546410481" },
        { Name = "HL Revolver", SoundId = "rbxassetid://1678424590" },
        { Name = "HL Elevator", SoundId = "rbxassetid://237877850" },
        { Name = "TF2 HitSound", SoundId = "rbxassetid://3455144981" },
        { Name = "TF2", SoundId = "rbxassetid://8255306220" },
        { Name = "TF2 Squasher", SoundId = "rbxassetid://3466981613" },
        { Name = "TF2 Retro", SoundId = "rbxassetid://3466984142" },
        { Name = "TF2 Space", SoundId = "rbxassetid://3466982899" },
        { Name = "TF2 Vortex", SoundId = "rbxassetid://3466980212" },
        { Name = "TF2 Beepo", SoundId = "rbxassetid://3466987025" },
        { Name = "TF2 Bat", SoundId = "rbxassetid://3333907347" },
        { Name = "TF2 Pow", SoundId = "rbxassetid://679798995" },
        { Name = "TF2 You Suck", SoundId = "rbxassetid://1058417264" },
        { Name = "Quake Hitsound", SoundId = "rbxassetid://4868633804" },
        { Name = "Fart", SoundId = "rbxassetid://131314452" },
        { Name = "Fart2", SoundId = "rbxassetid://6367774932" },
        { Name = "FortniteGuns", SoundId = "rbxassetid://3008769599" },
        { Name = "Crickets", SoundId = "rbxassetid://2101148" },
        { Name = "ScreamingKid", SoundId = "rbxassetid://5980352978" },
        { Name = "BitchBot", SoundId = "rbxassetid://5709456554" },
        { Name = "BitchBot Head", SoundId = "rbxassetid://5043539486" },
        { Name = "BitchBot Body", SoundId = "rbxassetid://3744371342" },
        { Name = "Minecraft Experience", SoundId = "rbxassetid://1053296915" },
        { Name = "BameWare", SoundId = "rbxassetid://7898991882" },
        { Name = "Fatality", SoundId = "rbxassetid://7347423703" },
        { Name = "Fatality MKX", SoundId = "rbxassetid://6721975770" },
        { Name = "Fatality Original", SoundId = "rbxassetid://158012252" },
        { Name = "Doublekill 1", SoundId = "rbxassetid://1950547222" },
        { Name = "Doublekill 2", SoundId = "rbxassetid://130819307" },
        { Name = "Killing Spree 1", SoundId = "rbxassetid://723054723" },
        { Name = "Killing Spree 2", SoundId = "rbxassetid://937898383" },
        { Name = "Sit Dog", SoundId = "rbxassetid://7349055654" },
        { Name = "Csgo", SoundId = "rbxassetid://5764885315" },
        { Name = "Bop", SoundId = "rbxassetid://8829676038" },
        { Name = "Grenade Hit", SoundId = "rbxassetid://5684745272" },
        { Name = "KillTrocity", SoundId = "rbxassetid://6818544945" },
        { Name = "Double Kill", SoundId = "rbxassetid://6818527307" },
        { Name = "Triple kill", SoundId = "rbxassetid://6818526855" },
        { Name = "Over Kill", SoundId = "rbxassetid://6818526995" },
        { Name = "Kill Tacular", SoundId = "rbxassetid://6818527070" },
        { Name = "Kill Imanjaro", SoundId = "rbxassetid://6818527258" },
        { Name = "Kill Tastrophe", SoundId = "rbxassetid://6818526916" },
        { Name = "Kill Pocalypse", SoundId = "rbxassetid://6818527144" },
        { Name = "Kill Ionaire", SoundId = "rbxassetid://6818527200" },
        { Name = "Killing Spree", SoundId = "rbxassetid://6822465178" },
        { Name = "Killing Frenzy", SoundId = "rbxassetid://6822465319" },
        { Name = "Carrier Kill", SoundId = "rbxassetid://7139067012" },
        { Name = "Clutch Kill", SoundId = "rbxassetid://7379106527" },
        { Name = "Taco Bell", SoundId = "rbxassetid://5689199277" },
        { Name = "Kombat", SoundId = "rbxassetid://8527433497" },
        { Name = "Headshot", SoundId = "rbxassetid://8418469749" },
        { Name = "Elevator", SoundId = "rbxassetid://8322227967" },
    }
    FS.PresetNames = {}
    local soundIdByName = {}
    for _, entry in ipairs(FS.Presets) do
        table.insert(FS.PresetNames, entry.Name)
        soundIdByName[entry.Name] = entry.SoundId
    end
    table.sort(FS.PresetNames)
    table.insert(FS.PresetNames, 1, "Custom")

    local function normalizeSoundId(v)
        if type(v) ~= "string" then return nil end
        local s = v:match("^%s*(.-)%s*$")
        if s == "" then return nil end
        if s:match("^%d+$") then return "rbxassetid://" .. s end
        return s
    end

    local cachedSoundId = nil
    local soundPool = {}
    local soundPoolIdx = 0
    local POOL_SIZE = 8

    function FS.ResolveSoundId()
        local name = Config.FiresoundSound
        if name == "Custom" then
            return normalizeSoundId(Config.FiresoundCustomSound)
        end
        return soundIdByName[name]
    end

    function FS.Preload(id)
        if not id then return end
        task.spawn(function()
            local s = Instance.new("Sound")
            s.SoundId = id
            pcall(ContentProvider.PreloadAsync, ContentProvider, { s })
            s:Destroy()
        end)
    end

    function FS.PlaySound(soundId, volume)
        if not soundId then return end
        soundPoolIdx = (soundPoolIdx % POOL_SIZE) + 1
        local s = soundPool[soundPoolIdx]
        if not s or not s.Parent then
            s = Instance.new("Sound")
            s.Parent = SoundService
            soundPool[soundPoolIdx] = s
        end
        if s.SoundId ~= soundId then s.SoundId = soundId end
        s.Volume = volume or 1
        s.TimePosition = 0
        s:Play()
    end

    function FS.HandleFire()
        if not Config.FiresoundEnabled or not Config.FiresoundPlaySound then return end
        local sid = cachedSoundId or FS.ResolveSoundId()
        if sid then
            cachedSoundId = sid
            FS.PlaySound(sid, Config.FiresoundVolume)
        end
    end

    function FS.Refresh()
        cachedSoundId = FS.ResolveSoundId()
        FS.Preload(cachedSoundId)
    end

    function FS.Cleanup()
        for _, s in ipairs(soundPool) do
            pcall(function() if s and s.Parent then s:Destroy() end end)
        end
        table.clear(soundPool)
        cachedSoundId = nil
    end

    return FS
end)()

-- MODULE 05: PLANE CACHE

local cachedPlaneParts = {}
local cachedPlaneModels = {}
local lastPartCacheUpdate = 0

local function modelHasPlaneParts(m)
    if not m or not m:IsA("Model") then return false end
    if m:FindFirstChild("Fuselage") then return true end
    if m.PrimaryPart then return true end
    return false
end

local function collectPlaneModel(m, isBot, seen, seenModels)
    if not m or seenModels[m] or not modelHasPlaneParts(m) then return end
    seenModels[m] = true
    local data = { model = m, fuselage = m:FindFirstChild("Fuselage") or m.PrimaryPart, wings = {}, engines = {}, isBot = isBot }
    for _, ch in ipairs(m:GetChildren()) do
        if ch:IsA("BasePart") then
            local n = ch.Name
            if n == "Fuselage" then
                data.fuselage = ch
                if not seen[ch] then seen[ch] = true; table.insert(cachedPlaneParts, ch) end
            elseif n == "LeftWing" or n == "RightWing" then
                table.insert(data.wings, ch)
                if not seen[ch] then seen[ch] = true; table.insert(cachedPlaneParts, ch) end
            elseif n == "Engine" then
                table.insert(data.engines, ch)
                if not seen[ch] then seen[ch] = true; table.insert(cachedPlaneParts, ch) end
            end
        end
    end
    if data.fuselage and not seen[data.fuselage] then
        seen[data.fuselage] = true; table.insert(cachedPlaneParts, data.fuselage)
    end
    table.insert(cachedPlaneModels, data)
end

local function FindAllPlaneParts()
    local now = os.clock()
    if now - lastPartCacheUpdate > 0.5 then
        lastPartCacheUpdate = now
        table.clear(cachedPlaneParts); table.clear(cachedPlaneModels)
        local seen, seenModels = {}, {}

        -- 1. CameraModule viewmodel folders (fast direct lookup)
        if CameraModule then
            for _, fn in ipairs({ "plane_viewmodels", "plane_part_viewmodels", "bot_plane_viewmodels" }) do
                local f = CameraModule[fn]
                if f then
                    local isBot = (fn == "bot_plane_viewmodels")
                    for _, child in ipairs(f:GetChildren()) do
                        if child:IsA("Model") then
                            collectPlaneModel(child, isBot, seen, seenModels)
                        end
                    end
                end
            end
        end

        -- 2. Player planes in Workspace (avoids Workspace:GetDescendants)
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP then
                local m = Workspace:FindFirstChild(plr.Name)
                if m then collectPlaneModel(m, false, seen, seenModels) end
                if plr.Character then collectPlaneModel(plr.Character, false, seen, seenModels) end
            end
        end

        -- 3. Top-level models in Workspace (and 1-level plane folders, skipping map/nodes/terrain)
        for _, obj in ipairs(Workspace:GetChildren()) do
            if obj:IsA("Model") then
                collectPlaneModel(obj, false, seen, seenModels)
            elseif obj:IsA("Folder") and obj.Name ~= "nodes" and obj.Name ~= "Map" then
                for _, sub in ipairs(obj:GetChildren()) do
                    if sub:IsA("Model") then
                        collectPlaneModel(sub, false, seen, seenModels)
                    end
                end
            end
        end
    end
    return cachedPlaneParts, cachedPlaneModels
end

local function getOwningPlayer(m)
    if not m then return nil end
    local mName = m.Name
    local p = Players:FindFirstChild(mName)
    if p and p:IsA("Player") then return p end
    local allPlayers = Players:GetPlayers()
    for _, plr in ipairs(allPlayers) do if plr.Name == mName then return plr end end
    for _, plr in ipairs(allPlayers) do if mName:find(plr.Name, 1, true) then return plr end end
    for _, plr in ipairs(allPlayers) do
        local ch = plr.Character
        if ch and (m == ch or m:IsDescendantOf(ch)) then return plr end
    end
    return nil
end

local function IsMyPlane(model)
    if not model then return false end
    local myModel = Workspace.Camera:FindFirstChild("plane_model")
    if myModel and (model == myModel or model:IsDescendantOf(myModel)) then return true end
    if model.Name == LP.Name then return true end
    if model.Name == tostring(LP.UserId) then return true end
    return false
end

local function ShouldShowModel(model, isBot)
    if not model then return false end
    if IsMyPlane(model) then return false end
    if isBot then return true end
    if not Config.TeamCheck then return true end
    local owner = getOwningPlayer(model)
    if not owner then return true end
    if owner == LP then return false end
    if owner.Team and LP.Team and owner.Team == LP.Team then return false end
    if owner.TeamColor and LP.TeamColor and owner.TeamColor == LP.TeamColor then return false end
    return true
end

-- MODULE 06: UI WINDOW (Fluent UI)

local Fluent = loadstring(game:HttpGet("https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua"))()
if not Fluent then warn("[WOG] Failed to load Fluent UI"); return end

local InterfaceManager
pcall(function()
    InterfaceManager = loadstring(game:HttpGet("https://raw.githubusercontent.com/dawid-scripts/Fluent/master/Addons/InterfaceManager.lua"))()
end)

local FluentWindow = Fluent:CreateWindow({
    Title = "Radius Client",
    SubTitle = "Wings of Glory",
    TabWidth = 155,
    Size = UDim2.fromOffset(640, 490),
    Acrylic = false,
    Theme = "Dark",
    MinimizeKey = Enum.KeyCode.RightShift,
})

local Window = (function()
    local win = {}
    local tabIcons = {
        Combat = "crosshair",
        Visual = "eye",
        Config = "folder",
        Settings = "settings",
        Session = "power",
    }
    local tabCount = 0
    local idCounter = 0
    local function nextId(flag, prefix)
        idCounter = idCounter + 1
        if flag and flag ~= "" then return tostring(flag) end
        return prefix .. "_" .. tostring(idCounter)
    end

    function win:SelectTab(tabObj)
        if tabObj and tabObj._idx then
            pcall(function() FluentWindow:SelectTab(tabObj._idx) end)
        end
    end

    function win:Destroy()
        pcall(function() Fluent:Destroy() end)
        pcall(function() FluentWindow:Destroy() end)
    end

    function win:CreateTab(name)
        tabCount = tabCount + 1
        local fTab = FluentWindow:AddTab({ Title = name, Icon = tabIcons[name] or "" })
        local tabObj = { _idx = tabCount, _fTab = fTab, _curSection = nil }

        local function getTarget()
            return tabObj._curSection or tabObj._fTab
        end

        function tabObj:CreateSection(title)
            local sec = fTab:AddSection(title or "Section")
            tabObj._curSection = sec
            return sec
        end

        function tabObj:CreateToggle(cfg)
            local id = nextId(cfg.Flag, "Toggle")
            local elem = getTarget():AddToggle(id, {
                Title = cfg.Name or "Toggle",
                Default = (cfg.CurrentValue == true),
                Callback = cfg.Callback or function() end,
            })
            return {
                Set = function(_, v)
                    pcall(function() elem:SetValue(v == true) end)
                end,
            }
        end

        function tabObj:CreateSlider(cfg)
            local id = nextId(cfg.Flag, "Slider")
            local minV = (cfg.Range and cfg.Range[1]) or 0
            local maxV = (cfg.Range and cfg.Range[2]) or 100
            local inc = cfg.Increment or 1
            local suf = cfg.Suffix or ""
            local title = (cfg.Name or "Slider") .. (suf ~= "" and (" (" .. suf .. ")") or "")
            local rounding = (inc < 1) and 2 or 0
            local curV = math.clamp(tonumber(cfg.CurrentValue) or minV, minV, maxV)
            local elem = getTarget():AddSlider(id, {
                Title = title,
                Default = curV,
                Min = minV,
                Max = maxV,
                Rounding = rounding,
                Callback = function(v)
                    local snapped = minV + math.floor((v - minV) / inc + 0.5) * inc
                    snapped = math.clamp(snapped, minV, maxV)
                    if inc >= 1 then snapped = math.floor(snapped + 0.5) end
                    if cfg.Callback then cfg.Callback(snapped) end
                end,
            })
            return {
                Set = function(_, v)
                    pcall(function() elem:SetValue(math.clamp(tonumber(v) or minV, minV, maxV)) end)
                end,
            }
        end

        function tabObj:CreateDropdown(cfg)
            local id = nextId(cfg.Flag, "Dropdown")
            local opts = cfg.Options or {}
            local cur = type(cfg.CurrentOption) == "table" and cfg.CurrentOption[1] or cfg.CurrentOption
            if not cur or cur == "" then cur = opts[1] end
            local elem = getTarget():AddDropdown(id, {
                Title = cfg.Name or "Dropdown",
                Values = opts,
                Multi = false,
                Default = cur,
                Callback = function(val)
                    if cfg.Callback then cfg.Callback({ val }) end
                end,
            })
            return {
                Set = function(_, v)
                    local nv = type(v) == "table" and v[1] or v
                    if nv ~= nil then pcall(function() elem:SetValue(nv) end) end
                end,
                Refresh = function(_, newOpts, newCur)
                    pcall(function() elem:SetValues(newOpts or {}) end)
                    local nv = type(newCur) == "table" and newCur[1] or newCur
                    if nv ~= nil then pcall(function() elem:SetValue(nv) end) end
                end,
            }
        end

        function tabObj:CreateColorPicker(cfg)
            local id = nextId(cfg.Flag, "Color")
            local elem = getTarget():AddColorpicker(id, {
                Title = cfg.Name or "Color",
                Default = cfg.Color or Color3.new(1, 1, 1),
                Callback = cfg.Callback or function() end,
            })
            return {
                Set = function(_, col)
                    if typeof(col) == "Color3" then
                        pcall(function() elem:SetValueRGB(col) end)
                    end
                end,
            }
        end

        function tabObj:CreateInput(cfg)
            local id = nextId(cfg.Flag, "Input")
            local elem = getTarget():AddInput(id, {
                Title = cfg.Name or "Input",
                Default = "",
                Placeholder = cfg.PlaceholderText or "",
                Numeric = false,
                Finished = true,
                Callback = cfg.Callback or function() end,
            })
            return {
                Set = function(_, txt)
                    pcall(function() elem:SetValue(tostring(txt or "")) end)
                end,
            }
        end

        function tabObj:CreateButton(cfg)
            return getTarget():AddButton({
                Title = cfg.Name or "Button",
                Callback = cfg.Callback or function() end,
            })
        end

        function tabObj:CreateParagraph(cfg)
            return getTarget():AddParagraph({
                Title = cfg.Title or "",
                Content = cfg.Content or "",
            })
        end

        return tabObj
    end

    return win
end)()






local CombatTab = Window:CreateTab("Combat")
local VisualTab = Window:CreateTab("Visual")
local SettingsTab = Window:CreateTab("Settings")

local RefreshFns = {}
local function RegRefresh(fn) table.insert(RefreshFns, fn) end
local function RefreshUI() for _, fn in ipairs(RefreshFns) do pcall(fn) end end

local function SafeSelectTab(tab)
    pcall(function() Window:SelectTab(tab) end)
end

-- MODULE 07: COMBAT (Silent Aim + Hitbox)

local function solveInterceptTime(shooterPos, targetPos, targetDir, targetSpeed, projectileSpeed, projectileMass)
    local speed = math.max(projectileSpeed, 0.001)
    local dragFactor = 0.02 / math.max(projectileMass, 1e-6)
    local delta = targetPos - shooterPos
    local t = delta.Magnitude / speed
    for _ = 1, 6 do
        local futureDistance = (delta + (targetDir * targetSpeed * t)).Magnitude
        local dragDistance = dragFactor * futureDistance
        local newTime
        if dragDistance > 1e-4 then newTime = (math.exp(math.min(dragDistance, 30)) - 1) / (dragFactor * speed)
        else newTime = futureDistance / speed end
        t = newTime
        if newTime >= 2.4 then return 2.4 end
    end
    return t
end

local function getViewModelFolder() return CameraModule.plane_part_viewmodels end
local function getBotFolder() return CameraModule.bot_plane_viewmodels end

local function resolveTargetModel(name)
    if not name then return nil end
    local pf = getViewModelFolder(); if pf then local p = pf:FindFirstChild(name); if p then return p end end
    local bf = getBotFolder(); if bf then local b = bf:FindFirstChild(name); if b then return b end end
    local pv = CameraModule.plane_viewmodels; if pv then local m = pv:FindFirstChild(name); if m then return m end end
    return nil
end

local RandomPartCache = setmetatable({}, { __mode = "k" })

local function getTargetPart(model)
    if not model then return nil end
    local mode = Config.HitPart
    if mode == "Random Body Part" then
        local cached = RandomPartCache[model]
        if cached and cached.Parent then return cached end
        local choices = { model:FindFirstChild("Fuselage"), model:FindFirstChild("Engine"), model:FindFirstChild("LeftWing"), model:FindFirstChild("RightWing") }
        local valid = {}
        for _, part in ipairs(choices) do if part and part:IsA("BasePart") then table.insert(valid, part) end end
        if #valid > 0 then
            local chosen = valid[math.random(1, #valid)]
            RandomPartCache[model] = chosen
            return chosen
        end
    else
        local chosen = model:FindFirstChild(mode)
        if chosen and chosen:IsA("BasePart") then return chosen end
    end
    if model:IsA("Model") and model.PrimaryPart then return model.PrimaryPart end
    if model:IsA("BasePart") then return model end
    return nil
end

local function enemyCheck(name)
    if not Config.TeamCheck then return true end
    local player = Players:FindFirstChild(name)
    if not player then return true end
    return player.TeamColor ~= LP.TeamColor
end

local function safeGetCond(name, key)
    if not ConditionService then return nil end
    local ok, val = pcall(ConditionService.getConditionValue, ConditionService, name, key)
    if ok then return val end
    return nil
end

local function targetAlive(name)
    if safeGetCond(name, "destroyed") then return false end
    return true
end

local function insideFOV(worldPos)
    local cam = Workspace.CurrentCamera
    if not cam then return false, math.huge end
    local p, visible = cam:WorldToViewportPoint(worldPos)
    if not visible or p.Z <= 0 then return false, math.huge end
    local center = cam.ViewportSize * 0.5
    local screenPos = Vector2.new(p.X, p.Y)
    local distCenter = (screenPos - center).Magnitude

    if Config.DynamicFOV and State.CurrentTarget and State.FOVPosition then
        local distFromRing = (screenPos - State.FOVPosition).Magnitude
        local effectiveR = math.max(State.FOVRadius or 50, 40)
        return (distFromRing <= effectiveR * 1.5 or distCenter <= Config.FOVRadius), distCenter
    end
    return distCenter <= Config.FOVRadius, distCenter
end

local SharedVisParams = RaycastParams.new()
SharedVisParams.FilterType = Enum.RaycastFilterType.Exclude

local function visibleCheck(origin, part)
    if not Config.VisibilityCheck then return true end
    local ignore = {}
    if Plane and Plane.model then table.insert(ignore, Plane.model) end
    local nodes = Workspace:FindFirstChild("nodes")
    if nodes then table.insert(ignore, nodes) end
    SharedVisParams.FilterDescendantsInstances = ignore
    local result = Workspace:Raycast(origin, part.Position - origin, SharedVisParams)
    if not result then return true end
    return result.Instance:IsDescendantOf(part.Parent)
end

local function updateTargetMotion(name, position)
    local now = os.clock()
    local h = State.History[name]
    if not h then h = { pos = position, time = now, smoothVelocity = Vector3.zero }; State.History[name] = h; return Vector3.zero, 0 end
    local dt = math.clamp(now - h.time, 1 / 240, 0.25)
    local rawVelocity = (position - h.pos) / dt
    local alpha = 1 - math.exp(-dt / 0.15)
    h.smoothVelocity = h.smoothVelocity:Lerp(rawVelocity, alpha)
    h.pos = position; h.time = now
    local direction = h.smoothVelocity.Magnitude > 1e-4 and h.smoothVelocity.Unit or Vector3.zero
    local speed = tonumber(safeGetCond(name, "speed"))
    local targetSpeed = speed and (speed / 14.4) or h.smoothVelocity.Magnitude
    return direction, targetSpeed
end

local function getTargetCandidates()
    local cam = Workspace.CurrentCamera
    if not cam then return {} end
    local center = cam.ViewportSize * 0.5
    local list = {}
    local _, models = FindAllPlaneParts()
    local seenNames = {}
    for _, data in ipairs(models) do
        local m = data.model
        if m and m.Parent and ShouldShowModel(m, data.isBot) and not seenNames[m.Name] then
            seenNames[m.Name] = true
            local part = getTargetPart(m)
            if part then
                local pos, onScreen = cam:WorldToViewportPoint(part.Position)
                if onScreen and pos.Z > 0 then
                    local screenDist = (Vector2.new(pos.X, pos.Y) - center).Magnitude
                    local worldDist = (part.Position - cam.CFrame.Position).Magnitude
                    if screenDist <= Config.FOVRadius and worldDist <= Config.MaxDistance then
                        table.insert(list, { name = m.Name, model = m, part = part, screenDist = screenDist, worldDist = worldDist })
                    end
                end
            end
        end
    end
    return list
end

local function pickTargetByMode(list)
    if #list == 0 then return nil end
    local mode = Config.TargetMode or "Nearest Center"
    local best = list[1]
    if mode == "Nearest Distance" then
        for _, t in ipairs(list) do if t.worldDist < best.worldDist then best = t end end
    else
        for _, t in ipairs(list) do if t.screenDist < best.screenDist then best = t end end
    end
    return best
end

local function acquireGameTarget(force)
    local now = os.clock()
    if not force and now - State.LastAcquire < Config.TargetSwitchCooldown then return end
    State.LastAcquire = now
    local list = getTargetCandidates()
    local chosen = pickTargetByMode(list)
    if chosen then
        if State.CurrentTarget ~= chosen.name then
            if State.CurrentTarget and now - State.LastTargetChange < Config.TargetHoldTime and not force then return end
            State.CurrentTarget = chosen.name
            State.CurrentTargetModel = chosen.model
            State.LastTargetChange = now
        else State.CurrentTargetModel = chosen.model end
    else
        pcall(function() Controls:lock_on_plane("auto") end)
        local name = Controls.AimAssistTarget or Controls.PlayerLocked
        if name and name ~= false and name ~= "" then
            name = tostring(name)
            if State.CurrentTarget ~= name then
                State.CurrentTarget = name
                State.CurrentTargetModel = resolveTargetModel(name)
                State.LastTargetChange = now
            end
        end
    end
end

local function validateTarget(origin)
    if not State.CurrentTarget then State.RejectedReason = "No target"; return nil end
    if not enemyCheck(State.CurrentTarget) then State.RejectedReason = "Friendly"; return nil end
    if not targetAlive(State.CurrentTarget) then State.RejectedReason = "Destroyed"; return nil end
    local model = State.CurrentTargetModel or resolveTargetModel(State.CurrentTarget)
    State.CurrentTargetModel = model
    if not model then State.RejectedReason = "Target model missing"; return nil end
    local part = getTargetPart(model)
    if not part then State.RejectedReason = "Hit part missing"; return nil end
    local distance = (part.Position - origin).Magnitude
    State.TargetDistance = distance
    if distance > Config.MaxDistance then State.RejectedReason = "Out of range"; return nil end
    local inFov, screenDistance = insideFOV(part.Position)
    State.ScreenDistance = screenDistance
    if not inFov then State.RejectedReason = "Outside FOV"; return nil end
    if not visibleCheck(origin, part) then State.RejectedReason = "Not visible"; return nil end
    State.RejectedReason = "None"
    return part
end

local function simulateProjectile(startCF, velocity, mass, flightTime)
    if typeof(startCF) ~= "CFrame" then return nil end
    velocity = tonumber(velocity); mass = tonumber(mass); flightTime = tonumber(flightTime)
    if not velocity or not mass or not flightTime or flightTime <= 0 then return nil end
    local cf, speed = startCF, velocity
    local startPos = startCF.Position
    local elapsed = 0
    while elapsed < flightTime do
        local dt = math.min(1 / 120, flightTime - elapsed)
        local ok, newCF, _, newVelocity = pcall(ProjectileCompute.integrate, cf, 0, -0.12, speed, mass, startPos, dt)
        if not ok or typeof(newCF) ~= "CFrame" or type(newVelocity) ~= "number" then return nil end
        cf, speed = newCF, newVelocity
        elapsed = elapsed + dt
    end
    return cf.Position
end

local function computeAimPoint(shooterPos, targetPart, usePrediction, bulletData)
    if not targetPart then return nil, nil end
    local targetPos = targetPart.Position
    local predictedPos = targetPos
    local targetDirection, targetSpeed = Vector3.zero, 0

    local bData = bulletData or State.LastBulletData
    local projectile = bData and bData.projectile
    local baseVelocity = projectile and tonumber(projectile.velocity) or 2800
    local projectileMass = projectile and tonumber(projectile.mass) or 0.05
    local planeSpeed = (Plane and tonumber(Plane.total_speed)) or 0
    local projectileSpeed = ((baseVelocity * 3.6) + planeSpeed) / 14.4

    if usePrediction and State.CurrentTarget then
        targetDirection, targetSpeed = updateTargetMotion(State.CurrentTarget, targetPos)
        local interceptTime = solveInterceptTime(shooterPos, targetPos, targetDirection, targetSpeed, projectileSpeed, projectileMass)
        predictedPos = targetPos + (targetDirection * targetSpeed * interceptTime)
        State.LastInterceptTime = interceptTime
        State.LastProjectileSpeed = projectileSpeed
        State.LastTargetSpeed = targetSpeed
    end

    local flightTime = State.LastInterceptTime
    if not flightTime or flightTime <= 0 then
        flightTime = (predictedPos - shooterPos).Magnitude / math.max(projectileSpeed, 0.001)
    end

    local aimPoint = predictedPos
    if Config.BallisticCompensation then
        for _ = 1, 4 do
            local delta = aimPoint - shooterPos
            if delta.Magnitude <= 1e-4 then break end
            local testCF = CFrame.lookAt(shooterPos, aimPoint)
            local simPos = simulateProjectile(testCF, projectileSpeed, projectileMass, flightTime)
            if not simPos then break end
            local err = predictedPos - simPos
            aimPoint = aimPoint + err
            if err.Magnitude < 0.5 then break end
        end
    end
    return aimPoint, predictedPos
end

local function buildSilentAimCFrame(originalCFrame, bulletData, gunType)
    if not Config.SilentAimEnabled then return originalCFrame end
    if typeof(originalCFrame) ~= "CFrame" then return originalCFrame end

    acquireGameTarget(false)
    local targetPart = validateTarget(originalCFrame.Position)

    local gunData = gunType and ArmamentData[gunType]
    if targetPart and gunData and tonumber(gunData.DistLimit) then
        if State.TargetDistance > tonumber(gunData.DistLimit) then
            State.RejectedReason = "Beyond gun DistLimit"
            return originalCFrame
        end
    end

    if not targetPart then
        State.CurrentTarget = nil; State.CurrentTargetModel = nil
        acquireGameTarget(true)
        targetPart = validateTarget(originalCFrame.Position)
        if not targetPart then return originalCFrame end
    end

    if bulletData then State.LastBulletData = bulletData end
    local aimPoint, predictedPos = computeAimPoint(originalCFrame.Position, targetPart, Config.PredictionEnabled, bulletData)
    if not aimPoint then return originalCFrame end

    State.LastPredictedPosition = predictedPos
    State.LastAimPoint = aimPoint

    local finalDir = aimPoint - originalCFrame.Position
    if finalDir.Magnitude <= 1e-4 then return originalCFrame end
    State.LastShotDirection = finalDir.Unit
    return CFrame.lookAt(originalCFrame.Position, aimPoint, originalCFrame.UpVector)
end

Weapon.new_bullet = function(self, a2, a3, a4, a5, a6, a7, a8, a9)
    local shotCFrame = a6
    local isLocal = (a2 == LP.Name)
    local enemyShot = not isLocal
    if isLocal and a5 then
        State.LastBulletData = a5
        State.LastGunType = a7
    end
    if State.Running and typeof(a6) == "CFrame" then
        local gunName = tostring(a7 or ""):lower()
        local isMissile = gunName:find("missile") or gunName:find("rocket") or gunName:find("bomb") or gunName:find("torpedo") or gunName:find("homing") or gunName:find("guided")
        local tracerEnd = a6.Position + (a6.LookVector * 3000)
        local hasHit = false
        local targetName = nil
        if isLocal and Config.SilentAimEnabled then
            State.LastAimPoint = nil
            local ok, redirected = pcall(buildSilentAimCFrame, a6, a5, a7)
            if ok and typeof(redirected) == "CFrame" then
                if redirected ~= a6 then State.RedirectedShots += 1; targetName = State.CurrentTarget end
                shotCFrame = redirected
                if State.LastAimPoint then tracerEnd = State.LastAimPoint; hasHit = true end
            elseif not ok then State.RejectedReason = tostring(redirected) end
        end
        local shouldTrace = false
        if Config.TracerEnabled and not isMissile then
            if isLocal then shouldTrace = true
            elseif enemyShot and Config.TracerTarget == "Enemy" then shouldTrace = true end
        end
        if shouldTrace then
            if Config.FiresoundEnabled then
                FiresoundSystem.HandleFire()
            end
            if #State.ActiveTracers >= (Config.MaxTracers or 25) then table.remove(State.ActiveTracers, 1) end
            table.insert(State.ActiveTracers, {
                from = shotCFrame.Position, to = tracerEnd, created = os.clock(),
                isLocal = isLocal, hit = hasHit, star = hasHit, seed = math.random() * 1000,
            })
        end
    end
    return OriginalNewBullet(self, a2, a3, a4, a5, shotCFrame, a7, a8, a9)
end

task.spawn(function()
    while State.Running do
        task.wait(0.25)
        if Config.SilentAimEnabled then
            local targetValid = State.CurrentTarget and State.CurrentTargetModel and State.CurrentTargetModel.Parent
            if not targetValid then
                State.CurrentTarget = nil; State.CurrentTargetModel = nil
                acquireGameTarget(false)
            end
        end
    end
end)

local debugHighlights = {}
local COL_HITBOX_DEBUG = Color3.fromRGB(255, 220, 60)
local COL_HITBOX_OUTLINE = COL_HITBOX_DEBUG:Lerp(Color3.new(1, 1, 1), 0.4)

local function ClearDebugHighlights()
    for _, h in pairs(debugHighlights) do if h and h.Parent then h:Destroy() end end
    table.clear(debugHighlights)
end

local function RestoreHitbox()
    State.HitboxHoldUntil = 0
    for part, orig in pairs(State.OriginalSizes) do if part and part.Parent then part.Size = orig end end
    table.clear(State.OriginalSizes)
    ClearDebugHighlights()
end

local function ApplyRealHitbox()
    if not Config.MasterHitbox then return end
    if Config.SmartHitbox then
        local now = os.clock()
        if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
            State.HitboxHoldUntil = now + 3
        end
        if now >= (State.HitboxHoldUntil or 0) then
            if next(State.OriginalSizes) then
                RestoreHitbox()
            end
            return
        end
    end

    for _, part in ipairs(FindAllPlaneParts()) do
        local n = part.Name
        local model = part:FindFirstAncestorWhichIsA("Model")
        local show = model and ShouldShowModel(model)
        local tracked = (n == "Fuselage" or n == "LeftWing" or n == "RightWing")
        if tracked and show then
            local mul = Config.HitboxScaleMul or ((n == "Fuselage") and Config.HitboxFuselageMul or Config.HitboxWingMul)
            if not State.OriginalSizes[part] then State.OriginalSizes[part] = part.Size end
            local orig = State.OriginalSizes[part]
            part.Size = Vector3.new(orig.X * mul, orig.Y, orig.Z * mul)
            if Config.HitboxDebug and not debugHighlights[part] then
                local h = Instance.new("Highlight")
                h.Adornee = part; h.FillColor = COL_HITBOX_DEBUG
                h.OutlineColor = COL_HITBOX_OUTLINE
                h.FillTransparency = 0.7; h.OutlineTransparency = 0
                h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop; h.Parent = part
                debugHighlights[part] = h
            elseif Config.HitboxDebug and debugHighlights[part] then
                debugHighlights[part].FillColor = COL_HITBOX_DEBUG
                debugHighlights[part].OutlineColor = COL_HITBOX_OUTLINE
            end
        end
    end
    if not Config.HitboxDebug then ClearDebugHighlights() end
end

task.spawn(function()
    while State.Running do
        if Config.MasterHitbox then
            RunService.Heartbeat:Wait()
            ApplyRealHitbox()
        else
            task.wait(0.1)
        end
    end
end)

local bindKeybinds, triggerFlare

-- Combat UI
SafeSelectTab(CombatTab)
pcall(function()
    CombatTab:CreateSection("Silent Aim")
    local SilentAimToggle = CombatTab:CreateToggle({
        Name = "Silent Aim", CurrentValue = Config.SilentAimEnabled, Flag = "SilentAim",
        Callback = function(v) Config.SilentAimEnabled = v; if v then acquireGameTarget(true) end end,
    })
    RegRefresh(function() SilentAimToggle:Set(Config.SilentAimEnabled) end)

    local DynamicFOVToggle = CombatTab:CreateToggle({
        Name = "Dynamic FOV", CurrentValue = Config.DynamicFOV, Flag = "DynamicFOV",
        Callback = function(v) Config.DynamicFOV = v end,
    })
    RegRefresh(function() DynamicFOVToggle:Set(Config.DynamicFOV) end)

    local FOVSlider = CombatTab:CreateSlider({
        Name = "FOV Radius", Range = { 25, 500 }, Increment = 25, Suffix = "px",
        CurrentValue = Config.FOVRadius, Flag = "FOVRadius",
        Callback = function(v) Config.FOVRadius = v end,
    })
    RegRefresh(function() FOVSlider:Set(Config.FOVRadius) end)

    local DrawFOVToggle = CombatTab:CreateToggle({
        Name = "Draw FOV", CurrentValue = Config.DrawFOV, Flag = "DrawFOV",
        Callback = function(v) Config.DrawFOV = v end,
    })
    RegRefresh(function() DrawFOVToggle:Set(Config.DrawFOV) end)

    CombatTab:CreateSection("Hitbox Expander")
    local MasterHitboxToggle = CombatTab:CreateToggle({
        Name = "Enable Hitbox", CurrentValue = Config.MasterHitbox, Flag = "MasterHitbox",
        Callback = function(v) Config.MasterHitbox = v; if not v then RestoreHitbox() end end,
    })
    RegRefresh(function() MasterHitboxToggle:Set(Config.MasterHitbox) end)

    local SmartHitboxToggle = CombatTab:CreateToggle({
        Name = "Only on mouse hold", CurrentValue = Config.SmartHitbox, Flag = "SmartHitbox",
        Callback = function(v) Config.SmartHitbox = v end,
    })
    RegRefresh(function() SmartHitboxToggle:Set(Config.SmartHitbox) end)

    local HitboxDebugToggle = CombatTab:CreateToggle({
        Name = "Highlight", CurrentValue = Config.HitboxDebug, Flag = "HitboxDebug",
        Callback = function(v) Config.HitboxDebug = v; if not v then ClearDebugHighlights() end end,
    })
    RegRefresh(function() HitboxDebugToggle:Set(Config.HitboxDebug) end)

    local HitboxScaleSlider = CombatTab:CreateSlider({
        Name = "Hitbox Multiplier", Range = { 0, 100 }, Increment = 1, Suffix = "x0.1",
        CurrentValue = math.floor((Config.HitboxScaleMul or 2) * 10), Flag = "HitboxScaleMul",
        Callback = function(v)
            Config.HitboxScaleMul = v / 10
            Config.HitboxFuselageMul = v / 10
            Config.HitboxWingMul = v / 10
        end,
    })
    RegRefresh(function() HitboxScaleSlider:Set(math.floor((Config.HitboxScaleMul or 2) * 10)) end)

    CombatTab:CreateSection("Weapon")
    local InfiniteAmmoToggle = CombatTab:CreateToggle({
        Name = "Infinite Ammo", CurrentValue = Config.InfiniteAmmo, Flag = "InfiniteAmmo",
        Callback = function(v) Config.InfiniteAmmo = v end,
    })
    RegRefresh(function() InfiniteAmmoToggle:Set(Config.InfiniteAmmo) end)

    CombatTab:CreateSection("Countermeasures")
    local AutoFlareToggle = CombatTab:CreateToggle({
        Name = "Auto Flare", CurrentValue = Config.AutoFlare, Flag = "AutoFlare",
        Callback = function(v) Config.AutoFlare = v; if v then pcall(bindKeybinds) end end,
    })
    RegRefresh(function() AutoFlareToggle:Set(Config.AutoFlare) end)

    CombatTab:CreateButton({
        Name = "Flare Now (Test)",
        Callback = function() pcall(triggerFlare) end,
    })
end)

-- Infinite Ammo loop (from index.lua Hyper.ammoStep)
local function stepInfiniteAmmo()
    if not Config.InfiniteAmmo then return end
    local gui = LP.PlayerGui:FindFirstChild("GUI")
    local dep = gui and gui:FindFirstChild("Deployed")
    local vals = dep and dep:FindFirstChild("Values")
    if not vals then return end
    for _, v in ipairs(vals:GetChildren()) do
        local maxA = v:GetAttribute("MaxAmmo")
        if maxA and maxA > 0 then
            if (v:GetAttribute("Reloading") or 0) > 0 then
                pcall(function() v:SetAttribute("Reloading", 0) end)
            end
            if (v:GetAttribute("Ammo") or 0) < maxA * 0.5 then
                pcall(function()
                    v:SetAttribute("Ammo", maxA)
                    local text = ("%s / %s"):format(maxA, maxA)
                    local a, b = v:FindFirstChild("rounds"), v:FindFirstChild("rounds_bg")
                    if a then a.Text = text end
                    if b then b.Text = text end
                end)
            end
        end
    end
end

task.spawn(function()
    while State.Running do
        if Config.InfiniteAmmo then
            RunService.Heartbeat:Wait()
            pcall(stepInfiniteAmmo)
        else
            task.wait(0.1)
        end
    end
end)

-- Countermeasures (Auto Flare from main.lua)
local WARN_WORDS = { "MISSILE", "LAUNCH", "RWR", "LOCK", "INCOMING", "SAM", "FOX" }

bindKeybinds = function()
    if State.Keybinds and State.OrigKeybindsIsDown then return State.Keybinds end
    local now = os.clock()
    if now - (State.LastKeybindsScan or 0) < 1 then return State.Keybinds end
    State.LastKeybindsScan = now
    if type(getgc) ~= "function" then return nil end
    local ok, gc = pcall(getgc, true)
    if not ok or type(gc) ~= "table" then return nil end
    for i = 1, #gc do
        local v = gc[i]
        if type(v) == "table"
            and type(rawget(v, "isDown")) == "function"
            and rawget(v, "isPad") ~= nil
            and rawget(v, "inputName") ~= nil
            and rawget(v, "nameLabel") ~= nil then
            State.Keybinds = v
            if not State.OrigKeybindsIsDown then
                State.OrigKeybindsIsDown = v.isDown
                v.isDown = function(a, b)
                    local action = a
                    if type(a) == "table" then action = b end
                    if action == "Countermeasures" and State.FlareUntil and os.clock() < State.FlareUntil then
                        return true
                    end
                    return State.OrigKeybindsIsDown(a, b)
                end
            end
            return v
        end
    end
    return nil
end

local function warningActive()
    local gui = LP.PlayerGui:FindFirstChild("GUI")
    local frame = gui and gui:FindFirstChild("Warning")
    if not frame then return false end
    if frame:IsA("GuiObject") and not frame.Visible then return false end
    for _, d in ipairs(frame:GetDescendants()) do
        if d:IsA("TextLabel") and d.Text ~= "" and d.Visible and d.TextTransparency < 0.95 then
            local text = d.Text:upper()
            for _, word in ipairs(WARN_WORDS) do
                if text:find(word, 1, true) then return true end
            end
        end
    end
    return false
end

triggerFlare = function()
    bindKeybinds()
    local now = os.clock()
    State.FlareUntil = now + 0.18
    State.LastFlare = now
end

local function stepAutoFlare()
    if not Config.AutoFlare then return end
    bindKeybinds()
    local now = os.clock()
    if warningActive() and (now - (State.LastFlare or 0) > 1.1) then
        triggerFlare()
    end
end

task.spawn(function()
    while State.Running do
        if Config.AutoFlare then
            RunService.Heartbeat:Wait()
            pcall(stepAutoFlare)
        else
            task.wait(0.1)
        end
    end
end)

pcall(acquireGameTarget, true)

-- MODULE 08: TRACER

local COL_TRACER_ENEMY = Color3.fromRGB(255, 120, 60)
local COL_TRACER_CORE = Color3.new(1, 1, 1)

local function DrawTracers(cam)
    if not Config.TracerEnabled then return end
    local now = os.clock()
    local maxLife = Config.TracerLifetime or 0.75
    local bt = Config.TracerThickness or 1.2
    local style = Config.TracerStyle or "Neon"
    local colA = Config.TracerColorA or Color3.fromRGB(0, 255, 230)
    local colB = Config.TracerColorB or Color3.fromRGB(160, 80, 255)
    local impactOn = (Config.TracerImpactEffect ~= false)
    local invMax = 1 / math.max(maxLife, 0.01)

    for i = #State.ActiveTracers, 1, -1 do
        local tr = State.ActiveTracers[i]
        local age = now - tr.created
        if age > maxLife then
            table.remove(State.ActiveTracers, i)
        else
            local lifeFrac = math.clamp(1 - age * invMax, 0, 1)
            local alpha = lifeFrac * lifeFrac
            local pS, pE = tr.from, tr.to
            local trCol = tr.isLocal and colA or COL_TRACER_ENEMY
            local trCol2 = tr.isLocal and colB or COL_TRACER_ENEMY
            local c1, c2 = clipSegmentToCamera(pS, pE, cam)
            if c1 and c2 then
                local s1 = cam:WorldToViewportPoint(c1)
                local s2 = cam:WorldToViewportPoint(c2)
                if s1.Z > 0 and s2.Z > 0 then
                    local v1 = Vector2.new(s1.X, s1.Y)
                    local v2 = Vector2.new(s2.X, s2.Y)

                    if style == "Line" then
                        GetLine(v1, v2, trCol, bt, alpha)
                    elseif style == "Beam" then
                        local segs = 4
                        local prev = v1
                        for k = 1, segs do
                            local t = k / segs
                            local nxt = v1:Lerp(v2, t)
                            local segCol = trCol:Lerp(trCol2, t)
                            GetLine(prev, nxt, segCol, bt * 1.8, alpha * 0.45)
                            GetLine(prev, nxt, COL_TRACER_CORE, math.max(bt * 0.55, 1), alpha * 0.9)
                            prev = nxt
                        end
                    elseif style == "Pulse" then
                        local travelT = math.clamp(age / math.min(maxLife * 0.35, 0.16), 0, 1)
                        local headPos = v1:Lerp(v2, travelT)
                        local tailPos = v1:Lerp(v2, math.max(0, travelT - 0.35))
                        GetLine(v1, v2, trCol2, bt * 0.85, alpha * 0.28)
                        GetLine(tailPos, headPos, trCol, bt * 1.9, alpha * 0.85)
                        GetLine(tailPos, headPos, COL_TRACER_CORE, math.max(bt * 0.5, 1), alpha)
                        GetCircle(headPos, math.max(bt * 2.2, 2.5), COL_TRACER_CORE, true, 1, alpha)
                    elseif style == "Lightning" then
                        local delta = v2 - v1
                        local len = delta.Magnitude
                        if len > 4 then
                            local segs = 6
                            local perp = Vector2.new(-delta.Y / len, delta.X / len)
                            local amp = math.clamp(len * 0.045, 3, 18) * lifeFrac
                            local seed = tr.seed or 0
                            local prev = v1
                            for k = 1, segs do
                                local t = k / segs
                                local pt = v1:Lerp(v2, t)
                                if k < segs then
                                    local jitter = math.sin(seed + k * 7.3 + age * 28) * amp
                                    pt = pt + perp * jitter
                                end
                                local segCol = trCol:Lerp(trCol2, t)
                                GetLine(prev, pt, segCol, bt * 2.0, alpha * 0.4)
                                GetLine(prev, pt, segCol, bt, alpha * 0.9)
                                GetLine(prev, pt, COL_TRACER_CORE, math.max(bt * 0.35, 1), alpha)
                                prev = pt
                            end
                        else
                            GetLine(v1, v2, trCol, bt, alpha)
                        end
                    else -- "Neon"
                        local mid = v1:Lerp(v2, 0.5)
                        GetLine(v1, mid, trCol, bt * 2.1, alpha * 0.32)
                        GetLine(mid, v2, trCol2, bt * 2.1, alpha * 0.32)
                        GetLine(v1, mid, trCol, bt, alpha * 0.92)
                        GetLine(mid, v2, trCol2, bt, alpha * 0.92)
                        GetLine(v1, v2, COL_TRACER_CORE, math.max(bt * 0.38, 1), alpha)
                    end

                    if impactOn and tr.hit then
                        local impFade = math.clamp(1 - (age / math.min(maxLife, 0.45)), 0, 1)
                        if impFade > 0.02 then
                            local ringR = 3 + (1 - impFade) * 14
                            GetCircle(v2, ringR, trCol2, false, 1.5, impFade * 0.85)
                            local sLen = 3 + impFade * 5
                            GetLine(v2 - Vector2.new(sLen, 0), v2 + Vector2.new(sLen, 0), COL_TRACER_CORE, 1.3, impFade * 0.9)
                            GetLine(v2 - Vector2.new(0, sLen), v2 + Vector2.new(0, sLen), COL_TRACER_CORE, 1.3, impFade * 0.9)
                        end
                    end
                end
            end
        end
    end
end

-- MODULE 09: VISUAL (FOV + PLANE ESP)

local COL_FOV_ACTIVE = Color3.fromRGB(0, 210, 255)
local COL_FOV_LOCKED = Color3.fromRGB(52, 211, 153)
local COL_FOV_IDLE = Color3.fromRGB(255, 70, 70)
local COL_FOV_OUTLINE = Color3.new(0, 0, 0)

local function DrawFOV(center, dt)
    if not Config.DrawFOV or not Config.SilentAimEnabled then return end
    local cam = Workspace.CurrentCamera
    if not cam then return end

    dt = math.clamp(tonumber(dt) or (1 / 60), 1 / 240, 0.1)

    if not State.FOVPosition then
        State.FOVPosition = center
        State.FOVRadius = Config.FOVRadius or 100
        State.FOVColor = COL_FOV_IDLE
        State.FOVAngle = 0
        State.FOVLockBlend = 0
    end

    local targetScreenPos = center
    local targetRadius = Config.FOVRadius or 100
    local isSilentActive = false
    local hasTarget = false

    if Config.DynamicFOV then
        local validPart = nil
        if State.CurrentTarget and State.CurrentTargetModel and State.CurrentTargetModel.Parent then
            validPart = validateTarget(cam.CFrame.Position)
        end
        if validPart then
            local pos, onScreen = cam:WorldToViewportPoint(validPart.Position)
            if onScreen and pos.Z > 0 then
                hasTarget = true
                targetScreenPos = Vector2.new(pos.X, pos.Y)
                local dist = math.max(State.TargetDistance or 100, 10)
                local fovScale = 70 / math.max(cam.FieldOfView, 25)
                local dynamicR = (38 / dist) * (cam.ViewportSize.Y * 0.5) * fovScale
                targetRadius = math.clamp(dynamicR, 22, Config.FOVRadius or 100)

                local inDistLimit = true
                if State.LastGunType and ArmamentData and ArmamentData[State.LastGunType] then
                    local gData = ArmamentData[State.LastGunType]
                    if tonumber(gData.DistLimit) and dist > tonumber(gData.DistLimit) then inDistLimit = false end
                end
                if inDistLimit and dist <= Config.MaxDistance and State.RejectedReason == "None" then isSilentActive = true end
            end
        end
    end

    local posAlpha = 1 - math.exp(-22 * dt)
    local radAlpha = 1 - math.exp(-15 * dt)
    local colAlpha = 1 - math.exp(-14 * dt)
    local lockAlpha = 1 - math.exp(-14 * dt)

    local desiredRadius = targetRadius
    if not isSilentActive then
        desiredRadius = targetRadius + math.sin(os.clock() * 2.4) * 1.8
    end

    State.FOVPosition = State.FOVPosition:Lerp(targetScreenPos, posAlpha)
    State.FOVRadius = State.FOVRadius + (desiredRadius - State.FOVRadius) * radAlpha

    local desiredColor = isSilentActive and COL_FOV_LOCKED or (hasTarget and COL_FOV_ACTIVE or COL_FOV_IDLE)
    State.FOVColor = State.FOVColor:Lerp(desiredColor, colAlpha)

    local targetLock = isSilentActive and 1 or 0
    State.FOVLockBlend = State.FOVLockBlend + (targetLock - State.FOVLockBlend) * lockAlpha

    if isSilentActive then
        local targetDiag = math.floor((State.FOVAngle / (math.pi * 0.5)) + 0.5) * (math.pi * 0.5) + (math.pi * 0.25)
        State.FOVAngle = State.FOVAngle + (targetDiag - State.FOVAngle) * (1 - math.exp(-14 * dt))
    else
        State.FOVAngle = State.FOVAngle + dt * 0.85
    end

    local pos = State.FOVPosition
    local r = State.FOVRadius
    local col = State.FOVColor
    local lb = State.FOVLockBlend

    -- Outer dark outline + crisp primary ring + dynamic inner lock ring
    GetCircle(pos, r, COL_FOV_OUTLINE, false, 3.2, 0.38)
    GetCircle(pos, r, col, false, 1.6, 0.88)
    if lb > 0.03 then
        local innerR = math.max(r * (0.84 - 0.06 * lb), 6)
        GetCircle(pos, innerR, COL_FOV_OUTLINE, false, 2.2, 0.25 * lb)
        GetCircle(pos, innerR, col, false, 1.1, 0.45 * lb)
        GetCircle(pos, 2.2, col, true, 1, 0.85 * lb)
    end

    -- 4 smooth rotating/locking tactical ticks
    local tickLen = math.clamp(r * 0.16, 5, 13)
    local inward = lb * 3.0
    for i = 0, 3 do
        local ang = State.FOVAngle + i * (math.pi * 0.5)
        local dir = Vector2.new(math.cos(ang), math.sin(ang))
        local pA = pos + dir * (r - tickLen * 0.5 - inward)
        local pB = pos + dir * (r + tickLen * 0.5 - inward)
        GetLine(pA, pB, COL_FOV_OUTLINE, 3.2, 0.38)
        GetLine(pA, pB, col, 1.7, 0.92)
    end
end

-- ===== PLANE ESP =====
local espCountGui = Instance.new("ScreenGui")
espCountGui.Name = "WOG_ESPCount"
espCountGui.ResetOnSpawn = false
espCountGui.IgnoreGuiInset = true
espCountGui.DisplayOrder = 9998
espCountGui.Enabled = false
if notifParent then espCountGui.Parent = notifParent
else pcall(function() espCountGui.Parent = CoreGui end) end

local espCountCard = Instance.new("Frame")
espCountCard.AnchorPoint = Vector2.new(0.5, 0)
espCountCard.Position = UDim2.new(0.5, 0, 0, 10)
espCountCard.Size = UDim2.fromOffset(0, 28)
espCountCard.AutomaticSize = Enum.AutomaticSize.X
espCountCard.BackgroundColor3 = Color3.fromRGB(16, 17, 22)
espCountCard.BackgroundTransparency = 0.18
espCountCard.BorderSizePixel = 0
espCountCard.Parent = espCountGui

local espCountCorner = Instance.new("UICorner")
espCountCorner.CornerRadius = UDim.new(0, 8)
espCountCorner.Parent = espCountCard

local espCountStroke = Instance.new("UIStroke")
espCountStroke.Color = Color3.fromRGB(255, 55, 55)
espCountStroke.Thickness = 1.2
espCountStroke.Transparency = 0.25
espCountStroke.Parent = espCountCard

local espCountPad = Instance.new("UIPadding")
espCountPad.PaddingLeft = UDim.new(0, 12)
espCountPad.PaddingRight = UDim.new(0, 12)
espCountPad.Parent = espCountCard

local espCountLayout = Instance.new("UIListLayout")
espCountLayout.FillDirection = Enum.FillDirection.Horizontal
espCountLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
espCountLayout.VerticalAlignment = Enum.VerticalAlignment.Center
espCountLayout.Padding = UDim.new(0, 8)
espCountLayout.Parent = espCountCard

local espPlayersLbl = Instance.new("TextLabel")
espPlayersLbl.AutomaticSize = Enum.AutomaticSize.X
espPlayersLbl.Size = UDim2.new(0, 0, 1, 0)
espPlayersLbl.BackgroundTransparency = 1
espPlayersLbl.Text = "Players: 0"
espPlayersLbl.TextColor3 = Color3.fromRGB(255, 75, 75)
espPlayersLbl.TextSize = 13
espPlayersLbl.Font = Enum.Font.GothamBold
espPlayersLbl.Parent = espCountCard

local espSepLbl = Instance.new("TextLabel")
espSepLbl.AutomaticSize = Enum.AutomaticSize.X
espSepLbl.Size = UDim2.new(0, 0, 1, 0)
espSepLbl.BackgroundTransparency = 1
espSepLbl.Text = "|"
espSepLbl.TextColor3 = Color3.fromRGB(110, 115, 130)
espSepLbl.TextSize = 13
espSepLbl.Font = Enum.Font.GothamBold
espSepLbl.Parent = espCountCard

local espBotsLbl = Instance.new("TextLabel")
espBotsLbl.AutomaticSize = Enum.AutomaticSize.X
espBotsLbl.Size = UDim2.new(0, 0, 1, 0)
espBotsLbl.BackgroundTransparency = 1
espBotsLbl.Text = "Bots: 0"
espBotsLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
espBotsLbl.TextSize = 13
espBotsLbl.Font = Enum.Font.GothamBold
espBotsLbl.Parent = espCountCard

local OwnerCache = setmetatable({}, { __mode = "k" })
table.insert(State.Connections, Players.PlayerAdded:Connect(function() table.clear(OwnerCache) end))
table.insert(State.Connections, Players.PlayerRemoving:Connect(function() table.clear(OwnerCache) end))

local function findServerPlayer(model)
    if not model then return nil end
    local cached = OwnerCache[model]
    if cached ~= nil then
        return cached ~= false and cached or nil
    end
    local direct = Players:FindFirstChild(model.Name)
    if direct and direct:IsA("Player") then
        OwnerCache[model] = direct
        return direct
    end
    local owner = getOwningPlayer(model)
    OwnerCache[model] = owner or false
    return owner
end

local function shouldShowPlaneESP(model)
    if not model or not model.Parent then return false, false, false, nil end
    if IsMyPlane(model) then return false, false, false, nil end
    if not targetAlive(model.Name) then return false, false, false, nil end

    local owner = findServerPlayer(model)
    if not owner then
        return Config.ESPShowBots, false, true, nil
    end
    if owner == LP then return false, false, false, owner end

    local isFriendly = false
    if owner.Team and LP.Team and owner.Team == LP.Team then isFriendly = true end
    if owner.TeamColor and LP.TeamColor and owner.TeamColor == LP.TeamColor then isFriendly = true end

    if Config.ESPTeamCheck and isFriendly then
        return false, true, false, owner
    end
    return true, isFriendly, false, owner
end

local function projectBoxCorners(cf, size, cam, bounds)
    local half = size * 0.5
    for sx = -1, 1, 2 do
        for sy = -1, 1, 2 do
            for sz = -1, 1, 2 do
                local worldCorner = cf:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
                local sp, onScreen = cam:WorldToViewportPoint(worldCorner)
                if sp.Z > 0.5 then
                    if onScreen then bounds.anyVisible = true end
                    if sp.X < bounds.minX then bounds.minX = sp.X end
                    if sp.Y < bounds.minY then bounds.minY = sp.Y end
                    if sp.X > bounds.maxX then bounds.maxX = sp.X end
                    if sp.Y > bounds.maxY then bounds.maxY = sp.Y end
                end
            end
        end
    end
end

local COL_WHITE = Color3.new(1, 1, 1)
local COL_BLACK = Color3.new(0, 0, 0)
local COL_ESP_ENEMY = Color3.fromRGB(255, 55, 55)
local COL_ESP_FRIENDLY = Color3.fromRGB(80, 220, 120)
local COL_ESP_INFO = Color3.fromRGB(235, 238, 245)

local espBounds = { minX = math.huge, minY = math.huge, maxX = -math.huge, maxY = -math.huge, anyVisible = false }

local function addPlanePartToBounds(p, cam, bounds)
    if p and p:IsA("BasePart") and p.Parent then
        projectBoxCorners(p.CFrame, p.Size, cam, bounds)
    end
end

local function getPlaneScreenBounds(data, cam)
    espBounds.minX = math.huge; espBounds.minY = math.huge
    espBounds.maxX = -math.huge; espBounds.maxY = -math.huge
    espBounds.anyVisible = false
    local hasMultiParts = (data.wings and #data.wings > 0) or (data.engines and #data.engines > 0)

    if data.fuselage and hasMultiParts then
        addPlanePartToBounds(data.fuselage, cam, espBounds)
        for _, w in ipairs(data.wings) do addPlanePartToBounds(w, cam, espBounds) end
        for _, e in ipairs(data.engines) do addPlanePartToBounds(e, cam, espBounds) end
    else
        local ok, bcf, bsize = pcall(data.model.GetBoundingBox, data.model)
        if ok and typeof(bcf) == "CFrame" and typeof(bsize) == "Vector3" then
            projectBoxCorners(bcf, bsize, cam, espBounds)
        elseif data.fuselage then
            addPlanePartToBounds(data.fuselage, cam, espBounds)
        end
    end

    if not espBounds.anyVisible or espBounds.minX == math.huge then return nil end
    local vp = cam.ViewportSize
    local cx = (espBounds.minX + espBounds.maxX) * 0.5
    local cy = (espBounds.minY + espBounds.maxY) * 0.5
    local w = math.clamp(espBounds.maxX - espBounds.minX, 8, vp.X * 0.85)
    local h = math.clamp(espBounds.maxY - espBounds.minY, 8, vp.Y * 0.85)
    local x1 = cx - w * 0.5
    local y1 = cy - h * 0.5
    return x1, y1, x1 + w, y1 + h, w, h
end

local function drawCornerBox(x1, y1, x2, y2, color, thickness)
    local w = x2 - x1
    local h = y2 - y1
    local len = math.clamp(math.min(w, h) * 0.25, 3, 20)
    local ot = thickness + 1.8
    -- Dark outlines for sky/cloud readability
    GetLine(Vector2.new(x1, y1), Vector2.new(x1 + len, y1), COL_BLACK, ot, 0.5)
    GetLine(Vector2.new(x1, y1), Vector2.new(x1, y1 + len), COL_BLACK, ot, 0.5)
    GetLine(Vector2.new(x2, y1), Vector2.new(x2 - len, y1), COL_BLACK, ot, 0.5)
    GetLine(Vector2.new(x2, y1), Vector2.new(x2, y1 + len), COL_BLACK, ot, 0.5)
    GetLine(Vector2.new(x1, y2), Vector2.new(x1 + len, y2), COL_BLACK, ot, 0.5)
    GetLine(Vector2.new(x1, y2), Vector2.new(x1, y2 - len), COL_BLACK, ot, 0.5)
    GetLine(Vector2.new(x2, y2), Vector2.new(x2 - len, y2), COL_BLACK, ot, 0.5)
    GetLine(Vector2.new(x2, y2), Vector2.new(x2, y2 - len), COL_BLACK, ot, 0.5)
    -- Colored corners
    GetLine(Vector2.new(x1, y1), Vector2.new(x1 + len, y1), color, thickness, 0.95)
    GetLine(Vector2.new(x1, y1), Vector2.new(x1, y1 + len), color, thickness, 0.95)
    GetLine(Vector2.new(x2, y1), Vector2.new(x2 - len, y1), color, thickness, 0.95)
    GetLine(Vector2.new(x2, y1), Vector2.new(x2, y1 + len), color, thickness, 0.95)
    GetLine(Vector2.new(x1, y2), Vector2.new(x1 + len, y2), color, thickness, 0.95)
    GetLine(Vector2.new(x1, y2), Vector2.new(x1, y2 - len), color, thickness, 0.95)
    GetLine(Vector2.new(x2, y2), Vector2.new(x2 - len, y2), color, thickness, 0.95)
    GetLine(Vector2.new(x2, y2), Vector2.new(x2, y2 - len), color, thickness, 0.95)
end

local function drawMiniArrow(worldPos, cam, color)
    local rel = cam.CFrame:PointToObjectSpace(worldPos)
    local dir2D = Vector2.new(rel.X, -rel.Y)
    if dir2D.Magnitude < 1e-4 then dir2D = Vector2.new(0, -1)
    else dir2D = dir2D.Unit end

    local vp = cam.ViewportSize
    local center = vp * 0.5
    local radius = math.min(vp.X, vp.Y) * 0.38
    local tip = center + dir2D * radius
    local perp = Vector2.new(-dir2D.Y, dir2D.X)
    local back = tip - dir2D * 12
    local p1 = back + perp * 6
    local p2 = back - perp * 6

    GetLine(tip, p1, COL_BLACK, 3.0, 0.5)
    GetLine(tip, p2, COL_BLACK, 3.0, 0.5)
    GetLine(p1, p2, COL_BLACK, 2.6, 0.5)
    GetLine(tip, p1, color, 1.6, 0.95)
    GetLine(tip, p2, color, 1.6, 0.95)
    GetLine(p1, p2, color, 1.3, 0.95)
end

local lastESPHistoryPrune = 0

local function updateESPMotion(name, position, part)
    local now = os.clock()
    local h = State.ESPHistory[name]
    if not h then
        local initVel = (part and part.AssemblyLinearVelocity) or Vector3.zero
        h = { pos = position, time = now, smoothVel = initVel }
        State.ESPHistory[name] = h
        local initDir = initVel.Magnitude > 1e-4 and initVel.Unit or Vector3.zero
        local condSpd = tonumber(safeGetCond(name, "speed"))
        local initSpd = condSpd and (condSpd / 14.4) or initVel.Magnitude
        return initDir, initSpd
    end
    local dt = math.clamp(now - h.time, 1 / 240, 0.25)
    local rawVel = (position - h.pos) / dt
    local alpha = 1 - math.exp(-dt / 0.15)
    h.smoothVel = h.smoothVel:Lerp(rawVel, alpha)
    h.pos = position
    h.time = now
    local dir = h.smoothVel.Magnitude > 1e-4 and h.smoothVel.Unit or Vector3.zero
    local condSpd = tonumber(safeGetCond(name, "speed"))
    local spd = condSpd and (condSpd / 14.4) or h.smoothVel.Magnitude
    return dir, spd
end

local COL_RADAR_BG = Color3.fromRGB(12, 16, 22)
local COL_RADAR_RING = Color3.fromRGB(56, 189, 248)
local COL_RADAR_GRID = Color3.fromRGB(70, 82, 102)

local function DrawRadar(cam, radarTargets)
    if not Config.ESPRadar then return end
    local r = math.clamp(Config.ESPRadarSize or 115, 65, 220)
    local range = math.max(Config.ESPRadarRange or 15000, 1000)
    local center = Vector2.new(r + 22, r + 62)

    -- Background & rings
    GetCircle(center, r, COL_RADAR_BG, true, 1, 0.62)
    GetCircle(center, r, COL_BLACK, false, 2.5, 0.55)
    GetCircle(center, r, COL_RADAR_RING, false, 1.3, 0.8)
    GetCircle(center, r * 0.66, COL_RADAR_GRID, false, 1, 0.35)
    GetCircle(center, r * 0.33, COL_RADAR_GRID, false, 1, 0.35)

    -- Crosshair & FOV cone
    GetLine(center - Vector2.new(r, 0), center + Vector2.new(r, 0), COL_RADAR_GRID, 1, 0.35)
    GetLine(center - Vector2.new(0, r), center + Vector2.new(0, r), COL_RADAR_GRID, 1, 0.35)
    local halfFovRad = math.rad(math.clamp(cam.FieldOfView * 0.5, 15, 70))
    local coneDx = math.sin(halfFovRad) * r
    local coneDy = math.cos(halfFovRad) * r
    GetLine(center, Vector2.new(center.X - coneDx, center.Y - coneDy), COL_RADAR_RING, 1, 0.28)
    GetLine(center, Vector2.new(center.X + coneDx, center.Y - coneDy), COL_RADAR_RING, 1, 0.28)

    -- Local plane arrow at center
    local tip = center + Vector2.new(0, -6)
    local bl = center + Vector2.new(-4, 4)
    local br = center + Vector2.new(4, 4)
    GetLine(tip, bl, COL_WHITE, 1.6, 0.95)
    GetLine(tip, br, COL_WHITE, 1.6, 0.95)
    GetLine(bl, br, COL_WHITE, 1.3, 0.95)

    local camCF = cam.CFrame
    for _, item in ipairs(radarTargets) do
        local rel = camCF:PointToObjectSpace(item.pos)
        local rx = rel.X * 4
        local rz = rel.Z * 4
        local nx = (rx / range) * r
        local ny = (rz / range) * r
        local mag = math.sqrt(nx * nx + ny * ny)
        if mag > r - 5 then
            local s = (r - 5) / mag
            nx = nx * s
            ny = ny * s
        end
        local dotPos = Vector2.new(center.X + nx, center.Y + ny)
        local dotR = item.isBot and 2.5 or 3.5
        GetCircle(dotPos, dotR + 1, COL_BLACK, true, 1, 0.65)
        GetCircle(dotPos, dotR, item.col, true, 1, 0.95)
    end

    GetText(Vector2.new(center.X, center.Y + r + 5), FormatDistance(range) .. "m", COL_ESP_INFO, 11, true, true, 0.85)
end

local lastESPPlayerCount = -1
local lastESPBotCount = -1
local lastESPShowBots = nil
local radarTargets = {}

local function DrawPlaneESP(cam)
    local showCount = Config.ESPEnabled and Config.ESPCount
    espCountGui.Enabled = showCount
    if not Config.ESPEnabled and not Config.ESPRadar then return end

    local now = os.clock()
    if now - lastESPHistoryPrune > 5 then
        lastESPHistoryPrune = now
        for k, h in pairs(State.ESPHistory) do
            if now - h.time > 5 then State.ESPHistory[k] = nil end
        end
    end

    local _, models = FindAllPlaneParts()
    local seenNames = {}
    local camPos = cam.CFrame.Position
    local vp = cam.ViewportSize
    local tracerOrigin2D = Vector2.new(vp.X * 0.5, vp.Y)
    if Config.ESPTracerOrigin == "Center" then
        tracerOrigin2D = vp * 0.5
    elseif Config.ESPTracerOrigin == "Top" then
        if showCount and espCountCard.AbsoluteSize.X > 0 then
            tracerOrigin2D = Vector2.new(
                espCountCard.AbsolutePosition.X + espCountCard.AbsoluteSize.X * 0.5,
                espCountCard.AbsolutePosition.Y + espCountCard.AbsoluteSize.Y
            )
        else
            tracerOrigin2D = Vector2.new(vp.X * 0.5, 0)
        end
    end
    local maxDist = Config.ESPMaxDistance or 50000

    local projectile = State.LastBulletData and State.LastBulletData.projectile
    local baseVel = projectile and tonumber(projectile.velocity) or 2800
    local projMass = projectile and tonumber(projectile.mass) or 0.05
    local planeSpd = (Plane and tonumber(Plane.total_speed)) or 0
    local projSpeed = ((baseVel * 3.6) + planeSpd) / 14.4

    local playerCount = 0
    local botCount = 0
    table.clear(radarTargets)

    for _, data in ipairs(models) do
        local model = data.model
        local fuselage = data.fuselage
        if model and model.Parent and fuselage and fuselage.Parent and not seenNames[model.Name] then
            local show, isFriendly, isBot, owner = shouldShowPlaneESP(model)
            if show then
                seenNames[model.Name] = true
                local moveDir, moveSpeed = updateESPMotion(model.Name, fuselage.Position, fuselage)
                -- Hide ESP if enemy/bot is stationary
                if moveSpeed >= 1.5 then
                    if isBot then botCount = botCount + 1
                    else playerCount = playerCount + 1 end

                    local dist = (fuselage.Position - camPos).Magnitude * 4
                    local col = isBot and COL_WHITE or (isFriendly and COL_ESP_FRIENDLY or COL_ESP_ENEMY)
                    table.insert(radarTargets, { pos = fuselage.Position, col = col, isBot = isBot })
                    if Config.ESPEnabled and dist <= maxDist then
                        local centerSP, centerOnScreen = cam:WorldToViewportPoint(fuselage.Position)

                        if isBot then
                            if centerOnScreen and centerSP.Z > 0 then
                                if Config.ESPBox then
                                    local x1, y1, x2, y2, w, h = getPlaneScreenBounds(data, cam)
                                    if x1 then
                                        if Config.ESPBoxFill then
                                            GetSquare(Vector2.new(x1, y1), Vector2.new(w, h), COL_WHITE, true, 1, 0.1)
                                        end
                                        if Config.ESPBoxStyle == "Box" then
                                            GetSquare(Vector2.new(x1 - 1, y1 - 1), Vector2.new(w + 2, h + 2), COL_BLACK, false, 3, 0.5)
                                            GetSquare(Vector2.new(x1, y1), Vector2.new(w, h), COL_WHITE, false, 1.5, 0.95)
                                        else
                                            drawCornerBox(x1, y1, x2, y2, COL_WHITE, 1.6)
                                        end
                                    end
                                end

                                if Config.ESPPredictionDot and dist <= 2500 then
                                    local t = solveInterceptTime(camPos, fuselage.Position, moveDir, moveSpeed, projSpeed, projMass)
                                    local predPos = fuselage.Position + (moveDir * moveSpeed * t)
                                    local pSP, pVis = cam:WorldToViewportPoint(predPos)
                                    if pVis and pSP.Z > 0 then
                                        local p2D = Vector2.new(pSP.X, pSP.Y)
                                        GetLine(Vector2.new(centerSP.X, centerSP.Y), p2D, COL_WHITE, 1, 0.55)
                                        GetCircle(p2D, 5.2, COL_BLACK, false, 2.5, 0.45)
                                        GetCircle(p2D, 4.5, COL_WHITE, false, 1.5, 0.95)
                                        GetCircle(p2D, 1.8, COL_WHITE, true, 1, 0.95)
                                    end
                                end
                            end
                        else
                            if centerOnScreen and centerSP.Z > 0 then
                                local x1, y1, x2, y2, w, h = getPlaneScreenBounds(data, cam)
                                if Config.ESPBox and x1 then
                                    if Config.ESPBoxFill then
                                        GetSquare(Vector2.new(x1, y1), Vector2.new(w, h), col, true, 1, 0.12)
                                    end
                                    if Config.ESPBoxStyle == "Box" then
                                        GetSquare(Vector2.new(x1 - 1, y1 - 1), Vector2.new(w + 2, h + 2), COL_BLACK, false, 3, 0.5)
                                        GetSquare(Vector2.new(x1, y1), Vector2.new(w, h), col, false, 1.5, 0.95)
                                    else
                                        drawCornerBox(x1, y1, x2, y2, col, 1.6)
                                    end
                                end

                                local midX = x1 and ((x1 + x2) * 0.5) or centerSP.X
                                local topY = y1 and (y1 - 16) or (centerSP.Y - 22)
                                local botY = y2 and (y2 + 3) or (centerSP.Y + 14)

                                if Config.ESPName then
                                    local pName = owner and owner.Name or model.Name
                                    GetText(Vector2.new(midX, topY), pName, col, 13, true, true)
                                end

                                if Config.ESPDistance or Config.ESPSpeed then
                                    local infoStr = ""
                                    if Config.ESPDistance and Config.ESPSpeed then
                                        local kmh = math.floor(moveSpeed * 4 * 3.6 + 0.5)
                                        infoStr = FormatDistance(dist) .. "m | " .. tostring(kmh) .. " km/h"
                                    elseif Config.ESPDistance then
                                        infoStr = FormatDistance(dist) .. "m"
                                    else
                                        local kmh = math.floor(moveSpeed * 4 * 3.6 + 0.5)
                                        infoStr = tostring(kmh) .. " km/h"
                                    end
                                    GetText(Vector2.new(midX, botY), infoStr, COL_ESP_INFO, 12, true, true)
                                end

                                if Config.ESPPredictionDot and not isFriendly and dist <= 2500 then
                                    local t = solveInterceptTime(camPos, fuselage.Position, moveDir, moveSpeed, projSpeed, projMass)
                                    local predPos = fuselage.Position + (moveDir * moveSpeed * t)
                                    local pSP, pVis = cam:WorldToViewportPoint(predPos)
                                    if pVis and pSP.Z > 0 then
                                        local p2D = Vector2.new(pSP.X, pSP.Y)
                                        GetLine(Vector2.new(centerSP.X, centerSP.Y), p2D, COL_WHITE, 1, 0.55)
                                        GetCircle(p2D, 5.2, COL_BLACK, false, 2.5, 0.45)
                                        GetCircle(p2D, 4.5, col, false, 1.5, 0.95)
                                        GetCircle(p2D, 1.8, COL_WHITE, true, 1, 0.95)
                                    end
                                end

                                if Config.ESPTracer then
                                    local targetY = y2 or centerSP.Y
                                    GetLine(tracerOrigin2D, Vector2.new(midX, targetY), col, 1.2, 0.75)
                                end
                            elseif Config.ESPMiniArrow and not isFriendly then
                                drawMiniArrow(fuselage.Position, cam, col)
                            end
                        end
                    end
                end
            end
        end
    end

    DrawRadar(cam, radarTargets)

    if showCount then
        if playerCount ~= lastESPPlayerCount then
            lastESPPlayerCount = playerCount
            espPlayersLbl.Text = "Players: " .. tostring(playerCount)
        end
        if Config.ESPShowBots ~= lastESPShowBots then
            lastESPShowBots = Config.ESPShowBots
            espSepLbl.Visible = Config.ESPShowBots
            espBotsLbl.Visible = Config.ESPShowBots
        end
        if Config.ESPShowBots and botCount ~= lastESPBotCount then
            lastESPBotCount = botCount
            espBotsLbl.Text = "Bots: " .. tostring(botCount)
        end
    end
end
-- ===== END PLANE ESP =====

-- ===== WORLD & CAMERA (Remove Fog + Camera FOV) =====
local function RestoreFog()
    if State.OrigFogStart ~= nil then
        pcall(function() Lighting.FogStart = State.OrigFogStart end)
        State.OrigFogStart = nil
    end
    if State.OrigFogEnd ~= nil then
        pcall(function() Lighting.FogEnd = State.OrigFogEnd end)
        State.OrigFogEnd = nil
    end
    for atmo, d in pairs(State.OrigAtmoDensity) do
        if atmo and atmo.Parent then pcall(function() atmo.Density = d end) end
    end
    for atmo, h in pairs(State.OrigAtmoHaze) do
        if atmo and atmo.Parent then pcall(function() atmo.Haze = h end) end
    end
    table.clear(State.OrigAtmoDensity)
    table.clear(State.OrigAtmoHaze)
end

local lastFogApply = 0
local function ApplyRemoveFog(force)
    if not Config.RemoveFogEnabled then
        if State.OrigFogEnd ~= nil then RestoreFog() end
        return
    end
    local now = os.clock()
    if not force and now - lastFogApply < 0.25 then return end
    lastFogApply = now

    if State.OrigFogStart == nil then State.OrigFogStart = Lighting.FogStart end
    if State.OrigFogEnd == nil then State.OrigFogEnd = Lighting.FogEnd end

    local dist = math.clamp(tonumber(Config.RemoveFogDistance) or 50000, 500, 100000)
    Lighting.FogEnd = dist
    Lighting.FogStart = math.max(0, dist * 0.85)

    local atmoScale = math.clamp((100000 - dist) / 100000, 0, 1) * 0.35
    if dist >= 50000 then atmoScale = 0 end
    for _, ch in ipairs(Lighting:GetChildren()) do
        if ch:IsA("Atmosphere") then
            if State.OrigAtmoDensity[ch] == nil then State.OrigAtmoDensity[ch] = ch.Density end
            if State.OrigAtmoHaze[ch] == nil then State.OrigAtmoHaze[ch] = ch.Haze end
            ch.Density = State.OrigAtmoDensity[ch] * atmoScale
            ch.Haze = State.OrigAtmoHaze[ch] * atmoScale
        end
    end
end

-- Fluent-style Watermark (zero-lag 0.5s updater, draggable)
local wmGui = Instance.new("ScreenGui")
wmGui.Name = "WOG_Watermark"
wmGui.ResetOnSpawn = false
wmGui.IgnoreGuiInset = true
wmGui.DisplayOrder = 9997
wmGui.Enabled = (Config.WatermarkEnabled ~= false)
local wmParent = CoreGui
pcall(function() if gethui then wmParent = gethui() end end)
if not wmParent then wmParent = LP:FindFirstChild("PlayerGui") end
if wmParent then
    pcall(function()
        for _, ch in ipairs(wmParent:GetChildren()) do
            if ch.Name == "WOG_Watermark" then ch:Destroy() end
        end
    end)
    wmGui.Parent = wmParent
end

local wmCard = Instance.new("Frame", wmGui)
wmCard.AnchorPoint = Vector2.new(1, 0)
wmCard.Position = UDim2.new(1, -16, 0, 14)
wmCard.Size = UDim2.fromOffset(0, 28)
wmCard.AutomaticSize = Enum.AutomaticSize.X
wmCard.BackgroundColor3 = Color3.fromRGB(24, 24, 28)
wmCard.BackgroundTransparency = 0.12
wmCard.BorderSizePixel = 0
wmCard.Active = true

local wmCorner = Instance.new("UICorner", wmCard)
wmCorner.CornerRadius = UDim.new(0, 8)
local wmStroke = Instance.new("UIStroke", wmCard)
wmStroke.Color = Color3.fromRGB(65, 65, 76)
wmStroke.Thickness = 1
wmStroke.Transparency = 0.25

local wmAccent = Instance.new("Frame", wmCard)
wmAccent.BackgroundColor3 = Color3.fromRGB(96, 205, 255)
wmAccent.BorderSizePixel = 0
wmAccent.Size = UDim2.new(1, -16, 0, 2)
wmAccent.Position = UDim2.new(0, 8, 0, 0)

local wmPad = Instance.new("UIPadding", wmCard)
wmPad.PaddingLeft = UDim.new(0, 12)
wmPad.PaddingRight = UDim.new(0, 12)

local wmLbl = Instance.new("TextLabel", wmCard)
wmLbl.AutomaticSize = Enum.AutomaticSize.X
wmLbl.Size = UDim2.new(0, 0, 1, 0)
wmLbl.BackgroundTransparency = 1
wmLbl.Font = Enum.Font.GothamMedium
wmLbl.TextSize = 12
wmLbl.RichText = true
wmLbl.TextColor3 = Color3.fromRGB(240, 240, 245)
wmLbl.Text = '<font color="#60CDFF"><b>Radius</b></font>  |  60 FPS  |  0 ms'

do
    local dragging, dStart, dPos = false, nil, nil
    wmCard.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true; dStart = inp.Position; dPos = wmCard.Position
        end
    end)
    table.insert(State.Connections, UserInputService.InputChanged:Connect(function(inp)
        if dragging and inp.UserInputType == Enum.UserInputType.MouseMovement then
            local d = inp.Position - dStart
            wmCard.Position = UDim2.new(dPos.X.Scale, dPos.X.Offset + d.X, dPos.Y.Scale, dPos.Y.Offset + d.Y)
        end
    end))
    table.insert(State.Connections, UserInputService.InputEnded:Connect(function(inp)
        if dragging and inp.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end))
end

local wmFrames = 0
table.insert(State.Connections, RunService.RenderStepped:Connect(function()
    wmFrames = wmFrames + 1
end))

task.spawn(function()
    local lastAt = os.clock()
    local lastStr = ""
    while State.Running do
        task.wait(0.5)
        if not State.Running then break end
        local want = (Config.WatermarkEnabled ~= false)
        if wmGui.Enabled ~= want then wmGui.Enabled = want end
        if want then
            local now = os.clock()
            local dt = math.max(now - lastAt, 0.01)
            local fps = math.floor(wmFrames / dt + 0.5)
            wmFrames = 0
            lastAt = now
            local ping = 0
            pcall(function()
                local pi = Stats.Network.ServerStatsItem["Data Ping"]
                if pi then ping = math.floor(tonumber(pi:GetValueString():match("%d+")) or 0) end
            end)
            local pingHex = (ping < 70 and "#34D399") or (ping < 130 and "#FBBF24") or "#F87171"
            local txt = string.format(
                '<font color="#60CDFF"><b>Radius</b></font> <font color="#52525B">|</font> %d FPS <font color="#52525B">|</font> <font color="%s">%d ms</font> <font color="#52525B">|</font> %s',
                fps, pingHex, ping, os.date("%H:%M:%S")
            )
            if txt ~= lastStr then
                lastStr = txt
                wmLbl.Text = txt
            end
        else
            wmFrames = 0
            lastAt = os.clock()
        end
    end
end)

task.spawn(function()
    while State.Running do
        task.wait(0.5)
        if Config.RemoveFogEnabled then
            ApplyRemoveFog(false)
        elseif State.OrigFogEnd ~= nil then
            RestoreFog()
        end
    end
end)

local function bindCameraPlus()
    if State.CameraPlus and rawget(State.CameraPlus, "SetFov") then return State.CameraPlus end
    local now = os.clock()
    if now - (State.LastCameraPlusScan or 0) < 1 then return State.CameraPlus end
    State.LastCameraPlusScan = now
    if type(getgc) ~= "function" then return nil end
    local ok, gc = pcall(getgc, true)
    if not ok or type(gc) ~= "table" then return nil end
    for i = 1, #gc do
        local v = gc[i]
        if type(v) == "table"
            and rawget(v, "TargetQuaternion") ~= nil
            and rawget(v, "SetAimCFrame") ~= nil
            and rawget(v, "SetSensitivity") ~= nil then
            State.CameraPlus = v
            return v
        end
    end
    return nil
end

local function fovStep(cam)
    local want = tonumber(Config.CameraFOV) or 0
    if want > 0 then
        want = math.clamp(want, 1, 120)
        local CP = State.CameraPlus or bindCameraPlus()
        if CP and CP.SetFov then
            pcall(function() CP.SetFov(want) end)
        elseif cam then
            pcall(function() cam.FieldOfView = want end)
        end
        State.FOVHeld = want
    elseif State.FOVHeld then
        -- hand it back: the game re-applies its own next frame
        local CP = State.CameraPlus
        if CP and CP.SetFov then pcall(function() CP.SetFov(70) end) end
        State.FOVHeld = nil
    end
end

-- Render loop
RunService:BindToRenderStep("WOG_Render", Enum.RenderPriority.Camera.Value + 1, function(dt)
    if not State.Running then return end
    local cam = Workspace.CurrentCamera
    if not cam then return end

    fovStep(cam)

    BeginFrame()
    local vpSize = cam.ViewportSize
    local center = Vector2.new(vpSize.X / 2, vpSize.Y / 2)
    local ok1, e1 = pcall(DrawTracers, cam)
    local ok2, e2 = pcall(DrawFOV, center, dt)
    local ok3, e3 = pcall(DrawPlaneESP, cam)
    if not ok1 then warn("[WOG] Tracers:", e1) end
    if not ok2 then warn("[WOG] FOV:", e2) end
    if not ok3 then warn("[WOG] PlaneESP:", e3) end
    EndFrame()
end)

-- Visual UI
SafeSelectTab(VisualTab)
pcall(function()
    VisualTab:CreateSection("Plane ESP")
    local PlaneESPToggle = VisualTab:CreateToggle({
        Name = "Enable Plane ESP", CurrentValue = Config.ESPEnabled, Flag = "ESPEnabled",
        Callback = function(v) Config.ESPEnabled = v; espCountGui.Enabled = v and Config.ESPCount end,
    })
    RegRefresh(function() PlaneESPToggle:Set(Config.ESPEnabled) end)

    local ESPBoxToggle = VisualTab:CreateToggle({
        Name = "Boxes", CurrentValue = Config.ESPBox, Flag = "ESPBox",
        Callback = function(v) Config.ESPBox = v end,
    })
    RegRefresh(function() ESPBoxToggle:Set(Config.ESPBox) end)

    local ESPBoxFillToggle = VisualTab:CreateToggle({
        Name = "Box Fill", CurrentValue = Config.ESPBoxFill, Flag = "ESPBoxFill",
        Callback = function(v) Config.ESPBoxFill = v end,
    })
    RegRefresh(function() ESPBoxFillToggle:Set(Config.ESPBoxFill) end)

    local ESPBoxStyleDropdown = VisualTab:CreateDropdown({
        Name = "Box Style", Options = { "Corner", "Box" },
        CurrentOption = { Config.ESPBoxStyle }, Flag = "ESPBoxStyle",
        Callback = function(opt) Config.ESPBoxStyle = type(opt) == "table" and opt[1] or opt end,
    })
    RegRefresh(function() ESPBoxStyleDropdown:Set({ Config.ESPBoxStyle }) end)

    local ESPNameToggle = VisualTab:CreateToggle({
        Name = "Name", CurrentValue = Config.ESPName, Flag = "ESPName",
        Callback = function(v) Config.ESPName = v end,
    })
    RegRefresh(function() ESPNameToggle:Set(Config.ESPName) end)

    local ESPDistanceToggle = VisualTab:CreateToggle({
        Name = "Distance", CurrentValue = Config.ESPDistance, Flag = "ESPDistance",
        Callback = function(v) Config.ESPDistance = v end,
    })
    RegRefresh(function() ESPDistanceToggle:Set(Config.ESPDistance) end)

    local ESPSpeedToggle = VisualTab:CreateToggle({
        Name = "Speed (km/h)", CurrentValue = Config.ESPSpeed, Flag = "ESPSpeed",
        Callback = function(v) Config.ESPSpeed = v end,
    })
    RegRefresh(function() ESPSpeedToggle:Set(Config.ESPSpeed) end)

    local ESPMiniArrowToggle = VisualTab:CreateToggle({
        Name = "Mini-Arrow", CurrentValue = Config.ESPMiniArrow, Flag = "ESPMiniArrow",
        Callback = function(v) Config.ESPMiniArrow = v end,
    })
    RegRefresh(function() ESPMiniArrowToggle:Set(Config.ESPMiniArrow) end)

    local ESPCountToggle = VisualTab:CreateToggle({
        Name = "ESP Count", CurrentValue = Config.ESPCount, Flag = "ESPCount",
        Callback = function(v) Config.ESPCount = v; espCountGui.Enabled = Config.ESPEnabled and v end,
    })
    RegRefresh(function() ESPCountToggle:Set(Config.ESPCount) end)

    local ESPPredDotToggle = VisualTab:CreateToggle({
        Name = "Aim Lead Indicator", CurrentValue = Config.ESPPredictionDot, Flag = "ESPPredictionDot",
        Callback = function(v) Config.ESPPredictionDot = v end,
    })
    RegRefresh(function() ESPPredDotToggle:Set(Config.ESPPredictionDot) end)

    local ESPTracerToggle = VisualTab:CreateToggle({
        Name = "Snapline", CurrentValue = Config.ESPTracer, Flag = "ESPTracer",
        Callback = function(v) Config.ESPTracer = v end,
    })
    RegRefresh(function() ESPTracerToggle:Set(Config.ESPTracer) end)

    if Config.ESPTracerOrigin == "Nose" then Config.ESPTracerOrigin = "Bottom" end
    local ESPTracerOriginDropdown = VisualTab:CreateDropdown({
        Name = "Snapline Origin", Options = { "Bottom", "Center", "Top" },
        CurrentOption = { Config.ESPTracerOrigin }, Flag = "ESPTracerOrigin",
        Callback = function(opt) Config.ESPTracerOrigin = type(opt) == "table" and opt[1] or opt end,
    })
    RegRefresh(function()
        if Config.ESPTracerOrigin == "Nose" then Config.ESPTracerOrigin = "Bottom" end
        ESPTracerOriginDropdown:Set({ Config.ESPTracerOrigin })
    end)

    local ESPTeamCheckToggle = VisualTab:CreateToggle({
        Name = "Team Check", CurrentValue = Config.ESPTeamCheck, Flag = "ESPTeamCheck",
        Callback = function(v) Config.ESPTeamCheck = v end,
    })
    RegRefresh(function() ESPTeamCheckToggle:Set(Config.ESPTeamCheck) end)

    local ESPShowBotsToggle = VisualTab:CreateToggle({
        Name = "Show Bots", CurrentValue = Config.ESPShowBots, Flag = "ESPShowBots",
        Callback = function(v) Config.ESPShowBots = v end,
    })
    RegRefresh(function() ESPShowBotsToggle:Set(Config.ESPShowBots) end)

    local ESPMaxDistSlider = VisualTab:CreateSlider({
        Name = "Max Distance", Range = { 1000, 100000 }, Increment = 1000, Suffix = "m",
        CurrentValue = Config.ESPMaxDistance, Flag = "ESPMaxDistance",
        Callback = function(v) Config.ESPMaxDistance = v end,
    })
    RegRefresh(function() ESPMaxDistSlider:Set(Config.ESPMaxDistance) end)

    VisualTab:CreateSection("Radar ESP")
    local ESPRadarToggle = VisualTab:CreateToggle({
        Name = "Enable Radar ESP", CurrentValue = Config.ESPRadar, Flag = "ESPRadar",
        Callback = function(v) Config.ESPRadar = v end,
    })
    RegRefresh(function() ESPRadarToggle:Set(Config.ESPRadar) end)

    local ESPRadarRangeSlider = VisualTab:CreateSlider({
        Name = "Radar Range", Range = { 2000, 50000 }, Increment = 1000, Suffix = "m",
        CurrentValue = Config.ESPRadarRange, Flag = "ESPRadarRange",
        Callback = function(v) Config.ESPRadarRange = v end,
    })
    RegRefresh(function() ESPRadarRangeSlider:Set(Config.ESPRadarRange) end)

    local ESPRadarSizeSlider = VisualTab:CreateSlider({
        Name = "Radar Size", Range = { 70, 220 }, Increment = 5, Suffix = "px",
        CurrentValue = Config.ESPRadarSize, Flag = "ESPRadarSize",
        Callback = function(v) Config.ESPRadarSize = v end,
    })
    RegRefresh(function() ESPRadarSizeSlider:Set(Config.ESPRadarSize) end)

    VisualTab:CreateSection("World & Camera")
    local RemoveFogToggle = VisualTab:CreateToggle({
        Name = "Remove Fog", CurrentValue = Config.RemoveFogEnabled, Flag = "RemoveFogEnabled",
        Callback = function(v) Config.RemoveFogEnabled = v; ApplyRemoveFog(true) end,
    })
    RegRefresh(function() RemoveFogToggle:Set(Config.RemoveFogEnabled) end)

    local RemoveFogDistSlider = VisualTab:CreateSlider({
        Name = "Remove Fog Distance", Range = { 1000, 100000 }, Increment = 1000, Suffix = "m",
        CurrentValue = Config.RemoveFogDistance, Flag = "RemoveFogDistance",
        Callback = function(v) Config.RemoveFogDistance = v; ApplyRemoveFog(true) end,
    })
    RegRefresh(function() RemoveFogDistSlider:Set(Config.RemoveFogDistance) end)

    local CameraFOVSlider = VisualTab:CreateSlider({
        Name = "Camera FOV", Range = { 0, 120 }, Increment = 1, Suffix = "deg",
        CurrentValue = Config.CameraFOV, Flag = "CameraFOV",
        Callback = function(v) Config.CameraFOV = v end,
    })
    RegRefresh(function() CameraFOVSlider:Set(Config.CameraFOV) end)

    VisualTab:CreateSection("Bullet Tracer")

    local TracerEnabledToggle = VisualTab:CreateToggle({
        Name = "Bullet Tracers", CurrentValue = Config.TracerEnabled, Flag = "TracerEnabled",
        Callback = function(v) Config.TracerEnabled = v end,
    })
    RegRefresh(function() TracerEnabledToggle:Set(Config.TracerEnabled) end)

    local TracerTargetDropdown = VisualTab:CreateDropdown({
        Name = "Bullet Tracer Target", Options = { "Local Only", "Enemy" },
        CurrentOption = { Config.TracerTarget }, Flag = "TracerTarget",
        Callback = function(opt) Config.TracerTarget = type(opt) == "table" and opt[1] or opt end,
    })
    RegRefresh(function() TracerTargetDropdown:Set({ Config.TracerTarget }) end)

    local TracerStyleDropdown = VisualTab:CreateDropdown({
        Name = "Bullet Tracer Style", Options = { "Neon", "Beam", "Pulse", "Lightning", "Line" },
        CurrentOption = { Config.TracerStyle }, Flag = "TracerStyle",
        Callback = function(opt) Config.TracerStyle = type(opt) == "table" and opt[1] or opt end,
    })
    RegRefresh(function() TracerStyleDropdown:Set({ Config.TracerStyle }) end)

    local TracerColorAPicker = VisualTab:CreateColorPicker({
        Name = "Bullet Tracer Color A", Color = Config.TracerColorA, Flag = "TracerColorA",
        Callback = function(c) Config.TracerColorA = c end,
    })
    RegRefresh(function() TracerColorAPicker:Set(Config.TracerColorA) end)

    local TracerColorBPicker = VisualTab:CreateColorPicker({
        Name = "Bullet Tracer Color B", Color = Config.TracerColorB, Flag = "TracerColorB",
        Callback = function(c) Config.TracerColorB = c end,
    })
    RegRefresh(function() TracerColorBPicker:Set(Config.TracerColorB) end)

    local TracerImpactToggle = VisualTab:CreateToggle({
        Name = "Impact Effect", CurrentValue = Config.TracerImpactEffect, Flag = "TracerImpactEffect",
        Callback = function(v) Config.TracerImpactEffect = v end,
    })
    RegRefresh(function() TracerImpactToggle:Set(Config.TracerImpactEffect) end)

    local TracerLifetimeSlider = VisualTab:CreateSlider({
        Name = "Bullet Tracer Lifetime", Range = { 1, 30 }, Increment = 1, Suffix = "x0.1s",
        CurrentValue = math.floor(Config.TracerLifetime * 10), Flag = "TracerLifetime",
        Callback = function(v) Config.TracerLifetime = v / 10 end,
    })
    RegRefresh(function() TracerLifetimeSlider:Set(math.floor(Config.TracerLifetime * 10)) end)

    local TracerThicknessSlider = VisualTab:CreateSlider({
        Name = "Bullet Tracer Thickness", Range = { 5, 40 }, Increment = 1, Suffix = "x0.1",
        CurrentValue = math.floor(Config.TracerThickness * 10), Flag = "TracerThickness",
        Callback = function(v) Config.TracerThickness = v / 10 end,
    })
    RegRefresh(function() TracerThicknessSlider:Set(math.floor(Config.TracerThickness * 10)) end)

    VisualTab:CreateSection("Firesound")
    local FiresoundEnabledToggle = VisualTab:CreateToggle({
        Name = "Enable Firesound", CurrentValue = Config.FiresoundEnabled, Flag = "FiresoundEnabled",
        Callback = function(v) Config.FiresoundEnabled = v; pcall(FiresoundSystem.Refresh) end,
    })
    RegRefresh(function() FiresoundEnabledToggle:Set(Config.FiresoundEnabled) end)

    local FiresoundPlayToggle = VisualTab:CreateToggle({
        Name = "Play Firesound", CurrentValue = Config.FiresoundPlaySound, Flag = "FiresoundPlaySound",
        Callback = function(v) Config.FiresoundPlaySound = v end,
    })
    RegRefresh(function() FiresoundPlayToggle:Set(Config.FiresoundPlaySound) end)

    local FiresoundDropdown = VisualTab:CreateDropdown({
        Name = "Firesound Preset", Options = FiresoundSystem.PresetNames,
        CurrentOption = { Config.FiresoundSound }, Flag = "FiresoundSound",
        Callback = function(opt) Config.FiresoundSound = type(opt) == "table" and opt[1] or opt; pcall(FiresoundSystem.Refresh) end,
    })
    RegRefresh(function() FiresoundDropdown:Set({ Config.FiresoundSound }) end)

    VisualTab:CreateInput({
        Name = "Custom Firesound ID", PlaceholderText = "rbxassetid://...",
        RemoveTextAfterFocusLost = false, Flag = "FiresoundCustomSound",
        Callback = function(txt) Config.FiresoundCustomSound = txt; pcall(FiresoundSystem.Refresh) end,
    })

    local FiresoundVolSlider = VisualTab:CreateSlider({
        Name = "Volume", Range = { 0, 500 }, Increment = 5, Suffix = "%",
        CurrentValue = math.floor(Config.FiresoundVolume * 100 + 0.5), Flag = "FiresoundVolume",
        Callback = function(v) Config.FiresoundVolume = v / 100 end,
    })
    RegRefresh(function() FiresoundVolSlider:Set(math.floor(Config.FiresoundVolume * 100 + 0.5)) end)

    VisualTab:CreateButton({
        Name = "Preview Firesound",
        Callback = function()
            FiresoundSystem.PlaySound(FiresoundSystem.ResolveSoundId(), Config.FiresoundVolume)
        end,
    })
end)

-- MODULE 10: SETTINGS TAB (Fluent Interface + Config + Session)

SafeSelectTab(SettingsTab)
if InterfaceManager then
    pcall(function()
        InterfaceManager:SetLibrary(Fluent)
        InterfaceManager:SetFolder("WOG_FluentSettings")
        InterfaceManager:BuildInterfaceSection(SettingsTab._fTab)
    end)
end

pcall(function()
    SettingsTab:CreateSection("Config Manager")
    local ConfigNameValue = ""
    local SelectedConfig = ""
    local ConfigDropdown
    local RefreshConfigDropdown

    local ConfigNameInput = SettingsTab:CreateInput({
        Name = "Config Name", PlaceholderText = "Enter config name...",
        RemoveTextAfterFocusLost = false, Flag = "ConfigNameInput",
        Callback = function(txt) ConfigNameValue = tostring(txt or ""):gsub("^%s+", ""):gsub("%s+$", "") end,
    })

    ConfigDropdown = SettingsTab:CreateDropdown({
        Name = "Select Config", Options = { "<empty>" }, CurrentOption = { "<empty>" }, Flag = "SelectedConfig",
        Callback = function(opt)
            local picked = type(opt) == "table" and opt[1] or opt
            if picked and picked ~= "<empty>" then
                SelectedConfig = picked
                ConfigNameValue = picked
                pcall(function() if ConfigNameInput and ConfigNameInput.Set then ConfigNameInput:Set(picked) end end)
            else
                SelectedConfig = ""
            end
        end,
    })

    RefreshConfigDropdown = function()
        local names = ListConfigs()
        if #names == 0 then
            names = { "<empty>" }
            SelectedConfig = ""
        elseif SelectedConfig == "" or not table.find(names, SelectedConfig) then
            SelectedConfig = names[1]
        end
        pcall(function() ConfigDropdown:Refresh(names, { SelectedConfig ~= "" and SelectedConfig or names[1] }) end)
    end
    RefreshConfigDropdown()

    SettingsTab:CreateButton({
        Name = "Apply (Load) Config",
        Callback = function()
            local target = (SelectedConfig ~= "" and SelectedConfig ~= "<empty>") and SelectedConfig or ConfigNameValue
            if target == "" or target == "<empty>" then
                Notify("Config", "Select or enter a config first", Color3.fromRGB(255, 120, 60)); return
            end
            if LoadConfig(target) then
                RefreshUI()
                pcall(FiresoundSystem.Refresh)
                ApplyRemoveFog(true)
                espCountGui.Enabled = Config.ESPEnabled and Config.ESPCount
                wmGui.Enabled = (Config.WatermarkEnabled ~= false)
                Notify("Config Applied", target, Color3.fromRGB(80, 210, 130))
            else
                Notify("Config Load Failed", target, Color3.fromRGB(255, 80, 80))
            end
        end,
    })

    SettingsTab:CreateButton({
        Name = "Save / Overwrite Config",
        Callback = function()
            local target = ConfigNameValue ~= "" and ConfigNameValue or SelectedConfig
            if target == "" or target == "<empty>" then
                Notify("Config", "Enter a config name first", Color3.fromRGB(255, 120, 60)); return
            end
            if SaveConfig(target) then
                SelectedConfig = target
                RefreshConfigDropdown()
                Notify("Config Saved", target, Color3.fromRGB(80, 210, 130))
            else
                Notify("Config Save Failed", target, Color3.fromRGB(255, 80, 80))
            end
        end,
    })

    SettingsTab:CreateButton({
        Name = "Delete Config",
        Callback = function()
            local target = (SelectedConfig ~= "" and SelectedConfig ~= "<empty>") and SelectedConfig or ConfigNameValue
            if target == "" or target == "<empty>" then
                Notify("Config", "Select a config first", Color3.fromRGB(255, 120, 60)); return
            end
            if DeleteConfig(target) then
                Notify("Config Deleted", target, Color3.fromRGB(255, 190, 60))
                SelectedConfig = ""; ConfigNameValue = ""
                RefreshConfigDropdown()
            else
                Notify("Delete Failed", target, Color3.fromRGB(255, 80, 80))
            end
        end,
    })

    SettingsTab:CreateButton({
        Name = "Refresh List",
        Callback = function()
            RefreshConfigDropdown()
            Notify("Config", "List refreshed", Color3.fromRGB(80, 210, 130))
        end,
    })

    local AutoApplyToggle = SettingsTab:CreateToggle({
        Name = "Auto Apply Last Used Config", CurrentValue = Config.AutoApplyConfig, Flag = "AutoApplyConfig",
        Callback = function(v) Config.AutoApplyConfig = v; if v then SaveLatestConfig("Current Session") end end,
    })
    RegRefresh(function() AutoApplyToggle:Set(Config.AutoApplyConfig) end)

    SettingsTab:CreateParagraph({ Title = "Config Storage", Content = "Saved in folder: WOG_Configs (auto-save excludes latest_config from list)." })

    SettingsTab:CreateSection("Session & HUD")
    local WatermarkToggle = SettingsTab:CreateToggle({
        Name = "Watermark", CurrentValue = Config.WatermarkEnabled, Flag = "WatermarkEnabled",
        Callback = function(v) Config.WatermarkEnabled = v; wmGui.Enabled = v end,
    })
    RegRefresh(function() WatermarkToggle:Set(Config.WatermarkEnabled) end)

    SettingsTab:CreateButton({
        Name = "Unload Script",
        Callback = function()
            if ENV.WOG_TRACER and ENV.WOG_TRACER.Unload then ENV.WOG_TRACER.Unload() end
        end,
    })

    task.spawn(function()
        task.wait(0.6)
        if Config.AutoApplyConfig then
            local ok, lastName = LoadLatestConfig()
            if ok then
                RefreshUI()
                pcall(FiresoundSystem.Refresh)
                ApplyRemoveFog(true)
                espCountGui.Enabled = Config.ESPEnabled and Config.ESPCount
                wmGui.Enabled = (Config.WatermarkEnabled ~= false)
                Notify("Auto Config", "Applied: " .. tostring(lastName or "Recent"), Color3.fromRGB(80, 210, 130))
            end
        end
        while State.Running do
            task.wait(10)
            if Config.AutoApplyConfig then SaveLatestConfig() end
        end
    end)
end)

-- MODULE 11: API

local API = {}

function API.SetEnabled(value)
    Config.SilentAimEnabled = not not value
    if Config.SilentAimEnabled then acquireGameTarget(true) end
end
function API.SetFOV(value) Config.FOVRadius = math.clamp(tonumber(value) or Config.FOVRadius, 25, 2000) end
function API.SetTracer(value) Config.TracerEnabled = not not value end
function API.SetESP(value)
    Config.ESPEnabled = not not value
end

function API.Unload()
    State.Running = false
    pcall(function() RunService:UnbindFromRenderStep("WOG_Render") end)
    Config.TracerEnabled = false; Config.DrawFOV = false
    Config.MasterHitbox = false
    Config.ESPEnabled = false
    Config.InfiniteAmmo = false
    Config.AutoFlare = false
    State.FlareUntil = 0

    if State.Keybinds and State.OrigKeybindsIsDown then
        pcall(function() State.Keybinds.isDown = State.OrigKeybindsIsDown end)
        State.OrigKeybindsIsDown = nil
    end

    if Weapon.new_bullet ~= OriginalNewBullet then Weapon.new_bullet = OriginalNewBullet end
    for _, connection in ipairs(State.Connections) do pcall(function() connection:Disconnect() end) end
    table.clear(State.Connections)

    -- Plane ESP cleanup
    State.ESPHistory = {}

    State.ActiveTracers = {}
    RestoreHitbox()
    RestoreFog()
    if State.FOVHeld then
        local CP = State.CameraPlus
        if CP and CP.SetFov then
            pcall(function() CP.SetFov(70) end)
        elseif Workspace.CurrentCamera then
            pcall(function() Workspace.CurrentCamera.FieldOfView = 70 end)
        end
        State.FOVHeld = nil
    end
    RemoveAllDrawings()
    pcall(FiresoundSystem.Cleanup)
    if type(Controls.clear_aim_assist) == "function" then pcall(function() Controls.clear_aim_assist() end) end
    pcall(function() Window:Destroy() end)
    local function purgeGui(container)
        if not container then return end
        pcall(function()
            for _, g in ipairs(container:GetChildren()) do
                if g.Name == "WOG_Watermark" or g.Name == "WOG_CustomUI" or g.Name == "WOG_NeverloseUI" or g.Name == "WOG_Notify" or g.Name == "WOG_ESPCount" then
                    g:Destroy()
                end
            end
        end)
    end
    pcall(function() if gethui then purgeGui(gethui()) end end)
    purgeGui(CoreGui)
    purgeGui(LP:FindFirstChild("PlayerGui"))
    if notifGui and notifGui.Parent then notifGui:Destroy() end
    if espCountGui and espCountGui.Parent then espCountGui:Destroy() end
    if wmGui and wmGui.Parent then wmGui:Destroy() end
    ENV.WOG_TRACER = nil
end

API.Config = Config
API.State = State
API.Weapon = Weapon
API.Controls = Controls
ENV.WOG_TRACER = API

SafeSelectTab(CombatTab)
