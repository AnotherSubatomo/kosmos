-- kosmos renderer, for the terminal
-- * no support for input, sadly

--!strict
--!optimize 2
--!native

const task = require("@std/task")

const FPS_DELTA = 1 / 60
const SCREEN_RESOLUTION = vector.create(180, 102)

const program = require("../demo")
const image = program.image
const max_resolution = program.max_resolution

program.set_screen_resolution(SCREEN_RESOLUTION)

const terminal = require("@self/terminal")(image, max_resolution, SCREEN_RESOLUTION)

while true do
	const delta = task.wait(FPS_DELTA)
	program.frame(delta)
	terminal.render()
end