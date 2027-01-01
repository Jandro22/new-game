cmake_minimum_required(VERSION 3.20)
project(bot_core_smoke LANGUAGES CXX)

set(GODOTCPP_TARGET template_debug CACHE STRING "godot-cpp target")
set(GODOTCPP_BUILD_PROFILE "${CMAKE_CURRENT_SOURCE_DIR}/build_profile.json" CACHE FILEPATH "Binding profile")
add_subdirectory("${GODOT_CPP_SOURCE}" godot-cpp)

add_library(bot_core_smoke SHARED smoke.cpp)
target_compile_features(bot_core_smoke PRIVATE cxx_std_17)
target_link_libraries(bot_core_smoke PRIVATE godot-cpp)
set_target_properties(bot_core_smoke PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "$<1:${CMAKE_CURRENT_SOURCE_DIR}/bin>"
)
