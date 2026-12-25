# 《诸天系统供应商》GitHub Actions 管理员操作指南

> 本文路径与命令均以仓库根目录为基准。当前文档索引见 [docs/README.md](../README.md)。

**目标**　在原仓库中生成可下载的 Windows x64 试玩包。先完成第 1 至 3 步，验证通过后再按需启用自动触发和发布草稿。本文是操作说明，合入 Markdown 本身不会启动构建。无需 Fork、个人令牌、AI 密钥或自建服务器。

| 角色 | 操作 |
| --- | --- |
| 仓库管理员 | 检查 Actions 策略。如果组织设有限制，请组织管理员确认允许的运行器和操作。 |
| 有写入权限的维护者 | 按分支保护规则提交工作流，合入默认分支后手动运行。 |
| 有读取权限的开发者 | 登录 GitHub 后下载测试包、试玩并反馈运行编号和提交号。 |

## 1. 检查原仓库

1. 打开 **Settings → Actions → General**。允许使用 GitHub 托管的 Windows 运行器以及下文列出的 GitHub 官方 Actions。保留默认只读权限，无需给所有工作流开放写入权限。[仓库设置说明](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository)
2. 确认默认分支为 `main`，根目录有 [project.godot](../../project.godot)、[export_presets.cfg](../../export_presets.cfg) 和 [tests/](../../tests/)。导出预设名称必须为 `Windows Desktop`，当前配置为 x64、内嵌 PCK。
3. 检查 `tests/run_tests.gd`。原始 0.9.0 源码有四组回归，新增 TDD 运行器合入后才有第五组。下面的模板会自动发现第五组。**合入 TDD 后将 `REQUIRE_TDD` 改成 `'true'`**，防止运行器意外丢失时漏测。

## 2. 创建首个工作流

在原仓库 **Code → Add file → Create new file** 创建 `.github/workflows/windows.yml`。复制下方完整 YAML，按仓库规则提交或走 PR 并合入 `main`。只需这一份工作流，初始配置仅手动触发。

模板从 [Godot 官方 4.8 stable 发布页](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) 下载标准版和完整导出模板包，校验 SHA-256 后仅解出 Windows 所需文件。每次运行约下载 1.42 GB。引擎和模板都放在项目目录外，避免导入构建工具。升级 Godot 时同时检查项目版本、文件名、校验值和模板目录。

