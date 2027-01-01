# F2 native bridge hook: build and bundle teacell_bridge.dll next to the runner.
# Cargo's target directory is pinned to the workspace cache (build-cache/target).
get_filename_component(TEACELL_REPO_ROOT "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
set(TEACELL_CARGO_TARGET_DIR "${TEACELL_REPO_ROOT}/build-cache/target")

if(CMAKE_SYSTEM_PROCESSOR MATCHES "ARM64|arm64|aarch64")
  set(TEACELL_TARGET_TRIPLE "aarch64-pc-windows-msvc")
else()
  set(TEACELL_TARGET_TRIPLE "x86_64-pc-windows-msvc")
endif()

if(DEFINED ENV{HEIF_BINARIES_DIR} AND EXISTS "$ENV{HEIF_BINARIES_DIR}")
  set(TEACELL_HEIF_DIR "$ENV{HEIF_BINARIES_DIR}")
elseif(EXISTS "${TEACELL_REPO_ROOT}/crates/teacell-core/native/heif/${TEACELL_TARGET_TRIPLE}")
  set(TEACELL_HEIF_DIR "${TEACELL_REPO_ROOT}/crates/teacell-core/native/heif/${TEACELL_TARGET_TRIPLE}")
else()
  message(FATAL_ERROR
    "HEIF native libraries are not prepared for ${TEACELL_TARGET_TRIPLE}. "
    "Run `npm run prepare-heif-libraries -- --target ${TEACELL_TARGET_TRIPLE}` before `flutter build windows`.")
endif()

find_program(TEACELL_CARGO_EXECUTABLE cargo
  HINTS "$ENV{USERPROFILE}/.cargo/bin" "$ENV{CARGO_HOME}/bin"
)
if(NOT TEACELL_CARGO_EXECUTABLE)
  message(FATAL_ERROR "cargo not found; install the Rust toolchain before building the Windows runner.")
endif()

# Build the FRB cdylib as part of every runner build (incremental, usually <1s).
# Debug -> dev profile (target/debug); Profile/Release -> release profile.
add_custom_target(teacell_bridge_build ALL
  COMMAND "${CMAKE_COMMAND}" -E env
    "HEIF_BINARIES_DIR=${TEACELL_HEIF_DIR}"
    "CARGO_TARGET_DIR=${TEACELL_CARGO_TARGET_DIR}"
    "${TEACELL_CARGO_EXECUTABLE}" build --package teacell-bridge
    --profile $<IF:$<CONFIG:Debug>,dev,release>
  WORKING_DIRECTORY "${TEACELL_REPO_ROOT}"
  VERBATIM
  COMMENT "Building teacell_bridge.dll (flutter_rust_bridge 2.13.0)"
)
add_dependencies(${BINARY_NAME} teacell_bridge_build)

set(TEACELL_BRIDGE_DEBUG_DLL "${TEACELL_CARGO_TARGET_DIR}/debug/teacell_bridge.dll")
set(TEACELL_BRIDGE_RELEASE_DLL "${TEACELL_CARGO_TARGET_DIR}/release/teacell_bridge.dll")
# The runner subdirectory is configured before the top-level CMakeLists sets
# INSTALL_BUNDLE_LIB_DIR, so copy beside the linked executable at build time
# (the same directory the Flutter install step bundles).
add_custom_command(
  TARGET ${BINARY_NAME} POST_BUILD
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different
    "$<IF:$<CONFIG:Debug>,${TEACELL_BRIDGE_DEBUG_DLL},${TEACELL_BRIDGE_RELEASE_DLL}>"
    "$<TARGET_FILE_DIR:${BINARY_NAME}>/teacell_bridge.dll"
  COMMENT "Copying teacell_bridge.dll next to the runner executable"
  VERBATIM)
