//! AXT on the desk (cat-1041): the Catalog's own AXT key on this device,
//! apart from its sync key, and the AXT library's state in the Catalog's
//! own database, so a received file and the entries it writes are one
//! SQLite transaction. The phone keeps the same table (ADR 0012).

use std::collections::BTreeMap;

use axt_protocol::examples::{Appointment, Document, Measurement, Person, Pet, Place, Task};
use axt_protocol::{
    AxtNode, EncryptionSeed, NodeConfig, SigningSeed, Store, TypeDescription, Value,
};
use rusqlite::OptionalExtension;

use crate::{Catalog, Error, Result};

/// The full names of the AXT types cat(a)log sends and takes.
pub mod types {
    pub const PET: &str = "axt.example.v1.Pet";
    pub const APPOINTMENT: &str = "axt.example.v1.Appointment";
    pub const MEASUREMENT: &str = "axt.example.v1.Measurement";
    pub const TASK: &str = "axt.example.v1.Task";
    pub const DOCUMENT: &str = "axt.example.v1.Document";
    pub const PERSON: &str = "axt.example.v1.Person";
    pub const PLACE: &str = "axt.example.v1.Place";

    pub const ALL: [&str; 7] = [PET, APPOINTMENT, MEASUREMENT, TASK, DOCUMENT, PERSON, PLACE];
}

impl Catalog {
    /// The AXT library's value of `key`.
    pub fn axt_read(&self, key: &str) -> Result<Option<Vec<u8>>> {
        Ok(self
            .db()
            .query_row("SELECT value FROM axt WHERE key = ?1", [key], |r| r.get(0))
            .optional()?)
    }

    pub fn axt_write(&self, key: &str, value: &[u8]) -> Result<()> {
        self.db().execute(
            "INSERT OR REPLACE INTO axt (key, value) VALUES (?1, ?2)",
            rusqlite::params![key, value],
        )?;
        Ok(())
    }

    pub fn axt_delete(&self, key: &str) -> Result<()> {
        self.db().execute("DELETE FROM axt WHERE key = ?1", [key])?;
        Ok(())
    }

    /// The AXT keys that begin with `prefix`.
    pub fn axt_keys(&self, prefix: &str) -> Result<Vec<String>> {
        let mut stmt = self
            .db()
            .prepare("SELECT key FROM axt WHERE substr(key, 1, length(?1)) = ?1 ORDER BY key")?;
        let rows = stmt.query_map([prefix], |r| r.get::<_, String>(0))?;
        let mut keys = Vec::new();
        for row in rows {
            keys.push(row?);
        }
        Ok(keys)
    }

    /// A 32-byte seed of this device, made on first use and kept in the
    /// never-synced settings under `key`.
    pub(crate) fn axt_seed_of(&self, key: &str) -> Result<[u8; 32]> {
        let stored: Option<String> = self
            .db()
            .query_row(
                "SELECT value FROM local_settings WHERE key = ?1",
                [key],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(hex_seed) = stored {
            let bytes =
                hex::decode(hex_seed).map_err(|e| Error::Invalid(format!("AXT key: {e}")))?;
            return bytes
                .try_into()
                .map_err(|_| Error::Invalid("AXT key has the wrong size".into()));
        }
        let mut seed = [0u8; 32];
        getrandom::fill(&mut seed)
            .map_err(|e| Error::Invalid(format!("no randomness for a key: {e}")))?;
        self.db().execute(
            "INSERT OR REPLACE INTO local_settings (key, value) VALUES (?1, ?2)",
            [key, &hex::encode(seed)],
        )?;
        Ok(seed)
    }

    /// The seed of this Catalog's AXT signing key on this device, apart
    /// from its sync key: the phone's `axtseed`.
    pub fn axt_seed(&self) -> Result<[u8; 32]> {
        self.axt_seed_of("axtseed")
    }
}

/// The AXT library's store: the Catalog's `axt` table.
pub struct CatalogAxtStore<'a> {
    pub catalog: &'a Catalog,
}

