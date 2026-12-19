//! The only surface the Flutter package sees from its Rust core.
//!
//! The package core is intentionally limited to ambient-light frame analysis.
//! Host apps inject media resolution and subtitle fetching through Dart
//! `PlayerServices` callbacks.

/// Player-owned Rust runtime: ambient frame analysis.
#[flutter_rust_bridge::frb(opaque)]
pub struct PlayerCore {
    _private: (),
}

impl PlayerCore {
    /// Boot the bridge handle. Called once from Dart after `RustLib.init()`.
    #[flutter_rust_bridge::frb(sync)]
    pub fn new() -> Self {
        Self { _private: () }
    }

    /// Extract `[left, right, bottom, top, primary]` glow colors as `0xRRGGBB`
    /// from a small RGBA frame.
    pub fn ambient_palette(&self, rgba: Vec<u8>, width: u32, height: u32) -> Vec<u32> {
        crate::ambient::analyze(&rgba, width, height)
    }

    /// Blur a small RGBA frame and return PNG bytes for the ambient backdrop.
    pub fn ambient_frame(&self, rgba: Vec<u8>, width: u32, height: u32) -> Vec<u8> {
        crate::ambient::blurred_png(&rgba, width, height)
    }
}

impl Default for PlayerCore {
    fn default() -> Self {
        Self::new()
    }
}
