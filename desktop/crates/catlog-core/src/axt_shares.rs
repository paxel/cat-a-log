//! App Shares (cat-1037, on the desk cat-1042): what one other app gets
//! in its AXT files, the apps this catalog took a file from and the apps
//! the keeper blocked, all in this device's local settings as the phone
//! keeps them; and the AXT files written for a share or an export.

use std::collections::BTreeMap;

use axt_protocol::{OutgoingRecord, TypeDescription};
use chrono::NaiveDate;
use serde_json::{Value as Json, json};

use crate::axt::{axt_type, open_axt_node, types};
use crate::axt_records::{
    ShareRecord, appointment_records, axt_id_of, document_records, measurement_records, pet_value,
    place_records, task_records,
};
use crate::{Catalog, Error, Result};

const SHARE_PREFIX: &str = "axtshare:";
const APP_PREFIX: &str = "axtapp:";
const BLOCK_PREFIX: &str = "axtblock:";

/// What a share sends besides the Pets: the kinds the keeper ticks.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct ShareKinds {
    pub appointments: bool,
    pub measurements: bool,
    pub tasks: bool,
    pub photos: bool,
    /// The extension `catlog.v1.CatFields`: the catalog's own Fields.
    pub fields: bool,
}

impl ShareKinds {
    pub fn to_json(&self) -> Json {
        json!({
            "appointments": self.appointments,
            "measurements": self.measurements,
            "tasks": self.tasks,
            "photos": self.photos,
            "fields": self.fields,
        })
    }

    pub fn from_json(json: &Json) -> ShareKinds {
        let on = |k: &str| json.get(k) == Some(&Json::Bool(true));
        ShareKinds {
            appointments: on("appointments"),
            measurements: on("measurements"),
            tasks: on("tasks"),
            photos: on("photos"),
            fields: on("fields"),
        }
    }
}

/// An App Share: what one other app gets in its AXT files. It stands:
/// every later file to the app carries the current state of what it
/// names, and a Cat taken off it is withdrawn from the app.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct AppShare {
    /// The app's AXT key, as hexadecimal text.
    pub receiver: String,
    /// The name the app gave itself in its manifest.
    pub app_name: String,
    /// The shared Cats, by entity id.
    pub cats: Vec<String>,
    pub kinds: ShareKinds,
    /// The share's "Share private data" switch.
    pub include_private: bool,
}

impl AppShare {
    /// The stored form, the phone's.
    pub fn to_json(&self) -> Json {
        json!({
            "receiver": self.receiver,
            "app": self.app_name,
            "cats": self.cats,
            "kinds": self.kinds.to_json(),
            "private": self.include_private,
        })
    }

    /// The stored form read back; none for text that is not a share.
    pub fn from_json(raw: &str) -> Option<AppShare> {
        let json: Json = serde_json::from_str(raw).ok()?;
        let receiver = json.get("receiver")?.as_str()?.to_string();
        Some(AppShare {
            receiver,
            app_name: json
                .get("app")
                .and_then(Json::as_str)
                .unwrap_or_default()
                .to_string(),
            cats: json
                .get("cats")
                .and_then(Json::as_array)
                .map(|cats| {
                    cats.iter()
                        .filter_map(Json::as_str)
                        .map(String::from)
                        .collect()
                })
                .unwrap_or_default(),
            kinds: json
                .get("kinds")
                .filter(|k| k.is_object())
                .map(ShareKinds::from_json)
                .unwrap_or_default(),
            include_private: json.get("private") == Some(&Json::Bool(true)),
        })
    }
}

impl Catalog {
    /// The App Shares of this catalog on this device. Local: until AXT's
    /// device sets, each device is a sender of its own.
    pub fn app_shares(&self) -> Result<Vec<AppShare>> {
        Ok(self
            .local_settings_by_prefix(SHARE_PREFIX)?
            .into_iter()
            .filter_map(|(_, value)| AppShare::from_json(&value))
            .collect())
    }

