@tool
extends RefCounted

## Contains custom commands for Command Runner.
## All functions that start with `cmd_` can be run by typing the rest of the function name. No parenthesis.
## [br] These may take parameters, comma separated.
## [br] After `cmd` are flags on that command. Commands with `c` are constant and can be executed before submitting, to preview the results quickly.
## [br] `e` is only for editor commands, and cannot be used on the remote game. `r` is only for the remote game and cannot be used in editor.
## [br] They return a bool for success, but it is never actually used.
## [br] Documentation comments above the funciton are parsed to show in the `help` command.

class_name CommandRunnerCustomCommands

var cmd_runner: CommandRunnerBase

var cmd_runner_editor: CommandRunner

## test
# func cmd_test():
# 	print("test method")

# func cmdc_testc():
# 	print("testc method")

const BUILTIN_TYPES: Array = ["NIL", "bool", "int", "float", "String", "Vector2", "Vector2I", "Rect2", "Rect2I", "Vector3", "Vector3I", "Transform2D", "Vector4", "Vector4I", "Plane", "Quaternion", "Aabb", "Basis", "Transform3D", "Projection", "Color", "StringName", "NodePath", "Rid", "Object", "Callable", "Signal", "Dictionary", "Array", "PackedByteArray", "PackedInt32Array", "PackedInt64Array", "PackedFloat32Array", "PackedFloat64Array", "PackedStringArray", "PackedVector2Array", "PackedVector3Array", "PackedColorArray", "PackedVector4Array", "MAX", ]


## Output list of commands and variables.
func cmdc_help() -> bool:
	var is_in_editor := cmd_runner_editor != null
	var cmds := []
	var cmd_mis := cmd_runner.get_all_cmds(not is_in_editor)
	for method in cmd_mis:
		var cmd_name: String = method.cmd_name
		
		#(method.args as Array).reduce(func(acc, val): return val.name)
		var names := (method.args as Array).map(func(val: Variant) -> String:
			var type := ""
			if val.type != 0:
				type = ":%s" % BUILTIN_TYPES[val.type]
			return val.name + type
		)
		if not names.is_empty():
			cmd_name += "(" + ",".join(names) + ")"
		
		var mname: String = method.name
		# Get descriptions by parsing the file for doc comments
		var source := (get_script() as Script).source_code
		var method_at := source.find(mname)
		if method_at >= 0:
			var doc_start_at := method_at - 7 # `\nfunc ` -1
			while doc_start_at >= 0:
				var prev_line := source.rfind("\n", doc_start_at)
				#if mname.ends_with("test"): print("'"+source.substr(prev_line+1, doc_start_at-prev_line)+"'")
				if prev_line >= 0 and source.substr(prev_line + 1, doc_start_at - prev_line).strip_edges().begins_with("##"):
					doc_start_at = prev_line - 1
				else:
					break
			if doc_start_at != method_at - 7:
				var docs := source.substr(doc_start_at, method_at - doc_start_at - 6).replace("\n", " ").remove_chars("#").strip_edges()
				cmd_name += " [color=cyan][i]%s[/i][/color]" % docs

		cmds.push_back(cmd_name)

	cmd_runner.output("help\ncmds:\n%s\nvars: %s" % ["\n".join(cmds), cmd_runner.get_all_vars()], true)
	return true

## Print all Expression input vars.
func cmdc_cmdinputs() -> bool:
	cmd_runner.output("inputs: %s\nvars: %s" % [cmd_runner._cmd_input_names, cmd_runner.get_all_vars()], true)
	return true

## Toggle verbose output mode
func cmd_q() -> bool:
	cmd_runner.verbose_mode = not cmd_runner.verbose_mode
	cmd_runner.output("verbose mode %s" % cmd_runner.verbose_mode, true)
	return true

## Toggle toast output
func cmde_toast() -> bool:
	cmd_runner_editor.toast_output = not cmd_runner_editor.toast_output
	cmd_runner_editor.output("cmd_runner_editor.toast_output %s" % cmd_runner_editor.toast_output, true)
	return true

## Clear history log
func cmde_cls() -> bool:
	cmd_runner_editor.clear_history_container()
	return true

## Clear history
func cmde_clear() -> bool:
	# Defer to not add this command to the history
	cmd_runner_editor.clear_history.call_deferred()
	return true

