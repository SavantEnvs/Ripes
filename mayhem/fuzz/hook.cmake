# Injected with -DCMAKE_PROJECT_Ripes_INCLUDE=<this file> by mayhem/build.sh (fuzz build only):
# once upstream's top-level CMakeLists.txt has defined ripes_lib, add the fuzz harness targets.
set(RIPES_FUZZ_DIR "${CMAKE_CURRENT_LIST_DIR}")
cmake_language(DEFER DIRECTORY "${CMAKE_SOURCE_DIR}" CALL include "${RIPES_FUZZ_DIR}/targets.cmake")
