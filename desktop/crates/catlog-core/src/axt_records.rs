//! Cats, Appointments, Unit Values, chores and photos as AXT records
//! (cat-1042), by the same rules as the phone (cat-1032 to cat-1036):
//! a Cat is a Pet, a Vet Run one Appointment, each dated Unit Value a
//! Measurement, a chore a Task and a photo a Document, each related to
//! the Pet of its Cat.

use std::collections::BTreeMap;

use axt_protocol::examples::{
    Appointment as AxtAppointment, AxtDate, AxtDateTime, AxtDuration, AxtExtension, AxtRelation,
    AxtRelationRecordTarget, AxtRelationTarget, Document, Measurement, Person, PersonEmail,
    PersonPhone, Pet, PetSex, Place, PlaceAddress, PlaceEmail, PlacePhone, PlacePosition, Task,
    TaskPriority,
};
use axt_protocol::{TypeDescription, Value};
use chrono::{DateTime, Datelike, Local, NaiveDate, NaiveDateTime, Timelike};
use serde_json::json;
use sha2::{Digest, Sha256};

use crate::axt::types;
use crate::chores::{ChoreRepeat, ChoreSchedule, ChoreUnit, next_due};
use crate::fields::{FieldDef, FieldScope, FieldType};
use crate::partial_date::PartialDate;
use crate::units::Dimension;
use crate::{Appointment, AppointmentAlert, Catalog, Chore, Error, Result, keys};

/// The name of cat(a)log's extension of a Pet: the catalog's own Fields.
pub const CAT_FIELDS_TYPE: &str = "catlog.v1.CatFields";

/// The slugs of the Cat Fields that a Pet carries in its own fields.
pub const PET_FIELD_SLUGS: [&str; 7] = [
    "species",
    "breed",
    "gender",
    "neutered",
    "birthdate",
    "chipid",
    "remarks",
];

/// The largest photo a Document carries: AXT's message limit (16 MiB)
/// less room for the envelope and the record around it.
pub const MAX_DOCUMENT_PHOTO: usize = 16 * 1024 * 1024 - 64 * 1024;

/// One record of the catalog as it goes into an AXT file: its id, its
/// type (one of [`types::ALL`]), its value, and whether its links go.
#[derive(Debug, Clone, PartialEq)]
pub struct ShareRecord {
    pub id: String,
    pub type_name: &'static str,
    pub value: Value,
    pub with_links: bool,
}

impl ShareRecord {
    fn new(id: String, type_name: &'static str, value: Value) -> ShareRecord {
        ShareRecord {
            id,
            type_name,
            value,
            with_links: false,
        }
    }
}

fn is_uuid(s: &str) -> bool {
    s.len() == 36
        && s.char_indices().all(|(i, c)| match i {
            8 | 13 | 18 | 23 => c == '-',
            _ => matches!(c, '0'..='9' | 'a'..='f'),
        })
}

/// The AXT record id of an entity or other thing of the catalog.
///
/// A Cat made since ids are UUIDs (`cat:<uuid>`) keeps its own; anything
/// else gets a UUID derived from its id, the same on every call, so a
/// record sent twice is the same record.
pub fn axt_id_of(id: &str) -> String {
    let tail = id.split_once(':').map_or(id, |(_, tail)| tail);
    if is_uuid(tail) {
        return tail.to_string();
    }
    let digest = Sha256::digest(format!("catlog:{id}").as_bytes());
    let mut b = [0u8; 16];
    for (slot, byte) in b.iter_mut().zip(digest.iter()) {
        *slot = *byte;
    }
    // Version 8 (RFC 9562, custom), variant 10.
    if let Some(v) = b.get_mut(6) {
        *v = (*v & 0x0f) | 0x80;
    }
    if let Some(v) = b.get_mut(8) {
        *v = (*v & 0x3f) | 0x80;
    }
    uuid_text(&b)
}

fn uuid_text(b: &[u8; 16]) -> String {
    let mut out = String::with_capacity(36);
    for (i, byte) in b.iter().enumerate() {
        if matches!(i, 4 | 6 | 8 | 10) {
            out.push('-');
        }
        out.push_str(&hex::encode([*byte]));
    }
    out
}

/// A fresh v4 UUID, as the phones and the desk make them for new things.
pub(crate) fn new_uuid() -> Result<String> {
    let mut b = [0u8; 16];
    getrandom::fill(&mut b).map_err(|e| Error::Invalid(format!("no randomness for an id: {e}")))?;
    if let Some(v) = b.get_mut(6) {
        *v = (*v & 0x0f) | 0x40;
    }
    if let Some(v) = b.get_mut(8) {
        *v = (*v & 0x3f) | 0x80;
    }
    Ok(uuid_text(&b))
}

// ------------------------------------------------------------- values

/// A floating `axt.DateTime`: the wall clock of wherever the keeper is,
/// without zone, offset and instant. cat(a)log keeps its plans by the
/// wall clock alone, so it sends them that way (AXT `spec/time.md`).
pub fn floating_date_time(t: NaiveDateTime) -> AxtDateTime {
    AxtDateTime {
        year: t.year(),
        month: t.month() as i32,
        day: t.day() as i32,
        hour: t.hour() as i32,
        minute: t.minute() as i32,
        second: t.second() as i32,
        millisecond: (t.nanosecond() / 1_000_000).min(999) as i32,
        zone: None,
        offset_seconds: None,
        instant_ms: None,
    }
}

/// The int of the field `name` of a record value.
pub(crate) fn int_field(value: &Value, name: &str) -> Option<i64> {
    match value.field(name)? {
        Value::Int(i) => Some(i64::from(*i)),
        Value::Long(l) => Some(*l),
        _ => None,
    }
}

/// The wall clock of an `axt.DateTime` value; none for a value that is
/// not one or a time that does not exist.
pub fn wall_clock_of(value: &Value) -> Option<NaiveDateTime> {
    let part = |name: &str| int_field(value, name).and_then(|v| u32::try_from(v).ok());
    let year = int_field(value, "year").and_then(|v| i32::try_from(v).ok())?;
    NaiveDate::from_ymd_opt(year, part("month")?, part("day")?)?.and_hms_milli_opt(
        part("hour")?,
        part("minute")?,
        part("second")?,
        part("millisecond")?,
    )
}

/// An entry's date (ISO 8601 UTC) on this device's wall clock.
pub(crate) fn local_of(date: &str) -> Option<NaiveDateTime> {
    DateTime::parse_from_rfc3339(date)
        .ok()
        .map(|t| t.with_timezone(&Local).naive_local())
}

/// A relation of kind `axt.related` from the record that holds it to the
/// Pet of the Cat `cat`. Its id is derived from `holder` and the Cat, so
/// it stays the same from file to file.
pub fn relation_to_pet(catalog: &Catalog, holder: &str, cat: &str) -> Result<AxtRelation> {
    Ok(AxtRelation {
        id: axt_id_of(&format!("relation:{holder}:{cat}")),
        kind: "axt.related".into(),
        target: AxtRelationTarget::RelationRecordTarget(AxtRelationRecordTarget {
            id: axt_id_of(cat),
            sender: None,
            r#type: types::PET.into(),
            text: catalog.current(cat, keys::NAME)?.unwrap_or_default(),
        }),
        note: String::new(),
        start: None,
        end: None,
        attributes: BTreeMap::new(),
    })
}

