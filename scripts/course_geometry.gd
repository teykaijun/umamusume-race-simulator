extends RefCounted
## Course-aligned replay geometry. Source data supplies distance intervals, not
## surveyed XY coordinates: bend radii are reconstructed, never claimed exact.

const WORLD_SCALE: float = 0.20
var source: Dictionary = {}
var sections: Array[Dictionary] = []
var distance: float = 1600.0
var straight_only: bool = false
var clockwise: bool = false
var radius: float = 30.0
var straight_length: float = 100.0
var perimeter: float = 0.0
var track_width: float = 3.0
var bounds: AABB
var warnings: PackedStringArray = []
var _height_profile: PackedFloat32Array = []
const HEIGHT_SAMPLES: int = 768


func configure(value: Dictionary) -> void:
	source = value.duplicate(true)
	distance = float(source.get("distance",1600.0))
	clockwise = bool(source.get("clockwise",false))
	straight_only = int(source.get("turn",0)) == 4 or source.get("corners",[]).is_empty()
	track_width = maxf(2.0,float(source.get("lane_max",15000.0)) / 1000.0 * WORLD_SCALE)
	sections.clear()
	warnings.clear()
	var bends: Array[Dictionary] = []
	for value_bend in source.get("corners",[]):
		var bend: Dictionary = value_bend
		var start: float = maxf(0.0,float(bend.start))
		var end: float = minf(distance,float(bend.start)+float(bend.length))
		if end <= start: continue
		# Preserve source corner precedence when metadata disagrees. The visible
		# course warning reports the inconsistency; rendering must not silently
		# pick a different correction from the simulation.
		for straight_value in source.get("straights",[]):
			var straight: Dictionary = straight_value
			if maxf(float(straight.start),start)<minf(float(straight.end),end):
				warnings.append("Source corner %.0f–%.0f m overlaps a straight. Course boundaries need verification." % [start,end])
		bends.append({"start":start,"end":end,"length":end-start})
	bends.sort_custom(func(a:Dictionary,b:Dictionary)->bool: return float(a.start)<float(b.start))
	if straight_only or bends.is_empty():
		straight_only = true
		straight_length = distance * WORLD_SCALE
		perimeter = straight_length
		sections.append({"start":0.0,"end":distance,"u0":0.0,"u1":straight_length,"corner":false})
	else:
		var corner_sum: float = 0.0
		var longest_straight: float = 0.0
		var previous_end: float = 0.0
		for bend in bends:
			corner_sum += float(bend.length)
			longest_straight = maxf(longest_straight,float(bend.start)-previous_end)
			previous_end = float(bend.end)
		longest_straight = maxf(longest_straight,distance-previous_end+60.0)
		# Average radius and symmetric straights are an explicit reconstruction.
		# Each source corner still begins/ends at its exact simulation distance.
		radius = corner_sum / float(bends.size()) / (PI * 0.5) * WORLD_SCALE
		straight_length = maxf(120.0,longest_straight) * WORLD_SCALE
		perimeter = TAU * radius + 2.0 * straight_length
		var previous_u: float = 0.0
		previous_end = 0.0
		for index in range(bends.size()):
			var bend: Dictionary = bends[index]
			var ordinal: int = index - bends.size() + 4
			var u0: float = _corner_start(ordinal)
			var u1: float = u0 + PI * 0.5 * radius
			if index == 0: previous_u = u0 - float(bend.start) * WORLD_SCALE
			if float(bend.start) > previous_end:
				sections.append({"start":previous_end,"end":float(bend.start),"u0":previous_u,"u1":u0,"corner":false})
			sections.append({"start":float(bend.start),"end":float(bend.end),"u0":u0,"u1":u1,"corner":true})
			previous_end = float(bend.end)
			previous_u = u1
		if previous_end < distance:
			sections.append({"start":previous_end,"end":distance,"u0":previous_u,"u1":previous_u+(distance-previous_end)*WORLD_SCALE,"corner":false})
	for section in sections:
		if bool(section.corner): continue
		var a: Vector3 = ring_point(float(section.u0))
		var b: Vector3 = ring_point(float(section.u1))
		var section_length: float = (float(section.end)-float(section.start))*WORLD_SCALE
		# Starts partway around the far bend use a straight chute aligned to the
		# first bend's tangent. Do not accidentally draw that start as a curve.
		if float(section.start)==0.0:
			var tangent: Vector3 = ring_tangent(float(section.u1))
			a=b-tangent*section_length
		elif float(section.end)==distance:
			var tangent: Vector3 = ring_tangent(float(section.u0))
			b=a+tangent*section_length
		if a.distance_to(b)<0.01 and section_length>0.01:
			warnings.append("Source contains a gap between adjacent bend sections at %.0f m; its shape is unverified."%float(section.start))
		section["a"]=a
		section["b"]=b
		section["chute"]=a.distance_to(ring_point(float(section.u0)))>0.01 or b.distance_to(ring_point(float(section.u1)))>0.01
	_build_height_profile()
	var first: Vector3 = point(0.0,0.0)
	bounds = AABB(first,Vector3.ZERO)
	for index in range(201):
		for lateral in [0.0,track_width]:
			bounds = bounds.expand(point(distance*float(index)/200.0,lateral))
			if not straight_only: bounds=bounds.expand(surface_point(perimeter*float(index)/200.0,lateral))


