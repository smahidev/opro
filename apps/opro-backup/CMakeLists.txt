cmake_minimum_required(VERSION 3.21)
project(opro-backup LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 Test)

add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common ${CMAKE_CURRENT_BINARY_DIR}/opro_common)

file(GLOB opro_backup_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM opro_backup_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(opro_backup_core STATIC ${opro_backup_sources})
target_include_directories(opro_backup_core PUBLIC src)
target_link_libraries(opro_backup_core PUBLIC
  opro_common Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2)
target_compile_options(opro_backup_core PUBLIC -Wall -Wextra)

add_executable(opro-backup src/main.cpp src/resources.qrc)
target_link_libraries(opro-backup PRIVATE opro_backup_core)

enable_testing()
add_executable(opro_backup_tests tests/opro_backup_tests.cpp src/resources.qrc)
target_link_libraries(opro_backup_tests PRIVATE opro_backup_core Qt6::Test)
add_test(NAME opro_backup_tests COMMAND opro_backup_tests)
set_tests_properties(opro_backup_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

include(GNUInstallDirs)
install(TARGETS opro-backup RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/opro-backup.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/opro-backup.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/opro-backup)