## Reload the command history from the file
func cmde_load_cmd_history() -> bool:
	cmd_runner_editor._load_hist()
	return true

# todo find a way to open remotely?
## Open Editor Help documentation for the class of the given object.
func cmde_docs(target: Object = null) -> bool:
	if target == null:
		cmd_runner.outputerr("No target to open docs!")
		return false
	EditorInterface.get_script_editor().goto_help("class_name:%s" % target.get_class())
	return true

## Create a new instance of a class.
func cmd_new(var_name: String, opt_class_name := "") -> bool:
	var new_class_name := var_name
	if opt_class_name != "":
		new_class_name = opt_class_name

	var new_class: Variant = null
	# todo this can error sometimes? (may be fixed in 4.8)
	if ClassDB.can_instantiate(new_class_name):
		# make var
		new_class = ClassDB.instantiate(new_class_name)

	if new_class == null:
		# Create from global script class
		var gcl := ProjectSettings.get_global_class_list()
		for gc in gcl:
			if gc["class"] == new_class_name:
				if gc["is_abstract"]:
					cmd_runner.outputerr("Cannot make class %s, abstract" % new_class_name)
					return false
				var path := gc["path"] as String
				if path.contains("::") or path.is_empty():
					# builtin
					cmd_runner.outputerr("Cannot make class %s, built-in '%s'" % [new_class_name, path])
					return false
				var scr := load(path) as GDScript
				if not scr:
					cmd_runner.outputerr("Cannot make class %s, failed to load '%s'" % [new_class_name, path])
					return false
				if not scr.can_instantiate():
					cmd_runner.outputerr("Cannot make class %s, cannot instantiate '%s'" % [new_class_name, path])
					return false
				new_class = scr.new()


	if new_class == null:
		cmd_runner.outputerr("Cannot make class %s, not found" % new_class_name)
		return false

	var worked := cmd_runner.add_var(var_name, new_class, true)
	if not worked:
		return false

	cmd_runner.output("Made new class %s %s" % [var_name, new_class_name])
	return true

## Create a new variable for later use `var name,value`
func cmd_var(var_name: String, value: Variant = null) -> bool:
	var prefix_action := "Updated" if cmd_runner.has_var(var_name) else "Saved"
	if cmd_runner.add_var(var_name, value):
		cmd_runner.output("%s var `%s` to value `%s`" % [prefix_action, var_name, value], true)
	return true

## Remove a variable. Use `allvars` to erase all.
func cmd_erase(var_name: String) -> bool:
	if var_name == "allvars":
		# erase all
		cmd_runner.remove_all_vars()
		cmd_runner.output("Erased allvars")
		return true
	var prev_dyn_value: Variant = cmd_runner.get_var_value(var_name)
	cmd_runner.remove_var(var_name)
	cmd_runner.output("Erased var `%s`, previously %s" % [var_name, prev_dyn_value])
	return true

## Override the base instance for future commands.
func cmd_base_instance(obj: Object) -> bool:
	cmd_runner._base_instance_override = obj
	cmd_runner.output("Base instance overridden to %s" % obj.to_string())
	return true

class SignalTracker extends RefCounted:
	var vname := ""
	var name := "unknown signal"
	var obj_name := "unknown obj"
	
	func report(...args: Array) -> void:
		var s := "%s: Signal `%s` emitted on `%s` with args `%s`" % [vname, name, obj_name, args]
		#if cmd_runner != null:
			## should this use output func? it can happen any time
			#cmd_runner.cmd_runner.output(s)
		#else:
			#print(s)
		print(s)

func _get_obj_name(target_obj: Object) -> String:
	if not target_obj:
		return "null"

	var targ_name := ""
	if target_obj is Node:
		var targ_node := target_obj as Node
		targ_name = targ_node.name
	elif target_obj is Resource:
		var targ_res := target_obj as Resource
		targ_name = "%s-%s" % [targ_res.get_class(), targ_res.get_rid()]
	else:
		#targ_name = "%s-r%s" % [target_obj.get_class(), randi() % 10000]
		targ_name = "%s-%s" % [target_obj.get_class(), str(target_obj)]

	return targ_name

