--!strict
--!optimize 2
--!native

const abs = math.abs
const cos = math.cos
const sin = math.sin
const writeu8 = buffer.writeu8

const TWO_PI = math.pi * 2

const BASE_BRIGHTNESS = 0.5
const BASE_TINT = vector.create(0.55, 0.8, 0.35)

const SCALE = 12
const WARP = 0.16
const BLADES = 10
const BLADE_INTENSITY = 0.25
const MACRO_SCALE = 4
const MACRO_STRENGTH = 0.15

-- Fast deterministic hash -> [0,1)
const function hash(x: number, y: number): (number)
	const n = x * 127.1 + y * 311.7
	return n - n // 1
end

const function grass(x: number, y: number, resolution: number): (vector)
	const wx = x * SCALE
	const wy = y * SCALE

	const n1 = hash(wx, wy)
	const n2 = hash(wx + 19.7, wy + 27.3)

	x += (n1 - 0.5) * WARP
	y += (n2 - 0.5) * WARP

	-- secondary macro warp (separate from blade warp)
	local mx = x
	local my = y

	const mn1 = hash(mx * 6.3, my * 6.3)
	const mn2 = hash(mx * 6.3 + 17.2, my * 6.3 + 9.4)

	mx += (mn1 - 0.5) * 0.08
	my += (mn2 - 0.5) * 0.08

	const macro = hash(mx * MACRO_SCALE, my * MACRO_SCALE) * MACRO_STRENGTH

	const gx = x * resolution * SCALE
	const gy = y * resolution * SCALE

	const ix = gx // 1
	const iy = gy // 1

	const fx = gx - ix - 0.5
	const fy = gy - iy - 0.5

	const h = hash(ix, iy) * TWO_PI
	const rx = cos(h)
	const ry = sin(h)

	const d = abs(fx * ry - fy * rx)

	local blade = 1 - d * BLADES
	if blade > 0 then
		blade = blade * blade
	else
		blade = 0
	end

	const g = BASE_BRIGHTNESS + macro + blade * BLADE_INTENSITY

	return BASE_TINT * g
end

const function generate_grass_texture(resolution: number)
	const image = buffer.create(resolution * resolution * 4)

	const inv = 1 / (resolution - 1)
	local i = 0

	for y = 0, resolution - 1 do
		const v = y * inv

		for x = 0, resolution - 1 do
			const u = x * inv

			const c = grass(u, v, resolution)

			writeu8(image, i,     (c.x * 255) // 1)
			writeu8(image, i + 1, (c.y * 255) // 1)
			writeu8(image, i + 2, (c.z * 255) // 1)
			writeu8(image, i + 3, 255)

			i += 4
		end
	end

	return {
		width = resolution,
		height = resolution,
		data = image
	}
end

return generate_grass_texture(192)