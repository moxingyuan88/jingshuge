// 净书阁 · Tauri 后端
// 只做三件事：读写文件、用 boko 库转格式、维护历史与配置。
// 解析算法在前端 engine.js（Chromium 渲染进程），这里不重复实现。

// 发布版用 Windows 图形子系统，不弹黑色控制台窗口。
// 少了这一行，exe 会被编译成控制台程序：用户会看到一个多余的黑窗口，
// 而且关掉它程序就跟着退出。调试版（cargo build 不带 --release）保留控制台便于看日志。
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use boko::{Book, Format};
use serde::{Deserialize, Serialize};
use tauri::Manager;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const APP_NAME: &str = "净书阁";
// 版本号不再手写：跟 Cargo.toml 的 package.version 走（编译期定值）。
// 真值在 源码/version.json，`node 源码/tools/version.mjs --set x.y.z` 会一起改。
const VERSION: &str = env!("CARGO_PKG_VERSION");

/// 输出目录的名字（实测 2026-12-08 要求：默认放到桌面，文件夹仍叫「电子书」）。
/// 旧位置（0.1 的 D:\重排工具输出、0.2–0.6.10 的 D:\电子书）**直接弃用**：
/// 不搬文件、不建旧目录、不留兼容分支 —— 配置里若还写着旧位置，一律按桌面算。
const OLD_DIR_NAME: &str = "重排工具输出";
const NEW_DIR_NAME: &str = "电子书";

// ------------------------------------------------------------ 数据结构

#[derive(Serialize, Deserialize, Clone)]
struct Config {
    #[serde(rename = "outDir")]
    out_dir: String,
    fmt: String,
}

/// 成品验收的结论摘要（T5）。明细几十项另存 `配置目录\reports\<id>.json`，
/// 历史里只留这几行 —— 否则 history.json 会被撑到几百 KB，每次读写都变慢。
#[derive(Serialize, Deserialize, Clone, Default)]
struct VerifySum {
    #[serde(default)]
    ok: bool,
    /// 一句话摘要，例如「通过（2 条提醒）」「发现 1 个问题」
    #[serde(default)]
    summary: String,
    /// 检查项总数
    #[serde(default)]
    items: u32,
    #[serde(default)]
    failed: u32,
    #[serde(default)]
    warn: u32,
    #[serde(default)]
    time: u64,
    /// 明细文件名（reports 目录下），空串表示明细没写成功
    #[serde(default)]
    report: String,
}

/// 书籍元数据六项（T5）。与前端第 4 步填的一致；全是空就不写这个字段。
#[derive(Serialize, Deserialize, Clone, Default)]
struct MetaInfo {
    #[serde(default)]
    translator: String,
    #[serde(default)]
    publisher: String,
    #[serde(default)]
    isbn: String,
    #[serde(default)]
    subjects: Vec<String>,
    #[serde(default)]
    language: String,
    #[serde(default)]
    description: String,
}

impl MetaInfo {
    fn is_empty(&self) -> bool {
        self.translator.trim().is_empty()
            && self.publisher.trim().is_empty()
            && self.isbn.trim().is_empty()
            && self.subjects.is_empty()
            && (self.language.trim().is_empty() || self.language == "zh-CN")
            && self.description.trim().is_empty()
    }
}

#[derive(Serialize, Deserialize, Clone)]
struct HistRec {
    id: String,
    title: String,
    author: String,
    fmt: String,
    path: String,
    size: u64,
    time: u64,
    chapters: u32,
    volumes: u32,
    #[serde(rename = "srcName", default)]
    src_name: String,
    #[serde(rename = "hasCover", default)]
    has_cover: bool,
    /// 本次导出是否因为重名被自动改名
    #[serde(default)]
    renamed: bool,
    /// 成品结构验收结论（T5）。0.6.6 及以前的历史没有这个字段，旧文件照样能读。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    verify: Option<VerifySum>,
    /// 元数据六项（T5），同样可缺省
    #[serde(default, skip_serializing_if = "Option::is_none")]
    meta: Option<MetaInfo>,
}

#[derive(Serialize)]
struct HistItem {
    #[serde(flatten)]
    rec: HistRec,
    exists: bool,
}

#[derive(Serialize)]
struct EnvInfo {
    #[serde(rename = "appName")]
    app_name: String,
    version: String,
    #[serde(rename = "outDir")]
    out_dir: String,
    #[serde(rename = "defaultOutDir")]
    default_out_dir: String,
    fmt: String,
    drive: String,
    boko: bool,
    platform: String,
}

#[derive(Deserialize)]
struct ExportReq {
    title: String,
    #[serde(default)]
    author: String,
    fmt: String,
    #[serde(rename = "outDir")]
    out_dir: Option<String>,
    /// 前端已打包好的 EPUB（base64）
    epub: String,
    #[serde(default)]
    chapters: u32,
    #[serde(default)]
    volumes: u32,
    #[serde(rename = "srcName", default)]
    src_name: String,
    #[serde(rename = "hasCover", default)]
    has_cover: bool,
    /// 本次导出是否因为重名被自动改名
    #[serde(default)]
    renamed: bool,
    /// 前端做好的成品结构验收结果（整份对象）。结论进历史，明细落 reports\<id>.json。
    /// 0.6.7 起不再写「书名.验收.txt」侧车。
    #[serde(default)]
    verify: Option<serde_json::Value>,
    /// 元数据六项（译者/出版社/ISBN/分类/语言/简介）
    #[serde(default)]
    meta: Option<MetaInfo>,
}

// ------------------------------------------------------------ 路径与配置

fn has_drive(d: &str) -> bool {
    Path::new(&format!("{}\\", d)).exists()
}

/// 桌面目录。优先问 Windows 的「已知文件夹」（OneDrive 重定向也能拿到真实位置），
/// 拿不到再退回 %USERPROFILE%\Desktop。
fn desktop_dir(app: &tauri::AppHandle) -> PathBuf {
    if let Ok(d) = app.path().desktop_dir() {
        return d;
    }
    let home = std::env::var("USERPROFILE")
        .or_else(|_| std::env::var("HOME"))
        .unwrap_or_default();
    PathBuf::from(home).join("Desktop")
}

/// 默认输出目录：桌面\电子书（0.6.11 起。实测 2026-12-08 要求从 D 盘改到桌面）
fn default_out_dir(app: &tauri::AppHandle) -> String {
    default_out_dir_at(&desktop_dir(app))
}

/// 纯函数版本，便于单元测试（不依赖 Tauri 运行时）
fn default_out_dir_at(desktop: &Path) -> String {
    desktop.join(NEW_DIR_NAME).to_string_lossy().to_string()
}

