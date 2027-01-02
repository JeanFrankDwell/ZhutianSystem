# 背景音乐与音效素材清单

本项目使用的背景音乐与音效全部来自 OpenGameArt.org 的 **CC0（公有领域贡献）** 素材，可免费用于商业与非商业项目，无需署名。为便于追溯，仍在此记录来源、作者与原始文件名。

运行资源位于 `assets/audio/`，由 `scripts/audio_manager.gd`（自动加载单例 `AudioManager`）统一加载和播放。原始候选包保留在 `artifacts/audio-candidates/`（不进入版本库与构建包）。

## 背景音乐（BGM）

| 轨道键 | 游戏内文件 | 原曲 / 作者 | 来源 | 授权 | 用途 |
| --- | --- | --- | --- | --- | --- |
| `title` | `bgm/title.ogg` | Heavenly Loop / Flixberry Entertainment | [heavenly-loop](https://opengameart.org/content/heavenly-loop) | CC0 | 标题页 |
| `world` | `bgm/world.ogg` | Mystical RPG Maker Town Theme / Bonsaiheldin | [mystical-rpg-maker-town-theme](https://opengameart.org/content/mystical-rpg-maker-town-theme) | CC0 | 主世界常驻 |
| `battle` | `bgm/battle.mp3` | Battle Theme A / cynicmusic | [battle-theme-a](https://opengameart.org/content/battle-theme-a) | CC0 | 战斗与流派演武 |
| `ascension` | `bgm/ascension.ogg` | Shrine / vestrel00 | [shrine](https://opengameart.org/content/shrine) | CC0 | 接引仪式 |

BGM 在播放时强制开启循环（不依赖导入设置），切换时 0.8 秒交叉淡入淡出。各路响度微调见 `AudioManager.BGM_TRACKS` 的 `trim_db`。

## 音效（SFX）

| 音效键 | 游戏内文件 | 原始文件 | 素材包 / 作者 | 来源 | 授权 | 触发时机 |
| --- | --- | --- | --- | --- | --- | --- |
| `ui_hover` | `sfx/ui_hover.ogg` | `tick_001.ogg` | Interface Sounds / Kenney | [interface-sounds](https://opengameart.org/content/interface-sounds) | CC0 | 按钮悬停 |
| `ui_click` | `sfx/ui_click.ogg` | `click_001.ogg` | Interface Sounds / Kenney | 同上 | CC0 | 按钮按下 |
| `ui_confirm` | `sfx/ui_confirm.ogg` | `confirmation_001.ogg` | Interface Sounds / Kenney | 同上 | CC0 | 确认类操作 |
| `ui_back` | `sfx/ui_back.ogg` | `close_001.ogg` | Interface Sounds / Kenney | 同上 | CC0 | 返回、关闭 |
| `ui_error` | `sfx/ui_error.ogg` | `error_004.ogg` | Interface Sounds / Kenney | 同上 | CC0 | 操作失败、错误提示 |
| `ui_open` | `sfx/ui_open.ogg` | `open_003.ogg` | Interface Sounds / Kenney | 同上 | CC0 | 打开面板 |
| `ui_toggle` | `sfx/ui_toggle.ogg` | `toggle_001.ogg` | Interface Sounds / Kenney | 同上 | CC0 | 切换开关 |
| `notify` | `sfx/notify.ogg` | `confirmation_003.ogg` | Interface Sounds / Kenney | 同上 | CC0 | 读档成功等通知 |
| `victory` | `sfx/victory.ogg` | `confirmation_002.ogg` | Interface Sounds / Kenney | 同上 | CC0 | 战斗胜利结算 |
| `build` | `sfx/build.ogg` | `bookPlace1.ogg` | RPG sounds / Kenney | [rpg-sounds](https://opengameart.org/content/rpg-sounds) | CC0 | 建筑落成 |
| `save` | `sfx/save.ogg` | `bookPlace2.ogg` | RPG sounds / Kenney | 同上 | CC0 | 存档成功 |
| `battle_start` | `sfx/battle_start.ogg` | `drawKnife1.ogg` | RPG sounds / Kenney | 同上 | CC0 | 战斗开始 |
| `upgrade` | `sfx/upgrade.ogg` | `item_gem_01.ogg` | 80 CC0 RPG SFX / rubberduck | [80-cc0-rpg-sfx](https://opengameart.org/content/80-cc0-rpg-sfx) | CC0 | 建筑升级 |
| `reward` | `sfx/reward.ogg` | `item_coins_01.ogg` | 80 CC0 RPG SFX / rubberduck | 同上 | CC0 | 任务奖励到账 |
| `attack` | `sfx/attack.ogg` | `blade_01.ogg` | 80 CC0 RPG SFX / rubberduck | 同上 | CC0 | 暴击命中的挥砍声 |
| `hit` | `sfx/hit.ogg` | `metal_02.ogg` | 80 CC0 RPG SFX / rubberduck | 同上 | CC0 | 战斗命中 |
| `cast` | `sfx/cast.ogg` | `spell_01.ogg` | 80 CC0 RPG SFX / rubberduck | 同上 | CC0 | 飞升仪式开场立即播放 |
| `ascend` | `sfx/ascend.ogg` | `spell_02.ogg` | 80 CC0 RPG SFX / rubberduck | 同上 | CC0 | 飞升仪式开场约 0.35 秒后进入时播放 |

各音效响度微调见 `AudioManager.SFX_SOUNDS` 的 `trim_db`。

## 接入方式

- **自动加载**：`project.godot` 注册 `AudioManager`，启动时创建 `Music`、`SFX` 两条总线并读取 `user://audio_settings.cfg`。
- **BGM 状态**：标题页通过 `set_base_bgm("title")` 播放基础曲；载入主场景切换为 `world`；进入战斗、演武、入侵战或完整战斗回放通过 `push_bgm("battle", &"battle")` 叠加 `battle`，战斗面板关闭后 `pop_bgm(&"battle")` 恢复下层曲目；飞升仪式叠加 `push_bgm("ascension", &"ascension")`，关闭后恢复。查看已结束的神域防守战果也使用 `battle` 叠加层。纯剧情演出不推入战斗曲，保留当前下层曲目。
- **音量设置**：设置面板的音乐/音效滑块通过 `ui/hud/settings_panel.gd` 的信号连接到 `AudioManager.set_music_volume` / `set_sfx_volume`，修改后立即生效；停止拖动约 0.4 秒后合并写入 `user://audio_settings.cfg`，退出时若仍有待写改动会兜底保存（默认音乐 65%、音效 80%）。
- **按钮反馈**：`UIMotion.bind_button` 统一为按钮绑定悬停 `ui_hover` 与按下 `ui_click`；对已有专门语义音的按钮，用 `UIMotion.set_click_sfx(button, "")` 关闭自动按下音，避免同一次操作叠播。
- **战斗打击音**：`scripts/ui/battle_view.gd` 在 `set_snapshot` 中只读地扫描新增 `damage_events`，跳过闪避、持续伤害与 0 伤害事件，以 70ms 节流播放 `hit` / `attack`。
- **新增或替换素材**：把文件放入 `assets/audio/bgm/` 或 `assets/audio/sfx/`，在 `AudioManager.BGM_TRACKS` / `SFX_SOUNDS` 中登记路径与 `trim_db`，同步在本文件记录来源与授权，并运行 `tests/run_tests.gd -- unit/audio` 验证可加载。

## 授权说明

- 以上素材页均标注 CC0，授权文本随候选包保存在 `artifacts/audio-candidates/kenney_interfaceSounds/License.txt` 与 `artifacts/audio-candidates/rpg_sounds_kenney/license.txt`。
- 若后续替换为 CC-BY 等需要署名的素材，请在本文件“来源”列补充作者与链接，并在游戏内（例如制作人员名单）保留署名。
