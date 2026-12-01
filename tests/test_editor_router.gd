extends RefCounted

## M1：主窗口 + 两层路由的 headless 测试。
## 直接实例化 MainEditor 并加入根节点，让 _ready / 子场景 _ready 正常执行。

const MAIN_EDITOR := preload("res://addons/narrative_editor/MainEditor/MainEditor.gd")


func run(t) -> void:
	# SceneTree._initialize 阶段 root 还未进入场景树，子节点不会自动 _ready；
	# 这里显式调用，走与运行时一致的幂等 build() 初始化路径。
	var main = MAIN_EDITOR.new()
	main._ready()

	var router = main.get("router")
	t.expect_true(router != null, "MainEditor 创建了 EditorRouter")
	if router == null:
		main.free()
		return

	var scene_editor = router.scene_editor
	var workspace = router.workspace
	t.expect_true(scene_editor != null, "创建了第一层场景管理器")
	t.expect_true(workspace != null, "创建了第二层场景工作区")
	if scene_editor == null or workspace == null:
		main.free()
		return

	# 默认进入第一层
	t.expect(router.current_page, 0, "默认页是场景管理器")
	t.expect_true(scene_editor.visible, "场景管理器默认可见")
	t.expect_false(workspace.visible, "工作区默认隐藏")

	# 第一层 → 第二层：场景管理器的信号应被 Router 接住
	scene_editor.open_scene_requested.emit("Bunker")
	t.expect(router.current_page, 1, "进入工作区")
	t.expect(router.current_scene_id, "Bunker", "Router 记录当前场景")
	t.expect(workspace.current_scene_id, "Bunker", "工作区收到场景 ID")
	t.expect_true(workspace.visible, "工作区可见")
	t.expect_false(scene_editor.visible, "场景管理器隐藏")

	# 第二层 → 第一层
	router.go_back()
	t.expect(router.current_page, 0, "返回场景管理器")
	t.expect_true(scene_editor.visible, "场景管理器重新可见")
	t.expect_false(workspace.visible, "工作区隐藏")

	# M2 集成：真实场景列表双击 → Router 进入工作区
	var scene_list = scene_editor.get("_scene_list")
	if scene_list != null and scene_list.item_count > 0:
		scene_editor.call("_on_scene_list_activated", 0)
		t.expect(router.current_page, 1, "场景列表双击进入工作区")
		t.expect_true(not str(router.current_scene_id).is_empty(), "Router 记录列表场景 ID")
		router.go_back()

	# 页面实例只创建一次，返回后仍复用
	var child_count: int = router.get_child_count()
	router.open_workspace("Home")
	t.expect(workspace.current_scene_id, "Home", "切换到另一个场景")
	router.go_back()
	t.expect(router.workspace, workspace, "工作区实例被复用")
	t.expect(router.get_child_count(), child_count, "切换页面不重复创建实例")

	# 未保存状态接口（阶段三起由各编辑器写入）
	workspace.mark_dirty()
	t.expect_true(workspace.has_unsaved_changes(), "工作区可标记未保存")
	workspace.discard_changes()
	t.expect_false(workspace.has_unsaved_changes(), "工作区可清除未保存状态")

	main.free()
