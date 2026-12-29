
-- A simple file request resolver for the `/native` and `/proxy` server

--!strict
--!optimize 2
--!native
local fs = require("@std/fs")
local net = require("@lute/net")

const MAP_EXT_TO_MIME = {
    js   = "application/javascript; charset=utf-8",
    mjs  = "application/javascript; charset=utf-8",
    html = "text/html; charset=utf-8",
    htm  = "text/html; charset=utf-8",
    css  = "text/css; charset=utf-8",
    json = "application/json; charset=utf-8",
    wasm = "application/wasm",
    svg  = "image/svg+xml",
    png  = "image/png",
    jpg  = "image/jpeg",
    jpeg = "image/jpeg",
    ico  = "image/x-icon",
    txt  = "text/plain; charset=utf-8",
}

const MAP_ALIAS_TO_PATH = {
	["/@shared"] = "./renderer/web/",
}

const MAP_TAG_TO_VALUE = {
	["/$luau-require"] = "luau_require",
}

type PathTagState = { [string]: boolean, luau_require: boolean }

const function PROCESS_ALIAS(request_path: string): (string)
	return (string.gsub(request_path, "(/@[^/]*)/", MAP_ALIAS_TO_PATH))
end

const function PROCESS_TAGS(request_path: string, path_tag_state: PathTagState): (string)
	return (string.gsub(request_path, "(/$[^/]*)/", function(tag: string)
		path_tag_state[MAP_TAG_TO_VALUE[tag]] = true
		return "./"
	end))
end

const function FETCH(request_path: string): (net.ServerResponse)
	const file_path_tag_state: PathTagState = { luau_require = false }
	const file_path = PROCESS_TAGS(PROCESS_ALIAS(request_path), file_path_tag_state)

	if not file_path_tag_state.luau_require then
		const file_ext = string.lower(string.match(file_path, "%.([^%.]+)$") or "")
		
		const content = fs.readFileToString(file_path)
		const content_type = MAP_EXT_TO_MIME[file_ext] or "application/octet-stream"

		return {
			status = 200,
			headers = { ["Content-Type"] = content_type },
			body = content,
		}
	else
		const luau_dir_path = file_path
		const luau_file_path = luau_dir_path .. ".luau"
		const dir_exists, file_exists = fs.exists(luau_dir_path), fs.exists(luau_file_path)
		-- print(tostring(luau_dir_path), tostring(luau_file_path))

		if dir_exists then
			return fs.readFileToString(luau_dir_path .. "/init.luau")
		elseif file_exists then
			return fs.readFileToString(luau_file_path)
		else
			return { status = 404 }
		end
	end
end

return FETCH