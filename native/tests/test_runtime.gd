extends SceneTree

var checks := 0
var failures: Array[String] = []

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		push_error(message)

func worker(runtime: UmaJsRuntime, expression: String) -> String:
	return runtime.evaluate(expression)

func worker_construct(expression: String) -> String:
	var runtime := UmaJsRuntime.new()
	if not runtime.initialize("globalThis.worker_value = 42"):
		return runtime.get_last_error()
	return runtime.evaluate(expression)

func _initialize() -> void:
	var runtime := UmaJsRuntime.new()
	check(runtime.evaluate("6 * 7") == "42", "Basic typed call")
	check(runtime.call("evaluate", "20 + 22") == "42", "Dynamic Variant call")
	check(runtime.initialize("globalThis.initialized = 42; ({toString() { throw new Error('unexpected conversion'); }})"), "Initialization ignores the script's unused completion value")
	check(runtime.get_last_error().is_empty(), "Unused completion value cannot create an initialization error")
	check(runtime.evaluate("initialized") == "42", "Initialization preserves declared state")
	check(runtime.initialize("globalThis.factor = 7; function times(n) { return n * factor; }"), "Source initialization")
	check(runtime.evaluate("JSON.stringify({value: times(6), name: '東京'})") == '{"value":42,"name":"東京"}', "JSON and UTF-8")
	check(runtime.get_last_error().is_empty(), "Successful evaluation clears errors")
	check(runtime.evaluate("JSON.stringify('a\\0b')") == '"a\\u0000b"', "JSON escapes embedded NUL safely")
	check(runtime.evaluate("throw new Error('test-error')") == "", "Exception has empty result")
	check(runtime.get_last_error().contains("test-error"), "Exception error details")
	check(runtime.evaluate("2+2") == "4", "Runtime usable after exception")
	check(runtime.get_last_error().is_empty(), "Error cleared after recovery")
	check(not runtime.initialize("function ("), "Invalid source fails initialization")
	check(runtime.get_last_error().contains("SyntaxError"), "Syntax error detail")
	runtime.reset()
	check(runtime.evaluate("typeof factor") == "undefined", "Reset clears state")
	check(runtime.initialize("globalThis.factor = 9"), "Reinitialization")
	var second := UmaJsRuntime.new()
	check(second.evaluate("typeof factor") == "undefined", "Instances have independent globals")
	runtime.set_timeout_seconds(0.02)
	check(runtime.evaluate("while(true) {}") == "", "Timeout returns failure")
	check(runtime.get_last_error().contains("timed out"), "Timeout reported")
	check(runtime.evaluate("3+3") == "6", "Recovery after interruption")
	runtime.set_timeout_seconds(60)
	check(runtime.evaluate("Promise.resolve(1)") == "", "Asynchronous result is rejected")
	check(runtime.get_last_error().contains("synchronous"), "Promise diagnostic")
	var thread := Thread.new()
	check(thread.start(worker.bind(runtime, "factor * 10")) == OK, "Worker starts")
	check(thread.wait_to_finish() == "90", "Context moves to worker thread serially")
	check(runtime.evaluate("factor + 1") == "10", "Context returns to main thread")
	var threads: Array[Thread] = []
	for i in range(4):
		var own := UmaJsRuntime.new()
		var task := Thread.new()
		check(task.start(worker.bind(own, "Array.from({length:1000},(_,i)=>i).reduce((a,b)=>a+b,0)")) == OK, "Independent worker starts")
		threads.append(task)
	for task in threads:
		check(task.wait_to_finish() == "499500", "Independent worker calculation")
	threads.clear()
	for i in range(4):
		var task := Thread.new()
		check(task.start(worker_construct.bind("worker_value")) == OK, "Worker-owned runtime starts")
		threads.append(task)
	for task in threads:
		check(task.wait_to_finish() == "42", "Worker constructs, initializes and destroys its own runtime")
	print(("PASS: " if failures.is_empty() else "FAIL: ") + str(checks) + " native runtime checks; " + str(failures.size()) + " failures")
	quit(0 if failures.is_empty() else 1)
