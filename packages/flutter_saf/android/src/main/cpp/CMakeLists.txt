cmake_minimum_required(VERSION 3.22.1)

project("flutter-saf")

add_link_options("-Wl,--build-id=none")
add_library(${CMAKE_PROJECT_NAME} SHARED
        pathwrapper.cpp)

target_link_libraries(${CMAKE_PROJECT_NAME}
        android
        log)
target_link_options(${CMAKE_PROJECT_NAME} PRIVATE "-Wl,-z,max-page-size=16384")
