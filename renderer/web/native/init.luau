
-- kosmos renderer, on the web
-- * can be ran by running `lute renderer/web/native`

--!strict
--!optimize 2
--!native

const task = require("@std/task")
const net = require("@lute/net")
const fetch = require("./fetch")

type ServerSocket = net.ServerWebSocket

const PORT = 8000

const function handler(request: net.ReceivedRequest, server: net.Server): (net.ServerResponse)
	const connection = request.headers.connection

	if connection == "Shutdown" then
		task.delay(2, server.close)
		print(`[Server]: Shutting down...`)
	else
		const request_path = request.path
		const fetch_path = if request_path == "/" then './renderer/web/native/index.html' else request_path
		return fetch(fetch_path)
	end
	return { status = 200 }
end

-- Start the server
net.server.serve {
	port = PORT,
	handler = handler,
}

print(`[Server]: Site is now being hosted at {PORT}!`)