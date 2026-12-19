//! FFI facade for the standalone `yt_player` package.
//!
//! The package owns its ambient-light analyzer and FFI surface. Media
//! resolution and subtitle fetching stay in the host application and are
//! injected through `PlayerServices` callbacks.

// Only `PlayerCore::ambient_palette` / `ambient_frame` are part of the FFI
// surface; the pure Rust helpers stay testable on their own.
#[flutter_rust_bridge::frb(ignore)]
pub mod ambient;
pub mod api;

mod frb_generated;

pub use api::*;
