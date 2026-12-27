if(NOT TARGET opro_common)
  set(CMAKE_AUTOMOC ON)
  set(CMAKE_AUTORCC ON)
  find_package(Qt6 REQUIRED COMPONENTS Core Gui Network DBus)
  add_library(opro_common STATIC
    commonresources.h
    commonresources.cpp
    filepicker.h
    filepicker.cpp
    portalfilepicker.h
    portalfilepicker.cpp
    theme.h
    theme.cpp
    translator.h
    translator.cpp
    opro_common.qrc
  )
  target_include_directories(opro_common PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
  target_link_libraries(opro_common PUBLIC Qt6::Core Qt6::Gui Qt6::Network Qt6::DBus)
  target_compile_options(opro_common PUBLIC -Wall -Wextra)
  target_compile_definitions(opro_common PUBLIC OPRO_SUITE_VERSION="1.16.0")
endif()
