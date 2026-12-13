extends RefCounted

func run_async(t) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	t.expect_true(tree != null, "async 测试能等待一帧")
