-- A small demo utilizing kosmos' rendering API to
-- display an entire interactive 3D scene in pure Luau.

--!strict
--!optimize 2
--!native

-- Renderer parameters
const ASPECT_RATIO = vector.create(4, 3)
const SCALE = 85
const MAX_WIDTH = ASPECT_RATIO.x * SCALE
const MAX_HEIGHT = ASPECT_RATIO.y * SCALE
const MAX_RESOLUTION = vector.create(MAX_WIDTH, MAX_HEIGHT)
const IMAGE = buffer.create(MAX_WIDTH * MAX_HEIGHT * 4)
const W = buffer.create(MAX_WIDTH * MAX_HEIGHT * 4)

-- Movement parameters
const GRAVITY = 30
const JUMP_SPEED = 12
const MAX_SPEED = 8
const SENSITIVITY = 0.5

-- Chunking parameters
const CHUNKING_TICK_RATE = 1/4

const CHUNK_RENDER_RADIUS = 6
const CHUNK_TILES = 8
const CHUNK_SIZE = 8

const CHUNK_RENDER_SQUARE = CHUNK_RENDER_RADIUS * CHUNK_RENDER_RADIUS

-- Player collision parameters (capsule model)
const PLAYER_HEIGHT = 2
const PLAYER_THICKNESS = 0.5

local PLAYER_RADIUS      = PLAYER_THICKNESS / 2
local PLAYER_HALF_HEIGHT = PLAYER_HEIGHT / 2

-- Upright capsule: axis is the vertical segment
const CAPSULE_SEGMENT_HALF_LEN   = PLAYER_HALF_HEIGHT - PLAYER_RADIUS
const CAPSULE_SEGMENT_LEN        = CAPSULE_SEGMENT_HALF_LEN * 2
const CAPSULE_SEGMENT_LEN_SQ     = CAPSULE_SEGMENT_LEN * CAPSULE_SEGMENT_LEN
const CAPSULE_INV_SEGMENT_LEN_SQ = 1 / CAPSULE_SEGMENT_LEN_SQ

const CAPSULE_SEGMENT_HALF_LEN_VEC_Y = vector.create(0, CAPSULE_SEGMENT_HALF_LEN, 0)
const CAPSULE_RADIUS_VECTOR = vector.one * PLAYER_RADIUS
const PLAYER_RADIUS_SQ      = PLAYER_RADIUS * PLAYER_RADIUS

const COLLISION_ITERATIONS = 4
const COLLISION_SKIN       = 0.001
const GROUND_NORMAL_MIN_Y  = 0.7

-- Threshold on squared lengths / denominators below which geometry is
-- treated as degenerate (zero-length edge, zero-area triangle, zero distance)
const ZERO_EPS = 1e-12

-- Face is treated as a vertical wall when (normal.y / |normal|)^2 is below this
const VERTICAL_WALL_EPS = 1e-6

-- Require and/or generate assets
const kosmos = require("./src")(IMAGE, W, MAX_RESOLUTION)
const obj_parser = require("./tool/obj_parser")
const skybox_maker = require("./demo/skybox")

const chunk = require("./demo/chunk")
chunk.set_chunk_configs(CHUNK_TILES, CHUNK_SIZE / CHUNK_TILES, 0.25)
chunk.set_noise_configs(400, 20, 6, 4, 2, 0.5)

const pengar_mesh = obj_parser(require("./demo/meshes/penger"))
const cube_mesh = obj_parser(require("./demo/meshes/cube"))
const cat_texture = require("./demo/textures/cat")
const grass_texture = require("./demo/textures/grass")
const diamond_plate_texture = require("./demo/textures/diamond_plate")

const skybox_resolution_low = 192
const skybox_resolution_high = 256
const skybox_front_texture = skybox_maker.generate_face(skybox_resolution_high, vector.create(0, 0, 1))
const skybox_back_texture = skybox_maker.generate_face(skybox_resolution_high, vector.create(0, 0, -1))
const skybox_left_texture = skybox_maker.generate_face(skybox_resolution_high, vector.create(1, 0, 0))
const skybox_right_texture = skybox_maker.generate_face(skybox_resolution_high, vector.create(-1, 0, 0))
const skybox_top_texture = skybox_maker.generate_face(skybox_resolution_low, vector.create(0, 1, 0))
const skybox_bottom_texture = skybox_maker.generate_face(skybox_resolution_low, vector.create(0, -1, 0))

