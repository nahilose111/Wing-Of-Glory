-- Radius Security: Key System, Tiered Script Loader & Live Server Sync
-- Worker: https://radius-key-api.swiftexploit2011.workers.dev

if not game:IsLoaded() then game.Loaded:Wait() end

local Players            = game:GetService("Players")
local HttpService        = game:GetService("HttpService")
local TweenService       = game:GetService("TweenService")
local UserInputService   = game:GetService("UserInputService")
local MarketplaceService = game:GetService("MarketplaceService")
local RunService         = game:GetService("RunService")
local StarterGui         = game:GetService("StarterGui")
local CoreGui            = game:GetService("CoreGui")

local LP = Players.LocalPlayer
if not LP then return end

local ENV = getgenv and getgenv() or _G
if ENV.RADIUS_LOADER_STOP then pcall(ENV.RADIUS_LOADER_STOP) end

-- ============================================================================
-- CONFIGURATION
-- ============================================================================
local RADIUS_API_URL     = "https://radius-key-api.swiftexploit2011.workers.dev"
local NORMAL_SCRIPT_URL  = "https://raw.githubusercontent.com/zunixontop-ui/patch/refs/heads/main/main.lua"
local VIP_SCRIPT_URL     = "https://raw.githubusercontent.com/zunixontop-ui/patch/refs/heads/main/main.lua"
local HEARTBEAT_INTERVAL = 5  -- Seconds between /check syncs

local CONFIG_FOLDER      = "WOG_Configs"
local KEY_FILE           = CONFIG_FOLDER .. "/radius_key.txt"
local HWID_FILE          = CONFIG_FOLDER .. "/radius_hwid.txt"

pcall(function()
    if isfolder and makefolder and not isfolder(CONFIG_FOLDER) then
        makefolder(CONFIG_FOLDER)
    end
end)

-- Tier visual profiles matching Radius Web Dashboard (Standard, VIP, Lifetime, Trial, Reseller)
local TIER_THEMES = {
    vip = {
        label    = "VIP",
        badge    = "VIP ACCESS",
        subtitle = "Exclusive VIP Tier • Full Script Access",
        accent   = Color3.fromRGB(250, 204, 21),
        accent2  = Color3.fromRGB(245, 158, 11),
        bgTint   = Color3.fromRGB(38, 29, 10),
        btnText  = Color3.fromRGB(18, 12, 4),
    },
    lifetime = {
        label    = "Lifetime",
        badge    = "LIFETIME",
        subtitle = "Permanent License • Priority Access",
        accent   = Color3.fromRGB(192, 132, 252),
        accent2  = Color3.fromRGB(236, 72, 153),
        bgTint   = Color3.fromRGB(32, 16, 46),
        btnText  = Color3.fromRGB(16, 8, 24),
    },
    reseller = {
        label    = "Reseller",
        badge    = "RESELLER",
        subtitle = "Partner License • Active",
        accent   = Color3.fromRGB(52, 211, 153),
        accent2  = Color3.fromRGB(16, 185, 129),
        bgTint   = Color3.fromRGB(12, 36, 28),
        btnText  = Color3.fromRGB(6, 20, 14),
    },
    trial = {
        label    = "Trial",
        badge    = "TRIAL KEY",
        subtitle = "Evaluation License • Time Limited",
        accent   = Color3.fromRGB(56, 189, 248),
        accent2  = Color3.fromRGB(59, 130, 246),
        bgTint   = Color3.fromRGB(14, 28, 44),
        btnText  = Color3.fromRGB(8, 16, 28),
    },
    standard = {
        label    = "Standard",
        badge    = "STANDARD",
        subtitle = "Standard License • Active",
        accent   = Color3.fromRGB(0, 240, 255),
        accent2  = Color3.fromRGB(37, 99, 235),
        bgTint   = Color3.fromRGB(10, 32, 42),
        btnText  = Color3.fromRGB(6, 16, 22),
    },
}

local function getTierTheme(tierName)
    local key = tostring(tierName or "Standard"):lower():gsub("%s+", "")
    return TIER_THEMES[key] or TIER_THEMES.standard
end

-- ============================================================================
-- HTTP, IDENTITY & STORAGE HELPERS
-- ============================================================================
local function getRequestFn()
    return (syn and syn.request)
        or http_request
        or request
        or (http and http.request)
        or (fluxus and fluxus.request)
end

local function radiusRequest(method, path, payload)
    local reqFn = getRequestFn()
    if type(reqFn) ~= "function" then
        return nil, "Executor has no HTTP request function", 0
    end
    local headers = { ["Accept"] = "application/json" }
    local bodyStr = nil
    if payload ~= nil then
        headers["Content-Type"] = "application/json"
        local okEnc, enc = pcall(HttpService.JSONEncode, HttpService, payload)
        if not okEnc then return nil, "JSON encode failed", 0 end
        bodyStr = enc
    end

    local okReq, res = pcall(reqFn, {
        Url     = RADIUS_API_URL .. path,
        Method  = method,
        Headers = headers,
        Body    = bodyStr,
    })
    if not okReq or type(res) ~= "table" then
        return nil, "Network error: " .. tostring(res), 0
    end

    local code = tonumber(res.StatusCode or res.status_code) or 0
    local decoded = nil
    if type(res.Body) == "string" and res.Body ~= "" then
        local okDec, d = pcall(HttpService.JSONDecode, HttpService, res.Body)
        if okDec and type(d) == "table" then decoded = d end
    end
    return decoded, nil, code
end

local function fetchUrl(url)
    local okGet, body = pcall(function() return game:HttpGet(url) end)
    if okGet and type(body) == "string" and #body > 0 then
        return body, nil
    end
    local reqFn = getRequestFn()
    if type(reqFn) == "function" then
        local okReq, res = pcall(reqFn, { Url = url, Method = "GET" })
        if okReq and type(res) == "table" and tonumber(res.StatusCode or res.status_code) == 200 and type(res.Body) == "string" then
            return res.Body, nil
        end
    end
    return nil, "Failed to download script from GitHub"
end

local cachedHwid, cachedPlace, cachedExec
local function getHwid()
    if cachedHwid then return cachedHwid end
    local raw
    if type(gethwid) == "function" then
        local ok, h = pcall(gethwid)
        if ok and type(h) == "string" then raw = h:gsub("[^a-zA-Z0-9%-_]", "") end
    end
    if not raw or #raw < 4 then
        pcall(function()
            if isfile and readfile and isfile(HWID_FILE) then
                local s = tostring(readfile(HWID_FILE) or ""):gsub("[^a-zA-Z0-9%-_]", "")
                if #s >= 4 then raw = s end
            end
        end)
    end
    if not raw or #raw < 4 then
        raw = HttpService:GenerateGUID(false):gsub("[^a-zA-Z0-9%-_]", "")
        pcall(function() if writefile then writefile(HWID_FILE, raw) end end)
    end
    cachedHwid = raw
    return raw
end

local function getPlaceName()
    if cachedPlace then return cachedPlace end
    local name = "Wing Of Glory"
    pcall(function()
        local info = MarketplaceService:GetProductInfo(game.PlaceId)
        if info and type(info.Name) == "string" and info.Name ~= "" then
            name = info.Name:sub(1, 80)
        end
    end)
    cachedPlace = name
    return name
end

local function getExecName()
    if cachedExec then return cachedExec end
    local name = "Unknown"
    if type(identifyexecutor) == "function" then
        local ok, res = pcall(identifyexecutor)
        if ok and type(res) == "string" and res ~= "" then name = res:sub(1, 32) end
    end
    cachedExec = name
    return name
end

local function readSavedKey()
    local k = ""
    pcall(function()
        if isfile and readfile and isfile(KEY_FILE) then
            k = tostring(readfile(KEY_FILE) or ""):gsub("^%s+", ""):gsub("%s+$", "")
        end
    end)
    return k
end

local function saveKey(k)
    pcall(function() if writefile then writefile(KEY_FILE, tostring(k or "")) end end)
end

local function clearSavedKey()
    pcall(function()
        if delfile and isfile and isfile(KEY_FILE) then delfile(KEY_FILE)
        elseif writefile then writefile(KEY_FILE, "") end
    end)
end

local function getPublicInfo()
    local data = radiusRequest("GET", "/api/public/info", nil)
    return type(data) == "table" and data.success == true and data or nil
end

