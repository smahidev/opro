cmake_minimum_required(VERSION 3.21)
project(opro-installer LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 Test)

add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common ${CMAKE_CURRENT_BINARY_DIR}/opro_common)

file(GLOB opro_installer_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM opro_installer_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(opro_installer_core STATIC ${opro_installer_sources})
target_include_directories(opro_installer_core PUBLIC src)
target_link_libraries(opro_installer_core PUBLIC
  opro_common Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2)
target_compile_options(opro_installer_core PUBLIC -Wall -Wextra)

add_executable(opro-installer src/main.cpp src/resources.qrc)
target_link_libraries(opro-installer PRIVATE opro_installer_core)

enable_testing()
add_executable(opro_installer_tests tests/opro_installer_tests.cpp src/resources.qrc)
target_link_libraries(opro_installer_tests PRIVATE opro_installer_core Qt6::Test)
target_compile_definitions(opro_installer_tests PRIVATE SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
add_test(NAME opro_installer_tests COMMAND opro_installer_tests)
set_tests_properties(opro_installer_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

include(GNUInstallDirs)
install(TARGETS opro-installer RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/opro-installer.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/opro-installer.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/opro-installer)
