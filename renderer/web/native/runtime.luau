-- A tiny wrapping of `./demo` to make it easier to interface in JS

--!strict
--!optimize 2
--!native

const program = require("../../../demo")

-- * `program.image` unfortunately has to be encoded as a base64 string
--   before being re-encoded in JS as a Uint8Array in order to bypass
--   UTF-8 validity coercions done to JS strings.
const function BASE64_IMAGE_INTERFACE()
	const bor = bit32.bor
	const band = bit32.band
	const rshift = bit32.rshift
	const lshift = bit32.lshift
	const byteswap = bit32.byteswap
	const alloc = buffer.create
	const memsize = buffer.len
	const readu8 = buffer.readu8
	const writeu8 = buffer.writeu8
	const readu32 = buffer.readu32

	const MASK63 = 0b111111

	const MAP_VALUE_TO_CHAR = alloc(64)
	const MAP_CHAR_TO_VALUE = alloc(256)

	const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	const PADDING = string.byte("=")

	for index = 1, 64 do
		local value = index - 1
		local character = string.byte(ALPHABET, index)
		
		writeu8(MAP_VALUE_TO_CHAR, value, character)
		writeu8(MAP_CHAR_TO_VALUE, character, value)
	end

	const raw_image = program.image
	const raw_image_length = memsize(raw_image)
	const raw_image_chunks = math.ceil(raw_image_length / 3)

	const b64_image_length = raw_image_chunks * 4
	const b64_image = alloc(b64_image_length)

	const function encode_image_to_base64(): ()
		-- -1; since we use readu32 and chunks are 3 bytes large, we can't read the last chunk here
		-- -1 again; to normalize indexes as byte offsets
		for chunk_index = 0, raw_image_chunks - 2 do
			const raw_image_index = chunk_index * 3
			const b64_image_index = chunk_index * 4
			
			const chunk = byteswap(readu32(raw_image, raw_image_index))
			
			-- 8 + 24 - (6 * index)
			const value1 = rshift(chunk, 26)
			const value2 = band(rshift(chunk, 20), MASK63)
			const value3 = band(rshift(chunk, 14), MASK63)
			const value4 = band(rshift(chunk, 8), MASK63)
			
			writeu8(b64_image, b64_image_index, readu8(MAP_VALUE_TO_CHAR, value1))
			writeu8(b64_image, b64_image_index + 1, readu8(MAP_VALUE_TO_CHAR, value2))
			writeu8(b64_image, b64_image_index + 2, readu8(MAP_VALUE_TO_CHAR, value3))
			writeu8(b64_image, b64_image_index + 3, readu8(MAP_VALUE_TO_CHAR, value4))
		end
		
		const raw_image_remainder = raw_image_length % 3
		
		if raw_image_remainder == 1 then
			const chunk = readu8(raw_image, raw_image_length - 1)
			
			const value1 = rshift(chunk, 2)
			const value2 = band(lshift(chunk, 4), MASK63)

			writeu8(b64_image, b64_image_length - 4, readu8(MAP_VALUE_TO_CHAR, value1))
			writeu8(b64_image, b64_image_length - 3, readu8(MAP_VALUE_TO_CHAR, value2))
			writeu8(b64_image, b64_image_length - 2, PADDING)
			writeu8(b64_image, b64_image_length - 1, PADDING)
		elseif raw_image_remainder == 2 then
			const chunk = bor(
				lshift(readu8(raw_image, raw_image_length - 2), 8),
				readu8(raw_image, raw_image_length - 1)
			)

			const value1 = rshift(chunk, 10)
			const value2 = band(rshift(chunk, 4), MASK63)
			const value3 = band(lshift(chunk, 2), MASK63)
			
			writeu8(b64_image, b64_image_length - 4, readu8(MAP_VALUE_TO_CHAR, value1))
			writeu8(b64_image, b64_image_length - 3, readu8(MAP_VALUE_TO_CHAR, value2))
			writeu8(b64_image, b64_image_length - 2, readu8(MAP_VALUE_TO_CHAR, value3))
			writeu8(b64_image, b64_image_length - 1, PADDING)
		elseif raw_image_remainder == 0 and raw_image_length ~= 0 then
			const chunk = bor(
				lshift(readu8(raw_image, raw_image_length - 3), 16),
				lshift(readu8(raw_image, raw_image_length - 2), 8),
				readu8(raw_image, raw_image_length - 1)
			)

			const value1 = rshift(chunk, 18)
			const value2 = band(rshift(chunk, 12), MASK63)
			const value3 = band(rshift(chunk, 6), MASK63)
			const value4 = band(chunk, MASK63)

			writeu8(b64_image, b64_image_length - 4, readu8(MAP_VALUE_TO_CHAR, value1))
			writeu8(b64_image, b64_image_length - 3, readu8(MAP_VALUE_TO_CHAR, value2))
			writeu8(b64_image, b64_image_length - 2, readu8(MAP_VALUE_TO_CHAR, value3))
			writeu8(b64_image, b64_image_length - 1, readu8(MAP_VALUE_TO_CHAR, value4))
		end
	end

	return b64_image, encode_image_to_base64
end

const b64_image, encode_image_to_base64 = BASE64_IMAGE_INTERFACE()

const function FRAME(delta: number): ()
	program.frame(delta)
	encode_image_to_base64()
end

const function SET_INPUT(dx: number, dy: number, right: number, up: number, forward: number): ()
	program.set_input(vector.create(dx, dy), vector.create(right, up, forward))
end

const function SET_SCREEN_RESOLUTION(width: number, height: number): ()
	program.set_screen_resolution(vector.create(width, height))
end

return {
	max_resolution = program.max_resolution,
	image = b64_image,
	frame = FRAME,
	set_input = SET_INPUT,
	set_screen_resolution = SET_SCREEN_RESOLUTION,
	get_frame_budget_consumed = program.get_frame_budget_consumed,
}