```yaml
name: Windows Build

on:
  workflow_dispatch:

permissions:
  contents: read

jobs:
  build:
    runs-on: windows-2025
    timeout-minutes: 30
    env:
      REQUIRE_TDD: 'false'
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false

      - name: 安装 Godot 4.8
        shell: pwsh
        run: |
          $ErrorActionPreference = 'Stop'
          $ProgressPreference = 'SilentlyContinue'
          $base = 'https://github.com/godotengine/godot-builds/releases/download/4.8-stable'
          function Get-VerifiedFile($name, $sha) {
            $file = Join-Path $env:RUNNER_TEMP $name
            Invoke-WebRequest "$base/$name" -OutFile $file -MaximumRetryCount 2
            if ((Get-FileHash $file -Algorithm SHA256).Hash -ne $sha) { throw "Checksum mismatch: $name" }
            return $file
          }
          $editor = Get-VerifiedFile 'Godot_v4.8-stable_win64.exe.zip' 'a7e86c1dcbf8a1846f5f26c3d35a2bdd222459b5fc74c52f13f4422941e38001'
          Expand-Archive $editor -DestinationPath "$env:RUNNER_TEMP/godot"
          $godot = "$env:RUNNER_TEMP/godot/Godot_v4.8-stable_win64_console.exe"
          & $godot --version
          if ($LASTEXITCODE -ne 0) { throw 'Godot failed to start' }
          "GODOT=$godot" >> $env:GITHUB_ENV
          if ($env:GITHUB_EVENT_NAME -ne 'pull_request') {
            $tpz = Get-VerifiedFile 'Godot_v4.8-stable_export_templates.tpz' 'b8469c093e25fab3b78c8e3e12474cd962550116ba363eac7bb83adc9c730c78'
            $dest = "$env:APPDATA/Godot/export_templates/4.8.stable"
            New-Item -ItemType Directory -Force -Path $dest | Out-Null
            $zip = [IO.Compression.ZipFile]::OpenRead($tpz)
            try {
              foreach ($name in 'version.txt','windows_release_x86_64.exe','windows_release_x86_64_console.exe') {
                $entry = $zip.GetEntry("templates/$name")
                if (!$entry) { throw "Missing template: $name" }
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, "$dest/$name", $true)
              }
            } finally { $zip.Dispose() }
          }

      - name: 导入并运行测试
        shell: pwsh
        run: |
          $ErrorActionPreference = 'Stop'
          function Invoke-GodotChecked([string[]]$Options, [string]$Summary = '') {
            $output = & $env:GODOT --headless --path . @Options 2>&1
            $code = $LASTEXITCODE
            $log = $output -join "`n"
            if ($code -ne 0 -or $log -match '(?m)^\s*(SCRIPT ERROR|ERROR):' -or ($Summary -and $log -notmatch $Summary)) {
              Write-Host $log
              throw "Godot failed: $Options (exit $code)"
            }
            $output | Select-Object -Last 6
          }
          Invoke-GodotChecked -Options @('--import')
          $suites = @('test_runner','test_mvp06','test_mvp07','test_mvp08')
          if (Test-Path 'tests/run_tests.gd') {
            $suites = @('run_tests') + $suites
          } elseif ($env:REQUIRE_TDD -eq 'true') {
            throw 'Missing tests/run_tests.gd'
          } else {
            Write-Warning 'TDD runner absent. Running the four legacy suites only.'
          }
          foreach ($suite in $suites) {
            Write-Host "Running $suite"
            $summary = if ($suite -eq 'run_tests') { 'TDD 通过 [1-9]\d*，失败 0，引擎错误 0' } else { '测试汇总：通过 [1-9]\d* 项，失败 0 项' }
            Invoke-GodotChecked -Options @('--fixed-fps','60','--script',"res://tests/$suite.gd") -Summary $summary
          }

      - name: 导出 Windows x64 并生成校验文件
        if: github.event_name != 'pull_request'
        shell: pwsh
        run: |
          $ErrorActionPreference = 'Stop'
          $out = "$env:RUNNER_TEMP/package"
          New-Item -ItemType Directory -Path $out | Out-Null
          $exe = "$out/ZhutianSystem.exe"
          $log = & $env:GODOT --headless --path . --export-release 'Windows Desktop' $exe 2>&1
          $code = $LASTEXITCODE
          $log | ForEach-Object { Write-Host $_ }
          if ($code -ne 0 -or ($log -match '^\s*(SCRIPT ERROR|ERROR):') -or !(Test-Path $exe)) { throw 'Export failed' }
          if ((Get-Item $exe).Length -eq 0 -or (Test-Path "$out/ZhutianSystem.pck")) { throw 'Expected a single EXE' }
          $hash = (Get-FileHash $exe -Algorithm SHA256).Hash
          "$hash  ZhutianSystem.exe" | Set-Content "$out/SHA256SUMS.txt" -Encoding ascii

      - uses: actions/upload-artifact@v7
        if: github.event_name != 'pull_request'
        with:
          name: Windows-x64-${{ github.sha }}
          path: ${{ runner.temp }}/package/
          if-no-files-found: error
          retention-days: 7
```

## 3. 首次运行与验收

1. 在 **Actions → Windows Build → Run workflow** 选择 `main` 并运行。工作流必须已进入默认分支，操作人需要写入权限。[手动运行说明](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)
2. 确认测试汇总。0.9.0 四组基线为 939、154、105、147 项通过，均为零失败。TDD 首批有 5 个用例。检查有无漏跑、脚本异常和新增警告。测试失败应阻止后续导出。
3. 打开该次运行的 **Summary → Artifacts**，下载 `Windows-x64-<提交 SHA>` 并解压。包内应有 `ZhutianSystem.exe` 和 `SHA256SUMS.txt`。登录后有仓库读取权限即可下载，公开仓库的测试包也可能被其他用户下载。只上传可分发的文件。[下载说明](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)
4. 在解压目录打开 PowerShell，核对文件。校验失败时停止试玩，重新下载并核对运行编号。

```powershell
$expected = ((Get-Content .\SHA256SUMS.txt -First 1) -split '\s+')[0]
if ((Get-FileHash .\ZhutianSystem.exe -Algorithm SHA256).Hash -ne $expected) { throw '校验失败' }
```

5. 用独立 Windows 测试账户启动 EXE，确认主界面、建筑贴图、中文显示及新游戏正常。保持 AI 关闭，测试保存、退出、重新启动和读档。记录提交 SHA、运行链接与试玩结果。通过后即可将此流程用于按需打包。

## 4. 可选，自动测试与打包

手动验收通过后，用下方内容**替换**文件顶部原有的 `on` 段。提交到 `main` 后自动测试和打包，面向 `main` 的 PR 只运行测试，不导出、不发布。保留手动入口。

```yaml
on:
  workflow_dispatch:
  pull_request:
    branches: [main]
  push:
    branches: [main]