## Track a signal by name on an object. Prints a message when the signal fires.
func cmd_track_name(signame: String, target_obj: Object = null) -> bool:
	if target_obj == null:
		target_obj = cmd_runner.get_base_instance()

	var targ_name := _get_obj_name(target_obj)
	if target_obj == null:
		cmd_runner.outputerr("Cannot track signal `%s` on object `%s`: null" % [signame, targ_name])
		return true
	if not target_obj.has_signal(signame):
		cmd_runner.outputerr("Cannot track signal `%s` on object `%s`: signal not found" % [signame, targ_name])
		return true

	# get the selected signal from the Signal dock somehow?
	#var siglist := target_obj.get_signal_list()
	#for sig in siglist:
		#if sig["name"] != signame:
			#return
		#for arg in sig["args"]:

	var vname := "track_%s_%s" % [signame, targ_name]
	var sig_tracker := SignalTracker.new()
	sig_tracker.vname = vname
	sig_tracker.name = signame
	sig_tracker.obj_name = targ_name
	target_obj.connect(signame, sig_tracker.report)

	if cmd_runner.add_var(vname, sig_tracker):
		cmd_runner.output("Tracking signal `%s` on `%s`" % [vname, targ_name])
	return true

## Track a signal. Prints a message when the signal fires.
func cmd_track(sig: Signal) -> bool:
	if sig.is_null():
		cmd_runner.outputerr("Cannot track null signal")
		return false
	
	var signame := sig.get_name()
	var targ := sig.get_object()
	var targ_name := targ.get_class()

	var vname := "track_%s_%s" % [signame, targ_name]
	var sig_tracker := SignalTracker.new()
	sig_tracker.vname = vname
	sig_tracker.name = signame
	sig_tracker.obj_name = targ_name
	sig.connect(sig_tracker.report)

	if cmd_runner.add_var(vname, sig_tracker):
		cmd_runner.output("Tracking signal `%s` on `%s`" % [vname, targ_name])
	return true

## Stop tracking a signal on an object, or stop tracking all.
func cmd_trackclear(signame: String = "", target_obj: Object = null) -> bool:
	if signame != "":
		if target_obj == null:
			target_obj = cmd_runner.get_base_instance()

		var targ_name := _get_obj_name(target_obj)
		if target_obj == null or not target_obj.has_signal(signame):
			cmd_runner.outputerr("Cannot trackclear signal `%s` on object `%s`: not found" % [signame, targ_name])
			return true

		var vname := "track_%s_%s" % [signame, targ_name]
		if not cmd_runner.has_var(vname):
			cmd_runner.outputerr("Cannot trackclear signal `%s`: not found" % [vname])
			return true
		cmd_runner.remove_var(vname)
		cmd_runner.output("Removed signal tracking for signal `%s`" % signame)
		return true

	var all_vars := cmd_runner.get_all_vars()
	for dci_name: String in all_vars:
		var val: Variant = all_vars[dci_name]
		if val is SignalTracker:
			cmd_runner.remove_var(dci_name)
	cmd_runner.output("Cleared all signal tracking")
	return true

## Use EditorDebugger to focus on a node
func cmde_focus_on(target: Node = null) -> bool:
	if target == null or cmd_runner_editor.editor_debugger == null:
		cmd_runner_editor.output("No target or no EditorDebugger")
		return false
	if cmd_runner_editor.editor_debugger.has_method("_focus_in_tree"):
		# old version
		@warning_ignore("unsafe_method_access")
		cmd_runner_editor.editor_debugger._focus_in_tree(target)
		@warning_ignore("unsafe_property_access", "unsafe_method_access")
	elif "_tree_view" in cmd_runner_editor.editor_debugger and cmd_runner_editor.editor_debugger._tree_view.has_method("focus_in_tree"):
		@warning_ignore("unsafe_property_access", "unsafe_method_access")
		cmd_runner_editor.editor_debugger._tree_view.focus_in_tree(target)
	else:
		cmd_runner_editor.outputerr("Cannot focus on target, EditorDebugger API changed")
	return true

## Open in main inspector
func cmde_inspectmain(target: Object = null) -> bool:
	EditorInterface.inspect_object(target, "", true)
	return true

