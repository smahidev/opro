cmake_minimum_required(VERSION 3.21)
project(opro-devices LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 Test)

add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common ${CMAKE_CURRENT_BINARY_DIR}/opro_common)

file(GLOB opro_devices_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM opro_devices_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(opro_devices_core STATIC ${opro_devices_sources})
target_include_directories(opro_devices_core PUBLIC src)
target_link_libraries(opro_devices_core PUBLIC
  opro_common Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2)
target_compile_options(opro_devices_core PUBLIC -Wall -Wextra)

add_executable(opro-devices src/main.cpp src/resources.qrc)
target_link_libraries(opro-devices PRIVATE opro_devices_core)

enable_testing()
add_executable(opro_devices_tests tests/opro_devices_tests.cpp src/resources.qrc)
target_link_libraries(opro_devices_tests PRIVATE opro_devices_core Qt6::Test)
add_test(NAME opro_devices_tests COMMAND opro_devices_tests)
set_tests_properties(opro_devices_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

include(GNUInstallDirs)
install(TARGETS opro-devices RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/opro-devices.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/opro-devices.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/opro-devices)
