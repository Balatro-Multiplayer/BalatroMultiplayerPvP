local function run()
	-- LÖVE seeds the UI's random choices from the clock on startup.
	love.math.setRandomSeed(1)
	math.randomseed(1)
	local engine = require("engine")
	local shoot = require("compositor")
	require(os.getenv("SCENE"))(engine, shoot)
end

local ok, err = xpcall(run, debug.traceback)
if not ok then io.stderr:write(err, "\n") end
os.exit(ok and 0 or 1)
