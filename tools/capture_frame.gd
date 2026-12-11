extends SceneTree

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("Usage: capture_frame.gd -- <scene_path> <out_png> [frames]")
		quit(1)
		return
	var scene_path: String = args[0]
	var out_path: String = args[1]
	var wait_frames: int = int(args[2]) if args.size() >= 3 else 20

	var packed := load(scene_path) as PackedScene
	if packed == null:
		push_error("Failed to load scene: " + scene_path)
		quit(1)
		return
	var inst := packed.instantiate()
	root.add_child(inst)

	for i in range(wait_frames):
		await process_frame

	var img := root.get_texture().get_image()
	if img == null:
		push_error("Failed to capture viewport image")
		quit(1)
		return
	var err := img.save_png(out_path)
	if err != OK:
		push_error("Failed to save PNG: " + out_path)
		quit(1)
		return
	print("Captured frame to: ", out_path)
	quit(0)