/// 这个输出位置是否已弃用（旧默认值）：
///   0.1 的 D:\重排工具输出 / C:\重排工具输出
///   0.2–0.6.10 的 D:\电子书 / C:\电子书
/// 命中就直接改用桌面；用户自己挑的目录（D:\我的书）不受影响。
fn is_deprecated_out_dir(p: &str) -> bool {
    let t = p.trim_end_matches(['\\', '/']);
    [OLD_DIR_NAME, NEW_DIR_NAME].iter().any(|name| {
        t == format!("D:\\{}", name) || t == format!("C:\\{}", name)
    })
}

fn conf_dir() -> Result<PathBuf, String> {
    let home = std::env::var("USERPROFILE")
        .or_else(|_| std::env::var("HOME"))
        .map_err(|_| "找不到用户目录".to_string())?;
    let p = PathBuf::from(home).join(".jingshuge");
    fs::create_dir_all(&p).map_err(|e| format!("创建配置目录失败：{}", e))?;
    Ok(p)
}

fn read_config(app: &tauri::AppHandle) -> Config {
    let def = Config {
        out_dir: default_out_dir(app),
        fmt: "epub".into(),
    };
    let p = match conf_dir() {
        Ok(d) => d.join("config.json"),
        Err(_) => return def,
    };
    let mut c = fs::read_to_string(p)
        .ok()
        .and_then(|s| serde_json::from_str::<Config>(&s).ok())
        .unwrap_or(def);
    // 旧输出位置已弃用：读到就换成桌面，不搬文件、不提示；用户自选目录不动。
    if is_deprecated_out_dir(&c.out_dir) {
        c.out_dir = default_out_dir(app);
        let _ = write_config(&c);
    }
    c
}

/// 原子写：先写同目录的临时文件，再 rename 覆盖（Windows 上 `fs::rename` 走
/// `MoveFileEx(MOVEFILE_REPLACE_EXISTING)`，是原子的）。
///
/// 为什么不能直接 `fs::write`（审计 M4）：写一半被杀 / 断电会留下截断的 JSON，
/// 下次读就是「解析失败」—— 历史整份丢、配置回落默认值。
fn atomic_write(path: &Path, body: &str) -> Result<(), String> {
    let dir = path
        .parent()
        .ok_or_else(|| format!("路径没有上级目录：{}", path.display()))?;
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_else(|| "jsh".into());
    let tmp = dir.join(format!(".{}.jsh-w-{}", name, gen_id()));
    fs::write(&tmp, body).map_err(|e| {
        let _ = fs::remove_file(&tmp);
        format!("写临时文件失败：{}（{}）", e, tmp.display())
    })?;
    match fs::rename(&tmp, path) {
        Ok(()) => Ok(()),
        Err(e) => {
            let _ = fs::remove_file(&tmp);
            Err(format!("写盘失败：{}（{}）", e, path.display()))
        }
    }
}

/// 历史 / 配置的跨进程锁：`history.lock` 用 `create_new` 抢。
///
/// 为什么需要（审计 M4）：界面和命令行默认写同一个 `~/.jingshuge/history.json`，
/// 「读-改-写」不加锁，两边同时导出就会互相覆盖（丢一条记录）。
/// 抢不到就等 20ms 重试，最多等 3 秒；超过 3 秒当没锁也能写 —— 宁可少一层保护，也不让导出卡死。
/// 锁文件 10 秒没动静视为残留（进程被杀），删掉重抢。
fn with_conf_lock<T>(dir: &Path, f: impl FnOnce() -> T) -> T {
    let lock = dir.join("history.lock");
    let start = Instant::now();
    loop {
        match fs::OpenOptions::new().write(true).create_new(true).open(&lock) {
            Ok(_) => break,
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
                let stale = fs::metadata(&lock)
                    .and_then(|m| m.modified())
                    .ok()
                    .and_then(|t| t.elapsed().ok())
                    .map(|d| d.as_secs() >= 10)
                    .unwrap_or(false);
                if stale {
                    let _ = fs::remove_file(&lock);
                    continue;
                }
                if start.elapsed() >= Duration::from_secs(3) {
                    break; // 放弃加锁，照常写：导出不该被一把破锁挡住
                }
                std::thread::sleep(Duration::from_millis(20));
            }
            Err(_) => break,
        }
    }
    let out = f();
    let _ = fs::remove_file(&lock);
    out
}

fn write_config(c: &Config) -> Result<(), String> {
    let p = conf_dir()?.join("config.json");
    let s = serde_json::to_string_pretty(c).map_err(|e| e.to_string())?;
    atomic_write(&p, &s)
}

/// 读历史。**解析失败先备份再当空**（审计 M4）：
/// 老代码 `unwrap_or_default()` 会把损坏的 history.json 当空数组，紧接着导出又把它写回去 ——
/// 用户几百条记录就这么没了，而且原文件还没了。现在把坏文件改名成
/// `history.json.bad-<毫秒>` 留在原地，用户至少还能手动捞。
fn read_history_at(dir: &Path) -> Vec<HistRec> {
    let p = dir.join("history.json");
    let s = match fs::read_to_string(&p) {
        Ok(s) => s,
        Err(_) => return vec![],
    };
    if s.trim().is_empty() {
        return vec![]; // 空文件不算坏，别每天备份一个空壳
    }
    match serde_json::from_str::<Vec<HistRec>>(&s) {
        Ok(v) => v,
        Err(_) => {
            let bad = dir.join(format!("history.json.bad-{}", now_ms()));
            let _ = fs::rename(&p, &bad);
            vec![]
        }
    }
}

fn write_history_at(dir: &Path, h: &[HistRec]) -> Result<(), String> {
    fs::create_dir_all(dir).map_err(|e| format!("创建配置目录失败：{}", e))?;
    let s = serde_json::to_string_pretty(h).map_err(|e| e.to_string())?;
    atomic_write(&dir.join("history.json"), &s)
}

fn read_history() -> Vec<HistRec> {
    match conf_dir() {
        Ok(d) => read_history_at(&d),
        Err(_) => vec![],
    }
}

