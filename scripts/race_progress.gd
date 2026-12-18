extends ProgressBar
## Distance sections shared by both regional profiles. Progress follows the leader.

const PHASE_NAMES = ["EARLY RACE", "MID RACE", "LATE RACE"]
const SHORT_NAMES = ["EARLY", "MID", "LATE"]
const BOUNDS = [0.0, 1.0 / 6.0, 2.0 / 3.0, 1.0]
const ACCENT = Color("c9ef76")
const PAPER = Color("f1f5e9")
const MUTED = Color("82969b")
var course_distance: float = 2400.0
var leader_distance: float = 0.0
var race_active: bool = false

func _init() -> void:
	custom_minimum_size = Vector2(210,32)
	show_percentage = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_theme_stylebox_override("background",StyleBoxEmpty.new())
	add_theme_stylebox_override("fill",StyleBoxEmpty.new())
	value_changed.connect(func(_value: float): queue_redraw())

func set_race_progress(meters: float,total: float,started: bool) -> void:
	var changed_course: bool = not is_equal_approx(course_distance,total) or tooltip_text.is_empty()
	course_distance = maxf(total,1.0)
	leader_distance = clampf(meters,0.0,course_distance)
	race_active = started
	value = leader_distance / course_distance * 100.0
	if changed_course:
		tooltip_text = "Early race: 0–%s m\nMid race: %s–%s m\nLate race: %s–%s m\nProgress follows the race leader." % [
			_meters(course_distance/6.0),_meters(course_distance/6.0),_meters(course_distance*2.0/3.0),
			_meters(course_distance*2.0/3.0),_meters(course_distance)]
	queue_redraw()

func current_phase_index() -> int:
	if leader_distance >= course_distance*2.0/3.0: return 2
	if leader_distance >= course_distance/6.0: return 1
	return 0

func current_phase_name() -> String:
	return PHASE_NAMES[current_phase_index()]

func _meters(meters: float) -> String:
	return str(int(meters)) if is_equal_approx(meters,roundf(meters)) else "%.1f" % meters

func _draw() -> void:
	var font: Font = get_theme_font("font")
	var font_size: int = 11
	var track_y: float = 20.0
	var track_height: float = 8.0
	var filled: float = clampf(value/100.0,0.0,1.0)*size.x
	for index in range(3):
		var left: float = BOUNDS[index]*size.x
		var right: float = BOUNDS[index+1]*size.x
		var color: Color = [Color("36535b"),Color("2d454f"),Color("365348")][index]
		draw_rect(Rect2(left,track_y,right-left,track_height),color)
		if filled>left: draw_rect(Rect2(left,track_y,minf(filled,right)-left,track_height),ACCENT)
		var label_color: Color = ACCENT if race_active and index==current_phase_index() else MUTED
		var label_width: float = font.get_string_size(SHORT_NAMES[index],HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
		draw_string(font,Vector2((left+right-label_width)/2.0,13.0),SHORT_NAMES[index],HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,label_color)
	for boundary in [1.0/6.0,2.0/3.0]:
		draw_rect(Rect2(roundf(boundary*size.x)-1.0,track_y-3.0,2.0,track_height+6.0),PAPER)
	if race_active:
		var cursor_x: float = clampf(filled,1.0,size.x-1.0)
		draw_line(Vector2(cursor_x,track_y-1.0),Vector2(cursor_x,track_y+track_height+1.0),PAPER,2.0)
