cmake_minimum_required(VERSION 3.20)
project(pvlds_bridge CXX)

# The official OpenXR SDK: headers for the bridge, and openxr_loader.dll
# built beside it (the bridge loads the DLL at run time).
include(FetchContent)
set(BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(BUILD_API_LAYERS OFF CACHE BOOL "" FORCE)
set(DYNAMIC_LOADER ON CACHE BOOL "" FORCE)
FetchContent_Declare(openxr
    GIT_REPOSITORY https://github.com/KhronosGroup/OpenXR-SDK.git
    GIT_TAG release-1.1.65)
FetchContent_MakeAvailable(openxr)

add_executable(pvlds_bridge WIN32 src/pvlds_bridge.cpp)
set_target_properties(pvlds_bridge PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)
target_include_directories(pvlds_bridge PRIVATE ${openxr_SOURCE_DIR}/include)
target_compile_definitions(pvlds_bridge PRIVATE UNICODE _UNICODE)
target_link_libraries(pvlds_bridge PRIVATE d3d11 dxgi ole32 windowscodecs uuid shell32)
if(MSVC)
    target_link_options(pvlds_bridge PRIVATE /ENTRY:wWinMainCRTStartup)
else()
    target_link_options(pvlds_bridge PRIVATE -municode -static -static-libgcc -static-libstdc++)
endif()

add_dependencies(pvlds_bridge openxr_loader)
add_custom_command(TARGET pvlds_bridge POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
        $<TARGET_FILE:openxr_loader> $<TARGET_FILE_DIR:pvlds_bridge>)