-- Register assets
const pengar = kosmos.mesh(pengar_mesh)
const cube = kosmos.mesh(cube_mesh)

const cat = kosmos.texture(cat_texture)
const grass = kosmos.texture(grass_texture)
const diamond_plate = kosmos.texture(diamond_plate_texture)

const skybox_front = kosmos.texture(skybox_front_texture)
const skybox_back = kosmos.texture(skybox_back_texture)
const skybox_left = kosmos.texture(skybox_left_texture)
const skybox_right = kosmos.texture(skybox_right_texture)
const skybox_top = kosmos.texture(skybox_top_texture)
const skybox_bottom = kosmos.texture(skybox_bottom_texture)

-- Instantiate objects & set-up the scene
const obj1 = kosmos.object(pengar, diamond_plate)
kosmos.setObjectPosition(obj1, vector.create(-0.625, 0, 1))
kosmos.setObjectRotation(obj1, math.pi, 0, 0)

const obj2 = kosmos.object(cube, cat)
kosmos.setObjectPosition(obj2, vector.create(0.625, 0, 1))

kosmos.setSkyboxTextures(
	skybox_front, skybox_back,
	skybox_left, skybox_right,
	skybox_top, skybox_bottom
)

-- Debug states
local BUDGET_CONSUMED_PERCENT = 0

-- Scene runtime states
local OBJ_ROT_SPEED = 0.5

local CAMERA_POSITION = vector.zero
local CAMERA_YAW, CAMERA_PITCH = 0, 0

local MOVE_DIRECTION = vector.zero
local MOUSE_DELTA = vector.zero
local OBJ_ROT = 0

-- Player states
local VELOCITY = vector.zero
local GROUNDED = false

-- Chunking states
const CHUNK_COORDS: {[vector]: number} = {}

-- * The following three tables grow the same size together.
const CHUNK_RAW_MESHES = table.create<<chunk.raw_mesh>>(CHUNK_RENDER_SQUARE) -- Raw meshes from `chunk.generate()`
const CHUNK_MESH_IDS = table.create<<number>>(CHUNK_RENDER_SQUARE) -- IDs registered from `kosmos.mesh()`
const CHUNK_OBJECT_IDS = table.create<<number>>(CHUNK_RENDER_SQUARE) -- IDs registered from `kosmos.object()`
local N_CHUNK_GENERATED = 0

const FREE_CHUNK_INDEX_POOL = table.create<<number>>(CHUNK_RENDER_SQUARE) -- index that point to the mesh, mesh ID, and object ID of a freed chunk

local LAST_CENTER_X = math.huge
local LAST_CENTER_Z = math.huge

local CHUNKING_RATE_DEBOUNCE = CHUNKING_TICK_RATE

