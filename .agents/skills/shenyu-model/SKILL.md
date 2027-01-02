---
name: shenyu-model
description: 为《诸天系统供应商》制作或调整神域建筑的程序化 3D 模型、赛璐璐与 3D 动画画风、离线 HTML 工作台和 Godot 资产导出。用于按主神殿标准制作信仰熔炉、观星台等新模型。纯玩法、经济配置或普通界面修改无需使用。
---

# 神域建筑建模

以仓库根目录的 `tools/shenyu_studio/` 为可运行参考。下文的 `src/` 和 `tests/` 相对此目录。先检查仓库状态和 AGENTS.md。需要看造型时，用 Chrome 或 Edge 打开 `dist/index.html`，文件缺失或落后时先构建。

## 确定造型与落点

- 从 `data/buildings.json` 读取目标的 id、name、size、等级限制和 visual_ref，查看原图和用户参考。先说明该建筑从远处靠什么辨认。沿用主神殿的石台、青碧琉璃、暖金边饰、朱漆与发光焦点作为配色参考，按功能设计轮廓。
- 例如信仰熔炉 faith_furnace 占 2×2 格，可用炉腹、炉口和火焰组织主次。主神殿的 3×3 格、双檐、五级、光环和导出尺寸仅适用于该参考模型。
- 先保留可复现的主神殿。新增建筑用独立生成函数和参数定义，复用工作台。多模型共存时用建筑 ID 关联生成函数、默认参数、范围、占地、投影和导出名。检查 src/app.js、view.js、settings.js、projection.js、index.template.html 中的主神殿常量。保持旧 main_temple 方案能加载。仅制作预览时不替换游戏资源。

## 搭建母版

1. 参照 src/temple.js 的 createTemple，从台基、主体、上部轮廓到识别性构件逐层生成 Three.js Group。原点在地面中心，Y 向上，正门朝 +Z。主神殿内部每格 4 单位，根节点统一缩放 0.25，导出后每格 1 单位。按实际占地验证包围盒和地面高度。
2. 复用 src/parts.js 的 Part，按材质合批，用 finish 命名分组。独立运动的部件单独分组并设置转轴。台基参考 terrace.js，入口和开间参考 hall.js，曲面、檐口与瓦垄共用采样函数的做法参考 roofs.js。检查正面中轴、转角重复柱、悬空挂件、共面闪烁和极端参数穿插。
3. 让两种画风共享比例、锚点和主要轮廓。3D 动画用完整几何和标准材质。赛璐璐用简化几何、四阶明暗、无描边，合并细碎装饰，直接加厚主要构件。主神殿以 1.15 倍瓦垄和檐线为参考。小尺寸下先看入口、轮廓和发光焦点能否辨认。面数按模型复杂度决定。
4. 保持单画布自由视角、旋转、平移、缩放、复位、网格、全屏、双画风与参数编辑。只展示有意义的参数。使用 build.mjs 打包本地依赖，单文件离线打开。无需恢复游戏视角、浮岛或额外画风。

## 导出与验收

- PNG 按所选画风输出。参考 projection.js 的正交投影，按实际占地与最高构件计算画布和底部锚点。自由视角相机不影响导出。隐藏舞台、网格和悬尘，完成后恢复视图。
- GLB 始终导出完整动画母版，参考 model-export.js，只导建筑和适用的动画。JSON 校验版本、建筑 ID、画风和参数范围，错误输入不污染现有模型。旧 pixel 和 hd2d 方案映射为 cel。
- 先为新模型补独立失败用例，再实现并复测。覆盖占地、等级变化、材质、入口和极端参数。为新建筑补浏览器和 Godot 导入断言，保留主神殿回归。下列现有命令默认验证主神殿，不能代替新增模型的验证。

```powershell
Set-Location tools/shenyu_studio
# 首次缺少依赖时运行 npm.cmd ci
npm.cmd test
npm.cmd run build
npm.cmd run check:browser
node tests/make-overview.mjs
.\tests\verify_import.ps1
```

亲自查看两种画风的正面、斜视和旋转后的截图，核对门洞、线条、裁切与残影。截图存入仓库下 artifacts/screenshots/0.9/shenyu-studio/。交付离线 HTML 路径、实际截图、验证范围和未完成项。接入游戏时另查 visual_ref 的消费代码并执行仓库全量回归。
