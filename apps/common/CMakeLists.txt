if(NOT TARGET opro_common)
  find_package(Qt6 REQUIRED COMPONENTS Core Gui Network)
  add_library(opro_common STATIC
    theme.h
    theme.cpp
    translator.h
    translator.cpp
  )
  target_include_directories(opro_common PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
  target_link_libraries(opro_common PUBLIC Qt6::Core Qt6::Gui Qt6::Network)
  target_compile_options(opro_common PUBLIC -Wall -Wextra)
endif()