func _corner_start(ordinal: int) -> float:
	var lap: int = int(floor(float(ordinal)/4.0))
	var quadrant: int = posmod(ordinal,4)
	return float(lap)*perimeter + float(quadrant)*PI*0.5*radius + (straight_length if quadrant >= 2 else 0.0)


func section_at(meters: float) -> Dictionary:
	for section in sections:
		if meters >= float(section.start) and meters < float(section.end): return section
	return sections[0] if meters < 0.0 else sections.back()


func route_coordinate(meters: float) -> float:
	var section: Dictionary = section_at(meters)
	return lerpf(float(section.u0),float(section.u1),(meters-float(section.start))/maxf(0.001,float(section.end)-float(section.start)))


func elevation(meters: float) -> float:
	var result: float = 0.0
	for slope_value in source.get("slopes",[]):
		var slope: Dictionary = slope_value
		# The source's slope is grade * 1,000,000 (15000 = 1.5%).
		result += clampf(meters-float(slope.start),0.0,float(slope.length))*float(slope.slope)/1000000.0
	return result*WORLD_SCALE


func point(meters: float, lateral: float = 0.0) -> Vector3:
	var section: Dictionary = section_at(meters)
	var at: Vector3
	if bool(section.corner):
		at=ring_point(route_coordinate(meters),lateral)
	else:
		var a: Vector3=section.a
		var b: Vector3=section.b
		var tangent: Vector3=(b-a).normalized()
		var outward: Vector3=tangent.cross(Vector3.UP)*(-1.0 if clockwise else 1.0)
		at=a.lerp(b,(meters-float(section.start))/maxf(0.001,float(section.end)-float(section.start)))+outward*lateral
	if straight_only: at.y=elevation(meters)
	elif bool(section.get("chute",false)):
		# Align a separate start chute to the course at its join while retaining
		# the chute's source grade. No step is introduced at the first bend.
		at.y=elevation(meters)+profile_height(float(section.u1))-elevation(float(section.end))
	else: at.y=profile_height(route_coordinate(meters))
	return at


func _source_distance_for_coordinate(u: float) -> float:
	var result: float = NAN
	for section in sections:
		if bool(section.get("chute",false)): continue
		var u0: float=float(section.u0)
		var u1: float=float(section.u1)
		if u1-u0<0.001: continue
		var candidate: float=u+ceil((u0-u)/perimeter)*perimeter
		if candidate>=u0-0.00001 and candidate<=u1+0.00001:
			result=lerpf(float(section.start),float(section.end),(candidate-u0)/(u1-u0))
	return result


func _build_height_profile() -> void:
	_height_profile.clear()
	if straight_only: return
	# Grade records are race-relative and not perfectly periodic. Resolve each
	# physical position to its final traversal and interpolate one CLOSED display
	# profile. Road, rail and runners all use it; duplicate lap surfaces cannot
	# bury feet. Source elevation() remains untouched for audit/solver comparison.
	for index in range(HEIGHT_SAMPLES):
		var meters: float=_source_distance_for_coordinate(float(index)/float(HEIGHT_SAMPLES)*perimeter)
		_height_profile.append(NAN if is_nan(meters) else elevation(meters))
	for index in range(HEIGHT_SAMPLES):
		if not is_nan(_height_profile[index]): continue
		var before: int=1
		var after: int=1
		while before<HEIGHT_SAMPLES and is_nan(_height_profile[posmod(index-before,HEIGHT_SAMPLES)]): before+=1
		while after<HEIGHT_SAMPLES and is_nan(_height_profile[posmod(index+after,HEIGHT_SAMPLES)]): after+=1
		_height_profile[index]=lerpf(_height_profile[posmod(index-before,HEIGHT_SAMPLES)],_height_profile[posmod(index+after,HEIGHT_SAMPLES)],float(before)/float(before+after)) if before<HEIGHT_SAMPLES else 0.0


