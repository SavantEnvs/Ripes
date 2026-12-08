// Shared setup for the Ripes fuzz harnesses (mayhem/ layer, not upstream code).
#pragma once
#include <QCoreApplication>
#include <QSettings>
#include <QString>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <string>

#include "processorhandler.h"
#include "processorregistry.h"

namespace ripes_fuzz {

// Ripes' ProcessorHandler, QtConcurrent (ecall trap) and settings expect a Qt
// application object, as in the CLI (main.cpp). Created once; never exec()'d.
inline void initQt() {
  static int argc = 1;
  static char arg0[] = "ripes-fuzz";
  static char *argv[] = {arg0, nullptr};
  // Deliberately never destroyed: tearing it down at exit() races the
  // ProcessorHandler singleton's own static destruction.
  static QCoreApplication *app = nullptr;
  if (!app) {
    setenv("QT_QPA_PLATFORM", "offscreen", 0);
    // RipesSettings persists through QSettings (ProcessorHandler writes the
    // selected processor and extensions, and reads them back on start). Keep
    // that out of the user's $HOME/.config: give each fuzz process a fresh,
    // empty settings dir under $TMPDIR, so no state carries between runs.
    const char *tmp = getenv("TMPDIR");
    static std::string cfg =
        std::string(tmp && *tmp ? tmp : "/tmp") + "/ripes-cfg-XXXXXX";
    if (!mkdtemp(cfg.data())) {
      perror("mkdtemp");
      abort();
    }
    setenv("XDG_CONFIG_HOME", cfg.c_str(), 1);
    QSettings::setPath(QSettings::NativeFormat, QSettings::UserScope,
                       QString::fromStdString(cfg));
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope,
                       QString::fromStdString(cfg));
    app = new QCoreApplication(argc, argv);
  }
}

// Select a processor model (and with it the ISA + assembler) like
// `Ripes --mode cli --proc <id> --isaexts <exts>` does. Only re-selected
// when it changes, so the processor model is the same for equal inputs.
inline void selectProcessor(Ripes::ProcessorID id, const QStringList &exts) {
  static int current = -1;
  static QStringList currentExts;
  if (current != static_cast<int>(id) || currentExts != exts) {
    Ripes::ProcessorHandler::selectProcessor(id, exts);
    current = static_cast<int>(id);
    currentExts = exts;
  }
}

} // namespace ripes_fuzz
