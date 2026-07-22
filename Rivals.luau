local DEFAULTS = {
    SkinChanger = {
        Enabled                = true,
        DumpSkinsToConsole     = false,
        Weapons                = {},
        GloriousEverything     = false,
        RandomizeAll           = false,
        ApplyToYourMenus       = true,
        ApplyToInterfaceImages = true,
        AutoRefreshViewModel   = true,
    },

    Lighting = {
        Enabled              = true,
        Fullbright           = true,
        FullbrightAmbient    = Color3.fromRGB(178, 178, 178),
        Brightness           = 2,
        ClockTime            = 14,
        GlobalShadows        = false,
        ExposureCompensation = 0,

        RemoveFog      = true,
        CustomFogColor = nil,

        RemoveBlur            = true,
        RemoveBloom           = false,
        RemoveColorCorrection = false,
        RemoveSunRays         = true,
        RemoveDepthOfField    = true,

        Skybox = {
            Enabled = false,
            Bk = "", Dn = "", Ft = "", Lf = "", Rt = "", Up = "",
        },

        KeepApplied     = true,
        ReapplyInterval = 2,
    },

    Camera = {
        Enabled     = false,
        FieldOfView = 90,
        LockFOV     = true,
    },

    World = {
        Enabled             = false,
        RemoveTextures      = false,
        RemoveParticles     = false,
        RemoveMeshes        = false,
        LowDetailParts      = false,
        ForcePartColor      = nil,
        ForcePartMaterial   = nil,
        ApplyToNewInstances = true,
    },

    Misc = {
        ConsoleLogs              = true,
        Notify                   = true,
        RivalsDetectTimeout      = 10,
        OnlyApplyVisualsInRivals = true,
        ReadyTimeout             = 120,
        StartupDelay             = 5,
    },
}

local function merge(base, override)
    local out = {}
    for k, v in pairs(base) do
        out[k] = (type(v) == "table") and merge(v, {}) or v
    end
    if type(override) == "table" then
        for k, v in pairs(override) do
            if type(v) == "table" and type(out[k]) == "table" then
                out[k] = merge(out[k], v)
            else
                out[k] = v
            end
        end
    end
    return out
end

local ENV = (typeof(getgenv) == "function") and getgenv() or _G
local CONFIG = merge(DEFAULTS, ENV.RivalsVisuals)

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting          = game:GetService("Lighting")
local RunService        = game:GetService("RunService")
local StarterGui        = game:GetService("StarterGui")

local LP = Players.LocalPlayer

local function log(...)
    if CONFIG.Misc.ConsoleLogs then print("[RivalsVisuals]", ...) end
end
local function warnLog(...)
    if CONFIG.Misc.ConsoleLogs then warn("[RivalsVisuals]", ...) end
end
local function notify(msg)
    if not CONFIG.Misc.Notify then return end
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = "Rivals Visuals", Text = msg, Duration = 5,
        })
    end)
end

local function isRivals()
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    if not modules then return false end
    return modules:FindFirstChild("CosmeticLibrary") ~= nil
       and modules:FindFirstChild("ReplicatedClass") ~= nil
end

local TARGET_MODULES = {
    "CosmeticLibrary", "ReplicatedClass", "ItemLibrary", "Utility", "PlayerDataUtility",
}

