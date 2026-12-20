cmake_minimum_required(VERSION 3.21)
project(PowerNotchLogic LANGUAGES CXX)

find_package(Qt6 6.2 REQUIRED COMPONENTS Core Qml)

set(CMAKE_AUTOMOC ON)

add_library(powernotchlogicplugin MODULE
    PowerNotchLogicPlugin.cpp
    PowerNotchGeometry.cpp
    PowerNotchGeometry.h
)

target_compile_features(powernotchlogicplugin PRIVATE cxx_std_17)
target_link_libraries(powernotchlogicplugin PRIVATE Qt6::Core Qt6::Qml)

set(IMPORT_DIR "${CMAKE_CURRENT_BINARY_DIR}/Dotfiles/PowerNotchLogic")
set_target_properties(powernotchlogicplugin PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY "${IMPORT_DIR}"
)

file(MAKE_DIRECTORY "${IMPORT_DIR}")
configure_file(qmldir "${IMPORT_DIR}/qmldir" COPYONLY)
configure_file(plugins.qmltypes "${IMPORT_DIR}/plugins.qmltypes" COPYONLY)

install(TARGETS powernotchlogicplugin
    LIBRARY DESTINATION lib/qt6/qml/Dotfiles/PowerNotchLogic
)
install(FILES qmldir plugins.qmltypes
    DESTINATION lib/qt6/qml/Dotfiles/PowerNotchLogic
)