-- Closest pair between the vertical capsule axis and edge (edge_start -> +edge_delta).
-- * The algorithm is adapted and modified from Christer Ericson's "Real-Time Collision Detection" at
--   Section 5.1.9 "Closest Points of Two Line Segments" (pp. 148-150) on `ClosestPtSegmentSegment()`.
const function try_edge(
	closest_dist_sq: number,
	closest_normal: vector?,
	axis_base: vector,
	edge_start: vector,
	edge_delta: vector
): (number, vector?)
	const edge_len_sq = vector.dot(edge_delta, edge_delta)

	-- Segment-segment (Ericson) with capsule axis d1 = (0, CAPSULE_SEGMENT_LEN, 0),
	-- so every vector.dot(d1, x) reduces to a scalar multiply on the y component
	const base_offset = axis_base - edge_start
	const axis_dot_base_offset = CAPSULE_SEGMENT_LEN * base_offset.y
	const edge_dot_base_offset = vector.dot(edge_delta, base_offset)

	local axis_t = 0
	local edge_t = 0

	if edge_len_sq <= ZERO_EPS then
		-- Degenerate edge: closest point on axis to edge_start
		axis_t = math.clamp(-axis_dot_base_offset * CAPSULE_INV_SEGMENT_LEN_SQ, 0, 1)
	else
		const axis_dot_edge = CAPSULE_SEGMENT_LEN * edge_delta.y
		-- = |axis_delta * edge_delta|^2; zero if edge is parallel to the axis
		const axis_cross_edge_len_sq =
			CAPSULE_SEGMENT_LEN_SQ * edge_len_sq - axis_dot_edge * axis_dot_edge
		if axis_cross_edge_len_sq ~= 0 then
			axis_t = math.clamp(
				(axis_dot_edge * edge_dot_base_offset
					- axis_dot_base_offset * edge_len_sq)
					/ axis_cross_edge_len_sq,
				0, 1
			)
		end
		edge_t = (axis_dot_edge * axis_t + edge_dot_base_offset) / edge_len_sq
		if edge_t < 0 then
			edge_t = 0
			axis_t = math.clamp(-axis_dot_base_offset * CAPSULE_INV_SEGMENT_LEN_SQ, 0, 1)
		elseif edge_t > 1 then
			edge_t = 1
			axis_t = math.clamp(
				(axis_dot_edge - axis_dot_base_offset) * CAPSULE_INV_SEGMENT_LEN_SQ,
				0, 1
			)
		end
	end

	const edge_point = edge_start + edge_delta * edge_t
	const axis_point = axis_base + vector.create(0, axis_t * CAPSULE_SEGMENT_LEN, 0)
	const separation = axis_point - edge_point
	const separation_dist_sq = vector.dot(separation, separation)

	if separation_dist_sq < closest_dist_sq then
		if separation_dist_sq > ZERO_EPS then
			const inv_separation_len = 1 / math.sqrt(separation_dist_sq)
			return separation_dist_sq, separation * inv_separation_len
		end
		return separation_dist_sq, nil -- exact overlap: fallback decided at the end
	end

	return closest_dist_sq, closest_normal
end

-- Closest pair between the vertical capsule axis and a vertex.
const function try_vertex(
	closest_dist_sq: number,
	closest_normal: vector?,
	axis_x: number,
	axis_z: number,
	axis_min_y: number,
	axis_max_y: number,
	vertex: vector
): (number, vector?)
	const closest_y = math.clamp(vertex.y, axis_min_y, axis_max_y)
	const separation = vector.create(axis_x, closest_y, axis_z) - vertex
	const separation_dist_sq = vector.dot(separation, separation)
	if separation_dist_sq < closest_dist_sq then
		if separation_dist_sq > ZERO_EPS then
			const inv_separation_len = 1 / math.sqrt(separation_dist_sq)
			return separation_dist_sq, separation * inv_separation_len
		end
		return separation_dist_sq, nil
	end
	return closest_dist_sq, closest_normal
end