local function formatError(data, netErr, code)
    if netErr then return netErr end
    if type(data) ~= "table" then return "Server error (HTTP " .. tostring(code) .. ")" end
    local m = tostring(data.message or "Verification failed")
    if m == "MAINTENANCE" then
        return "Maintenance: " .. tostring(data.reason or "System maintenance")
    elseif m == "KICKED" then
        return "Kicked: " .. tostring(data.reason or "Access revoked")
    elseif m == "PAUSED" then
        return "Paused: " .. tostring(data.reason or "License paused")
    elseif m == "EXPIRED" then
        local exp = tonumber(data.expires_at)
        return exp and ("Key expired (" .. os.date("%Y-%m-%d %H:%M", exp) .. ")") or "Key expired"
    end
    return m
end

local function formatRemaining(expiresAt, serverTime, tierName)
    if tostring(tierName or ""):lower() == "lifetime" then
        return "Never (Lifetime)"
    end
    local exp = tonumber(expiresAt)
    if not exp then return "Unknown" end
    local now = tonumber(serverTime) or os.time()
    local diff = exp - now
    if diff <= 0 then return "Expired" end
    if diff > 86400 * 1000 then return "Never (Lifetime)" end
    local days = math.floor(diff / 86400)
    local hours = math.floor((diff % 86400) / 3600)
    local mins = math.floor((diff % 3600) / 60)
    if days > 0 then
        return string.format("%dd %dh left", days, hours)
    elseif hours > 0 then
        return string.format("%dh %dm left", hours, mins)
    else
        return string.format("%dm left", math.max(1, mins))
    end
end

local function checkKey(keyStr)
    local cleanKey = tostring(keyStr or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if cleanKey == "" then return false, "Please enter your license key.", nil end
    local data, netErr, code = radiusRequest("POST", "/check", {
        key       = cleanKey,
        hwid      = getHwid(),
        username  = tostring(LP.Name or "Unknown"):sub(1, 30),
        user_id   = tonumber(LP.UserId) or 0,
        last_game = getPlaceName(),
        place_id  = tonumber(game.PlaceId) or 0,
        job_id    = tostring(game.JobId or ""):sub(1, 64),
        executor  = getExecName(),
    })
    if data and data.success == true then
        return true, cleanKey, data
    end
    return false, formatError(data, netErr, code), data
end

local function ackMessage(keyStr)
    if not keyStr or keyStr == "" then return end
    pcall(radiusRequest, "POST", "/client/ack_message", {
        key      = keyStr,
        hwid     = getHwid(),
        username = tostring(LP.Name or "Unknown"):sub(1, 30),
    })
end

local function isKickableAuthError(data)
    if type(data) ~= "table" then return false, nil end
    local m = tostring(data.message or "")
    if m == "KICKED" then
        local reason = tostring(data.reason or "Access revoked")
        return true, "[Radius Security] Kicked: " .. reason
    elseif m == "EXPIRED" then
        local exp = tonumber(data.expires_at)
        local expStr = exp and (" (" .. os.date("%Y-%m-%d %H:%M", exp) .. ")") or ""
        return true, "[Radius Security] Key expired" .. expStr
    elseif m == "Key not found or deleted" then
        return true, "[Radius Security] " .. m
    end
    return false, nil
end

local function forceKickPlayer(kickMsg)
    local msg = tostring(kickMsg or "[Radius Security] Session terminated")
    -- Call Kick on Heartbeat (required by several executors when called from async tasks)
    local fired = false
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if fired then return end
        fired = true
        if conn then conn:Disconnect() end
        pcall(function() LP:Kick(msg) end)
    end)
    pcall(function() LP:Kick(msg) end)
    task.delay(1.8, function()
        if LP and LP.Parent == Players then
            pcall(function() LP:Kick(msg) end)
            pcall(function() game:Shutdown() end)
        end
    end)
end

local function kickPlayerWithReason(data)
    local shouldKick, kickMsg = isKickableAuthError(data)
    if not shouldKick then return false end
    if tostring(data and data.message or "") == "Key not found or deleted" then
        clearSavedKey()
    end
    if ENV.WOG_TRACER and ENV.WOG_TRACER.Unload then
        pcall(ENV.WOG_TRACER.Unload)
    end
    forceKickPlayer(kickMsg)
    return true
end

-- ============================================================================
-- UI HELPERS & SERVER MESSAGE POPUP
-- ============================================================================
local function getGuiParent()
    local p
    pcall(function() if gethui then p = gethui() end end)
    if p then return p end
    return CoreGui
end

local function purgeOldGui(name)
    local root = getGuiParent()
    pcall(function()
        local f = root:FindFirstChild(name)
        if f then f:Destroy() end
    end)
    pcall(function()
        local pg = LP:FindFirstChild("PlayerGui")
        local f = pg and pg:FindFirstChild(name)
        if f then f:Destroy() end
    end)
end

local function tween(obj, props, dur, style)
    TweenService:Create(obj, TweenInfo.new(dur or 0.18, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

local function bindHover(btn, baseCol, hoverCol)
    local c1 = btn.MouseEnter:Connect(function() tween(btn, { BackgroundColor3 = hoverCol }, 0.14) end)
    local c2 = btn.MouseLeave:Connect(function() tween(btn, { BackgroundColor3 = baseCol }, 0.14) end)
    return c1, c2
end

local function makeDraggable(dragHandle, targetFrame, conns)
    local dragging, dragStart, startPos = false, nil, nil
    conns[#conns + 1] = dragHandle.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true; dragStart = inp.Position; startPos = targetFrame.Position
        end
    end)
    conns[#conns + 1] = UserInputService.InputChanged:Connect(function(inp)
        if dragging and inp.UserInputType == Enum.UserInputType.MouseMovement then
            local d = inp.Position - dragStart
            targetFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)
    conns[#conns + 1] = UserInputService.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
end

local function notifyOS(title, text)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title    = tostring(title or "Radius Security"),
            Text     = tostring(text or ""),
            Duration = 5,
        })
    end)
end

local function showServerMessageToast(heading, msgText, accentCol, keyForAck)
    if not msgText or tostring(msgText) == "" then return end
    purgeOldGui("WOG_ServerMsg")

    local col = accentCol or Color3.fromRGB(0, 240, 255)
    local gui = Instance.new("ScreenGui")
    gui.Name = "WOG_ServerMsg"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.DisplayOrder = 1000
    if not pcall(function() gui.Parent = getGuiParent() end) then
        gui.Parent = LP:WaitForChild("PlayerGui")
    end

    local card = Instance.new("Frame")
    card.AnchorPoint = Vector2.new(0.5, 0)
    card.Position = UDim2.new(0.5, 0, 0, -104)
    card.Size = UDim2.new(0, 460, 0, 90)
    card.BackgroundColor3 = Color3.fromRGB(18, 18, 18)
    card.BackgroundTransparency = 0.02
    card.BorderSizePixel = 0
    card.ClipsDescendants = true
    card.Parent = gui
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 14)
    local stroke = Instance.new("UIStroke", card)
    stroke.Color = Color3.fromRGB(46, 46, 46)
    stroke.Thickness = 1

    local topBar = Instance.new("Frame")
    topBar.Size = UDim2.new(0, 3, 1, -24)
    topBar.Position = UDim2.new(0, 10, 0, 12)
    topBar.BackgroundColor3 = col
    topBar.BorderSizePixel = 0
    topBar.Parent = card
    Instance.new("UICorner", topBar).CornerRadius = UDim.new(1, 0)

    local hLbl = Instance.new("TextLabel")
    hLbl.Size = UDim2.new(1, -100, 0, 16)
    hLbl.Position = UDim2.new(0, 14, 0, 12)
    hLbl.BackgroundTransparency = 1
    hLbl.Font = Enum.Font.GothamBold
    hLbl.TextSize = 11
    hLbl.TextXAlignment = Enum.TextXAlignment.Left
    hLbl.TextColor3 = col
    hLbl.Text = tostring(heading or "SERVER MESSAGE")
    hLbl.Parent = card

    local bLbl = Instance.new("TextLabel")
    bLbl.Size = UDim2.new(1, -104, 0, 46)
    bLbl.Position = UDim2.new(0, 14, 0, 32)
    bLbl.BackgroundTransparency = 1
    bLbl.Font = Enum.Font.Gotham
    bLbl.TextSize = 12
    bLbl.TextWrapped = true
    bLbl.TextTruncate = Enum.TextTruncate.AtEnd
    bLbl.TextXAlignment = Enum.TextXAlignment.Left
    bLbl.TextYAlignment = Enum.TextYAlignment.Top
    bLbl.TextColor3 = Color3.fromRGB(230, 230, 230)
    bLbl.Text = tostring(msgText)
    bLbl.Parent = card

    local okBtn = Instance.new("TextButton")
    okBtn.Size = UDim2.new(0, 64, 0, 30)
    okBtn.Position = UDim2.new(1, -78, 0.5, -13)
    okBtn.BackgroundColor3 = Color3.fromRGB(28, 28, 28)
    okBtn.BorderSizePixel = 0
    okBtn.Font = Enum.Font.GothamBold
    okBtn.TextSize = 11
    okBtn.TextColor3 = col
    okBtn.Text = "OK"
    okBtn.AutoButtonColor = false
    okBtn.Parent = card
    Instance.new("UICorner", okBtn).CornerRadius = UDim.new(0, 8)
    local okStroke = Instance.new("UIStroke", okBtn)
    okStroke.Color = Color3.fromRGB(52, 52, 52); okStroke.Thickness = 1

    tween(card, { Position = UDim2.new(0.5, 0, 0, 22) }, 0.24, Enum.EasingStyle.Quad)

    local closed = false
    local function dismiss()
        if closed then return end
        closed = true
        if keyForAck then task.spawn(ackMessage, keyForAck) end
        tween(card, { Position = UDim2.new(0.5, 0, 0, -104) }, 0.18)
        task.delay(0.2, function() pcall(function() gui:Destroy() end) end)
    end

    okBtn.MouseButton1Click:Connect(dismiss)
    task.delay(9, dismiss)
