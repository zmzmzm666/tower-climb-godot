# 本项目的游戏开发技能路由

在本目录及子目录处理游戏开发任务时，主动使用当前会话已安装的技能，不要求用户输入 `$技能名`。不影响其他仓库。非游戏开发任务无需触发这套路由。

1. 先读 `router`，按用户意图、目标文件和 `project.godot` 选择最小相关技能集。此项目是 Godot 4.8、GDScript、GL Compatibility、Web 导出的俯视角爬塔游戏。按项目实际版本实现，不主动迁移。
2. 优先使用用户点名的技能。按下表匹配任务（包括中文口语），先简短说明用哪些技能和原因，再从会话技能目录完整读取对应 `SKILL.md` 和必要引用，按其流程执行。跨领域时组合使用，不要一次加载所有技能。任务变化时重新判断。
3. 缺少技能时说明缺项，按项目现有代码和工具继续可做部分；不得擅自安装、调用付费服务或发布。技能建议不扩展用户授权。

| 任务信号 | 自动选用（按实际需要组合） |
| --- | --- |
| 做完整游戏、开放式多轮迭代 / 快速原型 | `game-loop` / `prototype-fast` |
| `.gd` 代码、类型、报错 / 场景树、节点 / 信号 / 资源 | `godot-gdscript` / `godot-nodes-scenes` / `godot-signals-groups` / `godot-resources` |
| 卡池、抽卡、强化、卡槽、叠层与平衡 | `card-game`；涉及爬塔进程再用 `roguelike` |
| 页面、手牌、HUD、横竖屏、主题与控件 | `game-ui-ux` + `godot-ui-control` |
| 画面、氛围、光效 / 卡图、图标、精灵等素材 | `game-visuals` / `create-game-assets` |
| 反馈、打击感、选卡动效 / Tween、动画实现 | `game-feel` / `godot-animation` |
| 着色器、材质 | `godot-shaders`，需要算法时加 `shader-programming` |
| 输入、摇杆 / 移动 / 物理 / 镜头 | `input-systems` / `godot-2d-movement` / `godot-physics` / `camera-systems` |
| 关卡、楼层 / 程序生成 / 瓦片 / 敌人与 Boss | `level-design` / `procedural-gen` / `godot-tilemap` / `game-ai` |
| 音效、混音 / 存档 / 帧率与卡顿 | `audio-design` + `godot-audio` / `save-systems` / `performance-optimization` |
| 测试、回归、CI / 导出 / 网页试玩 / 策划文档 | `godot-gdscript-headless-testing` / `godot-export` / `web-game-playtest` / `game-docs` |

未列出的领域按 `router` 与当前技能描述匹配。单项改动不启动整局迭代。仅优化表现时，不改规则、随机序列、操作、碰撞、存档和数值；卡面复用实际数据，特效不阻塞结算。

按改动范围验证：首次运行先 `godot --headless --path . --import`，再启动检查日志；涉及强化时可运行 `godot --headless --path . -- --check-balance`。UI 需检查横屏 960×600 和竖屏 420×760，区分布局测试与真实渲染。交付时说明已验证项和未验证项。