-- Narrow-phase: vertical capsule axis vs triangle.
-- Equivalent to segment [bottom,top] vs (triangle inflated by PLAYER_RADIUS):
-- 2 face patches + 3 edge cylinders + 3 vertex spheres = 7 features
const function capsule_vs_triangle(
	axis_bottom: vector,
	axis_top: vector,
	tri_a: vector,
	tri_b: vector,
	tri_c: vector
): (boolean, number, vector)
	const axis_x = axis_bottom.x
	const axis_z = axis_bottom.z
	const axis_min_y = axis_bottom.y
	const axis_max_y = axis_top.y

	-- Rejection 1: expanded triangle AABB vs the capsule axis line
	const tri_min = vector.min(vector.min(tri_a, tri_b), tri_c) - CAPSULE_RADIUS_VECTOR
	const tri_max = vector.max(vector.max(tri_a, tri_b), tri_c) + CAPSULE_RADIUS_VECTOR
	if axis_x < tri_min.x or axis_x > tri_max.x
	or axis_z < tri_min.z or axis_z > tri_max.z
	or axis_max_y < tri_min.y or axis_min_y > tri_max.y
	then return false, 0, vector.zero end

	-- Per-triangle setup shared by face / edge / vertex tests
	const edge_01 = tri_b - tri_a
	const edge_12 = tri_c - tri_b
	const edge_20 = tri_a - tri_c
	const face_normal_raw = vector.cross(edge_01, edge_12) -- |n| = 2 * triangle area
	const face_normal_len_sq = vector.dot(face_normal_raw, face_normal_raw)
	if face_normal_len_sq < ZERO_EPS then return false, 0, vector.zero end

	-- Rejection 2: both axis endpoints on the same side of the plane and
	-- farther than the capsule radius (squared compare: no sqrt, no division)
	const plane_dot_at_base = vector.dot(axis_bottom - tri_a, face_normal_raw)
	const plane_dot_delta_axis = CAPSULE_SEGMENT_LEN * face_normal_raw.y
	const plane_dot_at_top = plane_dot_at_base + plane_dot_delta_axis
	if plane_dot_at_base * plane_dot_at_top > 0 then
		const plane_dot_nearest =
			math.min(math.abs(plane_dot_at_base), math.abs(plane_dot_at_top))
		if plane_dot_nearest * plane_dot_nearest > PLAYER_RADIUS_SQ * face_normal_len_sq then
			return false, 0, vector.zero
		end
	end

	local closest_dist_sq = PLAYER_RADIUS_SQ
	local closest_normal: vector? = nil

	-- Inflated face patch
	if face_normal_raw.y * face_normal_raw.y > VERTICAL_WALL_EPS * face_normal_len_sq then
		-- Non-wall (floor, ramp, ...): one candidate sample on the axis
		const axis_t = math.clamp(-plane_dot_at_base / plane_dot_delta_axis, 0, 1)
		const plane_dot_at_sample = plane_dot_at_base + axis_t * plane_dot_delta_axis
		if plane_dot_at_sample * plane_dot_at_sample < closest_dist_sq * face_normal_len_sq then
			const axis_sample = vector.create(axis_x, axis_min_y + axis_t * CAPSULE_SEGMENT_LEN, axis_z)
			-- Edge functions are invariant along n, so evaluating at the axis
			-- sample (not its plane projection) is valid and skips a division
			if vector.dot(vector.cross(edge_01, axis_sample - tri_a), face_normal_raw) >= 0
			and vector.dot(vector.cross(edge_12, axis_sample - tri_b), face_normal_raw) >= 0
			and vector.dot(vector.cross(edge_20, axis_sample - tri_c), face_normal_raw) >= 0 then
				closest_dist_sq = plane_dot_at_sample * plane_dot_at_sample / face_normal_len_sq
				const inv_normal_len = 1 / math.sqrt(face_normal_len_sq)
				const unit_normal = face_normal_raw * inv_normal_len
				closest_normal = if plane_dot_at_sample >= 0 then unit_normal else unit_normal * -1
			end
		end
	else
		-- Vertical wall: plane distance is constant along the axis; the axis
		-- overlaps the triangle for a t-interval. Each edge function is linear
		-- in t, so clip t to [0,1] ∩ {all edge functions >= 0}
		const edge_0_at_base = vector.dot(vector.cross(edge_01, axis_bottom - tri_a), face_normal_raw)
		const edge_1_at_base = vector.dot(vector.cross(edge_12, axis_bottom - tri_b), face_normal_raw)
		const edge_2_at_base = vector.dot(vector.cross(edge_20, axis_bottom - tri_c), face_normal_raw)
		const edge_slope_0 = CAPSULE_SEGMENT_LEN * (edge_01.x * face_normal_raw.z - edge_01.z * face_normal_raw.x)
		const edge_slope_1 = CAPSULE_SEGMENT_LEN * (edge_12.x * face_normal_raw.z - edge_12.z * face_normal_raw.x)
		const edge_slope_2 = CAPSULE_SEGMENT_LEN * (edge_20.x * face_normal_raw.z - edge_20.z * face_normal_raw.x)

		local axis_t_min, axis_t_max = 0, 1

		if edge_slope_0 > 0 then
			const clip_t_0 = -edge_0_at_base / edge_slope_0
			if clip_t_0 > axis_t_min then axis_t_min = clip_t_0 end
		elseif edge_slope_0 < 0 then
			const clip_t_0 = -edge_0_at_base / edge_slope_0
			if clip_t_0 < axis_t_max then axis_t_max = clip_t_0 end
		elseif edge_0_at_base < 0 then
			axis_t_min, axis_t_max = 1, 0
		end

		if edge_slope_1 > 0 then
			const clip_t_1 = -edge_1_at_base / edge_slope_1
			if clip_t_1 > axis_t_min then axis_t_min = clip_t_1 end
		elseif edge_slope_1 < 0 then
			const clip_t_1 = -edge_1_at_base / edge_slope_1
			if clip_t_1 < axis_t_max then axis_t_max = clip_t_1 end
		elseif edge_1_at_base < 0 then
			axis_t_min, axis_t_max = 1, 0
		end

		if edge_slope_2 > 0 then
			const clip_t_2 = -edge_2_at_base / edge_slope_2
			if clip_t_2 > axis_t_min then axis_t_min = clip_t_2 end
		elseif edge_slope_2 < 0 then
			const clip_t_2 = -edge_2_at_base / edge_slope_2
			if clip_t_2 < axis_t_max then axis_t_max = clip_t_2 end
		elseif edge_2_at_base < 0 then
			axis_t_min, axis_t_max = 1, 0
		end

		if axis_t_min <= axis_t_max then
			const plane_dot_at_sample = plane_dot_at_base + axis_t_min * plane_dot_delta_axis
			if plane_dot_at_sample * plane_dot_at_sample < closest_dist_sq * face_normal_len_sq then
				closest_dist_sq = plane_dot_at_sample * plane_dot_at_sample / face_normal_len_sq
				const inv_normal_len = 1 / math.sqrt(face_normal_len_sq)
				const unit_normal = face_normal_raw * inv_normal_len
				closest_normal = if plane_dot_at_sample >= 0 then unit_normal else unit_normal * -1
			end
		end
	end

	-- Edge cylinders and vertex spheres
	closest_dist_sq, closest_normal = try_edge(closest_dist_sq, closest_normal, axis_bottom, tri_a, edge_01)
	closest_dist_sq, closest_normal = try_edge(closest_dist_sq, closest_normal, axis_bottom, tri_b, edge_12)
	closest_dist_sq, closest_normal = try_edge(closest_dist_sq, closest_normal, axis_bottom, tri_c, edge_20)
	closest_dist_sq, closest_normal = try_vertex(closest_dist_sq, closest_normal, axis_x, axis_z, axis_min_y, axis_max_y, tri_a)
	closest_dist_sq, closest_normal = try_vertex(closest_dist_sq, closest_normal, axis_x, axis_z, axis_min_y, axis_max_y, tri_b)
	closest_dist_sq, closest_normal = try_vertex(closest_dist_sq, closest_normal, axis_x, axis_z, axis_min_y, axis_max_y, tri_c)

	if closest_dist_sq < PLAYER_RADIUS_SQ then
		local normal = closest_normal
		if not normal then
			-- Exact overlap (separation == 0): push out along the face normal,
			-- toward whichever side the capsule center is on
			const capsule_center = (axis_bottom + axis_top) * 0.5
			const inv_normal_len = 1 / math.sqrt(face_normal_len_sq)
			const unit_normal = face_normal_raw * inv_normal_len
			normal = if vector.dot(capsule_center - tri_a, face_normal_raw) >= 0
				then unit_normal
				else unit_normal * -1
		end
		return true, PLAYER_RADIUS - math.sqrt(closest_dist_sq), normal :: vector
	end

	return false, 0, vector.zero
