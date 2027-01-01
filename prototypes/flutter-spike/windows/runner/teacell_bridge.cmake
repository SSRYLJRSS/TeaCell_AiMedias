# F0 probe manual native bundling hook.
# Mirrors the future F2 shape: the Rust cdylib is built by scripts/build.ps1
# (cargo) before Flutter build/test, then copied next to the runner executable.
set(SPIKE_BRIDGE_DEBUG "${CMAKE_CURRENT_SOURCE_DIR}/../rust/target/debug/flutter_spike_bridge.dll")
set(SPIKE_BRIDGE_RELEASE "${CMAKE_CURRENT_SOURCE_DIR}/../rust/target/release/flutter_spike_bridge.dll")
set(SPIKE_LIBMPV "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/libmpv/libmpv-2.dll")

install(FILES "$<IF:$<CONFIG:Debug>,${SPIKE_BRIDGE_DEBUG},${SPIKE_BRIDGE_RELEASE}>"
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(EXISTS "${SPIKE_LIBMPV}")
  install(FILES "${SPIKE_LIBMPV}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
else()
  message(FATAL_ERROR "Missing libmpv-2.dll at ${SPIKE_LIBMPV}; run scripts/prepare-libmpv.ps1 first.")
endif()
