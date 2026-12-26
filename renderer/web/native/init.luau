
-- kosmos renderer, on the web
-- * can be ran by running `lute renderer/web/native`

--!strict
--!optimize 2
--!native

const task = require("@std/task")
const net = require("@lute/net")
const fs = require("@std/fs")
const pathlib = require("@std/path")

type ServerSocket = net.ServerWebSocket

const PORT = 8000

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
		const dir_path = "." .. request.path
		const file_path = dir_path .. ".luau"
		const dir_exists, file_exists = fs.exists(dir_path), fs.exists(file_path)
		-- print(tostring(dir_path), tostring(file_path))

		-- Initial client connection is being established, load the page
		if dir_path == "./" then
			return fs.readFileToString('./renderer/web/native/index.html')

		-- `require()` function is trying to fetch a resource, resolve path.
		elseif dir_exists then
			return fs.readFileToString(pathlib.join(dir_path, "/init.luau"))
		elseif file_exists then
			return fs.readFileToString(file_path)
		else
			error("WTF")
		end
	end
	return { status = 200 }
end

-- Start the server
net.server.serve {
	port = PORT,
	handler = handler,
}

print(`[Server]: Site is now being hosted at {PORT}!`)