func profile_height(u: float) -> float:
	if _height_profile.is_empty(): return 0.0
	var value: float=fposmod(u,perimeter)/perimeter*float(HEIGHT_SAMPLES)
	var index: int=int(floor(value))
	return lerpf(_height_profile[index],_height_profile[(index+1)%HEIGHT_SAMPLES],value-float(index))


func surface_point(u: float,lateral: float=0.0) -> Vector3:
	var at: Vector3=ring_point(u,lateral)
	at.y=profile_height(u)
	return at


func ring_tangent(coordinate: float) -> Vector3:
	if straight_only: return Vector3.RIGHT
	var u: float=fposmod(coordinate,perimeter)
	var tangent: Vector3
	if u<PI*radius:
		var angle: float=PI*0.5-u/radius
		tangent=Vector3(sin(angle),0.0,-cos(angle))
	elif u<PI*radius+straight_length: tangent=Vector3.LEFT
	elif u<TAU*radius+straight_length:
		var angle: float=-PI*0.5-(u-PI*radius-straight_length)/radius
		tangent=Vector3(sin(angle),0.0,-cos(angle))
	else: tangent=Vector3.RIGHT
	if clockwise: tangent.x=-tangent.x
	return tangent


func render_routes(step: float=8.0) -> Array[Dictionary]:
	if straight_only: return [{"kind":"race","samples":sample_distances(step)}]
	var ring_samples: PackedFloat32Array=[]
	var count: int=maxi(HEIGHT_SAMPLES if step<=8.0 else 128,int(ceil(perimeter/(step*WORLD_SCALE))))
	for index in range(count+1): ring_samples.append(float(index)/float(count)*perimeter)
	var routes: Array[Dictionary]=[{"kind":"ring","samples":ring_samples}]
	for section in sections:
		if not bool(section.get("chute",false)): continue
		var chute: PackedFloat32Array=[]
		var start: float=float(section.start)-20.0
		var end: float=float(section.end)
		var samples: int=maxi(2,int(ceil((end-start)/step)))
		for index in range(samples+1): chute.append(lerpf(start,end,float(index)/float(samples)))
		routes.append({"kind":"race","samples":chute})
	return routes


func ring_point(coordinate: float, lateral: float = 0.0) -> Vector3:
	if straight_only: return Vector3(coordinate-straight_length*0.5,0.0,lateral)
	var u: float = fposmod(coordinate,perimeter)
	var half: float = straight_length*0.5
	var expanded_radius: float = radius+lateral
	var at: Vector3
	if u < PI*radius:
		var angle: float = PI*0.5-u/radius
		at = Vector3(half+cos(angle)*expanded_radius,0.0,sin(angle)*expanded_radius)
	elif u < PI*radius+straight_length:
		at = Vector3(half-(u-PI*radius),0.0,-expanded_radius)
	elif u < TAU*radius+straight_length:
		var angle: float = -PI*0.5-(u-PI*radius-straight_length)/radius
		at = Vector3(-half+cos(angle)*expanded_radius,0.0,sin(angle)*expanded_radius)
	else:
		at = Vector3(-half+(u-TAU*radius-straight_length),0.0,expanded_radius)
	# Increasing coordinates turn LEFT. Mirroring X produces right turns.
	if clockwise: at.x = -at.x
	return at


func sample_distances(step: float = 8.0, runout: float = 70.0) -> PackedFloat32Array:
	var values: Array[float] = [-20.0]
	for section in sections:
		values.append(float(section.start))
		var count: int = maxi(1,int(ceil((float(section.end)-float(section.start))/step)))
		for index in range(1,count+1): values.append(lerpf(float(section.start),float(section.end),float(index)/float(count)))
	for slope_value in source.get("slopes",[]):
		var slope: Dictionary = slope_value
		values.append(clampf(float(slope.start),0.0,distance))
		values.append(clampf(float(slope.start)+float(slope.length),0.0,distance))
	values.append(distance+runout)
	values.sort()
	var result: PackedFloat32Array = []
	for value in values:
		if result.is_empty() or value > result[-1]+0.001: result.append(value)
	return result
