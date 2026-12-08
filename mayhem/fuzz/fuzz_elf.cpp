// Fuzz Ripes' ELF loading (the CLI's `-t elf` input and the GUI load dialog):
// LoadDialog::validateELFFile then loadElfFile, exactly as CLIRunner does
// (ELFIO section/segment/symbol parsing + libelfin DWARF line tables). Both
// read the file by name, so the input is written to a scratch file.
// RIPES_FUZZ_ISA picks the processor the file is validated against at compile
// time (0 = RV32, 1 = RV64, both with M and C), as a user picks `--proc` for
// the binary they load. Fixed per target: re-selecting the processor rebuilds
// the VSRTL model, which costs far more than loading the ELF.
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <unistd.h>

#include <QFile>

#include "cli/programutilities.h"
#include "fuzz_common.h"
#include "loaddialog.h"

#ifndef RIPES_FUZZ_ISA
#define RIPES_FUZZ_ISA 0
#endif

using namespace Ripes;

static constexpr ProcessorID kProc =
    RIPES_FUZZ_ISA == 1 ? ProcessorID::RV64_SS : ProcessorID::RV32_SS;

static std::string g_path;

extern "C" int LLVMFuzzerInitialize(int *, char ***) {
  ripes_fuzz::initQt();
  ripes_fuzz::selectProcessor(kProc, {"M", "C"});
  const char *tmp = getenv("TMPDIR");
  std::string tmpl = std::string(tmp && *tmp ? tmp : "/tmp") + "/ripes-elf-XXXXXX";
  int fd = mkstemp(tmpl.data());
  if (fd < 0) {
    perror("mkstemp");
    abort();
  }
  close(fd);
  g_path = tmpl;
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  FILE *f = fopen(g_path.c_str(), "wb");
  if (!f)
    abort();
  if (size && fwrite(data, 1, size, f) != size)
    abort();
  fclose(f);

  QFile file(QString::fromStdString(g_path));
  if (!file.open(QIODevice::ReadOnly))
    abort();
  auto info = LoadDialog::validateELFFile(file);
  if (!info.valid)
    return 0;
  Program p;
  (void)loadElfFile(p, file);
  return 0;
}
