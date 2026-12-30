# kosmos
Platform-agnostic, 3D graphics software rasterizer written in pure Luau

[![Last Commit](https://img.shields.io/github/last-commit/AnotherSubatomo/kosmos/main)](https://github.com/AnotherSubatomo/kosmos/commits/main) [![License: MPL-2.0](https://img.shields.io/badge/License-MPL2.0-yellow.svg?)](https://opensource.org/licenses/MPL-2.0) ![Beta](https://img.shields.io/badge/Beta-blue.svg)

---

`kosmos` is a minimal, single-file, software rasterizer written in pure Luau, that doesn't depend on any specific runtime (platform-agnostic). This agnosticism enables it to be renderable on either [Roblox](https://github.com/AnotherSubatomo/kosmos/tree/main/renderer/Roblox), the [web](https://github.com/AnotherSubatomo/kosmos/tree/main/renderer/web), and even on the [terminal](https://github.com/AnotherSubatomo/kosmos/tree/main/renderer/terminal).

The [demo](https://github.com/AnotherSubatomo/kosmos/tree/main/demo) "game" features procedurally-generated chunk-based terrain, procedurally-generated skybox texture, procedurally-generated grass texture, collision detection, first-person movement system, and a few moving objects in the scene. This demo attempts to be a reasonable stress test and proof that genuinely capable game engines can be built using `kosmos`.

See it in action with the YouTube video below:

<div align="center">

[![Library Showcase](https://img.youtube.com/vi/wjepWJp_qdQ/hqdefault.jpg)](https://www.youtube.com/watch?v=wjepWJp_qdQ)

</div>

## Usage
Upon requiring kosmos, it will return a function with four arguments for `image` (the frame buffer), `w` (the depth buffer), `max_resolution` (the maximum image resolution allowed to be renderable), and `view_resolution` (the actual image resolution planned to render, it is optional, and will default to `max_resolution`).
```luau
const MAX_WIDTH = 320
const MAX_HEIGHT = 240
const MAX_RESOLUTION = vector.create(MAX_WIDTH, MAX_HEIGHT)
const IMAGE = buffer.create(MAX_WIDTH * MAX_HEIGHT * 4)
const W = buffer.create(MAX_WIDTH * MAX_HEIGHT * 4)

const kosmos = require("path/to/kosmos")(IMAGE, W, MAX_RESOLUTION)
```

Upon supplementing its parameters, the function will then return the entire library for manipulating the rasterizer's runtime state. *Do note that every invocations of the function returns a unique runtime state.* 

You can register object assets like meshes and textures via `.mesh()` and `.texture()`. These functions will return a stable ID that represent the asset you pass onto the function.
```luau
const obloid = kosmos.mesh(obloid_mesh)
const cube = kosmos.mesh(cube_mesh)
const earth = kosmos.texture(earth_texture)
const mars = kosmos.texture(mars_texture)
-- `obloid`, `cube`, `earth`, & `mars` are numbers because
-- they hold IDs that point to the assets they represent.
```

These IDs for meshes and textures can then be passed onto `.object()` to create distinct instances of the mesh and texture they represent. This function also returns a stable ID that represent the object they point to.
```luau
const earth_object = kosmos.object(obloid, earth)
const mars_object = kosmos.object(obloid, mars)
```

These IDs for objects can then be passed onto setter functions for object properties, which are exhaustively showcased by the example snippet below:
```luau
kosmos.setObjectPosition(earth_object, vector.create(0.5, 0.5, 0.5))
kosmos.setObjectRotation(earth_object, math.pi, 0, 0)
-- If I wanted the earth object to look like Mars, I can do:
kosmos.setObjectTexture(earth_object, mars)
-- If I wanted the earth object to take the shape of cube, I'd do:
kosmos.setObjectMesh(earth_object, cube)
-- If I wanted the earth object to stop rendering, I can set its
-- texture to `0`, which means "no texture ID". Since there's
-- no texture, there's nothing to render.
kosmos.setObjectTexture(earth_object, 0)
```

For the rest of the API related to scene manipulation, only their function signatures are laid out, as their usage is as obvious as it is self-explanatory:
```luau
-- For camera manipulation, we have the following functions:
kosmos.setCameraRotation(yaw: number?, pitch: number?, roll: number?, world_up: vector?)
kosmos.setCameraPosition(position: vector?)
kosmos.setFieldOfView(yaw: number?, pitch: number?, roll: number?, world_up: vector?)
--- While for lighting and skybox manipulation, we have the following functions:
kosmos.setLightingAmbient(ambient: number)
kosmos.setLightingDirection(direction: vector)
kosmos.setSkyboxTextures(front_id: number?, back_id: number?, left_id: number?, right_id: number?, top_id: number?, bottom_id: number?)
```

To render a single frame onto the image buffer, you simply call `.render()`. To get a continuous video render, simply call `.render()` 60 times per second, or to whatever FPS you target. Another function, `.clear()`, then clears the image buffer&mdash;it is recommended that you call this function before every render call to prevent "ghosting" artifacts.

For a better idea on how `kosmos` can be generally utilized, I highly recommend reading the source of the demo above. If you like more fun, you can clone the repository, run the demo in Roblox Studio, then twiddle and tinker with the source code to see what changes visually or mechanically.

## Q&A
* **Why did you start this project?**
	- To see how far I can go with implementing a custom 3D graphics engine in pure Luau (and for it to be able to run smoothly on Roblox)
	- ~~To be able to mimic [hailtododongo](https://www.youtube.com/@hailtododongo)'s custom rendering pipeline for the N64~~ (was actually more inefficient for machines that aren't N64, which makes sense)
	- Because I like *tsoding* (a word coined by Mr. [Zozin](https://www.youtube.com/@Tsoding), which means "programming for fun")