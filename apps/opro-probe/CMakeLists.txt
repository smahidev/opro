cmake_minimum_required(VERSION 3.20)
project(opro-probe LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_executable(opro-probe src/main.cpp)
target_compile_options(opro-probe PRIVATE -Wall -Wextra -Wpedantic)

include(GNUInstallDirs)
install(TARGETS opro-probe RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

include(CTest)
if(BUILD_TESTING)
  add_test(NAME opro_probe_self_test COMMAND opro-probe --self-test)
endif()
