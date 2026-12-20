extends Node2D

const OUT := "res://../builds/actors/after/debug_worm.png"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cam := Camera2D.new()
	cam.position = Vector2(320.0, 300.0)
	cam.zoom = Vector2(3.0, 3.0)
	add_child(cam)
	cam.make_current()
	var w := preload("res://scenes/actors/worm.tscn").instantiate()
	w.position = Vector2(320.0, 300.0)
	w.set_physics_process(false)
	add_child(w)
	w.state = Worm.State.EMERGE
	w.state_t = 0.3
	w.rise = 0.82
	w._jaw = 0.66
	w.facing = 1
	w._wob = 1.7
	w.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT)
	print("DEBUG SHOT")
	get_tree().quit()