fn write_history(h: &[HistRec]) -> Result<(), String> {
    write_history_at(&conf_dir()?, h)
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// 历史记录 id：毫秒时间 + 进程号 + 进程内序号。
/// 序号是后补的 —— 一次批量导出可能在同毫秒内连写两条，光靠时间和进程号会撞 id，
/// 撞了之后 reports\<id>.json 会互相覆盖、删记录也会删错。
fn gen_id() -> String {
    static SEQ: AtomicU32 = AtomicU32::new(0);
    let n = SEQ.fetch_add(1, Ordering::Relaxed);
    format!("{:x}{:x}{:x}", now_ms(), std::process::id() as u64, n)
}

/// 验收明细目录：配置目录\reports\（T5：明细不进历史，免得 history.json 变胖）
fn reports_dir() -> Result<PathBuf, String> {
    let d = conf_dir()?.join("reports");
    fs::create_dir_all(&d).map_err(|e| format!("创建验收明细目录失败：{}", e))?;
    Ok(d)
}

/// 从整份验收结果里抠出摘要。
/// 验收结果由前端 epub-check.js 产出，字段是中文（摘要 / 检查 / 失败数 / 警告数），
/// 这里只读不改，明细全文原样另存。
fn verify_summary(v: &serde_json::Value, id: &str) -> VerifySum {
    let s = |k: &str| v.get(k).and_then(|x| x.as_str()).unwrap_or("").to_string();
    let n = |k: &str| v.get(k).and_then(|x| x.as_u64()).unwrap_or(0) as u32;
    let items = v
        .get("检查")
        .and_then(|x| x.as_array())
        .map(|a| a.len() as u32)
        .unwrap_or(0);

    // 明细全文另存；写不进去只影响「查看明细」，不影响验收结论本身
    let mut report = String::new();
    if let Ok(dir) = reports_dir() {
        let name = format!("{}.json", id);
        if fs::write(dir.join(&name), serde_json::to_string_pretty(v).unwrap_or_default()).is_ok() {
            report = name;
        }
    }

    VerifySum {
        ok: v.get("ok").and_then(|x| x.as_bool()).unwrap_or(false),
        summary: s("摘要"),
        items,
        failed: n("失败数"),
        warn: n("警告数"),
        time: now_ms(),
        report,
    }
}

/// 文件名安全化：去掉 Windows 非法字符
fn safe_name(s: &str) -> String {
    let bad = ['\\', '/', ':', '*', '?', '"', '<', '>', '|'];
    let t: String = s
        .chars()
        .map(|c| if bad.contains(&c) { '_' } else { c })
        .collect();
    let t = t.trim().to_string();
    if t.is_empty() { "未命名".into() } else { t }
}

/// 占名结果：路径 + **这个空占位是不是我建的**。
///
/// 为什么要带 owned：`create_new` 失败时如果只是「权限不够 / 目录不可写」，
/// 返回的路径上**没有**我的占位文件 —— 之后 rename 一失败就去删它，
/// 删掉的是别人的文件（审计 M2）。现在只有 owned=true 才允许清理。
#[derive(Debug)]
struct Claim {
    path: PathBuf,
    owned: bool,
}

/// 生成不与现有文件冲突的路径：书名.ext → 书名(2).ext → 书名(3).ext …
/// 2026-12-07：改用 create_new 原子占名。原来只用 exists() 看一眼，两个进程会同时
/// 判「不存在」选同一个名字，后写的覆盖先写的（全量测试 M2，与 CLI claimPath 同一修法）。
/// create_new 是操作系统级原子操作：文件已存在就报错，只有一个进程能占到名字。
/// 占名会创建一个 0 字节占位文件 —— 0.6.8 起不再往里直接写内容（那会留半截），
/// 而是内容先写到 temp_sibling，最后由 commit_temp 用 rename 一次性覆盖这个占位。
///
/// 2026-12-11（审计 M2）：**非「已存在」的错误一律报错**，不再「先把名字返回去、让后面那步去报」。
/// 那种写法在 Windows 共享冲突 / 权限错误下会拿到一个自己没占住的名字，后面 rename 失败时
/// 清理逻辑就会删掉别人放在那儿的文件。CLI 的 claimPath 一直是直接抛错的，这次两端对齐。
fn claim_path(dir: &str, stem: &str, ext: &str) -> Result<Claim, String> {
    for n in 1..=9999 {
        let name = if n == 1 {
            format!("{}.{}", stem, ext)
        } else {
            format!("{}({}).{}", stem, n, ext)
        };
        let p = PathBuf::from(dir).join(name);
        match fs::OpenOptions::new().write(true).create_new(true).open(&p) {
            Ok(f) => {
                drop(f); // 只要那个 0 字节占位，句柄立刻放掉（Windows 上手不松就删不掉）
                return Ok(Claim { path: p, owned: true });
            }
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(e) => {
                return Err(format!(
                    "没法在输出目录里占名（{}）：{}",
                    p.display(),
                    e
                ))
            }
        }
    }
    // 极端情况：退回带时间戳的名字，同样必须确认占住了才返回
    let p = PathBuf::from(dir).join(format!("{}_{}.{}", stem, now_ms(), ext));
    match fs::OpenOptions::new().write(true).create_new(true).open(&p) {
        Ok(f) => {
            drop(f);
            Ok(Claim { path: p, owned: true })
        }
        Err(e) => Err(format!(
            "没法在输出目录里占名（{}）：{}",
            p.display(),
            e
        )),
    }
}

/// 成品的临时名：必须落在**输出目录**里（同目录 = 同一个卷，rename 才是原子的），
/// 并且以点开头 + 带 `.jsh-tmp-` 标记 —— 占名候选是「书名.epub」「书名(2).epub」，
/// 绝不会撞上一个临时文件。
fn temp_sibling(dir: &str, stem: &str, ext: &str) -> PathBuf {
    PathBuf::from(dir).join(format!(".{}.{}.jsh-tmp-{}", stem, ext, gen_id()))
}

/// 把临时文件提交成正式名字：先原子占名（防跨进程撞同一个名字），紧接着 rename 覆盖占位。
/// rename 是原子的，所以正式名字上要么没有文件、要么是一份完整的成品 —— 断电 / 杀进程
/// 都不会在书库里留下打不开的半截 .epub。
fn commit_temp(tmp: &Path, dir: &str, stem: &str, ext: &str) -> Result<PathBuf, String> {
    let claim = claim_path(dir, stem, ext)?;
    match fs::rename(tmp, &claim.path) {
        Ok(()) => Ok(claim.path),
        Err(e) => {
            // 只清**自己建的**那个 0 字节空壳；不是自己建的一律不碰（审计 M2）
            if claim.owned {
                let _ = fs::remove_file(&claim.path);
            }
            // 临时成品也清掉：名字带随机串，留着用户也认不出、下次导出还要等一小时才被扫走
            let _ = fs::remove_file(tmp);
            Err(format!("写出成品失败（目标可能正被别的程序打开）：{}", e))
        }
    }
}

/// 清掉上次被强杀留下的临时成品（点开头、带 `.jsh-tmp-` 的文件）。
/// 只删一小时以前的：同一时刻另一个进程正在写的临时文件不能动。
fn sweep_temps(dir: &str) {
    let rd = match fs::read_dir(dir) {
        Ok(r) => r,
        Err(_) => return,
    };
    let cutoff = SystemTime::now()
        .checked_sub(std::time::Duration::from_secs(3600))
        .unwrap_or(UNIX_EPOCH);
    for e in rd.flatten() {
        let name = e.file_name().to_string_lossy().to_string();
        if !name.starts_with('.') || !name.contains(".jsh-tmp-") {
            continue;
        }
        let old = e
            .metadata()
            .and_then(|m| m.modified())
            .map(|t| t < cutoff)
            .unwrap_or(false);
        if old {
            let _ = fs::remove_file(e.path());
        }
    }
}

fn ensure_dir(p: &str) -> Result<(), String> {
    fs::create_dir_all(p).map_err(|e| format!("创建目录失败 {}：{}", p, e))
}

/// 简单 base64 解码（避免引入额外依赖）
fn b64_decode(s: &str) -> Result<Vec<u8>, String> {
    let mut out = Vec::with_capacity(s.len() / 4 * 3);
    let mut buf: u32 = 0;
    let mut bits = 0;
    for c in s.bytes() {
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            b'=' | b'\n' | b'\r' | b' ' | b'\t' => continue,
            _ => return Err("base64 含非法字符".into()),
        };
        buf = (buf << 6) | v as u32;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((buf >> bits) as u8);
            buf &= (1 << bits) - 1;
        }
    }
    Ok(out)
}

