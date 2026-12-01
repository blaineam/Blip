// Google Play requires native libraries that load on 16 KB memory pages. NDK r27 doesn't align
// for them by default; set here because RUSTFLAGS (CI uses it) replaces config-file link flags.
fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("android") {
        println!("cargo:rustc-cdylib-link-arg=-Wl,-z,max-page-size=16384");
    }
}