func _deserialize(target: Object) -> Array:
	# scene\debugger\scene_debugger_object.cpp
	var props := []
	var pl := target.get_property_list()
	#props.resize(pl.size())
	for p: Dictionary in pl:
		var prop := []
		var pname: String = p["name"]
		prop.push_back(pname);
		prop.push_back(p["type"]);
		prop.push_back(p["hint"]);
		prop.push_back(p["hint_string"]);
		prop.push_back(p["usage"]);
		prop.push_back(p.get(pname, null));
		props.push_back(prop)

	var arr := [
		target.get_instance_id(),
		target.get_class(),
		props
	]
	return arr

## Open in main inspector
func cmdr_inspectmain(target: Object = null) -> bool:
	if target == null:
		# use remote_nothing_selected?
		cmd_runner.outputerr("No target Object to inspect!")
		return false
	#print("inspecting ", CmdRunnerUtil.nice_print_obj(target))
	#EditorInterface.inspect_object(target)
	# cmd_runner.send_message("")
	#var inspect_msg := "scene:inspect_objects"
	var inspect_msg := "remote_objects_selected"
	var data := [
		# remote object ids
		_deserialize(target),
		# update selection?
		#true
	]
	#print("`%s` %s" % [inspect_msg, data])
		
	EngineDebugger.send_message(inspect_msg, data)
	return true

## Open a new floating inspector
func cmde_inspect(target: Object = null) -> bool:
	#if last_result !=null and last_result is Object:
		#target = last_result
	#if target == null:
		#_run_expression("self")
		#if last_result is Object:
			#target = last_result
	if target == null:
		cmd_runner.outputerr("No target Object to inspect!")
		return false
	cmd_runner.output("Inspecting %s" % target)
	_open_in_new_inspector(target)
	return true

func _open_in_new_inspector(obj: Object) -> void:
	if obj == null:
		return

	#EditorInterface.inspect_object(_last_result, "", true)

	var holder := EditorInterface.get_base_control()

	# Make new inspector
	var inspector_window := Window.new()

	var obj_name: String = _get_obj_name(obj)
	inspector_window.title = "'%s' (%s) Inspector" % [obj_name, obj.get_class()]
	inspector_window.name = "Custom Inspector for '%s'" % obj_name
	inspector_window.wrap_controls = true
	
	var bg_panel := Panel.new()
	bg_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_panel.add_theme_stylebox_override("panel", holder.get_theme_stylebox("PanelForeground", "EditorStyles"))
	inspector_window.add_child(bg_panel)
	
	var outer_margin := MarginContainer.new()
	outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin_value := 6
	outer_margin.add_theme_constant_override("margin_top", margin_value)
	outer_margin.add_theme_constant_override("margin_left", margin_value)
	outer_margin.add_theme_constant_override("margin_bottom", margin_value)
	outer_margin.add_theme_constant_override("margin_right", margin_value)

	inspector_window.add_child(outer_margin)
	
	var box := VBoxContainer.new()
	outer_margin.add_child(box)
	
	var label_box := HBoxContainer.new()
	label_box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(label_box)
	var icon_texture := holder.get_theme_icon(obj.get_class(), "EditorIcons")
	var _no_texture := holder.get_theme_icon("", "EditorIcons")
	if (icon_texture == null or icon_texture == _no_texture):
		icon_texture = holder.get_theme_icon("Node", "EditorIcons")
	var icon_texture_rect := TextureRect.new()
	icon_texture_rect.texture = icon_texture
	icon_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	label_box.add_child(icon_texture_rect)
	
	var name_label := Label.new()
	name_label.text = obj_name + ": " + obj.get_class()
	label_box.add_child(name_label)
	
	#var close_btn := Button.new()
	#close_btn.text = "X"
	#close_btn.flat = true
	#var spacer1 := label_box.add_spacer(false)
	#spacer1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	#label_box.add_child(close_btn)
	
	# filter
	var filter_box := HBoxContainer.new()
	
	var search_line_edit := LineEdit.new()
	search_line_edit.placeholder_text = "Filter Properties"
	search_line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_line_edit.right_icon = holder.get_theme_icon("Search", "EditorIcons")
	search_line_edit.set_clear_button_enabled(true)
	filter_box.add_child(search_line_edit)
	
	var settings_btn := MenuButton.new()
	settings_btn.icon = holder.get_theme_icon("Tools", "EditorIcons")
	filter_box.add_child(settings_btn)
	
	box.add_child(filter_box)
	
	var inspector_margin := MarginContainer.new()
	inspector_margin.theme_type_variation = &"NoBorderHorizontalBottom"
	inspector_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(inspector_margin)
	

	var new_inspector: EditorInspector = EditorInspector.new()
	if new_inspector.has_method("create_default_inspector"):
		# added in 4.7.beta1
		new_inspector = Callable(EditorInspector, "create_default_inspector").call(search_line_edit)

	new_inspector.scroll_hint_mode = ScrollContainer.SCROLL_HINT_MODE_ALL
	new_inspector.custom_minimum_size = Vector2(100, 100)
	inspector_margin.add_child(new_inspector)
	
	holder.add_child(inspector_window)
	inspector_window.popup_centered(Vector2(500, 500))
	new_inspector.edit(obj)
	
	settings_btn.get_popup().add_item("Expand All")
	settings_btn.get_popup().add_item("Collapse All")
	settings_btn.get_popup().add_item("Expand All non-default")

	var _on_settings_btn := func(idx: int) -> void:
		if not new_inspector.has_method("expand_all_folding"):
			print("Cannot expand/collapse!")
			return
		match idx:
			0:
				new_inspector.expand_all_folding()
			1:
				new_inspector.collapse_all_folding()
			2:
				new_inspector.expand_revertable()
	settings_btn.get_popup().id_pressed.connect(_on_settings_btn)
	
	var _set_name := func(_obj_name: String, _obj: Object) -> void:
		inspector_window.title = "'%s' (%s) Inspector" % [_obj_name, _obj.get_class()]
		inspector_window.name = "Custom Inspector for '%s'" % _obj_name
		name_label.text = _obj_name + ": " + _obj.get_class()

	var _close_inspector := func() -> void:
		inspector_window.queue_free()
		if obj is Node:
			(obj as Node).renamed.disconnect(_set_name)
	inspector_window.close_requested.connect(_close_inspector)
	#close_btn.pressed.connect(_close_inspector)
	if obj is Node:
		(obj as Node).renamed.connect(_set_name.bind(obj))

