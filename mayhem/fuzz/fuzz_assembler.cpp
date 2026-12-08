// Fuzz the Ripes assembler (the CLI's `--mode cli -t asm` input) for one ISA.
// RIPES_FUZZ_ISA selects the ISA at compile time: 0 = RV32IMC, 1 = RV64IMC,
// 2 = MIPS32I. The input is assembly source text. On a successful assembly the
// resulting .text is disassembled again (as the GUI program viewer and
// `objdump` do), covering the instruction decoders and symbol handling.
#include <cstddef>
#include <cstdint>

#include "assembler/assembler.h"
#include "assembler/objdump.h"
#include "fuzz_common.h"
#include "isa/mips32isainfo.h"

#ifndef RIPES_FUZZ_ISA
#define RIPES_FUZZ_ISA 0
#endif

using namespace Ripes;

static std::shared_ptr<const Assembler::AssemblerBase> getAssembler() {
#if RIPES_FUZZ_ISA == 2
  // No MIPS processor model is registered upstream; construct the MIPS
  // assembler directly, as test/tst_assembler.cpp does for RISC-V.
  static auto assembler = std::make_shared<Assembler::ISA_Assembler<ISA::MIPS32I>>(
      std::make_shared<ISAInfo<ISA::MIPS32I>>(QStringList{}));
  return assembler;
#else
  ripes_fuzz::selectProcessor(RIPES_FUZZ_ISA == 1 ? ProcessorID::RV64_SS
                                                  : ProcessorID::RV32_SS,
                              {"M", "C"});
  return ProcessorHandler::getAssembler();
#endif
}

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
  ripes_fuzz::initQt();
  getAssembler();
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  auto assembler = getAssembler();
  const QString src =
      QString::fromUtf8(reinterpret_cast<const char *>(data), size);
  auto res = assembler->assembleRaw(src);
  if (!res.errors.empty())
    return 0;
  auto program = std::make_shared<const Program>(res.program);
  // Disassemble the emitted .text word by word through the same per-word
  // entry the program viewer and processor use.
  if (const auto *text = program->getSection(TEXT_SECTION_NAME)) {
    const QByteArray &bytes = text->data;
    for (qsizetype i = 0; i + 4 <= bytes.size(); i += 4) {
      VInt word = 0;
      for (int b = 0; b < 4; ++b)
        word |= static_cast<VInt>(static_cast<uint8_t>(bytes[i + b])) << (8 * b);
      (void)assembler->disassemble(word, program->symbols, text->address + i);
    }
  }
#if RIPES_FUZZ_ISA != 2
  Assembler::AddrOffsetMap map;
  (void)Assembler::objdump(program, map);
  map.clear();
  (void)Assembler::binobjdump(program, map);
#endif
  return 0;
}
