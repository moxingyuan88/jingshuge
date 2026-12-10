// jingshuge-convert —— EPUB 转 AZW3 / KFX 的小工具
//
// 为什么单独做一个 exe：解析和打包在前端（JS），Node 里跑得动；
// 但 AZW3/KFX 靠 boko 这个 Rust 库，Node 里没有。所以留一个几十行的
// 控制台小程序，专门干「把已经打好的 EPUB 换个壳」这一件事。
//
//   jingshuge-convert --in a.epub --out b.azw3 --fmt azw3
//
// 退出码：0 成功 / 2 参数错 / 3 打开失败 / 4 格式不支持 / 5 写出失败
// 错误信息走 stderr，调用方（命令行 / MCP）会把它原样转述给用户。

use boko::{Book, Format};
use std::fs::File;
use std::process::exit;

fn arg(args: &[String], name: &str) -> Option<String> {
    let mut it = args.iter();
    while let Some(a) = it.next() {
        if a == name {
            return it.next().cloned();
        }
        if let Some(rest) = a.strip_prefix(&format!("{}=", name)) {
            return Some(rest.to_string());
        }
    }
    None
}

fn die(msg: String, code: i32) -> ! {
    eprintln!("{}", msg);
    exit(code);
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();

    if args.iter().any(|a| a == "-h" || a == "--help") {
        println!("用法：jingshuge-convert --in <a.epub> --out <b.azw3> --fmt azw3|kfx");
        return;
    }

    // 无参数时说明一下用法，避免双击打开一闪而过什么都不显示
    if args.is_empty() {
        println!("jingshuge-convert：EPUB 转 AZW3 / KFX。");
        println!("用法：jingshuge-convert --in <a.epub> --out <b.azw3> --fmt azw3|kfx");
        println!("这个程序由 净书阁 命令行版自动调用，一般不用手动运行。");
        return;
    }

    let inp = match arg(&args, "--in") {
        Some(v) => v,
        None => die("缺少 --in（输入的 EPUB）".into(), 2),
    };
    let out = match arg(&args, "--out") {
        Some(v) => v,
        None => die("缺少 --out（输出文件）".into(), 2),
    };
    let fmt = match arg(&args, "--fmt") {
        Some(v) => v.to_lowercase(),
        None => die("缺少 --fmt（azw3 或 kfx）".into(), 2),
    };

    let target = match fmt.as_str() {
        "azw3" => Format::Azw3,
        "kfx" => Format::Kfx,
        // MOBI 是 boko 明确拒绝的，且亚马逊已废弃，这里直接说清楚
        "mobi" => die("MOBI 不支持：boko 内核不写 MOBI，亚马逊也已废弃，请用 AZW3 或 KFX".into(), 4),
        other => die(format!("不支持的格式：{}（可选 azw3 / kfx）", other), 4),
    };

    let book = match Book::open(&inp) {
        Ok(b) => b,
        Err(e) => die(format!("打开 EPUB 失败：{}", e), 3),
    };

    let mut f = match File::create(&out) {
        Ok(f) => f,
        Err(e) => die(format!("创建输出文件失败：{}", e), 5),
    };

    if let Err(e) = book.export(target, &mut f) {
        // 转换失败时别留半个坏文件在用户的输出目录里
        drop(f);
        let _ = std::fs::remove_file(&out);
        die(format!("转换失败：{}", e), 5);
    }

    println!("{}", out);
}
