cmake_minimum_required(VERSION 3.21)
project(PeraNet LANGUAGES CXX)
include(CTest)
find_package(Threads REQUIRED)

add_library(PeraNet STATIC
    src/artnet_dmx_parser.cpp
    src/artnet_receiver.cpp
    src/sacn_receiver.cpp
    src/artnet_sequence_tracker.cpp
    src/dmx_network_metadata_cache.cpp
    src/dmx_platform.cpp
    src/dmx_universe_cache.cpp
    src/monitor_capture_budget.cpp
    src/realtime_subscription.cpp
    src/realtime_universe_mailbox.cpp
    src/udp_socket.cpp
)
target_compile_features(PeraNet PUBLIC cxx_std_17)
target_include_directories(PeraNet PUBLIC include)
set_target_properties(PeraNet PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_link_libraries(PeraNet PRIVATE Threads::Threads)
if(WIN32)
    target_link_libraries(PeraNet PRIVATE ws2_32)
endif()

if(BUILD_TESTING)
    function(peranet_test name source)
        add_executable(${name} tests/${source}.cpp)
        target_include_directories(${name} PRIVATE src)
        target_link_libraries(${name} PRIVATE PeraNet Threads::Threads)
        add_test(NAME ${name} COMMAND ${name})
    endfunction()
    peranet_test(peraviz_native_realtime_dmx_state_tests realtime_dmx_state_test)
    peranet_test(peranet_adapter_tests adapter_test)
    peranet_test(peranet_sacn_tests sacn_test)
    peranet_test(peraviz_native_artnet_flow_tests dmx_artnet_flow_test)
endif()
