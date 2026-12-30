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
const MAX_VELOCITY = vector.one * 200
const SENSITIVITY = 0.5

-- Chunking parameters
const CHUNKING_TICK_RATE = 1/4

const CHUNK_RENDER_RADIUS = 6
const CHUNK_TILES = 8
const CHUNK_SIZE = 8

const CHUNK_RENDER_SQUARE = CHUNK_RENDER_RADIUS * CHUNK_RENDER_RADIUS

-- Require and/or generate assets
const kosmogony = require("./src")
const kosmos = kosmogony(IMAGE, W, MAX_RESOLUTION)
const profiler = require("./demo/engine/profiler")
const resolve_collisions = require("./demo/engine/collision")
const obj_parser = require("./demo/engine/obj_parser")
const skybox_maker = require("./demo/procedural/skybox")

const chunk = require("./demo/procedural/chunk")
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
const pengar_obj = kosmos.object(pengar, diamond_plate)
kosmos.setObjectPosition(pengar_obj, vector.create(-0.625, 1, 1))
kosmos.setObjectRotation(pengar_obj, math.pi, 0, 0)

const cube_obj = kosmos.object(cube, cat)
const cube_obj_offset = vector.create(0.625, 1, 1)
kosmos.setObjectPosition(cube_obj, cube_obj_offset)

kosmos.setSkyboxTextures(
	skybox_front, skybox_back,
	skybox_left, skybox_right,
	skybox_top, skybox_bottom
)

-- Profile state
const PROFILE_CTX = {
	__format = "<b>%.2f%%</b>",
	__order = {
		"sync_chunks",
		"sync_scene_events",
		"sync_input_events",
		"queue_collisions",
		"sync_collision_events",
		"render",
	},
	sync_chunks = 0,
	sync_scene_events = 0,
	sync_input_events = 0,
	queue_collisions = 0,
	sync_collision_events = 0,
	render = 0,
}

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

-- * Yes, the vector datatype actually has stable hashing semantics for standard Luau runtimes!
const CHUNK_COORDS: {[vector]: number} = {}

-- * The following three tables grow the same size together.
const CHUNK_RAW_MESHES = table.create<<kosmogony.raw_mesh>>(CHUNK_RENDER_SQUARE) -- Raw meshes from `chunk.generate()`
const CHUNK_MESH_IDS = table.create<<number>>(CHUNK_RENDER_SQUARE) -- IDs registered from `kosmos.mesh()`
const CHUNK_OBJECT_IDS = table.create<<number>>(CHUNK_RENDER_SQUARE) -- IDs registered from `kosmos.object()`
local N_CHUNK_GENERATED = 0

const FREE_CHUNK_INDEX_POOL = table.create<<number>>(CHUNK_RENDER_SQUARE) -- index that point to the mesh, mesh ID, and object ID of a freed chunk

local LAST_CENTER_X = math.huge
local LAST_CENTER_Z = math.huge

local CHUNKING_RATE_DEBOUNCE = CHUNKING_TICK_RATE

const function profile_time<P...>(func: (P...) -> (), ...: P...)
	local start_time = os.clock()
	func(...)
	const end_time = os.clock()
	return end_time - start_time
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

	-- Jump
	if MOVE_DIRECTION.y > 0 and GROUNDED then
		VELOCITY = vector.create(VELOCITY.x, JUMP_SPEED, VELOCITY.z)
		GROUNDED = false
	end

	-- Guard camera position incase they're falling to the void
	if CAMERA_POSITION.y < -100 then
		CAMERA_POSITION += vector.create(0, 120)
		VELOCITY = vector.zero
	else
		-- else, apply velocity cap
		VELOCITY = vector.min(VELOCITY, MAX_VELOCITY)
	end

	-- Integrate
	CAMERA_POSITION = CAMERA_POSITION + VELOCITY * delta
end

const function sync_scene_events(delta: number): ()
	OBJ_ROT += OBJ_ROT_SPEED * delta
	const cos_obj_rot = math.cos(OBJ_ROT)
	kosmos.setObjectRotation(pengar_obj, OBJ_ROT, 0, cos_obj_rot)
	kosmos.setObjectRotation(cube_obj, OBJ_ROT, 0, cos_obj_rot)
