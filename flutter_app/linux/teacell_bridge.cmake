# F2 native bridge hook: build libteacell_bridge.so and install it into bundle/lib.
# The runner already installs with RPATH "$ORIGIN/lib" (see linux/CMakeLists.txt).
get_filename_component(TEACELL_REPO_ROOT "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
set(TEACELL_CARGO_TARGET_DIR "${TEACELL_REPO_ROOT}/build-cache/target")

if(CMAKE_SYSTEM_PROCESSOR MATCHES "aarch64|arm64|ARM64")
  set(TEACELL_TARGET_TRIPLE "aarch64-unknown-linux-gnu")
else()
  set(TEACELL_TARGET_TRIPLE "x86_64-unknown-linux-gnu")
endif()

if(DEFINED ENV{HEIF_BINARIES_DIR} AND EXISTS "$ENV{HEIF_BINARIES_DIR}")
  set(TEACELL_HEIF_DIR "$ENV{HEIF_BINARIES_DIR}")
elseif(EXISTS "${TEACELL_REPO_ROOT}/crates/teacell-core/native/heif/${TEACELL_TARGET_TRIPLE}")
  set(TEACELL_HEIF_DIR "${TEACELL_REPO_ROOT}/crates/teacell-core/native/heif/${TEACELL_TARGET_TRIPLE}")
else()
  message(FATAL_ERROR
    "HEIF native libraries are not prepared for ${TEACELL_TARGET_TRIPLE}. "
    "Run `npm run prepare-heif-libraries -- --target ${TEACELL_TARGET_TRIPLE}` before `flutter build linux`.")
endif()

find_program(TEACELL_CARGO_EXECUTABLE cargo
  HINTS "$ENV{HOME}/.cargo/bin" "$ENV{CARGO_HOME}/bin"
)
if(NOT TEACELL_CARGO_EXECUTABLE)
  message(FATAL_ERROR "cargo not found; install the Rust toolchain before building the Linux runner.")
endif()

add_custom_target(teacell_bridge_build ALL
  COMMAND "${CMAKE_COMMAND}" -E env
    "HEIF_BINARIES_DIR=${TEACELL_HEIF_DIR}"
    "CARGO_TARGET_DIR=${TEACELL_CARGO_TARGET_DIR}"
    "${TEACELL_CARGO_EXECUTABLE}" build --package teacell-bridge
    --profile $<IF:$<CONFIG:Debug>,dev,release>
  WORKING_DIRECTORY "${TEACELL_REPO_ROOT}"
  VERBATIM
  COMMENT "Building libteacell_bridge.so (flutter_rust_bridge 2.13.0)"
)
add_dependencies(${BINARY_NAME} teacell_bridge_build)

# Make the "$ORIGIN/lib" lookup explicit for the bundle executable.
set_target_properties(${BINARY_NAME} PROPERTIES
  INSTALL_RPATH "$ORIGIN/lib"
  BUILD_RPATH "$ORIGIN/lib"
)

set(TEACELL_BRIDGE_DEBUG_SO "${TEACELL_CARGO_TARGET_DIR}/debug/libteacell_bridge.so")
set(TEACELL_BRIDGE_RELEASE_SO "${TEACELL_CARGO_TARGET_DIR}/release/libteacell_bridge.so")
install(
  FILES "$<IF:$<CONFIG:Debug>,${TEACELL_BRIDGE_DEBUG_SO},${TEACELL_BRIDGE_RELEASE_SO}>"
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)