/// The relations of kind `axt.parent` from the Pet of `cat` to the Pets of
/// its Mother and Father, with their `role` (cat-1045).
pub fn parent_relations(
    catalog: &Catalog,
    cat: &str,
    include_private: bool,
) -> Result<Vec<AxtRelation>> {
    let mut relations = Vec::new();
    for role in ["mother", "father"] {
        let Some(parent) = shared(catalog, cat, &keys::user_field(role), include_private)? else {
            continue;
        };
        let parent = catalog.resolve_entity(&parent)?;
        if catalog.is_deleted(&parent)? {
            continue;
        }
        relations.push(AxtRelation {
            id: axt_id_of(&format!("relation:parent:{cat}:{role}")),
            kind: "axt.parent".into(),
            target: AxtRelationTarget::RelationRecordTarget(AxtRelationRecordTarget {
                id: axt_id_of(&parent),
                sender: None,
                r#type: types::PET.into(),
                text: catalog.current(&parent, keys::NAME)?.unwrap_or_default(),
            }),
            note: String::new(),
            start: None,
            end: None,
            attributes: BTreeMap::from([("role".to_owned(), role.to_owned())]),
        });
    }
    Ok(relations)
}

/// The AXT record id of the Person responsible for `clowder`.
pub fn person_id_of(clowder: &str) -> String {
    axt_id_of(&format!("responsible:{clowder}"))
}

/// The Clowder `clowder` as an `axt.example.v1.Place` (cat-1044). Its
/// responsible person goes as a Person of its own, related to it, and
/// takes the phone and the email along; without one they stay here.
pub fn place_value(catalog: &Catalog, clowder: &str, include_private: bool) -> Result<Place> {
    let field = |slug: &str| {
        Ok::<_, Error>(
            shared(catalog, clowder, &keys::user_field(slug), include_private)?
                .map(|v| v.trim().to_owned())
                .filter(|v| !v.is_empty()),
        )
    };
    let responsible = field("responsible")?;
    let (phone, email) = if responsible.is_none() {
        (field("phone")?, field("email")?)
    } else {
        (None, None)
    };
    let position = if field("position")?.is_some() {
        catalog.position_of(clowder)?
    } else {
        None
    };
    let mut relations = Vec::new();
    if let Some(name) = responsible {
        relations.push(AxtRelation {
            id: axt_id_of(&format!("relation:responsible:{clowder}")),
            kind: "axt.related".into(),
            target: AxtRelationTarget::RelationRecordTarget(AxtRelationRecordTarget {
                id: person_id_of(clowder),
                sender: None,
                r#type: types::PERSON.into(),
                text: name,
            }),
            note: String::new(),
            start: None,
            end: None,
            attributes: BTreeMap::new(),
        });
    }
    Ok(Place {
        name: catalog.current(clowder, keys::NAME)?.unwrap_or_default(),
        address: field("address")?.map(|street| PlaceAddress {
            street,
            postal_code: String::new(),
            locality: String::new(),
            region: String::new(),
            country: String::new(),
        }),
        phones: phone
            .map(|number| PlacePhone {
                label: String::new(),
                number,
            })
            .into_iter()
            .collect(),
        emails: email
            .map(|address| PlaceEmail {
                label: String::new(),
                address,
            })
            .into_iter()
            .collect(),
        website: String::new(),
        position: position.map(|(latitude, longitude)| PlacePosition {
            latitude,
            longitude,
        }),
        geo: String::new(),
        notes: field("remarks")?.unwrap_or_default(),
        relations,
        extensions: Vec::new(),
    })
}

/// The responsible person of `clowder` as an `axt.example.v1.Person`, or
/// none when the Clowder names none.
pub fn responsible_person_value(
    catalog: &Catalog,
    clowder: &str,
    include_private: bool,
) -> Result<Option<Person>> {
    let field = |slug: &str| {
        Ok::<_, Error>(
            shared(catalog, clowder, &keys::user_field(slug), include_private)?
                .map(|v| v.trim().to_owned())
                .filter(|v| !v.is_empty()),
        )
    };
    let Some(name) = field("responsible")? else {
        return Ok(None);
    };
    Ok(Some(Person {
        display_name: name,
        prefix: String::new(),
        given_name: String::new(),
        middle_name: String::new(),
        family_name: String::new(),
        suffix: String::new(),
        birthday: None,
        phones: field("phone")?
            .map(|number| PersonPhone {
                label: String::new(),
                number,
            })
            .into_iter()
            .collect(),
        emails: field("email")?
            .map(|address| PersonEmail {
                label: String::new(),
                address,
            })
            .into_iter()
            .collect(),
        addresses: Vec::new(),
        notes: String::new(),
        relations: Vec::new(),
        extensions: Vec::new(),
    }))
}

/// One stay of a Cat in a Clowder: from the Move in to the Move out, the
/// latter none while it lives there; `key` names the Move in.
#[derive(Debug, Clone, PartialEq)]
pub struct Stay {
    pub clowder: String,
    pub start: String,
    pub end: Option<String>,
    pub key: String,
}

/// The stays of the Cat `cat` in Clowders, oldest first, from its Moves.
pub fn stays_of(catalog: &Catalog, cat: &str) -> Result<Vec<Stay>> {
    let mut stays: Vec<Stay> = Vec::new();
    let mut open: Option<Stay> = None;
    let mut history = catalog.field_history(cat, keys::CLOWDER, false)?;
    history.reverse();
    for e in history {
        let value = match &e.value {
            Some(v) => Some(catalog.resolve_entity(v)?),
            None => None,
        };
        if value.as_deref() == open.as_ref().map(|o| o.clowder.as_str()) {
            continue;
        }
        if let Some(mut o) = open.take() {
            o.end = Some(e.date.clone());
            stays.push(o);
        }
        open = value.map(|clowder| Stay {
            clowder,
            start: e.date.clone(),
            end: None,
            key: format!("{}:{}", e.device, e.dseq),
        });
    }
    stays.extend(open);
    let mut kept = Vec::new();
    for s in stays {
        if !catalog.is_deleted(&s.clowder)? {
            kept.push(s);
        }
    }
    Ok(kept)
}

/// The start of the keeper's calendar day of an entry's date.
fn day_of(date: &str) -> Option<AxtDateTime> {
    local_of(date)
        .and_then(|t| t.date().and_hms_opt(0, 0, 0))
        .map(floating_date_time)
}

/// The relations of kind `axt.located_at` from the Pet of `cat` to the
/// Places of its Clowders, one per stay (cat-1046).
pub fn located_at_relations(catalog: &Catalog, cat: &str) -> Result<Vec<AxtRelation>> {
    let mut relations = Vec::new();
    for s in stays_of(catalog, cat)? {
        relations.push(AxtRelation {
            id: axt_id_of(&format!("relation:stay:{cat}:{}", s.key)),
            kind: "axt.located_at".into(),
            target: AxtRelationTarget::RelationRecordTarget(AxtRelationRecordTarget {
                id: axt_id_of(&s.clowder),
                sender: None,
                r#type: types::PLACE.into(),
                text: catalog.current(&s.clowder, keys::NAME)?.unwrap_or_default(),
            }),
            note: String::new(),
            start: day_of(&s.start),
            end: s.end.as_deref().and_then(day_of),
            attributes: BTreeMap::new(),
        });
    }
    Ok(relations)
}

