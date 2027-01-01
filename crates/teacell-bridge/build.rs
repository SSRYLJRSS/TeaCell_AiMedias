fn main() {
    let os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let env = std::env::var("CARGO_CFG_TARGET_ENV").unwrap_or_default();
    if os == "windows" && env == "msvc" {
        embed_test_common_controls_manifest();
    }
}

/// Workspace feature unification enables `rfd/common-controls-v6` through
/// `tauri-plugin-dialog`. `teacell-core` embeds the manifest for its own test
/// binaries; bridge test binaries also link `rfd::MessageDialog` and need the
/// same Common-Controls v6 dependency to load `TaskDialogIndirect`.
fn embed_test_common_controls_manifest() {
    let out_dir =
        std::path::PathBuf::from(std::env::var("OUT_DIR").expect("Cargo did not set OUT_DIR"));
    let manifest_path = out_dir.join("teacell-common-controls.manifest");
    std::fs::write(
        &manifest_path,
        r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <dependency>
    <dependentAssembly>
      <assemblyIdentity
        type="win32"
        name="Microsoft.Windows.Common-Controls"
        version="6.0.0.0"
        processorArchitecture="*"
        publicKeyToken="6595b64144ccf1df"
        language="*"
      />
    </dependentAssembly>
  </dependency>
</assembly>
"#,
    )
    .expect("write Common-Controls manifest");
    println!("cargo:rustc-link-arg=/MANIFEST:EMBED");
    println!(
        "cargo:rustc-link-arg=/MANIFESTINPUT:{}",
        manifest_path.display()
    );
}
