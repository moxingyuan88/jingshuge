# Android 共享引擎构建

## 本机环境

2026-12-15 在 Windows x64 上通过 `flutter config` 写入本机已有的 Android SDK、JDK 21 和 Android Studio 路径，并启用 Android 支持。本轮还补装了 Android NDK r28c 和 Rust 的 `aarch64-linux-android`、`x86_64-linux-android` 两个目标。原生库最低编译目标为 Android API 24。构建脚本只交叉编译 Rust 共享引擎，独立测试脚本在临时模拟器中验证原生加载。两个脚本均不持久修改上述配置。

| 组件 | 本机版本及用途 |
| --- | --- |
| Rust / Cargo | 1.100.1，宿主 `stable-x86_64-pc-windows-msvc` |
| Rust Android 目标 | `aarch64-linux-android` 与 `x86_64-linux-android` 的标准库已安装 |
| Android NDK | r28c，`28.2.13676358`，Clang 和 LLVM 19.0.1 |
| SDK | Command-line Tools 24.0，Platform-Tools 37.0.3，Platforms 37.0 与 37.2，Build-Tools 36.0.0 与 37.0.0 |
| 模拟器 | Android Emulator 37.3.10，WHPX 硬件加速，Android 16 Google Play x86_64 系统镜像修订版 7 |
| JDK | Microsoft OpenJDK 21.0.13.1 LTS |
| Flutter / Dart | 3.50.3 / 3.14.3，flutter_rust_bridge 2.13.0 |

SDK 和 JDK 的本机位置示例为 `D:\Android\Sdk` 和 `D:\Android\jdk-21`。脚本优先使用显式的 `-SdkRoot`，其次依次读取当前进程的 `ANDROID_HOME`、`ANDROID_SDK_ROOT`，再读取同名用户级变量。旧终端即使未继承新环境，也能找到用户级配置。NDK 从 SDK 下的 `ndk/<版本>` 查找。原生构建不调用 Java、Flutter、Gradle 或 adb。

可在 PowerShell 中只读检查用户配置和当前 Rust 目标。

```powershell
[Environment]::GetEnvironmentVariable("ANDROID_HOME", "User")
[Environment]::GetEnvironmentVariable("ANDROID_SDK_ROOT", "User")
[Environment]::GetEnvironmentVariable("JAVA_HOME", "User")
rustup show active-toolchain
rustup target list --installed
rustc --version
cargo --version
```

## 复跑

从新仓库根目录用 PowerShell 执行。默认同时生成两种 ABI 的 Release 共享库，Cargo 按现有锁文件构建。依赖缓存齐全时可完全离线复跑。

```powershell
./tool/build_android_engine.ps1 -Offline
Get-Content -LiteralPath target/android-engine/api24/verification.json -Raw -Encoding UTF8
```

也可以显式传入 SDK 目录、NDK 版本及原生最低 API。

```powershell
./tool/build_android_engine.ps1 -SdkRoot "D:\Android\Sdk" -NdkVersion "28.2.13676358" -ApiLevel 24
```

本机 NDK 的平台元数据上限为 API 35，脚本接受 24 至 35。这是原生库链接时选择的 Android API，应用的 `compileSdk` 和 `targetSdk` 另行配置。若仅缺 Cargo 缓存，可在有网络时运行 `cargo fetch --locked --target aarch64-linux-android --target x86_64-linux-android` 后重试。脚本不会安装 SDK、修改 rustup 默认目标或改写 Cargo 配置。

构建时脚本临时设置目标专用的 Clang、归档器和链接参数，清除优先级更高的全局 Rust 编译参数在本进程中的影响。退出时恢复原值和工作目录，包括原本未定义的变量。PowerShell 7.5 及以后版本须区分不存在的变量和空字符串，否则空的 `CARGO_ENCODED_RUSTFLAGS` 会覆盖目标参数。

## 输出及静态验证

默认根目录为 Git 忽略的 `target/android-engine/api24/`，更换 API 后使用对应的 `api<级别>` 目录。该目录内 `cargo/` 存放独立构建缓存。两个 ABI 都通过验证后，脚本复制共享库至 `jniLibs/` 并复核散列。每次成功运行都会更新同目录的 `verification.json`，其中有实际版本、架构、各加载段对齐值、动态依赖、已验符号、文件长度和 SHA-256。若本次报错，不要把已有报告当作本次成功结果。

| ABI | 相对输出路径 | 本次字节数 | ELF 机器码 |
| --- | --- | ---: | ---: |
| arm64-v8a | `jniLibs/arm64-v8a/libjingshuge_engine.so` | 3,225,112 | 183 |
| x86_64 | `jniLibs/x86_64/libjingshuge_engine.so` | 3,496,504 | 62 |