/// The Places of the Clowders the Cats `cats` lived in, with their
/// responsible persons (cat-1044).
pub fn place_records(
    catalog: &Catalog,
    cats: &[String],
    include_private: bool,
) -> Result<Vec<ShareRecord>> {
    let mut clowders: Vec<String> = Vec::new();
    for cat in cats {
        for s in stays_of(catalog, cat)? {
            if !clowders.contains(&s.clowder) {
                clowders.push(s.clowder);
            }
        }
    }
    let mut records = Vec::new();
    for clowder in &clowders {
        records.push(ShareRecord::new(
            axt_id_of(clowder),
            types::PLACE,
            place_value(catalog, clowder, include_private)?.into(),
        ));
        if let Some(person) = responsible_person_value(catalog, clowder, include_private)? {
            records.push(ShareRecord::new(
                person_id_of(clowder),
                types::PERSON,
                person.into(),
            ));
        }
    }
    Ok(records)
}

/// The ids in order, each once, resolved to their canonical entity.
fn canonical_ids(catalog: &Catalog, ids: &[String]) -> Result<Vec<String>> {
    let mut out: Vec<String> = Vec::new();
    for id in ids {
        let canonical = catalog.resolve_entity(id)?;
        if !out.contains(&canonical) {
            out.push(canonical);
        }
    }
    Ok(out)
}

// --------------------------------------------------------------- Pets

/// The Cat Fields that go into [`CAT_FIELDS_TYPE`]: every Field of Cats
/// that the Pet does not hold itself, apart from Unit Values (they
/// travel as Measurements) and links to other Cats (Mother and Father
/// go as relations, cat-1045).
pub fn extension_fields(catalog: &Catalog) -> Result<Vec<FieldDef>> {
    Ok(catalog
        .field_defs(Some(FieldScope::Cat))?
        .into_iter()
        .filter(|d| {
            !PET_FIELD_SLUGS.contains(&d.slug.as_str())
                && d.field_type != FieldType::UnitValue
                && d.field_type != FieldType::Cat
        })
        .collect())
}

/// The Avro name of a Field in the extension: its slug, which holds only
/// `a-z`, `0-9` and `-`, made a valid name.
pub fn extension_field_name(slug: &str) -> String {
    format!("f_{}", slug.replace('-', "_"))
}

fn text_field(name: &str, label: &str) -> serde_json::Value {
    json!({
        "name": name,
        "doc": format!("The value of the catalog field {label}, as text. Empty when it has none."),
        "texts": {
            "label": label,
            "label_translations": {},
            "help": "",
            "help_translations": {},
            "emoji": "",
        },
        "required": false,
        "order": null,
        "group": "",
        "sensitive": false,
        "advanced": false,
        "kind": {
            "axt.StringField": {
                "default": "",
                "min_length": null,
                "max_length": null,
                "pattern": null,
                "multiline": false,
                "preferred_length": null,
                "placeholder": "",
                "example": "",
            },
        },
    })
}

/// The type of the extension for this catalog's Fields: one text field
/// per Field of [`extension_fields`], its version the number of them, so
/// a Field added gives a new version whose new field has a default.
pub fn cat_fields_description(catalog: &Catalog) -> Result<TypeDescription> {
    let defs = extension_fields(catalog)?;
    let fields: Vec<serde_json::Value> = defs
        .iter()
        .map(|d| text_field(&extension_field_name(&d.slug), &d.name))
        .collect();
    Ok(TypeDescription::from_json(&json!({
        "name": "cat_fields",
        "doc": "The fields of its own that a cat(a)log catalog keeps about a cat.",
        "texts": {
            "label": "cat(a)log fields",
            "label_translations": {"de": "cat(a)log-Felder"},
            "help": "Fields the keepers made for their own work.",
            "help_translations": {
                "de": "Felder, die die Halter für ihre Arbeit angelegt haben.",
            },
            "emoji": "🐈",
        },
        "required": false,
        "order": null,
        "group": "",
        "sensitive": false,
        "advanced": false,
        "kind": {
            "axt.ObjectField": {
                "name": CAT_FIELDS_TYPE,
                "groups": [],
                "version": defs.len().max(1),
                "title": "",
                "fields": fields,
            },
        },
    }))?)
}

/// The value of a Cat Field as it may leave the catalog: none when it
/// has none, or when it is private and private values stay home.
fn shared(
    catalog: &Catalog,
    cat: &str,
    key: &str,
    include_private: bool,
) -> Result<Option<String>> {
    if !include_private && catalog.is_field_private(cat, key)? {
        return Ok(None);
    }
    Ok(catalog.current(cat, key)?.filter(|v| !v.is_empty()))
}

/// Avro's zig-zag varint of a length.
fn avro_length(out: &mut Vec<u8>, len: usize) {
    let mut n = (len as u64) << 1;
    while n >= 0x80 {
        out.push((n & 0x7f) as u8 | 0x80);
        n >>= 7;
    }
    out.push(n as u8);
}

/// The single-object encoding of a record of strings of `type_`: the
/// marker C3 01, the fingerprint of its schema, and each string as its
/// length and its UTF-8 bytes. The library offers no public encoder, and
/// the extension's schema is a flat record of plain strings, which this
/// checks before it writes.
fn encode_strings(type_: &TypeDescription, values: &[String]) -> Result<Vec<u8>> {
    let schema: serde_json::Value = serde_json::from_str(type_.schema_text())?;
    let fields = schema
        .get("fields")
        .and_then(serde_json::Value::as_array)
        .ok_or_else(|| Error::Axt("the extension is no record".into()))?;
    if fields.len() != values.len()
        || fields
            .iter()
            .any(|f| f.get("type").and_then(serde_json::Value::as_str) != Some("string"))
    {
        return Err(Error::Axt("the extension is no record of strings".into()));
    }
    let mut out = vec![0xc3, 0x01];
    out.extend_from_slice(&type_.fingerprint().0);
    for v in values {
        avro_length(&mut out, v.len());
        out.extend_from_slice(v.as_bytes());
    }
    Ok(out)
}

/// The extension [`CAT_FIELDS_TYPE`] of the Cat `cat`.
pub fn cat_fields_extension(
    catalog: &Catalog,
    cat: &str,
    include_private: bool,
) -> Result<AxtExtension> {
    let type_ = cat_fields_description(catalog)?;
    let mut values = Vec::new();
    for def in extension_fields(catalog)? {
        values.push(shared(catalog, cat, &def.key(), include_private)?.unwrap_or_default());
    }
    Ok(AxtExtension {
        name: CAT_FIELDS_TYPE.into(),
        data: encode_strings(&type_, &values)?,
    })
}

