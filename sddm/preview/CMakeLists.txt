cmake_minimum_required(VERSION 3.19)
project(sddm-preview LANGUAGES CXX)

# not part of the shell's build: sddm/preview.sh builds this on its own, into
# the cache, for showing the login theme without sddm installed
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Gui Quick)

add_executable(sddm-preview main.cpp)
target_link_libraries(sddm-preview PRIVATE Qt6::Gui Qt6::Quick)
