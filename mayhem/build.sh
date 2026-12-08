#!/usr/bin/env bash
#
# mayhem/build.sh — build this repo's fuzz harness(es). EDIT per repo.
#
# Runs inside the commit image (mayhem/Dockerfile) as `mayhem` in /mayhem. The base image
# (ghcr.io/savantenvs/base) already exports the build contract — use these, don't redefine:
#   CC, CXX             stock clang / clang++
#   LIB_FUZZING_ENGINE  -fsanitize=fuzzer   (link into each harness that has a LLVMFuzzer entry)
#   SANITIZER_FLAGS     -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer
#                       (ASan + UBSan, both set to HALT — so Mayhem catches memory AND UB defects)
#   DEBUG_FLAGS         -g -gdwarf-3   (DWARF debug info — always on for fuzz/standalone builds,
#                       independent of the sanitizer off-switch; DWARF version must be < 4)
#   RUST_DEBUG_FLAGS    -C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3
#                       (thread through RUSTFLAGS on every cargo-fuzz build)
#   GO_DEBUG_FLAGS      -gcflags=all=-N -l
#                       (thread through go build / go-fuzz-build so the linked ELF keeps symbols)
#   SRC                 /mayhem (the repo source)
#
# Contract: build EVERYTHING here — one runnable binary per fuzz harness, AND the project's test
# suite (so mayhem/test.sh only has to RUN it, never compile). Keep it ADDITIVE (build upstream as
# upstream documents; don't edit upstream files). IMPORTANT: build the PROJECT ITSELF with
# $SANITIZER_FLAGS and $DEBUG_FLAGS (not just the harness) so the fuzzed code is instrumented
# AND carries DWARF < 4 symbols — otherwise ASan/UBSan only see the harness, not the library
# you're trying to find bugs in, and backtraces won't resolve project source lines. Build the TEST
# suite with the project's NORMAL flags (a clean, independent build) so test.sh stays an honest
# functional oracle and won't false-fail on benign UB. Leave the test binary/runner where test.sh
# expects it.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

# Build knobs come from the ENVIRONMENT (overridable), with sane defaults — no if-statements,
# just parameter-expansion fallbacks. Default sanitizers are the base's ASan+UBSan (halting); override
# per build via the Dockerfile's `--build-arg SANITIZER_FLAGS="..."`.
# NB: SANITIZER_FLAGS uses `=` (no colon) on purpose — `=` only fills when the var is UNSET, so an
# explicit EMPTY value (`--build-arg SANITIZER_FLAGS=`) is honored and builds with NO sanitizers
# (useful when you want the program's natural crash / full backtrace, not an ASan report). The other
# knobs use `:=` (default on empty too). MAYHEM_JOBS sets build parallelism (falls back to nproc).
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
# DEBUG_FLAGS carries DWARF debug info INDEPENDENTLY of the sanitizer off-switch (so an empty
# SANITIZER_FLAGS still yields DWARF symbols). DWARF MUST be < 4 (Mayhem triage can't read >=4); clang-19's
# plain `-g` emits DWARF-5, so `-gdwarf-3` is explicit. Apply $DEBUG_FLAGS to the fuzz/harness/standalone
# builds (NOT the test/oracle build). Rust/Go carry the same intent via their language flags below.
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${RUST_DEBUG_FLAGS:=-C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3}"
: "${GO_DEBUG_FLAGS:=-gcflags=all=-N -l}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
# COVERAGE_FLAGS: empty by default → no effect on the normal oracle build. Set it via the Dockerfile's
# `--build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping"` to instrument the TEST
# build for source-coverage measurement (how much of the project the test suite actually exercises —
# a quality signal for the oracle; complements the anti-reward-hack sabotage check). APPEND it to the
# test build's compile+link flags in step 3 (NOT the fuzz build); after `test.sh` runs, merge with
# `llvm-profdata` and report with `llvm-cov`. Empty value is honored (`=`, not `:=`).
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS RUST_DEBUG_FLAGS GO_DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