// ------------------------------------------------------------ 命令

#[tauri::command]
fn env_info(app: tauri::AppHandle) -> EnvInfo {
    let c = read_config(&app);
    let _ = ensure_dir(&c.out_dir);
    EnvInfo {
        app_name: APP_NAME.into(),
        version: VERSION.into(),
        out_dir: c.out_dir.clone(),
        default_out_dir: default_out_dir(&app),
        fmt: c.fmt,
        drive: if has_drive("D:") { "D:".into() } else { "C:".into() },
        boko: true, // 内核已编译进本程序
        platform: std::env::consts::OS.into(),
    }
}

#[tauri::command]
fn read_text_file(path: String) -> Result<String, String> {
    fs::read_to_string(&path).map_err(|e| format!("读取失败：{}", e))
}

#[tauri::command]
fn export_book(app: tauri::AppHandle, req: ExportReq) -> Result<HistRec, String> {
    let cfg = read_config(&app);
    let out_dir = req.out_dir.unwrap_or(cfg.out_dir);
    ensure_dir(&out_dir)?;

    let fmt = req.fmt.to_lowercase();
    let title = safe_name(&req.title);
    // 上次被强杀留下的临时成品，顺手清掉（只管一小时以前的，见 sweep_temps）
    sweep_temps(&out_dir);

    // 1) 前端给的 EPUB 先落到输出目录里的临时名。
    //    落在输出目录（而不是系统临时目录）是关键：同卷才能 rename，跨卷 rename 会失败。
    let bytes = b64_decode(&req.epub)?;
    let tmp_epub = temp_sibling(&out_dir, &title, "epub");
    fs::write(&tmp_epub, &bytes).map_err(|e| format!("写临时文件失败：{}", e))?;

    // 2) EPUB 直接提交；其余用 boko 转到另一个临时名，转完再提交。
    //    两步都写完才 rename，所以正式名字上永远不会出现半截文件（0.6.8，T6）。
    let committed = (|| -> Result<PathBuf, String> {
        if fmt == "epub" {
            return commit_temp(&tmp_epub, &out_dir, &title, &fmt);
        }
        let book = Book::open(&tmp_epub).map_err(|e| format!("打开 EPUB 失败：{}", e))?;
        let target = match fmt.as_str() {
            "azw3" => Format::Azw3,
            "kfx" => Format::Kfx,
            "mobi" => return Err("MOBI 不支持输出，请改用 AZW3 或 KFX".into()),
            other => return Err(format!("不支持的格式：{}", other)),
        };
        let tmp_out = temp_sibling(&out_dir, &title, &fmt);
        let mut out = fs::File::create(&tmp_out).map_err(|e| format!("创建输出失败：{}", e))?;
        if let Err(e) = book.export(target, &mut out) {
            drop(out); // Windows 上句柄没关掉就删不掉
            let _ = fs::remove_file(&tmp_out);
            return Err(format!("内核转换失败：{}", e));
        }
        // 转换器可能还在缓冲区里，先释放句柄再 rename
        drop(out);
        commit_temp(&tmp_out, &out_dir, &title, &fmt)
    })();

    // 中间那份 EPUB 无论成败都得删（fmt == "epub" 时它已经被 rename 走了，这里是空操作）
    let _ = fs::remove_file(&tmp_epub);

    let final_path = committed?;
    let renamed = !final_path
        .file_name()
        .map(|f| f.to_string_lossy() == format!("{}.{}", title, fmt))
        .unwrap_or(false);

    let size = fs::metadata(&final_path).map(|m| m.len()).unwrap_or(0);

    // 验收结论进历史（T5）。0.6.6 及以前是在成品旁边写一份「书名.验收.txt」，
    // 用户导出十本书就有十个侧车文件，混在书库里很碍眼；现在结论进历史、明细进配置目录。
    let id = gen_id();
    let verify = req
        .verify
        .as_ref()
        .filter(|v| !v.is_null())
        .map(|v| verify_summary(v, &id));
    let meta = req.meta.filter(|m| !m.is_empty());

    let rec = HistRec {
        id,
        title: req.title.clone(),
        author: req.author,
        fmt: fmt.clone(),
        path: final_path.to_string_lossy().to_string(),
        size,
        time: now_ms(),
        chapters: req.chapters,
        volumes: req.volumes,
        src_name: req.src_name,
        has_cover: req.has_cover,
        renamed,
        verify,
        meta,
    };

    // 读-改-写要跨进程加锁：界面和命令行写的是同一个 history.json（审计 M4）
    let dir = conf_dir()?;
    let rec_out = with_conf_lock(&dir, || -> Result<HistRec, String> {
        let mut h = read_history_at(&dir);
        h.insert(0, rec.clone());
        // 超出的老记录连它们的验收明细一起清掉，别留一堆没人认领的 json
        if h.len() > 500 {
            for dropped in h.split_off(500) {
                remove_report(&dropped.id);
            }
        }
        write_history_at(&dir, &h)?;
        Ok(rec.clone())
    });

    rec_out
}

/// 删掉某条记录的验收明细（没有就什么也不做）
fn remove_report(id: &str) {
    if let Ok(dir) = reports_dir() {
        let _ = fs::remove_file(dir.join(format!("{}.json", report_id(id))));
    }
}

