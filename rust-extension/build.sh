#!/bin/bash
# One-shot build of the gd_ocg GDExtension:
#   1. builds the ocgcore static library (if not present)
#   2. cargo-builds the Rust extension (godot-rust / gdext, API 4.6)
#   3. copies the binary into the project's bin/ folder
#
# Requirements: git, g++ (or clang++ via CXX=), a Rust toolchain
# (https://rustup.rs). Windows users: build from a WSL shell or with
# the MSVC toolchain installed (the ocgcore script needs a C++17
# compiler; MSVC users can compile the .cpp list of build-ocgcore.sh
# with cl.exe into a ocgcore.lib and rename the link in gd_ocg/build.rs).
set -e
cd "$(dirname "$0")"

if [ ! -f ocgcore/lib/libocgcore.a ]; then
        ./build-ocgcore.sh
fi

echo "== cargo build (release) =="
cd gd_ocg
cargo build --release

echo "== installing into ../../bin/ (project root bin/) =="
mkdir -p ../../bin
case "$(uname -s)" in
        Linux)  cp target/release/libgd_ocg.so ../../bin/libgd_ocg.so ;;
        Darwin) cp target/release/libgd_ocg.dylib ../../bin/libgd_ocg.dylib ;;
        MINGW*|MSYS*) cp target/release/gd_ocg.dll ../../bin/gd_ocg.dll ;;
        *) echo "Unknown platform - copy target/release/*gd_ocg* into ../../bin/ manually"; exit 1 ;;
esac
echo "OK - restart the Godot editor and the OcgDuel class is available."
