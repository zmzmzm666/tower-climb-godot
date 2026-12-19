# 俯视角爬塔原型（Godot）

用于验证「俯视角、一层一层爬塔、构筑成长」设计的可迭代原型。
技术路线：**Godot 4.8 + 导出网页**。配置与逻辑分离，方便之后和策划文档一起改。

> 旧的纯 HTML 白模仍在 /workspace/tower-climb-proto，本仓库不依赖它，也不修改它。

## Godot 版本

- **Godot 4.8.stable**（官方 Linux x86_64）
- 渲染：GL Compatibility（网页更稳）
- 网页导出：关闭 Thread Support（export_presets 里 variant/thread_support=false），用普通静态服务器即可打开，不需要 COOP/COEP 响应头

本机若使用其他小版本，请与 project.godot 里 config/features 对齐，并安装对应的 export templates。

## 目录结构

    tower-climb-godot/
    ├── project.godot
    ├── export_presets.cfg
    ├── data/                       # JSON 配置表
    ├── assets/                     # 原创卡图与场景、第三方音画素材和字体
    ├── scenes/main.tscn
    ├── scripts/
    ├── docs/
    ├── export/web/
    └── README.md

## 本地用编辑器打开

1. 安装 Godot 4.8。
2. 项目管理器 → Import → 选择本目录的 project.godot。
3. 按 F5 运行。

| 操作 | 按键 |
| --- | --- |
| 移动 | WASD / 方向键 |
| 攻击 | 自动攻击索敌范围内最近敌人 |
| 层间强化 | 点击或按卡面数字选中，再选同一张可取消；点「继续」/「下一层」或按 Enter 确认，不选即跳过本次 |
| 暂停 | 右上角「暂停」，或按 P / Esc |
| 开始爬塔 | 主页按钮，或在主页按 Enter |
| 返回主页 | 失败或通关后的按钮，或 Enter |
| 静音 | M，或右上角按钮 |

## 配置在哪里

全部在 data/*.json。改完后重新运行即可；已导出网页则需重新导出。
字段说明见 docs/配置表说明.md。

`data/deck.json` 把 16 张牌放进本局牌池。局外自选卡先隐藏。选卡界面可以刷新、丢弃，选中的卡要再点「下一层」才生效。不选直接点「下一层」就是跳过。

选用 JSON 而不是 Godot Resource：策划改表不需要打开 Godot，git diff 清晰，方便和设计表对照。

## V0.3.1 · 界面与卡牌表现

基于 V0.3.0 的奖励关和随机怪物规则，仅调整表现。卡面、卡槽、暂停和结算复用 `data/upgrades.json` 的 `icon`，对应 `assets/cards/<id>.svg`。替换图标后用 Godot 重新导入。主题和卡面绘制在 `scripts/ui/`，战斗光效只读取已有技能及弹道状态。

在仓库根目录运行以下命令。第二项检查楼层与数值，第三项检查卡图、三选一与五选一的描述边界、选卡、刷新、丢弃和连续领奖：

```sh
godot --headless --path . --import
godot --headless --path . -- --check-balance
godot --headless --path . --script res://scripts/tools/check_card_ui.gd
```

布局复核使用 960×600 横屏和 420×760 竖屏。项目的 Codex 技能匹配规则在 `AGENTS.md`，按任务选用本机已安装的技能，不是游戏运行依赖。

## 导出网页

预设名 Web（export_presets.cfg）：

    godot --headless --path . --export-release "Web" export/web/index.html

### 本地预览导出结果

    cd export/web
    python3 -m http.server 8080

浏览器打开 http://127.0.0.1:8080/ 。不需要特殊响应头。

说明：已关闭 Web Thread Support。若以后打开线程，服务器必须返回 COOP/COEP，否则 SharedArrayBuffer 不可用。

## 当前实现了什么

- 俯视角场地（Kenney 地砖）+ 角色 / 敌人精灵
- 15 层爬塔：怪物数量有限，刷完停止；清完进下一层。Boss 在第 3、6、9、12、15 层
- 非 Boss 层可能出现奖励关，可选择 30 秒通关和无伤通关
- 每层小怪构成会随机，开场横幅显示实际刷出的种类和数量
- 第 7 层起有远程怪。第 9 层是魔眼，第 12 层和第 15 层是塔守卫加魔眼
- 十个卡槽。属性卡每张占一槽，效果卡叠在同一槽里，专精不占槽
- 选卡可以跳过、用逆转核心刷新一张或丢弃整槽。局外自选卡先隐藏
- 地图比窗口大。横屏仍看原来那么大的一块，竖屏尽量多看，镜头不露出地图外
- 进入游戏先到主页，而不是直接开战
- 失败 / 通关后可以返回主页，再开下一局
- 受伤闪白、伤害数字、子弹与受击火花
- HUD：层数、剩余怪物、生命条、已选强化、静音开关
- 每层开场有楼层提示，不同层地面颜色不同，非普通怪脚下有种类名
- 通关和失败面板显示本局统计

## 仍是暂定的

- 攻击方式：自动锁最近敌人
- 敌人 AI：直线追击 + 接触伤害
- 局外自选卡先隐藏。本局牌池是 16 张，不做付费
- 数值：15 层、怪物、16 张牌和逆转核心都写在 data/。每张属性卡最多被专精强化 2 次。移速强化每张 +15，最多 4 张
- 音效：已加入攻击、受击、死亡、清层、强化、Boss 和胜负音效，可按 M 静音

## 中文字体

界面字体是 Noto Sans CJK SC Regular 的子集（SIL OFL），文件在 assets/fonts/NotoSansSC-Game.otf。子集覆盖项目脚本、场景、JSON 和文档里出现的字符，并带上 ✓ × → ← › · — … 、。，！？：；（）。当前子集包含这版卡名用到的「输」「专」「软」。

完整许可见 assets/licenses/NotoSansCJKsc_OFL_LICENSE.txt。源字体不放进仓库，只提交子集。

## 素材

见 docs/素材许可.md。均为 Kenney CC0，可用于作品与再分发。

## 截图验证（开发用）

    xvfb-run -a godot --path . --resolution 960x600 -- --autoplay --preview-god

自动试玩并把关键画面存到 /workspace/tower-climb-godot-preview/。--preview-god 只在截图时让玩家不受伤，方便截到后面几层；正常游玩不受影响。
