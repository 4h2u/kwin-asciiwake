cmake_minimum_required(VERSION 3.20)
project(asciiwake_layer LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Quick Qml)
find_package(LayerShellQt REQUIRED)

add_executable(asciiwake-layer main.cpp)
target_link_libraries(asciiwake-layer PRIVATE
    Qt6::Core Qt6::Gui Qt6::Quick Qt6::Qml
    LayerShellQt::Interface)
target_compile_definitions(asciiwake-layer PRIVATE
    AW_QML_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
