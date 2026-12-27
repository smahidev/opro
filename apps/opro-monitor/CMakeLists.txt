cmake_minimum_required(VERSION 3.21)
project(opro-monitor LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 Test)

add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common ${CMAKE_CURRENT_BINARY_DIR}/opro_common)

file(GLOB opro_monitor_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM opro_monitor_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(opro_monitor_core STATIC ${opro_monitor_sources})
target_include_directories(opro_monitor_core PUBLIC src)
target_link_libraries(opro_monitor_core PUBLIC
  opro_common Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2)
target_compile_options(opro_monitor_core PUBLIC -Wall -Wextra)

add_executable(opro-monitor src/main.cpp src/resources.qrc)
target_link_libraries(opro-monitor PRIVATE opro_monitor_core)

enable_testing()
add_executable(opro_monitor_tests tests/opro_monitor_tests.cpp src/resources.qrc)
target_link_libraries(opro_monitor_tests PRIVATE opro_monitor_core Qt6::Test)
add_test(NAME opro_monitor_tests COMMAND opro_monitor_tests)
set_tests_properties(opro_monitor_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

include(GNUInstallDirs)
install(TARGETS opro-monitor RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/opro-monitor.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/opro-monitor.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/opro-monitor)
