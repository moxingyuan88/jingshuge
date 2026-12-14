# 架构决策

## 已定方向

Rust workspace 提供纯业务核心。Flutter 提供桌面 UI。CLI 由 Rust 编译并直接调用同一核心。桌面 FFI 是薄适配层，文件对话框、窗口、托盘和系统目录能力由 Flutter 平台层处理。

核心 API 使用明确版本、结构化错误和可序列化数据模型。耗时操作支持进度与取消。导入导出通过文件路径或受控字节流完成，避免把整本大书重复复制到 Dart 堆内存。

## Android 预留

核心 crate 不依赖 Windows 专属 API。平台文件访问和权限放在各平台适配层。当前不安装 Android 工具链、不提交 Android 功能，也不以尚未验证的跨平台兼容为桌面发布前提。

## 待技术验证

- `flutter_rust_bridge` 与当前 Flutter/Rust 稳定版的 Windows 构建和绑定生成。
- CLI 子进程模式与 Flutter FFI 的共存方式。
- 大文件处理时的内存占用、进度推送和取消行为。
- Windows 安装版和免安装版携带 Rust 库及可选 CLI 的方式。

完成验证后记录 ADR，并锁定工具版本。