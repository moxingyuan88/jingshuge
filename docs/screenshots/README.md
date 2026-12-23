# 界面截图

本目录图片由 `apps/desktop/test/visual_smoke_test.dart` 使用合成书稿数据渲染，不含任何真实语料、书名、作者、正文或本机路径。当前对应 2.4.0。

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

## 重新生成

在 `apps/desktop` 目录下（Windows）：

```powershell
$env:FLUTTER_ROOT = 'C:\path\to\flutter'
$env:JINGSHUGE_DOCS_SHOTS_DIR = "$PWD\..\..\docs\screenshots"
flutter test test/visual_smoke_test.dart
```

未设置 `JINGSHUGE_DOCS_SHOTS_DIR` 时该用例自动跳过；截图只写入指定目录，不进入构建产物或发布包。

