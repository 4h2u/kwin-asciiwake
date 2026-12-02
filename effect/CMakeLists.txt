cmake_minimum_required(VERSION 3.20)
project(asciiwake_effect)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_AUTOMOC ON)
find_package(ECM REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
find_package(KWin REQUIRED)
find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml Quick Widgets Network Concurrent DBus)

add_library(asciiwake MODULE src/click_effect.cpp)
target_link_libraries(asciiwake PRIVATE KWin::kwin Qt6::Core Qt6::Qml Qt6::Quick Qt6::DBus)
set_target_properties(asciiwake PROPERTIES PREFIX "" OUTPUT_NAME "asciiwakeclick")
install(TARGETS asciiwake DESTINATION lib/qt6/plugins/kwin/effects/plugins)
