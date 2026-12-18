extends SceneTree
## Focused procedural-rig invariants. Runs without a renderer or game solver.
const Runner = preload("res://scripts/runner_visual.gd")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _expect(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func _pose(runner: Node3D) -> Array:
	var result: Array = []
	var nodes: Array = [runner._body,runner._hips,runner._chest,runner._head,runner._tail,runner._tail_tip,runner._ponytail,runner._hair_tip]
	for collection in [runner._arms,runner._forearms,runner._legs,runner._shins,runner._feet,runner._ears,runner._eyes]:
		nodes.append_array(collection)
	for node in nodes: result.append(node.transform)
	result.append(runner._skill_ring.transform)
	result.append(runner._skill_ring.visible)
	result.append(runner._skill_label.visible)
	return result


func _run() -> void:
	var runner = Runner.new()
	root.add_child(runner)
	var data: Dictionary = {"id":0,"name":"Original runner","color":"48c4bf","hair":"765044","skills":["200332"]}
	var original: Dictionary = data.duplicate(true)
	runner.configure(data)
	_expect(data == original,"Building a visual must not mutate the supplied race/build data")
	var node_count: int = runner.find_children("*","",true,false).size()
	var meshes: int = runner.find_children("*","MeshInstance3D",true,false).size()
	_expect(meshes <= 75 and node_count <= 115,"Articulated runners must keep a bounded mobile-friendly mesh/node budget")
	var motion: Dictionary = {"distance":420.0,"progress":0.35}
	var unchanged: Dictionary = motion.duplicate(true)
	runner.animate_runner(19.0,22.0,0.7,"Corner Adept",motion)
	var paused_pose: Array = _pose(runner)
	for frame in range(60): runner.animate_runner(19.0,22.0,0.7,"Corner Adept",motion)
	_expect(_pose(runner) == paused_pose,"Repeated paused frames must not advance any limb, hair, blink or skill effect")
	_expect(motion == unchanged,"Animation must never write into the reference motion input")
	for frame in range(241):
		var time: float = float(frame) / 30.0
		runner.animate_runner(18.0 + 0.8 * time,time,0.7,"",{"distance":18.0 * time + 0.4 * time * time,"progress":time / 10.0})
	var thirty_fps: Array = _pose(runner)
	for frame in range(481):
		var time: float = float(frame) / 60.0
		runner.animate_runner(18.0 + 0.8 * time,time,0.7,"",{"distance":18.0 * time + 0.4 * time * time,"progress":time / 10.0})
	_expect(_pose(runner) == thirty_fps,"The same accelerating trace at30/60fps must reach the exact same pose")
	runner.animate_runner(24.4,8.0,0.7,"",{"distance":169.6,"progress":0.8})
	_expect(_pose(runner) == thirty_fps,"Seeking directly to a trace frame must reproduce the integrated playback pose")
	runner.animate_runner(0.0,0.0,1.0,"",{"distance":0.0,"progress":0.0})
	var idle: Array = _pose(runner)
	runner.animate_runner(24.0,100.0,0.2,"",{"distance":2000.0,"progress":0.9})
	runner.animate_runner(0.0,0.0,1.0,"",{"distance":0.0,"progress":0.0})
	_expect(_pose(runner) == idle,"Replay rewind must restore the exact idle pose without accumulated animation state")
	runner.animate_runner(19.0,200.0,0.7,"",{"distance":3500.0,"progress":0.4})
	var before: Vector3 = runner._legs[0].rotation
	runner.animate_runner(19.01,200.0,0.7,"",{"distance":3500.0,"progress":0.4})
	_expect(before.distance_to(runner._legs[0].rotation) < 0.02,"Small late-race speed changes must not jump the gait phase")
	var lowest_sole: float = INF
	var highest_ankle: float = 0.0
	var deepest_knee: float = 0.0
	for frame in range(120):
		var time: float = float(frame) / 120.0 / 2.43
		runner.animate_runner(18.0,time,1.0,"",{"distance":18.0 * time,"progress":0.3})
		for index in range(2):
			var foot: Node3D = runner._feet[index]
			for z in [-0.1945,0.0905]:
				lowest_sole = minf(lowest_sole,(foot.global_transform * Vector3(0.0,-0.105,z)).y)
			highest_ankle = maxf(highest_ankle,foot.global_position.y)
			deepest_knee = maxf(deepest_knee,-runner._shins[index].rotation.x)
			_expect(runner._shins[index].rotation.x <= 0.0,"Knees must flex toward the rear, never reverse-bend")
	_expect(lowest_sole >= -0.003,"A complete stride must not bury the shoe soles below the runner ground plane")
	_expect(highest_ankle > 0.35 and deepest_knee > 1.6,"Swing recovery must lift heels and fold the knees instead of marching with straight legs")
	runner.animate_runner(18.0,1.0,1.0,"",{"distance":18.0,"progress":0.3})
	var cruising: float = runner._chest.rotation.x
	runner.animate_runner(18.0,1.0,1.0,"",{"distance":18.0,"progress":0.95})
	_expect(runner._chest.rotation.x < cruising - 0.04,"Final-section visual effort must alter posture without changing race speed")
	runner.animate_runner(18.0,1.0,0.05,"",{"distance":18.0,"progress":0.3})
	_expect(runner._chest.rotation.x < cruising - 0.04,"Low-energy posture must visibly differ from fresh cruising")
	runner.set_selected(true)
	runner.animate_runner(18.0,1.0,0.5,"Corner Adept",{"distance":18.0})
	_expect(runner._selection.visible and runner._skill_ring.visible and runner._skill_label.visible,"Selected active skills must retain their readable indicators")
	_expect(runner._aura.visible,"An active skill shows its light aura")
	var aura_clock: Variant = runner._aura_material.get_shader_parameter("clock")
	runner.animate_runner(18.0,1.0,0.5,"Corner Adept",{"distance":18.0})
	_expect(runner._aura_material.get_shader_parameter("clock") == aura_clock,"A paused replay freezes the aura animation")
	runner.animate_runner(0.0,1.0,0.5,"",{"distance":18.0})
	_expect(not runner._skill_ring.visible and not runner._skill_label.visible and not runner._aura.visible,"Inactive skill effects must clear immediately")
	runner.configure(data)
	_expect(runner.find_children("*","",true,false).size() == node_count,"Reconfiguring a runner must not accumulate rig nodes")
	print("RUNNER BUDGET: ",meshes," meshes / ",node_count," nodes; sole minimum=",lowest_sole," heel recovery=",highest_ankle)
	runner.queue_free()
	await process_frame
	await process_frame
	print("%s: %d runner animation checks" % ["PASS" if failures == 0 else "FAIL",checks])
	quit(0 if failures == 0 else 1)
