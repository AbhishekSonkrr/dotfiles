cmake_minimum_required(VERSION 3.21)
project(CustomNotchLogic LANGUAGES CXX)

find_package(Qt6 6.2 REQUIRED COMPONENTS Core Qml)

set(CMAKE_AUTOMOC ON)

add_library(customnotchlogicplugin MODULE
    CustomNotchLogicPlugin.cpp
    CustomNotchDataLogic.cpp
    CustomNotchDataLogic.h
    LockNotchState.cpp
    LockNotchState.h
)

target_compile_features(customnotchlogicplugin PRIVATE cxx_std_17)
target_link_libraries(customnotchlogicplugin PRIVATE Qt6::Core Qt6::Qml)

set(IMPORT_DIR "${CMAKE_CURRENT_BINARY_DIR}/Dotfiles/CustomNotchLogic")
set_target_properties(customnotchlogicplugin PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY "${IMPORT_DIR}"
)

file(MAKE_DIRECTORY "${IMPORT_DIR}")
configure_file(qmldir "${IMPORT_DIR}/qmldir" COPYONLY)
configure_file(plugins.qmltypes "${IMPORT_DIR}/plugins.qmltypes" COPYONLY)

install(TARGETS customnotchlogicplugin
    LIBRARY DESTINATION lib/qt6/qml/Dotfiles/CustomNotchLogic
)
install(FILES qmldir plugins.qmltypes
    DESTINATION lib/qt6/qml/Dotfiles/CustomNotchLogic
)
