@tool
@abstract
extends Node
class_name CommandRunnerBase

## Slightly more verbose messages.
@export var verbose_mode := false

@export var completion_debug := false

var _cmd_inputs := []
var _cmd_input_names: PackedStringArray = []
var _base_cmd_input_names: PackedStringArray = []

@export
var _dynamic_cmd_items := {}
var _auto_class_loads := []
var _created_vars := []

var _base_instance_node: Node = null
var _base_instance_override: Object = null

var _custom_commands: CommandRunnerCustomCommands = null

var _last_result: Variant = null

#func _get_property_list() -> Array[Dictionary]:
#	var properties: Array[Dictionary] = []
#	for dyn_var in get_all_vars():
#		properties.push_back({
#			"name": dyn_var,
#			"type": typeof(get_var_value(dyn_var)),
#		})
#	return properties
#
#func _get(property: StringName) -> Variant:
#	if has_var(property):
#		return get_var_value(property)
#	return null
#
#func _set(property: StringName, value: Variant) -> bool:
#	if has_var(property):
#		add_var(property, value)
#		return true
#	return false

@abstract
func output(output_text: String, is_escaped: bool = false) -> void

@abstract
func outputerr(output_text: String) -> void

@abstract
func _update_inputs() -> void

func _update_var_inputs() -> void:
	for singleton: String in Engine.get_singleton_list():
		_cmd_input_names.push_back(singleton)
		_cmd_inputs.push_back(Engine.get_singleton(singleton))

	for dynamic_cmd_item_name: Variant in _dynamic_cmd_items:
		if not dynamic_cmd_item_name is String:
			outputerr("invalid dynamic cmd item %s" % dynamic_cmd_item_name)
			continue
		var cmd_name := dynamic_cmd_item_name as String
		_cmd_input_names.push_back(cmd_name)
		_cmd_inputs.push_back(_dynamic_cmd_items[cmd_name])

func get_base_instance() -> Object:
	if _base_instance_override == null:
		return _base_instance_node
	return _base_instance_override


func get_all_vars() -> Dictionary:
	return _dynamic_cmd_items

func has_var(var_name: String) -> bool:
	return _dynamic_cmd_items.has(var_name)

func get_var_value(var_name: String) -> Variant:
	return _dynamic_cmd_items[var_name]

## Add a new variable to access in Expressions.
## Use created=true to have the memory freed later when exiting. 
func add_var(var_name: String, value: Variant, created := false) -> bool:
	if _base_cmd_input_names.has(var_name):
		outputerr("Invalid name `%s` overrides existing" % var_name)
		return false
	if created:
		_created_vars.push_back(var_name)
	_dynamic_cmd_items[var_name] = value
	_update_inputs()
	return true

func remove_var(var_name: String) -> bool:
	if not _dynamic_cmd_items.has(var_name):
		outputerr("Cannot erase var `%s`, does not exist" % var_name)
		return false
	if var_name in _created_vars:
		var obj := _dynamic_cmd_items[var_name] as Object
		if obj and obj is not RefCounted and (obj is not Node or (obj as Node).is_inside_tree()):
			obj.free()
	_dynamic_cmd_items.erase(var_name)
	_auto_class_loads.erase(var_name)
	_created_vars.erase(var_name)
	_update_inputs()
	return true

func remove_all_vars() -> bool:
	for var_name: String in _dynamic_cmd_items:
		if var_name in _created_vars:
			var obj := _dynamic_cmd_items[var_name] as Object
			if obj and obj is not RefCounted and (obj is not Node or (obj as Node).is_inside_tree()):
				obj.free()
	_dynamic_cmd_items.clear()
	_auto_class_loads.clear()
	_created_vars.clear()
	_update_inputs()
	return true

## Automatically create new classes from the given command.
func _auto_add_class(cmd_msg: String) -> bool:
	# This is so static methods can be called without needing to manually create a class.
	# Do not use ClassDB class list, it crashes.
	# Instead check each word from the command to see if it is a class.
	var cname := ""
	var potential_classes := []
	var in_word := false
	for i in cmd_msg.length():
		var c := cmd_msg[i]
		if is_symbol(c):
			in_word = false
			continue
		if not in_word:
			if i > 0 and not is_symbol(cmd_msg[i - 1]):
				continue
			in_word = true
			potential_classes.push_back("")
		potential_classes[-1] += c

	#print("found potentials: ", potential_classes)
	for cl: String in potential_classes:
		if not cl.is_empty() and ClassDB.class_exists(cl) and ClassDB.can_instantiate(cl):
			cname = cl
			break
	if cname.is_empty():
		return false
	if _auto_class_loads.has(cname) or has_var(cname):
		return false

	#print("found new ", cname)
	var new_instance: Object = ClassDB.instantiate(cname)
	if new_instance == null:
		printerr("Command Runner failed to create new instance of `%s`" % cname)

	# todo remove later if not needed somehow?
	_auto_class_loads.push_back(cname)
	add_var(cname, new_instance, true)

	return true