FUZZ_TARGETS="fuzz_assembler_rv32 fuzz_assembler_rv64 fuzz_assembler_mips fuzz_disassembler_rv32 fuzz_disassembler_rv64 fuzz_elf fuzz_elf_rv64"
DEPS=/opt/toolchains/deps
# Upstream's FetchContent dependencies are pre-fetched into the image (mayhem/Dockerfile); resolve
# them from there so this build (and its offline re-run) never touches the network.
OFFLINE_DEPS=(
  -DFETCHCONTENT_FULLY_DISCONNECTED=ON
  -DFETCHCONTENT_SOURCE_DIR_LIBELFIN=$DEPS/libelfin-c06ecb09c0d2145091119d15b911c54d2d378ea7/src
  -DFETCHCONTENT_SOURCE_DIR_ELFIO=$DEPS/ELFIO-79fcd11595d0793dec593e9072e36c7923c57c1a/src
  -DFETCHCONTENT_SOURCE_DIR_CEREAL=$DEPS/cereal-ebef1e929807629befafbb2918ea1a08c7194554/src
  -DFETCHCONTENT_SOURCE_DIR_SIGNALS=$DEPS/Signals-17881fb92ec314bb43549cc2cc8acfac24916f91/src
  -DFETCHCONTENT_SOURCE_DIR_MAGIC-ENUM=$DEPS/magic_enum-e046b69a3736d314fad813e159b1c192eaef92cd/src
)

# 1) Sanitized + coverage-instrumented build of ripes_lib and the harnesses (mayhem/fuzz/). Every
#    fuzz and -standalone binary also compiles+links mayhem/lsan_off.cc (LeakSanitizer off, SPEC §6.2
#    item 15) via RIPES_FUZZ_LSAN_OFF.
#    Upstream's CMakeLists.txt overwrites CMAKE_CXX_FLAGS, so the fuzz flags go into the per-config
#    flags of a dedicated build type. No -DNDEBUG: upstream's asserts stay live.
FUZZ_FLAGS="-O1 $SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$SRC/mayhem/fuzz/standalone_main.o"
cmake -S . -B build-fuzz -G Ninja \
  -DCMAKE_BUILD_TYPE=Fuzz \
  -DCMAKE_CXX_FLAGS_FUZZ="$FUZZ_FLAGS" \
  -DCMAKE_EXE_LINKER_FLAGS="$SANITIZER_FLAGS" \
  -DCMAKE_PROJECT_Ripes_INCLUDE="$SRC/mayhem/fuzz/hook.cmake" \
  -DRIPES_FUZZ_STANDALONE_OBJ="$SRC/mayhem/fuzz/standalone_main.o" \
  -DRIPES_FUZZ_LSAN_OFF="$SRC/mayhem/lsan_off.cc" \
  "${OFFLINE_DEPS[@]}"
targets=()
for t in $FUZZ_TARGETS; do targets+=(--target "$t" --target "$t-standalone"); done
cmake --build build-fuzz -j"$MAYHEM_JOBS" "${targets[@]}"
for t in $FUZZ_TARGETS; do
  cp -f "build-fuzz/mayhem-fuzz/$t" "build-fuzz/mayhem-fuzz/$t-standalone" "$SRC/"
done

# 2) Upstream's QtTest suites with the project's normal (Release) flags, for mayhem/test.sh.
cmake -S . -B build-tests -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_CXX_FLAGS_RELEASE="-O2 $COVERAGE_FLAGS" \
  -DCMAKE_EXE_LINKER_FLAGS="$COVERAGE_FLAGS" \
  -DRIPES_BUILD_TESTS=ON \
  "${OFFLINE_DEPS[@]}"
cmake --build build-tests -j"$MAYHEM_JOBS" --target tst_assembler --target tst_expreval --target tst_riscv \
  --target tst_cosimulate --target tst_reverse --target tst_stall
