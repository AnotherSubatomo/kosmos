
-- kosmos renderer, for the web
-- * can be ran by running `lute renderer/web/proxy`
-- * works by serving the image data through a websocket,
--   NOT by running Luau on the web through a VM nor
--   compiling it to WASM

--!strict
--!optimize 2
--!native

type JS_InputPacket = {
	dx: number,
	dy: number,
	right: number,
	up: number,
	forward: number,
}

type JS_ResizePacket = {
	width: number,
	height: number,
}

const json = require("@std/json")
const task = require("@std/task")
const net = require("@lute/net")
const fetch = require("./fetch")

type ServerSocket = net.ServerWebSocket

const program = require("../../demo")
const image = program.image
const max_resolution = program.max_resolution

const FPS_DELTA = 1 / 60
const PORT = 8000

local CURRENT_PROGRAM_RUNTIME: thread?

const function main_loop(ws: ServerSocket): ()
	while true do
		task.wait(FPS_DELTA)

		program.frame(FPS_DELTA)
		const budget = program.get_frame_budget_consumed() * 1000 // 1 / 1000

		ws:send(image)
		ws:send( json.serialize {
			case = "debug",
			budget = budget,
		})
	end
end

const function ws_client_resize(ws: ServerSocket, width: number, height: number): ()
	ws:send( json.serialize {
		case = "resize",
		width = width,
		height = height,
	})
end

const function on_server_ws_open(ws: ServerSocket): ()
	print("[Server]: Websocket opened!")

	-- Initially send the set-up data...
	ws_client_resize(ws, max_resolution.x, max_resolution.y)

	task.wait(1)

	-- ...then, continuously feed the image data.
	CURRENT_PROGRAM_RUNTIME = task.spawn(main_loop, ws)
end

const function on_server_ws_message(ws: ServerSocket, message: string | buffer): ()
	if type(message) == "buffer" then return end
	const json_data = json.deserialize(message) :: {case: string} & {any}
	if typeof(json_data) ~= "table" then return end
	const json_case = json_data.case

	if json_case == "input" then
		const packet = json_data :: JS_InputPacket
		program.set_input(
			vector.create(packet.dx, packet.dy),
			vector.create(packet.right, packet.up, packet.forward)
		)
	elseif json_case == "resize" then
		const packet = json_data :: JS_ResizePacket
		const new_resolution = vector.create(packet.width, packet.height)
		program.set_screen_resolution(new_resolution)
		ws_client_resize(ws, packet.width, packet.height)
		-- ^ send it back to validate resize request
	end
end

const function on_server_ws_close(ws: ServerSocket, code: number, message: string): ()
	print("[Server]: Websocket closed!")

	if CURRENT_PROGRAM_RUNTIME then
		task.cancel(CURRENT_PROGRAM_RUNTIME)
		CURRENT_PROGRAM_RUNTIME = nil
	end
end

const function handler(request: net.ReceivedRequest, server: net.Server): (net.ServerResponse)
	const connection = request.headers.connection

	if connection == "Upgrade" and request.headers.upgrade == "websocket" then
		const success = server:upgrade(request)
		if success then
			print(`[Server]: Connection has been upgraded to a websocket!`)
		end
	elseif connection == "Shutdown" then
		task.delay(2, server.close)
		print(`[Server]: Shutting down...`)
	else
		const request_path = request.path
		const fetch_path = if request_path == "/" then './renderer/web/proxy/index.html' else request_path
		return fetch(fetch_path)
	end
	return { status = 200 }
end

-- Start the server
net.server.serve {
	port = PORT,
	handler = handler,
	websocket = {
		open = on_server_ws_open,
		message = on_server_ws_message,
		close = on_server_ws_close,
	}
}

print(`[Server]: Site is now being hosted at {PORT}!`)