/// id 只留字母数字：它是从旧 history.json 里读出来的，不能直接拼进路径
fn report_id(id: &str) -> String {
    id.chars().filter(|c| c.is_ascii_alphanumeric()).collect()
}

#[tauri::command]
fn read_report(id: String) -> Result<String, String> {
    let dir = reports_dir()?;
    let p = dir.join(format!("{}.json", report_id(&id)));
    fs::read_to_string(p).map_err(|e| format!("没有找到这次导出的验收明细：{}", e))
}

#[tauri::command]
fn get_history() -> Vec<HistItem> {
    read_history()
        .into_iter()
        .map(|r| HistItem {
            exists: Path::new(&r.path).exists(),
            rec: r,
        })
        .collect()
}

#[tauri::command]
fn delete_history(id: String) -> Result<(), String> {
    let mut h = read_history();
    h.retain(|x| x.id != id);
    remove_report(&id);
    write_history(&h)
}

/// 核对历史记录：原路径不存在的，去输出目录里找同名文件。
/// 找到就修正记录的路径（文件可能被移动或改名），找不到才算失效。
/// 返回 (修正条数, 仍失效条数)。
#[tauri::command]
fn recheck_history(app: tauri::AppHandle) -> Result<(usize, usize), String> {
    let cfg = read_config(&app);
    let mut h = read_history();
    let mut fixed = 0usize;
    let mut gone = 0usize;
    for rec in h.iter_mut() {
        if Path::new(&rec.path).exists() {
            continue;
        }
        // 原路径没了：在输出目录里按文件名找
        let fname = Path::new(&rec.path)
            .file_name()
            .map(|f| f.to_string_lossy().to_string())
            .unwrap_or_default();
        let mut found: Option<PathBuf> = None;
        let default_dir = default_out_dir(&app);
        for dir in [cfg.out_dir.as_str(), default_dir.as_str()] {
            let cand = PathBuf::from(dir).join(&fname);
            if cand.exists() {
                found = Some(cand);
                break;
            }
        }
        match found {
            Some(p) => {
                rec.path = p.to_string_lossy().to_string();
                rec.size = fs::metadata(&p).map(|m| m.len()).unwrap_or(rec.size);
                fixed += 1;
            }
            None => gone += 1,
        }
    }
    if fixed > 0 {
        write_history(&h)?;
    }
    Ok((fixed, gone))
}

/// 打开位置：文件在就选中它；被删/移走就退化为打开原目录。
/// 传入的是目录时直接打开该目录。
#[tauri::command]
fn reveal(path: String) -> Result<String, String> {
    let p = Path::new(&path);
    if p.is_dir() {
        std::process::Command::new("explorer.exe")
            .arg(&path)
            .spawn()
            .map_err(|e| format!("打开资源管理器失败：{}", e))?;
        return Ok("dir".into());
    }
    if p.exists() {
        std::process::Command::new("explorer.exe")
            .arg("/select,")
            .arg(&path)
            .spawn()
            .map_err(|e| format!("打开资源管理器失败：{}", e))?;
        return Ok("file".into());
    }
    if let Some(dir) = p.parent() {
        if dir.exists() {
            std::process::Command::new("explorer.exe")
                .arg(dir)
                .spawn()
                .map_err(|e| format!("打开资源管理器失败：{}", e))?;
            return Ok("dir".into());
        }
    }
    Err("文件与所在目录都已不存在".into())
}

/// 打开外部链接（检查更新 → 去下载，T15）。
/// 只放行 http / https：链接来自远端 JSON，不能让它变成「打开任意本地文件/命令」。
#[tauri::command]
fn open_url(url: String) -> Result<(), String> {
    let u = url.trim();
    if !(u.starts_with("http://") || u.starts_with("https://")) {
        return Err("只支持 http / https 链接".into());
    }
    // 用 rundll32 交给系统默认浏览器；参数单独传，不经过 cmd 解析。
    std::process::Command::new("rundll32.exe")
        .arg("url.dll,FileProtocolHandler")
        .arg(u)
        .spawn()
        .map_err(|e| format!("打开浏览器失败：{}", e))?;
    Ok(())
}

#[tauri::command]
fn save_config(app: tauri::AppHandle, out_dir: Option<String>, fmt: Option<String>) -> Result<Config, String> {    let mut c = read_config(&app);
    if let Some(d) = out_dir { c.out_dir = d; }
    if let Some(f) = fmt { c.fmt = f; }
    ensure_dir(&c.out_dir)?;
    write_config(&c)?;
    Ok(c)
}

// ------------------------------------------------------------ 内置字体（T8）
//
// 五款内置字体在 `源码/fonts/`：按常用字 + 真书并集子集化（7,306 字），
// 并改名为 Jingshuge *（OFL 允许修改，但不复用原字体名）。安装包把它装到
// `<安装目录>\fonts`，界面和命令行共用这一份，别复制第二份。

fn builtin_font_file(preset: &str) -> Option<&'static str> {
    match preset {
        "song" => Some("source-han-serif.otf"),
        "hei" => Some("source-han-sans.otf"),
        "kai" => Some("lxgw-wenkai.ttf"),
        "fang" => Some("zhuque-fangsong.ttf"),
        "yuan" => Some("975maru-sc.ttf"),
        _ => None,
    }
}

fn fonts_dir(app: &tauri::AppHandle) -> Option<PathBuf> {
    if let Ok(d) = app.path().resource_dir() {
        let p = d.join("fonts");
        if p.is_dir() {
            return Some(p);
        }
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(d) = exe.parent() {
            let p = d.join("fonts");
            if p.is_dir() {
                return Some(p);
            }
        }
    }
    // 开发版：直接从源码目录读
    let dev = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("fonts");
    if dev.is_dir() {
        return Some(dev);
    }
    None
}

/// 读内置字体原始字节。用 `tauri::ipc::Response` 走二进制，不塞 base64。
#[tauri::command]
fn read_font(app: tauri::AppHandle, preset: String) -> Result<tauri::ipc::Response, String> {
    let file = builtin_font_file(&preset).ok_or_else(|| format!("未知内置字体：{}", preset))?;
    let dir = fonts_dir(&app).ok_or("找不到内置字体目录")?;
    let path = dir.join(file);
    let bytes = fs::read(&path).map_err(|e| format!("读取字体失败：{}（{}）", e, path.display()))?;
    Ok(tauri::ipc::Response::new(bytes))
}

