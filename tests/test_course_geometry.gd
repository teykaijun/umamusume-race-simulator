extends SceneTree
## Independent distance/turn/continuity regressions for the rendered course.
const Geometry = preload("res://scripts/course_geometry.gd")
const RaceWorld = preload("res://scripts/race_world.gd")
var checks: int = 0
var failures: int = 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(value: bool,message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		if failures < 20: push_error(message)

func _run() -> void:
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog_global.json"))
	var jp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog_jp.json"))
	catalog.courses.append_array(jp.courses)
	var tokyo: Dictionary = {}
	var niigata: Dictionary = {}
	for course in catalog.courses:
		if str(course.id)=="10606": tokyo=course
		if str(course.id)=="10301": niigata=course
		var geometry = Geometry.new()
		geometry.configure(course)
		if not geometry.straight_only:
			_expect(geometry.surface_point(0.0).distance_to(geometry.surface_point(geometry.perimeter))<0.00001,"Closed elevation profile has no lap seam")
			_expect(geometry.render_routes()[0].kind=="ring","One continuous course surface is rendered, not overlapping lap surfaces")
			for index in range(21):
				var meters: float=float(course.distance)*float(index)/20.0
				if not bool(geometry.section_at(meters).get("chute",false)):
					_expect(is_equal_approx(geometry.point(meters).y,geometry.surface_point(geometry.route_coordinate(meters)).y),"Runner feet use the same shared road elevation")
		for section in geometry.sections:
			var start: float = float(section.start)
			var end: float = float(section.end)
			_expect(geometry.point(start).is_finite() and geometry.point(end).is_finite(),"Finite path: "+str(course.name))
			if start>0.0:
				_expect(geometry.point(start-0.001).distance_to(geometry.point(start+0.001))<0.01,"No teleport at source boundary: "+str(course.name)+" "+str(start))
			if not bool(section.corner):
				var a: Vector3 = geometry.point(lerpf(start,end,0.25))
				var b: Vector3 = geometry.point(lerpf(start,end,0.5))
				var c: Vector3 = geometry.point(lerpf(start,end,0.75))
				a.y=0.0; b.y=0.0; c.y=0.0
				if a.distance_to(c)>0.01:
					_expect((b-a).normalized().dot((c-b).normalized())>0.999,"Source straight remains straight: "+str(course.name)+" "+str(start))
				else: _expect(not geometry.warnings.is_empty(),"Missing source interval shape is visibly flagged")
	var geometry = Geometry.new()
	geometry.configure(tokyo)
	for meters in [0.0,100.0,324.0,900.0,1200.0,1349.0,1875.0,2200.0,2399.0]:
		_expect(not bool(geometry.section_at(meters).corner),"Tokyo2400 straight at %s m"%meters)
	for meters in [325.0,500.0,575.0,899.0,1350.0,1625.0,1874.0]:
		_expect(bool(geometry.section_at(meters).corner),"Tokyo2400 corner at %s m"%meters)
	_expect(is_equal_approx(geometry.elevation(40.0),0.12),"Tokyo opening 40m climbs0.6m before display scale")
	_expect(is_equal_approx(geometry.elevation(1200.0)-geometry.elevation(1125.0),0.30),"Tokyo75m uphill at2%")
	_expect(is_equal_approx(geometry.elevation(1500.0)-geometry.elevation(1250.0),-0.75),"Tokyo250m downhill at1.5%")
	var left_a: Vector3 = geometry.point(400.0)-geometry.point(390.0)
	var left_b: Vector3 = geometry.point(410.0)-geometry.point(400.0)
	_expect(left_a.cross(left_b).y>0.0,"Tokyo left hand turn is visually left")
	var right_course: Dictionary = tokyo.duplicate(true)
	right_course.clockwise=true
	geometry.configure(right_course)
	var right_a: Vector3 = geometry.point(400.0)-geometry.point(390.0)
	var right_b: Vector3 = geometry.point(410.0)-geometry.point(400.0)
	_expect(right_a.cross(right_b).y<0.0,"Right hand turn is visually right")
	geometry.configure(niigata)
	_expect(geometry.straight_only,"Niigata1000 uses a straight course")
	_expect(is_equal_approx(geometry.point(1000.0).distance_to(geometry.point(0.0)),1000.0*Geometry.WORLD_SCALE),"Niigata start to finish spans1000m without an oval wrap")
	for meters in range(0,1001,10):
		_expect(is_zero_approx(geometry.point(float(meters)).z),"Niigata no hidden turns")
	for course in [tokyo,niigata]:
		var world: Node3D = RaceWorld.new()
		root.add_child(world)
		world.build_world(course)
		_expect(world.geometry != null,"Full catalog course reaches world renderer")
		_expect(world._race_position(0.0,0.0).distance_to(world._race_position(float(course.distance),0.0))>1.0,"Start and finish distinct for "+str(course.name))
		_expect(world._environment_root.get_child_count()<85,"Course scenery remains batched for mobile")
		var runners: Array=[{"id":0,"name":"A","color":"#55ddd4","hair":"#87684d"},{"id":1,"name":"B","color":"#f08078","hair":"#353345"}]
		world.set_roster(runners)
		var safe: Rect2=Rect2(0.25,0.15,0.60,0.65)
		world.set_camera_safe_rect(safe)
		for mode in [0,1,2]:
			world.set_camera_mode(mode)
			for progress in [0.0,0.2,0.45,0.7,1.0]:
				var states: Array=runners.duplicate(true)
				for index in range(states.size()): states[index].merge({"distance":maxf(0.0,float(course.distance)*progress-float(index)*50.0),"lane":float(index)*3.0,"lane_max":11.25,"simulation_mode":"field","speed":20.0,"energy":0.8,"active_skill":""})
				world.update_race(states,40.0,0.0)
				for index in range(1 if mode==1 else 2):
					var runner: Node3D=world._runners[index]
					for height in [0.0,3.35*Geometry.WORLD_SCALE]:
						var point: Vector3=runner.position+Vector3.UP*height
						var normalized: Vector2=world.camera.unproject_position(point)/root.get_visible_rect().size
						_expect(safe.grow(0.005).has_point(normalized),"Course camera retains runner in visible UI opening")
		world.queue_free()
		await process_frame
	print("%s: %d source course geometry checks"%["PASS" if failures==0 else "FAIL",checks])
	quit(0 if failures==0 else 1)
