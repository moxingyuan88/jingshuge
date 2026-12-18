# Microsoft Visual C++ x64 运行库

净书阁 Windows 便携包随附 Microsoft Visual C++ Redistributable（x64）运行库文件，用于运行 Flutter 桌面程序及其原生插件。常见文件包括：

- `msvcp140.dll`、`msvcp140_1.dll`、`msvcp140_2.dll`、`msvcp140_atomic_wait.dll`、`msvcp140_codecvt_ids.dll`
- `vcruntime140.dll`、`vcruntime140_1.dll`、`vcruntime140_threads.dll`
- `concrt140.dll`、`vccorlib140.dll`

这些文件版权归 Microsoft Corporation 所有，未经修改，从本机安装的 Visual Studio 2022 `VC\Redist\MSVC\<版本>\x64\Microsoft.VC143.CRT` 目录复制（见 `tool/package_windows.ps1` 的 `-CrtDirectory`）。

它们按 Microsoft Visual Studio 许可条款中的可再分发代码条款随本程序分发：

- Microsoft Visual Studio 许可条款：https://visualstudio.microsoft.com/license-terms/
- Visual C++ 再分发说明：https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist

如对再分发条款有疑问，请以 Microsoft 官方文本为准，或改为要求用户自行安装官方 Microsoft Visual C++ Redistributable (x64)。
