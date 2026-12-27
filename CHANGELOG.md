# Changelog

All notable changes to cat(a)log are documented in this file.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning: [SemVer](https://semver.org/).

## [2.7.0]

### Added
- Shares with apps, on the phone and the desktop: send cats to other apps as AXT files and open the ones other apps send ([cat-1039](https://github.com/paxel/cat-a-log/issues/223), [cat-1043](https://github.com/paxel/cat-a-log/issues/227)).
- What a share sends stands per app, with ticks for appointments, values, chores, photos and the other fields; open an AXT file from another app with a preview of what it brings, accept or block the app, and undo what it changed; `.axt` files open in cat(a)log; the clowders the cats lived in go along as places with their responsible person, and a received place becomes a clowder; a cat's mother and father go along as its parents, and every move as a stay at its clowder, which becomes a move of the received cat ([cat-1039](https://github.com/paxel/cat-a-log/issues/223), [cat-1043](https://github.com/paxel/cat-a-log/issues/227), [cat-1044](https://github.com/paxel/cat-a-log/issues/228), [cat-1045](https://github.com/paxel/cat-a-log/issues/229), [cat-1046](https://github.com/paxel/cat-a-log/issues/230)).
- Pair the phone with the desktop under Shares with apps: the desktop shows a code, the phone scans it, and other apps then see one sender for both ([cat-1047](https://github.com/paxel/cat-a-log/issues/231)).
- Every file of a release carries signed build provenance, which shows it was built by this repository's release workflow from the tagged commit; `SECURITY.md` has the command that checks it ([cat-1021](https://github.com/paxel/cat-a-log/issues/194)).
- A security policy (`SECURITY.md`): vulnerabilities are reported privately through GitHub's private vulnerability reporting ([cat-1024](https://github.com/paxel/cat-a-log/issues/197)).

### Security
- The desktop's SQLite is 3.54 or newer, which no longer returns stale memory when a database is opened beside a write-ahead log of another page size ([cat-1022](https://github.com/paxel/cat-a-log/issues/195)).
- The desktop reads JSON with serde_json 1.0.157, which no longer overflows its stack on deeply nested input (RUSTSEC-2026-0650) and validates raw values (RUSTSEC-2026-0649).
- The Linux desktop's notifications use zbus 6.9.0, which a malformed message from another program no longer cuts off from D-Bus (RUSTSEC-2026-0724); its screen reader support still uses zbus 5, which has no fixed version yet ([cat-1051](https://github.com/paxel/cat-a-log/issues/246)).

### Internal
- Flutter 3.47.9 → 3.50.1, with Material from the new material_ui 1.11.1 ([cat-1028](https://github.com/paxel/cat-a-log/issues/209)).
- Android Gradle Plugin 9.1.0 → 9.1.1, the lowest Flutter 3.50.1 builds with ([cat-1028](https://github.com/paxel/cat-a-log/issues/209)).
- file_picker 10.3 → 13.4.1, share_plus 10.1 → 13.3.1, geolocator 13 → 14.1.2, package_info_plus 8 → 10.2.2, connectivity_plus 6.1 → 7.3.1, google_mlkit_text_recognition 0.17.1 → 1.0.3, latlong2 0.9.1 → 0.10.1, cupertino_icons 1.0.8 → 2.0.0, and the other packages to their newest compatible releases ([cat-1028](https://github.com/paxel/cat-a-log/issues/209)).
- Desktop: egui, eframe and egui_extras 0.35 → 0.37.0, egui_kittest 0.35 → 0.37.0, ed25519-dalek 2.2 → 3.0.0, rten 0.26 → 0.28.0, ocrs 0.13 → 0.14.0, rusqlite 0.42 → 0.43.0, rcgen 0.13.2 → 0.14.10, sha2 0.10 → 0.11.3, base64 0.22 → 0.23.1, getrandom 0.3 → 0.4.3, qrcode 0.14 → 0.15.0, rfd 0.17 → 0.18.0, rodio 0.22 → 0.23.0, lopdf 0.43 → 0.47.0, and the indirect crates to their newest compatible releases; the fuzz crate's lockfile likewise ([cat-1028](https://github.com/paxel/cat-a-log/issues/209)).
- Workflow actions to their newest releases, among them actions/checkout v7, actions/setup-node v7, actions/setup-java v6, upload-artifact v7, download-artifact v8, deploy-pages v5 and upload-pages-artifact v5 ([cat-1028](https://github.com/paxel/cat-a-log/issues/209)).

---

Historical changes have been moved to [OLDER_CHANGES.md](OLDER_CHANGES.md).
