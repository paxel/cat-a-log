//! The one TLS provider of the desktop: `ring`, for what it serves over
//! the LAN and for what it fetches.

use std::sync::Arc;

use rustls::crypto::CryptoProvider;
use ureq::tls::{TlsConfig, TlsConfigBuilder};

#[expect(
    deprecated,
    reason = "ring has no post-quantum key exchange; aws-lc-rs would add a second C library to every build"
)]
pub(crate) fn provider() -> Arc<CryptoProvider> {
    Arc::new(rustls::crypto::ring::default_provider())
}

/// The TLS settings every `ureq` agent starts from. An agent without them
/// has no provider and fails on its first https request.
pub fn client() -> TlsConfigBuilder {
    TlsConfig::builder().unversioned_rustls_crypto_provider(provider())
}
