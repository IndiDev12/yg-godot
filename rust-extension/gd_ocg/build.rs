//! Links the static ocgcore library produced by build-ocgcore.sh into
//! ../ocgcore/lib/libocgcore.a (relative to this crate).

use std::path::PathBuf;

fn main() {
    let manifest = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").unwrap());
    let lib_dir = manifest
        .parent()
        .expect("crate must live inside rust-extension/")
        .join("ocgcore")
        .join("lib");
    let lib = lib_dir.join("libocgcore.a");
    if !lib.exists() {
        panic!(
            "libocgcore.a not found at {}.\nBuild it first:  cd rust-extension && ./build-ocgcore.sh",
            lib.display()
        );
    }
    println!("cargo:rustc-link-search=native={}", lib_dir.display());
    println!("cargo:rustc-link-lib=static=ocgcore");
    println!("cargo:rustc-link-lib=stdc++");
    println!("cargo:rustc-link-lib=m");
    println!("cargo:rerun-if-changed={}", lib.display());
}
