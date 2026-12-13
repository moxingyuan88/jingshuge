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
use std::io::{Read, Write};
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
    /// 用户自定义广告词，每条 2~30 字，最多 500 条；引擎按「整行 / 行首 + 水印特征」认
    #[serde(rename = "adExtra", default)]
    ad_extra: Vec<String>,
    /// 白名单：整行原文（trim 后精确匹配）永不当广告，最多 2000 条、每条 ≤200 字
    #[serde(rename = "adAllow", default)]
    ad_allow: Vec<String>,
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
    /// 成品内容指纹（FNV-1a 64，与 CLI 的 fileHash 同一算法）。
    /// 重新关联历史时用它确认「同名同大小」的确实是同一本书；旧记录没有这个字段，留空即回退到「同名 + 大小」。
    #[serde(default, skip_serializing_if = "String::is_empty")]
    hash: String,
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
    /// 用户自定义广告词 / 白名单：界面启动时交给引擎
    #[serde(rename = "adExtra")]
    ad_extra: Vec<String>,
    #[serde(rename = "adAllow")]
    ad_allow: Vec<String>,
}

/// 导出参数（EPUB 字节不再放这里：改走二进制请求体，
/// 4 字节小端 meta 长度 + meta JSON + 原始 EPUB 字节，全程不做 base64）。
#[derive(Deserialize)]
struct ExportReq {
    title: String,
    #[serde(default)]
    author: String,
    fmt: String,
    #[serde(rename = "outDir")]
    out_dir: Option<String>,
    #[serde(default)]
    chapters: u32,
    #[serde(default)]
    volumes: u32,
    #[serde(rename = "srcName", default)]
    src_name: String,
    #[serde(rename = "hasCover", default)]
    has_cover: bool,
    /// 前端做好的成品结构验收结果（整份对象）。结论进历史，明细落 reports\<id>.json。
    /// 0.6.7 起不再写「书名.验收.txt」侧车。
    #[serde(default)]
    verify: Option<serde_json::Value>,
    /// 元数据六项（译者/出版社/ISBN/分类/语言/简介）
    #[serde(default)]
    meta: Option<MetaInfo>,
}

/// 解析二进制导出请求体：4 字节小端 meta 长度 + meta JSON + EPUB 原始字节。
fn parse_export_payload(body: &[u8]) -> Result<(ExportReq, Vec<u8>), String> {
    if body.len() < 4 {
        return Err("导出请求格式不对（缺少长度前缀）".into());
    }
    let n = u32::from_le_bytes([body[0], body[1], body[2], body[3]]) as usize;
    if n == 0 || n > 16 * 1024 * 1024 || 4 + n > body.len() {
        return Err("导出请求格式不对（参数长度不合法）".into());
    }
    let meta: ExportReq = serde_json::from_slice(&body[4..4 + n])
        .map_err(|e| format!("导出参数读不出来：{}", e))?;
    Ok((meta, body[4 + n..].to_vec()))
}

/// 规范化后的路径：前缀（盘符 `c:` 或 UNC `\\server\share`，已小写）+ 去掉 `.` / `..` 的各段。
#[derive(Clone, PartialEq, Eq, Debug)]
struct NormPath {
    prefix: String,
    parts: Vec<String>,
}

impl NormPath {
    /// 盘符根 / UNC 根（下面没有任何一段）
    fn is_root(&self) -> bool {
        self.parts.is_empty()
    }

    /// 自己是否等于 root 或位于 root 之下。逐段比较，所以 `D:\我的书` 不会把 `D:\我的书稿` 算进来。
    fn under(&self, root: &NormPath) -> bool {
        self.prefix == root.prefix
            && self.parts.len() >= root.parts.len()
            && self.parts[..root.parts.len()] == root.parts[..]
    }

    /// 还原成 `c:\a\b` 形状（交给文件系统用）
    fn joined(&self) -> String {
        if self.parts.is_empty() {
            self.prefix.clone()
        } else {
            format!("{}\\{}", self.prefix, self.parts.join("\\"))
        }
    }
}

