extends RefCounted
## 仅 Windows 当前用户可解密。地址作为附加熵，修改配置中的地址不能转移已保存的密钥。
## 命令固定，地址与密钥只通过匿名管道传输。失败时绝不回退到明文文件。
const SCRIPT := """
$ErrorActionPreference = 'Stop'
try {
    Add-Type -AssemblyName System.Security
    $op = [Console]::ReadLine()
    $salt = [Convert]::FromBase64String([Console]::ReadLine())
    $data = [Convert]::FromBase64String([Console]::ReadLine())
    if ($op -eq 'save') {
        $result = [Security.Cryptography.ProtectedData]::Protect($data, $salt, 'CurrentUser')
    } else {
        $result = [Security.Cryptography.ProtectedData]::Unprotect($data, $salt, 'CurrentUser')
    }
    [Console]::WriteLine([Convert]::ToBase64String($result))
} catch {
    [Console]::WriteLine('')
}
"""

static func _run(op: String, url: String, data: String) -> String:
	if OS.get_name() != "Windows" or data.is_empty() or data.length() > 3072 or url.length() > 360:
		return ""
	var exe := OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
	var proc := OS.execute_with_pipe(exe, ["-NoLogo", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", SCRIPT])
	if not proc.has("stdio"):
		return ""
	var pipe: FileAccess = proc.stdio
	pipe.store_line(op)
	pipe.store_line(Marshalls.utf8_to_base64("ZhutianSystem|" + url))
	pipe.store_line(data)
	var result := pipe.get_line().strip_edges()
	pipe.close()
	return result

static func protect(url: String, key: String) -> String:
	return _run("save", url, Marshalls.utf8_to_base64(key))

static func unprotect(url: String, blob: String) -> String:
	var result := _run("load", url, blob)
	return Marshalls.base64_to_utf8(result) if result != "" else ""