end

-- Resolves the player capsule at `position` against nearby chunk geometry.
const function resolve_collisions(position: vector): (vector, boolean, vector)
	-- Initialize groundedness states
	local grounded = false
	local ground_normal = vector.create(0, 1, 0)

	-- The two sphere centers of the capsule's axis segment
	local axis_bottom = position - CAPSULE_SEGMENT_HALF_LEN_VEC_Y
	local axis_top = position + CAPSULE_SEGMENT_HALF_LEN_VEC_Y

	-- Resolve chunk collision, for the only sensible candidate chunk
	const chunk_x = position.x // CHUNK_SIZE
	const chunk_z = position.z // CHUNK_SIZE
	const chunk_coord = vector.create(chunk_x, 0, chunk_z)
	const chunk_offset = chunk_coord * CHUNK_SIZE

	const chunk_index = CHUNK_COORDS[chunk_coord]
	const chunk_raw_mesh = CHUNK_RAW_MESHES[chunk_index]
	const chunk_vertices = chunk_raw_mesh.vertices
	const chunk_faces = chunk_raw_mesh.faces

	for _ = 1, COLLISION_ITERATIONS do
		local no_hit = true

		-- For every triangle on the candidate chunk
		for _, face in chunk_faces do
			const va = chunk_vertices[face.x] + chunk_offset
			const vb = chunk_vertices[face.y] + chunk_offset
			const vc = chunk_vertices[face.z] + chunk_offset
			const hit, contact_depth, contact_normal = capsule_vs_triangle(axis_bottom, axis_top, va, vb, vc)

			if hit then
				position = position + contact_normal * (contact_depth + COLLISION_SKIN)
				axis_bottom = position - CAPSULE_SEGMENT_HALF_LEN_VEC_Y
				axis_top = position + CAPSULE_SEGMENT_HALF_LEN_VEC_Y
				no_hit = false

				if contact_normal.y > GROUND_NORMAL_MIN_Y then
					grounded = true
					ground_normal = contact_normal
				end
			end
		end

		if no_hit then break end
	end

	return position, grounded, ground_normal
