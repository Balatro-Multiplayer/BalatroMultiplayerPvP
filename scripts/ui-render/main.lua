-- Headless entry point. Each invocation gets a fresh game environment.
local function run()
	-- LÖVE seeds the UI's random choices from the clock on startup.
	love.math.setRandomSeed(1)
	math.randomseed(1)
	local engine = require("engine")
	local render = require("compositor")
	local scene = require(os.getenv("SCENE"))
	scene(engine, render)
end

local ok, err = xpcall(run, debug.traceback)
if not ok then io.stderr:write(err, "\n") end
os.exit(ok and 0 or 1)