/// 路径规范化（纯字符串，不碰磁盘）。返回 None = 这不是一个能当目录用的绝对路径：
/// 相对路径、设备命名空间（`\\.\PhysicalDrive0`、`\\?\GLOBALROOT\…`）都算。
///
/// 为什么不能只做字符串前缀比较：
///   · `D:\我的书\..\Windows` 字面上以 `D:\我的书` 开头，实际落在 `D:\Windows`；
///   · `\\?\C:\Windows` 这种逐字路径绕过系统规范化，尾部点与空格也不会被吃掉；
///   · `D:\我的书\子目录 `（尾部空格）与 `D:\我的书\子目录` 在 Windows 上是同一个目录。
fn normalize_path(p: &str) -> Option<NormPath> {
    let mut s = p.trim().replace('/', "\\");
    if s.is_empty() {
        return None;
    }
    // 逐字 / 设备前缀：`\\?\C:\…`、`\\?\UNC\server\share`、`\\.\PhysicalDrive0`
    let lower = s.to_lowercase();
    if lower.starts_with("\\\\?\\") || lower.starts_with("\\\\.\\") {
        let rest = s[4..].to_string();
        let rest_lower = rest.to_lowercase();
        if rest_lower.starts_with("unc\\") {
            s = format!("\\\\{}", &rest[4..]);
        } else if rest.len() >= 2 && rest.as_bytes()[1] == b':' && rest.as_bytes()[0].is_ascii_alphabetic() {
            s = rest;
        } else {
            return None; // 设备命名空间：不给它当输出目录的机会
        }
    }

    let (prefix, body) = if s.starts_with("\\\\") {
        // UNC：\\server\share\...
        let mut it = s[2..].split('\\').filter(|c| !c.is_empty());
        let server = it.next()?;
        let share = it.next()?;
        let rest: Vec<&str> = it.collect();
        (format!("\\\\{}\\{}", server, share), rest.join("\\"))
    } else {
        let b = s.as_bytes();
        if b.len() >= 2 && b[1] == b':' && b[0].is_ascii_alphabetic() {
            (s[..2].to_string(), s[2..].to_string())
        } else {
            return None; // 相对路径 / 认不出的形状
        }
    };

    let mut parts: Vec<String> = Vec::new();
    for c in body.split('\\') {
        if c.is_empty() || c == "." {
            continue;
        }
        if c == ".." {
            let _ = parts.pop(); // 到了根就停在根上，与 Windows 实际行为一致
            continue;
        }
        let t = c.trim_end_matches(['.', ' ']);
        if t.is_empty() {
            continue; // 整段都是点 / 空格：Windows 当成当前目录
        }
        parts.push(t.to_lowercase());
    }
    Some(NormPath { prefix: prefix.to_lowercase(), parts })
}

/// 把规范化后的路径落到真实位置：存在的部分交给 `canonicalize`
/// （解析符号链接 / 目录联接 / 8.3 短名 / 逐字前缀），还不存在的尾部原样接上。
/// 整条路径都不存在时返回 None。
fn resolve_real(n: &NormPath) -> Option<NormPath> {
    let joined = n.joined();
    let path = Path::new(&joined);
    if let Ok(c) = fs::canonicalize(path) {
        return normalize_path(&c.to_string_lossy());
    }
    let mut cur = path.to_path_buf();
    let mut tail: Vec<String> = Vec::new();
    while let Some(name) = cur.file_name().map(|s| s.to_string_lossy().to_string()) {
        cur = cur.parent()?.to_path_buf();
        tail.push(name);
        if let Ok(c) = fs::canonicalize(&cur) {
            let mut base = normalize_path(&c.to_string_lossy())?;
            for seg in tail.iter().rev() {
                base.parts.push(seg.to_lowercase());
            }
            return Some(base);
        }
    }
    None
}

/// 路径是否等于 root 或位于 root 之下。
///
/// 两道比较：先比规范化后的字面（解析 `..`、剥掉 `\\?\`、去掉尾部点空格、统一小写），
/// 再比真实位置（`canonicalize` 解析符号链接与 8.3 短名）。两边都解析得出来时必须都成立 ——
/// 只比字面的话，`D:\我的书\..\Windows`、`\\?\C:\Windows`、指向别处的目录联接都能混过去。
fn path_under(dir: &str, root: &str) -> bool {
    let (d, r) = match (normalize_path(dir), normalize_path(root)) {
        (Some(d), Some(r)) => (d, r),
        _ => return false,
    };
    if !d.under(&r) {
        return false;
    }
    match (resolve_real(&d), resolve_real(&r)) {
        (Some(dr), Some(rr)) => dr.under(&rr),
        _ => true, // 有一边解析不出来（目录还没建）：退回字面比较
    }
}

