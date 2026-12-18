extends SceneTree
## Projection-based world integration checks; no solver physics are changed.

const RaceWorld = preload("res://scripts/race_world.gd")
var checks: int = 0
var failures: int = 0
var capture_dir: String = ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="):
			capture_dir = argument.trim_prefix("--capture-dir=")
	_run.call_deferred()


func _run() -> void:
	var roster: Array = [
		{"id":0,"name":"Example A","color":"#55ddd4","hair":"#87684d"},
		{"id":1,"name":"Example B","color":"#f08078","hair":"#353345"}
	]
	for size in [Vector2i(1440,900),Vector2i(1280,720)]:
		root.size = size
		root.content_scale_size = size
		await process_frame
		var safe: Rect2 = Rect2(20.0 / size.x, 100.0 / size.y, 1120.0 / size.x, 686.0 / size.y) if size.x == 1440 else Rect2(20.0 / size.x, 126.0 / size.y, 960.0 / size.x, 448.0 / size.y)
		for clockwise in [true,false]:
			var world: Node3D = RaceWorld.new()
			root.add_child(world)
			world.build_world({"distance":2400,"surface":"Turf","clockwise":clockwise})
			world.set_roster(roster)
			world.set_camera_safe_rect(safe)
			for mode in [0,1,2]:
				world.set_camera_mode(mode)
				for distance in [0.0,140.0,450.0,650.0,950.0,1200.0,1700.0,2350.0,2400.0]:
					for gap in [0.0,55.0,120.0]:
						var states: Array = _states(roster,distance,gap)
						var before: Array = states.duplicate(true)
						world.update_race(states,distance / 20.0,1.0 / 60.0)
						_expect(states == before,"World leaves trace dictionaries unchanged")
						for index in range(2 if mode != 1 else 1):
							_check_subject(world,index,safe,"%s clockwise%s mode%d distance%s gap%s" % [size,clockwise,mode,distance,gap])
						var camera_pose: Transform3D = world.camera.transform
						var offsets: Vector2 = Vector2(world.camera.h_offset,world.camera.v_offset)
						world.update_race(states,distance / 20.0,2.0)
						_expect(world.camera.transform.is_equal_approx(camera_pose) and offsets.is_equal_approx(Vector2(world.camera.h_offset,world.camera.v_offset)),"Paused camera does not drift with render delta")
						world.update_race(_states(roster,600.0,31.0),30.0,0.2)
						world.update_race(states,distance / 20.0,0.0)
						_expect(world.camera.transform.is_equal_approx(camera_pose) and offsets.is_equal_approx(Vector2(world.camera.h_offset,world.camera.v_offset)),"Seeking restores exact composition independently of frame history")
			world.set_camera_mode(1)
			world.update_race(_states(roster,650.0,20.0),35.0,0.0)
			var previous: Transform3D = world.camera.transform
			world.set_focus(1)
			_expect(not world.camera.transform.is_equal_approx(previous),"Manual focus changes still work while paused")
			world.set_camera_mode(0)
			_expect(not world.camera.transform.is_equal_approx(previous),"Manual mode changes still work while paused")
			# Setup has a narrower central opening than active replay.
			var setup_safe: Rect2 = safe
			setup_safe.position.x = 362.0 / float(size.x)
			setup_safe.size.x = safe.end.x - setup_safe.position.x
			world.set_camera_safe_rect(setup_safe)
			world.update_race(_states(roster,0.0,0.0),0.0,0.0)
			for index in range(2): _check_subject(world,index,setup_safe,"Setup opening")
			_expect(world._environment_root.get_child_count() < 60,"Static stadium stays batched for mobile")
			if not capture_dir.is_empty() and clockwise:
				world.set_camera_safe_rect(safe)
				world.update_race(_states(roster,650.0,5.0),35.0,0.0)
				await process_frame
				await RenderingServer.frame_post_draw
				DirAccess.make_dir_recursive_absolute(capture_dir)
				var image: Image = root.get_texture().get_image()
				image.save_png(capture_dir.path_join("world-%dx%d.png" % [size.x,size.y]))
			root.remove_child(world)
			world.queue_free()
			await process_frame
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				await process_frame
	await _check_broadcast_group()
	print("%s: %d world framing/pause/seek checks" % ["PASS" if failures == 0 else "FAIL",checks])
	quit(0 if failures == 0 else 1)


func _states(roster: Array,distance: float,gap: float) -> Array:
	var states: Array = roster.duplicate(true)
	for index in range(2):
		states[index].merge({"distance":maxf(0.0,distance-float(index)*gap),"speed":20.0 if distance>0.0 else 0.0,"energy":0.7,"lane":float(index)*1.2,"active_skill":""})
	return states


func _check_subject(world: Node3D,index: int,safe: Rect2,context: String) -> void:
	var runner: Node3D = world._runners[index]
	var pixels: Vector2 = root.get_visible_rect().size
	var allowed: Rect2 = Rect2(safe.position*pixels,safe.size*pixels).grow(0.5)
	for height in [0.0,2.62,3.35]:
		var point: Vector3 = runner.position + Vector3.UP * height
		_expect(not world.camera.is_position_behind(point),context+": subject ahead of camera")
		_expect(allowed.has_point(world.camera.unproject_position(point)),context+": feet/ears/label inside visible UI opening")


func _expect(value: bool,message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		if failures <= 16: push_error(message)


func _check_broadcast_group() -> void:
	# Shared-field broadcast follows the selected runner's group like a TV shot.
	root.size = Vector2i(1440,900)
	var field: Array = []
	for index in range(4):
		field.append({"id":index,"name":"Runner %d" % index,"color":"#55ddd4","hair":"#87684d"})
	var world: Node3D = RaceWorld.new()
	root.add_child(world)
	world.build_world({"distance":2400,"surface":"Turf","clockwise":true})
	world.set_roster(field)
	world.set_camera_safe_rect(Rect2(20.0 / 1440.0, 100.0 / 900.0, 1120.0 / 1440.0, 686.0 / 900.0))
	world.set_camera_mode(0)
	world.set_focus(1)
	var states: Array = []
	for index in range(4):
		var state: Dictionary = field[index].duplicate()
		state.merge({"distance":[600.0,604.0,598.0,680.0][index],"speed":20.0,"energy":0.7,"lane":float(index),"active_skill":"","simulation_mode":"field","lane_max":11.25})
		states.append(state)
	world.update_race(states,30.0,0.0)
	var pixels: Vector2 = root.get_visible_rect().size
	for index in range(3):
		_expect(Rect2(Vector2.ZERO,pixels).has_point(world.camera.unproject_position(world._runners[index].position)),"Broadcast keeps the selected runner's group in shot")
	states[3].distance = 900.0
	world.update_race(states,30.0,0.0)
	_expect(world.camera.position.distance_to(world._runners[1].position) < 40.0,"A distant runner does not shrink the broadcast shot")
	root.remove_child(world)
	world.queue_free()
	await process_frame