    pub fn app_share(&self, receiver: &str) -> Option<AppShare> {
        AppShare::from_json(&self.local_setting(&format!("{SHARE_PREFIX}{receiver}"))?)
    }

    pub fn save_app_share(&self, share: &AppShare) -> Result<()> {
        self.set_local_setting(
            &format!("{SHARE_PREFIX}{}", share.receiver),
            &share.to_json().to_string(),
        )
    }

    pub fn remove_app_share(&self, receiver: &str) -> Result<()> {
        self.remove_local_setting(&format!("{SHARE_PREFIX}{receiver}"))
    }

    /// The apps this catalog has taken a file from, by key: their names.
    pub fn known_apps(&self) -> Result<BTreeMap<String, String>> {
        Ok(self
            .local_settings_by_prefix(APP_PREFIX)?
            .into_iter()
            .collect())
    }

    pub fn remember_app(&self, key: &str, name: &str) -> Result<()> {
        self.set_local_setting(&format!("{APP_PREFIX}{key}"), name)
    }

    /// The apps whose files the keeper blocked, by key: their names. A
    /// blocked app's files are dropped unread.
    pub fn blocked_apps(&self) -> Result<BTreeMap<String, String>> {
        Ok(self
            .local_settings_by_prefix(BLOCK_PREFIX)?
            .into_iter()
            .collect())
    }

    pub fn is_app_blocked(&self, key: &str) -> bool {
        self.local_setting(&format!("{BLOCK_PREFIX}{key}"))
            .is_some()
    }

    pub fn block_app(&self, key: &str, name: &str) -> Result<()> {
        self.set_local_setting(&format!("{BLOCK_PREFIX}{key}"), name)
    }

    pub fn unblock_app(&self, key: &str) -> Result<()> {
        self.remove_local_setting(&format!("{BLOCK_PREFIX}{key}"))
    }
}

/// The records of a share, and the photos left out as too large.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct SharedRecords {
    pub records: Vec<ShareRecord>,
    pub too_large: Vec<String>,
}

/// An AXT file written, and the photos left out as too large.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct WrittenFile {
    pub file: Vec<u8>,
    pub too_large: Vec<String>,
}

/// The records of the Cats `cats` with the kinds `kinds`. Deleted Cats
/// are left out, so a share withdraws them.
pub fn share_records(
    catalog: &Catalog,
    cats: &[String],
    kinds: ShareKinds,
    include_private: bool,
    today: NaiveDate,
) -> Result<SharedRecords> {
    let mut ids: Vec<String> = Vec::new();
    for id in cats {
        let cat = catalog.resolve_entity(id)?;
        if !catalog.is_deleted(&cat)? && !ids.contains(&cat) {
            ids.push(cat);
        }
    }
    let mut records = Vec::new();
    for cat in &ids {
        records.push(ShareRecord {
            id: axt_id_of(cat),
            type_name: types::PET,
            value: pet_value(catalog, cat, include_private, kinds.fields)?.into(),
            // The extension goes only with its tick; the relations of the
            // other records point at Pets of the same file and stay anyway.
            with_links: kinds.fields,
        });
    }
    // Where the Cats live and lived goes with them, as their Clowder
    // membership does in every share.
    records.extend(place_records(catalog, &ids, include_private)?);
    if kinds.appointments {
        records.extend(appointment_records(catalog, &ids)?);
    }
    if kinds.measurements {
        records.extend(measurement_records(catalog, &ids, include_private)?);
    }
    if kinds.tasks {
        records.extend(task_records(catalog, &ids, today)?);
    }
    let mut too_large = Vec::new();
    if kinds.photos {
        let (photos, large) = document_records(catalog, &ids, include_private)?;
        records.extend(photos);
        too_large = large;
    }
    Ok(SharedRecords { records, too_large })
}

/// The bytes of a key given as hexadecimal text; none for text that is
/// not one.
pub fn key_bytes(hex: &str) -> Option<[u8; 32]> {
    hex::decode(hex).ok()?.try_into().ok()
}