end

-- ============================================================================
-- STEP 1: KEY GATE UI (MemeSense Style — Enlarged & Reorganized)
-- ============================================================================
local function runKeyGate(publicInfo)
    purgeOldGui("WOG_KeyGate")

    local gateGui = Instance.new("ScreenGui")
    gateGui.Name = "WOG_KeyGate"
    gateGui.ResetOnSpawn = false
    gateGui.IgnoreGuiInset = true
    gateGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gateGui.DisplayOrder = 999
    if not pcall(function() gateGui.Parent = getGuiParent() end) then
        gateGui.Parent = LP:WaitForChild("PlayerGui")
    end

    local accent = (publicInfo and publicInfo.maintenance_mode)
        and Color3.fromRGB(245, 158, 11)
        or Color3.fromRGB(142, 210, 60)

    local card = Instance.new("Frame")
    card.AnchorPoint = Vector2.new(0.5, 0.5)
    card.Position = UDim2.new(0.5, 0, 0.5, 12)
    card.Size = UDim2.new(0, 460, 0, 268)
    card.BackgroundColor3 = Color3.fromRGB(18, 18, 18)
    card.BackgroundTransparency = 1
    card.BorderSizePixel = 0
    card.ClipsDescendants = true
    card.Parent = gateGui
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 14)

    local cardStroke = Instance.new("UIStroke", card)
    cardStroke.Color = Color3.fromRGB(46, 46, 46)
    cardStroke.Thickness = 1
    cardStroke.Transparency = 1

    -- Rounded top accent bar
    local accentLine = Instance.new("Frame")
    accentLine.Size = UDim2.new(1, -36, 0, 3)
    accentLine.Position = UDim2.new(0, 18, 0, 0)
    accentLine.BackgroundColor3 = accent
    accentLine.BorderSizePixel = 0
    accentLine.Parent = card
    Instance.new("UICorner", accentLine).CornerRadius = UDim.new(1, 0)

    -- Header (Draggable)
    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 40)
    header.Position = UDim2.new(0, 0, 0, 3)
    header.BackgroundColor3 = Color3.fromRGB(22, 22, 22)
    header.BorderSizePixel = 0
    header.Parent = card
    Instance.new("UICorner", header).CornerRadius = UDim.new(0, 14)

    local headerDiv = Instance.new("Frame")
    headerDiv.Size = UDim2.new(1, 0, 0, 1)
    headerDiv.Position = UDim2.new(0, 0, 1, -1)
    headerDiv.BackgroundColor3 = Color3.fromRGB(36, 36, 36)
    headerDiv.BorderSizePixel = 0
    headerDiv.Parent = header

    local titleLbl = Instance.new("TextLabel")
    titleLbl.Size = UDim2.new(0, 72, 1, 0)
    titleLbl.Position = UDim2.new(0, 16, 0, 0)
    titleLbl.BackgroundTransparency = 1
    titleLbl.Font = Enum.Font.GothamBold
    titleLbl.TextSize = 14
    titleLbl.TextXAlignment = Enum.TextXAlignment.Left
    titleLbl.TextColor3 = Color3.fromRGB(240, 240, 240)
    titleLbl.Text = "RADIUS"
    titleLbl.Parent = header

    local subLbl = Instance.new("TextLabel")
    subLbl.Size = UDim2.new(1, -140, 1, 0)
    subLbl.Position = UDim2.new(0, 78, 0, 0)
    subLbl.BackgroundTransparency = 1
    subLbl.Font = Enum.Font.GothamSemibold
    subLbl.TextSize = 11
    subLbl.TextXAlignment = Enum.TextXAlignment.Left
    subLbl.TextColor3 = accent
    subLbl.Text = "|  KEY SYSTEM"
    subLbl.Parent = header

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 30, 0, 26)
    closeBtn.Position = UDim2.new(1, -40, 0.5, -13)
    closeBtn.BackgroundColor3 = Color3.fromRGB(28, 28, 28)
    closeBtn.BorderSizePixel = 0
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.TextSize = 15
    closeBtn.TextColor3 = Color3.fromRGB(170, 170, 170)
    closeBtn.Text = "×"
    closeBtn.AutoButtonColor = false
    closeBtn.Parent = header
    Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 8)

    -- Main Groupbox Panel
    local box = Instance.new("Frame")
    box.Size = UDim2.new(1, -32, 0, 174)
    box.Position = UDim2.new(0, 16, 0, 56)
    box.BackgroundColor3 = Color3.fromRGB(23, 23, 23)
    box.BorderSizePixel = 0
    box.Parent = card
    Instance.new("UICorner", box).CornerRadius = UDim.new(0, 10)
    local boxStroke = Instance.new("UIStroke", box)
    boxStroke.Color = Color3.fromRGB(38, 38, 38)
    boxStroke.Thickness = 1

    local keyTitle = Instance.new("TextLabel")
    keyTitle.Size = UDim2.new(0.6, 0, 0, 18)
    keyTitle.Position = UDim2.new(0, 14, 0, 10)
    keyTitle.BackgroundTransparency = 1
    keyTitle.Font = Enum.Font.GothamBold
    keyTitle.TextSize = 11
    keyTitle.TextXAlignment = Enum.TextXAlignment.Left
    keyTitle.TextColor3 = Color3.fromRGB(205, 205, 205)
    keyTitle.Text = "AUTHENTICATION"
    keyTitle.Parent = box

    local keyHint = Instance.new("TextLabel")
    keyHint.Size = UDim2.new(0.35, 0, 0, 18)
    keyHint.Position = UDim2.new(0.65, -14, 0, 10)
    keyHint.BackgroundTransparency = 1
    keyHint.Font = Enum.Font.Gotham
    keyHint.TextSize = 10
    keyHint.TextXAlignment = Enum.TextXAlignment.Right
    keyHint.TextColor3 = Color3.fromRGB(115, 115, 115)
    keyHint.Text = "License Key"
    keyHint.Parent = box

    local boxDiv = Instance.new("Frame")
    boxDiv.Size = UDim2.new(1, -28, 0, 1)
    boxDiv.Position = UDim2.new(0, 14, 0, 32)
    boxDiv.BackgroundColor3 = Color3.fromRGB(36, 36, 36)
    boxDiv.BorderSizePixel = 0
    boxDiv.Parent = box

    local inputWrap = Instance.new("Frame")
    inputWrap.Size = UDim2.new(1, -28, 0, 38)
    inputWrap.Position = UDim2.new(0, 14, 0, 44)
    inputWrap.BackgroundColor3 = Color3.fromRGB(14, 14, 14)
    inputWrap.BorderSizePixel = 0
    inputWrap.Parent = box
    Instance.new("UICorner", inputWrap).CornerRadius = UDim.new(0, 8)
    local inputStroke = Instance.new("UIStroke", inputWrap)
    inputStroke.Color = Color3.fromRGB(46, 46, 46)
    inputStroke.Thickness = 1

    local keyBox = Instance.new("TextBox")
    keyBox.Size = UDim2.new(1, -22, 1, 0)
    keyBox.Position = UDim2.new(0, 11, 0, 0)
    keyBox.BackgroundTransparency = 1
    keyBox.Font = Enum.Font.GothamMedium
    keyBox.TextSize = 13
    keyBox.TextXAlignment = Enum.TextXAlignment.Left
    keyBox.TextColor3 = Color3.fromRGB(238, 238, 238)
    keyBox.PlaceholderColor3 = Color3.fromRGB(95, 95, 95)
    keyBox.PlaceholderText = "Paste your license key here..."
    keyBox.Text = readSavedKey()
    keyBox.ClearTextOnFocus = false
    keyBox.Parent = inputWrap

    local btnRow = Instance.new("Frame")
    btnRow.Size = UDim2.new(1, -28, 0, 34)
    btnRow.Position = UDim2.new(0, 14, 0, 92)
    btnRow.BackgroundTransparency = 1
    btnRow.Parent = box

    local checkBtn = Instance.new("TextButton")
    checkBtn.Size = UDim2.new(0.60, -5, 1, 0)
    checkBtn.BackgroundColor3 = accent
    checkBtn.BorderSizePixel = 0
    checkBtn.Font = Enum.Font.GothamBold
    checkBtn.TextSize = 12
    checkBtn.TextColor3 = Color3.fromRGB(14, 14, 14)
    checkBtn.Text = "Check Key"
    checkBtn.AutoButtonColor = false
    checkBtn.Parent = btnRow
    Instance.new("UICorner", checkBtn).CornerRadius = UDim.new(0, 8)

    local getKeyBtn = Instance.new("TextButton")
    getKeyBtn.Size = UDim2.new(0.40, -5, 1, 0)
    getKeyBtn.Position = UDim2.new(0.60, 5, 0, 0)
    getKeyBtn.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
    getKeyBtn.BorderSizePixel = 0
    getKeyBtn.Font = Enum.Font.GothamSemibold
    getKeyBtn.TextSize = 12
    getKeyBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
    getKeyBtn.Text = "Get Key"
    getKeyBtn.AutoButtonColor = false
    getKeyBtn.Parent = btnRow
    Instance.new("UICorner", getKeyBtn).CornerRadius = UDim.new(0, 8)
    local getKeyStroke = Instance.new("UIStroke", getKeyBtn)
    getKeyStroke.Color = Color3.fromRGB(50, 50, 50)
    getKeyStroke.Thickness = 1

    local statusBox = Instance.new("Frame")
    statusBox.Size = UDim2.new(1, -28, 0, 32)
    statusBox.Position = UDim2.new(0, 14, 0, 134)
    statusBox.BackgroundColor3 = Color3.fromRGB(15, 15, 15)
    statusBox.BorderSizePixel = 0
    statusBox.Parent = box
    Instance.new("UICorner", statusBox).CornerRadius = UDim.new(0, 8)

    local statusBar = Instance.new("Frame")
    statusBar.Size = UDim2.new(0, 3, 1, -12)
    statusBar.Position = UDim2.new(0, 4, 0, 6)
    statusBar.BackgroundColor3 = accent
    statusBar.BorderSizePixel = 0
    statusBar.Parent = statusBox
    Instance.new("UICorner", statusBar).CornerRadius = UDim.new(1, 0)

    local statusLbl = Instance.new("TextLabel")
    statusLbl.Size = UDim2.new(1, -20, 1, 0)
    statusLbl.Position = UDim2.new(0, 10, 0, 0)
    statusLbl.BackgroundTransparency = 1
    statusLbl.Font = Enum.Font.Gotham
    statusLbl.TextSize = 11
    statusLbl.TextTruncate = Enum.TextTruncate.AtEnd
    statusLbl.TextXAlignment = Enum.TextXAlignment.Left
    statusLbl.TextColor3 = Color3.fromRGB(160, 160, 160)
    if publicInfo and publicInfo.maintenance_mode then
        statusLbl.Text = "Maintenance: " .. tostring(publicInfo.maintenance_msg or "System maintenance")
        statusLbl.TextColor3 = Color3.fromRGB(245, 158, 11)
    else
        statusLbl.Text = "Ready. Enter your key or click Get Key."
    end
    statusLbl.Parent = statusBox

    -- Footer Bar
    local footer = Instance.new("Frame")
    footer.Size = UDim2.new(1, 0, 0, 26)
    footer.Position = UDim2.new(0, 0, 1, -26)
    footer.BackgroundColor3 = Color3.fromRGB(14, 14, 14)
    footer.BorderSizePixel = 0
    footer.Parent = card
    Instance.new("UICorner", footer).CornerRadius = UDim.new(0, 14)

    local edgeTag = publicInfo and publicInfo.edge and ("Edge: " .. tostring(publicInfo.edge)) or "Edge: AUTO"
    local footLeft = Instance.new("TextLabel")
    footLeft.Size = UDim2.new(0.65, 0, 1, 0)
    footLeft.Position = UDim2.new(0, 16, 0, 0)
    footLeft.BackgroundTransparency = 1
    footLeft.Font = Enum.Font.Gotham
    footLeft.TextSize = 10
    footLeft.TextXAlignment = Enum.TextXAlignment.Left
    footLeft.TextColor3 = Color3.fromRGB(110, 110, 110)
    footLeft.Text = "Radius CLient  •  " .. edgeTag
    footLeft.Parent = footer

    local footRight = Instance.new("TextLabel")
    footRight.Size = UDim2.new(0.3, 0, 1, 0)
    footRight.Position = UDim2.new(0.7, -16, 0, 0)
    footRight.BackgroundTransparency = 1
    footRight.Font = Enum.Font.Gotham
    footRight.TextSize = 10
    footRight.TextXAlignment = Enum.TextXAlignment.Right
    footRight.TextColor3 = Color3.fromRGB(110, 110, 110)
    footRight.Text = "v4.0"
    footRight.Parent = footer

    tween(card, { Position = UDim2.new(0.5, 0, 0.5, 0), BackgroundTransparency = 0.02 }, 0.2)
    tween(cardStroke, { Transparency = 0 }, 0.2)

    local conns = {}
    local c1, c2 = bindHover(checkBtn, accent, accent:Lerp(Color3.new(1, 1, 1), 0.16))
    local c3, c4 = bindHover(getKeyBtn, Color3.fromRGB(30, 30, 30), Color3.fromRGB(40, 40, 40))
    local c5, c6 = bindHover(closeBtn, Color3.fromRGB(28, 28, 28), Color3.fromRGB(170, 50, 55))
    conns[#conns + 1] = c1; conns[#conns + 1] = c2
    conns[#conns + 1] = c3; conns[#conns + 1] = c4
    conns[#conns + 1] = c5; conns[#conns + 1] = c6
    conns[#conns + 1] = keyBox.Focused:Connect(function() tween(inputStroke, { Color = accent }, 0.12) end)
    conns[#conns + 1] = keyBox.FocusLost:Connect(function() tween(inputStroke, { Color = Color3.fromRGB(46, 46, 46) }, 0.12) end)
    makeDraggable(header, card, conns)

    local function setStatus(text, col)
        local c = col or Color3.fromRGB(160, 160, 160)
        statusLbl.Text = tostring(text or "")
        statusLbl.TextColor3 = c
        statusBar.BackgroundColor3 = c
    end

    local authEvent = Instance.new("BindableEvent")
    local busy, resolved = false, false
    local authedKey, authedData = nil, nil

    local function finish(ok)
        if resolved then return end
        resolved = true
        authEvent:Fire(ok)
    end

    local function verify(k)
        if busy or resolved then return end
        busy = true
        checkBtn.Text = "Checking..."
        setStatus("Verifying key with Radius Edge...", Color3.fromRGB(190, 190, 190))

        local ok, resOrErr, data = checkKey(k)
        if ok then
            authedKey = resOrErr
            authedData = data
            saveKey(authedKey)
            local theme = getTierTheme(data and data.tier)
            setStatus("Verified (" .. theme.label .. "). Opening loader...", theme.accent)
            task.wait(0.18)
            finish(true)
        else
            setStatus(resOrErr, Color3.fromRGB(240, 88, 88))
            checkBtn.Text = "Check Key"
            if isKickableAuthError(data) then
                task.wait(0.45)
                finish(false)
                kickPlayerWithReason(data)
            end
        end
        busy = false
    end

    conns[#conns + 1] = checkBtn.MouseButton1Click:Connect(function()
        task.spawn(verify, keyBox.Text)
    end)

    conns[#conns + 1] = getKeyBtn.MouseButton1Click:Connect(function()
        local url = RADIUS_API_URL .. "/getkey"
        local clip = setclipboard or toclipboard or (Clipboard and Clipboard.set)
        if type(clip) == "function" then
            pcall(clip, url)
            setStatus("Copied Get Key URL to clipboard.", Color3.fromRGB(142, 210, 60))
        else
            setStatus(url, Color3.fromRGB(245, 190, 75))
        end
    end)

    conns[#conns + 1] = closeBtn.MouseButton1Click:Connect(function()
        finish(false)
    end)

    if keyBox.Text ~= "" then
        task.spawn(verify, keyBox.Text)
    end

    local accepted = authEvent.Event:Wait()
    authEvent:Destroy()
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end

    tween(card, { Position = UDim2.new(0.5, 0, 0.5, 10), BackgroundTransparency = 1 }, 0.14)
    tween(cardStroke, { Transparency = 1 }, 0.14)
    task.wait(0.14)
    pcall(function() gateGui:Destroy() end)

    if not accepted then return nil, nil end
    return authedKey, authedData
end

-- ============================================================================
-- STEP 2: REDESIGNED RADIUS LOADER UI (2-Column + Server Msg + Tiered Scripts)
-- ============================================================================
local function buildScriptCatalog(tierName, serverScripts)
    local isVip = tostring(tierName or ""):lower() == "vip"

    local normalUrl = NORMAL_SCRIPT_URL
    local vipUrl = VIP_SCRIPT_URL
    if type(serverScripts) == "table" then
        for _, s in ipairs(serverScripts) do
            if type(s) == "table" and type(s.url) == "string" and s.url ~= "" then
                local sid = tostring(s.id or ""):lower()
                if sid == "wog" and normalUrl == "" then
                    normalUrl = s.url
                elseif (sid == "wog_vip" or sid == "vip") and vipUrl == "" then
                    vipUrl = s.url
                end
            end
        end
    end

    local list = {}
    -- 1. VIP Script: ONLY shown when using a VIP key
    if isVip then
        list[#list + 1] = {
            id     = "vip_wog",
            name   = "Wing Of Glory  •  V2 ",
            desc   = "New Version,More function",
            tag    = "VIP ONLY",
            tagCol = Color3.fromRGB(250, 204, 21),
            url    = vipUrl,
            vip    = true,
        }
    end

    -- 2. Normal Script: shown for all valid keys (Standard, Trial, Reseller, Lifetime, VIP)
    list[#list + 1] = {
        id     = "normal_wog",
        name   = "Wing Of Glory  •  Standard",
        desc   = "Old Version,Dont Using",
        tag    = "STANDARD",
        tagCol = Color3.fromRGB(0, 240, 255),
        url    = normalUrl,
        vip    = false,
    }

    return list
end

local function runScriptLoader(authedKey, authedData, publicInfo)
    purgeOldGui("WOG_ScriptLoader")

    local tierName = tostring(authedData and authedData.tier or "Standard")
    local theme = getTierTheme(tierName)
    local scripts = buildScriptCatalog(tierName, authedData and authedData.scripts)
    local isVip = tostring(tierName):lower() == "vip"

    local serverMsgText = nil
    local serverMsgKind = nil
    if authedData and type(authedData.admin_msg) == "string" and authedData.admin_msg ~= "" then
        serverMsgText = authedData.admin_msg
        serverMsgKind = "ADMIN MESSAGE"
    elseif authedData and type(authedData.motd) == "string" and authedData.motd ~= "" then
        serverMsgText = authedData.motd
        serverMsgKind = "SERVER MOTD"
    end

    local loaderGui = Instance.new("ScreenGui")
    loaderGui.Name = "WOG_ScriptLoader"
    loaderGui.ResetOnSpawn = false
    loaderGui.IgnoreGuiInset = true
    loaderGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    loaderGui.DisplayOrder = 999
    if not pcall(function() loaderGui.Parent = getGuiParent() end) then
        loaderGui.Parent = LP:WaitForChild("PlayerGui")
    end

    local cardW = 720
    local extraMsgH = serverMsgText and 64 or 0
    local cardH = (isVip and 392 or 380) + extraMsgH

    local card = Instance.new("Frame")
    card.AnchorPoint = Vector2.new(0.5, 0.5)
    card.Position = UDim2.new(0.5, 0, 0.5, 12)
    card.Size = UDim2.new(0, cardW, 0, cardH)
    card.BackgroundColor3 = Color3.fromRGB(18, 18, 18)
    card.BackgroundTransparency = 1
    card.BorderSizePixel = 0
    card.ClipsDescendants = true
    card.Parent = loaderGui
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 14)

    local cardStroke = Instance.new("UIStroke", card)
    cardStroke.Color = Color3.fromRGB(46, 46, 46)
    cardStroke.Thickness = 1
    cardStroke.Transparency = 1

    -- Rounded Top Accent Bar
    local accentLine = Instance.new("Frame")
    accentLine.Size = UDim2.new(1, -36, 0, 3)
    accentLine.Position = UDim2.new(0, 18, 0, 0)
    accentLine.BackgroundColor3 = theme.accent
    accentLine.BorderSizePixel = 0
    accentLine.Parent = card
    Instance.new("UICorner", accentLine).CornerRadius = UDim.new(1, 0)

    -- Header (Draggable)
    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 42)
    header.Position = UDim2.new(0, 0, 0, 3)
    header.BackgroundColor3 = Color3.fromRGB(22, 22, 22)
    header.BorderSizePixel = 0
    header.Parent = card
    Instance.new("UICorner", header).CornerRadius = UDim.new(0, 14)

    local headerDiv = Instance.new("Frame")
    headerDiv.Size = UDim2.new(1, 0, 0, 1)
    headerDiv.Position = UDim2.new(0, 0, 1, -1)
    headerDiv.BackgroundColor3 = Color3.fromRGB(36, 36, 36)
    headerDiv.BorderSizePixel = 0
    headerDiv.Parent = header

    local titleLbl = Instance.new("TextLabel")
    titleLbl.Size = UDim2.new(0, 74, 1, 0)
    titleLbl.Position = UDim2.new(0, 16, 0, 0)
    titleLbl.BackgroundTransparency = 1
    titleLbl.Font = Enum.Font.GothamBold
    titleLbl.TextSize = 14
    titleLbl.TextXAlignment = Enum.TextXAlignment.Left
    titleLbl.TextColor3 = Color3.fromRGB(240, 240, 240)
    titleLbl.Text = "RADIUS"
    titleLbl.Parent = header

    local subLbl = Instance.new("TextLabel")
    subLbl.Size = UDim2.new(1, -260, 1, 0)
    subLbl.Position = UDim2.new(0, 78, 0, 0)
    subLbl.BackgroundTransparency = 1
    subLbl.Font = Enum.Font.GothamSemibold
    subLbl.TextSize = 11
    subLbl.TextXAlignment = Enum.TextXAlignment.Left
    subLbl.TextColor3 = Color3.fromRGB(140, 140, 140)
    subLbl.Text = "|  LOADER"
    subLbl.Parent = header

    -- Sharp Tier Badge
    local tierPill = Instance.new("Frame")
    tierPill.Size = UDim2.new(0, 108, 0, 22)
    tierPill.Position = UDim2.new(1, -158, 0.5, -11)
    tierPill.BackgroundColor3 = Color3.fromRGB(28, 28, 28)
    tierPill.BorderSizePixel = 0
    tierPill.Parent = header
    Instance.new("UICorner", tierPill).CornerRadius = UDim.new(1, 0)
    local pillStroke = Instance.new("UIStroke", tierPill)
    pillStroke.Color = theme.accent
    pillStroke.Thickness = 1

    local tierLbl = Instance.new("TextLabel")
    tierLbl.Size = UDim2.new(1, 0, 1, 0)
    tierLbl.BackgroundTransparency = 1
    tierLbl.Font = Enum.Font.GothamBold
    tierLbl.TextSize = 10
    tierLbl.TextColor3 = theme.accent
    tierLbl.Text = theme.badge
    tierLbl.Parent = tierPill

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 30, 0, 26)
    closeBtn.Position = UDim2.new(1, -40, 0.5, -13)
    closeBtn.BackgroundColor3 = Color3.fromRGB(28, 28, 28)
    closeBtn.BorderSizePixel = 0
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.TextSize = 15
    closeBtn.TextColor3 = Color3.fromRGB(170, 170, 170)
    closeBtn.Text = "×"
    closeBtn.AutoButtonColor = false
    closeBtn.Parent = header
    Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 8)

    -- Content Grid Geometry
    local padX = 16
    local bodyTop = 58
    local footH = 26
    local bodyH = cardH - bodyTop - footH - 12
    local sideW = 224
    local gap = 12

    -- Left Top Card: PROFILE
    local profileCard = Instance.new("Frame")
    profileCard.Size = UDim2.new(0, sideW, 0, 68)
    profileCard.Position = UDim2.new(0, padX, 0, bodyTop)
    profileCard.BackgroundColor3 = Color3.fromRGB(23, 23, 23)
    profileCard.BorderSizePixel = 0
    profileCard.Parent = card
    Instance.new("UICorner", profileCard).CornerRadius = UDim.new(0, 10)
    local pStroke = Instance.new("UIStroke", profileCard)
    pStroke.Color = Color3.fromRGB(38, 38, 38); pStroke.Thickness = 1

    local avBadge = Instance.new("Frame")
    avBadge.Size = UDim2.new(0, 38, 0, 38)
    avBadge.Position = UDim2.new(0, 14, 0.5, -19)
    avBadge.BackgroundColor3 = Color3.fromRGB(28, 28, 28)
    avBadge.BorderSizePixel = 0
    avBadge.ClipsDescendants = true
    avBadge.Parent = profileCard
    Instance.new("UICorner", avBadge).CornerRadius = UDim.new(0, 10)
    local avStroke = Instance.new("UIStroke", avBadge)
    avStroke.Color = theme.accent; avStroke.Thickness = 1

    local avImg = Instance.new("ImageLabel")
    avImg.Size = UDim2.new(1, 0, 1, 0)
    avImg.BackgroundTransparency = 1
    avImg.ScaleType = Enum.ScaleType.Crop
    avImg.Image = ""
    avImg.Parent = avBadge
    Instance.new("UICorner", avImg).CornerRadius = UDim.new(0, 10)

    task.spawn(function()
        local ok, content = pcall(function()
            return Players:GetUserThumbnailAsync(LP.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
        end)
        if ok and content and avImg.Parent then
            avImg.Image = content
        end
    end)

    local uNameLbl = Instance.new("TextLabel")
    uNameLbl.Size = UDim2.new(1, -68, 0, 18)
    uNameLbl.Position = UDim2.new(0, 60, 0, 15)
    uNameLbl.BackgroundTransparency = 1
    uNameLbl.Font = Enum.Font.GothamBold
    uNameLbl.TextSize = 13
    uNameLbl.TextXAlignment = Enum.TextXAlignment.Left
    uNameLbl.TextTruncate = Enum.TextTruncate.AtEnd
    uNameLbl.TextColor3 = Color3.fromRGB(238, 238, 238)
    uNameLbl.Text = tostring(LP.Name or "Player")
    uNameLbl.Parent = profileCard

    local uExecLbl = Instance.new("TextLabel")
    uExecLbl.Size = UDim2.new(1, -68, 0, 14)
    uExecLbl.Position = UDim2.new(0, 60, 0, 35)
    uExecLbl.BackgroundTransparency = 1
    uExecLbl.Font = Enum.Font.Gotham
    uExecLbl.TextSize = 11
    uExecLbl.TextXAlignment = Enum.TextXAlignment.Left
    uExecLbl.TextTruncate = Enum.TextTruncate.AtEnd
    uExecLbl.TextColor3 = Color3.fromRGB(130, 130, 130)
    uExecLbl.Text = getExecName()
    uExecLbl.Parent = profileCard

    -- Left Bottom Card: LICENSE DETAILS
    local licTop = bodyTop + 68 + 10
    local licH = bodyH - 68 - 10
    local sidebar = Instance.new("Frame")
    sidebar.Size = UDim2.new(0, sideW, 0, licH)
    sidebar.Position = UDim2.new(0, padX, 0, licTop)
    sidebar.BackgroundColor3 = Color3.fromRGB(23, 23, 23)
    sidebar.BorderSizePixel = 0
    sidebar.Parent = card
    Instance.new("UICorner", sidebar).CornerRadius = UDim.new(0, 10)
    local sideStroke = Instance.new("UIStroke", sidebar)
    sideStroke.Color = Color3.fromRGB(38, 38, 38); sideStroke.Thickness = 1

    local licHeader = Instance.new("TextLabel")
    licHeader.Size = UDim2.new(1, -24, 0, 18)
    licHeader.Position = UDim2.new(0, 12, 0, 8)
    licHeader.BackgroundTransparency = 1
    licHeader.Font = Enum.Font.GothamBold
    licHeader.TextSize = 10
    licHeader.TextXAlignment = Enum.TextXAlignment.Left
    licHeader.TextColor3 = Color3.fromRGB(195, 195, 195)
    licHeader.Text = "LICENSE"
    licHeader.Parent = sidebar

    local licDiv = Instance.new("Frame")
    licDiv.Size = UDim2.new(1, -24, 0, 1)
    licDiv.Position = UDim2.new(0, 12, 0, 28)
    licDiv.BackgroundColor3 = Color3.fromRGB(36, 36, 36)
    licDiv.BorderSizePixel = 0
    licDiv.Parent = sidebar

    local function addMetaRow(label, value, yPos, valCol)
        local k = Instance.new("TextLabel")
        k.Size = UDim2.new(0.42, -12, 0, 18)
        k.Position = UDim2.new(0, 12, 0, yPos)
        k.BackgroundTransparency = 1
        k.Font = Enum.Font.Gotham
        k.TextSize = 11
        k.TextXAlignment = Enum.TextXAlignment.Left
        k.TextColor3 = Color3.fromRGB(130, 130, 130)
        k.Text = label
        k.Parent = sidebar

        local v = Instance.new("TextLabel")
        v.Size = UDim2.new(0.58, -12, 0, 18)
        v.Position = UDim2.new(0.42, 0, 0, yPos)
        v.BackgroundTransparency = 1
        v.Font = Enum.Font.GothamSemibold
        v.TextSize = 11
        v.TextXAlignment = Enum.TextXAlignment.Right
        v.TextTruncate = Enum.TextTruncate.AtEnd
        v.TextColor3 = valCol or Color3.fromRGB(225, 225, 225)
        v.Text = tostring(value)
        v.Parent = sidebar
    end

    local expStr = formatRemaining(authedData and authedData.expires_at, authedData and authedData.server_time, tierName)
    local devStr = string.format("%s / %s", tostring(authedData and authedData.device_count or 1), tostring(authedData and authedData.max_devices or 1))
    local edgeStr = tostring(authedData and authedData.edge or "EDGE")

    addMetaRow("Tier", theme.label, 38, theme.accent)
    addMetaRow("Expires", expStr, 60)
    addMetaRow("Devices", devStr, 82)
    addMetaRow("Edge", edgeStr, 104)
    if authedData and authedData.note and authedData.note ~= "" then
        addMetaRow("Note", authedData.note, 126)
    elseif publicInfo and publicInfo.contact and publicInfo.contact.handle and publicInfo.contact.handle ~= "" then
        addMetaRow("Support", publicInfo.contact.handle, 126)
    end

    local switchBtn = Instance.new("TextButton")
    switchBtn.Size = UDim2.new(1, -24, 0, 32)
    switchBtn.Position = UDim2.new(0, 12, 1, -42)
    switchBtn.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
    switchBtn.BorderSizePixel = 0
    switchBtn.Font = Enum.Font.GothamSemibold
    switchBtn.TextSize = 11
    switchBtn.TextColor3 = Color3.fromRGB(215, 215, 215)
    switchBtn.Text = "Reset Key"
    switchBtn.AutoButtonColor = false
    switchBtn.Parent = sidebar
    Instance.new("UICorner", switchBtn).CornerRadius = UDim.new(0, 8)
    local swStroke = Instance.new("UIStroke", switchBtn)
    swStroke.Color = Color3.fromRGB(50, 50, 50); swStroke.Thickness = 1

    -- Right Column: Optional Server Message + Scripts Groupbox
    local contentX = padX + sideW + gap
    local contentW = cardW - contentX - padX
    local content = Instance.new("Frame")
    content.Size = UDim2.new(0, contentW, 0, bodyH)
    content.Position = UDim2.new(0, contentX, 0, bodyTop)
    content.BackgroundColor3 = Color3.fromRGB(23, 23, 23)
    content.BorderSizePixel = 0
    content.Parent = card
    Instance.new("UICorner", content).CornerRadius = UDim.new(0, 10)
    local cStroke = Instance.new("UIStroke", content)
    cStroke.Color = Color3.fromRGB(38, 38, 38); cStroke.Thickness = 1

    local topY = 10
    if serverMsgText then
        local msgBanner = Instance.new("Frame")
        msgBanner.Size = UDim2.new(1, -24, 0, 54)
        msgBanner.Position = UDim2.new(0, 12, 0, topY)
        msgBanner.BackgroundColor3 = Color3.fromRGB(16, 16, 16)
        msgBanner.BorderSizePixel = 0
        msgBanner.Parent = content
        Instance.new("UICorner", msgBanner).CornerRadius = UDim.new(0, 10)
        local mBar = Instance.new("Frame")
        mBar.Size = UDim2.new(0, 3, 1, -16)
        mBar.Position = UDim2.new(0, 5, 0, 8)
        mBar.BackgroundColor3 = theme.accent
        mBar.BorderSizePixel = 0
        mBar.Parent = msgBanner
        Instance.new("UICorner", mBar).CornerRadius = UDim.new(1, 0)

        local mTitle = Instance.new("TextLabel")
        mTitle.Size = UDim2.new(1, -84, 0, 16)
        mTitle.Position = UDim2.new(0, 12, 0, 6)
        mTitle.BackgroundTransparency = 1
        mTitle.Font = Enum.Font.GothamBold
        mTitle.TextSize = 10
        mTitle.TextXAlignment = Enum.TextXAlignment.Left
        mTitle.TextColor3 = theme.accent
        mTitle.Text = serverMsgKind
        mTitle.Parent = msgBanner

        local mBody = Instance.new("TextLabel")
        mBody.Size = UDim2.new(1, -86, 0, 28)
        mBody.Position = UDim2.new(0, 12, 0, 22)
        mBody.BackgroundTransparency = 1
        mBody.Font = Enum.Font.Gotham
        mBody.TextSize = 11
        mBody.TextWrapped = true
        mBody.TextTruncate = Enum.TextTruncate.AtEnd
        mBody.TextXAlignment = Enum.TextXAlignment.Left
        mBody.TextYAlignment = Enum.TextYAlignment.Top
        mBody.TextColor3 = Color3.fromRGB(228, 228, 228)
        mBody.Text = serverMsgText
        mBody.Parent = msgBanner

        if serverMsgKind == "ADMIN MESSAGE" then
            local ackBtn = Instance.new("TextButton")
            ackBtn.Size = UDim2.new(0, 56, 0, 26)
            ackBtn.Position = UDim2.new(1, -66, 0.5, -13)
            ackBtn.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
            ackBtn.BorderSizePixel = 0
            ackBtn.Font = Enum.Font.GothamBold
            ackBtn.TextSize = 10
            ackBtn.TextColor3 = theme.accent
            ackBtn.Text = "ACK"
            ackBtn.AutoButtonColor = false
            ackBtn.Parent = msgBanner
            Instance.new("UICorner", ackBtn).CornerRadius = UDim.new(0, 8)
            local abStroke = Instance.new("UIStroke", ackBtn)
            abStroke.Color = Color3.fromRGB(50, 50, 50); abStroke.Thickness = 1
            ackBtn.MouseButton1Click:Connect(function()
                ackBtn.Text = "OK"
                task.spawn(ackMessage, authedKey)
            end)
        end

        topY = topY + 64
    end

    local secTitle = Instance.new("TextLabel")
    secTitle.Size = UDim2.new(0.6, 0, 0, 18)
    secTitle.Position = UDim2.new(0, 12, 0, topY)
    secTitle.BackgroundTransparency = 1
    secTitle.Font = Enum.Font.GothamBold
    secTitle.TextSize = 11
    secTitle.TextXAlignment = Enum.TextXAlignment.Left
    secTitle.TextColor3 = Color3.fromRGB(205, 205, 205)
    secTitle.Text = "AVAILABLE SCRIPTS"
    secTitle.Parent = content

    local secCount = Instance.new("TextLabel")
    secCount.Size = UDim2.new(0.35, 0, 0, 18)
    secCount.Position = UDim2.new(0.65, -12, 0, topY)
    secCount.BackgroundTransparency = 1
    secCount.Font = Enum.Font.Gotham
    secCount.TextSize = 10
    secCount.TextXAlignment = Enum.TextXAlignment.Right
    secCount.TextColor3 = Color3.fromRGB(115, 115, 115)
    secCount.Text = tostring(#scripts) .. " AVAILABLE"
    secCount.Parent = content

    local secDiv = Instance.new("Frame")
    secDiv.Size = UDim2.new(1, -24, 0, 1)
    secDiv.Position = UDim2.new(0, 12, 0, topY + 22)
    secDiv.BackgroundColor3 = Color3.fromRGB(36, 36, 36)
    secDiv.BorderSizePixel = 0
    secDiv.Parent = content

    local listFrame = Instance.new("Frame")
    listFrame.Size = UDim2.new(1, -24, 0, #scripts * 88)
    listFrame.Position = UDim2.new(0, 12, 0, topY + 32)
    listFrame.BackgroundTransparency = 1
    listFrame.Parent = content

    local listLayout = Instance.new("UIListLayout", listFrame)
    listLayout.Padding = UDim.new(0, 10)
    listLayout.SortOrder = Enum.SortOrder.LayoutOrder

    local footerLbl = Instance.new("TextLabel")
    footerLbl.Size = UDim2.new(1, -24, 0, 20)
    footerLbl.Position = UDim2.new(0, 12, 1, -28)
    footerLbl.BackgroundTransparency = 1
    footerLbl.Font = Enum.Font.Gotham
    footerLbl.TextSize = 11
    footerLbl.TextXAlignment = Enum.TextXAlignment.Left
    footerLbl.TextTruncate = Enum.TextTruncate.AtEnd
    footerLbl.TextColor3 = Color3.fromRGB(130, 130, 130)
    footerLbl.Text = isVip
        and "VIP key verified: VIP Edition and Standard Edition are unlocked."
        or (theme.label .. " key verified: Standard Edition is unlocked.")
    footerLbl.Parent = content

    -- Bottom Status Bar
    local bottomBar = Instance.new("Frame")
    bottomBar.Size = UDim2.new(1, 0, 0, footH)
    bottomBar.Position = UDim2.new(0, 0, 1, -footH)
    bottomBar.BackgroundColor3 = Color3.fromRGB(14, 14, 14)
    bottomBar.BorderSizePixel = 0
    bottomBar.Parent = card
    Instance.new("UICorner", bottomBar).CornerRadius = UDim.new(0, 14)

    local bLeft = Instance.new("TextLabel")
    bLeft.Size = UDim2.new(0.65, 0, 1, 0)
    bLeft.Position = UDim2.new(0, 16, 0, 0)
    bLeft.BackgroundTransparency = 1
    bLeft.Font = Enum.Font.Gotham
    bLeft.TextSize = 10
    bLeft.TextXAlignment = Enum.TextXAlignment.Left
    bLeft.TextColor3 = Color3.fromRGB(110, 110, 110)
    bLeft.Text = "Radius Client  •  Live:" .. tostring(HEARTBEAT_INTERVAL) .. "s"
    bLeft.Parent = bottomBar

    local bRight = Instance.new("TextLabel")
    bRight.Size = UDim2.new(0.3, 0, 1, 0)
    bRight.Position = UDim2.new(0.7, -16, 0, 0)
    bRight.BackgroundTransparency = 1
    bRight.Font = Enum.Font.GothamBold
    bRight.TextSize = 10
    bRight.TextXAlignment = Enum.TextXAlignment.Right
    bRight.TextColor3 = theme.accent
    bRight.Text = "●  CONNECTED"
    bRight.Parent = bottomBar

    tween(card, { Position = UDim2.new(0.5, 0, 0.5, 0), BackgroundTransparency = 0.02 }, 0.2)
    tween(cardStroke, { Transparency = 0 }, 0.2)

    local conns = {}
    local c1, c2 = bindHover(closeBtn, Color3.fromRGB(28, 28, 28), Color3.fromRGB(170, 50, 55))
    local c3, c4 = bindHover(switchBtn, Color3.fromRGB(30, 30, 30), Color3.fromRGB(40, 40, 40))
    conns[#conns + 1] = c1; conns[#conns + 1] = c2
    conns[#conns + 1] = c3; conns[#conns + 1] = c4
    makeDraggable(header, card, conns)

    local selectEvent = Instance.new("BindableEvent")
    local chosenUrl = nil
    local resetRequested = false
    local closed = false

    local function resolve(url, doReset)
        if closed then return end
        closed = true
        chosenUrl = url
        resetRequested = doReset == true
        selectEvent:Fire()
    end

    for idx, item in ipairs(scripts) do
        local row = Instance.new("Frame")
        row.LayoutOrder = idx
        row.Size = UDim2.new(1, 0, 0, 76)
        row.BackgroundColor3 = Color3.fromRGB(17, 17, 17)
        row.BorderSizePixel = 0
        row.Parent = listFrame
        Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

        local rStroke = Instance.new("UIStroke", row)
        rStroke.Color = item.vip and Color3.fromRGB(150, 118, 24) or Color3.fromRGB(42, 42, 42)
        rStroke.Thickness = 1

        local rBar = Instance.new("Frame")
        rBar.Size = UDim2.new(0, 3, 1, -18)
        rBar.Position = UDim2.new(0, 5, 0, 9)
        rBar.BackgroundColor3 = item.tagCol
        rBar.BorderSizePixel = 0
        rBar.Parent = row
        Instance.new("UICorner", rBar).CornerRadius = UDim.new(1, 0)

        local sName = Instance.new("TextLabel")
        sName.Size = UDim2.new(1, -196, 0, 20)
        sName.Position = UDim2.new(0, 14, 0, 13)
        sName.BackgroundTransparency = 1
        sName.Font = Enum.Font.GothamBold
        sName.TextSize = 13
        sName.TextXAlignment = Enum.TextXAlignment.Left
        sName.TextTruncate = Enum.TextTruncate.AtEnd
        sName.TextColor3 = Color3.fromRGB(238, 238, 238)
        sName.Text = item.name
        sName.Parent = row

        local sDesc = Instance.new("TextLabel")
        sDesc.Size = UDim2.new(1, -120, 0, 20)
        sDesc.Position = UDim2.new(0, 14, 0, 40)
        sDesc.BackgroundTransparency = 1
        sDesc.Font = Enum.Font.Gotham
        sDesc.TextSize = 11
        sDesc.TextXAlignment = Enum.TextXAlignment.Left
        sDesc.TextTruncate = Enum.TextTruncate.AtEnd
        sDesc.TextColor3 = Color3.fromRGB(132, 132, 132)
        sDesc.Text = item.desc
        sDesc.Parent = row

        local tagLbl = Instance.new("TextLabel")
        tagLbl.Size = UDim2.new(0, 68, 0, 19)
        tagLbl.Position = UDim2.new(1, -180, 0, 14)
        tagLbl.BackgroundColor3 = Color3.fromRGB(28, 28, 28)
        tagLbl.BorderSizePixel = 0
        tagLbl.Font = Enum.Font.GothamBold
        tagLbl.TextSize = 9
        tagLbl.TextColor3 = item.tagCol
        tagLbl.Text = item.tag
        tagLbl.Parent = row
        Instance.new("UICorner", tagLbl).CornerRadius = UDim.new(1, 0)

        local loadBtn = Instance.new("TextButton")
        loadBtn.Size = UDim2.new(0, 88, 0, 34)
        loadBtn.Position = UDim2.new(1, -100, 0.5, -17)
        loadBtn.BackgroundColor3 = item.vip and Color3.fromRGB(250, 204, 21) or theme.accent
        loadBtn.BorderSizePixel = 0
        loadBtn.Font = Enum.Font.GothamBold
        loadBtn.TextSize = 12
        loadBtn.TextColor3 = item.vip and Color3.fromRGB(16, 12, 4) or theme.btnText
        loadBtn.Text = "Load"
        loadBtn.AutoButtonColor = false
        loadBtn.Parent = row
        Instance.new("UICorner", loadBtn).CornerRadius = UDim.new(0, 8)

        local baseCol = loadBtn.BackgroundColor3
        local hovCol = baseCol:Lerp(Color3.new(1, 1, 1), 0.16)
        local hb1, hb2 = bindHover(loadBtn, baseCol, hovCol)
        conns[#conns + 1] = hb1; conns[#conns + 1] = hb2

        conns[#conns + 1] = loadBtn.MouseButton1Click:Connect(function()
            if type(item.url) ~= "string" or item.url == "" then
                footerLbl.Text = "Missing VIP_SCRIPT_URL in loader.lua."
                footerLbl.TextColor3 = Color3.fromRGB(240, 88, 88)
                return
            end
            loadBtn.Text = "Loading..."
            footerLbl.Text = "Downloading " .. item.name .. "..."
            footerLbl.TextColor3 = item.tagCol
            resolve(item.url, false)
        end)
    end

    conns[#conns + 1] = switchBtn.MouseButton1Click:Connect(function()
        clearSavedKey()
        resolve(nil, true)
    end)

    conns[#conns + 1] = closeBtn.MouseButton1Click:Connect(function()
        resolve(nil, false)
    end)

    selectEvent.Event:Wait()
    selectEvent:Destroy()
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end

    tween(card, { Position = UDim2.new(0.5, 0, 0.5, 10), BackgroundTransparency = 1 }, 0.14)
    tween(cardStroke, { Transparency = 1 }, 0.14)
    task.wait(0.14)
    pcall(function() loaderGui:Destroy() end)

    return chosenUrl, resetRequested
end

-- ============================================================================
-- MAIN FLOW: PUBLIC INFO -> KEY GATE -> LOADER -> GITHUB EXEC + 5s HEARTBEAT
-- ============================================================================
local publicInfo = getPublicInfo()

local authedKey, authedData, targetUrl
while true do
    authedKey, authedData = runKeyGate(publicInfo)
    if not authedKey then return end

    local pickedUrl, wantReset = runScriptLoader(authedKey, authedData, publicInfo)
    if pickedUrl then
        targetUrl = pickedUrl
        break
    elseif not wantReset then
        return
    end
end

local src, dlErr = fetchUrl(targetUrl)
if not src then
    notifyOS("Radius Loader", dlErr or "Failed to fetch script")
    return
end

local fn, loadErr = loadstring(src)
if type(fn) ~= "function" then
    notifyOS("Radius Loader", "Script compile error: " .. tostring(loadErr))
    return
end

ENV.RADIUS_AUTH = {
    Key  = authedKey,
    HWID = getHwid(),
    Data = authedData,
    API  = RADIUS_API_URL,
}

-- Show server message toast if admin_msg or motd is active right after load
local lastAdminMsg = authedData and authedData.admin_msg or nil
local lastMotd = authedData and authedData.motd or nil
local tierTheme = getTierTheme(authedData and authedData.tier)
if lastAdminMsg and lastAdminMsg ~= "" then
    showServerMessageToast("ADMIN MESSAGE", lastAdminMsg, tierTheme.accent, authedKey)
elseif lastMotd and lastMotd ~= "" then
    showServerMessageToast("SERVER MOTD", lastMotd, tierTheme.accent, nil)
end

-- 5s Live Heartbeat: syncs Online status, delivers server messages, enforces kick/expiry/delete/pause
local loaderAlive = true
ENV.RADIUS_LOADER_STOP = function() loaderAlive = false end

task.spawn(function()
    while loaderAlive do
        task.wait(HEARTBEAT_INTERVAL)
        if not loaderAlive then break end
        local ok, resOrErr, data = checkKey(authedKey)
        if ok and data then
            ENV.RADIUS_AUTH.Data = data
            if data.admin_msg and data.admin_msg ~= "" and data.admin_msg ~= lastAdminMsg then
                lastAdminMsg = data.admin_msg
                showServerMessageToast("ADMIN MESSAGE", data.admin_msg, tierTheme.accent, authedKey)
            elseif data.motd and data.motd ~= "" and data.motd ~= lastMotd then
                lastMotd = data.motd
                showServerMessageToast("SERVER MOTD", data.motd, tierTheme.accent, nil)
            end
        elseif data ~= nil then
            loaderAlive = false
            notifyOS("Radius Security", tostring(resOrErr))
            if not kickPlayerWithReason(data) then
                if ENV.WOG_TRACER and ENV.WOG_TRACER.Unload then
                    pcall(ENV.WOG_TRACER.Unload)
                end
            end
            break
        end
    end
end)

fn()