/// The Cat `cat` as an `axt.example.v1.Pet`. Private values are left out
/// unless `include_private`, the share's "Share private data" switch;
/// `with_fields` adds the catalog's other Fields as the extension
/// [`CAT_FIELDS_TYPE`].
pub fn pet_value(
    catalog: &Catalog,
    cat: &str,
    include_private: bool,
    with_fields: bool,
) -> Result<Pet> {
    let field = |slug: &str| shared(catalog, cat, &keys::user_field(slug), include_private);
    let birth = field("birthdate")?.and_then(|b| PartialDate::parse(&b));
    Ok(Pet {
        name: catalog.current(cat, keys::NAME)?.unwrap_or_default(),
        species: field("species")?.unwrap_or_default(),
        breed: field("breed")?.unwrap_or_default(),
        sex: match field("gender")?.as_deref() {
            Some("female") => PetSex::Female,
            Some("male") => PetSex::Male,
            _ => PetSex::Unknown,
        },
        neutered: match field("neutered")?.as_deref() {
            Some("yes") => Some(true),
            Some("no") => Some(false),
            _ => None,
        },
        birthday: birth.map(axt_date_of),
        microchip: field("chipid")?.unwrap_or_default(),
        notes: field("remarks")?.unwrap_or_default(),
        relations: parent_relations(catalog, cat, include_private)?
            .into_iter()
            .chain(located_at_relations(catalog, cat)?)
            .collect(),
        extensions: if with_fields {
            vec![cat_fields_extension(catalog, cat, include_private)?]
        } else {
            Vec::new()
        },
    })
}

/// A partial date as an `axt.Date`.
pub(crate) fn axt_date_of(d: PartialDate) -> AxtDate {
    AxtDate {
        year: Some(d.year),
        month: d.month.map(|m| m as i32),
        day: d.day.map(|d| d as i32),
    }
}

// ------------------------------------------------------- Appointments

/// The Appointments of the Cats `cats` as AXT Appointments (cat-1033).
///
/// A Vet Run is one record, related to the Pet of each of its Cats that
/// is shared; an appointment of a Clowder waits for AXT's place type.
/// Finished appointments go too: they are the cat's history.
pub fn appointment_records(catalog: &Catalog, cats: &[String]) -> Result<Vec<ShareRecord>> {
    let mut runs: Vec<(String, Vec<Appointment>)> = Vec::new();
    for cat in canonical_ids(catalog, cats)? {
        for a in catalog.appointments_of(&cat, true)? {
            let run = a.group.clone().unwrap_or_else(|| a.id.clone());
            match runs.iter_mut().find(|(r, _)| *r == run) {
                Some((_, members)) => members.push(a),
                None => runs.push((run, vec![a])),
            }
        }
    }
    let mut out = Vec::new();
    for (run, members) in runs {
        let Some(first) = members.first() else {
            continue;
        };
        let entities: Vec<String> = members.iter().map(|m| m.entity.clone()).collect();
        let value = appointment_value(catalog, &run, first, &entities)?;
        out.push(ShareRecord::new(
            axt_id_of(&format!("appointment:{run}")),
            types::APPOINTMENT,
            value.into(),
        ));
    }
    Ok(out)
}

/// One appointment, or one Vet Run of the Cats `cats`, as an
/// `axt.example.v1.Appointment`.
pub fn appointment_value(
    catalog: &Catalog,
    run: &str,
    a: &Appointment,
    cats: &[String],
) -> Result<AxtAppointment> {
    let mut relations = Vec::new();
    let mut seen: Vec<&String> = Vec::new();
    for cat in cats {
        if seen.contains(&cat) {
            continue;
        }
        seen.push(cat);
        relations.push(relation_to_pet(
            catalog,
            &format!("appointment:{run}"),
            cat,
        )?);
    }
    Ok(AxtAppointment {
        title: a.title.clone(),
        start: floating_date_time(a.start()),
        end: None,
        all_day: a.time.is_none(),
        location: String::new(),
        notes: a.notes.clone(),
        reminders: match a.alert {
            AppointmentAlert::DayBefore => vec![AxtDuration {
                months: 0,
                days: -1,
                millis: 0,
            }],
            AppointmentAlert::HourBefore => vec![AxtDuration {
                months: 0,
                days: 0,
                millis: -3_600_000,
            }],
            AppointmentAlert::None => Vec::new(),
        },
        relations,
        extensions: Vec::new(),
    })
}

// ------------------------------------------------------- Measurements

/// The UCUM code of a Dimension's base unit (AXT Measurement `unit`).
pub fn ucum_of(d: Dimension) -> &'static str {
    match d {
        Dimension::Weight => "g",
        Dimension::Length => "cm",
        Dimension::Volume => "mL",
        Dimension::Temperature => "Cel",
    }
}

/// The Dimension whose base unit is the UCUM code `unit`, or none.
pub fn dimension_of_ucum(unit: &str) -> Option<Dimension> {
    Dimension::ALL.into_iter().find(|d| ucum_of(*d) == unit)
}

/// Every dated value of every Unit Value Field of the Cats `cats`, each
/// as an AXT Measurement related to its Pet (cat-1034). A plan (a
/// reminder) is not a measurement, and the values of a private Field
/// stay home unless `include_private`.
pub fn measurement_records(
    catalog: &Catalog,
    cats: &[String],
    include_private: bool,
) -> Result<Vec<ShareRecord>> {
    let defs: Vec<FieldDef> = catalog
        .field_defs(Some(FieldScope::Cat))?
        .into_iter()
        .filter(|d| d.field_type == FieldType::UnitValue)
        .collect();
    let mut out = Vec::new();
    for cat in canonical_ids(catalog, cats)? {
        for def in &defs {
            if !include_private && catalog.is_field_private(&cat, &def.key())? {
                continue;
            }
            for e in catalog.field_history(&cat, &def.key(), false)? {
                let amount = e.value.as_deref().and_then(|v| v.parse::<f64>().ok());
                let (Some(amount), Some(at)) = (amount, local_of(&e.date)) else {
                    continue;
                };
                if e.reminder || !amount.is_finite() {
                    continue;
                }
                let id = format!("measurement:{}:{}", e.device, e.dseq);
                let value = Measurement {
                    quantity: def.name.clone(),
                    value: amount,
                    unit: ucum_of(def.unit_dimension()).into(),
                    measured_at: floating_date_time(at),
                    subject: catalog.current(&cat, keys::NAME)?.unwrap_or_default(),
                    notes: String::new(),
                    relations: vec![relation_to_pet(catalog, &id, &cat)?],
                    extensions: Vec::new(),
                };
                out.push(ShareRecord::new(
                    axt_id_of(&id),
                    types::MEASUREMENT,
                    value.into(),
                ));
            }
        }
    }
    Ok(out)
}

// -------------------------------------------------------------- Tasks

const BY_DAY: [(u32, &str); 7] = [
    (1, "MO"),
    (2, "TU"),
    (3, "WE"),
    (4, "TH"),
    (5, "FR"),
    (6, "SA"),
    (7, "SU"),
];

/// The RFC 5545 day of a weekday number (Monday = 1).
pub(crate) fn by_day_of(day: u32) -> Option<&'static str> {
    BY_DAY.iter().find(|(d, _)| *d == day).map(|(_, s)| *s)
}

