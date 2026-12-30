
-- Quick and dirty `.obj` parser and de-indexer for Luau
-- SPDX-License-Identifier: CC0-1.0

--!strict
--!optimize 2
--!native

const NAN = 0/0 -- to represent `nil` in vectors
const match = string.match
const talloc = table.create
const tclear = table.clear
const make_vec = vector.create
const iter_codes = utf8.codes ''

const SENTINEL_VALUE = vector.create(0, 0)

type index = number
type face_point = number

-- Returns a number that is the binary concatenation of three u16 numbers that represent indices.
const function make_face_point(ai: index, bi: index, ci: index): (face_point)
	return ai + bi * 0x10000 + ci * 0x100000000
end

-- Tries to return a number as much as possible.
const function number(str: string?): (number)
	return tonumber(str) or NAN
end

-- Returns 0 (for "no index") or a non-zero, positive integer as an index.
const function parse_index(i: string?, len: number): (index)
	local idx = tonumber(i)
	if not idx then return 0 end
	if idx < 0 then idx = len + idx + 1 end
	if idx < 1 or idx > len then return 0 end
	return idx
end

type vectors = {vector} -- dense array

-- opinionated representation of an OBJ file
export type LuauOBJ = {
	vertices: vectors,
	uvs: vectors,
	normals: vectors,
	faces: vectors
}

-- OBJ parser entry point.
const function load_OBJ(source: string): (LuauOBJ)
	local total_faces = 0
	local total_vertices = 0
	local total_uvs_listed = 0
	local total_normals_listed = 0

	local curr_offset, curr_code = iter_codes(source, 0)

	while curr_code do
		const next_offset, next_code = iter_codes(source, curr_offset)
		if curr_code == 118 then
			if next_code == 32 then
				total_vertices += 1
			elseif next_code == 116 then
				total_uvs_listed += 1
			elseif next_code == 110 then
				total_normals_listed += 1
			end
		elseif curr_code == 102 and next_code == 32 then
			total_faces += 1
		end
		curr_offset, curr_code = next_offset, next_code
	end

	-- This limit exist because indices for `make_face_point()` are expected
	-- to be of size `u16`; but beyond that, I also think that vertex counts
	-- greater than 65535 is just too much to ask for.
	if total_vertices > 0xFFFF then
		error "OBJ file's vertice count is greater than what is tolerable for the decoder."
	end

	const faces = talloc<<vector>>(total_faces)
	const vertices = talloc<<vector>>(total_vertices)
	const uvs = talloc<<vector>>(total_vertices)
	const normals = talloc<<vector>>(total_vertices)

	const vertex_list = talloc<<vector>>(total_vertices)
	const uv_list = talloc<<vector>>(total_uvs_listed)
	const normal_list = talloc<<vector>>(total_normals_listed)

	local n_faces = 0
	local n_unique_face_points = 0

	local n_vertices = 0
	local n_uvs = 0
	local n_normals = 0

	const point_lookup: {[face_point]: number} = {}
	const face_points = talloc<<face_point>>(3)
	
	const function get_face_point_index(face_point: face_point): (number)
		const existing_idx = point_lookup[face_point]
		if existing_idx then return existing_idx end

		n_unique_face_points += 1
		const idx = n_unique_face_points
		point_lookup[face_point] = idx

		vertices[idx] = vertex_list[bit32.band(face_point, 0xFFFF)]
		uvs[idx] = uv_list[bit32.band(face_point / 0x10000, 0xFFFF)] or SENTINEL_VALUE
		-- * Sentinel substitute is commented since it isn't particularly useful for the engine as of now
		normals[idx] = normal_list[bit32.band(face_point / 0x100000000, 0xFFFF)] --or SENTINEL_VALUE

		return idx
	end

	-- * bound accumulators for vertex normalization later
	local aabb_min = vector.one * math.huge
	local aabb_max = vector.one * -math.huge

	for line in string.gmatch(source, "([^\r\n]+)") do
		const prefix, body = match(line, "^(%S+)%s*(.*)")
		if not body then continue end

		if prefix == "v" then
			n_vertices += 1
			const x, y, z = match(body, "([%-%d%.eE]+)%s+([%-%d%.eE]+)%s+([%-%d%.eE]+)")
			const vertex = make_vec(number(x), number(y), tonumber(z))
			vertex_list[n_vertices] = vertex

			aabb_min = vector.min(aabb_min, vertex)
			aabb_max = vector.max(aabb_max, vertex)
		elseif prefix == "vt" then
			n_uvs += 1
			const u, v = match(body, "([%-%d%.eE]+)%s+([%-%d%.eE]+)")
			uv_list[n_uvs] = make_vec(number(u), tonumber(v) or 0)

		elseif prefix == "vn" then
			n_normals += 1
			const x, y, z = match(body, "([%-%d%.eE]+)%s+([%-%d%.eE]+)%s+([%-%d%.eE]+)")
			normal_list[n_normals] = make_vec(number(x), number(y), tonumber(z))

		elseif prefix == "f" then
			local n_face_points = 0
			tclear(face_points)

			for face_point in string.gmatch(body, "%S+") do
				-- formats: v; v/vt; v//vn; v/vt/vn
				const a, b, c = match(face_point, "([^/]*)/?([^/]*)/?([^/]*)")
				n_face_points += 1
				face_points[n_face_points] = make_face_point(
					parse_index(a, n_vertices),
					parse_index(b, n_uvs),
					parse_index(c, n_normals)
				)
			end

			-- Fan triangulation: 1,2,3 / 1,3,4 / ...
			for i = 2, n_face_points - 1 do
				const i_1 = i + 1
				const fp_a, fp_b, fp_c = face_points[1], face_points[i], face_points[i_1]

				const idx_a = get_face_point_index(fp_a)
				const idx_b = get_face_point_index(fp_b)
				const idx_c = get_face_point_index(fp_c)

				n_faces += 1
				faces[n_faces] = make_vec(idx_a, idx_b, idx_c)
			end
		end
	end

	-- Normalize vertices to the origin
	const obj_center = (aabb_min + aabb_max) * 0.5
	for idx, vertex in vertices do
		vertices[idx] = vertex - obj_center
	end

	return { vertices = vertices, uvs = uvs, normals = normals, faces = faces }
end

return load_OBJ