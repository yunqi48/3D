extends RefCounted

## M5：物品/交互数据基础校验。

const VALIDATOR := preload("res://addons/narrative_editor/Core/InteractionValidator.gd")


func run(t) -> void:
	var good := {
		"hotspots": {
			"coat": {
				"graph": {
					"nodes": [
						{"id": "evt", "type": "hotspot_event"},
						{"id": "end", "type": "end"},
					],
					"edges": [
						{"from": "evt", "from_pin": "exec", "to": "end", "to_pin": "exec"},
					],
				},
			},
		},
		"state_tables": {
			"desc": [
				{"if": [["flag", "x", "==", true]], "text": "A"},
				{"default": "B"},
			],
		},
	}
	var good_issues: Array = VALIDATOR.validate(good)
	t.expect(good_issues.size(), 0, "合法交互数据没有校验问题")

	var bad := {
		"hotspots": {
			"coat": {
				"graph": {
					"nodes": [
						{"id": "evt", "type": "hotspot_event"},
						{"id": "evt", "type": ""},
					],
					"edges": [
						{"from": "evt", "from_pin": "exec", "to": "missing", "to_pin": "exec"},
					],
				},
			},
			"empty": {"graph": {"nodes": [], "edges": []}},
		},
		"state_tables": {
			"bad": [{"if": [["wat", "x", "??", 1]], "text": "A"}],
		},
	}
	var issues: Array = VALIDATOR.validate(bad)
	t.expect_has_issue(issues, "duplicate_node_id", "节点 ID 重复")
	t.expect_has_issue(issues, "empty_node_type", "节点类型为空")
	t.expect_has_issue(issues, "dangling_edge_to", "悬空连线")
	t.expect_has_issue(issues, "no_event_node", "缺少事件节点")
	t.expect_has_issue(issues, "bad_condition_type", "非法条件类型")
	t.expect_has_issue(issues, "bad_condition_op", "非法条件运算符")

	var bad_action := {
		"hotspots": {
			"desk": {
				"mode": "object",
				"states": [{"default": true, "text": "x", "actions": [
					{"type": "set_flag", "kind": "flag", "name": "", "op": "set", "value": true}
				]}]
			}
		}
	}
	t.expect_has_issue(VALIDATOR.validate(bad_action), "action_no_variable", "校验缺少变量名")

	var bad_op := {
		"hotspots": {
			"desk": {
				"mode": "object",
				"states": [{"default": true, "text": "x", "actions": [
					{"type": "set_flag", "kind": "flag", "name": "x", "op": "add", "value": true}
				]}]
			}
		}
	}
	t.expect_has_issue(VALIDATOR.validate(bad_op), "bad_action_op", "校验非法操作")

	var bad_transition := {
		"hotspots": {
			"door": {"graph": {
				"nodes": [
					{"id": "evt", "type": "hotspot_event"},
					{"id": "go", "type": "change_transition"},
				],
				"edges": [
					{"from": "evt", "from_pin": "exec", "to": "go", "to_pin": "exec"},
				],
			}},
		},
	}
	t.expect_has_issue(VALIDATOR.validate(bad_transition), "transition_node_no_id", "场景切换节点缺少 transition_id")

	var bad_skill_graph := {
		"hotspots": {
			"desk": {
				"mode": "object",
				"states": [{"default": true, "text": "x"}],
				"skill_graphs": {
					"侦查": {
						"nodes": [
							{"id": "evt", "type": "hotspot_event"},
							{"id": "evt", "type": "end"},
							{"id": "check", "type": "skill_check"},
							{"id": "txt", "type": "show_text"},
							{"id": "set", "type": "set_flag", "kind": "flag", "name": "", "op": "set"},
						],
						"edges": [
							{"from": "evt", "from_pin": "exec", "to": "missing", "to_pin": "exec"},
						],
					},
				},
			},
		},
	}
	var skill_issues: Array = VALIDATOR.validate(bad_skill_graph)
	t.expect_has_issue(skill_issues, "duplicate_node_id", "技能图节点 ID 重复")
	t.expect_has_issue(skill_issues, "dangling_edge_to", "技能图悬空连线")
	t.expect_has_issue(skill_issues, "skill_check_no_skill", "skill_check 缺少技能")
	t.expect_has_issue(skill_issues, "show_text_no_content", "show_text 缺少文本")
	t.expect_has_issue(skill_issues, "action_no_variable", "set_flag 缺少变量名")

	var conflict := {
		"hotspots": {
			"coat": {
				"mode": "object",
				"states": [{"default": true, "text": "x"}],
				"graph": {"nodes": [{"id": "evt", "type": "hotspot_event"}], "edges": []},
			},
			"door": {
				"mode": "graph",
				"states": [{"default": true, "text": "x"}],
				"graph": {"nodes": [{"id": "evt", "type": "hotspot_event"}], "edges": []},
			},
		},
	}
	var conflict_issues: Array = VALIDATOR.validate(conflict)
	t.expect_has_issue(conflict_issues, "mode_object_with_graph", "object + graph 冲突")
	t.expect_has_issue(conflict_issues, "mode_graph_with_states", "graph + states 冲突")

	var transition_data := {
		"hotspots": {
			"door": {
				"mode": "object",
				"states": [{"default": true, "text": "x", "actions": [
					{"type": "change_transition", "transition_id": "missing_action"},
				]}],
				"skill_graphs": {
					"侦查": {
						"nodes": [
							{"id": "evt", "type": "hotspot_event"},
							{"id": "go", "type": "change_transition", "transition_id": "missing_node"},
							{"id": "end", "type": "end"},
						],
						"edges": [
							{"from": "evt", "from_pin": "exec", "to": "go", "to_pin": "exec"},
							{"from": "go", "from_pin": "exec", "to": "end", "to_pin": "exec"},
						],
					},
				},
			},
		},
	}
	var ref_issues: Array = VALIDATOR.validate_transition_refs(transition_data, ["leave_home"])
	t.expect_has_issue(ref_issues, "unknown_transition_action", "动作引用未知转场")
	t.expect_has_issue(ref_issues, "unknown_transition_node", "技能图节点引用未知转场")
