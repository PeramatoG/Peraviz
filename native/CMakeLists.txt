cmake_minimum_required(VERSION 3.21)

set(PERAVIZ_VERSION_FILE "${CMAKE_CURRENT_SOURCE_DIR}/../VERSION")
if(NOT EXISTS "${PERAVIZ_VERSION_FILE}")
    message(FATAL_ERROR "Peraviz VERSION file is missing: ${PERAVIZ_VERSION_FILE}")
endif()
file(READ "${PERAVIZ_VERSION_FILE}" _peraviz_version_raw)
string(STRIP "${_peraviz_version_raw}" PERAVIZ_VERSION)
if(NOT PERAVIZ_VERSION MATCHES "^[0-9]+\\.[0-9]+\\.[0-9]+$")
    message(FATAL_ERROR "Invalid Peraviz VERSION '${PERAVIZ_VERSION}'. Expected MAJOR.MINOR.PATCH without a leading v.")
endif()
project(PeravizNative VERSION "${PERAVIZ_VERSION}" LANGUAGES CXX)

set(PERAVIZ_APPLICATION_NAME "Peraviz")
set(PERAVIZ_DISPLAY_VERSION "${PERAVIZ_VERSION}")
set(PERAVIZ_BUILD_COMMIT "unknown")
set(PERAVIZ_BUILD_TREE "unknown")
find_package(Git QUIET)
if(Git_FOUND)
    execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse --verify HEAD
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/.." OUTPUT_VARIABLE _peraviz_commit
        OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET RESULT_VARIABLE _peraviz_git_status)
    if(_peraviz_git_status EQUAL 0 AND _peraviz_commit MATCHES "^[0-9a-f]+$")
        set(PERAVIZ_BUILD_COMMIT "${_peraviz_commit}")
        execute_process(COMMAND "${GIT_EXECUTABLE}" status --porcelain --untracked-files=no
            WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/.." OUTPUT_VARIABLE _peraviz_changes
            OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET RESULT_VARIABLE _peraviz_git_status)
        if(_peraviz_git_status EQUAL 0)
            if(_peraviz_changes STREQUAL "")
                set(PERAVIZ_BUILD_TREE "clean")
            else()
                set(PERAVIZ_BUILD_TREE "dirty")
            endif()
        endif()
    endif()
endif()
configure_file(
    "${CMAKE_CURRENT_SOURCE_DIR}/src/peraviz_build_version.h.in"
    "${CMAKE_CURRENT_BINARY_DIR}/generated/peraviz_build_version.h"
    @ONLY
)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
include(CTest)
find_package(Threads REQUIRED)
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/GodotCompatibility.cmake")

set(GODOT_CPP_DIR "" CACHE PATH "Path to a local godot-cpp checkout")
option(PERAVIZ_FETCH_GODOT_CPP "Fetch godot-cpp automatically when GODOT_CPP_DIR is not provided" ON)
option(PERAVIZ_BUILD_GDEXTENSION "Build the Godot-facing peraviz_native shared library" ON)
option(PERAVIZ_ENABLE_DMX "Enable DMX input (Art-Net RX)" ON)
option(PERAVIZ_ENABLE_MVR_XCHANGE "Enable MVR-xchange discovery" ON)

