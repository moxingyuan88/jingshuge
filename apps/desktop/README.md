# 净书阁 · Flutter 桌面端

去芜存菁，净字成书

Windows 工作台一次处理一本 TXT、EPUB 或 DOCX。桌面直接加载同目录的 Rust DLL。导入后先核对卷章，打开“清理与导出”逐条查看建议，再另存 EPUB、AZW3、KFX 或 UTF-8 TXT（EPUB/DOCX 输入导出电子书默认保留支持的插图、富样式与脚注链接）。输入文件始终保留。引擎接口、电子书提取范围和打包步骤见[项目说明](../../README.md)。

## 固定分页约定

- 主工作台、卷章、跨卷结果、候选、清理建议和保护词列表保持固定视口。不要用整页 ScrollView 包住页面。窗口尺寸变化时重新计算可容纳的行数，保留当前行的位置。
- 使用 `PagedRows` 的页首、上一页、页码跳转、下一页和末页。清理复核从 Rust 每组取 128 条，另有按组和逐条切换。长原文按可见区域分片，编辑框允许正常的光标移动。
- 允许拖入文件，滚轮和拖动不能让工作台滑走。特别窄或矮的窗口需提示调整尺寸。新增功能需覆盖窄窗、小高度、跨页返回和未提交修改。
- 清理默认保留所有行。空替换仅在采纳后删除整行。保护词和已采纳的选择在复核窗口内有效，没有写入用户偏好。

## 开发验证

在仓库根目录运行下列命令。实际 DLL 测试和三张合成界面图需要有效的本地 Windows 工具链与环境变量。

```powershell
cargo build --locked --release -p jingshuge-engine
$env:JINGSHUGE_ENGINE_DLL = (Resolve-Path 'target/release/jingshuge_engine.dll').Path
$env:FLUTTER_ROOT = Split-Path -Parent (Split-Path -Parent (Get-Command flutter.bat).Source)
$views = (New-Item -ItemType Directory -Path ('target/visuals/' + [guid]::NewGuid().ToString('N'))).FullName
$env:JINGSHUGE_VISUAL_OUTPUT = Join-Path $views 'desktop-workspace.png'
$env:JINGSHUGE_DIAGNOSTIC_VISUAL_OUTPUT = Join-Path $views 'desktop-diagnostics.png'
$env:JINGSHUGE_REVIEW_VISUAL_OUTPUT = Join-Path $views 'desktop-review.png'
Push-Location apps/desktop
try {
  flutter pub get
  if ($LASTEXITCODE) { throw '依赖解析未完成' }
  flutter analyze --no-pub
  if ($LASTEXITCODE) { throw '静态分析失败' }
  flutter test --no-pub --reporter expanded
  if ($LASTEXITCODE) { throw '桌面回归失败' }
} finally {
  Pop-Location
}
```

测试包括导入、卷章与候选分页、缩放窗口、跨组复核、修订保护、白名单、目录章号提示、另存及实际 DLL 读写。组件图不包含真实书稿。