2026-12-15 加入清理前后的卷章保护并冻结引擎源码后重新离线构建，以下 SHA-256 已分别与 Cargo 产物和 `jniLibs` 副本核对。

- arm64-v8a　`dd261432f98286f4e2854b24a7f3eee673f4a138040885bf4d6387cd3ab0bb02`
- x86_64　`789096ee5de737c7a572bfe94f8add2390b7d9a28695153c32098c5929855969`

本次离线构建完成，两个文件均通过以下检查。

- 读取 ELF 文件头，确认小端 ELF64、共享对象类型及对应的 AArch64 或 x86-64 机器码。
- 使用 NDK 的 `llvm-readelf` 验证 Android API 24 标记和 `libjingshuge_engine.so` 的 SONAME。两份库的动态依赖均为 `libdl.so`、`libm.so` 和 `libc.so`。
- 链接器的最大与通用页大小设为 16 KiB。每份库均有 4 个 `PT_LOAD` 段，对齐值均为 16,384 字节，文件偏移和虚拟地址对对齐值取模的结果一致。
- 使用 `llvm-nm --dynamic --defined-only` 验证 11 个 Flutter Rust Bridge 所需的导出函数，涵盖 Dart 初始化、内容散列、同步与异步分发、缓冲区、回调和资源释放。

还在独立 PowerShell 进程中核对了正常构建和人为触发 Cargo 配置错误两条路径。退出后 21 项环境变量与原值一致，工作目录恢复。API 23 与本机 NDK 不支持的 API 36 均被拒绝。

## 在临时 Android 模拟器中加载引擎

先完成上述 API 24 双架构构建，再在 Windows 的 PowerShell 7.4 或更高版本运行以下命令。需要可用的硬件加速、Android Emulator、Platform-Tools 和已配置的 `medium_phone`。脚本通过进程或用户变量 `ANDROID_AVD_HOME` 查找配置，也接受 `-AvdHome` 和 `-SdkRoot`。

```powershell
./tool/test_android_engine.ps1
Get-Content -LiteralPath target/android-engine/api24/smoke/result.json -Raw -Encoding UTF8
```

测试复用 `medium_phone` 配置所指向的 Android 16（API 36）Google Play x86_64 系统镜像。它在临时目录新建空白 AVD，以 `-no-window -read-only -no-snapshot` 冷启动，禁用音频、摄像头与使用统计。已有模拟器运行时脚本会退出。测试不启动原 AVD，不复制其用户数据或快照，运行前后比较原件的文件名、大小与修改时间。

脚本为 adb 启动单独的本机服务，用随机生成的 USB 序列号过滤器排除实体设备，关闭无线自动连接和默认模拟器端口扫描。它核对无界面子进程与本机监听端口归属，所有设备命令都指定该实例的序列号。确认系统属性、ABI、版本和本机连接后，脚本只向本次创建的 `/data/local/tmp/jsg_<随机标识>/` 传入两个文件。结束时仅关闭自己启动的进程、移除本次临时目录并检查已有 adb 服务是否仍在运行。

NDK 用 API 24 编译 `tool/android_engine_probe.c`。脚本对照静态报告核验宿主与模拟器中共享库的 SHA-256。探针使用 `dlopen(RTLD_NOW | RTLD_LOCAL)` 加载共享库，逐项调用 `dlsym`，再调用无需 Dart 运行时的 `frb_get_rust_content_hash()`，与 `crates/engine/src/frb_generated.rs` 中的生成常量比对。当前 Flutter Rust Bridge 使用 Dart FFI，加载过程无需 Java 虚拟机或 `JNI_OnLoad`。

### 2026-12-15 验证结果

本次在 API 36、x86_64、4,096 字节内存页上加载成功。模拟器内的引擎 SHA-256 为 `789096ee5de737c7a572bfe94f8add2390b7d9a28695153c32098c5929855969`，与加入卷章保护后构建的 x86_64 共享库一致。11 个导出函数全部解析成功，实际调用所得内容散列为 `-1727665264`，与生成代码相符。测试文件、临时 AVD 和本次进程已清理，原 AVD 用户数据及快照元数据保持一致，既有 adb 服务仍在运行。成功时才会写入 `smoke/result.json`，复跑应同时确认脚本退出成功，且报告中的共享库散列对应本次构建。

## 后续验收

本轮覆盖两个 ABI 的交叉编译、静态格式和 x86_64 模拟器中的原生加载。ARM64 尚未动态验证，尚未生成 APK 或 AAB，也没有运行 Android 端 Dart FFI、应用界面或真机测试。后续需要接入 Android 文件选择、内容 URI 读写、输出保护和取消，核验 APK 中各原生库的打包对齐、实际加载及 16 KiB 页设备运行情况。仅凭两份 ELF 的段对齐和 4 KiB 页模拟器上的加载结果不能证明完整应用兼容 16 KiB 页。