static func is_symbol(p_char: String) -> bool:
	return p_char != '_' && ((p_char >= '!' && p_char <= '/') || (p_char >= ':' && p_char <= '@') || (p_char >= '[' && p_char <= '`') || (p_char >= '{' && p_char <= '~') || p_char == '\t' || p_char == ' ')

func _run_expression(cmd_text: String) -> bool:
	#if not _base_instance_node:
		# Not needed, no selection is fine
		#outputerr("No node selected. cmd: `%s`" % [cmd_text])
		#return false
	var expr := Expression.new()
	var err := expr.parse(cmd_text, _cmd_input_names)
	if err != OK:
		outputerr("Parse error. cmd: `%s` error:%s %s" % [cmd_text, err, expr.get_error_text()])
		return false

	var base_instance := get_base_instance()
	if verbose_mode:
		output("Running cmd: `%s` on `%s`" % [cmd_text, CmdRunnerUtil.nice_print_obj(base_instance)])
	var result: Variant = expr.execute(_cmd_inputs, base_instance, true, false)
	if expr.has_execute_failed():
		outputerr("Exec failed: %s" % expr.get_error_text())
		return false

	if verbose_mode:
		output("cmd Result: `%s`" % [result])
	else:
		output("cmd %s `%s` = `%s`" % [CmdRunnerUtil.nice_print_obj(base_instance, false), cmd_text, result])
	_last_result = result
	return true

#func get_matching_cmd(func_name: String, remote_only: bool) -> Dictionary

## get all commands
##[br] same as [method Object.get_method_list]() mostly
##[br] - name is the name of the method, as a String;
##[br] - args is an Array of dictionaries representing the arguments;
##[br] - default_args is the default arguments as an Array of variants;
##[br] - flags is a combination of [constant Object.MethodFlags];
##[br] - id is the method's internal identifier int;
##[br] - return is the returned value, as a Dictionary;
##[br] - cmd_name the actual cmd name
##[br] Note: The dictionaries of args and return are formatted identically to the results of [method Object.get_property_list](), although not all entries are used.
func get_all_cmds(remote_only: bool) -> Array[Dictionary]:
	var cmds: Array[Dictionary] = []
	for method in _custom_commands.get_method_list():
		var mname: String = method.name
		var min_length := 5 # cmd_ and a name
		if mname.length() < min_length or not mname.begins_with("cmd"):
			continue
		# print("found %s" % mname)
		var flag_index := 3
		var flag := mname[flag_index]
		var is_func_const := false
		var is_editor_only := false
		var is_remote_only := false
		while flag != "_":
			if flag == "c":
				is_func_const = true
			if flag == "e":
				is_editor_only = true
			if flag == "r":
				is_remote_only = true
			flag_index += 1
			if flag_index >= mname.length():
				flag_index = -1
				break
			flag = mname[flag_index]

		if flag_index < 0:
			continue
		if is_editor_only and remote_only:
			continue
		if is_remote_only and not remote_only:
			continue

		var prefix_width := -flag_index - 1
		
		method["cmd_name"] = mname.right(prefix_width)
		method["const"] = is_func_const
		cmds.push_back(method)
	return cmds

