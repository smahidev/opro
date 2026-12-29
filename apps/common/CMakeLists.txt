if(NOT TARGET opro_common)
  set(CMAKE_AUTOMOC ON)
  set(CMAKE_AUTORCC ON)
  find_package(Qt6 REQUIRED COMPONENTS Core Gui Network DBus)
  add_library(opro_common STATIC
    commonresources.h
    commonresources.cpp
    filepicker.h
    filepicker.cpp
    humanerrors.h
    humanerrors.cpp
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
  set(OPRO_VERSION_FILE "${CMAKE_CURRENT_LIST_DIR}/../../VERSION")
  if(EXISTS "${OPRO_VERSION_FILE}")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${OPRO_VERSION_FILE}")
    file(STRINGS "${OPRO_VERSION_FILE}" OPRO_VERSION_LINES LIMIT_COUNT 1)
    list(GET OPRO_VERSION_LINES 0 OPRO_VERSION_STR)
    string(STRIP "${OPRO_VERSION_STR}" OPRO_VERSION_STR)
  else()
    set(OPRO_VERSION_STR "2.0.0")
  endif()
  target_compile_definitions(opro_common PUBLIC OPRO_SUITE_VERSION="${OPRO_VERSION_STR}")
endif()