/// Writes the records into an AXT file with the catalog's own node.
fn write(
    catalog: &Catalog,
    got: SharedRecords,
    receiver: Option<&[u8; 32]>,
) -> Result<WrittenFile> {
    let mut descriptions: BTreeMap<&str, TypeDescription> = BTreeMap::new();
    for record in &got.records {
        if !descriptions.contains_key(record.type_name) {
            descriptions.insert(record.type_name, axt_type(record.type_name)?);
        }
    }
    let mut outgoing = Vec::new();
    for record in got.records {
        let Some(type_) = descriptions.get(record.type_name) else {
            continue;
        };
        let out = OutgoingRecord::new(record.id, type_, record.value);
        outgoing.push(if record.with_links {
            out.with_links()
        } else {
            out
        });
    }
    let mut node = open_axt_node(catalog)?;
    Ok(WrittenFile {
        file: node.write_file(&outgoing, receiver, false)?,
        too_large: got.too_large,
    })
}

/// Writes the AXT file of `share` for its app: the current state of what
/// it names, and the withdrawal of what it no longer does.
pub fn write_share_file(
    catalog: &Catalog,
    share: &AppShare,
    today: NaiveDate,
) -> Result<WrittenFile> {
    let receiver = key_bytes(&share.receiver)
        .ok_or_else(|| Error::Invalid(format!("{} is not an AXT key", share.receiver)))?;
    let got = share_records(
        catalog,
        &share.cats,
        share.kinds,
        share.include_private,
        today,
    )?;
    write(catalog, got, Some(&receiver))
}

/// Writes an export: an AXT file without a receiver, which any app can
/// read and answer. Nothing is withdrawn by a later one.
pub fn write_export_file(
    catalog: &Catalog,
    cats: &[String],
    kinds: ShareKinds,
    include_private: bool,
    today: NaiveDate,
) -> Result<WrittenFile> {
    let got = share_records(catalog, cats, kinds, include_private, today)?;
    write(catalog, got, None)
}

#[cfg(test)]
mod tests {
    use super::*;
    use axt_protocol::{Outcome, RecordChange, Value};
    use std::collections::HashMap;

    fn catalog(author: &str) -> (tempfile::TempDir, Catalog) {
        let dir = tempfile::tempdir().unwrap();
        let catalog = Catalog::open(dir.path()).unwrap();
        catalog.set_author(author).unwrap();
        (dir, catalog)
    }

    fn cat(c: &mut Catalog, name: &str) -> String {
        let id = format!("cat:{}", crate::axt_records::new_uuid().unwrap());
        c.create_cat(&id, name, None, "cat").unwrap();
        id
    }

