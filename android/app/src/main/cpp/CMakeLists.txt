cmake_minimum_required(VERSION 3.18)
project(llama_bridge)

# Your bridge library
add_library(llama_bridge SHARED
    llama_bridge.cpp
)

# Prebuilt .so locations
set(JNI_DIR ${CMAKE_SOURCE_DIR}/../jniLibs/${ANDROID_ABI})

add_library(llama     SHARED IMPORTED)
add_library(ggml      SHARED IMPORTED)
add_library(ggml_base SHARED IMPORTED)
add_library(ggml_cpu  SHARED IMPORTED)
add_library(mtmd      SHARED IMPORTED)

set_target_properties(llama     PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libllama.so)
set_target_properties(ggml      PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libggml.so)
set_target_properties(ggml_base PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libggml-base.so)
set_target_properties(ggml_cpu  PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libggml-cpu.so)
set_target_properties(mtmd      PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libmtmd.so)

# Headers
target_include_directories(llama_bridge PRIVATE
    ${CMAKE_SOURCE_DIR}
    ${CMAKE_SOURCE_DIR}/include
)

target_link_libraries(llama_bridge
    llama ggml ggml_base ggml_cpu mtmd
    android log
)

target_compile_features(llama_bridge PRIVATE cxx_std_17)