/// 导出目录白名单：默认输出目录，或用户在设置里存过的那一个。
/// 界面在导出前会先把用户选定的目录写进配置，所以「用户选过的」= config.outDir。
fn out_dir_allowed(dir: &str, cfg_out: &str, default_out: &str) -> bool {
    path_under(dir, cfg_out) || path_under(dir, default_out)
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

/// 配置目录规则（与 CLI / 原型服务同一口径）：
/// JINGSHUGE_HOME 优先（测试与多环境隔离），否则 用户目录\.jingshuge。
fn conf_dir_from(
    jsh_home: Option<String>,
    userprofile: Option<String>,
    home: Option<String>,
) -> Result<PathBuf, String> {
    let p = if let Some(d) = jsh_home.filter(|d| !d.trim().is_empty()) {
        PathBuf::from(d)
    } else {
        let h = userprofile
            .or(home)
            .ok_or_else(|| "找不到用户目录".to_string())?;
        PathBuf::from(h).join(".jingshuge")
    };
    fs::create_dir_all(&p).map_err(|e| format!("创建配置目录失败：{}", e))?;
    Ok(p)
}

fn conf_dir() -> Result<PathBuf, String> {
    conf_dir_from(
        std::env::var("JINGSHUGE_HOME").ok(),
        std::env::var("USERPROFILE").ok(),
        std::env::var("HOME").ok(),
    )
}

fn read_config(app: &tauri::AppHandle) -> Config {
    let def = Config {
        out_dir: default_out_dir(app),
        fmt: "epub".into(),
        ad_extra: Vec::new(),
        ad_allow: Vec::new(),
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
/// 为什么不能直接 `fs::write`：写一半被杀 / 断电会留下截断的 JSON，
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
/// 为什么需要：界面和命令行默认写同一个 `~/.jingshuge/history.json`，
/// 「读-改-写」不加锁，两边同时导出就会互相覆盖（丢一条记录）。
/// 抢不到就等 20ms 重试，最多等 3 秒；超过 3 秒当没锁也能写 —— 宁可少一层保护，也不让导出卡死。
/// 锁文件 10 秒没动静视为残留（进程被杀），删掉重抢。
///
/// **只有真正抢到锁的那一方才删锁**：旧实现在「超时放弃」和「非 AlreadyExists 错误」
/// 两条分支上照样 `remove_file`，于是没抢到锁的进程会把别人刚建的有效锁删掉 ——
/// 两个进程同时写历史，正是这把锁本来要防的事。
fn with_conf_lock<T>(dir: &Path, f: impl FnOnce() -> T) -> T {
    let lock = dir.join("history.lock");
    let start = Instant::now();
    let mut owned = false;
    loop {
        match fs::OpenOptions::new().write(true).create_new(true).open(&lock) {
            Ok(_) => {
                owned = true;
                break;
            }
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
    if owned {
        let _ = fs::remove_file(&lock);
    }
    out
}

fn write_config(c: &Config) -> Result<(), String> {
    let p = conf_dir()?.join("config.json");
    let s = serde_json::to_string_pretty(c).map_err(|e| e.to_string())?;
    atomic_write(&p, &s)
}

/// 读历史。**解析失败先备份再当空**：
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

/// 文件内容指纹：FNV-1a 64 位，十六进制小写 16 位（读不出来返回空串）。
/// 与 CLI `tools/lib.mjs::fileHash` 同一算法 —— 两端写的是同一份 history.json。
///
/// 流式读（1 MB 一块）：成品可能有几十 MB，整份 `fs::read` 会在导出本来就高的内存峰值上
/// 再叠一份全文件内存。指纹只依赖字节序列，分块读不影响结果。
fn file_hash(path: &Path) -> String {
    let mut f = match fs::File::open(path) {
        Ok(f) => f,
        Err(_) => return String::new(),
    };
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    let mut buf = vec![0u8; 1 << 20];
    loop {
        let n = match f.read(&mut buf) {
            Ok(n) => n,
            Err(_) => return String::new(),
        };
        if n == 0 {
            break;
        }
        for b in &buf[..n] {
            h ^= *b as u64;
            h = h.wrapping_mul(0x0000_0100_0000_01b3);
        }
    }
    format!("{:016x}", h)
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

/// 文件名安全化。与 CLI `safeName` 共用同一张规则表：
/// 非法字符 → `_`；控制字符删掉；截 80 字（Windows 单段路径上限）；
/// 去掉结尾的点/空格；命中 Windows 保留名（CON / PRN / AUX / NUL / COM1-9 / LPT1-9）加下划线。
fn safe_name(s: &str) -> String {
    let bad = ['\\', '/', ':', '*', '?', '"', '<', '>', '|'];
    let t: String = s
        .chars()
        .map(|c| if bad.contains(&c) { '_' } else { c })
        .filter(|c| !c.is_control())
        .collect();
    // 截断按 UTF-16 单元来（与 JS 的 slice(0, 80) 同口径）
    let mut units: Vec<u16> = t.trim().encode_utf16().collect();
    units.truncate(80);
    let t = String::from_utf16_lossy(&units);
    let t = t.trim_end_matches(['.', ' ']).trim();
    if t.is_empty() {
        return "未命名".into();
    }
    let base = t.split('.').next().unwrap_or("").to_uppercase();
    let reserved = matches!(
        base.as_str(),
        "CON" | "PRN" | "AUX" | "NUL"
            | "COM1" | "COM2" | "COM3" | "COM4" | "COM5" | "COM6" | "COM7" | "COM8" | "COM9"
            | "LPT1" | "LPT2" | "LPT3" | "LPT4" | "LPT5" | "LPT6" | "LPT7" | "LPT8" | "LPT9"
    );
    if reserved { format!("{}_", t) } else { t.to_string() }
}

/// 占名结果：路径 + **这个空占位是不是我建的**。
///
/// 为什么要带 owned：`create_new` 失败时如果只是「权限不够 / 目录不可写」，
/// 返回的路径上**没有**我的占位文件 —— 之后 rename 一失败就去删它，
/// 删掉的是别人的文件。现在只有 owned=true 才允许清理。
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
/// 2026-12-11：**非「已存在」的错误一律报错**，不再「先把名字返回去、让后面那步去报」。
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
            // 只清**自己建的**那个 0 字节空壳；不是自己建的一律不碰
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

/// 输出目录能不能存进配置。
///
/// out_dir_allowed 把「配置里的 out_dir」当合法根，而 save_config 又能被页面脚本调用 ——
/// 于是「先 save_config 把目录改成 C:\Windows，再 export_book」就绕过了目录白名单。
/// 这里把明显不该当输出目录的位置挡掉：盘符根、系统目录、程序目录、程序数据目录。
/// 用户自己挑的普通目录（D:\我的书、桌面\电子书）不受影响。
///
/// 判定走 `path_under`（规范化 + 真实位置），所以 `..\..\Windows`、`\\?\C:\Windows`、
/// 8.3 短名这类「字面不像系统目录、实际落在里面」的写法同样被挡。
fn out_dir_sane(p: &str) -> bool {
    let n = match normalize_path(p) {
        Some(n) => n,
        None => return false, // 空 / 相对路径 / 设备命名空间
    };
    if n.is_root() {
        return false; // C:\ / D:\ / \\server\share 这种根
    }
    for key in ["WINDIR", "SYSTEMROOT", "ProgramFiles", "ProgramFiles(x86)", "ProgramData"] {
        if let Ok(root) = std::env::var(key) {
            if !root.trim().is_empty() && path_under(p, &root) {
                return false;
            }
        }
    }
    true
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
        ad_extra: c.ad_extra,
        ad_allow: c.ad_allow,
    }
}

#[tauri::command]
fn export_book(app: tauri::AppHandle, request: tauri::ipc::Request<'_>) -> Result<HistRec, String> {
    // 二进制请求体：不再把整本 base64 塞进 JSON，内存峰值从数倍降到约两倍。
    let body = match request.body() {
        tauri::ipc::InvokeBody::Raw(b) => b.as_slice(),
        tauri::ipc::InvokeBody::Json(_) => {
            return Err("导出请求格式不对（需要二进制请求体）".into())
        }
    };
    let (req, bytes) = parse_export_payload(body)?;

    let cfg = read_config(&app);
    let out_dir = req.out_dir.clone().unwrap_or_else(|| cfg.out_dir.clone());
    // 目录白名单：默认目录 / 用户在设置里存过的目录。
    // 界面导出前会先把选定目录写进配置；直接 invoke 传一个别的目录会被拦下。
    if !out_dir_allowed(&out_dir, &cfg.out_dir, &default_out_dir(&app)) {
        return Err(format!(
            "输出目录不在允许范围内：{}（请先在设置里把输出位置设成这个目录）",
            out_dir
        ));
    }
    ensure_dir(&out_dir)?;

    let fmt = req.fmt.to_lowercase();
    let title = safe_name(&req.title);
    // 上次被强杀留下的临时成品，顺手清掉（只管一小时以前的，见 sweep_temps）
    sweep_temps(&out_dir);

    // 1) 前端给的 EPUB 先落到输出目录里的临时名。
    //    落在输出目录（而不是系统临时目录）是关键：同卷才能 rename，跨卷 rename 会失败。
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
        hash: file_hash(&final_path),
    };

    // 读-改-写要跨进程加锁：界面和命令行写的是同一个 history.json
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
    // 读-改-写要上锁：CLI 可能正在写同一条历史（与 export_book 同一把 history.lock）
    let dir = conf_dir()?;
    with_conf_lock(&dir, || {
        let mut h = read_history();
        h.retain(|x| x.id != id);
        remove_report(&id);
        write_history(&h)
    })
}

/// 在输出目录里找「同名、同大小、同内容」的成品。
/// 只按文件名找会把两本同名不同书认成同一本；大小对不上直接不认领；
/// 记了内容指纹的（新记录）还要指纹一致 —— 同名同大小但不是同一本（换过版本的书）不会被认错。
/// 老记录没有指纹，退回到「同名 + 大小」，与以前行为一致。
fn recheck_candidate(dirs: &[String], fname: &str, size: u64, want_hash: &str) -> Option<PathBuf> {
    if fname.is_empty() {
        return None;
    }
    for dir in dirs {
        let cand = PathBuf::from(dir).join(fname);
        if !cand.exists() {
            continue;
        }
        let same_size = fs::metadata(&cand)
            .map(|m| m.len() == size)
            .unwrap_or(false);
        if !same_size {
            continue;
        }
        if !want_hash.is_empty() && file_hash(&cand) != want_hash {
            continue;
        }
        return Some(cand);
    }
    None
}

/// 核对历史记录：原路径不存在的，去输出目录里找同名且大小一致的文件。
/// 找到就修正记录的路径（文件可能被移动或改名），找不到才算失效。
/// 返回 (修正条数, 仍失效条数)。
#[tauri::command]
fn recheck_history(app: tauri::AppHandle) -> Result<(usize, usize), String> {
    let cfg = read_config(&app);
    let default_dir = default_out_dir(&app);
    // 整段「读-改-写」套同一把 history.lock：命令行可能正在追加历史
    let dir = conf_dir()?;
    with_conf_lock(&dir, || {
        let mut h = read_history();
        let mut fixed = 0usize;
        let mut gone = 0usize;
        let dirs = vec![cfg.out_dir.clone(), default_dir];
        for rec in h.iter_mut() {
            if Path::new(&rec.path).exists() {
                continue;
            }
            let fname = Path::new(&rec.path)
                .file_name()
                .map(|f| f.to_string_lossy().to_string())
                .unwrap_or_default();
            match recheck_candidate(&dirs, &fname, rec.size, &rec.hash) {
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
    })
}

/// 路径比较用：统一分隔符、去掉尾部斜杠、Windows 大小写不敏感。
fn norm_path(p: &str) -> String {
    p.trim_end_matches(['\\', '/']).replace('/', "\\").to_lowercase()
}

/// 打开位置只接受历史里出现过的成品路径（或它所在的目录）。
fn reveal_allowed(path: &str, hist_paths: &[String]) -> bool {
    let p = norm_path(path);
    if p.is_empty() {
        return false;
    }
    hist_paths.iter().any(|h| {
        let n = norm_path(h);
        if n.is_empty() {
            return false;
        }
        let parent = match n.rfind('\\') {
            Some(i) => n[..i].to_string(),
            None => n.clone(),
        };
        p == n || p == parent
    })
}

/// 打开位置：文件在就选中它；被删/移走就退化为打开原目录。
/// 传入的是目录时直接打开该目录。
#[tauri::command]
fn reveal(path: String) -> Result<String, String> {
    // 只允许打开历史记录里出现过的成品路径（或它所在的目录）。
    let hist: Vec<String> = read_history().into_iter().map(|r| r.path).collect();
    if !reveal_allowed(&path, &hist) {
        return Err("只能打开历史记录里的成品位置".into());
    }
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

/// 链接白名单：只放行更新用到的域名。
/// 链接来自远端 JSON，光看 http/https 前缀等于允许打开任意网页 / 被利用做钓鱼跳板。
fn url_allowed(u: &str) -> bool {
    let lower = u.trim().to_lowercase();
    let (scheme, rest) = if let Some(r) = lower.strip_prefix("https://") {
        ("https", r)
    } else if let Some(r) = lower.strip_prefix("http://") {
        ("http", r)
    } else {
        return false;
    };
    if rest.is_empty() {
        return false;
    }
    let host_port = rest.split(['/', '?', '#']).next().unwrap_or("");
    // userinfo 伪装：`https://github.com:443@evil.com` 的真正主机是 evil.com，
    // 不剥 @ 会被当成 github.com 放行（标准 URL 解析里 @ 之前是 userinfo）
    if host_port.contains('@') {
        return false;
    }
    let host = host_port.split(':').next().unwrap_or("");
    match host {
        "github.com" | "raw.githubusercontent.com" | "cdn.jsdelivr.net" => scheme == "https",
        "127.0.0.1" | "localhost" => true, // 本机试跑（update_local_server）
        _ => false,
    }
}

/// 打开外部链接（检查更新 → 去下载、关于页 → 仓库地址）。
/// 只放行白名单里的域名，不能让它变成「打开任意网址 / 本地文件 / 命令」。
#[tauri::command]
fn open_url(url: String) -> Result<(), String> {
    if !url_allowed(&url) {
        return Err("这个地址不在允许范围内（只放行本软件的 GitHub 仓库与更新下载页）".into());
    }
    let u = url.trim();
    // 用 rundll32 交给系统默认浏览器；参数单独传，不经过 cmd 解析。
    std::process::Command::new("rundll32.exe")
        .arg("url.dll,FileProtocolHandler")
        .arg(u)
        .spawn()
        .map_err(|e| format!("打开浏览器失败：{}", e))?;
    Ok(())
}

/// 词表清洗：去首尾空白、丢空串、去重；超长 / 超量直接拒绝，免得 config.json 被撑大。
fn clean_word_list(
    list: Vec<String>,
    max_items: usize,
    min_chars: usize,
    max_chars: usize,
    what: &str,
) -> Result<Vec<String>, String> {
    let mut out: Vec<String> = Vec::new();
    for s in list {
        let t = s.trim().to_string();
        if t.is_empty() {
            continue;
        }
        let n = t.chars().count();
        if n < min_chars {
            return Err(format!("{}里有一条太短（{} 字，下限 {} 字）", what, n, min_chars));
        }
        if n > max_chars {
            return Err(format!("{}里有一条太长（{} 字，上限 {} 字）", what, n, max_chars));
        }
        if !out.contains(&t) {
            out.push(t);
        }
    }
    if out.len() > max_items {
        return Err(format!("{}太多了（{} 条，上限 {} 条）", what, out.len(), max_items));
    }
    Ok(out)
}

#[tauri::command]
async fn pick_output_dir(
    window: tauri::WebviewWindow,
    initial: Option<String>,
) -> Result<Option<String>, String> {
    use tauri_plugin_dialog::DialogExt;
    let mut dialog = window.dialog().file().set_parent(&window).set_title("选择电子书输出文件夹");
    if let Some(dir) = initial.filter(|dir| out_dir_sane(dir) && std::path::Path::new(dir).is_dir()) {
        dialog = dialog.set_directory(dir);
    }
    let Some(folder) = dialog.blocking_pick_folder() else { return Ok(None) };
    let path = folder.into_path().map_err(|err| err.to_string())?;
    let dir = path.to_string_lossy().into_owned();
    if !out_dir_sane(&dir) {
        return Err("请选择普通文件夹，不能选择磁盘根目录、系统目录或程序目录。".into());
    }
    Ok(Some(dir))
}

#[tauri::command]
fn save_config(
    app: tauri::AppHandle,
    out_dir: Option<String>,
    fmt: Option<String>,
    ad_extra: Option<Vec<String>>,
    ad_allow: Option<Vec<String>>,
) -> Result<Config, String> {
    let mut c = read_config(&app);
    if let Some(d) = out_dir {
        if !out_dir_sane(&d) {
            return Err("这个位置不能当输出目录（磁盘根目录、系统目录、程序目录都不行），请选一个普通文件夹".into());
        }
        c.out_dir = d;
    }
    if let Some(f) = fmt { c.fmt = f; }
    // 自定义广告词 / 白名单：参数不给就原样保留，给了就整份替换
    if let Some(v) = ad_extra { c.ad_extra = clean_word_list(v, 500, 2, 30, "自定义广告词")?; }
    if let Some(v) = ad_allow { c.ad_allow = clean_word_list(v, 2000, 1, 200, "白名单")?; }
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
            pick_output_dir,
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

    /// 词表清洗 —— 去空白 / 丢空串 / 去重，超长超量要报错。
    #[test]
    fn clean_word_list_trims_drops_and_rejects() {
        let v = clean_word_list(
            vec!["  某某书坊  ".into(), "".into(), "   ".into(), "某某书坊".into()],
            500,
            2,
            30,
            "自定义广告词",
        )
        .unwrap();
        assert_eq!(v, vec!["某某书坊".to_string()], "去重后只剩一条");

        let long = "字".repeat(31);
        let e = clean_word_list(vec![long], 500, 2, 30, "自定义广告词").unwrap_err();
        assert!(e.contains("太长"), "超长要报错并说清原因：{}", e);

        let e = clean_word_list(vec!["书".into()], 500, 2, 30, "自定义广告词").unwrap_err();
        assert!(e.contains("太短"), "过短要报错并说清原因：{}", e);

        let many: Vec<String> = (0..4).map(|i| format!("词{}", i)).collect();
        let e = clean_word_list(many, 3, 2, 30, "自定义广告词").unwrap_err();
        assert!(e.contains("太多"), "超量要报错：{}", e);
    }

    /// 旧 config.json 没有 adExtra / adAllow 也能读（缺字段当空表）。
    #[test]
    fn old_config_without_word_lists_still_loads() {
        let c: Config = serde_json::from_str(r#"{"outDir":"D:\\out","fmt":"epub"}"#).unwrap();
        assert!(c.ad_extra.is_empty() && c.ad_allow.is_empty());
        let s = serde_json::to_string(&c).unwrap();
        assert!(s.contains("adExtra") && s.contains("adAllow"), "写回去要带上新字段：{}", s);
    }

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

    // ---- 占名失败不许误删别人的文件 ----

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

    // ---- 历史 / 配置原子写 + 坏文件备份 ----

    /// 放弃加锁时**不许**删别人的锁：旧实现无条件 remove_file，会把并发进程刚建的有效锁删掉。
    #[test]
    fn conf_lock_keeps_foreign_lock_when_giving_up() {
        let d = tmp_dir("lock_foreign");
        fs::write(d.join("history.lock"), b"").unwrap();   // 别人正在写
        let v = with_conf_lock(&d, || 7);
        assert_eq!(v, 7, "拿不到锁也要照常执行（不能卡住导出）");
        assert!(d.join("history.lock").exists(), "别人的锁必须还在");
        let _ = fs::remove_dir_all(&d);
    }

    /// 内容指纹要和 CLI `fileHash`（FNV-1a 64）完全一致，否则两端写的历史互相认不出来。
    #[test]
    fn file_hash_matches_cli_vectors() {
        let d = tmp_dir("hash");
        let p = d.join("a.bin");
        fs::write(&p, "a").unwrap();
        assert_eq!(file_hash(&p), "af63dc4c8601ec8c", "FNV1a64(\"a\")");
        fs::write(&p, "").unwrap();
        assert_eq!(file_hash(&p), "cbf29ce484222325", "FNV1a64(空)");
        assert_eq!(file_hash(&d.join("missing.bin")), "", "读不出来返回空串");
        let _ = fs::remove_dir_all(&d);
    }

    /// 重新关联：同名同大小但内容不同（换过版本的书）不许认领。
    #[test]
    fn recheck_candidate_requires_same_content() {
        let d = tmp_dir("recheck_hash");
        let dirs = vec![d.to_string_lossy().to_string()];
        let p = d.join("书.epub");
        fs::write(&p, "AAAA").unwrap();
        let h_good = file_hash(&p);
        assert!(recheck_candidate(&dirs, "书.epub", 4, &h_good).is_some(), "同名同大小同内容要认领");
        fs::write(&p, "BBBB").unwrap();
        assert!(
            recheck_candidate(&dirs, "书.epub", 4, &h_good).is_none(),
            "同名同大小但内容不同，不许认领"
        );
        // 老记录没指纹（空串）：退回「同名 + 大小」，保持向后兼容
        assert!(recheck_candidate(&dirs, "书.epub", 4, "").is_some());
        let _ = fs::remove_dir_all(&d);
    }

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

    // ---- 文件名规则与 CLI 对齐 ----

    #[test]
    fn safe_name_matches_cli_rules() {
        // 100 个「测」截到 80 字（与 JS slice(0,80) 同口径）
        let long: String = std::iter::repeat('测').take(100).collect();
        assert_eq!(safe_name(&long).chars().count(), 80);
        // Windows 保留名加下划线
        assert_eq!(safe_name("CON"), "CON_");
        assert_eq!(safe_name("con.txt"), "con.txt_");
        assert_eq!(safe_name("COM1"), "COM1_");
        assert_eq!(safe_name("COM10"), "COM10", "COM10 不是保留名");
        // 非法字符 → _，控制字符删掉，结尾点/空格去掉
        assert_eq!(safe_name("a/b:c*?\"<>|"), "a_b_c______");
        assert_eq!(safe_name("x\u{0007}y"), "xy");
        assert_eq!(safe_name("书名...  "), "书名");
        assert_eq!(safe_name("   "), "未命名");
    }

    // ---- JINGSHUGE_HOME 优先 ----

    #[test]
    fn conf_dir_prefers_jingshuge_home() {
        let d = tmp_dir("confenv");
        let p = conf_dir_from(
            Some(d.to_string_lossy().to_string()),
            Some("C:\\Users\\nobody".into()),
            None,
        )
        .unwrap();
        assert_eq!(p, d, "JINGSHUGE_HOME 应当优先于 USERPROFILE");
        let p2 = conf_dir_from(None, Some(d.to_string_lossy().to_string()), None).unwrap();
        assert_eq!(p2, d.join(".jingshuge"), "没设环境变量时仍是 用户目录\\.jingshuge");
        let _ = fs::remove_dir_all(&d);
    }

    // ---- 导出目录白名单 ----

    #[test]
    fn export_dir_whitelist_blocks_outside_paths() {
        let def = "C:\\Users\\tester\\Desktop\\电子书";
        let cfg = "D:\\我的书库";
        assert!(out_dir_allowed("C:\\Users\\tester\\Desktop\\电子书", cfg, def));
        assert!(out_dir_allowed("C:\\Users\\tester\\Desktop\\电子书\\子目录", cfg, def));
        assert!(out_dir_allowed("d:\\我的书库", cfg, def), "大小写不敏感");
        assert!(out_dir_allowed("D:\\我的书库\\小说\\", cfg, def), "结尾斜杠不影响");
        assert!(!out_dir_allowed("C:\\Windows\\System32", cfg, def), "系统目录必须拒绝");
        assert!(!out_dir_allowed("C:\\Users\\tester\\Desktop\\电子书2", cfg, def), "前缀相同但不同目录不算");
    }

    /// 白名单不能只看字符串前缀：`..` 逃逸、逐字前缀、设备命名空间、尾部点空格都要拦住。
    #[test]
    fn export_dir_whitelist_blocks_traversal_and_verbatim() {
        let def = "C:\\Users\\tester\\Desktop\\电子书";
        let cfg = "D:\\我的书库";
        // `..` 逃出根
        assert!(!out_dir_allowed("D:\\我的书库\\..\\Windows", cfg, def), "`..` 逃出根要拒绝");
        assert!(!out_dir_allowed("D:\\我的书库\\..\\..\\Windows\\System32", cfg, def));
        assert!(!out_dir_allowed("C:\\Users\\tester\\Desktop\\电子书\\..\\..\\..\\Windows", cfg, def));
        assert!(!out_dir_allowed("D:\\我的书库\\子目录\\..\\..\\我的书稿", cfg, def), "绕一圈落到别的目录也要拒绝");
        // 逐字前缀 / 设备命名空间
        assert!(!out_dir_allowed("\\\\?\\C:\\Windows", cfg, def), "逐字前缀不能绕过");
        assert!(!out_dir_allowed("\\\\?\\D:\\我的书库\\..\\Windows", cfg, def));
        assert!(!out_dir_allowed("\\\\.\\PhysicalDrive0", cfg, def), "设备命名空间直接拒绝");
        // 相对路径 / 空串
        assert!(!out_dir_allowed("我的书库\\子目录", cfg, def), "相对路径要拒绝");
        assert!(!out_dir_allowed("", cfg, def), "空串要拒绝");
        // 绕一圈仍回到根下：照旧放行
        assert!(out_dir_allowed("D:\\我的书库\\.\\子目录\\..\\小说", cfg, def));
        assert!(out_dir_allowed("D:\\我的书库\\子目录 ", cfg, def), "尾部空格是同一个目录");
        assert!(out_dir_allowed("D:/我的书库/小说", cfg, def), "正斜杠等价");
    }

    /// 真实目录：字面在根下还不够，落点（canonicalize 之后）也必须在根下。
    #[cfg(windows)]
    #[test]
    fn path_under_compares_real_locations() {
        let d = tmp_dir("real_under");
        let sub = d.join("子目录");
        fs::create_dir_all(&sub).unwrap();
        let root = d.to_string_lossy().to_string();
        let dir = sub.to_string_lossy().to_string();
        assert!(path_under(&dir, &root), "真实存在的子目录要在根下");
        assert!(path_under(&format!("{}\\子目录\\..\\子目录", root), &root), "绕一圈仍在根下要放行");
        assert!(!path_under(&format!("{}\\..\\{}", root, "子目录"), &root), "逃出根要拒绝");
        assert!(!path_under(&format!("{}\\子目录\\..\\..", root), &root), "逃出根要拒绝");
        let _ = fs::remove_dir_all(&d);
    }

    // ---- 二进制导出请求体 ----

    #[test]
    fn export_payload_parses_meta_prefix_and_bytes() {
        let meta = r#"{"title":"书","fmt":"epub","chapters":3,"volumes":1}"#;
        let mut body = Vec::new();
        body.extend_from_slice(&(meta.len() as u32).to_le_bytes());
        body.extend_from_slice(meta.as_bytes());
        body.extend_from_slice(b"PK\x03\x04epubbytes");
        let (req, epub) = parse_export_payload(&body).unwrap();
        assert_eq!(req.title, "书");
        assert_eq!(req.chapters, 3);
        assert_eq!(epub, b"PK\x03\x04epubbytes");
        // 长度前缀不对 / JSON 坏 / 太短：都是明确中文错误
        assert!(parse_export_payload(b"ab").is_err());
        assert!(parse_export_payload(&[255, 255, 255, 255]).is_err());
        let mut bad = Vec::new();
        bad.extend_from_slice(&2u32.to_le_bytes());
        bad.extend_from_slice(b"{x");
        assert!(parse_export_payload(&bad).is_err());
    }

    // ---- 链接与 reveal 白名单 ----

    #[test]
    fn url_allowlist_rejects_unrelated_hosts() {
        assert!(url_allowed("https://github.com/moxingyuan88/jingshuge/releases/tag/v1.1.0"));
        assert!(url_allowed("https://github.com/moxingyuan88/jingshuge"), "关于页的仓库地址");
        assert!(url_allowed("https://raw.githubusercontent.com/moxingyuan88/jingshuge/main/version.json"));
        assert!(url_allowed("https://cdn.jsdelivr.net/gh/moxingyuan88/jingshuge@main/version.json"));
        assert!(url_allowed("http://127.0.0.1:8777/version.json"));
        assert!(!url_allowed("http://evil.example/x"), "陌生域名必须拒绝");
        assert!(!url_allowed("http://github.com/x"), "更新域名只走 https");
        assert!(!url_allowed("file:///C:/Windows/notepad.exe"));
        assert!(!url_allowed("javascript:alert(1)"));
        // userinfo 伪装：真正的主机在 @ 之后，不剥 @ 会被当成 github.com 放行
        assert!(!url_allowed("https://github.com:443@evil.com/x"), "userinfo 伪装要拒绝");
        assert!(!url_allowed("https://raw.githubusercontent.com@evil.com/version.json"));
        assert!(!url_allowed("https://user:pass@github.com/x"), "带 userinfo 一律拒绝");
    }

    /// save_config 的目录闸：盘符根 / 系统目录 / 程序目录都不许当输出目录。
    #[test]
    fn out_dir_sane_rejects_roots_and_system_dirs() {
        assert!(out_dir_sane("D:\\我的书"));
        assert!(out_dir_sane(concat!("C:\\Users\\tester\\Desktop\\电子书")));
        assert!(out_dir_sane("D:\\我的书\\..\\我的书稿"), "普通目录之间的 .. 不该被误伤");
        assert!(!out_dir_sane("C:\\"), "盘符根不行");
        assert!(!out_dir_sane("D:/"), "盘符根不行（正斜杠）");
        assert!(!out_dir_sane("relative\\dir"), "相对路径不行");
        assert!(!out_dir_sane(""), "空路径不行");
        assert!(!out_dir_sane("\\\\.\\PhysicalDrive0"), "设备命名空间不行");
        if let Ok(w) = std::env::var("WINDIR") {
            if !w.trim().is_empty() {
                assert!(!out_dir_sane(&format!("{}\\System32", w)), "系统目录不行");
                assert!(!out_dir_sane(&format!("\\\\?\\{}\\System32", w)), "逐字前缀不能绕过");
                // 用 `..` 绕回系统目录：字面不在 WINDIR 下，规范化后在里面
                let parent = Path::new(&w)
                    .parent()
                    .map(|p| p.to_string_lossy().to_string())
                    .unwrap_or_default();
                let escaped = format!("{}\\电子书\\..\\..\\Windows", parent);
                assert!(!out_dir_sane(&escaped), "绕回系统目录要拒绝：{}", escaped);
            }
        }
        if let Ok(p) = std::env::var("ProgramFiles") {
            assert!(!out_dir_sane(&format!("{}\\SomeApp", p)), "程序目录不行");
        }
    }

    #[test]
    fn reveal_only_accepts_history_paths() {
        let hist = vec!["C:\\Users\\tester\\Desktop\\电子书\\书.epub".to_string()];
        assert!(reveal_allowed("C:\\Users\\tester\\Desktop\\电子书\\书.epub", &hist));
        assert!(reveal_allowed("c:\\users\\tester\\desktop\\电子书\\书.epub", &hist), "大小写不敏感");
        assert!(reveal_allowed("C:\\Users\\tester\\Desktop\\电子书", &hist), "历史成品的所在目录可以打开");
        assert!(!reveal_allowed("C:\\Windows\\System32", &hist));
        assert!(!reveal_allowed("C:\\Users\\tester\\Desktop\\电子书\\别的书.epub", &hist));
    }

    // ---- 重新关联必须大小一致（老记录没有内容指纹，传空串）----

    #[test]
    fn recheck_requires_same_name_and_size() {
        let d = tmp_dir("recheck");
        let f = d.join("书.epub");
        fs::write(&f, b"12345").unwrap();
        let dirs = vec![d.to_string_lossy().to_string()];
        assert!(recheck_candidate(&dirs, "书.epub", 5, "").is_some(), "同名同大小认领");
        assert!(recheck_candidate(&dirs, "书.epub", 9, "").is_none(), "同名不同大小不认领（两本不同的书）");
        assert!(recheck_candidate(&dirs, "别的.epub", 5, "").is_none());
        let _ = fs::remove_dir_all(&d);
    }
}
