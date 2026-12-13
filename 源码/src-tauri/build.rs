fn main() {
    // 命令白名单：前端只能调这 11 条自研命令。build 时给每条生成 allow-<命令> 权限，
    // 由 capabilities/default.json 逐条放行；不在清单里的命令、三个插件（dialog / fs / opener）
    // 和 Tauri 核心命令，界面一概调不到。
    tauri_build::try_build(
        tauri_build::Attributes::new().app_manifest(
            tauri_build::AppManifest::new().commands(&[
                "env_info",
                "pick_output_dir",
                "export_book",
                "read_report",
                "get_history",
                "delete_history",
                "recheck_history",
                "reveal",
                "open_url",
                "save_config",
                "read_font",
            ]),
        ),
    )
    .expect("failed to run tauri-build");
}
