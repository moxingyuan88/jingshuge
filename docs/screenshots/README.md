# 界面截图

Windows 2.5.1 与 Android 1.7.1 的界面由 Flutter 组件测试渲染，非设备实拍。仅使用合成书稿，不含真实语料或本机路径。

| 文件 | 内容 |
| --- | --- |
| `01-home.png` | 首页（选择文件） |
| `02-outline.png` | 章节分卷 |
| `03-cleanup.png` | 清理正文三栏复核 |
| `04-book-info.png` | 书籍信息与自绘封面（青绿山水 · 天青） |
| `05-layout.png` | 排版与章节预览 |
| `06-export.png` | 导出与封面预览 |
| `07-settings-update.png` | 设置 · 数据与更新（检查更新） |
| `08-dark-cleanup.png` | 深色主题清理正文 |
| `android-home.png` | 安卓快速模式选书 · 丹霞 |
| `android-detail.png` | 安卓详细模式选书（载入书稿后浮现底部导航）· 花信 |
| `android-indigo.png` | 安卓主题设置 · 海上月（深色） |
| `overview.png` | 桌面封面编辑与安卓深色设置的组合图 |

## 重新生成

在 `apps/desktop` 目录下（Windows）：

```powershell
$env:FLUTTER_ROOT = 'C:\path\to\flutter'
$env:JINGSHUGE_DOCS_SHOTS_DIR = "$PWD\..\..\docs\screenshots"
flutter test test/visual_smoke_test.dart
```

未设置 `JINGSHUGE_DOCS_SHOTS_DIR` 时该用例自动跳过；截图只写入指定目录，不进入构建产物或发布包。

在 `apps/android` 下运行以下命令，选取上表中的三张手机图。测试视口为 390 × 800，以两倍像素输出。

```powershell
$env:JSG_THEME_SHOTS = (New-Item -ItemType Directory -Force "$PWD\build\gallery").FullName
flutter test test/theme_gallery_test.dart
```