impl Store for CatalogAxtStore<'_> {
    type Error = Error;

    fn read(&self, key: &str) -> Result<Option<Vec<u8>>> {
        self.catalog.axt_read(key)
    }

    fn write(&mut self, key: &str, value: &[u8]) -> Result<()> {
        self.catalog.axt_write(key, value)
    }

    fn delete(&mut self, key: &str) -> Result<()> {
        self.catalog.axt_delete(key)
    }

    fn list(&self, prefix: &str) -> Result<Vec<String>> {
        self.catalog.axt_keys(prefix)
    }

    fn transaction<T>(
        &mut self,
        body: impl FnOnce(&mut Self) -> std::result::Result<T, axt_protocol::Error>,
    ) -> std::result::Result<T, axt_protocol::Error> {
        // A savepoint nests: an outer transaction of the app (a dry run)
        // still decides about all of it.
        let db = self.catalog.db();
        db.execute_batch("SAVEPOINT axt")
            .map_err(axt_protocol::Error::store)?;
        match body(self) {
            Ok(value) => {
                db.execute_batch("RELEASE axt")
                    .map_err(axt_protocol::Error::store)?;
                Ok(value)
            }
            Err(e) => {
                db.execute_batch("ROLLBACK TO axt; RELEASE axt")
                    .map_err(axt_protocol::Error::store)?;
                Err(e)
            }
        }
    }
}

/// The description of the AXT type `name`, one of [`types::ALL`].
pub fn axt_type(name: &str) -> Result<TypeDescription> {
    Ok(match name {
        types::PET => Pet::description()?,
        types::APPOINTMENT => Appointment::description()?,
        types::MEASUREMENT => Measurement::description()?,
        types::TASK => Task::description()?,
        types::DOCUMENT => Document::description()?,
        types::PERSON => Person::description()?,
        types::PLACE => Place::description()?,
        _ => return Err(Error::Invalid(format!("{name} is no type cat(a)log sends"))),
    })
}

fn text(s: &str) -> Value {
    Value::String(s.to_owned())
}

fn record(fields: Vec<(&str, Value)>) -> Value {
    Value::Record(fields.into_iter().map(|(k, v)| (k.to_owned(), v)).collect())
}

fn purpose(name: &str) -> &'static str {
    match name {
        types::PET => {
            "A Pet becomes a cat of the catalog, or updates the one the keeper matches it to."
        }
        types::APPOINTMENT => "An Appointment becomes an appointment of the cats it is related to.",
        types::MEASUREMENT => "A Measurement becomes a dated value of a cat, such as its weight.",
        types::TASK => "A Task becomes a chore of the cat it is related to.",
        types::DOCUMENT => "A Document with a picture becomes a photo of the cat it is related to.",
        types::PERSON => "A Person becomes the responsible person of the home related to it.",
        types::PLACE => {
            "A Place becomes a home of the catalog, or updates the one the keeper matches it to."
        }
        _ => "",
    }
}

/// cat(a)log's manifest (AXT `spec/manifest.md`) without its revision,
/// the same as the phone's.
pub fn catlog_manifest() -> Value {
    let takes = types::ALL
        .iter()
        .map(|name| {
            record(vec![
                ("type", text(name)),
                ("min_version", Value::Int(1)),
                ("max_version", Value::Null),
                ("purpose", text(purpose(name))),
                ("purpose_translations", Value::Map(BTreeMap::new())),
            ])
        })
        .collect();
    let sends = types::ALL
        .iter()
        .map(|name| {
            record(vec![
                ("type", text(name)),
                ("min_version", Value::Int(1)),
                ("max_version", Value::Int(1)),
                ("proposals", Value::Boolean(false)),
            ])
        })
        .collect();
    record(vec![
        ("app_name", text("cat(a)log")),
        ("app_url", text("https://github.com/paxel/cat-a-log")),
        ("formats", Value::Array(vec![Value::Int(1)])),
        ("takes", Value::Array(takes)),
        ("any_type", Value::Null),
        ("sends", Value::Array(sends)),
        ("encryption_key", Value::Null),
        ("relay", Value::Null),
    ])
}

/// Opens the AXT node of `catalog` on this device: its own AXT key, its
/// state in the Catalog's database, and the example types as readers.
pub fn open_axt_node(catalog: &Catalog) -> Result<AxtNode<CatalogAxtStore<'_>>> {
    open_node_on(catalog, CatalogAxtStore { catalog })
}

