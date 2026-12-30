-- A version of `draw_triangle()` that renderers the depth buffer's value in greyscale instead.
-- Can be a great reference for creating spooky atmospheres.

--!nolint
--!nocheck

const GAIN = 2.0

const function draw_triangle(a: vector, b: vector, c: vector): ()
	-- Screen-space projection
	local ax, ay, az = project_to_screen(a)
	local bx, by, bz = project_to_screen(b)
	local cx, cy, cz = project_to_screen(c)

	-- Sort vertices (along with their UV) by ascending Y [c (bottom) -> b -> a (top)]
	if ay > by then ax, ay, az, bx, by, bz = bx, by, bz, ax, ay, az end
	if ay > cy then ax, ay, az, cx, cy, cz = cx, cy, cz, ax, ay, az end
	if by > cy then bx, by, bz, cx, cy, cz = cx, cy, cz, bx, by, bz end

	-- Reject degenerate triangle
	if ay == cy then return end

	-- Precompute edge vectors (from `a`)
	const dx_ba, dy_ba = bx - ax, by - ay
	const dx_ca, dy_ca = cx - ax, cy - ay

	-- Twice the signed area; zero means all three vertices are collinear
	const det = dx_ba * dy_ca - dx_ca * dy_ba
	if det == 0 then return end
	const inv_det = 1 / det

	-- Compute reciprocal depth (w = 1/z) for perspective-correct interpolation
	const aw = 1/az
	const bw = 1/bz
	const cw = 1/cz

	-- Screen-space gradients, constant across the whole triangle
	-- Depth gradients:
	const dw_ba = bw - aw
	const dw_ca = cw - aw
	const m_wx = (dw_ba * dy_ca - dw_ca * dy_ba) * inv_det
	const m_wy = (dw_ca * dx_ba - dw_ba * dx_ca) * inv_det

	-- Edge slopes:
	-- (the if expressions guard against division by zero for flat edges)
	const m_ac = dx_ca / dy_ca
	const m_ab = if dy_ba ~= 0 then dx_ba / dy_ba else 0
	const m_bc = if cy ~= by then (cx - bx) / (cy - by) else 0

	-- Clamp to viewport height (prevents OOB buffer errors)
	const y_start = math.max(VIEW_OFFSET_Y, ay)
	const y_end   = math.min(VIEW_END_Y, cy)

	-- Rasterize the top half of triangle (a --> b)
	for y = y_start, math.min(y_end, by - 1) do
		-- Compute the general blend factor
		const dy = y - ay

		-- Compute left/right X positions of the scanline
		local lx = ax + dy * m_ab
		local rx = ax + dy * m_ac

		-- Ensure left-to-right ordering
		if lx > rx then lx, rx = rx, lx end

		-- Clamp horizontal span to screen bounds
		const x_start = math.max(VIEW_OFFSET_X, (lx + 0.5) // 1)
		const x_end   = math.min(VIEW_END_X, (rx + 0.5)  // 1)
		if x_start > x_end then continue end

		-- Evaluate interpolants at the first pixel of the span
		const dx = x_start - ax
		local w = aw + dx * m_wx + dy * m_wy
		local offset = y * ROW_STRIDE + x_start * 4

		-- Fill pixels across scanline
		for _ = x_start, x_end do
			if w > buffer.readf32(W, offset) then
				local t = w * GAIN
				if t > 1 then t = 1 elseif t < 0 then t = 0 end
				t = t * (2 - t)
				const g = math.floor(t * 255 + 0.5)
				const color = 0xFF000000 + bit32.lshift(g, 16) + bit32.lshift(g,  8) + g

				buffer.writeu32(IMAGE, offset, color)
				buffer.writef32(W, offset, w)
			end

			offset += 4
		end
	end

	-- Rasterize bottom half of triangle (b --> c)
	for y = math.max(y_start, by), y_end do
		-- Compute the general blend factor
		const dy = y - ay

		-- Compute left/right X positions of the scanline
		local lx = bx + (y - by) * m_bc
		local rx = ax + dy * m_ac

		-- Ensure left-to-right ordering
		if lx > rx then lx, rx = rx, lx end

		-- Clamp horizontal span to screen bounds
		const x_start = math.max(VIEW_OFFSET_X, (lx + 0.5) // 1)
		const x_end   = math.min(VIEW_END_X, (rx + 0.5)  // 1)
		if x_start > x_end then continue end

		-- Evaluate interpolants at the first pixel of the span
		const dx = x_start - ax
		local w = aw + dx * m_wx + dy * m_wy
		local offset = y * ROW_STRIDE + x_start * 4

		-- Fill pixels across scanline
		for _ = x_start, x_end do
			if w > buffer.readf32(W, offset) then
				local t = w * GAIN
				if t > 1 then t = 1 elseif t < 0 then t = 0 end
				t = t * (2 - t)
				const g = math.floor(t * 255 + 0.5)
				const color = 0xFF000000 + bit32.lshift(g, 16) + bit32.lshift(g,  8) + g

				buffer.writeu32(IMAGE, offset, color)
				buffer.writef32(W, offset, w)
			end

			offset += 4
		end
	end
end
