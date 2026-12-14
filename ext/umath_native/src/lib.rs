//! Umath Native Extension
//!
//! The MRI tier of umath: it compiles the engine's umath-rs crate
//! with its magnus bindings enabled.

use magnus::{Error, Ruby};

/// Initialize the Umath native extension
///
/// This sets up Umath::Native with the transport queries and the two
/// parse requests from umath-rs.
#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The native surface is Ractor-callable: a parse is strings in, JSON
    // out, through the engine's own immutable artifact tables. No Ruby
    // object is retained across a call.
    unsafe { rb_sys::rb_ext_ractor_safe(true) };

    umath::ruby::init(ruby)
}
