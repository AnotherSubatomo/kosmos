// Handle user inputs

let delta_x = 0
let delta_y = 0
let dont_record_delta = true

canvas.addEventListener("click", async () => {
	await canvas.requestPointerLock()
})

document.addEventListener('mousedown', (event) => {
	if (event.button === 2) (dont_record_delta = false)
})

document.addEventListener('mouseup', (event) => {
	if (event.button === 2) (dont_record_delta = true)
})

document.addEventListener('mousemove', (event) => {
	if (dont_record_delta) return
	delta_x = event.movementX || 0
	delta_y = event.movementY || 0
})

let forward_move = false, back_move = false
let left_move = false, right_move = false
let up_move = false, down_move = false

document.addEventListener('keydown', (event) => {
	const key = event.key.toUpperCase()
	if      (key === 'W') (forward_move = true)
	else if (key === 'S') (back_move = true)
	else if (key === 'A') (left_move = true)
	else if (key === 'D') (right_move = true)
	else if (key === 'E') (up_move = true)
	else if (key === 'Q') (down_move = true)
})

document.addEventListener('keyup', (event) => {
	const key = event.key.toUpperCase()
	if      (key === 'W') (forward_move = false)
	else if (key === 'S') (back_move = false)
	else if (key === 'A') (left_move = false)
	else if (key === 'D') (right_move = false)
	else if (key === 'E') (up_move = false)
	else if (key === 'Q') (down_move = false)
})

export function get_user_inputs() {
	// Fetch mouse delta
	const dx = delta_x
	const dy = delta_y
	// * Reset after reading so we don't keep
	//  moving even when the mouse stops
	delta_x = 0
	delta_y = 0
	// Calculate move direction
	const right = (left_move ? 1 : 0) - (right_move ? 1 : 0)
	const up = (up_move ? 1 : 0) - (down_move ? 1 : 0)
	const forward = (forward_move ? 1 : 0) - (back_move ? 1 : 0)
	return { dx, dy, right, up, forward }
}
