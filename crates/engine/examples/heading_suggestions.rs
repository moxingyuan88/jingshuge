//! Development-only JSON probe. No manuscript text, paths or titles in output.
use std::io::{self, Write};
use std::path::Path;
use std::process::ExitCode;

use jingshuge_engine::heading_review::{HeadingSuggestion, review_txt};
use serde::Serialize;

#[derive(Serialize)]
struct Report {
    suggestions: Vec<HeadingSuggestion>,
}

fn main() -> ExitCode {
    let mut args = std::env::args_os().skip(1);
    let (Some(path), None) = (args.next(), args.next()) else {
        eprintln!("usage: heading_suggestions <book.txt>");
        return ExitCode::from(2);
    };
    let suggestions = match review_txt(Path::new(&path)) {
        Ok(suggestions) => suggestions,
        Err(error) => {
            eprintln!("{error}");
            return ExitCode::FAILURE;
        }
    };
    let mut out = io::BufWriter::new(io::stdout().lock());
    if serde_json::to_writer(&mut out, &Report { suggestions }).is_err()
        || out.write_all(b"\n").and_then(|()| out.flush()).is_err()
    {
        eprintln!("output failed");
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}
