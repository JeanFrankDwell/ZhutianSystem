# 《诸天系统供应商》更新日志

## 未发布

- 修复宿主建议过期后残留的问题。宿主参战或暂停日常行动时，建议仍按世界日到期。
- 新增原生 GDScript 测试运行器、战斗单元测试和宿主建议集成测试。
- 新增 Windows 本地测试与打包脚本。打包前执行全量回归，导出后核对版本号、压缩包内容和 SHA-256。
- 新增 [GitHub Actions 管理员操作指南](docs/development/github-actions.md)，供维护者按需启用云端构建。
- 整理仓库结构：文档统一移入 `docs/`，新增根 README 与文档索引；历史上传截图改为本地 `artifacts/` 产物，不再进入版本库。
- 新增 `tools/update_source_manifest.ps1`，按 Git 跟踪文件重算 `SOURCE_MANIFEST.sha256`。

## 0.9.0

- 初始导入版本。功能、审查数据与已知问题见 [MVP 0.9.0 审查总览](docs/reports/0.9/overview.md)。