end

const function sync_input_events(delta: number): ()
	-- Compute camera rotation from input
	CAMERA_YAW += MOUSE_DELTA.x * SENSITIVITY * delta
	CAMERA_PITCH += MOUSE_DELTA.y * SENSITIVITY * delta

	-- Compute the initial desired horizontal velocity from input
	const right, up, forward = kosmos.getCameraBasis()
	local wish_dir =
		forward * MOVE_DIRECTION.z -
		right   * MOVE_DIRECTION.x +
		up      * MOVE_DIRECTION.y

	-- Flatten vertical component for walking
	wish_dir = vector.create(wish_dir.x, 0, wish_dir.z)
	if vector.magnitude(wish_dir) > 0.001 then
		wish_dir = vector.normalize(wish_dir)
	end

	-- Apply horizontal acceleration
	VELOCITY = vector.create(
		wish_dir.x * MAX_SPEED,
		VELOCITY.y,
		wish_dir.z * MAX_SPEED
	)

	-- Gravity
	VELOCITY = VELOCITY + vector.create(0, -GRAVITY * delta, 0)

	-- Jump (hook into your input system)
	if MOVE_DIRECTION.y > 0 and GROUNDED then
		VELOCITY = vector.create(VELOCITY.x, JUMP_SPEED, VELOCITY.z)
		GROUNDED = false
	end

	-- Integrate
	const new_pos = CAMERA_POSITION + VELOCITY * delta

	-- Resolve
	const resolved, grounded, ground_normal = resolve_collisions(new_pos)
	CAMERA_POSITION = resolved
	GROUNDED = grounded

	-- Zero out velocity into the ground to avoid jitter
	if grounded then
		const into_ground = vector.dot(VELOCITY, ground_normal)
		if into_ground < 0 then
			VELOCITY = VELOCITY - ground_normal * into_ground
		end
	end

	kosmos.setCameraPosition(CAMERA_POSITION)
	kosmos.setCameraRotation(CAMERA_YAW, CAMERA_PITCH)
end

const function sync_scene_events(delta: number): ()
	OBJ_ROT += OBJ_ROT_SPEED * delta
	const cos_obj_rot = math.cos(OBJ_ROT)
	kosmos.setObjectRotation(obj1, OBJ_ROT, 0, cos_obj_rot)
	kosmos.setObjectRotation(obj2, OBJ_ROT, 0, cos_obj_rot)
end

