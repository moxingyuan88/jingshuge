//! Shared Rust engine for the `JingShuGe` desktop application and CLI.
//!
//! This crate deliberately starts with a small, UI-independent public surface.
//! Product behavior will be added behind typed APIs and regression tests.

/// Version of the public engine/FFI contract.
pub const ENGINE_API_VERSION: u32 = 1;

/// Returns the crate version embedded at build time.
#[must_use]
pub const fn engine_version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

#[cfg(test)]
mod tests {
    use super::{ENGINE_API_VERSION, engine_version};

    #[test]
    fn exposes_a_versioned_engine_contract() {
        assert_eq!(ENGINE_API_VERSION, 1);
        assert_eq!(engine_version(), "2.0.0-alpha.1");
    }
}