## Reload plugin. name is directory name
func cmde_reload(plugin_name := "") -> bool:
	if plugin_name.is_empty():
		# "commandrunner"
		plugin_name = (get_script() as Script).resource_path.get_base_dir() + "/plugin.cfg"

	var reload_func := func() -> void:
		var tree := EditorInterface.get_base_control().get_tree()
		await tree.process_frame
		if EditorInterface.is_plugin_enabled(plugin_name):
			EditorInterface.set_plugin_enabled(plugin_name, false)
			await tree.process_frame
		print("Reloading plugin `%s`" % plugin_name)
		EditorInterface.set_plugin_enabled(plugin_name, true)

	reload_func.call()

	return true

## Rnable or disable plugin. name is directory name,
func cmde_enable_plugin(plugin_name: String, enabled: bool) -> bool:
	if plugin_name.is_empty():
		# "commandrunner"
		plugin_name = (get_script() as Script).resource_path.get_base_dir() + "/plugin.cfg"

	var is_enabled := EditorInterface.is_plugin_enabled(plugin_name)
	if enabled and is_enabled:
		cmd_runner.output("Plugin `%s` is already %s" % [plugin_name, ("enabled" if enabled else "disabled")])
		return true

	EditorInterface.set_plugin_enabled(plugin_name, enabled)

	return true

## Wait for a duration in seconds, `await sec 2`
func cmd_sec(duration := 1.0) -> bool:
	await cmd_runner.get_tree().create_timer(duration).timeout
	return true

## Wait for a frame, `await frame`
func cmd_frame() -> bool:
	await cmd_runner.get_tree().process_frame
	return true

## Cancel the previous commands, if they are awaiting
func cmde_cancel_await() -> bool:
	cmd_runner_editor.cancel_previous_execution()
	return true

## Cleanup the Command Runner remote handler, removing the injected node from the session.
func cmde_remote_cleanup() -> bool:
	CmdRunnerEditorDebuggerHandler.get_singleton().cleanup()
	return true