/// The weekday number (Monday = 1) of an RFC 5545 day.
pub(crate) fn weekday_of(by_day: &str) -> Option<u32> {
    BY_DAY.iter().find(|(_, s)| *s == by_day).map(|(d, _)| *d)
}

/// A chore's schedule as an RFC 5545 RRULE without its `RRULE:` prefix;
/// none for a one-time chore.
pub fn rrule_of(s: &ChoreSchedule) -> Option<String> {
    match s.repeat {
        ChoreRepeat::Once => None,
        ChoreRepeat::Daily => Some("FREQ=DAILY".into()),
        ChoreRepeat::Weekdays => {
            let mut days = s.weekdays.clone();
            days.sort_unstable();
            let days: Vec<&str> = days.into_iter().filter_map(by_day_of).collect();
            Some(format!("FREQ=WEEKLY;BYDAY={}", days.join(",")))
        }
        ChoreRepeat::EveryDays => Some(match s.unit {
            ChoreUnit::Days if s.every == 1 => "FREQ=DAILY".into(),
            ChoreUnit::Days => format!("FREQ=DAILY;INTERVAL={}", s.every),
            ChoreUnit::Weeks => format!("FREQ=WEEKLY;INTERVAL={}", s.every),
            ChoreUnit::Months => format!("FREQ=MONTHLY;INTERVAL={}", s.every),
            ChoreUnit::Years => format!("FREQ=YEARLY;INTERVAL={}", s.every),
        }),
    }
}

/// The chores of the Cats `cats` as AXT Tasks related to their Pets
/// (cat-1035): `due` is the next due day, `repeat` the schedule, `done`
/// whether the occurrence of `today` is ticked. Ticks do not travel, and
/// an ended chore is not sent.
pub fn task_records(
    catalog: &Catalog,
    cats: &[String],
    today: NaiveDate,
) -> Result<Vec<ShareRecord>> {
    let mut out = Vec::new();
    for cat in canonical_ids(catalog, cats)? {
        for chore in catalog.chores_of(&cat, false)? {
            let value = task_value(catalog, &chore, today)?;
            out.push(ShareRecord::new(
                axt_id_of(&format!("chore:{}", chore.id)),
                types::TASK,
                value.into(),
            ));
        }
    }
    Ok(out)
}

/// One chore as an `axt.example.v1.Task`.
pub fn task_value(catalog: &Catalog, chore: &Chore, today: NaiveDate) -> Result<Task> {
    let ticks = catalog.chore_ticks(chore)?;
    let due = next_due(chore, &ticks, today)
        .or(if chore.once() {
            chore.schedule.due
        } else {
            None
        })
        .unwrap_or(chore.start);
    let at = chore
        .time
        .and_then(|t| due.and_hms_opt(t.hour, t.minute, 0))
        .unwrap_or_else(|| due.and_time(chrono::NaiveTime::MIN));
    let done = if chore.once() {
        !ticks.is_empty()
    } else {
        ticks.contains_key(&today)
    };
    Ok(Task {
        title: chore.title.clone(),
        notes: String::new(),
        due: Some(floating_date_time(at)),
        due_all_day: chore.time.is_none(),
        repeat: rrule_of(&chore.schedule),
        done,
        done_at: None,
        priority: TaskPriority::None,
        relations: vec![relation_to_pet(
            catalog,
            &format!("chore:{}", chore.id),
            &chore.entity,
        )?],
        extensions: Vec::new(),
    })
}

// ---------------------------------------------------------- Documents