const function sync_chunks(delta: number): ()
	CHUNKING_RATE_DEBOUNCE += delta

	-- If it's not the right tick to sync, then skip
	if CHUNKING_RATE_DEBOUNCE < CHUNKING_TICK_RATE then return end

	-- Find the center chunk coordinates
	const center_chunk_x = CAMERA_POSITION.x // CHUNK_SIZE
	const center_chunk_z = CAMERA_POSITION.z // CHUNK_SIZE

	if LAST_CENTER_X == center_chunk_x
	and LAST_CENTER_Z == center_chunk_z
	then return end

	-- De-commission chunks that are outside the render radius
	for chunk_coord in CHUNK_COORDS do
		const dx = chunk_coord.x - center_chunk_x
		const dz = chunk_coord.z - center_chunk_z

		-- * enforce euclidian distance
		if dx*dx + dz*dz > CHUNK_RENDER_SQUARE then
			const chunk_index = CHUNK_COORDS[chunk_coord]
			table.insert(FREE_CHUNK_INDEX_POOL, chunk_index)

			CHUNK_COORDS[chunk_coord] = nil
		end
	end

	-- Retain or re-commission chunks that are within the render radius 
	for dz = -CHUNK_RENDER_RADIUS, CHUNK_RENDER_RADIUS do
		const chunk_z = dz + center_chunk_z

		for dx = -CHUNK_RENDER_RADIUS, CHUNK_RENDER_RADIUS do
			const chunk_x = dx + center_chunk_x

			-- * enforce euclidian distance
			if dx*dx + dz*dz > CHUNK_RENDER_SQUARE then continue end

			const chunk_coord = vector.create(chunk_x, 0, chunk_z)

			-- * already exists, retain
			if CHUNK_COORDS[chunk_coord] then continue end

			-- * re-commission a free chunk!
			local chunk_index = table.remove(FREE_CHUNK_INDEX_POOL) :: number

			-- * `chunk_index` being nil means the pool is exhausted,
			--   which means there are fresh meshes to be generated,
			--   which is either caused by initialization, or a change
			--   to `CHUNK_RENDER_RADIUS` to something larger, in runtime.
			if chunk_index == nil then
				N_CHUNK_GENERATED += 1

				const chunk_raw_mesh = chunk.generate()
				const chunk_mesh_id = kosmos.mesh(chunk_raw_mesh)
				chunk_index = N_CHUNK_GENERATED

				CHUNK_RAW_MESHES[chunk_index] = chunk_raw_mesh
				CHUNK_MESH_IDS[chunk_index] = chunk_mesh_id
				CHUNK_OBJECT_IDS[chunk_index] = kosmos.object(chunk_mesh_id, grass)
			end

			const chunk_raw_mesh = CHUNK_RAW_MESHES[chunk_index]
			const chunk_mesh_id = CHUNK_MESH_IDS[chunk_index]
			const chunk_object_id = CHUNK_OBJECT_IDS[chunk_index]

			chunk.set_chunk_data(chunk_raw_mesh, chunk_x, chunk_z)
			kosmos.recomputeMeshBounds(chunk_mesh_id)
			kosmos.setObjectPosition(chunk_object_id, chunk_coord * CHUNK_SIZE)

			CHUNK_COORDS[chunk_coord] = chunk_index
		end
	end

	CHUNKING_RATE_DEBOUNCE = 0
	LAST_CENTER_X = center_chunk_x
	LAST_CENTER_Z = center_chunk_z
end

const function FRAME(delta: number): ()
	sync_chunks(delta)
	sync_input_events(delta)
	sync_scene_events(delta)

	const start_tick = os.clock()
	kosmos.clear()
	kosmos.render()
	const end_tick = os.clock()

	BUDGET_CONSUMED_PERCENT = ((end_tick - start_tick) / delta) * 100
end

const function SET_INPUT(new_mouse_delta: vector, new_move_direction: vector): ()
	MOVE_DIRECTION = new_move_direction
	MOUSE_DELTA = new_mouse_delta
end

const function SET_SCREEN_RESOLUTION(screen_resolution: vector): ()
	kosmos.setRenderResolution(screen_resolution)
	kosmos.setViewResolution(screen_resolution)
end

const function GET_FRAME_BUDGET_CONSUMED(): (number)
	return BUDGET_CONSUMED_PERCENT
end

return {
	max_resolution = MAX_RESOLUTION,
	image = IMAGE,
	frame = FRAME,
	set_input = SET_INPUT,
	set_screen_resolution = SET_SCREEN_RESOLUTION,
	get_frame_budget_consumed = GET_FRAME_BUDGET_CONSUMED, 
}