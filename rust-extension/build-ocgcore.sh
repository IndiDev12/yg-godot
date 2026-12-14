#!/bin/bash
# Builds the ocgcore static library (ygopro-core v11 + its embedded Lua,
# compiled as C++ for stack unwinding) into rust-extension/ocgcore/lib/
# for static linking into the gd_ocg GDExtension.
#
# Requirements: git, a C++17 compiler (g++ / clang++ / MSVC via clang),
# make is NOT needed.
#
# To pin a different core version, change CORE_COMMIT.
set -e
cd "$(dirname "$0")"

CORE_COMMIT="HEAD"   # pinned to the tested master at the time of delivery
CORE_DIR="ocgcore/ygopro-core"
OUT="ocgcore"
JOBS=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)

echo "== fetching ygopro-core (edo9300) =="
if [ ! -d "$CORE_DIR" ]; then
	mkdir -p "$OUT"
	git clone --depth 1 https://github.com/edo9300/ygopro-core "$CORE_DIR"
fi
if [ ! -d "$CORE_DIR/lua/src/onelua.c" ] && [ ! -f "$CORE_DIR/lua/src/lapi.c" ]; then
	( cd "$CORE_DIR" && git submodule update --init )
fi

echo "== generating lua C++ sources (luaconf-customize.h prepended) =="
LUA_FILES="lapi.c lauxlib.c lbaselib.c lcode.c lctype.c ldebug.c ldo.c ldump.c lfunc.c lgc.c liolib.c llex.c lmathlib.c lmem.c lobject.c lopcodes.c lparser.c lstate.c lstring.c lstrlib.c ltable.c ltablib.c ltm.c lundump.c lvm.c lzio.c"
mkdir -p "$OUT/build/lua" "$OUT/build/core"
for f in $LUA_FILES; do
	cat "$CORE_DIR/lua/luaconf-customize.h" "$CORE_DIR/lua/src/$f" > "$OUT/build/lua/${f%.c}.cpp"
done

echo "== compiling (parallel, $JOBS jobs) =="
CXX="${CXX:-g++}"
CXXFLAGS="-std=c++17 -fno-rtti -fexceptions -fPIC -O2 -I$CORE_DIR -I$CORE_DIR/lua/src -w"

pids=()
run() {
	"$@" &
	pids+=($!)
	while [ "$(jobs -r | wc -l)" -ge "$JOBS" ]; do wait -n; done
}
for f in "$OUT"/build/lua/*.cpp; do
	run "$CXX" $CXXFLAGS -c "$f" -o "${f%.cpp}.o"
done
for f in card.cpp duel.cpp effect.cpp field.cpp interpreter.cpp libcard.cpp libdebug.cpp libduel.cpp libeffect.cpp libgroup.cpp ocgapi.cpp operations.cpp playerop.cpp processor.cpp processor_visit.cpp scriptlib.cpp; do
	run "$CXX" $CXXFLAGS -c "$CORE_DIR/$f" -o "$OUT/build/core/${f%.cpp}.o"
done
run "$CXX" $CXXFLAGS -c gd_shim.cpp -o "$OUT/build/core/gd_shim.o"
wait

echo "== archiving libocgcore.a =="
mkdir -p "$OUT/lib"
rm -f "$OUT/lib/libocgcore.a"
ar rcs "$OUT/lib/libocgcore.a" "$OUT"/build/lua/*.o "$OUT"/build/core/*.o
echo "OK: $OUT/lib/libocgcore.a ($(wc -c < "$OUT/lib/libocgcore.a") bytes)"