/// The photos of the Cats `cats` as AXT Documents related to their Pets
/// (cat-1036), without their metadata as every photo that leaves the
/// device. A photo too large for one message is left out and its hash
/// returned second; a private one stays home unless `include_private`.
pub fn document_records(
    catalog: &Catalog,
    cats: &[String],
    include_private: bool,
) -> Result<(Vec<ShareRecord>, Vec<String>)> {
    let mut records = Vec::new();
    let mut too_large = Vec::new();
    for cat in canonical_ids(catalog, cats)? {
        let name = catalog.current(&cat, keys::NAME)?.unwrap_or_default();
        for hash in catalog.images(&cat)? {
            let key = keys::image(&hash);
            if !include_private && catalog.is_field_private(&cat, &key)? {
                continue;
            }
            let Some(bytes) = catalog.image_bytes(&hash) else {
                continue;
            };
            let clean = crate::photo::strip_jpeg_metadata(&bytes);
            if clean.len() > MAX_DOCUMENT_PHOTO {
                too_large.push(hash);
                continue;
            }
            let id = format!("photo:{cat}:{hash}");
            // Newest first: the last entry is when the photo was added.
            let added = catalog
                .field_history(&cat, &key, false)?
                .last()
                .and_then(|e| local_of(&e.date));
            let value = Document {
                title: name.clone(),
                file_name: format!("{hash}.jpg"),
                media_type: "image/jpeg".into(),
                content: clean,
                dated: added.map(|d| AxtDate {
                    year: Some(d.year()),
                    month: Some(d.month() as i32),
                    day: Some(d.day() as i32),
                }),
                notes: String::new(),
                relations: vec![relation_to_pet(catalog, &id, &cat)?],
                extensions: Vec::new(),
            };
            records.push(ShareRecord::new(
                axt_id_of(&id),
                types::DOCUMENT,
                value.into(),
            ));
        }
    }
    Ok((records, too_large))
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::chores::Hhmm;
    use crate::fields::IdDisplay;
    use axt_protocol::examples::Appointment as AxtAppointment;

    fn catalog() -> (tempfile::TempDir, Catalog) {
        let dir = tempfile::tempdir().unwrap();
        let catalog = Catalog::open(dir.path()).unwrap();
        catalog.set_author("Anna").unwrap();
        (dir, catalog)
    }

    fn cat(c: &mut Catalog, name: &str) -> String {
        let id = format!("cat:{}", new_uuid().unwrap());
        c.create_cat(&id, name, None, "cat").unwrap();
        id
    }

    fn day(y: i32, m: u32, d: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, d).unwrap()
    }

    /// The UTC ISO date of a local wall clock time, as entries take it.
    fn at(y: i32, m: u32, d: u32) -> String {
        use chrono::TimeZone;
        Local
            .from_local_datetime(&day(y, m, d).and_hms_opt(0, 0, 0).unwrap())
            .earliest()
            .unwrap()
            .to_rfc3339()
    }

    fn mimi() -> (tempfile::TempDir, Catalog, String) {
        let (dir, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        for (field, value) in [
            ("f:gender", "female"),
            ("f:breed", "Maine Coon"),
            ("f:neutered", "yes"),
            ("f:birthdate", "2024-05"),
            ("f:chipid", "276098106543210"),
            ("f:remarks", "Shy with dogs."),
        ] {
            c.append(&mimi, field, Some(value)).unwrap();
        }
        // Color is a starter Field.
        c.append(&mimi, "f:color", Some("tabby")).unwrap();
        (dir, c, mimi)
    }

    #[test]
    fn a_cat_keeps_its_uuid_and_other_ids_get_a_stable_one() {
        let id = "cat:0f8fad5b-d9cb-469f-a165-70867728950e";
        assert_eq!(axt_id_of(id), "0f8fad5b-d9cb-469f-a165-70867728950e");
        let derived = axt_id_of("clowder:home-1");
        assert_eq!(derived, axt_id_of("clowder:home-1"));
        assert_ne!(derived, axt_id_of("clowder:home-2"));
        assert!(is_uuid(&derived));
        assert_eq!(derived.chars().nth(14), Some('8'));
        assert!(is_uuid(&new_uuid().unwrap()));
    }

    #[test]
    fn the_derived_id_is_the_phones() {
        // sha256("catlog:clowder:home-1"), version 8, variant 10: the
        // same bytes as the Dart axtIdOf.
        let digest = Sha256::digest(b"catlog:clowder:home-1");
        let mut b = [0u8; 16];
        b.copy_from_slice(&digest[..16]);
        b[6] = (b[6] & 0x0f) | 0x80;
        b[8] = (b[8] & 0x3f) | 0x80;
        assert_eq!(axt_id_of("clowder:home-1"), uuid_text(&b));
    }

    #[test]
    fn the_pet_carries_the_fields_it_has() {
        let (_d, c, mimi) = mimi();
        let pet = pet_value(&c, &mimi, false, false).unwrap();
        assert_eq!(pet.name, "Mimi");
        assert_eq!(pet.species, "cat");
        assert_eq!(pet.breed, "Maine Coon");
        assert_eq!(pet.sex, PetSex::Female);
        assert_eq!(pet.neutered, Some(true));
        assert_eq!(
            pet.birthday,
            Some(AxtDate {
                year: Some(2024),
                month: Some(5),
                day: None
            })
        );
        assert_eq!(pet.microchip, "276098106543210");
        assert_eq!(pet.notes, "Shy with dogs.");
        assert!(pet.extensions.is_empty());
    }

    #[test]
    fn a_cat_without_values_is_a_pet_of_defaults() {
        let (_d, mut c) = catalog();
        let bare = cat(&mut c, "Nobody");
        let pet = pet_value(&c, &bare, true, false).unwrap();
        assert_eq!(pet.sex, PetSex::Unknown);
        assert_eq!(pet.neutered, None);
        assert_eq!(pet.birthday, None);
        assert_eq!(pet.microchip, "");
    }

    #[test]
    fn a_private_value_stays_home_unless_private_data_goes() {
        let (_d, mut c, mimi) = mimi();
        c.set_field_private(&mimi, "f:chipid", true).unwrap();
        assert_eq!(pet_value(&c, &mimi, false, false).unwrap().microchip, "");
        assert_eq!(
            pet_value(&c, &mimi, true, false).unwrap().microchip,
            "276098106543210"
        );
    }

    fn home(c: &mut Catalog, name: &str) -> String {
        let id = format!("clowder:{}", new_uuid().unwrap());
        c.create_clowder(&id, name).unwrap();
        id
    }

    #[test]
    fn a_clowder_goes_as_a_place_related_to_its_responsible_person() {
        let (_d, mut c) = catalog();
        let weber = home(&mut c, "Foster home Weber");
        for (slug, v) in [
            ("address", "Lindenweg 3, 12345 Berlin"),
            ("responsible", "Eva Weber"),
            ("phone", "+49 30 1234"),
            ("email", "eva@example.org"),
            ("remarks", "Ring twice"),
        ] {
            c.append(&weber, &keys::user_field(slug), Some(v)).unwrap();
        }
        let place = place_value(&c, &weber, false).unwrap();
        assert_eq!(place.name, "Foster home Weber");
        assert_eq!(
            place.address.map(|a| a.street).as_deref(),
            Some("Lindenweg 3, 12345 Berlin")
        );
        assert_eq!(place.notes, "Ring twice");
        assert!(place.phones.is_empty() && place.emails.is_empty());
        let [relation] = place.relations.as_slice() else {
            panic!("one relation");
        };
        let AxtRelationTarget::RelationRecordTarget(target) = &relation.target else {
            panic!("a record target");
        };
        assert_eq!(target.id, person_id_of(&weber));
        let person = responsible_person_value(&c, &weber, false)
            .unwrap()
            .unwrap();
        assert_eq!(person.display_name, "Eva Weber");
        assert_eq!(person.phones[0].number, "+49 30 1234");
        assert_eq!(person.emails[0].address, "eva@example.org");

        c.set_field_private(&weber, "f:address", true).unwrap();
        assert!(place_value(&c, &weber, false).unwrap().address.is_none());
        assert!(place_value(&c, &weber, true).unwrap().address.is_some());
    }

    #[test]
    fn without_a_responsible_person_the_place_keeps_phone_and_email() {
        let (_d, mut c) = catalog();
        let shelter = home(&mut c, "Shelter");
        c.append(&shelter, "f:phone", Some("+49 30 9999")).unwrap();
        assert!(
            responsible_person_value(&c, &shelter, false)
                .unwrap()
                .is_none()
        );
        let place = place_value(&c, &shelter, false).unwrap();
        assert_eq!(place.phones[0].number, "+49 30 9999");
        assert!(place.relations.is_empty());
    }

    #[test]
    fn a_share_carries_the_places_of_every_home_a_cat_lived_in() {
        let (_d, mut c) = catalog();
        let foster = home(&mut c, "Foster home");
        let forever = home(&mut c, "Forever home");
        c.append(&forever, "f:responsible", Some("Max")).unwrap();
        let mimi = cat(&mut c, "Mimi");
        c.move_cat(&mimi, Some(&foster)).unwrap();
        c.move_cat(&mimi, None).unwrap();
        c.move_cat(&mimi, Some(&forever)).unwrap();
        let stays = stays_of(&c, &mimi).unwrap();
        assert_eq!(
            stays.iter().map(|s| s.clowder.as_str()).collect::<Vec<_>>(),
            [foster.as_str(), forever.as_str()]
        );
        assert!(stays[0].end.is_some() && stays[1].end.is_none());
        let records = place_records(&c, &[mimi], false).unwrap();
        let ids: Vec<_> = records
            .iter()
            .map(|r| (r.type_name, r.id.clone()))
            .collect();
        assert_eq!(
            ids,
            [
                (types::PLACE, axt_id_of(&foster)),
                (types::PLACE, axt_id_of(&forever)),
                (types::PERSON, person_id_of(&forever)),
            ]
        );
    }

    #[test]
    fn each_stay_is_one_located_at_relation_from_move_in_to_move_out() {
        let (_d, mut c) = catalog();
        let foster = home(&mut c, "Foster home");
        let forever = home(&mut c, "Forever home");
        let mimi = cat(&mut c, "Mimi");
        c.move_cat(&mimi, Some(&foster)).unwrap();
        c.move_cat(&mimi, Some(&forever)).unwrap();
        let relations = located_at_relations(&c, &mimi).unwrap();
        assert_eq!(relations.len(), 2);
        assert!(relations.iter().all(|r| r.kind == "axt.located_at"));
        let AxtRelationTarget::RelationRecordTarget(target) = &relations[0].target else {
            panic!("a record target");
        };
        assert_eq!(target.id, axt_id_of(&foster));
        assert_eq!(target.r#type, types::PLACE);
        assert!(relations[0].start.is_some() && relations[0].end.is_some());
        assert!(relations[1].end.is_none());
        let start = relations[0].start.as_ref().unwrap();
        assert_eq!((start.hour, start.minute), (0, 0));
        assert_eq!(
            pet_value(&c, &mimi, false, false).unwrap().relations.len(),
            2
        );
    }

    #[test]
    fn mother_and_father_go_as_parent_relations_with_their_role() {
        let (_d, mut c) = catalog();
        let mama = cat(&mut c, "Mama");
        let papa = cat(&mut c, "Papa");
        let kitten = cat(&mut c, "Kitten");
        c.append(&kitten, "f:mother", Some(&mama)).unwrap();
        c.append(&kitten, "f:father", Some(&papa)).unwrap();
        let relations = pet_value(&c, &kitten, false, false).unwrap().relations;
        assert_eq!(relations.len(), 2);
        let roles: Vec<_> = relations
            .iter()
            .map(|r| (r.kind.as_str(), r.attributes.get("role").cloned()))
            .collect();
        assert_eq!(
            roles,
            [
                ("axt.parent", Some("mother".to_owned())),
                ("axt.parent", Some("father".to_owned()))
            ]
        );
        let AxtRelationTarget::RelationRecordTarget(target) = &relations[0].target else {
            panic!("a record target");
        };
        assert_eq!(target.id, axt_id_of(&mama));
        assert_eq!(target.text, "Mama");

        c.set_field_private(&kitten, "f:mother", true).unwrap();
        assert_eq!(parent_relations(&c, &kitten, false).unwrap().len(), 1);
        assert_eq!(parent_relations(&c, &kitten, true).unwrap().len(), 2);
    }

    #[test]
    fn the_other_fields_travel_as_the_extension() {
        let (_d, c, mimi) = mimi();
        let pet = pet_value(&c, &mimi, false, true).unwrap();
        let [extension] = pet.extensions.as_slice() else {
            panic!("one extension");
        };
        assert_eq!(extension.name, CAT_FIELDS_TYPE);
        let type_ = cat_fields_description(&c).unwrap();
        let schema: serde_json::Value = serde_json::from_str(type_.schema_text()).unwrap();
        let names: Vec<&str> = schema["fields"]
            .as_array()
            .unwrap()
            .iter()
            .map(|f| f["name"].as_str().unwrap())
            .collect();
        assert!(names.contains(&"f_color"));
        assert!(!names.contains(&"f_breed"));
        assert!(!names.contains(&"f_weight"));
        assert!(!names.contains(&"f_mother"));
        // Single-object: marker, fingerprint, then each string by length.
        assert_eq!(extension.data[..2], [0xc3, 0x01]);
        assert_eq!(extension.data[2..10], type_.fingerprint().0);
        let at = names.iter().position(|n| *n == "f_color").unwrap();
        let mut rest = &extension.data[10..];
        for i in 0..names.len() {
            let len = (rest[0] >> 1) as usize;
            if i == at {
                assert_eq!(&rest[1..1 + len], b"tabby");
            }
            rest = &rest[1 + len..];
        }
        assert!(rest.is_empty());
        let _: Value = pet.into();
    }

    #[test]
    fn long_strings_get_a_varint_length() {
        let mut out = Vec::new();
        avro_length(&mut out, 200);
        assert_eq!(out, vec![0x90, 0x03]);
    }

    #[test]
    fn a_new_field_gives_the_extension_a_new_version() {
        let (_d, mut c, _) = mimi();
        let before = cat_fields_description(&c).unwrap();
        c.define_field(
            "Vet",
            FieldType::Text,
            FieldScope::Cat,
            &[],
            IdDisplay::Plain,
            None,
            None,
        )
        .unwrap();
        let after = cat_fields_description(&c).unwrap();
        assert_ne!(after.fingerprint(), before.fingerprint());
    }

    fn draft(entity: &str, time: Option<Hhmm>) -> Appointment {
        Appointment {
            id: String::new(),
            entity: entity.into(),
            date: day(2026, 11, 24),
            time,
            title: "Vaccination".into(),
            notes: "Bring the certificate.".into(),
            linked_field: None,
            linked_value: None,
            alert: AppointmentAlert::HourBefore,
            done: false,
            group: None,
            extra: BTreeMap::new(),
        }
    }

    #[test]
    fn one_appointment_is_one_record_related_to_its_pet() {
        let (_d, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        c.create_appointment(
            "a1",
            &draft(
                &mimi,
                Some(Hhmm {
                    hour: 10,
                    minute: 30,
                }),
            ),
        )
        .unwrap();
        let records = appointment_records(&c, std::slice::from_ref(&mimi)).unwrap();
        let [record] = records.as_slice() else {
            panic!("one record");
        };
        let value = AxtAppointment::try_from(record.value.clone()).unwrap();
        assert_eq!(value.title, "Vaccination");
        assert!(!value.all_day);
        assert_eq!(value.start.hour, 10);
        assert_eq!(value.start.zone, None);
        assert_eq!(
            value.reminders,
            vec![AxtDuration {
                months: 0,
                days: 0,
                millis: -3_600_000
            }]
        );
        let [relation] = value.relations.as_slice() else {
            panic!("one relation");
        };
        let AxtRelationTarget::RelationRecordTarget(target) = &relation.target else {
            panic!("a record target");
        };
        assert_eq!(target.id, axt_id_of(&mimi));
    }

    #[test]
    fn a_vet_run_is_one_record_related_to_every_shared_pet() {
        let (_d, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        let tom = cat(&mut c, "Tom");
        let rex = cat(&mut c, "Rex");
        c.create_appointments(
            &draft(&mimi, None),
            &[(&mimi, "a1"), (&tom, "a2"), (&rex, "a3")],
            "g1",
        )
        .unwrap();
        let records = appointment_records(&c, &[mimi.clone(), tom]).unwrap();
        let [record] = records.as_slice() else {
            panic!("one record");
        };
        let value = AxtAppointment::try_from(record.value.clone()).unwrap();
        assert!(value.all_day);
        assert_eq!(value.relations.len(), 2);
        let other = cat(&mut c, "Nobody");
        assert!(appointment_records(&c, &[other]).unwrap().is_empty());
    }

    #[test]
    fn the_wall_clock_reads_back() {
        let t = day(2026, 3, 29).and_hms_opt(2, 30, 0).unwrap();
        assert_eq!(wall_clock_of(&floating_date_time(t).into()), Some(t));
        let partial = Value::Record(vec![("year".into(), Value::Int(2026))]);
        assert_eq!(wall_clock_of(&partial), None);
        assert_eq!(wall_clock_of(&Value::String("nonsense".into())), None);
    }

    #[test]
    fn every_dated_value_is_its_own_measurement() {
        let (_d, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        c.append_at(
            &mimi,
            "f:weight",
            Some("3200"),
            Some(&at(2026, 9, 1)),
            false,
        )
        .unwrap();
        c.append_at(
            &mimi,
            "f:weight",
            Some("3450"),
            Some(&at(2026, 10, 1)),
            false,
        )
        .unwrap();
        let records = measurement_records(&c, std::slice::from_ref(&mimi), false).unwrap();
        assert_eq!(records.len(), 2);
        let values: Vec<Measurement> = records
            .iter()
            .map(|r| Measurement::try_from(r.value.clone()).unwrap())
            .collect();
        let first = values.iter().find(|v| v.value == 3200.0).unwrap();
        assert_eq!(first.quantity, "Weight");
        assert_eq!(first.unit, "g");
        assert_eq!(first.subject, "Mimi");
        assert_eq!(
            wall_clock_of(&first.measured_at.clone().into()),
            day(2026, 9, 1).and_hms_opt(0, 0, 0)
        );
        assert_eq!(first.relations.len(), 1);
        let again = measurement_records(&c, std::slice::from_ref(&mimi), false).unwrap();
        let ids = |r: &[ShareRecord]| r.iter().map(|r| r.id.clone()).collect::<Vec<_>>();
        assert_eq!(ids(&records), ids(&again));
        c.set_field_private(&mimi, "f:weight", true).unwrap();
        assert!(
            measurement_records(&c, std::slice::from_ref(&mimi), false)
                .unwrap()
                .is_empty()
        );
        assert_eq!(measurement_records(&c, &[mimi], true).unwrap().len(), 2);
    }

    #[test]
    fn a_plan_is_no_measurement() {
        let (_d, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        c.append_at(&mimi, "f:weight", Some("3200"), Some(&at(2027, 9, 1)), true)
            .unwrap();
        assert!(measurement_records(&c, &[mimi], false).unwrap().is_empty());
    }

    #[test]
    fn the_base_units_have_ucum_codes_both_ways() {
        for d in Dimension::ALL {
            assert_eq!(dimension_of_ucum(ucum_of(d)), Some(d));
        }
        assert_eq!(dimension_of_ucum("[lb_av]"), None);
    }

    #[test]
    fn schedules_become_rrules() {
        let every = ChoreSchedule::every;
        assert_eq!(
            rrule_of(&ChoreSchedule::daily()).as_deref(),
            Some("FREQ=DAILY")
        );
        assert_eq!(
            rrule_of(&every(1, ChoreUnit::Days)).as_deref(),
            Some("FREQ=DAILY")
        );
        assert_eq!(
            rrule_of(&every(3, ChoreUnit::Days)).as_deref(),
            Some("FREQ=DAILY;INTERVAL=3")
        );
        assert_eq!(
            rrule_of(&every(2, ChoreUnit::Weeks)).as_deref(),
            Some("FREQ=WEEKLY;INTERVAL=2")
        );
        assert_eq!(
            rrule_of(&every(1, ChoreUnit::Years)).as_deref(),
            Some("FREQ=YEARLY;INTERVAL=1")
        );
        assert_eq!(
            rrule_of(&every(6, ChoreUnit::Months)).as_deref(),
            Some("FREQ=MONTHLY;INTERVAL=6")
        );
        assert_eq!(
            rrule_of(&ChoreSchedule::weekdays(vec![5, 1])).as_deref(),
            Some("FREQ=WEEKLY;BYDAY=MO,FR")
        );
        assert_eq!(rrule_of(&ChoreSchedule::once(None)), None);
    }

    fn chore(entity: &str, schedule: ChoreSchedule, time: Option<Hhmm>) -> Chore {
        Chore {
            id: String::new(),
            entity: entity.into(),
            title: "Drops".into(),
            schedule,
            time,
            start: day(2026, 12, 1),
            paused: false,
            ended: false,
            remind: false,
            remind_at: None,
            extra: BTreeMap::new(),
        }
    }

    #[test]
    fn a_daily_chore_is_a_repeating_task_due_today_done_when_ticked() {
        let (_d, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        let today = day(2026, 12, 7);
        let made = c
            .create_chore(
                "c1",
                &chore(
                    &mimi,
                    ChoreSchedule::daily(),
                    Some(Hhmm { hour: 8, minute: 0 }),
                ),
            )
            .unwrap();
        let task = |c: &Catalog| {
            let records = task_records(c, std::slice::from_ref(&mimi), today).unwrap();
            let [record] = records.as_slice() else {
                panic!("one record");
            };
            Task::try_from(record.value.clone()).unwrap()
        };
        let value = task(&c);
        assert_eq!(value.title, "Drops");
        assert_eq!(value.repeat.as_deref(), Some("FREQ=DAILY"));
        assert!(!value.due_all_day);
        assert_eq!(
            value.due.map(|d| wall_clock_of(&d.into())),
            Some(today.and_hms_opt(8, 0, 0))
        );
        assert!(!value.done);
        assert_eq!(value.relations.len(), 1);
        c.tick_chore(&made, today, today).unwrap();
        assert!(task(&c).done);
    }

    #[test]
    fn a_one_time_chore_is_due_on_its_day_and_does_not_repeat() {
        let (_d, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        c.create_chore(
            "c1",
            &chore(&mimi, ChoreSchedule::once(Some(day(2026, 12, 24))), None),
        )
        .unwrap();
        let records = task_records(&c, &[mimi], day(2026, 12, 7)).unwrap();
        let value = Task::try_from(records[0].value.clone()).unwrap();
        assert_eq!(value.repeat, None);
        assert!(value.due_all_day);
        assert_eq!(
            value.due.map(|d| wall_clock_of(&d.into())),
            Some(day(2026, 12, 24).and_hms_opt(0, 0, 0))
        );
    }

    #[test]
    fn an_ended_chore_is_not_sent() {
        let (_d, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        let made = c
            .create_chore("c1", &chore(&mimi, ChoreSchedule::daily(), None))
            .unwrap();
        c.update_chore(&Chore {
            ended: true,
            ..made
        })
        .unwrap();
        assert!(
            task_records(&c, &[mimi], day(2026, 12, 7))
                .unwrap()
                .is_empty()
        );
    }

    pub(crate) fn jpeg() -> Vec<u8> {
        let image = image::RgbImage::new(4, 4);
        let mut out = std::io::Cursor::new(Vec::new());
        image::DynamicImage::ImageRgb8(image)
            .write_to(&mut out, image::ImageFormat::Jpeg)
            .unwrap();
        out.into_inner()
    }

    #[test]
    fn every_photo_is_a_document_related_to_its_pet() {
        let (_d, mut c) = catalog();
        let mimi = cat(&mut c, "Mimi");
        assert!(
            document_records(&c, std::slice::from_ref(&mimi), true)
                .unwrap()
                .0
                .is_empty()
        );
        let hash = c.add_image(&mimi, &jpeg()).unwrap();
        let (records, too_large) =
            document_records(&c, std::slice::from_ref(&mimi), false).unwrap();
        assert!(too_large.is_empty());
        let value = Document::try_from(records[0].value.clone()).unwrap();
        assert_eq!(value.title, "Mimi");
        assert_eq!(value.file_name, format!("{hash}.jpg"));
        assert_eq!(value.media_type, "image/jpeg");
        assert!(!value.content.is_empty());
        assert!(value.dated.is_some());
        assert_eq!(value.relations.len(), 1);
        c.set_field_private(&mimi, &keys::image(&hash), true)
            .unwrap();
        assert!(
            document_records(&c, std::slice::from_ref(&mimi), false)
                .unwrap()
                .0
                .is_empty()
        );
        assert_eq!(document_records(&c, &[mimi], true).unwrap().0.len(), 1);
    }
}
