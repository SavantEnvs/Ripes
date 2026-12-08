// Fuzz the Ripes disassembler on a flat binary (the CLI's `-t bin` input and
// the GUI program viewer). RIPES_FUZZ_ISA picks the ISA at compile time
// (0 = RV32, 1 = RV64, both with the M and C extensions, like
// `--proc RV32_SS|RV64_SS --isaexts M,C`). The input is the .text section,
// loaded at address 0 as loadFlatBinaryFile does.
#include <cstddef>
#include <cstdint>

#include "assembler/objdump.h"
#include "assembler/program.h"
#include "fuzz_common.h"

#ifndef RIPES_FUZZ_ISA
#define RIPES_FUZZ_ISA 0
#endif

using namespace Ripes;

static constexpr ProcessorID kProc =
    RIPES_FUZZ_ISA == 1 ? ProcessorID::RV64_SS : ProcessorID::RV32_SS;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
  ripes_fuzz::initQt();
  ripes_fuzz::selectProcessor(kProc, {"M", "C"});
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  auto program = std::make_shared<Program>();
  program->sections[TEXT_SECTION_NAME] = ProgramSection{
      TEXT_SECTION_NAME, 0,
      QByteArray(reinterpret_cast<const char *>(data), size)};
  program->entryPoint = 0;
  std::shared_ptr<const Program> cprogram = program;
  Assembler::AddrOffsetMap map;
  (void)Assembler::objdump(cprogram, map);
  map.clear();
  (void)Assembler::binobjdump(cprogram, map);
  return 0;
}
