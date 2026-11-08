cmake_minimum_required(VERSION 3.14)

set(EPHEMERAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ephemeral")

include(${EPHEMERAL_DIR}/generated_config.cmake OPTIONAL)

set(WRAPPER_ROOT "${EPHEMERAL_DIR}/cpp_client_wrapper")

if (NOT DEFINED FLUTTER_TARGET_PLATFORM)
  set(FLUTTER_TARGET_PLATFORM "windows-x64")
endif()

set(FLUTTER_LIBRARY "${EPHEMERAL_DIR}/flutter_windows.dll")

add_library(flutter INTERFACE)
target_include_directories(flutter INTERFACE
  "${EPHEMERAL_DIR}"
)
target_link_libraries(flutter INTERFACE "${FLUTTER_LIBRARY}.lib")

add_custom_command(
  OUTPUT ${FLUTTER_LIBRARY}
  COMMAND ${CMAKE_COMMAND} -E echo "Flutter Windows Ephemeral Build"
)
add_custom_target(flutter_assemble DEPENDS "${FLUTTER_LIBRARY}")
