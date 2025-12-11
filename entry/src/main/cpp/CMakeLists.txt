# the minimum version of CMake.
cmake_minimum_required(VERSION 3.5.0)
project(AnyImagingReader)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

include_directories(${NATIVERENDER_ROOT_PATH}
                    ${NATIVERENDER_ROOT_PATH}/include
                    )

add_library(entry SHARED napi_init.cpp get_pixel_values.cpp)
#add_library(test_c SHARED test_c.cpp)
add_library(dicomhero6 SHARED IMPORTED)
set_target_properties(dicomhero6 PROPERTIES IMPORTED_LOCATION ${NATIVERENDER_ROOT_PATH}/libs/${OHOS_ARCH}/libdicomhero6.so.6)
target_link_libraries(entry PUBLIC libace_napi.z.so dicomhero6 libhilog_ndk.z.so libpixelmap_ndk.z.so)