    fn today() -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 12, 7).unwrap()
    }

    #[test]
    fn a_share_is_kept_read_back_and_removed() {
        let (_d, c) = catalog("Anna");
        let share = AppShare {
            receiver: "ab".into(),
            app_name: "Vet app".into(),
            cats: vec!["cat:1".into()],
            kinds: ShareKinds {
                measurements: true,
                ..ShareKinds::default()
            },
            include_private: true,
        };
        c.save_app_share(&share).unwrap();
        assert_eq!(c.app_share("ab"), Some(share));
        assert_eq!(c.app_shares().unwrap().len(), 1);
        c.remove_app_share("ab").unwrap();
        assert!(c.app_shares().unwrap().is_empty());
        assert_eq!(AppShare::from_json("not json"), None);
        assert_eq!(AppShare::from_json("[]"), None);
    }

    #[test]
    fn the_phones_share_reads() {
        let raw = r#"{"receiver":"ab","app":"Vet","cats":["cat:1",3],"kinds":{"photos":true},"private":false}"#;
        let share = AppShare::from_json(raw).unwrap();
        assert_eq!(share.cats, vec!["cat:1"]);
        assert!(share.kinds.photos);
        assert!(!share.kinds.tasks);
    }

    #[test]
    fn known_and_blocked_apps_are_remembered_by_key() {
        let (_d, c) = catalog("Anna");
        c.remember_app("ab", "Old Brain Fix").unwrap();
        assert_eq!(
            c.known_apps().unwrap(),
            BTreeMap::from([("ab".to_string(), "Old Brain Fix".to_string())])
        );
        c.block_app("ab", "Spam app").unwrap();
        assert!(c.is_app_blocked("ab"));
        assert_eq!(c.blocked_apps().unwrap().len(), 1);
        c.unblock_app("ab").unwrap();
        assert!(!c.is_app_blocked("ab"));
    }

    #[test]
    fn keys_are_read_from_hexadecimal_text() {
        assert!(key_bytes(&"00".repeat(32)).is_some());
        assert_eq!(key_bytes(&"zz".repeat(32)), None);
        assert_eq!(key_bytes("00"), None);
    }

    #[test]
    fn the_ticked_kinds_decide_what_goes_with_a_pet() {
        let (_d, mut c) = catalog("Anna");
        let mimi = cat(&mut c, "Mimi");
        c.append(&mimi, "f:weight", Some("3200")).unwrap();
        let bare = share_records(
            &c,
            std::slice::from_ref(&mimi),
            ShareKinds::default(),
            false,
            today(),
        )
        .unwrap();
        assert_eq!(bare.records.len(), 1);
        let kinds = ShareKinds {
            measurements: true,
            fields: true,
            ..ShareKinds::default()
        };
        let more = share_records(&c, &[mimi], kinds, false, today()).unwrap();
        assert_eq!(more.records.len(), 2);
        assert!(more.records[0].with_links);
    }

    #[test]
    fn a_cat_taken_off_a_share_is_withdrawn_from_the_app() {
        let (_a, mut sender) = catalog("Anna");
        let (_b, receiver) = catalog("Vet");
        let mimi = cat(&mut sender, "Mimi");
        let tom = cat(&mut sender, "Tom");
        let key = hex::encode(open_axt_node(&receiver).unwrap().public_key());
        let mut share = AppShare {
            receiver: key,
            app_name: "Vet".into(),
            cats: vec![mimi.clone(), tom.clone()],
            ..AppShare::default()
        };
        let mut held: HashMap<String, Option<Value>> = HashMap::new();
        let mut read = |share: &AppShare| -> Vec<RecordChange> {
            let file = write_share_file(&sender, share, today()).unwrap().file;
            let mut node = open_axt_node(&receiver).unwrap();
            let preview = node.inspect(&file).unwrap();
            let mut changes = Vec::new();
            let mut taken = Vec::new();
            node.apply(
                &preview,
                true,
                |_, c| {
                    taken.push((c.id.clone(), c.value.clone()));
                    changes.push(c);
                    Ok(())
                },
                |_, _, id| Ok(held.get(id).cloned().flatten()),
            )
            .unwrap();
            held.extend(taken);
            changes
        };
        assert_eq!(read(&share).len(), 2);
        share.cats = vec![mimi];
        let second = read(&share);
        let [change] = second.as_slice() else {
            panic!("one change");
        };
        assert_eq!(change.id, axt_id_of(&tom));
        assert_eq!(change.outcome, Outcome::Withdrawn);
    }

    #[test]
    fn an_export_has_no_receiver() {
        let (_a, mut sender) = catalog("Anna");
        let (_b, receiver) = catalog("Vet");
        let mimi = cat(&mut sender, "Mimi");
        let written =
            write_export_file(&sender, &[mimi], ShareKinds::default(), false, today()).unwrap();
        let preview = open_axt_node(&receiver)
            .unwrap()
            .inspect(&written.file)
            .unwrap();
        assert_eq!(preview.fitting.get(types::PET), Some(&1));
    }

    #[test]
    fn a_share_to_something_that_is_not_a_key_is_refused() {
        let (_d, c) = catalog("Anna");
        let share = AppShare {
            receiver: "x".into(),
            ..AppShare::default()
        };
        assert!(write_share_file(&c, &share, today()).is_err());
    }
}
