//! Hands the app's version in `pubspec.yaml` to the crate, so that a release
//! changes it in one place only.

fn main() {
    let pubspec = concat!(env!("CARGO_MANIFEST_DIR"), "/../pubspec.yaml");
    println!("cargo::rerun-if-changed={pubspec}");
    let text = std::fs::read_to_string(pubspec).expect("pubspec.yaml is readable");
    let version = text
        .lines()
        .find_map(|line| line.strip_prefix("version:"))
        .and_then(|version| version.trim().split('+').next())
        .expect("pubspec.yaml has a version");
    println!("cargo::rustc-env=APP_VERSION={version}");
}