local function getTargetModules()
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    if not modules then return {} end
    local out = {}
    for _, name in ipairs(TARGET_MODULES) do
        local m = modules:FindFirstChild(name)
        if m then out[#out+1] = m end
    end
    return out
end

local function allTargetsLoaded(targets)
    local loaded = {}
    for _, m in ipairs(getloadedmodules()) do loaded[m] = true end
    for _, m in ipairs(targets) do
        if not loaded[m] then return false end
    end
    return #targets > 0
end

local function waitForGameReady()
    local cfg = CONFIG.Misc
    local deadline = os.clock() + cfg.ReadyTimeout

    if not game:IsLoaded() then
        game.Loaded:Wait()
    end

    while not LP:FindFirstChild("PlayerScripts") and os.clock() < deadline do
        task.wait(0.25)
    end

    while not LP.Character and os.clock() < deadline do
        task.wait(0.25)
    end

    while os.clock() < deadline do
        local char = LP.Character
        if char and char:FindFirstChildOfClass("Humanoid") then break end
        task.wait(0.25)
    end

    -- The real hazard is being the FIRST to require a module: if our require
    -- errors, Luau caches that failure and the game's own require fails forever.
    -- When the executor exposes getloadedmodules we can wait for proof that the
    -- game has already required them, instead of guessing with a delay.
    if typeof(getloadedmodules) == "function" then
        local targets = getTargetModules()
        while os.clock() < deadline do
            local ok, done = pcall(allTargetsLoaded, targets)
            if ok and done then
                log("Game finished requiring its modules — safe to hook.")
                return true
            end
            if not ok then break end
            targets = getTargetModules()
            task.wait(0.25)
        end
        warnLog("Timed out waiting for the game's modules; falling back to a delay.")
    end

    task.wait(cfg.StartupDelay)
    return false
end

local SkinChanger = {}
do
    local resolved = {}
    local libs = {}

    local function safeRequire(path)
        local ok, mod = pcall(require, path)
        if ok then return mod end
        return nil
    end

    function SkinChanger:LoadLibraries()
        local modules = ReplicatedStorage:FindFirstChild("Modules")
        if not modules then return false end
        libs.CosmeticLibrary   = safeRequire(modules:FindFirstChild("CosmeticLibrary"))
        libs.ItemLibrary       = safeRequire(modules:FindFirstChild("ItemLibrary"))
        libs.PlayerDataUtility = safeRequire(modules:FindFirstChild("PlayerDataUtility"))
        libs.Utility           = safeRequire(modules:FindFirstChild("Utility"))
        libs.ReplicatedClass   = safeRequire(modules:FindFirstChild("ReplicatedClass"))
        return libs.CosmeticLibrary ~= nil and libs.ReplicatedClass ~= nil
    end

    function SkinChanger:GetSkinsByWeapon()
        local out = {}
        local cos = libs.CosmeticLibrary and libs.CosmeticLibrary.Cosmetics
        if not cos then return out end
        for skinName, info in pairs(cos) do
            if type(info) == "table" and info.Type == "Skin" and info.ItemName then
                local w = info.ItemName
                out[w] = out[w] or {}
                table.insert(out[w], skinName)
            end
        end
        for _, list in pairs(out) do table.sort(list) end
        return out
    end

    function SkinChanger:DumpSkins()
        local byWeapon = self:GetSkinsByWeapon()
        local weapons = {}
        for w in pairs(byWeapon) do weapons[#weapons+1] = w end
        table.sort(weapons)
        print("═══════ RIVALS — ALL SKINS BY WEAPON ═══════")
        for _, w in ipairs(weapons) do
            print(('["%s"] -- %d skins'):format(w, #byWeapon[w]))
            for _, s in ipairs(byWeapon[w]) do print('      "' .. s .. '"') end
        end
        print("════════════════════════════════════════════")
        notify("Skin list printed to console")
    end

    function SkinChanger:Resolve()
        resolved = {}
        local byWeapon = self:GetSkinsByWeapon()
        local cfg = CONFIG.SkinChanger

        if cfg.RandomizeAll then
            for w, list in pairs(byWeapon) do
                if #list > 0 then resolved[w] = list[math.random(1, #list)] end
            end
        end

        if cfg.GloriousEverything then
            for w, list in pairs(byWeapon) do
                for _, s in ipairs(list) do
                    if s == ("Glorious " .. w) then resolved[w] = s break end
                end
            end
        end

        for w, s in pairs(cfg.Weapons) do
            if byWeapon[w] then
                local valid = false
                for _, name in ipairs(byWeapon[w]) do
                    if name == s then valid = true break end
                end
                if valid then
                    resolved[w] = s
                else
                    warnLog(('Skin "%s" is not valid for weapon "%s" — ignored.'):format(s, w))
                end
            else
                warnLog(('Unknown weapon "%s" — ignored.'):format(w))
            end
        end

        local n = 0
        for _ in pairs(resolved) do n += 1 end
        return n
    end

    function SkinChanger:DesiredFor(currentName)
        if type(currentName) ~= "string" then return nil end
        local cos = libs.CosmeticLibrary and libs.CosmeticLibrary.Cosmetics
        local base = currentName
        local info = cos and cos[currentName]
        if info and info.Type == "Skin" and info.ItemName then
            base = info.ItemName
        end
        local want = resolved[base]
        if want and want ~= currentName then return want end
        return nil
    end

    local renderableCache = {}
    function SkinChanger:IsRenderable(skinName)
        local cached = renderableCache[skinName]
        if cached ~= nil then return cached end

        local ok = false
        local IL, Utility = libs.ItemLibrary, libs.Utility
        if IL and IL.ViewModels and IL.ViewModels[skinName] and Utility then
            local ps     = LP:FindFirstChild("PlayerScripts")
            local assets = ps and ps:FindFirstChild("Assets")
            local vmRoot = assets and assets:FindFirstChild("ViewModels")
            if vmRoot then
                local found, model = pcall(Utility.LookThrough, Utility, vmRoot, skinName)
                ok = found and model ~= nil
            end
        end

        renderableCache[skinName] = ok
        if not ok then
            warnLog(('Skin "%s" has no usable model on this client — skipped.'):format(skinName))
        end
        return ok
    end

    function SkinChanger:HookViewModel()
        local RC = libs.ReplicatedClass
        if not RC or type(RC.Get) ~= "function" then
            warnLog("ReplicatedClass.Get missing — in-game skins will not change.")
            return false
        end

        local function isLocalViewModel(o)
            if type(o) ~= "table" then return false end
            if rawget(o, "Equipped") == nil then return false end
            local ci = rawget(o, "ClientItem")
            if type(ci) ~= "table" then return false end

            local ok, isLocal = pcall(function()
                local cf = ci.ClientFighter
                if type(cf) ~= "table" then return nil end
                if cf.IsLocalPlayer ~= nil then
                    return cf.IsLocalPlayer and true or false
                end
                if cf.Player ~= nil then return cf.Player == LP end
                return nil
            end)

            return ok and isLocal == true
        end

        local originalGet = RC.Get
        RC.Get = function(o, key, ...)
            local value = originalGet(o, key, ...)
            if CONFIG.SkinChanger.Enabled and key == "Name"
               and type(value) == "string" and isLocalViewModel(o) then
                local want = SkinChanger:DesiredFor(value)
                if want and SkinChanger:IsRenderable(want) then
                    return want
                end
            end
            return value
        end

        log("Hooked ReplicatedClass.Get — full skin swap on your viewmodel only")
        return true
    end

    function SkinChanger:HookInterface()
        if not CONFIG.SkinChanger.ApplyToYourMenus then return true end
        local PDU = libs.PlayerDataUtility
        if PDU and type(PDU.GetWeaponData) == "function" then
            local originalGetWeaponData = PDU.GetWeaponData
            PDU.GetWeaponData = function(selfRef, dataObj, weaponName, ...)
                local entry, index = originalGetWeaponData(selfRef, dataObj, weaponName, ...)
                if CONFIG.SkinChanger.Enabled and type(entry) == "table" and entry.Name then
                    local want = resolved[entry.Name]
                    if want then
                        local copy = table.clone(entry)
                        copy.Skin = { Name = want }
                        return copy, index
                    end
                end
                return entry, index
            end
            log("Hooked PlayerDataUtility.GetWeaponData")
        end

        local IL = libs.ItemLibrary
        if CONFIG.SkinChanger.ApplyToInterfaceImages and IL
           and type(IL.GetViewModelImage) == "function" then
            local originalGetImage = IL.GetViewModelImage
            IL.GetViewModelImage = function(selfRef, weaponName, skinTable, highRes, ...)
                if CONFIG.SkinChanger.Enabled and type(weaponName) == "string" then
                    local want = resolved[weaponName]
                    if want then skinTable = { Name = want } end
                end
                return originalGetImage(selfRef, weaponName, skinTable, highRes, ...)
            end
            log("Hooked ItemLibrary.GetViewModelImage")
        end
        return true
    end

    function SkinChanger:Hook()
        local vmOk = self:HookViewModel()
        self:HookInterface()
        return vmOk
    end

    function SkinChanger:Start()
        if not CONFIG.SkinChanger.Enabled and not CONFIG.SkinChanger.DumpSkinsToConsole then
            return
        end
        if not self:LoadLibraries() then
            warnLog("Could not load Rivals cosmetic modules — are you in the game?")
            return
        end
        if CONFIG.SkinChanger.DumpSkinsToConsole then self:DumpSkins() end
        if not CONFIG.SkinChanger.Enabled then return end

        local count = self:Resolve()
        if self:Hook() then
            log(("Skin changer active — %d weapon(s) re-skinned."):format(count))
            notify(("Skin changer active (%d weapons)."):format(count))
            if CONFIG.SkinChanger.AutoRefreshViewModel then self:StartAutoRefresh() end
        end
    end

    function SkinChanger:StartAutoRefresh()
        task.spawn(function()
            local UIS = game:GetService("UserInputService")
            local function reEquip()
                if UIS:GetFocusedTextBox() then return end
                local vms = workspace:FindFirstChild("ViewModels")
                if not vms or not vms:FindFirstChild("FirstPerson") then return end
                for _, key in ipairs({ Enum.KeyCode.Two, Enum.KeyCode.One }) do
                    game:GetService("VirtualInputManager")
                        :SendKeyEvent(true,  key, false, game)
                    task.wait(0.06)
                    game:GetService("VirtualInputManager")
                        :SendKeyEvent(false, key, false, game)
                    task.wait(0.12)
                end
            end
            local waited = 0
            while waited < 30 do
                local vms = workspace:FindFirstChild("ViewModels")
                if vms and vms:FindFirstChild("FirstPerson") then break end
                task.wait(1); waited += 1
            end
            task.wait(1)
            pcall(reEquip)
            log("Auto-refresh: re-equipped to rebuild viewmodel")
        end)
    end
end

local VisualEngine = {}
do
    local originals, saved = {}, false

    local function saveOriginals()
        if saved then return end
        originals = {
            Ambient        = Lighting.Ambient,
            OutdoorAmbient = Lighting.OutdoorAmbient,
            Brightness     = Lighting.Brightness,
            ClockTime      = Lighting.ClockTime,
            GlobalShadows  = Lighting.GlobalShadows,
            FogEnd         = Lighting.FogEnd,
            FogStart       = Lighting.FogStart,
            FogColor       = Lighting.FogColor,
            Exposure       = Lighting.ExposureCompensation,
        }
        saved = true
    end

    function VisualEngine:ApplyLighting()
        local cfg = CONFIG.Lighting
        if not cfg.Enabled then return end
        saveOriginals()

        pcall(function()
            if cfg.Fullbright then
                Lighting.Ambient        = cfg.FullbrightAmbient
                Lighting.OutdoorAmbient = cfg.FullbrightAmbient
            end
            if cfg.Brightness then Lighting.Brightness = cfg.Brightness end
            if cfg.ClockTime  then Lighting.ClockTime  = cfg.ClockTime  end
            if cfg.ExposureCompensation then
                Lighting.ExposureCompensation = cfg.ExposureCompensation
            end
            Lighting.GlobalShadows = cfg.GlobalShadows and true or false

            if cfg.RemoveFog then
                Lighting.FogEnd   = 1e6
                Lighting.FogStart = 1e6
            end
            if cfg.CustomFogColor then Lighting.FogColor = cfg.CustomFogColor end
        end)

        for _, eff in ipairs(Lighting:GetDescendants()) do
            pcall(function()
                if     eff:IsA("BlurEffect")            and cfg.RemoveBlur            then eff.Enabled = false
                elseif eff:IsA("BloomEffect")           and cfg.RemoveBloom           then eff.Enabled = false
                elseif eff:IsA("ColorCorrectionEffect") and cfg.RemoveColorCorrection then eff.Enabled = false
                elseif eff:IsA("SunRaysEffect")         and cfg.RemoveSunRays         then eff.Enabled = false
                elseif eff:IsA("DepthOfFieldEffect")    and cfg.RemoveDepthOfField    then eff.Enabled = false
                end
            end)
        end

        if cfg.Skybox.Enabled then
            pcall(function()
                local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky", Lighting)
                local s = cfg.Skybox
                if s.Bk ~= "" then sky.SkyboxBk = s.Bk end
                if s.Dn ~= "" then sky.SkyboxDn = s.Dn end
                if s.Ft ~= "" then sky.SkyboxFt = s.Ft end
                if s.Lf ~= "" then sky.SkyboxLf = s.Lf end
                if s.Rt ~= "" then sky.SkyboxRt = s.Rt end
                if s.Up ~= "" then sky.SkyboxUp = s.Up end
            end)
        end
    end

    function VisualEngine:StartLighting()
        local cfg = CONFIG.Lighting
        if not cfg.Enabled then return end
        self:ApplyLighting()
        log("Lighting applied")
        if cfg.KeepApplied then
            task.spawn(function()
                while true do
                    task.wait(cfg.ReapplyInterval or 2)
                    if CONFIG.Lighting.Enabled then
                        pcall(function() self:ApplyLighting() end)
                    end
                end
            end)
        end
    end

    function VisualEngine:StartCamera()
        local cfg = CONFIG.Camera
        if not cfg.Enabled or not cfg.FieldOfView then return end
        local function apply()
            local cam = workspace.CurrentCamera
            if cam then pcall(function() cam.FieldOfView = cfg.FieldOfView end) end
        end
        apply()
        log("FOV set to " .. tostring(cfg.FieldOfView))
        if cfg.LockFOV then
            RunService.RenderStepped:Connect(function()
                if CONFIG.Camera.Enabled and CONFIG.Camera.FieldOfView then apply() end
            end)
        end
    end

    local function processInstance(inst)
        local cfg = CONFIG.World
        pcall(function()
            if cfg.RemoveTextures and (inst:IsA("Decal") or inst:IsA("Texture")) then
                inst.Transparency = 1
            elseif cfg.RemoveParticles and (inst:IsA("ParticleEmitter") or inst:IsA("Trail")
                   or inst:IsA("Smoke") or inst:IsA("Fire") or inst:IsA("Sparkles")) then
                inst.Enabled = false
            elseif cfg.RemoveMeshes and inst:IsA("SpecialMesh") then
                inst:Destroy()
            elseif inst:IsA("BasePart") then
                if cfg.LowDetailParts then
                    inst.Material    = Enum.Material.SmoothPlastic
                    inst.Reflectance = 0
                end
                if cfg.ForcePartMaterial then inst.Material = cfg.ForcePartMaterial end
                if cfg.ForcePartColor    then inst.Color    = cfg.ForcePartColor    end
            end
        end)
    end

    function VisualEngine:StartWorld()
        local cfg = CONFIG.World
        if not cfg.Enabled then return end
        local n = 0
        for _, inst in ipairs(workspace:GetDescendants()) do
            processInstance(inst); n += 1
        end
        log(("World visuals applied to %d instances"):format(n))
        if cfg.ApplyToNewInstances then
            workspace.DescendantAdded:Connect(function(inst)
                if CONFIG.World.Enabled then processInstance(inst) end
            end)
        end
    end
end

local function main()
    if ENV.__RivalsVisualsLoaded then
        log("Already loaded — skipping duplicate execution.")
        return
    end
    ENV.__RivalsVisualsLoaded = true

    log("Waiting for the game to finish loading…")
    waitForGameReady()
    log("Game ready — placeId " .. tostring(game.PlaceId))

    local rivals = isRivals()
    if not rivals then
        local waited = 0
        while waited < CONFIG.Misc.RivalsDetectTimeout do
            task.wait(0.5); waited += 0.5
            if isRivals() then rivals = true break end
        end
    end

    if rivals then
        log("Rivals detected (by modules, not place ID)")
        local ok, err = pcall(function() SkinChanger:Start() end)
        if not ok then warnLog("Skin changer error: " .. tostring(err)) end
    else
        log("Rivals modules not found — skin changer skipped.")
    end

    if rivals or not CONFIG.Misc.OnlyApplyVisualsInRivals then
        pcall(function() VisualEngine:StartLighting() end)
        pcall(function() VisualEngine:StartCamera()   end)
        pcall(function() VisualEngine:StartWorld()    end)
    else
        log("Not Rivals — visual changes skipped (Misc.OnlyApplyVisualsInRivals).")
    end

    log("Ready.")
    notify("Rivals Visuals loaded")
end

main()
