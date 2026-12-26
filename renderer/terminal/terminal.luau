-- Minimal ANSI terminal renderer

--!strict
--!optimize 2
--!native

const io = require("@std/io")

const readu8 = buffer.readu8
const push = table.insert

const CHAR_NONE = ""
const CHAR_SEMICOLON = ";"
const CHAR_BLOCK_UPPER_HALF = "m▀"
const ANSI_FOREGROUND_COLOR = "\x1b[38;2;"
const ANSI_BACKGROUND_COLOR = "m\x1b[48;2;"
const ANSI_SAVE_CURSOR = "\x1b[s\r"
const ANSI_RESTORE_CURSOR = "\x1b[u"
const ANSI_RESET = "\x1b[0m\n"

return function (image: buffer, max_resolution: vector, render_resolution: vector?)
	const IMAGE_MEMSIZE = max_resolution.x * max_resolution.y * 4
	if buffer.len(image) ~= IMAGE_MEMSIZE then
		error "The given image buffer's size must be equal to the product of the given maximum resolution's `x` and `y` times 4."
	end

	-- Render settings
	local RENDER_RESOLUTION = render_resolution or max_resolution
	local RENDER_WIDTH = RENDER_RESOLUTION.x
	local RENDER_HEIGHT = RENDER_RESOLUTION.y
	local ROW_STRIDE = RENDER_WIDTH * 4

	const ansi_buffer = table.create<<any>>((RENDER_WIDTH * 13 + 1) * RENDER_HEIGHT + 2)

	const function GET_RENDER_RESOLUTION(): (vector)
		return vector.create(RENDER_WIDTH, RENDER_HEIGHT)
	end

	const function SET_RENDER_RESOLUTION(render_resolution: vector): ()
		const render_width = render_resolution.x
		const render_height = render_resolution.y

		if #ansi_buffer ~= 0 then
			error "Cannot change the render resolution whilst rendering"
		end

		if render_width < 0 or render_height < 0 then
			error "Invalid view resolution"
		end
		if render_width > max_resolution.x then
			error "New view width cannot be greater than the max width"
		end
		if render_height > max_resolution.y then
			error "New view height cannot be greater than the max height"
		end

		RENDER_RESOLUTION = render_resolution
		RENDER_WIDTH = render_width
		RENDER_HEIGHT = render_height
		ROW_STRIDE = RENDER_WIDTH * 4
	end

	const function RENDER(): ()
		local offset = 0

		-- Save cursor position, then move to column 0 of the current row
		push(ansi_buffer, ANSI_SAVE_CURSOR)

		for y = 0, RENDER_HEIGHT - 2, 2 do
			const top_stride = offset
			const top_stride_r = top_stride
			const top_stride_g = top_stride + 1
			const top_stride_b = top_stride + 2

			const bottom_stride = top_stride + ROW_STRIDE
			const bottom_stride_r = bottom_stride
			const bottom_stride_g = bottom_stride + 1
			const bottom_stride_b = bottom_stride + 2

			for xo = 0, ROW_STRIDE - 4, 4 do
				-- Sample two vertical pixels per character cell
				const top_r = readu8(image, top_stride_r + xo)
				const top_g = readu8(image, top_stride_g + xo)
				const top_b = readu8(image, top_stride_b + xo)
				const bottom_r = readu8(image, bottom_stride_r + xo)
				const bottom_g = readu8(image, bottom_stride_g + xo)
				const bottom_b = readu8(image, bottom_stride_b + xo)

				-- Render them as ANSI color effects
				push(ansi_buffer, ANSI_FOREGROUND_COLOR)
				push(ansi_buffer, top_r)
				push(ansi_buffer, CHAR_SEMICOLON)
				push(ansi_buffer, top_g)
				push(ansi_buffer, CHAR_SEMICOLON)
				push(ansi_buffer, top_b)
				push(ansi_buffer, ANSI_BACKGROUND_COLOR)
				push(ansi_buffer, bottom_r)
				push(ansi_buffer, CHAR_SEMICOLON)
				push(ansi_buffer, bottom_g)
				push(ansi_buffer, CHAR_SEMICOLON)
				push(ansi_buffer, bottom_b)
				push(ansi_buffer, CHAR_BLOCK_UPPER_HALF)
			end

			-- Reset ANSI effects so they don't trail to the next line
			push(ansi_buffer, ANSI_RESET)

			offset = bottom_stride + ROW_STRIDE
		end

		-- Render trailing row when the render height is odd
		if RENDER_HEIGHT % 2 == 1 then
			const top_stride = offset
			const top_stride_r = top_stride
			const top_stride_g = top_stride + 1
			const top_stride_b = top_stride + 2

			for xo = 0, ROW_STRIDE - 4, 4 do
				const top_r = readu8(image, top_stride_r + xo)
				const top_g = readu8(image, top_stride_g + xo)
				const top_b = readu8(image, top_stride_b + xo)

				push(ansi_buffer, ANSI_FOREGROUND_COLOR)
				push(ansi_buffer, top_r)
				push(ansi_buffer, CHAR_SEMICOLON)
				push(ansi_buffer, top_g)
				push(ansi_buffer, CHAR_SEMICOLON)
				push(ansi_buffer, top_b)
				push(ansi_buffer, CHAR_BLOCK_UPPER_HALF)
			end

			push(ansi_buffer, ANSI_RESET)
		end

		-- Restore cursor to where it was before the render
		push(ansi_buffer, ANSI_RESTORE_CURSOR)

		-- Collate then push the ANSI render to terminal
		const render = table.concat(ansi_buffer, CHAR_NONE)
		io.write(render)

		-- Flush the ANSI frame buffer
		table.clear(ansi_buffer)
	end

	return {
		getRenderResolution = GET_RENDER_RESOLUTION,
		setRenderResolution = SET_RENDER_RESOLUTION,
		render = RENDER,
	}
end