```

## 5. 可选，版本标签触发发布草稿

**只在维护者决定启用版本发布后执行。** 示例只用标签命名发布包。合入本地打包工具后，核对 [VERSION](../../VERSION)、`project.godot` 的 `config/version` 和标签中的版本号一致。Windows 预设应启用 `application/modify_resources` 并留空文件版本和产品版本，以继承工程版本。若仍使用原始 0.9.0 预设，先处理残留的 `0.6.0` 和关闭的资源修改选项。发布前核对 Windows 文件属性。

1. 确认只有受信任的发布者能创建或更新 `v*` 标签，且标签指向已审查的提交。按[工作流权限说明](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#permissions)确认仅下方 `draft` 作业可用 `contents: write`。若组织策略禁止，保留前面的下载流程。
2. 完成第 4 步后，用下面这段替换其中的 `push` 段。保留其他触发方式。

```yaml
  push:
    branches: [main]
    tags: ['v*']
```

3. 将下面这段追加到同一 YAML 文件末尾。`draft` 与 `build` 同级，开头保留两个空格。发布作业只下载已通过测试的构建产物，不检出工程或执行游戏。

```yaml
  draft:
    needs: build
    if: github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v')
    runs-on: windows-2025
    permissions:
      contents: write
    steps:
      - uses: actions/download-artifact@v8
        with:
          name: Windows-x64-${{ github.sha }}
          path: package
      - name: 创建未发布的草稿
        shell: pwsh
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          $tag = $env:GITHUB_REF_NAME
          if ($tag -notmatch '^v[0-9]+\.[0-9]+\.[0-9]+$') { throw 'Expected vMAJOR.MINOR.PATCH' }
          $bundle = "ZhutianSystem-$tag-Windows-x64.zip"
          Compress-Archive -Path package/ZhutianSystem.exe,package/SHA256SUMS.txt -DestinationPath $bundle
          gh release create $tag $bundle --repo $env:GITHUB_REPOSITORY --verify-tag --draft --generate-notes --title "诸天系统供应商 $tag"
          if ($LASTEXITCODE -ne 0) { throw 'Draft creation failed' }
```

4. 合入后，在已验收的提交上推送新的正式版本标签。以下仅为示例，先替换版本和提交号，勿复用已有标签。

```powershell
$tag = 'v0.9.1'
$commit = '替换为已验收的完整提交SHA'
if ($commit -notmatch '^[0-9a-f]{40}$') { throw '请先填写已验收的提交 SHA' }
git tag $tag $commit
if ($LASTEXITCODE -ne 0) { throw '创建标签失败' }
git push origin "refs/tags/$tag"
```

5. 打开 **Releases**，确认生成的是 **Draft**。下载附件，按第 3 步复验，再检查更新说明和分发授权。负责人确认后才点击 **Publish release**。如果已有同名草稿，检查原草稿和附件，避免重复创建或覆盖已发布版本。[GitHub CLI 草稿说明](https://cli.github.com/manual/gh_release_create)

## 常见问题与停用

| 现象 | 处理方法 |
| --- | --- |
| 没有 Run workflow 按钮 | 检查工作流路径、默认分支、写入权限、Actions 策略及 `workflow_dispatch`。只收到此文档时还需要执行第 2 步。 |
| 引擎或模板安装失败 | 核对网络、磁盘、官方发布文件和 SHA-256。校验失败应停止，勿跳过校验。 |
| 测试未通过 | 打开失败步骤，从第一条脚本错误或失败断言排查。在项目根目录参照 [AGENTS.md](../../AGENTS.md) 或 [0.8.0 交接文档](handoff-0.8.md) 复跑。原始版本尚无 AGENTS.md 时使用交接文档。 |
| 导出无文件或额外生成 PCK | 检查 [Godot 命令行导出要求](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html)、预设名称、模板安装目录及 `binary_format/embed_pck`。 |
| 草稿返回 403 | 检查标签规则和作业权限。不要把个人令牌写入工作流。测试包仍可从对应运行下载。 |

要暂停自动触发，将 `on` 恢复为第 2 步的手动配置。要完全停用，在 **Actions → Windows Build → … → Disable workflow** 操作。已在运行的任务需单独取消。