end

const function sync_chunks(delta: number): ()
	CHUNKING_RATE_DEBOUNCE += delta

	-- If it's not the right tick to sync, then skip
	if CHUNKING_RATE_DEBOUNCE < CHUNKING_TICK_RATE then return end

	-- Find the center chunk coordinates
	const center_chunk_x = CAMERA_POSITION.x // CHUNK_SIZE
	const center_chunk_z = CAMERA_POSITION.z // CHUNK_SIZE

	-- If we're still on the same center chunk as before, then skip
	if LAST_CENTER_X == center_chunk_x and LAST_CENTER_Z == center_chunk_z then return end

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

const COLLISION_MESHES = table.create<<kosmogony.raw_mesh>>(8)
const COLLISION_POSITIONS = table.create<<vector>>(8)

const function queue_collisions(): ()
	table.clear(COLLISION_MESHES)
	table.clear(COLLISION_POSITIONS)

	-- Queue the only sensible candidate chunk: the center chunk
	do
		const chunk_x = CAMERA_POSITION.x // CHUNK_SIZE
		const chunk_z = CAMERA_POSITION.z // CHUNK_SIZE
		const chunk_coord = vector.create(chunk_x, 0, chunk_z)
		const chunk_offset = chunk_coord * CHUNK_SIZE

		const chunk_index = CHUNK_COORDS[chunk_coord]
		const chunk_raw_mesh = CHUNK_RAW_MESHES[chunk_index]
		COLLISION_MESHES[1] = chunk_raw_mesh
		COLLISION_POSITIONS[1] = chunk_offset
	end

	-- Queue the cat cube 'cuz why not
	COLLISION_MESHES[2] = cube_mesh
	COLLISION_POSITIONS[2] = cube_obj_offset
end

const function sync_collision_events(): ()
	const resolved, grounded, ground_normal = resolve_collisions(CAMERA_POSITION ,COLLISION_MESHES, COLLISION_POSITIONS)
	CAMERA_POSITION = resolved
	GROUNDED = grounded

	-- Zero out velocity into the ground to avoid jitter
	if grounded then
		const into_ground = vector.dot(VELOCITY, ground_normal)
		if into_ground < 0 then
			VELOCITY = VELOCITY - ground_normal * into_ground
		end
	end
end

const function render(): ()
	kosmos.clear()
	kosmos.render()
end

const function FRAME(delta: number): ()
	PROFILE_CTX.sync_chunks = profile_time(sync_chunks, delta) / delta * 100
	PROFILE_CTX.sync_scene_events = profile_time(sync_scene_events, delta) / delta * 100
	PROFILE_CTX.sync_input_events = profile_time(sync_input_events, delta) / delta * 100
	PROFILE_CTX.queue_collisions = profile_time(queue_collisions) / delta * 100
	PROFILE_CTX.sync_collision_events = profile_time(sync_collision_events) / delta * 100

	kosmos.setCameraPosition(CAMERA_POSITION)
	kosmos.setCameraRotation(CAMERA_YAW, CAMERA_PITCH)

	PROFILE_CTX.render = profile_time(render) / delta * 100
end

const function SET_INPUT(new_mouse_delta: vector, new_move_direction: vector): ()
	MOVE_DIRECTION = new_move_direction
	MOUSE_DELTA = new_mouse_delta
end

const function SET_SCREEN_RESOLUTION(screen_resolution: vector): ()
	kosmos.setRenderResolution(screen_resolution)
	kosmos.setViewResolution(screen_resolution)
end

const function GET_PROFILE(): (string)
	profiler.write('Frame Budget', PROFILE_CTX :: profiler.value)
	return profiler.flush()
end

return {
	max_resolution = MAX_RESOLUTION,
	image = IMAGE,
	frame = FRAME,
	set_input = SET_INPUT,
	set_screen_resolution = SET_SCREEN_RESOLUTION,
	get_profile = GET_PROFILE,
}