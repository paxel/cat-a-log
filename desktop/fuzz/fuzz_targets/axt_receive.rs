//! An AXT file comes from another app: inspecting any bytes, and for a file
//! that inspects, planning and applying it into a fresh Catalog through the
//! record mapping (cat-1042), ends in a result or an error, never a panic.
#![no_main]

use catlog_core::Catalog;
use catlog_core::axt_receive::{apply_receive, inspect_file, plan_receive};
use libfuzzer_sys::fuzz_target;

fuzz_target!(|bytes: &[u8]| {
    let Ok(dir) = tempfile::tempdir() else {
        return;
    };
    let Ok(mut catalog) = Catalog::open(dir.path()) else {
        return;
    };
    if catalog.set_author("Fuzz").is_err() {
        return;
    }
    let Ok(preview) = inspect_file(&catalog, bytes) else {
        return;
    };
    let Ok(plan) = plan_receive(&mut catalog, preview) else {
        return;
    };
    let _ = apply_receive(&mut catalog, &plan, true);
});