/// The node of `catalog`'s key, its state kept in `store`.
pub(crate) fn open_node_on<S: Store>(catalog: &Catalog, store: S) -> Result<AxtNode<S>> {
    let mut config = NodeConfig::new(catlog_manifest());
    config.readers = types::ALL
        .iter()
        .map(|name| axt_type(name))
        .collect::<Result<_>>()?;
    // AXT files are signed, not sealed; the encryption key is kept
    // anyway, so a later sealed message has a key of this device to open.
    Ok(AxtNode::open(
        store,
        SigningSeed::new(catalog.axt_seed()?),
        EncryptionSeed::new(catalog.axt_seed_of("axtencseed")?),
        config,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use axt_protocol::OutgoingRecord;
    use axt_protocol::examples::{AxtDate, Pet, PetSex};

    fn catalog() -> (tempfile::TempDir, Catalog) {
        let dir = tempfile::tempdir().unwrap();
        let catalog = Catalog::open(dir.path()).unwrap();
        catalog.set_author("Anna").unwrap();
        (dir, catalog)
    }

    #[test]
    fn the_key_is_made_once_and_kept() {
        let (dir, catalog) = catalog();
        let seed = catalog.axt_seed().unwrap();
        assert_eq!(catalog.axt_seed().unwrap(), seed);
        drop(catalog);
        let again = Catalog::open(dir.path()).unwrap();
        assert_eq!(again.axt_seed().unwrap(), seed);
        assert_ne!(again.signing_key().unwrap().seed_hex(), hex::encode(seed));
    }

    #[test]
    fn the_store_reads_writes_lists_and_rolls_back() {
        let (_dir, catalog) = catalog();
        let mut store = CatalogAxtStore { catalog: &catalog };
        store.write("a/1", b"one").unwrap();
        store.write("a/2", b"two").unwrap();
        store.write("b/1", b"other").unwrap();
        assert_eq!(store.read("a/1").unwrap().as_deref(), Some(&b"one"[..]));
        assert_eq!(store.list("a/").unwrap(), vec!["a/1", "a/2"]);
        store.delete("a/2").unwrap();
        assert_eq!(store.read("a/2").unwrap(), None);
        let failed: std::result::Result<(), _> = store.transaction(|s| {
            s.write("a/3", b"three").unwrap();
            Err(axt_protocol::Error::store(Error::Invalid("no".into())))
        });
        assert!(failed.is_err());
        assert_eq!(store.read("a/3").unwrap(), None);
        store
            .transaction(|s| s.write("a/4", b"four").map_err(axt_protocol::Error::store))
            .unwrap();
        assert!(store.read("a/4").unwrap().is_some());
    }

    #[test]
    fn two_catalogs_exchange_a_pet() {
        let (_a, sender) = catalog();
        let (_b, keeper) = catalog();
        let mut from = open_axt_node(&sender).unwrap();
        let mut to = open_axt_node(&keeper).unwrap();
        let pet_type = axt_type(types::PET).unwrap();
        let pet = Pet {
            name: "Mimi".into(),
            species: "cat".into(),
            breed: String::new(),
            sex: PetSex::Female,
            neutered: None,
            birthday: Some(AxtDate {
                year: Some(2020),
                month: None,
                day: None,
            }),
            microchip: String::new(),
            notes: String::new(),
            relations: Vec::new(),
            extensions: Vec::new(),
        };
        let id = axt_protocol::new_record_id().unwrap();
        let file = from
            .write_file(
                &[OutgoingRecord::new(&id, &pet_type, pet.into())],
                Some(&to.public_key()),
                false,
            )
            .unwrap();
        let preview = to.inspect(&file).unwrap();
        assert!(preview.first_contact);
        assert_eq!(preview.app_name.as_deref(), Some("cat(a)log"));
        assert_eq!(preview.fitting.get(types::PET), Some(&1));
        let mut names = Vec::new();
        let result = to
            .apply(
                &preview,
                true,
                |_, change| {
                    if let Some(value) = change.value {
                        names.push(Pet::try_from(value).unwrap().name);
                    }
                    Ok(())
                },
                |_, _, _| Ok(None),
            )
            .unwrap();
        assert!(result.accepted);
        assert_eq!(names, vec!["Mimi"]);
        assert!(!keeper.axt_keys("").unwrap().is_empty());
    }

    #[test]
    fn unknown_types_are_refused() {
        assert!(axt_type("org.example.Car").is_err());
    }
}
