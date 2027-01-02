# 神域建筑 · 神域造物台

新建与重置时默认使用赛璐璐，载入方案时沿用保存的画风。双击 open.cmd，或用支持 WebGL2 的 Chrome / Edge 打开 [dist/index.html](dist/index.html)。此文件内嵌 Three.js 和样式，可单独分享并离线使用。

自由视角支持左键旋转、右键平移、滚轮缩放、自动旋转、复位、网格与全屏。可在「模型参数」标题栏切换九座建筑和神域浮空岛，也可用 `dist/index.html?building=faith_furnace` 直接打开熔炉。画风栏支持方向键。

赛璐璐画风下可选择美术样板：主神殿、信仰熔炉、诸天观测台支持手绘赛璐璐、水墨淡彩、微缩庭院、神话遗迹，其余六座地标仅支持微缩庭院。首次打开、重置或切到 3D 动画时不保留美术样板；切换建筑时若目标支持则沿用该样板。3D 动画母版不受样板影响。

| 建筑 | 占地 | 3D 母版 | 独立参数 |
| --- | --- | --- | --- |
| 主神殿 `main_temple` | 3×3 | Lv.5，148,740 面 | 飞檐起翘、屋檐宽度、殿身高度 |
| 信仰熔炉 `faith_furnace` | 2×2 | Lv.10，69,528 面 | 炉腹围度、炉身高度 |
| 诸天观测台 `observatory` | 2×2 | Lv.5，9,772 面 | 星塔高度 |
| 诸天投射门 `projection_gate` | 2×2 | Lv.5，35,600 面 | 门扉高度 |
| 系统研究院 `system_lab` | 3×2 | Lv.5，102,004 面 | 楼阁高度 |
| 飞升台 `ascension_platform` | 2×2 | Lv.1，14,488 面 | 祭台高度 |
| 神庭宝库 `celestial_treasury` | 2×2 | Lv.5，102,496 面 | 宝阁高度 |
| 神庭演武场 `training_arena` | 3×3 | Lv.5，12,308 面 | 战旗高度 |
| 神域结界 `divine_barrier` | 2×2 | Lv.5，12,932 面 | 光穹高度 |
| 神域浮空岛 `island` | 12×12 建造区 | Lv.3，202,796 面 | 悬崖深度、松林大小 |

用 `dist/index.html?building=island` 直接预览浮空岛。三级空岛 3D 母版有 121,918 个网格顶点，赛璐璐版有 88,094 个三角面。平台中心为原点，每格 1 个世界单位，青石台中央嵌太极八卦，外围为静水、松林和墨色山峰，崖壁与玉核向下延伸。三级形制逐步增加树木与栏杆金饰。取消「参照建筑」可查看空岛，九座建筑仅供预览，不写入岛屿 PNG 或 GLB。空岛 PNG 为 2176×2048，平台中心在 (1088, 928)，GLB 包含玉核旋转动画 `JadeTurn`。

全部建筑支持配色、光照与灵光开关。等级上限遵循游戏配置，飞升台固定一级。信仰熔炉参照 `assets/buildings/faith_furnace.png`，默认使用古铜配色，沿用方案键 `jade`。从 1 级到 10 级逐级增加石台角饰、炉腹箍带、兽首、卷云纹、侧面金饰、鼎耳装饰、肩钉、炉沿亮边与明焰。

| 画风 | 主神殿五级 | 信仰熔炉十级 | 表现 |
| --- | --- | --- | --- |
| 3D 动画 | 148,740 面 | 69,528 面 | 完整瓦片、斗拱、窗格与标准材质 |
| 赛璐璐 | 23,712 面 | 18,992 面 | 四阶明暗、无描边、简化细碎构件并加粗主要构图 |

## 导出

- PNG 使用当前画风、美术样板和固定正交投影：主神殿默认 1008×980，熔炉十级默认 672×615，底部按各自占地保留锚点。旋转工作台不改变导出角度。
- 工作台导出的 GLB 始终使用完整 3D 动画母版；主神殿导出 `HaloTurn`，熔炉导出火星绕炉动画 `FlameTurn`。舞台、相机和灯光不导出。
- JSON 保存建筑 ID、占地、模型参数、画风、取景和锚点。无画风字段的旧主神殿方案按 3D 动画读取，pixel 和 hd2d 转为赛璐璐。赛璐璐方案另可保存可选的美术样板 `study`；切到 3D 动画或重置会移除，不支持的组合在载入时拒绝。

## 制作其他建筑

项目技能 [shenyu-model](../../.agents/skills/shenyu-model/SKILL.md) 记录了主神殿源码入口、造型、占地、导出与验收约定。可在项目对话中输入「用 $shenyu-model 参考主神殿制作信仰熔炉，保留双画风和离线预览」。

建筑差异集中在 `src/catalog.js`：建筑 ID 关联生成函数、默认参数、范围、占地、投影取景、灯位、动画和导出名。`src/landmark.js` 复用游戏配置中的名称、占地与等级，`src/arcane.js`、`src/pavilions.js`、`src/courts.js` 分别构建法器、楼阁和场地。

使用 Node.js 22+，在本目录首次安装依赖用 npm.cmd ci。修改 src 后重新构建。浏览器验收需要 Chrome，Godot 隔离导入使用 4.8 标准版。

```powershell
npm.cmd test
npm.cmd run build
npm.cmd run check:browser
npm.cmd run check:furnace
node tests/island-browser.mjs
node tests/landmarks-browser.mjs
node tests/make-overview.mjs
.\tests\verify_import.ps1
```

修改样板或大厅默认参数后，用以下命令重导出游戏资产（会覆盖已提交文件）：

```powershell
node export-lobby.mjs
node export-orbit.mjs
node export-clouds.mjs
```

第一条覆盖 `assets/buildings/` 下 9 个建筑样板的预览 PNG；第二条覆盖 `assets/buildings/lobby_orbit.glb`；第三条覆盖运行时使用的 `assets/ui/cloud_normal.png` 和 `assets/ui/mountains.png`。前两条命令使用大厅默认参数（支持样板的地标带微缩庭院），与工作台手工导出的母版不同。

截图写入仓库 `artifacts/screenshots/0.9/shenyu-studio/`（不入库），包含双画风预览和新增建筑的三视图。工作台有 `.gdignore`，仅用于预览与开发；游戏内 `res://assets/buildings/*.png`、`lobby_orbit.glb` 和上述云层、山脉贴图由上述命令更新。
