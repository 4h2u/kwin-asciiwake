cmake_minimum_required(VERSION 3.20)
project(themeoutline LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(ECM REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
find_package(KWin REQUIRED)
find_package(KDecoration3 REQUIRED)
find_package(KF6Config REQUIRED)
find_package(Qt6 REQUIRED COMPONENTS Core Gui Svg Widgets)

list(APPEND CMAKE_AUTOMOC_MACRO_NAMES
    KWIN_EFFECT_FACTORY
    KWIN_EFFECT_FACTORY_SUPPORTED
    KWIN_EFFECT_FACTORY_ENABLED
    KWIN_EFFECT_FACTORY_SUPPORTED_ENABLED
)

add_library(themeoutline MODULE src/effect.cpp)
target_link_libraries(themeoutline PRIVATE
    KWin::kwin
    KDecoration3::KDecoration
    KF6::ConfigCore
    Qt6::Core
    Qt6::Gui
    Qt6::Svg
)
set_target_properties(themeoutline PROPERTIES PREFIX "" OUTPUT_NAME "winborder43")

include(CTest)
if(BUILD_TESTING)
    add_executable(csd_corners_test tests/csd_corners_test.cpp)
    target_link_libraries(csd_corners_test PRIVATE Qt6::Core Qt6::Gui)
    add_test(NAME csd_corners COMMAND csd_corners_test)
endif()
