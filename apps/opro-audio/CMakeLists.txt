cmake_minimum_required(VERSION 3.21)
project(opro-audio LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)

add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common ${CMAKE_CURRENT_BINARY_DIR}/opro_common)

file(GLOB opro_audio_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM opro_audio_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(opro_audio_core STATIC ${opro_audio_sources})
target_include_directories(opro_audio_core PUBLIC src)
target_link_libraries(opro_audio_core PUBLIC
  opro_common Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus)
target_compile_options(opro_audio_core PUBLIC -Wall -Wextra)

add_executable(opro-audio src/main.cpp src/resources.qrc)
target_link_libraries(opro-audio PRIVATE opro_audio_core)

enable_testing()
add_executable(opro_audio_tests tests/opro_audio_tests.cpp src/resources.qrc)
target_link_libraries(opro_audio_tests PRIVATE opro_audio_core Qt6::Test)
add_test(NAME opro_audio_tests COMMAND opro_audio_tests)
set_tests_properties(opro_audio_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

include(GNUInstallDirs)
install(TARGETS opro-audio RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/opro-audio.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/opro-audio.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/opro-audio)