// ------------------------------------------------------------ AI 入口（命令行）
//
// 给 AI / 脚本用的入口就是同目录的 jingshuge-CLI.exe（纯命令行）。
// MCP 服务已移除：不再往任何 AI 客户端的配置里写东西，AI 直接调用命令行即可。
//
// 为什么是两个 exe：界面是 Tauri（Rust + WebView），转换内核是 JS（engine.js），
// 需要一个 JS 运行时。把整个 Node 塞进 Tauri 做成单 exe 代价远大于收益；
// 用户看到的仍然是一个安装包、装完即用。

/// 给 AI 用的入口，跟界面程序放在同一个目录
const AI_EXE: &str = "jingshuge-CLI.exe";

/// 入口的真实位置。Tauri 打包 sidecar 的落点在不同版本略有差别，多试几个位置。
fn ai_entry_path() -> Option<PathBuf> {
    let dir = std::env::current_exe().ok()?.parent()?.to_path_buf();
    for c in [
        dir.join(AI_EXE),
        dir.join("binaries").join(AI_EXE),
        dir.join("resources").join(AI_EXE),
    ] {
        if c.exists() {
            return Some(c);
        }
    }
    None
}

// ------------------------------------------------------------ 图形界面 / 命令行 分流
//
// 这个 exe 是图形界面程序。麻烦在于：别人（尤其是 AI 和脚本）拿到工具时，看到的
// 第一个入口就是它，一执行就弹窗 —— 窗口不关、进程不退，调用方只能干等到超时，
// 然后以为工具坏了。原来的口径是「AI 请改用 jingshuge-CLI.exe」，但对方不认识，
// 得先有人告诉它才行。
//
// 所以不再要求对方认识：**带参数就按命令行办，不带参数才开界面**。
//   · 带任何参数（--help、书.txt…）→ 原样转交同目录的 jingshuge-CLI.exe，不建窗口
//   · 不带参数，但 stdout 被接管（管道/文件，典型的自动化调用）→ 打印指引后退出
//   · 不带参数且 stdout 是控制台/空（人类双击）→ 正常开界面
//   · --gui 可以强制开界面（万一有脚本确实想开窗）

const AI_HINT: &str = concat!("\
净书阁 ", env!("CARGO_PKG_VERSION"), " · 图形界面版

没有收到任何参数，所以这里没有开窗口（检测到输出被接管，像是在脚本或 AI 里调用）。
这个 exe 是给人双击用的；要干活请用同目录的命令行版：

  转换一本书    jingshuge-CLI.exe \"D:\\书\\书名.txt\" --fmt epub
  只看结构      jingshuge-CLI.exe \"D:\\书\\书名.txt\" --inspect --json
  全部选项      jingshuge-CLI.exe --help

其实直接调 净书阁.exe 加参数也行：它会自动转给命令行版，不会弹窗。
确实想打开界面：净书阁.exe --gui
");

/// 让从 cmd / PowerShell 里调用时也能看到输出。
/// GUI 子系统程序默认不挂在父进程的控制台上，attach 一下就好；父进程没有控制台
/// （AI 用管道调用）时调用失败，正好什么也不影响。
#[cfg(windows)]
fn attach_parent_console() {
    #[link(name = "kernel32")]
    extern "system" {
        fn AttachConsole(dw_process_id: u32) -> i32;
    }
    const ATTACH_PARENT_PROCESS: u32 = 0xFFFF_FFFF;
    unsafe { AttachConsole(ATTACH_PARENT_PROCESS); }
}

#[cfg(not(windows))]
fn attach_parent_console() {}

/// stdout 是不是被重定向到了管道或文件（而不是控制台 / 空句柄）。
/// 人类双击时是空句柄 → false；AI 用 subprocess 捕获输出时是管道 → true。
#[cfg(windows)]
fn stdout_is_redirected() -> bool {
    use std::os::windows::io::AsRawHandle;
    #[link(name = "kernel32")]
    extern "system" {
        fn GetFileType(h: *mut std::ffi::c_void) -> u32;
    }
    let h = std::io::stdout().as_raw_handle() as *mut std::ffi::c_void;
    if h.is_null() {
        return false;
    }
    let t = unsafe { GetFileType(h) };
    // 1 = FILE_TYPE_DISK（重定向到文件），3 = FILE_TYPE_PIPE（被管道捕获）
    t == 1 || t == 3
}

#[cfg(not(windows))]
fn stdout_is_redirected() -> bool {
    false
}

/// 把参数原样交给命令行版，返回它的退出码。找不到就说明安装不完整。
fn run_ai_cli(args: &[String]) -> i32 {
    let exe = match ai_entry_path() {
        Some(p) => p,
        None => {
            let _ = writeln!(
                std::io::stdout(),
                "找不到命令行版 jingshuge-CLI.exe（应该跟本程序在同一个目录）。\n\
                 重新运行安装包可以修复；只想开界面就去掉所有参数再双击本程序。"
            );
            return 3;
        }
    };
    let mut cmd = std::process::Command::new(&exe);
    cmd.args(args);
    match cmd.status() {
        Ok(s) => s.code().unwrap_or(1),
        Err(e) => {
            let _ = writeln!(std::io::stdout(), "启动命令行版失败：{}（{}）", e, exe.display());
            3
        }
    }
}

fn launch_gui() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_fs::init())
        .plugin(tauri_plugin_opener::init())
        .invoke_handler(tauri::generate_handler![
            env_info,
            read_text_file,
            export_book,
            get_history,
            delete_history,
            read_report,
            reveal,
            open_url,
            recheck_history,
            save_config,
            read_font,
        ])
        .run(tauri::generate_context!())
        .expect("启动失败");
}

fn main() {
    let argv: Vec<String> = std::env::args().skip(1).collect();

    // --gui 只用来「强制开界面」，本身不算任务参数
    let only_gui = argv.iter().any(|a| a == "--gui");
    let args: Vec<String> = argv.iter().filter(|a| *a != "--gui").cloned().collect();

    if !args.is_empty() {
        // 有参数：一律走命令行，不建窗口。AI 调错入口也不会被弹窗卡住。
        attach_parent_console();
        if args.iter().any(|a| a == "-h" || a == "--help") {
            let _ = writeln!(
                std::io::stdout(),
                "净书阁 {} —— 本 exe 是图形界面程序，带参数运行会自动转给命令行版，不开窗口。\n",
                VERSION
            );
        }
        let code = run_ai_cli(&args);
        std::process::exit(code);
    }

    if !only_gui && stdout_is_redirected() {
        // 没有参数、输出却被接管：几乎可以肯定是脚本/AI 在调用，绝不能把窗口挂在那儿。
        let _ = writeln!(std::io::stdout(), "{}", AI_HINT);
        std::process::exit(1);
    }

    launch_gui();
}