# Uses the standalone Peraviz repository root as the Godot project location.
set(PERAVIZ_GODOT_PROJECT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/.." CACHE PATH "Path to the Peraviz Godot project")

if(PERAVIZ_BUILD_GDEXTENSION AND NOT TARGET godot-cpp)
    set(GODOTCPP_API_VERSION "${PERAVIZ_GODOT_API_VERSION}" CACHE STRING "Godot API version targeted by godot-cpp" FORCE)
    message(STATUS "Peraviz Godot contract: runtime ${PERAVIZ_GODOT_RUNTIME_VERSION}, API ${GODOTCPP_API_VERSION}, godot-cpp ${PERAVIZ_GODOT_CPP_REVISION}")
    if(GODOT_CPP_DIR)
        if(EXISTS "${GODOT_CPP_DIR}/CMakeLists.txt")
            add_subdirectory("${GODOT_CPP_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/godot-cpp")
        else()
            message(FATAL_ERROR "GODOT_CPP_DIR was provided but no CMakeLists.txt was found: ${GODOT_CPP_DIR}")
        endif()
    elseif(PERAVIZ_FETCH_GODOT_CPP)
        include(FetchContent)
        FetchContent_Declare(
            godot-cpp
            GIT_REPOSITORY https://github.com/godotengine/godot-cpp.git
            GIT_TAG ${PERAVIZ_GODOT_CPP_REVISION}
        )
        FetchContent_MakeAvailable(godot-cpp)
    else()
        message(FATAL_ERROR "godot-cpp is required. Set GODOT_CPP_DIR or enable PERAVIZ_FETCH_GODOT_CPP.")
    endif()
endif()

set(PERAVIZ_USING_VCPKG OFF)
if(CMAKE_TOOLCHAIN_FILE MATCHES "vcpkg.cmake" OR DEFINED VCPKG_TARGET_TRIPLET)
    set(PERAVIZ_USING_VCPKG ON)
endif()

if(PERAVIZ_USING_VCPKG)
    find_package(tinyxml2 CONFIG REQUIRED)
elseif(NOT tinyxml2_FOUND)
    find_package(tinyxml2 CONFIG QUIET)
endif()
if(NOT TARGET tinyxml2::tinyxml2)
    find_path(TINYXML2_INCLUDE_DIR tinyxml2.h)
    find_library(TINYXML2_LIBRARY tinyxml2)
    if(NOT TINYXML2_INCLUDE_DIR OR NOT TINYXML2_LIBRARY)
        message(FATAL_ERROR "tinyxml2 not found. Install development package or provide tinyxml2Config.cmake")
    endif()
    add_library(tinyxml2::tinyxml2 UNKNOWN IMPORTED)
    set_target_properties(tinyxml2::tinyxml2 PROPERTIES
        IMPORTED_LOCATION "${TINYXML2_LIBRARY}"
        INTERFACE_INCLUDE_DIRECTORIES "${TINYXML2_INCLUDE_DIR}"
    )
endif()

if(PERAVIZ_BUILD_GDEXTENSION AND PERAVIZ_ENABLE_MVR_XCHANGE)
    find_package(mdns CONFIG REQUIRED)
endif()

if(PERAVIZ_USING_VCPKG)
    find_package(libzip CONFIG REQUIRED)
    if(NOT TARGET libzip::zip AND TARGET zip)
        add_library(libzip::zip ALIAS zip)
    endif()
else()
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(LIBZIP REQUIRED IMPORTED_TARGET libzip)
    if(NOT TARGET libzip::zip)
        add_library(libzip::zip INTERFACE IMPORTED)
        target_link_libraries(libzip::zip INTERFACE PkgConfig::LIBZIP)
    endif()
endif()

if(PERAVIZ_BUILD_GDEXTENSION)
add_library(peraviz_native SHARED
    src/document/mvr_document.cpp
    src/document/mvr_document_patch.cpp
    src/document/mvr_document_archive.cpp
    src/document/mvr_document_godot.cpp
    src/peraviz_document_bridge.cpp
    src/peraviz_patch_bridge.cpp
    src/application_options.cpp
    src/hello_world.cpp
    src/archive/zip_archive.cpp
    src/asset_cache.cpp
    src/coordinate_mapper.cpp
    src/mesh_3ds_loader.cpp
    src/peraviz_debug_runtime.cpp
    src/runtime_storage.cpp
    src/scene_model.cpp
    src/scene_setup_preparation.cpp
    src/gdtf_scene_builder.cpp
    src/gdtf_runtime/gdtf_geometry_identity.cpp
    src/mvr_scene_loader.cpp
    src/peraviz_loader.cpp
    src/gobo_vectorizer.cpp
    src/register_types.cpp
    src/entry.cpp
    src/table_model/runtime_table_schema.cpp
    src/table_model/runtime_table.cpp
    src/table_model/perastage_table_schemas.cpp
)

if(PERAVIZ_ENABLE_DMX)
    target_link_libraries(peraviz_native PRIVATE Threads::Threads)
    target_sources(peraviz_native PRIVATE
        src/dmx/dmx_platform.cpp
        src/dmx/udp_socket.cpp
        src/dmx/artnet_dmx_parser.cpp
        src/dmx/artnet_sequence_tracker.cpp
        src/dmx/realtime_subscription.cpp
        src/dmx/realtime_universe_mailbox.cpp
        src/dmx/dmx_universe_cache.cpp
        src/dmx/dmx_network_metadata_cache.cpp
        src/dmx/monitor_capture_budget.cpp
        src/dmx/dmx_universe_decoder.cpp
        src/dmx/artnet_receiver.cpp
        src/dmx/gdtf_xml_reader.cpp
        src/dmx/gdtf_attribute_classifier.cpp
        src/dmx/gdtf_physical_ranges.cpp
        src/dmx/gdtf_gobo_catalog.cpp
        src/dmx/gdtf_control_offsets_resolver.cpp
        src/dmx/fixture_dmx_binding.cpp
        src/peraviz_dmx_receiver.cpp
        src/runtime/runtime_state_sizes.cpp
        src/runtime/peraviz_visual_runtime.cpp
        src/runtime/compiled_evaluation_plan.cpp
        src/runtime/native_worker_pool.cpp
        src/runtime/parallel_evaluation_prefetch.cpp
        src/runtime/visual_runtime_replay.cpp
        src/runtime/visual_runtime_install.cpp
        src/runtime/visual_runtime_evaluation.cpp
    src/runtime/visual_runtime_inversion.cpp
    src/runtime/visual_runtime_repatch.cpp
        src/runtime/visual_runtime_plan.cpp
        src/runtime/visual_runtime_activation.cpp
        src/runtime/realtime_interest_descriptor.cpp
        src/runtime/realtime_dmx_coordinator.cpp
        src/runtime/compiled_runtime_scene_codec.cpp
        src/runtime/color_science.cpp
        src/runtime/visual_frame_schema.cpp
        src/runtime/wheel_runtime_core.cpp
        src/runtime/gobo_motion_evaluator.cpp
        src/runtime/visual_runtime_shutter.cpp
        src/peraviz_mode_bridge.cpp
        src/gdtf_runtime/fixture_mode_preparation.cpp
        src/gdtf_runtime/compiled_gdtf_fixture.cpp
        src/gdtf_runtime/gobo_motion_contract.cpp
        src/gdtf_runtime/mode_master.cpp
        src/gdtf_runtime/auto_span_policy.cpp
        src/gdtf_runtime/runtime_scene_compiler.cpp
        src/presentation/control_groups.cpp
        src/presentation/wheel_presentation_eligibility.cpp
        src/presentation/dense_presentation_state.cpp
        src/presentation/render_emitter_groups.cpp
        src/presentation/render_group_projection.cpp
        src/presentation/async_presentation_pipeline.cpp
        src/presentation/render_group_manifest.cpp
        src/presentation/native_lens_batches.cpp
        src/presentation/native_beam_bindings.cpp
        src/presentation/presentation_beams_godot.cpp
        src/presentation/presentation_material_bindings.cpp
        src/presentation/presentation_shutter_godot.cpp
        src/runtime/shutter_diagnostics_godot.cpp
        src/presentation/presentation_state_godot.cpp
        src/presentation/presentation_async_godot.cpp
        src/runtime/peraviz_visual_runtime_godot.cpp
        src/runtime/visual_runtime_async_godot.cpp
    )
    target_compile_definitions(peraviz_native PRIVATE PERAVIZ_ENABLE_DMX=1)
    if(WIN32)
        target_link_libraries(peraviz_native PRIVATE ws2_32)
    endif()
endif()

if(PERAVIZ_ENABLE_MVR_XCHANGE)
    target_sources(peraviz_native PRIVATE
        src/mvrxchange/mvr_xchange_service_name.cpp
        src/mvrxchange/mvr_xchange_discovery.cpp
        src/mvrxchange/mvr_xchange_packet.cpp
        src/mvrxchange/mvr_xchange_local_station.cpp
        src/mvrxchange/mvr_xchange_transfer.cpp
        src/peraviz_mvr_xchange_client.cpp
    )
    target_compile_definitions(peraviz_native PRIVATE PERAVIZ_ENABLE_MVR_XCHANGE=1)
    target_link_libraries(peraviz_native PRIVATE mdns::mdns)
    if(WIN32)
        target_link_libraries(peraviz_native PRIVATE ws2_32 iphlpapi)
    endif()
endif()

target_include_directories(peraviz_native PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${CMAKE_CURRENT_BINARY_DIR}/generated"
)

target_link_libraries(peraviz_native PRIVATE
    godot-cpp
    tinyxml2::tinyxml2
    libzip::zip
)

set_target_properties(peraviz_native PROPERTIES
    OUTPUT_NAME "peraviz_native"
    UNITY_BUILD OFF
)
endif()

if(PERAVIZ_BUILD_GDEXTENSION AND WIN32)
    add_custom_target(peraviz_native_check_dependencies
        COMMAND ${CMAKE_COMMAND}
            "-DPERAVIZ_TARGET_FILE=$<TARGET_FILE:peraviz_native>"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/check_windows_dependencies.cmake"
        DEPENDS peraviz_native
        COMMENT "Checking peraviz_native for forbidden third-party runtime DLL dependencies"
        VERBATIM
    )
endif()

if(BUILD_TESTING)
    # No Godot or third-party link dependencies: also exercises the macOS
    # fallback for floating-point charconv on Linux/Windows CI.
    add_executable(peraviz_native_mvr_transform_portability_tests
        tests/mvr_transform_portability_test.cpp
    )
    target_include_directories(peraviz_native_mvr_transform_portability_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
    target_compile_definitions(peraviz_native_mvr_transform_portability_tests PRIVATE PERAVIZ_FORCE_PORTABLE_MVR_FLOAT_IO=1)
    add_test(NAME peraviz_native_mvr_transform_portability_tests COMMAND peraviz_native_mvr_transform_portability_tests)

    add_executable(peraviz_native_render_emitter_group_tests
        tests/render_emitter_groups_test.cpp
        src/presentation/control_groups.cpp
        src/presentation/wheel_presentation_eligibility.cpp
        src/presentation/render_emitter_groups.cpp
        src/presentation/render_group_projection.cpp
        src/presentation/dense_presentation_state.cpp
    )
    target_include_directories(peraviz_native_render_emitter_group_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
    add_test(NAME peraviz_native_render_emitter_group_tests COMMAND peraviz_native_render_emitter_group_tests)

    add_executable(peraviz_native_control_group_tests
        tests/presentation_control_groups_test.cpp
        src/presentation/control_groups.cpp
        src/presentation/wheel_presentation_eligibility.cpp
        src/presentation/dense_presentation_state.cpp
    )
    target_include_directories(peraviz_native_control_group_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
    add_test(NAME peraviz_native_control_group_tests COMMAND peraviz_native_control_group_tests)

    add_executable(peraviz_native_dense_presentation_tests
        tests/dense_presentation_state_test.cpp
        src/presentation/control_groups.cpp
        src/presentation/wheel_presentation_eligibility.cpp
        src/presentation/dense_presentation_state.cpp
    )
    target_include_directories(peraviz_native_dense_presentation_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
    add_test(NAME peraviz_native_dense_presentation_tests COMMAND peraviz_native_dense_presentation_tests)

    add_executable(peraviz_native_realtime_dmx_state_tests
        tests/realtime_dmx_state_test.cpp
        src/dmx/artnet_sequence_tracker.cpp
        src/dmx/realtime_subscription.cpp
        src/dmx/realtime_universe_mailbox.cpp
    )
    target_include_directories(peraviz_native_realtime_dmx_state_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
    add_test(NAME peraviz_native_realtime_dmx_state_tests COMMAND peraviz_native_realtime_dmx_state_tests)

    add_executable(peraviz_native_mvr_document_tests
        tests/mvr_document_test.cpp src/document/mvr_document.cpp src/document/mvr_document_patch.cpp
        src/document/mvr_document_archive.cpp src/archive/zip_archive.cpp src/dmx/gdtf_xml_reader.cpp src/runtime_storage.cpp)
    target_include_directories(peraviz_native_mvr_document_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
    target_link_libraries(peraviz_native_mvr_document_tests PRIVATE tinyxml2::tinyxml2 libzip::zip)
    add_test(NAME peraviz_native_mvr_document_tests COMMAND peraviz_native_mvr_document_tests)
    add_executable(peraviz_native_mvr_patch_document_tests
        tests/mvr_patch_document_test.cpp src/document/mvr_document.cpp src/document/mvr_document_patch.cpp
        src/document/mvr_document_archive.cpp src/archive/zip_archive.cpp src/dmx/gdtf_xml_reader.cpp src/runtime_storage.cpp)
    target_include_directories(peraviz_native_mvr_patch_document_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
    target_link_libraries(peraviz_native_mvr_patch_document_tests PRIVATE tinyxml2::tinyxml2 libzip::zip)
    add_test(NAME peraviz_native_mvr_patch_document_tests COMMAND peraviz_native_mvr_patch_document_tests)


    add_executable(peraviz_native_runtime_storage_tests
        tests/runtime_storage_test.cpp
        src/runtime_storage.cpp
    )
    target_include_directories(peraviz_native_runtime_storage_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
    )
    add_test(NAME peraviz_native_runtime_storage_tests COMMAND peraviz_native_runtime_storage_tests)

    add_executable(peraviz_native_scene_asset_lifetime_tests
        tests/scene_asset_lifetime_test.cpp
        src/archive/zip_archive.cpp
        src/asset_cache.cpp
        src/coordinate_mapper.cpp
        src/gdtf_scene_builder.cpp
        src/gdtf_runtime/compiled_gdtf_fixture.cpp
        src/gdtf_runtime/gobo_motion_contract.cpp
        src/gdtf_runtime/mode_master.cpp
        src/gdtf_runtime/gdtf_geometry_identity.cpp
        src/gdtf_runtime/auto_span_policy.cpp
        src/gdtf_runtime/runtime_scene_compiler.cpp
        src/mvr_scene_loader.cpp
        tests/peraviz_debug_runtime_stub.cpp
        src/runtime/color_science.cpp
        src/runtime_storage.cpp
        src/scene_model.cpp
        src/table_model/runtime_table.cpp
        src/table_model/runtime_table_schema.cpp
        src/table_model/perastage_table_schemas.cpp
        src/dmx/fixture_dmx_binding.cpp
        src/dmx/gdtf_attribute_classifier.cpp
        src/dmx/gdtf_control_offsets_resolver.cpp
        src/dmx/gdtf_gobo_catalog.cpp
        src/dmx/gdtf_physical_ranges.cpp
        src/dmx/gdtf_xml_reader.cpp
    )
    target_include_directories(peraviz_native_scene_asset_lifetime_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
    )
    target_link_libraries(peraviz_native_scene_asset_lifetime_tests PRIVATE
        tinyxml2::tinyxml2
        libzip::zip
    )
    add_test(NAME peraviz_native_scene_asset_lifetime_tests COMMAND peraviz_native_scene_asset_lifetime_tests)

    add_executable(peraviz_native_mvr_xchange_tests
        tests/mvr_xchange_service_name_test.cpp
        src/mvrxchange/mvr_xchange_service_name.cpp
        src/mvrxchange/mvr_xchange_packet.cpp
        src/mvrxchange/mvr_xchange_local_station.cpp
        src/mvrxchange/mvr_xchange_transfer.cpp
    )
    target_include_directories(peraviz_native_mvr_xchange_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
    )
    if(WIN32)
        target_link_libraries(peraviz_native_mvr_xchange_tests PRIVATE ws2_32)
    endif()
    add_test(NAME peraviz_native_mvr_xchange_tests COMMAND peraviz_native_mvr_xchange_tests)

    add_executable(peraviz_native_dmx_tests
        tests/gdtf_attribute_classifier_test.cpp
        src/archive/zip_archive.cpp
        src/dmx/gdtf_attribute_classifier.cpp
        src/dmx/gdtf_xml_reader.cpp
    )

    add_executable(peraviz_native_artnet_flow_tests
        tests/dmx_artnet_flow_test.cpp
        src/dmx/artnet_dmx_parser.cpp
        src/dmx/artnet_sequence_tracker.cpp
        src/dmx/artnet_receiver.cpp
        src/dmx/dmx_platform.cpp
        src/dmx/dmx_universe_cache.cpp
        src/dmx/dmx_network_metadata_cache.cpp
        src/dmx/monitor_capture_budget.cpp
        src/dmx/realtime_subscription.cpp
        src/dmx/realtime_universe_mailbox.cpp
        src/dmx/udp_socket.cpp
    )
    target_include_directories(peraviz_native_artnet_flow_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
    )
    if(WIN32)
        target_link_libraries(peraviz_native_artnet_flow_tests PRIVATE ws2_32)
    endif()
    add_test(NAME peraviz_native_artnet_flow_tests COMMAND peraviz_native_artnet_flow_tests)
    target_include_directories(peraviz_native_dmx_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
        "${CMAKE_CURRENT_BINARY_DIR}/generated"
    )
    target_link_libraries(peraviz_native_dmx_tests PRIVATE
        tinyxml2::tinyxml2
        libzip::zip
    )
    add_test(NAME peraviz_native_dmx_tests COMMAND peraviz_native_dmx_tests)

    add_executable(peraviz_native_dmx_e2e_tests
        tests/fixture_dmx_binding_e2e_test.cpp
        src/archive/zip_archive.cpp
        src/asset_cache.cpp
        src/runtime_storage.cpp
        src/dmx/gdtf_attribute_classifier.cpp
        src/dmx/gdtf_control_offsets_resolver.cpp
        src/dmx/gdtf_gobo_catalog.cpp
        src/dmx/gdtf_physical_ranges.cpp
        src/dmx/gdtf_xml_reader.cpp
        src/dmx/fixture_dmx_binding.cpp
    )
    target_include_directories(peraviz_native_dmx_e2e_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
        "${CMAKE_CURRENT_BINARY_DIR}/generated"
    )
    target_link_libraries(peraviz_native_dmx_e2e_tests PRIVATE
        tinyxml2::tinyxml2
        libzip::zip
    )
    add_test(NAME peraviz_native_dmx_e2e_tests COMMAND peraviz_native_dmx_e2e_tests)
    add_executable(peraviz_native_visual_runtime_tests
        tests/control_group_compiler_test.cpp
        src/presentation/control_groups.cpp
        src/presentation/render_emitter_groups.cpp
        src/presentation/wheel_presentation_eligibility.cpp
        tests/automatic_auto_span_test.cpp
        src/gdtf_runtime/fixture_mode_preparation.cpp
        tests/auto_span_test.cpp
        tests/visual_runtime_core_test.cpp
        tests/mvr_inversion_runtime_test.cpp
        tests/shutter_runtime_test.cpp
        tests/shutter_fidelity_test.cpp
        src/coordinate_mapper.cpp
        src/gdtf_scene_builder.cpp
        src/mvr_scene_loader.cpp
        tests/peraviz_debug_runtime_stub.cpp
        src/scene_model.cpp
        src/table_model/runtime_table.cpp
        src/table_model/runtime_table_schema.cpp
        src/table_model/perastage_table_schemas.cpp
        tests/additive_intensity_test.cpp
        tests/direct_presentation_pipeline_test.cpp
        tests/compiled_evaluation_plan_test.cpp
        tests/parallel_presentation_test.cpp
        src/presentation/dense_presentation_state.cpp
        src/presentation/render_group_projection.cpp
        src/presentation/async_presentation_pipeline.cpp
        tests/gobo_selection_runtime_test.cpp
        tests/gobo_motion_contract_integration_test.cpp
        tests/realtime_dmx_coordinator_test.cpp
        tests/realtime_fixture_activation_benchmark.cpp
        tests/realtime_stability_test.cpp
        tests/realtime_dmx_load_harness.cpp
        src/runtime/runtime_state_sizes.cpp
        src/runtime/peraviz_visual_runtime.cpp
        src/runtime/compiled_evaluation_plan.cpp
        src/runtime/native_worker_pool.cpp
        src/runtime/parallel_evaluation_prefetch.cpp
        src/runtime/visual_runtime_replay.cpp
        src/runtime/visual_runtime_install.cpp
        src/runtime/visual_runtime_evaluation.cpp
    src/runtime/visual_runtime_inversion.cpp
    src/runtime/visual_runtime_repatch.cpp
        src/runtime/visual_runtime_plan.cpp
        src/runtime/visual_runtime_activation.cpp
        src/runtime/realtime_interest_descriptor.cpp
        src/runtime/realtime_dmx_coordinator.cpp
        src/runtime/compiled_runtime_scene_codec.cpp
        src/runtime/color_science.cpp
        src/runtime/visual_frame_schema.cpp
        src/runtime/wheel_runtime_core.cpp
        src/runtime/gobo_motion_evaluator.cpp
        src/runtime/visual_runtime_shutter.cpp
        src/gdtf_runtime/compiled_gdtf_fixture.cpp
        src/gdtf_runtime/gobo_motion_contract.cpp
        src/gdtf_runtime/mode_master.cpp
        src/gdtf_runtime/gdtf_geometry_identity.cpp
        src/gdtf_runtime/auto_span_policy.cpp
        src/gdtf_runtime/runtime_scene_compiler.cpp
        src/dmx/fixture_dmx_binding.cpp
        src/dmx/gdtf_attribute_classifier.cpp
        src/dmx/gdtf_control_offsets_resolver.cpp
        src/dmx/gdtf_xml_reader.cpp
        src/dmx/gdtf_physical_ranges.cpp
        src/dmx/gdtf_gobo_catalog.cpp
        src/dmx/artnet_dmx_parser.cpp
        src/dmx/artnet_sequence_tracker.cpp
        src/dmx/artnet_receiver.cpp
        src/dmx/dmx_platform.cpp
        src/dmx/dmx_network_metadata_cache.cpp
        src/dmx/udp_socket.cpp
        src/dmx/realtime_subscription.cpp
        src/dmx/realtime_universe_mailbox.cpp
        src/dmx/dmx_universe_cache.cpp
        src/dmx/monitor_capture_budget.cpp
        src/archive/zip_archive.cpp
        src/asset_cache.cpp
        src/runtime_storage.cpp
    )
    target_link_libraries(peraviz_native_visual_runtime_tests PRIVATE Threads::Threads)
    target_include_directories(peraviz_native_visual_runtime_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
    )
    target_link_libraries(peraviz_native_visual_runtime_tests PRIVATE
        tinyxml2::tinyxml2
        libzip::zip
    )
    if(WIN32)
        target_link_libraries(peraviz_native_visual_runtime_tests PRIVATE ws2_32)
    endif()
    add_test(NAME peraviz_native_visual_runtime_tests COMMAND peraviz_native_visual_runtime_tests)
    add_test(NAME peraviz_native_auto_span_tests COMMAND peraviz_native_visual_runtime_tests --auto-span)
    add_test(NAME peraviz_native_fixture_mode_tests COMMAND peraviz_native_visual_runtime_tests --fixture-mode)
    add_test(NAME peraviz_native_automatic_auto_span_tests COMMAND peraviz_native_visual_runtime_tests --automatic-auto-span)


    add_executable(peraviz_native_gdtf_runtime_schema_tests
        tests/gdtf_runtime_schema_test.cpp
        src/gdtf_runtime/compiled_gdtf_fixture.cpp
        src/gdtf_runtime/gobo_motion_contract.cpp
        src/gdtf_runtime/mode_master.cpp
        src/gdtf_runtime/gdtf_geometry_identity.cpp
        src/archive/zip_archive.cpp
        src/asset_cache.cpp
        src/runtime_storage.cpp
        src/dmx/gdtf_attribute_classifier.cpp
        src/dmx/gdtf_xml_reader.cpp
        src/dmx/gdtf_gobo_catalog.cpp
        src/dmx/gdtf_physical_ranges.cpp
        src/runtime/visual_frame_schema.cpp
        src/runtime/wheel_runtime_core.cpp
        src/runtime/gobo_motion_evaluator.cpp
    )
    target_include_directories(peraviz_native_gdtf_runtime_schema_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
    )
    target_link_libraries(peraviz_native_gdtf_runtime_schema_tests PRIVATE
        tinyxml2::tinyxml2
        libzip::zip
    )
    add_test(NAME peraviz_native_gdtf_runtime_schema_tests COMMAND peraviz_native_gdtf_runtime_schema_tests)

    add_executable(peraviz_native_runtime_table_tests
        tests/runtime_table_model_test.cpp
        src/table_model/runtime_table_schema.cpp
        src/table_model/runtime_table.cpp
        src/table_model/perastage_table_schemas.cpp
    )
    target_include_directories(peraviz_native_runtime_table_tests PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
    )
    add_test(NAME peraviz_native_runtime_table_tests COMMAND peraviz_native_runtime_table_tests)
endif()

if(PERAVIZ_BUILD_GDEXTENSION AND PERAVIZ_GODOT_PROJECT_DIR)
    set(_peraviz_bin_dir "${PERAVIZ_GODOT_PROJECT_DIR}/bin")
    file(MAKE_DIRECTORY "${_peraviz_bin_dir}")

    set_target_properties(peraviz_native PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY "${_peraviz_bin_dir}"
        LIBRARY_OUTPUT_DIRECTORY "${_peraviz_bin_dir}"
    )

    foreach(config Debug Release RelWithDebInfo MinSizeRel)
        string(TOUPPER "${config}" config_upper)
        set_target_properties(peraviz_native PROPERTIES
            RUNTIME_OUTPUT_DIRECTORY_${config_upper} "${_peraviz_bin_dir}"
            LIBRARY_OUTPUT_DIRECTORY_${config_upper} "${_peraviz_bin_dir}"
        )
    endforeach()
endif()