func get_completion_result_items(parsable_section: String, is_remote: bool) -> Array:
	var result_items := []
	var base_result: Variant = null
	
	# dont use desired type even if got it?
	# since can be on something nested
	# .. could make lower prioririty with location
	var desired_type : Variant.Type = TYPE_NIL
	#desired_type = TYPE_SIGNAL
	
	var completing_string := parsable_section.begins_with("\"") and parsable_section.count("\"") == 1
	var string_complete_prefix := parsable_section.lstrip("\"")
	if completing_string:
		parsable_section = "self"
	
	if completion_debug: print("getting results for `%s` desired type: %s" % [parsable_section, desired_type])
	if not parsable_section.is_empty():
		_update_inputs()
		var expr := Expression.new()
		var err := expr.parse(parsable_section, _cmd_input_names)
		if err != OK:
			if completion_debug: print("completion Parse error. cmd: `%s` error:%s %s" % [parsable_section, err, expr.get_error_text()])
			return result_items
		
		var base_instance := get_base_instance()
		# hopefully its actually const...
		base_result = expr.execute(_cmd_inputs, base_instance, false, true)
		if expr.has_execute_failed():
			if completion_debug: print("completion Exec failed: %s" % expr.get_error_text())
			return result_items
		if completion_debug: print("completion exec success `%s`" % base_result)
	
	const keywords: PackedStringArray = ["await", "remote"]

	if base_result == null:
		# all vars and cmds
		for keyword_name in keywords:
			result_items.push_back({
				"insert": keyword_name,
				"kind": CodeEdit.CodeCompletionKind.KIND_KEYWORD,
				"location": CodeEdit.CodeCompletionLocation.LOCATION_OTHER_USER_CODE,
			})
			
		var all_cmds := get_all_cmds(is_remote)
		for cmd_mi: Dictionary in all_cmds:
			result_items.push_back({
				"insert": cmd_mi["cmd_name"],
				"kind": CodeEdit.CodeCompletionKind.KIND_FUNCTION,
				"cmd": true,
				"location": CodeEdit.CodeCompletionLocation.LOCATION_OTHER_USER_CODE,
			})
		var all_vars := get_all_vars().keys()
		for inp_name in _cmd_input_names:
			var is_var := all_vars.has(inp_name)
			result_items.push_back({
				"insert": inp_name,
				"kind": CodeEdit.CodeCompletionKind.KIND_VARIABLE if is_var else CodeEdit.CodeCompletionKind.KIND_CLASS,
				"location": CodeEdit.CodeCompletionLocation.LOCATION_PARENT_MASK | 1,
			})
			
		pass
	elif base_result is Object:
		var base_obj := base_result as Object
		
		if desired_type == TYPE_NIL or desired_type == TYPE_SIGNAL:
			var signal_list := base_obj.get_signal_list()
			for sig: Dictionary in signal_list:
				result_items.push_back({
					"insert": sig["name"],
					"kind": CodeEdit.CodeCompletionKind.KIND_SIGNAL,
					"location": CodeEdit.CodeCompletionLocation.LOCATION_LOCAL,
				})
		if completing_string and desired_type == TYPE_NIL or desired_type == TYPE_STRING:
			# todo only when needed somehow
			result_items.append_array(get_plugin_name_completion_results())
		if completing_string:
			return result_items
		
		var props := base_obj.get_property_list()
		for prop: Dictionary in props:
			var prop_type := prop["type"] as Variant.Type
			if desired_type != TYPE_NIL and  desired_type != prop_type:
				continue
			# todo not correct?
			if not prop["usage"] & PROPERTY_USAGE_STORAGE:
				continue
			result_items.push_back({
				"insert": prop["name"],
				"kind": CodeEdit.CodeCompletionKind.KIND_MEMBER,
				"location": CodeEdit.CodeCompletionLocation.LOCATION_LOCAL,
			})
		var methods := base_obj.get_method_list()
		for method: Dictionary in methods:
			if desired_type != TYPE_NIL:
				var return_dict := method["return"] as Dictionary
				var prop_type := return_dict["type"] as Variant.Type
				if desired_type != prop_type:
					continue
			#todo check return type and prioritize?
			#if not method["usage"] & PROPERTY_USAGE_STORAGE:
			#	continue
			var arg_text := ""
			for marg: Dictionary in method.args:
				if not arg_text.is_empty():
					arg_text += ", "
				arg_text += marg.name
			var insert_text : String = method["name"] + "("
			if arg_text.is_empty():
				insert_text += ")"
			result_items.push_back({
				"insert": insert_text,
				"display_name": method["name"] + "(" + arg_text + ")",
				"kind": CodeEdit.CodeCompletionKind.KIND_FUNCTION,
				"location": CodeEdit.CodeCompletionLocation.LOCATION_LOCAL,
			})
		# todo constants like enums
		# todo auto show on type?
	#if base_result is String:
		# get_argument_options() is not exposed!
		#String().
	return result_items

func get_plugin_name_completion_results() -> Array:
	var result_items := []
	var plugin_dirs := DirAccess.get_directories_at("res://addons/")
	for dir_name in plugin_dirs:
		result_items.push_back({
			"insert": dir_name,
			"display_name":dir_name,
			"kind": CodeEdit.CodeCompletionKind.KIND_FILE_PATH,
			"location": CodeEdit.CodeCompletionLocation.LOCATION_LOCAL,
		})
	return result_items