// ------------------------------------------------------------ 单元测试
// 只覆盖「历史记录的序列化」这一层：它是三个进程共写的文件，字段名错了界面就读不出来，
// 而且还要保证 0.6.6 及以前没有 verify / meta 的老记录读进来不出错。
// 图形界面本身仍靠 e2e（打原型服务）验，这里不开窗口。
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builtin_fonts_exist() {
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("fonts");
        for id in ["song", "hei", "kai", "fang", "yuan"] {
            let f = builtin_font_file(id).expect("五个预设都要有映射");
            assert!(dir.join(f).exists(), "缺内置字体：{}", f);
        }
        assert!(dir.join("OFL.txt").exists(), "缺 OFL.txt（许可义务）");
    }


    /// 0.6.11：默认输出从 D:\电子书 改到 桌面\电子书，旧位置直接弃用。
    /// 旧位置要被认出来并换成桌面；用户自选的目录、已经指向桌面的新值不能动。
    #[test]
    fn deprecated_output_dir_falls_back_to_desktop() {
        let desktop = Path::new("C:\\Users\\tester\\Desktop");
        assert_eq!(
            default_out_dir_at(desktop),
            "C:\\Users\\tester\\Desktop\\电子书"
        );
        assert!(is_deprecated_out_dir("D:\\重排工具输出"));
        assert!(is_deprecated_out_dir("C:\\重排工具输出"));
        assert!(is_deprecated_out_dir("D:\\电子书"));
        assert!(is_deprecated_out_dir("C:\\电子书\\"));
        assert!(!is_deprecated_out_dir("D:\\我的书"));
        assert!(!is_deprecated_out_dir("E:\\电子书"));
        assert!(!is_deprecated_out_dir("C:\\Users\\tester\\Desktop\\电子书"));
    }

    /// 0.6.6 时代的真实记录长这样：10 个字段，没有 verify / meta
    const OLD: &str = r#"[{"id":"a1","title":"老书","author":"某人","fmt":"epub",
        "path":"D:\\电子书\\老书.epub","size":123,"time":1700000000000,
        "chapters":10,"volumes":2,"srcName":"老书.txt","hasCover":false,"renamed":false}]"#;

    #[test]
    fn old_history_reads_and_serializes_unchanged() {
        let v: Vec<HistRec> = serde_json::from_str(OLD).expect("老记录应当能读");
        assert_eq!(v.len(), 1);
        assert!(v[0].verify.is_none(), "老记录不该凭空多出 verify");
        assert!(v[0].meta.is_none(), "老记录不该凭空多出 meta");
        let out = serde_json::to_string(&v[0]).unwrap();
        assert!(!out.contains("verify"), "空字段不该写出来：{}", out);
        assert!(!out.contains("meta"), "空字段不该写出来：{}", out);
    }

    // ---- 审计 M2：占名失败不许误删别人的文件 ----

    fn tmp_dir(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("jsh_test_{}_{}", tag, now_ms()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    /// 目录不存在（≈ 权限错 / 盘拔了）：必须报错，而不是返回一个**没占住**的名字。
    /// 老实现会把名字原样返回，随后 rename 失败 → 清理逻辑删掉那个名字上的既有文件。
    #[test]
    fn claim_path_errors_when_dir_missing() {
        let d = std::env::temp_dir().join(format!("jsh_nodir_{}", now_ms()));
        let _ = fs::remove_dir_all(&d);
        let r = claim_path(d.to_string_lossy().as_ref(), "书", "epub");
        assert!(r.is_err(), "目录不可写时必须报错");
        assert!(r.unwrap_err().contains("占名"), "错误要说清是占名失败");
    }

    /// 正常情况：占位是自己建的（owned=true），重名自动顺延到 (2)。
    #[test]
    fn claim_path_owns_placeholder_and_skips_taken_names() {
        let d = tmp_dir("claim");
        fs::write(d.join("书.epub"), b"x").unwrap();
        let c = claim_path(d.to_string_lossy().as_ref(), "书", "epub").unwrap();
        assert!(c.owned, "自己 create_new 出来的占位，owned 必须是 true");
        assert_eq!(c.path.file_name().unwrap().to_string_lossy(), "书(2).epub");
        assert_eq!(fs::metadata(&c.path).unwrap().len(), 0, "占位是 0 字节空壳");
        let _ = fs::remove_dir_all(&d);
    }

    /// 提交失败：只清自己建的占位，别人的同名文件一个字节都不许动。
    #[test]
    fn commit_temp_failure_cleans_only_own_placeholder() {
        let d = tmp_dir("commit");
        // 别人的成品：同名文件已存在，且内容非空
        fs::write(d.join("书.epub"), [0u8, 1, 70, 88]).unwrap();   // 内容不像空占位
        let tmp = d.join(".书.epub.jsh-tmp-x");
        // 故意不建 tmp：rename 必失败
        let r = commit_temp(&tmp, d.to_string_lossy().as_ref(), "书", "epub");
        assert!(r.is_err(), "tmp 不存在时提交要失败");
        // claim 顺延到了 书(2).epub，失败后这个空壳要清掉
        assert!(!d.join("书(2).epub").exists(), "自己建的空占位要清掉");
        // 别人的 书.epub 必须原样还在
        let keep = fs::read(d.join("书.epub")).unwrap();
        assert_eq!(keep, vec![0u8, 1, 70, 88], "别人的同名成品不许被删");
        let _ = fs::remove_dir_all(&d);
    }

    // ---- 审计 M4：历史 / 配置原子写 + 坏文件备份 ----

    /// 坏 JSON：留一份 .bad-<时间>，不要静默当空又原样写回（老实现就是这么丢记录的）。
    #[test]
    fn bad_history_is_backed_up_instead_of_dropped() {
        let d = tmp_dir("badhist");
        fs::write(d.join("history.json"), "{ 这不是 JSON").unwrap();
        let v = read_history_at(&d);
        assert!(v.is_empty(), "解析失败按空历史处理");
        assert!(!d.join("history.json").exists(), "坏文件已被挪走");
        let bad = fs::read_dir(&d)
            .unwrap()
            .filter_map(|e| e.ok())
            .any(|e| e.file_name().to_string_lossy().starts_with("history.json.bad-"));
        assert!(bad, "坏文件要留一份 .bad-<毫秒>");
        let _ = fs::remove_dir_all(&d);
    }

    /// 空文件不算坏：不要每天给它备份一个空壳。
    #[test]
    fn empty_history_is_not_treated_as_broken() {
        let d = tmp_dir("emptyhist");
        fs::write(d.join("history.json"), "").unwrap();
        assert!(read_history_at(&d).is_empty());
        assert!(d.join("history.json").exists(), "空文件保持原样");
        let _ = fs::remove_dir_all(&d);
    }

    /// 原子写：覆盖已有文件，且不留 .jsh-w- 临时文件。
    #[test]
    fn atomic_write_replaces_file_without_leaving_temps() {
        let d = tmp_dir("atomic");
        let p = d.join("config.json");
        fs::write(&p, "old").unwrap();
        atomic_write(&p, "new").unwrap();
        assert_eq!(fs::read_to_string(&p).unwrap(), "new");
        let leftover = fs::read_dir(&d)
            .unwrap()
            .filter_map(|e| e.ok())
            .any(|e| e.file_name().to_string_lossy().contains(".jsh-w-"));
        assert!(!leftover, "不许留下临时文件");
        let _ = fs::remove_dir_all(&d);
    }

    /// 跨进程锁：抢到的那个能进去；锁被占着时第二个要等（这里给它 3 秒上限，锁文件还在就放弃但不 panic）。
    #[test]
    fn conf_lock_is_exclusive_and_does_not_deadlock() {
        let d = tmp_dir("lock");
        let a = with_conf_lock(&d, || 1);
        assert_eq!(a, 1);
        assert!(!d.join("history.lock").exists(), "用完要删锁");
        // 手工放一把「新鲜的」锁：函数最多等 3 秒，然后照常放行（不能卡死导出）
        fs::write(d.join("history.lock"), b"").unwrap();
        let t0 = Instant::now();
        let b = with_conf_lock(&d, || 2);
        assert_eq!(b, 2);
        assert!(t0.elapsed() < Duration::from_secs(6), "放弃加锁也要在几秒内返回");
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn verify_summary_extracts_and_round_trips_report() {
        // conf_dir() 读 USERPROFILE，指到临时目录，别碰用户真实配置
        let tmp = std::env::temp_dir().join(format!("jsh_rs_test_{}", std::process::id()));
        std::env::set_var("USERPROFILE", &tmp);
        std::env::set_var("HOME", &tmp);

        // 结构照抄 epub-check.js 的产出（中文键，历史层只抠需要的几项）
        let vr: serde_json::Value = serde_json::from_str(
            r#"{"ok":true,"摘要":"通过（1 条提醒）","失败数":0,"警告数":1,
                "统计":{"章节":3,"目录项":3},
                "检查":[{"项":"压缩包","结果":"pass"},{"项":"mimetype","结果":"pass"},{"项":"封面","结果":"warn"}],
                "问题":[{"级":"warn","类":"封面","说明":"没封面"}]}"#,
        )
        .unwrap();

        let sum = verify_summary(&vr, "deadbeef01");
        assert!(sum.ok);
        assert_eq!(sum.summary, "通过（1 条提醒）");
        assert_eq!(sum.items, 3, "检查项数应当取 检查[] 的长度");
        assert_eq!(sum.warn, 1);
        assert_eq!(sum.report, "deadbeef01.json", "明细要落在 reports\\<id>.json");

        // 明细能原样读回来（界面「验收明细」按钮走的就是这条命令）
        let text = read_report("deadbeef01".to_string()).expect("明细应当读得出来");
        let back: serde_json::Value = serde_json::from_str(&text).unwrap();
        assert_eq!(back["摘要"], "通过（1 条提醒）");
        assert_eq!(back["检查"].as_array().unwrap().len(), 3);

        // id 只留字母数字：path 穿越不会读到别处
        assert_eq!(report_id("../../x1"), "x1");
        assert!(read_report("../etc/passwd".to_string()).is_err());

        // 删记录要连明细一起删
        remove_report("deadbeef01");
        assert!(read_report("deadbeef01".to_string()).is_err(), "删记录后明细不该还在");

        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn meta_is_empty_rules() {
        let mut m = MetaInfo::default();
        m.language = "zh-CN".into();
        assert!(m.is_empty(), "只有默认语言不算元数据");
        m.publisher = "某某出版社".into();
        assert!(!m.is_empty());
        assert!(MetaInfo::default().is_empty());
    }

    /// T6：成品必须「先写临时名 → 提交时 rename」，正式名字上不能出现半截。
    #[test]
    fn commit_temp_renames_and_never_leaves_stub() {
        let dir = std::env::temp_dir().join(format!("jsh_commit_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let dirs = dir.to_string_lossy().to_string();

        // 1) 正常提交：临时名消失、正式名有内容
        let tmp = temp_sibling(&dirs, "书名", "epub");
        std::fs::write(&tmp, b"PK\x03\x04 hello").unwrap();
        assert!(tmp.to_string_lossy().contains(".jsh-tmp-"), "临时名要带 .jsh-tmp- 标记");
        assert!(
            tmp.file_name().unwrap().to_string_lossy().starts_with('.'),
            "临时名要以点开头，否则会被占名循环选中"
        );
        let committed = commit_temp(&tmp, &dirs, "书名", "epub").expect("提交应当成功");
        assert_eq!(committed.file_name().unwrap().to_string_lossy(), "书名.epub");
        assert!(committed.exists(), "正式名上要有成品");
        assert!(!tmp.exists(), "提交后临时文件不该还在");
        assert_eq!(std::fs::read(&committed).unwrap(), b"PK\x03\x04 hello");

        // 2) 同名再提交：自动顺延 (2)，不覆盖
        let tmp2 = temp_sibling(&dirs, "书名", "epub");
        std::fs::write(&tmp2, b"PK\x03\x04 second").unwrap();
        let c2 = commit_temp(&tmp2, &dirs, "书名", "epub").expect("第二次提交也应当成功");
        assert_eq!(c2.file_name().unwrap().to_string_lossy(), "书名(2).epub");

        // 3) 临时文件没了（模拟写盘那一步失败）：报错，且不留 0 字节空壳
        let ghost = dir.join("根本没有这个文件.tmp");
        assert!(commit_temp(&ghost, &dirs, "半成品", "epub").is_err(), "提交失败要报错");
        assert!(!dir.join("半成品.epub").exists(), "失败后不留 0 字节空壳");

        // 4) 扫临时：一小时以前删、刚写的留
        let old = dir.join(".old.epub.jsh-tmp-1");
        let fresh = dir.join(".fresh.epub.jsh-tmp-2");
        std::fs::write(&old, b"x").unwrap();
        std::fs::write(&fresh, b"x").unwrap();
        // 用 rename 生成的 mtime 不好伪造，这里只断言「刚写的不删」这条安全边界
        sweep_temps(&dirs);
        assert!(fresh.exists(), "刚生成的临时文件不能被误删（可能有进程正在写）");

        let _ = std::fs::remove_dir_all(&dir);
    }
}
