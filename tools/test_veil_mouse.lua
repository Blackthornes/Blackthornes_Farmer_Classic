-- UI/Veil.lua and a mouse the game turns on again. A faded frame takes no
-- click. When the game (or an addon) turned a covered piece's mouse back on,
-- covering again skipped that piece because it was covered before, so the
-- faded window took clicks. Blackthornes UI found it under its auction
-- house. Veil is the same file in Tradeskills, Butler, Equipment and
-- Blackthornes UI (Farmer keeps an older copy with the same rule).

local checks = 0
local function check(label, condition)
    checks = checks + 1
    if not condition then error(("FAILED: %s"):format(label), 2) end
    print(("  ok  %s"):format(label))
end

local savedCombat = _G.InCombatLockdown
_G.InCombatLockdown = function() return false end

local Frame = {}
Frame.__index = Frame
local function New(parent)
    local f = setmetatable({ alpha = 1, click = false, motion = false, wheel = false, children = {} }, Frame)
    if parent then parent.children[#parent.children + 1] = f end
    return f
end
function Frame:GetAlpha() return self.alpha end
function Frame:SetAlpha(a) self.alpha = a end
function Frame:IsMouseClickEnabled() return self.click end
function Frame:IsMouseMotionEnabled() return self.motion end
function Frame:SetMouseClickEnabled(on) self.click = on end
function Frame:SetMouseMotionEnabled(on) self.motion = on end
function Frame:IsMouseWheelEnabled() return self.wheel end
function Frame:EnableMouseWheel(on) self.wheel = on and true or false end
function Frame:IsProtected() return false end
function Frame:GetChildren() return unpack(self.children) end

local ns = {}
ns.NewModule = function(name) local m = {}; ns[name] = m; return m end
assert(loadfile(lfs_cwd .. "/UI/Veil.lua"))("Blackthornes", ns)
local Veil = ns.Veil

local game = New()
game.click, game.motion = true, true
local button = New(game)
button.click, button.motion = true, true
local label = New(game)            -- takes no mouse when first covered

check("covering says done", Veil:Cover(game) == true)
check("the button takes no clicks", not button.click and not button.motion)

-- The game turns the button's mouse back on while the frame is faded.
button.click, button.motion = true, true
Veil:Cover(game)
check("covered again, the button takes no clicks", not button.click and not button.motion)

-- A piece that took no mouse at first, then got it.
label.click = true
Veil:Cover(game)
check("a piece the game turned on later takes no clicks", not label.click and not label.motion)

check("uncovering says done", Veil:Uncover(game) == true)
check("the button takes clicks again, as at first", button.click and button.motion)
check("the frame takes clicks again", game.click and game.motion)
check("the later piece gets back what it had", label.click and not label.motion)
check("alpha back", game.alpha == 1)

-- A window caught as it fades in (another addon sets it to 0 as it shows,
-- then fades it up) comes back drawn in full, not at what was found then.
-- It stayed see-through until a reload.
for _, found in ipairs({ 0, 0.4 }) do
    local fading = New()
    fading.alpha = found
    check("covering a window at " .. found .. " says done", Veil:Cover(fading) == true)
    check("uncovering it says done", Veil:Uncover(fading) == true)
    check("a window found at " .. found .. " comes back in full", fading.alpha == 1)
end

_G.InCombatLockdown = savedCombat
print(("veil mouse: %d checks passed"):format(checks))
