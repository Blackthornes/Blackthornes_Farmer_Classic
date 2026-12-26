-- The windows' animations (UI/Widgets.lua): what one tween's end does to
-- another in the same step.

local env = dofile(lfs_cwd .. "/tools/testenv.lua")
local suite = env.NewSuite("motion stop")

local ns = env.Load({ ui = true })
local Motion = ns.Motion
local level = Motion.Level
Motion.Level = function() return "full" end
Motion.tweens = {}

-- One tween's end stops another that is later in the same step: a panel
-- that hides stops the hover of the button in it.
do
    local panel, button = {}, {}
    local drawn, ended, fresh = 0, 0, 0
    Motion:Run(panel, "fade", 0.1, function() end, { done = function() Motion:Stop(button) end })
    Motion:Run(button, "hover", 5, function() drawn = drawn + 1 end, { done = function() ended = ended + 1 end })
    drawn = 0
    Motion:Step(0.2)
    suite.check("a tween stopped in the middle of a step is not drawn", drawn == 0, drawn)
    suite.check("and is not running", not Motion:Running(button))
    Motion:Step(9)
    suite.check("nor finished later", drawn == 0 and ended == 0, drawn .. " " .. ended)

    -- Replaced from another's end: only the new one runs.
    Motion:Run(panel, "fade", 0.1, function() end, { done = function()
        Motion:Run(button, "hover", 1, function() fresh = fresh + 1 end)
    end })
    Motion:Run(button, "hover", 1, function() drawn = drawn + 1 end)
    drawn = 0
    Motion:Step(0.2)
    Motion:Step(0.2)
    suite.check("a tween replaced in the middle of a step is gone", drawn == 0 and fresh == 2, drawn .. " " .. fresh)
    Motion:Stop(button)

    -- Seen as running, and landed when asked, while it waits its turn.
    local running
    Motion:Run(panel, "fade", 0.1, function() end, { done = function()
        running = Motion:Running(button, "hover")
        Motion:Stop(button, "hover", true)
    end })
    Motion:Run(button, "hover", 5, function(p) drawn = p end, { done = function() ended = ended + 1 end })
    ended = 0
    Motion:Step(0.2)
    suite.check("a waiting tween counts as running", running == true)
    suite.check("and lands once at its end when asked", drawn == 1 and ended == 1, drawn .. " " .. ended)
end

Motion.Level = level
