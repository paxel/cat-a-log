//! Opening an AXT file (cat-1038, on the desk cat-1042): a dry run that
//! reads the file without keeping anything, the matches it suggests for
//! the keeper to confirm or change, and the apply that writes what the
//! keeper confirmed as the sending app, in one transaction with a Moment
//! before it.
//!
//! What a received record became is kept beside the AXT library's state:
//! `catlog/link/<sender>/<id>` names the Cat, appointment group, entry
//! (`<device>:<dseq>`), chore (`<cat>|<id>`) or photo (`<cat>|<hash>`);
//! `catlog/made/<sender>/<id>` marks a Cat made from a Pet; and
//! `catlog/taken/<sender>/<id>` keeps the value last taken, for the
//! library to tell the keeper's own changes from the sender's.

use std::collections::BTreeMap;

use axt_protocol::examples::PetSex;
use axt_protocol::{FilePreview, RecordChange, Value};
use chrono::{Local, NaiveDate, NaiveDateTime, TimeDelta, TimeZone, Timelike};

use crate::axt::{open_axt_node, types};
use crate::axt_records::{axt_date_of, int_field, local_of, new_uuid, wall_clock_of, weekday_of};
use crate::chores::Hhmm;
use crate::fields::{FieldScope, FieldType, IdDisplay};
use crate::moments::cause;
use crate::partial_date::PartialDate;
use crate::units::Dimension;
use crate::{
    Appointment, AppointmentAlert, Catalog, Chore, ChoreSchedule, ChoreUnit, Error, Moment, Result,
    keys,
};

/// The keeper's choice for a received Measurement: a Field, a new one,
/// or none.
pub const NEW_FIELD_CHOICE: &str = "+new";

/// The largest RRULE `INTERVAL` a chore follows: beyond it the chore's
/// own date steps would overflow, and nobody plans that far.
pub const MAX_INTERVAL: u32 = 1000;

/// What a received record will become, as the preview shows it and the
/// keeper decides it.
#[derive(Debug, Clone, PartialEq)]
pub struct ReceivedRecord {
    pub change: RecordChange,
    /// The Cats the record's relations point at, by the Pets they hold:
    /// Pets of this file or Pets taken from the sender before.
    pub related_pets: Vec<String>,
}

impl ReceivedRecord {
    pub fn id(&self) -> &str {
        &self.change.id
    }

    pub fn type_name(&self) -> Option<&str> {
        self.change.type_name.as_deref()
    }

    pub fn value(&self) -> Option<&Value> {
        self.change.value.as_ref()
    }

    pub fn withdrawn(&self) -> bool {
        self.change.value.is_none()
    }
}

/// A received file read in a dry run, with the suggested matches the
/// keeper confirms or changes before it is applied.
#[derive(Debug, Clone)]
pub struct ReceivePlan {
    pub preview: FilePreview,
    pub records: Vec<ReceivedRecord>,
    /// For each received Pet: the Cat it updates, or none for a new Cat.
    pub pet_choice: BTreeMap<String, Option<String>>,
    /// For each received Measurement: the Field definition it goes to,
    /// [`NEW_FIELD_CHOICE`] for a new Unit Value Field, or none to skip.
    pub field_choice: BTreeMap<String, Option<String>>,
    /// For each record related to no Pet: the Cat it goes to, or none to
    /// skip it.
    pub assign_choice: BTreeMap<String, Option<String>>,
    /// For each received Place: the Clowder it updates, or none for a new
    /// Clowder (cat-1044).
    pub place_choice: BTreeMap<String, Option<String>>,
}

impl ReceivePlan {
    /// The name the sender gave itself, or its short fingerprint.
    pub fn app_name(&self) -> String {
        self.preview
            .app_name
            .clone()
            .unwrap_or_else(|| self.preview.short_fingerprint.clone())
    }

    /// The Author of what this file writes: the app and its fingerprint.
    pub fn author(&self) -> String {
        format!("{} · {}", self.app_name(), self.preview.short_fingerprint)
    }
}

/// What applying a file did.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReceiveResult {
    pub accepted: bool,
    pub touched: Vec<String>,
    pub moment: Option<Moment>,
    /// Records that could not be taken: a unit that does not convert, a
    /// type cat(a)log keeps nowhere yet, a record left unassigned.
    pub skipped: Vec<String>,
}

// --------------------------------------------------------------- links

fn key(kind: &str, sender: &str, id: &str) -> String {
    // The library names a record by its id in lower case; so do these.
    format!("catlog/{kind}/{sender}/{}", id.to_lowercase())
}

/// The catalog thing a received record became: a Cat, an appointment
/// group, an entry, a chore or a photo.
pub fn link_of(catalog: &Catalog, sender: &str, id: &str) -> Result<Option<String>> {
    Ok(catalog
        .axt_read(&key("link", sender, id))?
        .and_then(|raw| String::from_utf8(raw).ok()))
}

fn set_link(catalog: &Catalog, sender: &str, id: &str, target: &str) -> Result<()> {
    catalog.axt_write(&key("link", sender, id), target.as_bytes())
}

// ------------------------------------------------------- value readers

fn text_of<'a>(value: &'a Value, name: &str) -> Option<&'a str> {
    match value.field(name)? {
        Value::String(s) => Some(s),
        _ => None,
    }
}

fn number_of(value: &Value, name: &str) -> Option<f64> {
    match value.field(name)? {
        Value::Double(d) => Some(*d),
        Value::Float(f) => Some(f64::from(*f)),
        Value::Int(i) => Some(f64::from(*i)),
        Value::Long(l) => Some(*l as f64),
        _ => None,
    }
}

fn is_true(value: &Value, name: &str) -> bool {
    value.field(name) == Some(&Value::Boolean(true))
}

/// The ids of the records of the same sender that the relations of
/// `value` point at. The decoder gives a relation's target as the
/// union's branch; a value built by hand may give the plain record.
pub fn related_record_ids(value: &Value) -> Vec<String> {
    own_relations(value, None)
        .into_iter()
        .map(|(_, id)| id)
        .collect()
}

/// The relations of `value`, of `kind` when given, whose target is a
/// record of the same sender, each with that record's id.
fn own_relations<'a>(value: &'a Value, kind: Option<&str>) -> Vec<(&'a Value, String)> {
    let Some(Value::Array(relations)) = value.field("relations") else {
        return Vec::new();
    };
    relations
        .iter()
        .filter(|r| kind.is_none_or(|k| text_of(r, "kind") == Some(k)))
        .filter_map(|r| {
            let target = match r.field("target")? {
                Value::Union { branch, value, .. } if branch == "axt.RelationRecordTarget" => {
                    value.as_ref()
                }
                t @ Value::Record(_) => t,
                _ => return None,
            };
            if !matches!(target.field("sender"), None | Some(Value::Null)) {
                return None;
            }
            text_of(target, "id").map(|id| (r, id.to_owned()))
        })
        .collect()
}

// ------------------------------------------------------------ the units

/// A value in a UCUM unit a received Measurement may carry, as its
/// Dimension and its base amount; none for a unit that does not convert.
fn to_base(unit: &str, v: f64) -> Option<(Dimension, f64)> {
    Some(match unit {
        "g" => (Dimension::Weight, v),
        "kg" => (Dimension::Weight, v * 1000.0),
        "[lb_av]" => (Dimension::Weight, v * 453.59237),
        "cm" => (Dimension::Length, v),
        "m" => (Dimension::Length, v * 100.0),
        "[in_i]" => (Dimension::Length, v * 2.54),
        "mL" => (Dimension::Volume, v),
        "L" => (Dimension::Volume, v * 1000.0),
        "Cel" => (Dimension::Temperature, v),
        "[degF]" => (Dimension::Temperature, (v - 32.0) / 1.8),
        _ => return None,
    })
}

/// The Dimension of a unit a received Measurement may carry; none for a
/// unit cat(a)log cannot convert.
pub fn received_unit_dimension(unit: &str) -> Option<Dimension> {
    to_base(unit, 0.0).map(|(d, _)| d)
}

fn unit_dimension_of(value: &Value) -> Option<Dimension> {
    received_unit_dimension(text_of(value, "unit")?)
}

/// A base amount as the phone writes it: whole numbers without a point.
fn amount_text(base: f64) -> String {
    if base == base.round() && base.abs() < 9.0e15 {
        format!("{}", base.round() as i64)
    } else {
        format!("{base}")
    }
}

/// A wall clock time of this device as the UTC date an entry keeps. A
/// time the clock skips (the hour a summer time begins) is read an hour
/// later, as the phone's `DateTime` does.
fn utc_of(at: NaiveDateTime) -> Option<String> {
    let local = Local.from_local_datetime(&at).earliest().or_else(|| {
        Local
            .from_local_datetime(&at.checked_add_signed(TimeDelta::hours(1))?)
            .earliest()
    })?;
    Some(
        local
            .with_timezone(&chrono::Utc)
            .to_rfc3339_opts(chrono::SecondsFormat::Micros, true),
    )
}

// --------------------------------------------------------- taken values

/// Our own stable, lossless form of a value (the library keeps its own
/// private): a tag for each kind, numbers little-endian, floating point
/// numbers by their bits and lengths as 8 bytes, as the library's.
fn write_value(out: &mut Vec<u8>, value: &Value) {
    fn length(out: &mut Vec<u8>, n: usize) {
        out.extend_from_slice(&(n as u64).to_le_bytes());
    }
    fn text(out: &mut Vec<u8>, t: &str) {
        length(out, t.len());
        out.extend_from_slice(t.as_bytes());
    }
    match value {
        Value::Null => out.push(0),
        Value::Boolean(b) => out.extend([1, u8::from(*b)]),
        Value::Int(i) => {
            out.push(2);
            out.extend_from_slice(&i.to_le_bytes());
        }
        Value::Long(l) => {
            out.push(3);
            out.extend_from_slice(&l.to_le_bytes());
        }
        Value::Float(f) => {
            out.push(4);
            out.extend_from_slice(&f.to_bits().to_le_bytes());
        }
        Value::Double(d) => {
            out.push(5);
            out.extend_from_slice(&d.to_bits().to_le_bytes());
        }
        Value::Bytes(b) => {
            out.push(6);
            length(out, b.len());
            out.extend_from_slice(b);
        }
        Value::String(t) => {
            out.push(7);
            text(out, t);
        }
        Value::Fixed(b) => {
            out.push(8);
            length(out, b.len());
            out.extend_from_slice(b);
        }
        Value::Enum { index, symbol } => {
            out.push(9);
            out.extend_from_slice(&index.to_le_bytes());
            text(out, symbol);
        }
        Value::Array(items) => {
            out.push(10);
            length(out, items.len());
            for item in items {
                write_value(out, item);
            }
        }
        Value::Map(entries) => {
            out.push(11);
            length(out, entries.len());
            for (k, item) in entries {
                text(out, k);
                write_value(out, item);
            }
        }
        Value::Record(fields) => {
            out.push(12);
            length(out, fields.len());
            for (name, item) in fields {
                text(out, name);
                write_value(out, item);
            }
        }
        Value::Union {
            index,
            branch,
            value,
        } => {
            out.push(13);
            out.extend_from_slice(&index.to_le_bytes());
            text(out, branch);
            write_value(out, value);
        }
    }
}

/// The deepest a value read back nests.
const MAX_DEPTH: usize = 512;

fn take_n<const N: usize>(input: &mut &[u8]) -> Option<[u8; N]> {
    let (head, rest) = input.split_first_chunk::<N>()?;
    *input = rest;
    Some(*head)
}

fn take_bytes(input: &mut &[u8]) -> Option<Vec<u8>> {
    let n = usize::try_from(u64::from_le_bytes(take_n(input)?)).ok()?;
    let (head, rest) = input.split_at_checked(n)?;
    *input = rest;
    Some(head.to_vec())
}

fn take_text(input: &mut &[u8]) -> Option<String> {
    String::from_utf8(take_bytes(input)?).ok()
}

/// A count of items of at least one byte each: never more than is left.
fn take_count(input: &mut &[u8]) -> Option<usize> {
    let n = usize::try_from(u64::from_le_bytes(take_n(input)?)).ok()?;
    (n <= input.len()).then_some(n)
}

fn read_value(input: &mut &[u8], depth: usize) -> Option<Value> {
    if depth > MAX_DEPTH {
        return None;
    }
    let inner = depth.saturating_add(1);
    let [tag] = take_n::<1>(input)?;
    Some(match tag {
        0 => Value::Null,
        1 => match take_n::<1>(input)? {
            [0] => Value::Boolean(false),
            [1] => Value::Boolean(true),
            _ => return None,
        },
        2 => Value::Int(i32::from_le_bytes(take_n(input)?)),
        3 => Value::Long(i64::from_le_bytes(take_n(input)?)),
        4 => Value::Float(f32::from_bits(u32::from_le_bytes(take_n(input)?))),
        5 => Value::Double(f64::from_bits(u64::from_le_bytes(take_n(input)?))),
        6 => Value::Bytes(take_bytes(input)?),
        7 => Value::String(take_text(input)?),
        8 => Value::Fixed(take_bytes(input)?),
        9 => Value::Enum {
            index: u32::from_le_bytes(take_n(input)?),
            symbol: take_text(input)?,
        },
        10 => {
            let n = take_count(input)?;
            Value::Array(
                (0..n)
                    .map(|_| read_value(input, inner))
                    .collect::<Option<_>>()?,
            )
        }
        11 => {
            let n = take_count(input)?;
            Value::Map(
                (0..n)
                    .map(|_| Some((take_text(input)?, read_value(input, inner)?)))
                    .collect::<Option<_>>()?,
            )
        }
        12 => {
            let n = take_count(input)?;
            Value::Record(
                (0..n)
                    .map(|_| Some((take_text(input)?, read_value(input, inner)?)))
                    .collect::<Option<_>>()?,
            )
        }
        13 => Value::Union {
            index: u32::from_le_bytes(take_n(input)?),
            branch: take_text(input)?,
            value: Box::new(read_value(input, inner)?),
        },
        _ => return None,
    })
}

/// A taken value as it is kept: its type's name after its length in one
/// byte, then the value in [`write_value`]'s form.
fn encode_taken(type_name: &str, value: &Value) -> Option<Vec<u8>> {
    let mut out = vec![u8::try_from(type_name.len()).ok()?];
    out.extend_from_slice(type_name.as_bytes());
    write_value(&mut out, value);
    Some(out)
}

fn decode_taken(raw: &[u8]) -> Option<(String, Value)> {
    let (&n, rest) = raw.split_first()?;
    let (name, mut rest) = rest.split_at_checked(usize::from(n))?;
    let value = read_value(&mut rest, 0)?;
    rest.is_empty()
        .then(|| Some((String::from_utf8(name.to_vec()).ok()?, value)))
        .flatten()
}

fn keep_taken(catalog: &Catalog, c: &RecordChange) -> Result<()> {
    let at = key("taken", &c.sender, &c.id);
    match (c.type_name.as_deref(), &c.value) {
        (Some(type_name), Some(value)) => match encode_taken(type_name, value) {
            Some(bytes) => catalog.axt_write(&at, &bytes),
            None => Ok(()),
        },
        _ => catalog.axt_delete(&at),
    }
}

// ------------------------------------------------- what the keeper has

fn set_field(value: &mut Value, name: &str, v: Value) {
    if let Value::Record(fields) = value {
        match fields.iter_mut().find(|(n, _)| n == name) {
            Some((_, slot)) => *slot = v,
            None => fields.push((name.to_string(), v)),
        }
    }
}

/// The fields of a Pet that the Cat `cat` holds now; none for those it
/// does not.
fn pet_fields(catalog: &Catalog, cat: &str) -> Result<Vec<(&'static str, Option<Value>)>> {
    let f = |slug: &str| catalog.current(cat, &keys::user_field(slug));
    let text = |v: Option<String>| v.map(Value::String);
    Ok(vec![
        ("name", text(catalog.current(cat, keys::NAME)?)),
        ("species", text(f("species")?)),
        ("breed", text(f("breed")?)),
        (
            "sex",
            match f("gender")?.as_deref() {
                Some("female") => Some(PetSex::Female.into()),
                Some("male") => Some(PetSex::Male.into()),
                Some("unknown") => Some(PetSex::Unknown.into()),
                _ => None,
            },
        ),
        (
            "neutered",
            match f("neutered")?.as_deref() {
                Some("yes") => Some(Value::Boolean(true)),
                Some("no") => Some(Value::Boolean(false)),
                _ => None,
            },
        ),
        (
            "birthday",
            f("birthdate")?
                .and_then(|b| PartialDate::parse(&b))
                .map(|b| axt_date_of(b).into()),
        ),
        ("microchip", text(f("chipid")?)),
        ("notes", text(f("remarks")?)),
    ])
}

/// What the keeper holds of a received record, for the library to tell
/// their own changes from the sender's: the value last taken, for a Pet
/// with the fields cat(a)log keeps read from the catalog. None when the
/// keeper deleted, ended or corrected what it became: their own wins.
fn current_value(catalog: &Catalog, sender: &str, id: &str) -> Result<Option<Value>> {
    let Some((type_name, mut value)) = catalog
        .axt_read(&key("taken", sender, id))?
        .and_then(|raw| decode_taken(&raw))
    else {
        return Ok(None);
    };
    let Some(link) = link_of(catalog, sender, id)? else {
        return Ok(None);
    };
    if gone(catalog, &type_name, &link)? {
        return Ok(None);
    }
    if type_name == types::PET {
        // Only the fields the catalog has: the others stay as taken.
        for (name, now) in pet_fields(catalog, &link)? {
            if let Some(now) = now {
                set_field(&mut value, name, now);
            }
        }
    }
    Ok(Some(value))
}

fn entry_ref(link: &str) -> Option<(&str, i64)> {
    let (device, dseq) = link.rsplit_once(':')?;
    Some((device, dseq.parse().ok()?))
}

fn appointments_of_group(catalog: &Catalog, group: &str) -> Result<Vec<Appointment>> {
    Ok(catalog
        .open_appointments()?
        .into_iter()
        .filter(|a| a.group.as_deref().unwrap_or(&a.id) == group)
        .collect())
}

fn chore_of(catalog: &Catalog, link: &str) -> Result<Option<Chore>> {
    let Some((cat, id)) = link.split_once('|') else {
        return Ok(None);
    };
    Ok(catalog
        .chores_of(cat, true)?
        .into_iter()
        .find(|c| c.id == id))
}

/// Whether the catalog thing a record became was deleted, ended or
/// corrected by the keeper.
fn gone(catalog: &Catalog, type_name: &str, link: &str) -> Result<bool> {
    Ok(match type_name {
        types::PET | types::PLACE | types::PERSON => catalog.is_deleted(link)?,
        types::MEASUREMENT => match entry_ref(link) {
            Some((device, dseq)) => catalog.entry_by_id(device, dseq)?.is_none_or(|e| e.voided),
            None => true,
        },
        types::APPOINTMENT => appointments_of_group(catalog, link)?.is_empty(),
        types::TASK => chore_of(catalog, link)?.is_none_or(|c| c.ended),
        types::DOCUMENT => match link.split_once('|') {
            Some((cat, hash)) => !catalog.images(cat)?.iter().any(|h| h == hash),
            None => true,
        },
        _ => false,
    })
}

// ------------------------------------------------------------- planning

/// The Cat that best matches a received Pet, or none: a Pet taken
/// before, the same Chip ID, or the same name with nothing that
/// disagrees.
pub fn suggest_cat(
    catalog: &Catalog,
    sender: &str,
    pet: &ReceivedRecord,
) -> Result<Option<String>> {
    if let Some(linked) = link_of(catalog, sender, pet.id())?
        && !catalog.is_deleted(&linked)?
    {
        return Ok(Some(linked));
    }
    let value = pet.value();
    let chip =
        crate::fields::normalize_id(value.and_then(|v| text_of(v, "microchip")).unwrap_or(""));
    let name = value
        .and_then(|v| text_of(v, "name"))
        .unwrap_or("")
        .trim()
        .to_lowercase();
    let mut by_name = None;
    for cat in catalog.cats(None)? {
        let own = catalog.current(&cat.id, &keys::user_field("chipid"))?;
        if !chip.is_empty() && own.is_some_and(|o| crate::fields::normalize_id(&o) == chip) {
            return Ok(Some(cat.id));
        }
        if by_name.is_none() && !name.is_empty() && cat.name.trim().to_lowercase() == name {
            by_name = Some(cat.id);
        }
    }
    Ok(by_name)
}

/// The Clowder that best matches a received Place, or none: a Place
/// taken before, or a Clowder of the same name.
pub fn suggest_clowder(
    catalog: &Catalog,
    sender: &str,
    place: &ReceivedRecord,
) -> Result<Option<String>> {
    if let Some(linked) = link_of(catalog, sender, place.id())?
        && !catalog.is_deleted(&linked)?
    {
        return Ok(Some(linked));
    }
    let name = place
        .value()
        .and_then(|v| text_of(v, "name"))
        .unwrap_or("")
        .trim()
        .to_lowercase();
    if name.is_empty() {
        return Ok(None);
    }
    Ok(catalog
        .clowders()?
        .into_iter()
        .find(|c| c.name.trim().to_lowercase() == name)
        .map(|c| c.id))
}

/// The Unit Value Field a received Measurement suggests: one of the same
/// Dimension and name, or none.
pub fn suggest_field(catalog: &Catalog, m: &ReceivedRecord) -> Result<Option<String>> {
    let Some(value) = m.value() else {
        return Ok(None);
    };
    let Some(dimension) = unit_dimension_of(value) else {
        return Ok(None);
    };
    let quantity = text_of(value, "quantity")
        .unwrap_or("")
        .trim()
        .to_lowercase();
    Ok(catalog
        .field_defs(Some(FieldScope::Cat))?
        .into_iter()
        .find(|d| {
            d.field_type == FieldType::UnitValue
                && d.unit_dimension() == dimension
                && d.name.trim().to_lowercase() == quantity
        })
        .map(|d| d.id))
}

fn field_of_entry(catalog: &Catalog, link: &str) -> Result<Option<String>> {
    let Some((device, dseq)) = entry_ref(link) else {
        return Ok(None);
    };
    Ok(catalog.entry_by_id(device, dseq)?.map(|e| {
        let slug = e.field.strip_prefix("f:").unwrap_or(&e.field);
        format!("fielddef:{slug}")
    }))
}

/// Whether the file at `path` is an AXT file: its name ends in `.axt`, or
/// it starts like one (an Avro object container, `Obj` 1), since a copy
/// may have lost its name.
pub fn looks_like_axt(path: &std::path::Path) -> bool {
    if path
        .extension()
        .is_some_and(|e| e.eq_ignore_ascii_case("axt"))
    {
        return true;
    }
    use std::io::Read;
    let mut head = [0u8; 4];
    std::fs::File::open(path)
        .and_then(|mut f| f.read_exact(&mut head))
        .is_ok_and(|()| &head == b"Obj\x01")
}

/// Reads an AXT file and tells what it holds, applying nothing.
pub fn inspect_file(catalog: &Catalog, file: &[u8]) -> Result<FilePreview> {
    Ok(open_axt_node(catalog)?.inspect(file)?)
}

/// Runs the library's apply of `preview` and gives back whether the
/// sender was taken and the changes, which the caller writes.
fn read_changes(
    catalog: &Catalog,
    preview: &FilePreview,
    accept_sender: bool,
) -> Result<(bool, Vec<RecordChange>)> {
    let mut node = open_axt_node(catalog)?;
    let mut changes = Vec::new();
    let result = node.apply(
        preview,
        accept_sender,
        |_, change| {
            changes.push(change);
            Ok(())
        },
        |store, sender, id| {
            current_value(store.catalog, sender, id).map_err(axt_protocol::Error::store)
        },
    )?;
    Ok((result.accepted, changes))
}

/// Reads `preview`'s file in a dry run, and suggests what each record
/// becomes. Nothing of the file is kept.
pub fn plan_receive(catalog: &mut Catalog, preview: FilePreview) -> Result<ReceivePlan> {
    let (_, changes) = catalog.savepoint(false, |c| read_changes(c, &preview, true))?;
    let sender = changes
        .first()
        .map_or_else(|| preview.sender.clone(), |c| c.sender.clone());
    let pets: Vec<String> = changes
        .iter()
        .filter(|c| c.type_name.as_deref() == Some(types::PET))
        .map(|c| c.id.to_lowercase())
        .collect();
    let mut records = Vec::new();
    for change in changes {
        let mut related_pets = Vec::new();
        for id in change
            .value
            .as_ref()
            .map(related_record_ids)
            .unwrap_or_default()
        {
            if pets.contains(&id.to_lowercase()) || link_of(catalog, &sender, &id)?.is_some() {
                related_pets.push(id);
            }
        }
        records.push(ReceivedRecord {
            change,
            related_pets,
        });
    }
    let mut pet_choice = BTreeMap::new();
    let mut field_choice = BTreeMap::new();
    let mut assign_choice = BTreeMap::new();
    let mut place_choice = BTreeMap::new();
    for r in &records {
        if r.withdrawn() {
            continue;
        }
        let id = r.id().to_string();
        match r.type_name() {
            Some(types::PET) => {
                pet_choice.insert(id, suggest_cat(catalog, &sender, r)?);
            }
            Some(types::PLACE) => {
                place_choice.insert(id, suggest_clowder(catalog, &sender, r)?);
            }
            Some(types::MEASUREMENT) => {
                let choice = match link_of(catalog, &sender, &id)? {
                    Some(linked) => field_of_entry(catalog, &linked)?,
                    None => match suggest_field(catalog, r)? {
                        Some(def) => Some(def),
                        None => r
                            .value()
                            .and_then(unit_dimension_of)
                            .map(|_| NEW_FIELD_CHOICE.to_string()),
                    },
                };
                field_choice.insert(id.clone(), choice);
                if r.related_pets.is_empty() {
                    assign_choice.insert(id, None);
                }
            }
            Some(types::APPOINTMENT | types::TASK | types::DOCUMENT)
                if r.related_pets.is_empty() && link_of(catalog, &sender, &id)?.is_none() =>
            {
                assign_choice.insert(id, None);
            }
            _ => {}
        }
    }
    Ok(ReceivePlan {
        preview,
        records,
        pet_choice,
        field_choice,
        assign_choice,
        place_choice,
    })
}

// ------------------------------------------------------------- applying

/// Applies `plan`'s file as the keeper decided it, in one transaction,
/// and records the Moment before it. A first contact is applied only
/// with `accept_sender`.
pub fn apply_receive(
    catalog: &mut Catalog,
    plan: &ReceivePlan,
    accept_sender: bool,
) -> Result<ReceiveResult> {
    let before = catalog.current_seq()?;
    let mut touched: Vec<String> = Vec::new();
    let mut skipped = Vec::new();
    let accepted = catalog.savepoint(true, |c| {
        let (accepted, changes) = read_changes(c, &plan.preview, accept_sender)?;
        if !accepted {
            return Ok(false);
        }
        let sender = changes
            .first()
            .map_or_else(|| plan.preview.sender.clone(), |ch| ch.sender.clone());
        c.remember_app(&sender, &plan.app_name())?;
        let mut field_choice = plan.field_choice.clone();
        c.writing_as(&plan.author(), |c| {
            // Pets and Places first: the other records find their Cats
            // and Clowders through them.
            let first = [types::PET, types::PLACE];
            let ordered = first
                .iter()
                .flat_map(|t| {
                    changes
                        .iter()
                        .filter(move |ch| ch.type_name.as_deref() == Some(*t))
                })
                .chain(
                    changes
                        .iter()
                        .filter(|ch| !ch.type_name.as_deref().is_some_and(|t| first.contains(&t))),
                );
            for ch in ordered {
                keep_taken(c, ch)?;
                match take(c, plan, &mut field_choice, ch)? {
                    Some(done) => {
                        if !touched.contains(&done) {
                            touched.push(done);
                        }
                    }
                    None => skipped.push(ch.id.clone()),
                }
            }
            // Parents and stays last: a Mother may come after her kittens
            // in the file, and the Places after the Pets.
            for ch in &changes {
                if ch.type_name.as_deref() == Some(types::PET) {
                    take_parents(c, ch)?;
                    take_stays(c, ch)?;
                }
            }
            Ok(())
        })?;
        Ok(true)
    })?;
    let changed = catalog.current_seq()? != before;
    let moment = catalog.moment_for(before, changed, cause::IMPORT, Some(&plan.app_name()))?;
    Ok(ReceiveResult {
        accepted,
        touched,
        moment,
        skipped,
    })
}

/// Takes one record into the catalog; the entity it touched, or none
/// when it was skipped.
fn take(
    c: &mut Catalog,
    plan: &ReceivePlan,
    field_choice: &mut BTreeMap<String, Option<String>>,
    ch: &RecordChange,
) -> Result<Option<String>> {
    let link = link_of(c, &ch.sender, &ch.id)?;
    let Some(value) = &ch.value else {
        return withdraw(c, plan, ch, link);
    };
    let Some(type_name) = ch.type_name.as_deref() else {
        return Ok(None);
    };
    // What the keeper removed stays removed: the library reads a missing
    // current value as unchanged, so the guard is here.
    if let Some(link) = &link
        && gone(c, type_name, link)?
    {
        return Ok(None);
    }
    let link = link.as_deref();
    match type_name {
        types::PET => take_pet(c, plan, ch, value, link).map(Some),
        types::PLACE => take_place(c, plan, ch, value, link).map(Some),
        types::PERSON => take_person(c, ch, value),
        types::MEASUREMENT => take_measurement(c, plan, field_choice, ch, value, link),
        types::APPOINTMENT => take_appointment(c, plan, ch, value, link),
        types::TASK => take_task(c, plan, ch, value, link),
        types::DOCUMENT => take_document(c, plan, ch, value, link),
        _ => Ok(None),
    }
}

/// The Cats a record belongs to: its related Pets as they were taken, or
/// the Cat the keeper assigned.
fn cats_of(
    c: &Catalog,
    plan: &ReceivePlan,
    ch: &RecordChange,
    value: &Value,
) -> Result<Vec<String>> {
    let mut cats: Vec<String> = Vec::new();
    for id in related_record_ids(value) {
        if let Some(cat) = link_of(c, &ch.sender, &id)?
            && cat.starts_with("cat:")
            && !c.is_deleted(&cat)?
            && !cats.contains(&cat)
        {
            cats.push(cat);
        }
    }
    if cats.is_empty()
        && let Some(Some(assigned)) = plan.assign_choice.get(&ch.id)
    {
        cats.push(assigned.clone());
    }
    Ok(cats)
}

fn withdraw(
    c: &mut Catalog,
    plan: &ReceivePlan,
    ch: &RecordChange,
    link: Option<String>,
) -> Result<Option<String>> {
    let Some(link) = link else {
        return Ok(None);
    };
    c.axt_delete(&key("link", &ch.sender, &ch.id))?;
    match ch.type_name.as_deref() {
        Some(types::PET) => {
            // A Cat made from the Pet goes with it, unless the keeper
            // wrote anything on it; a Cat the keeper had before the match
            // only loses the link.
            let made_key = key("made", &ch.sender, &ch.id);
            let made = c.axt_read(&made_key)?.is_some();
            c.axt_delete(&made_key)?;
            let author = plan.author();
            let untouched = c.timeline(&link, true)?.iter().all(|e| e.author == author);
            if made && untouched && !c.is_deleted(&link)? {
                c.delete_cat(&link)?;
            }
        }
        Some(types::MEASUREMENT) => {
            if let Some((device, dseq)) = entry_ref(&link)
                && let Some(e) = c.entry_by_id(device, dseq)?
                && !e.voided
            {
                c.remove_entry(e.seq)?;
            }
        }
        Some(types::APPOINTMENT) => {
            for a in appointments_of_group(c, &link)? {
                c.delete_appointment(&a)?;
            }
        }
        Some(types::TASK) => {
            if let Some(chore) = chore_of(c, &link)?
                && !chore.ended
            {
                c.update_chore(&Chore {
                    ended: true,
                    ..chore
                })?;
            }
        }
        Some(types::DOCUMENT) => {
            if !gone(c, types::DOCUMENT, &link)?
                && let Some((cat, hash)) = link.split_once('|')
            {
                c.delete_image(cat, hash)?;
            }
        }
        _ => {}
    }
    Ok(Some(link))
}

fn take_pet(
    c: &mut Catalog,
    plan: &ReceivePlan,
    ch: &RecordChange,
    value: &Value,
    link: Option<&str>,
) -> Result<String> {
    let name = text_of(value, "name").unwrap_or("").trim().to_string();
    let chosen = link
        .map(String::from)
        .or_else(|| plan.pet_choice.get(&ch.id).cloned().flatten());
    let cat = match chosen {
        Some(cat) if !c.is_deleted(&cat)? => cat,
        _ => {
            let cat = format!("cat:{}", new_uuid()?);
            let species = text_of(value, "species").filter(|s| !s.is_empty());
            c.create_cat(
                &cat,
                if name.is_empty() { "?" } else { &name },
                None,
                species.unwrap_or("cat"),
            )?;
            c.axt_write(&key("made", &ch.sender, &ch.id), &[1])?;
            cat
        }
    };
    set_link(c, &ch.sender, &ch.id, &cat)?;
    let birthday = value.field("birthday").and_then(|b| {
        let part = |n: &str| int_field(b, n).and_then(|v| u32::try_from(v).ok());
        let date = PartialDate {
            year: i32::try_from(int_field(b, "year")?).ok()?,
            month: part("month"),
            day: part("day"),
        };
        // Only a date the catalog can read back.
        PartialDate::parse(&date.iso()).map(|d| d.iso())
    });
    let sets: [(String, Option<String>); 8] = [
        (keys::NAME.into(), Some(name)),
        (
            keys::user_field("species"),
            text_of(value, "species").map(String::from),
        ),
        (
            keys::user_field("breed"),
            text_of(value, "breed").map(String::from),
        ),
        (
            keys::user_field("gender"),
            match value.field("sex") {
                Some(Value::Enum { symbol, .. }) if symbol == "FEMALE" => Some("female".into()),
                Some(Value::Enum { symbol, .. }) if symbol == "MALE" => Some("male".into()),
                _ => None,
            },
        ),
        (
            keys::user_field("neutered"),
            match value.field("neutered") {
                Some(Value::Boolean(true)) => Some("yes".into()),
                Some(Value::Boolean(false)) => Some("no".into()),
                _ => None,
            },
        ),
        (keys::user_field("birthdate"), birthday),
        (
            keys::user_field("chipid"),
            text_of(value, "microchip").map(String::from),
        ),
        (
            keys::user_field("remarks"),
            text_of(value, "notes").map(String::from),
        ),
    ];
    for (field, v) in sets {
        let Some(v) = v.filter(|v| !v.is_empty()) else {
            continue;
        };
        if c.current(&cat, &field)?.as_deref() != Some(v.as_str()) {
            c.append(&cat, &field, Some(&v))?;
        }
    }
    Ok(cat)
}

/// The first text of `name` in the list `list` of a received value.
fn first_of(value: &Value, list: &str, name: &str) -> Option<String> {
    let Some(Value::Array(items)) = value.field(list) else {
        return None;
    };
    items
        .iter()
        .filter_map(|i| text_of(i, name))
        .map(str::trim)
        .find(|v| !v.is_empty())
        .map(String::from)
}

/// Appends `v` to `field` of `entity` unless it is empty or there already.
fn set_on(c: &mut Catalog, entity: &str, field: &str, v: Option<&str>) -> Result<()> {
    let Some(v) = v.map(str::trim).filter(|v| !v.is_empty()) else {
        return Ok(());
    };
    if c.current(entity, field)?.as_deref() != Some(v) {
        c.append(entity, field, Some(v))?;
    }
    Ok(())
}

fn take_place(
    c: &mut Catalog,
    plan: &ReceivePlan,
    ch: &RecordChange,
    value: &Value,
    link: Option<&str>,
) -> Result<String> {
    let name = text_of(value, "name").unwrap_or("").trim().to_string();
    let chosen = link
        .map(String::from)
        .or_else(|| plan.place_choice.get(&ch.id).cloned().flatten());
    let clowder = match chosen {
        Some(clowder) if !c.is_deleted(&clowder)? => clowder,
        _ => {
            let clowder = format!("clowder:{}", new_uuid()?);
            c.create_clowder(&clowder, if name.is_empty() { "?" } else { &name })?;
            c.axt_write(&key("made", &ch.sender, &ch.id), &[1])?;
            clowder
        }
    };
    set_link(c, &ch.sender, &ch.id, &clowder)?;
    set_on(c, &clowder, keys::NAME, Some(&name))?;
    if let Some(address) = value.field("address") {
        let parts: Vec<&str> = ["street", "postal_code", "locality", "region", "country"]
            .iter()
            .filter_map(|p| text_of(address, p))
            .map(str::trim)
            .filter(|p| !p.is_empty())
            .collect();
        set_on(
            c,
            &clowder,
            &keys::user_field("address"),
            Some(&parts.join(", ")),
        )?;
    }
    set_on(
        c,
        &clowder,
        &keys::user_field("phone"),
        first_of(value, "phones", "number").as_deref(),
    )?;
    set_on(
        c,
        &clowder,
        &keys::user_field("email"),
        first_of(value, "emails", "address").as_deref(),
    )?;
    set_on(
        c,
        &clowder,
        &keys::user_field("remarks"),
        text_of(value, "notes"),
    )?;
    if let Some(position) = value.field("position")
        && let (Some(lat), Some(lon)) = (
            number_of(position, "latitude"),
            number_of(position, "longitude"),
        )
        && c.position_of(&clowder)? != Some((lat, lon))
    {
        c.append(
            &clowder,
            crate::entities::POSITION_KEY,
            Some(&format!("{lat},{lon}")),
        )?;
    }
    for person in related_record_ids(value) {
        c.axt_write(&key("responsible", &ch.sender, &person), clowder.as_bytes())?;
    }
    Ok(clowder)
}

/// A received Person becomes the responsible person of the Clowder whose
/// Place relates to it; a Person no Place points at is skipped.
fn take_person(c: &mut Catalog, ch: &RecordChange, value: &Value) -> Result<Option<String>> {
    let Some(raw) = c.axt_read(&key("responsible", &ch.sender, &ch.id))? else {
        return Ok(None);
    };
    let Ok(clowder) = String::from_utf8(raw) else {
        return Ok(None);
    };
    if c.is_deleted(&clowder)? {
        return Ok(None);
    }
    set_link(c, &ch.sender, &ch.id, &clowder)?;
    let display = text_of(value, "display_name").unwrap_or("").trim();
    let name = if display.is_empty() {
        [
            "prefix",
            "given_name",
            "middle_name",
            "family_name",
            "suffix",
        ]
        .iter()
        .filter_map(|p| text_of(value, p))
        .map(str::trim)
        .filter(|p| !p.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
    } else {
        display.to_owned()
    };
    set_on(c, &clowder, &keys::user_field("responsible"), Some(&name))?;
    set_on(
        c,
        &clowder,
        &keys::user_field("phone"),
        first_of(value, "phones", "number").as_deref(),
    )?;
    set_on(
        c,
        &clowder,
        &keys::user_field("email"),
        first_of(value, "emails", "address").as_deref(),
    )?;
    Ok(Some(clowder))
}

/// A received day as an entry date: 00:00 of it on this device's clock.
fn received_day(value: Option<&Value>) -> Option<(NaiveDate, String)> {
    let day = wall_clock_of(value?)?.date();
    Some((day, utc_of(day.and_hms_opt(0, 0, 0)?)?))
}

/// The stays of a received Pet, from its relations of kind
/// `axt.located_at` to Places taken from the same app, become Moves of its
/// Cat on their days; a Move the Cat already has on that day is not made
/// twice (cat-1046).
fn take_stays(c: &mut Catalog, ch: &RecordChange) -> Result<()> {
    let (Some(value), Some(cat)) = (&ch.value, link_of(c, &ch.sender, &ch.id)?) else {
        return Ok(());
    };
    if c.is_deleted(&cat)? {
        return Ok(());
    }
    let mut stays = Vec::new();
    for (relation, id) in own_relations(value, Some("axt.located_at")) {
        let Some(clowder) = link_of(c, &ch.sender, &id)? else {
            continue;
        };
        if c.is_deleted(&clowder)? {
            continue;
        }
        let Some(start) = received_day(relation.field("start")) else {
            continue;
        };
        stays.push((clowder, start, received_day(relation.field("end"))));
    }
    stays.sort_by_key(|s| s.1.0);
    let has = |c: &Catalog, clowder: Option<&str>, day: NaiveDate| -> Result<bool> {
        for e in c.field_history(&cat, keys::CLOWDER, false)? {
            let value = match &e.value {
                Some(v) => Some(c.resolve_entity(v)?),
                None => None,
            };
            if local_of(&e.date).map(|t| t.date()) == Some(day) && value.as_deref() == clowder {
                return Ok(true);
            }
        }
        Ok(false)
    };
    for (i, (clowder, (start, start_iso), end)) in stays.iter().enumerate() {
        if !has(c, Some(clowder), *start)? {
            c.append_at(&cat, keys::CLOWDER, Some(clowder), Some(start_iso), false)?;
        }
        // A stay that ended without another one beginning that day left
        // the Cat with no Clowder.
        if let Some((end, end_iso)) = end {
            let next = stays.get(i.saturating_add(1)).map(|n| n.1.0);
            if next != Some(*end) && !has(c, None, *end)? {
                c.append_at(&cat, keys::CLOWDER, None, Some(end_iso), false)?;
            }
        }
    }
    Ok(())
}

/// The Mother and Father of a received Pet, from its relations of kind
/// `axt.parent` whose role is `mother` or `father` and whose Pet was taken
/// from the same app (cat-1045).
fn take_parents(c: &mut Catalog, ch: &RecordChange) -> Result<()> {
    let (Some(value), Some(cat)) = (&ch.value, link_of(c, &ch.sender, &ch.id)?) else {
        return Ok(());
    };
    if c.is_deleted(&cat)? {
        return Ok(());
    }
    for (relation, id) in own_relations(value, Some("axt.parent")) {
        let role = match relation.field("attributes") {
            Some(Value::Map(a)) => match a.get("role") {
                Some(Value::String(r)) => r.as_str(),
                _ => continue,
            },
            _ => continue,
        };
        if role != "mother" && role != "father" {
            continue;
        }
        let Some(parent) = link_of(c, &ch.sender, &id)? else {
            continue;
        };
        if parent == cat || c.is_deleted(&parent)? {
            continue;
        }
        let field = keys::user_field(role);
        if c.current(&cat, &field)?.as_deref() != Some(parent.as_str()) {
            c.append(&cat, &field, Some(&parent))?;
        }
    }
    Ok(())
}

fn take_measurement(
    c: &mut Catalog,
    plan: &ReceivePlan,
    field_choice: &mut BTreeMap<String, Option<String>>,
    ch: &RecordChange,
    value: &Value,
    link: Option<&str>,
) -> Result<Option<String>> {
    let unit = text_of(value, "unit").unwrap_or("");
    let (Some(amount), Some(at)) = (
        number_of(value, "value"),
        value.field("measured_at").and_then(wall_clock_of),
    ) else {
        return Ok(None);
    };
    let Some((dimension, base)) = to_base(unit, amount) else {
        return Ok(None);
    };
    let Some(cat) = cats_of(c, plan, ch, value)?.into_iter().next() else {
        return Ok(None);
    };
    let mut def = field_choice.get(&ch.id).cloned().flatten();
    if def.as_deref() == Some(NEW_FIELD_CHOICE) {
        let quantity = text_of(value, "quantity").unwrap_or("").trim();
        let name = if quantity.is_empty() {
            dimension.name()
        } else {
            quantity
        };
        let made = match c.define_field(
            name,
            FieldType::UnitValue,
            FieldScope::Cat,
            &[],
            IdDisplay::Plain,
            None,
            Some(dimension),
        ) {
            Ok(made) => made,
            // A name the catalog cannot take as a new Field.
            Err(Error::Invalid(_)) => return Ok(None),
            Err(e) => return Err(e),
        };
        // The next Measurement of the same quantity finds the new Field.
        for r in &plan.records {
            let same = r.value().is_some_and(|v| {
                v.field("quantity") == value.field("quantity")
                    && unit_dimension_of(v) == Some(dimension)
            });
            if same
                && let Some(choice) = field_choice.get_mut(r.id())
                && choice.as_deref() == Some(NEW_FIELD_CHOICE)
            {
                *choice = Some(made.clone());
            }
        }
        def = Some(made);
    }
    let Some(def) = def else {
        return Ok(None);
    };
    let Some(field) = c.field_defs(None)?.into_iter().find(|d| {
        d.id == def && d.field_type == FieldType::UnitValue && d.unit_dimension() == dimension
    }) else {
        return Ok(None);
    };
    let (Some(date), true) = (utc_of(at), base.is_finite()) else {
        return Ok(None);
    };
    let text = amount_text(base);
    if let Some((device, dseq)) = link.and_then(entry_ref)
        && let Some(old) = c.entry_by_id(device, dseq)?
        && !old.voided
    {
        if old.value.as_deref() == Some(text.as_str()) && crate::entry::iso(&old.date) == date {
            return Ok(Some(cat));
        }
        c.remove_entry(old.seq)?;
    }
    let device = c.device_id();
    let dseq = c.next_dseq(&device)?;
    c.append_at(&cat, &field.key(), Some(&text), Some(&date), false)?;
    set_link(c, &ch.sender, &ch.id, &format!("{device}:{dseq}"))?;
    Ok(Some(cat))
}

fn take_appointment(
    c: &mut Catalog,
    plan: &ReceivePlan,
    ch: &RecordChange,
    value: &Value,
    link: Option<&str>,
) -> Result<Option<String>> {
    let Some(start) = value.field("start").and_then(wall_clock_of) else {
        return Ok(None);
    };
    let cats = cats_of(c, plan, ch, value)?;
    let Some(first_cat) = cats.first().cloned() else {
        return Ok(None);
    };
    let first = match value.field("reminders") {
        Some(Value::Array(reminders)) => reminders.first(),
        _ => None,
    };
    let alert = match first {
        Some(r) if int_field(r, "days") == Some(-1) => AppointmentAlert::DayBefore,
        Some(r) if int_field(r, "millis").is_some_and(|ms| ms < 0) => AppointmentAlert::HourBefore,
        _ => AppointmentAlert::None,
    };
    let time = (!is_true(value, "all_day")).then(|| Hhmm {
        hour: start.hour(),
        minute: start.minute(),
    });
    let title = text_of(value, "title").unwrap_or("").to_string();
    let notes = text_of(value, "notes").unwrap_or("").to_string();
    let existing = match link {
        Some(link) => appointments_of_group(c, link)?,
        None => Vec::new(),
    };
    if let (Some(a), Some(link)) = (existing.first(), link) {
        let moved = Appointment {
            date: start.date(),
            time,
            title,
            notes,
            alert,
            ..a.clone()
        };
        c.update_appointment_group(&moved)?;
        let missing: Vec<(String, String)> = cats
            .iter()
            .filter(|cat| !existing.iter().any(|e| &e.entity == *cat))
            .map(|cat| Ok((cat.clone(), new_uuid()?)))
            .collect::<Result<_>>()?;
        if !missing.is_empty() {
            let members: Vec<(&str, &str)> = missing
                .iter()
                .map(|(cat, id)| (cat.as_str(), id.as_str()))
                .collect();
            // A lone appointment becomes a group under its own id, which
            // is the link already.
            c.add_to_appointment_group(&moved, &members, link)?;
        }
        return Ok(Some(first_cat));
    }
    let draft = Appointment {
        id: String::new(),
        entity: first_cat.clone(),
        date: start.date(),
        time,
        title,
        notes,
        linked_field: None,
        linked_value: None,
        alert,
        done: false,
        group: None,
        extra: BTreeMap::new(),
    };
    let ids: Vec<(String, String)> = cats
        .iter()
        .map(|cat| Ok((cat.clone(), new_uuid()?)))
        .collect::<Result<_>>()?;
    let members: Vec<(&str, &str)> = ids
        .iter()
        .map(|(cat, id)| (cat.as_str(), id.as_str()))
        .collect();
    let made = c.create_appointments(&draft, &members, &new_uuid()?)?;
    if let Some(a) = made.first() {
        set_link(c, &ch.sender, &ch.id, a.group.as_deref().unwrap_or(&a.id))?;
    }
    Ok(Some(first_cat))
}

/// The chore schedule an RRULE asks for, or none when it asks for one a
/// chore cannot follow (COUNT, UNTIL, BYMONTHDAY and the like, or an
/// interval above [`MAX_INTERVAL`]).
pub fn schedule_of_rrule(rule: &str) -> Option<ChoreSchedule> {
    let mut parts: BTreeMap<String, String> = BTreeMap::new();
    for p in rule.split(';') {
        let (k, v) = p.split_once('=')?;
        if k.is_empty() {
            return None;
        }
        parts.insert(k.to_uppercase(), v.to_string());
    }
    let interval: u32 = parts
        .remove("INTERVAL")
        .as_deref()
        .unwrap_or("1")
        .parse()
        .ok()?;
    let freq = parts.remove("FREQ");
    let by_day = parts.remove("BYDAY");
    parts.remove("WKST");
    if !parts.is_empty() || !(1..=MAX_INTERVAL).contains(&interval) {
        return None;
    }
    if let Some(by_day) = by_day {
        if freq.as_deref() != Some("WEEKLY") || interval != 1 {
            return None;
        }
        let days = by_day
            .split(',')
            .map(weekday_of)
            .collect::<Option<Vec<u32>>>()?;
        return Some(ChoreSchedule::weekdays(days));
    }
    Some(match freq.as_deref()? {
        "DAILY" if interval == 1 => ChoreSchedule::daily(),
        "DAILY" => ChoreSchedule::every(interval, ChoreUnit::Days),
        "WEEKLY" => ChoreSchedule::every(interval, ChoreUnit::Weeks),
        "MONTHLY" => ChoreSchedule::every(interval, ChoreUnit::Months),
        "YEARLY" => ChoreSchedule::every(interval, ChoreUnit::Years),
        _ => return None,
    })
}

fn take_task(
    c: &mut Catalog,
    plan: &ReceivePlan,
    ch: &RecordChange,
    value: &Value,
    link: Option<&str>,
) -> Result<Option<String>> {
    let Some(cat) = cats_of(c, plan, ch, value)?.into_iter().next() else {
        return Ok(None);
    };
    let due = value.field("due").and_then(wall_clock_of);
    let schedule = text_of(value, "repeat")
        .and_then(schedule_of_rrule)
        .unwrap_or_else(|| ChoreSchedule::once(due.map(|d| d.date())));
    let time = due
        .filter(|_| !is_true(value, "due_all_day"))
        .map(|d| Hhmm {
            hour: d.hour(),
            minute: d.minute(),
        });
    let title = text_of(value, "title").unwrap_or("").to_string();
    if let Some(existing) = match link {
        Some(link) => chore_of(c, link)?,
        None => None,
    } {
        c.update_chore(&Chore {
            title,
            schedule,
            time,
            ..existing
        })?;
        return Ok(Some(cat));
    }
    let today = c.now_utc().with_timezone(&Local).date_naive();
    let made = c.create_chore(
        &new_uuid()?,
        &Chore {
            id: String::new(),
            entity: cat.clone(),
            title,
            schedule,
            time,
            start: due.map_or(today, |d| d.date()),
            paused: false,
            ended: false,
            remind: false,
            remind_at: None,
            extra: BTreeMap::new(),
        },
    )?;
    set_link(c, &ch.sender, &ch.id, &format!("{cat}|{}", made.id))?;
    Ok(Some(cat))
}

fn take_document(
    c: &mut Catalog,
    plan: &ReceivePlan,
    ch: &RecordChange,
    value: &Value,
    link: Option<&str>,
) -> Result<Option<String>> {
    let media_type = text_of(value, "media_type").unwrap_or("");
    let Some(Value::Bytes(content)) = value.field("content") else {
        return Ok(None);
    };
    if !media_type.starts_with("image/") {
        return Ok(None);
    }
    let Some(cat) = cats_of(c, plan, ch, value)?.into_iter().next() else {
        return Ok(None);
    };
    if link.is_some() {
        return Ok(Some(cat));
    }
    let jpeg = if media_type == "image/jpeg" {
        content.clone()
    } else {
        match crate::photo::compress_image(content) {
            Ok(jpeg) => jpeg,
            Err(_) => return Ok(None),
        }
    };
    if crate::photo::image_too_large(&jpeg) {
        return Ok(None);
    }
    let hash = c.add_image(&cat, &jpeg)?;
    set_link(c, &ch.sender, &ch.id, &format!("{cat}|{hash}"))?;
    Ok(Some(cat))
}

#[cfg(test)]
mod tests {

    #[test]
    fn axt_files_are_known_by_name_or_first_bytes() {
        let dir = tempfile::tempdir().unwrap();
        let named = dir.path().join("a.axt");
        let copied = dir.path().join("incoming.catsync");
        let zip = dir.path().join("b.catsync");
        std::fs::write(&named, b"").unwrap();
        std::fs::write(&copied, b"Obj\x01rest").unwrap();
        std::fs::write(&zip, b"PK\x03\x04").unwrap();
        assert!(looks_like_axt(&named));
        assert!(looks_like_axt(&copied));
        assert!(!looks_like_axt(&zip));
        assert!(!looks_like_axt(&dir.path().join("missing")));
    }
    use super::*;
    use crate::axt_records::axt_id_of;
    use crate::axt_shares::{AppShare, ShareKinds, write_share_file};
    use crate::{ChoreRepeat, Hhmm as Time};
    use axt_protocol::Outcome;
    use axt_protocol::examples::{AxtRelation, AxtRelationRecordTarget, AxtRelationTarget, Pet};
    use chrono::NaiveDate;

    struct Pair {
        sender: Catalog,
        keeper: Catalog,
        mimi: String,
        _a: tempfile::TempDir,
        _b: tempfile::TempDir,
    }

    fn day(y: i32, m: u32, d: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, d).unwrap()
    }

    fn today() -> NaiveDate {
        day(2026, 12, 7)
    }

    fn local_iso(y: i32, m: u32, d: u32) -> String {
        utc_of(day(y, m, d).and_hms_opt(0, 0, 0).unwrap()).unwrap()
    }

    fn pair() -> Pair {
        let a = tempfile::tempdir().unwrap();
        let b = tempfile::tempdir().unwrap();
        let mut sender = Catalog::open(a.path()).unwrap();
        sender.set_author("Vet").unwrap();
        let keeper = Catalog::open(b.path()).unwrap();
        keeper.set_author("Anna").unwrap();
        let mimi = format!("cat:{}", new_uuid().unwrap());
        sender.create_cat(&mimi, "Mimi", None, "cat").unwrap();
        sender
            .append(&mimi, "f:chipid", Some("276 0981 0000 1234"))
            .unwrap();
        sender.append(&mimi, "f:breed", Some("Siamese")).unwrap();
        sender
            .append_at(
                &mimi,
                "f:weight",
                Some("3200"),
                Some(&local_iso(2026, 9, 1)),
                false,
            )
            .unwrap();
        Pair {
            sender,
            keeper,
            mimi,
            _a: a,
            _b: b,
        }
    }

    impl Pair {
        fn share(&self, kinds: ShareKinds) -> AppShare {
            AppShare {
                receiver: hex::encode(open_axt_node(&self.keeper).unwrap().public_key()),
                app_name: "Keeper".into(),
                cats: vec![self.mimi.clone()],
                kinds,
                include_private: false,
            }
        }

        fn file(&self, share: &AppShare) -> Vec<u8> {
            write_share_file(&self.sender, share, today()).unwrap().file
        }

        fn plan(&mut self, file: &[u8]) -> ReceivePlan {
            let preview = inspect_file(&self.keeper, file).unwrap();
            plan_receive(&mut self.keeper, preview).unwrap()
        }

        fn receive_with(
            &mut self,
            file: &[u8],
            choose: impl FnOnce(&mut ReceivePlan),
        ) -> (ReceivePlan, ReceiveResult) {
            let mut plan = self.plan(file);
            choose(&mut plan);
            let result = apply_receive(&mut self.keeper, &plan, true).unwrap();
            (plan, result)
        }

        fn receive(&mut self, file: &[u8]) -> (ReceivePlan, ReceiveResult) {
            self.receive_with(file, |_| {})
        }

        fn only_cat(&self) -> String {
            let cats = self.keeper.cats(None).unwrap();
            assert_eq!(cats.len(), 1);
            cats[0].id.clone()
        }
    }

    fn measurements() -> ShareKinds {
        ShareKinds {
            measurements: true,
            ..ShareKinds::default()
        }
    }

    fn home_of_mimi(p: &mut Pair) -> String {
        let weber = format!("clowder:{}", new_uuid().unwrap());
        p.sender
            .create_clowder(&weber, "Foster home Weber")
            .unwrap();
        for (slug, v) in [
            ("address", "Lindenweg 3, 12345 Berlin"),
            ("responsible", "Eva Weber"),
            ("phone", "+49 30 1234"),
            ("email", "eva@example.org"),
        ] {
            p.sender
                .append(&weber, &crate::keys::user_field(slug), Some(v))
                .unwrap();
        }
        p.sender.move_cat(&p.mimi, Some(&weber)).unwrap();
        weber
    }

    #[test]
    fn a_received_place_becomes_a_clowder_with_its_responsible_person() {
        let mut p = pair();
        home_of_mimi(&mut p);
        let file = p.file(&p.share(ShareKinds::default()));
        let (plan, result) = p.receive(&file);
        assert_eq!(plan.place_choice.values().collect::<Vec<_>>(), [&None]);
        assert!(result.skipped.is_empty(), "{:?}", result.skipped);
        let clowders = p.keeper.clowders().unwrap();
        let [clowder] = clowders.as_slice() else {
            panic!("one clowder");
        };
        assert_eq!(clowder.name, "Foster home Weber");
        let field = |slug: &str| {
            p.keeper
                .current(&clowder.id, &crate::keys::user_field(slug))
                .unwrap()
        };
        assert_eq!(
            field("address").as_deref(),
            Some("Lindenweg 3, 12345 Berlin")
        );
        assert_eq!(field("responsible").as_deref(), Some("Eva Weber"));
        assert_eq!(field("phone").as_deref(), Some("+49 30 1234"));
        assert_eq!(field("email").as_deref(), Some("eva@example.org"));
    }

    #[test]
    fn a_place_suggests_the_clowder_of_the_same_name_and_updates_it() {
        let mut p = pair();
        let weber = home_of_mimi(&mut p);
        let own = format!("clowder:{}", new_uuid().unwrap());
        p.keeper.create_clowder(&own, "foster home weber").unwrap();
        let file = p.file(&p.share(ShareKinds::default()));
        let (plan, _) = p.receive(&file);
        assert_eq!(
            plan.place_choice.values().collect::<Vec<_>>(),
            [&Some(own.clone())]
        );
        assert_eq!(p.keeper.clowders().unwrap().len(), 1);
        p.sender
            .append(&weber, "f:responsible", Some("Max Weber"))
            .unwrap();
        let file = p.file(&p.share(ShareKinds::default()));
        p.receive(&file);
        assert_eq!(
            p.keeper.current(&own, "f:responsible").unwrap().as_deref(),
            Some("Max Weber")
        );
    }

    #[test]
    fn received_stays_become_the_moves_of_the_cat_once() {
        let mut p = pair();
        let foster = format!("clowder:{}", new_uuid().unwrap());
        let forever = format!("clowder:{}", new_uuid().unwrap());
        p.sender.create_clowder(&foster, "Foster home").unwrap();
        p.sender.create_clowder(&forever, "Forever home").unwrap();
        let mimi = p.mimi.clone();
        p.sender
            .append_at(
                &mimi,
                "clowder",
                Some(&foster),
                Some(&local_iso(2026, 3, 1)),
                false,
            )
            .unwrap();
        p.sender
            .append_at(
                &mimi,
                "clowder",
                Some(&forever),
                Some(&local_iso(2026, 6, 15)),
                false,
            )
            .unwrap();
        let file = p.file(&p.share(ShareKinds::default()));
        p.receive(&file);
        let cat = p.only_cat();
        let homes: BTreeMap<String, String> = p
            .keeper
            .clowders()
            .unwrap()
            .into_iter()
            .map(|c| (c.name, c.id))
            .collect();
        assert_eq!(
            p.keeper.current(&cat, "clowder").unwrap(),
            homes.get("Forever home").cloned()
        );
        let moves = |k: &Catalog| {
            let mut m: Vec<_> = k
                .field_history(&cat, "clowder", false)
                .unwrap()
                .into_iter()
                .map(|e| (e.value, local_of(&e.date).map(|t| t.date())))
                .collect();
            m.reverse();
            m
        };
        assert_eq!(
            moves(&p.keeper),
            [
                (homes.get("Foster home").cloned(), Some(day(2026, 3, 1))),
                (homes.get("Forever home").cloned(), Some(day(2026, 6, 15))),
            ]
        );
        let file = p.file(&p.share(ShareKinds::default()));
        p.receive(&file);
        assert_eq!(moves(&p.keeper).len(), 2);
    }

    #[test]
    fn a_stay_that_ended_with_no_new_home_makes_the_cat_a_stray() {
        let mut p = pair();
        let foster = format!("clowder:{}", new_uuid().unwrap());
        p.sender.create_clowder(&foster, "Foster home").unwrap();
        let mimi = p.mimi.clone();
        p.sender
            .append_at(
                &mimi,
                "clowder",
                Some(&foster),
                Some(&local_iso(2026, 3, 1)),
                false,
            )
            .unwrap();
        p.sender
            .append_at(&mimi, "clowder", None, Some(&local_iso(2026, 9, 1)), false)
            .unwrap();
        let file = p.file(&p.share(ShareKinds::default()));
        p.receive(&file);
        let cat = p.only_cat();
        assert_eq!(p.keeper.current(&cat, "clowder").unwrap(), None);
    }

    #[test]
    fn a_kitten_gets_its_mother_and_father_of_the_same_file() {
        let mut p = pair();
        let mama = format!("cat:{}", new_uuid().unwrap());
        let papa = format!("cat:{}", new_uuid().unwrap());
        p.sender.create_cat(&mama, "Mama", None, "cat").unwrap();
        p.sender.create_cat(&papa, "Papa", None, "cat").unwrap();
        p.sender.append(&p.mimi, "f:mother", Some(&mama)).unwrap();
        p.sender.append(&p.mimi, "f:father", Some(&papa)).unwrap();
        let mut share = p.share(ShareKinds::default());
        // The kitten comes first: its parents are taken after it.
        share.cats = vec![p.mimi.clone(), mama, papa];
        let file = p.file(&share);
        p.receive(&file);
        let named = |name: &str| {
            p.keeper
                .cats(None)
                .unwrap()
                .into_iter()
                .find(|c| c.name == name)
                .unwrap()
                .id
        };
        let kitten = named("Mimi");
        assert_eq!(
            p.keeper.current(&kitten, "f:mother").unwrap(),
            Some(named("Mama"))
        );
        assert_eq!(
            p.keeper.current(&kitten, "f:father").unwrap(),
            Some(named("Papa"))
        );
    }

    #[test]
    fn a_parent_that_never_came_is_left_out() {
        let mut p = pair();
        let mama = format!("cat:{}", new_uuid().unwrap());
        p.sender.create_cat(&mama, "Mama", None, "cat").unwrap();
        p.sender.append(&p.mimi, "f:mother", Some(&mama)).unwrap();
        let file = p.file(&p.share(ShareKinds::default()));
        p.receive(&file);
        let kitten = p.only_cat();
        assert_eq!(p.keeper.current(&kitten, "f:mother").unwrap(), None);
    }

    #[test]
    fn the_preview_keeps_nothing_and_suggests_a_new_cat() {
        let mut p = pair();
        let file = p.file(&p.share(measurements()));
        let plan = p.plan(&file);
        assert_eq!(plan.records.len(), 2);
        assert_eq!(plan.pet_choice.values().collect::<Vec<_>>(), vec![&None]);
        assert_eq!(
            plan.field_choice.values().collect::<Vec<_>>(),
            vec![&Some("fielddef:weight".to_string())]
        );
        assert!(p.keeper.cats(None).unwrap().is_empty());
        assert!(p.keeper.known_apps().unwrap().is_empty());
        // The dry run leaves a first contact a first contact.
        assert!(inspect_file(&p.keeper, &file).unwrap().first_contact);
    }

    #[test]
    fn a_received_pet_becomes_a_cat_written_by_the_sending_app() {
        let mut p = pair();
        let file = p.file(&p.share(measurements()));
        let (plan, result) = p.receive(&file);
        assert!(result.accepted);
        assert!(result.moment.is_some());
        assert!(result.skipped.is_empty());
        let cat = p.only_cat();
        assert_eq!(
            p.keeper.current(&cat, keys::NAME).unwrap().as_deref(),
            Some("Mimi")
        );
        assert_eq!(
            p.keeper.current(&cat, "f:breed").unwrap().as_deref(),
            Some("Siamese")
        );
        let breed = p.keeper.field_history(&cat, "f:breed", false).unwrap();
        assert_eq!(breed.len(), 1);
        assert_eq!(breed[0].author, plan.author());
        assert!(plan.author().starts_with("cat(a)log · "));
        assert_eq!(
            p.keeper.current(&cat, "f:weight").unwrap().as_deref(),
            Some("3200")
        );
        let weight = p.keeper.field_history(&cat, "f:weight", false).unwrap();
        assert_eq!(
            weight[0].date,
            local_iso(2026, 9, 1),
            "the wall clock it was measured at"
        );
        assert_eq!(
            p.keeper
                .known_apps()
                .unwrap()
                .into_values()
                .collect::<Vec<_>>(),
            vec![plan.app_name()]
        );
        // Not the keeper's own name: the author of the device stays.
        assert_eq!(p.keeper.author().as_deref(), Some("Anna"));
    }

    #[test]
    fn a_second_file_updates_instead_of_adding_again() {
        let mut p = pair();
        let share = p.share(measurements());
        let first = p.file(&share);
        p.receive(&first);
        let mimi = p.mimi.clone();
        p.sender.append(&mimi, "f:breed", Some("Thai")).unwrap();
        let second = p.file(&share);
        let (plan, _) = p.receive(&second);
        let pet = plan
            .records
            .iter()
            .find(|r| r.type_name() == Some(types::PET))
            .unwrap();
        // The keeper's catalog reads as taken: no change of their own.
        assert_eq!(pet.change.outcome, Outcome::Applied);
        let cat = p.only_cat();
        assert_eq!(
            p.keeper.current(&cat, "f:breed").unwrap().as_deref(),
            Some("Thai")
        );
        assert_eq!(
            p.keeper
                .field_history(&cat, "f:weight", false)
                .unwrap()
                .len(),
            1
        );
    }

    #[test]
    fn a_pet_with_a_known_chip_id_is_matched_to_its_cat() {
        let mut p = pair();
        let own = format!("cat:{}", new_uuid().unwrap());
        p.keeper.create_cat(&own, "Mimmi", None, "cat").unwrap();
        p.keeper
            .append(&own, "f:chipid", Some("276098100001234"))
            .unwrap();
        let file = p.file(&p.share(ShareKinds::default()));
        let (plan, _) = p.receive(&file);
        assert_eq!(
            plan.pet_choice.values().collect::<Vec<_>>(),
            vec![&Some(own.clone())]
        );
        assert_eq!(p.only_cat(), own);
        assert_eq!(
            p.keeper.current(&own, keys::NAME).unwrap().as_deref(),
            Some("Mimi")
        );
    }

    #[test]
    fn a_pet_taken_off_the_share_deletes_the_cat_made_from_it() {
        let mut p = pair();
        let tom = format!("cat:{}", new_uuid().unwrap());
        p.sender.create_cat(&tom, "Tom", None, "cat").unwrap();
        let mut share = p.share(ShareKinds::default());
        share.cats.push(tom);
        let both = p.file(&share);
        p.receive(&both);
        assert_eq!(p.keeper.cats(None).unwrap().len(), 2);
        share.cats.truncate(1);
        let one = p.file(&share);
        p.receive(&one);
        let cat = p.only_cat();
        assert_eq!(
            p.keeper.current(&cat, keys::NAME).unwrap().as_deref(),
            Some("Mimi")
        );
    }

    #[test]
    fn a_matched_cat_only_loses_its_link_when_withdrawn() {
        let mut p = pair();
        let own = format!("cat:{}", new_uuid().unwrap());
        p.keeper.create_cat(&own, "Mimi", None, "cat").unwrap();
        let mut share = p.share(ShareKinds::default());
        let file = p.file(&share);
        p.receive(&file);
        share.cats.clear();
        let none = p.file(&share);
        let (_, result) = p.receive(&none);
        assert_eq!(result.touched, vec![own.clone()]);
        assert_eq!(p.only_cat(), own);
        assert!(p.keeper.axt_keys("catlog/link/").unwrap().is_empty());
    }

    #[test]
    fn a_cat_the_keeper_wrote_on_stays_when_its_pet_is_withdrawn() {
        let mut p = pair();
        let mut share = p.share(ShareKinds::default());
        let file = p.file(&share);
        p.receive(&file);
        let cat = p.only_cat();
        p.keeper
            .append(&cat, "f:remarks", Some("Likes the window."))
            .unwrap();
        share.cats.clear();
        let none = p.file(&share);
        p.receive(&none);
        assert_eq!(p.only_cat(), cat);
    }

    #[test]
    fn a_skipped_measurement_writes_nothing() {
        let mut p = pair();
        let file = p.file(&p.share(measurements()));
        let (_, result) = p.receive_with(&file, |plan| {
            for choice in plan.field_choice.values_mut() {
                *choice = None;
            }
        });
        assert_eq!(result.skipped.len(), 1);
        let cat = p.only_cat();
        assert!(
            p.keeper
                .field_history(&cat, "f:weight", false)
                .unwrap()
                .is_empty()
        );
    }

    #[test]
    fn a_new_field_is_made_for_a_quantity_the_catalog_lacks() {
        let mut p = pair();
        let file = p.file(&p.share(measurements()));
        let (plan, result) = p.receive_with(&file, |plan| {
            for choice in plan.field_choice.values_mut() {
                *choice = Some(NEW_FIELD_CHOICE.into());
            }
        });
        // "Weight" exists: the name cannot become a new Field.
        assert_eq!(result.skipped.len(), 1, "{:?}", plan.field_choice);
        p.sender
            .rename_field("fielddef:weight", "Body mass")
            .unwrap();
        let again = p.file(&p.share(measurements()));
        let (plan, result) = p.receive(&again);
        assert_eq!(
            plan.field_choice.values().collect::<Vec<_>>(),
            vec![&Some(NEW_FIELD_CHOICE.to_string())]
        );
        assert!(result.skipped.is_empty());
        let cat = p.only_cat();
        assert_eq!(
            p.keeper.current(&cat, "f:body-mass").unwrap().as_deref(),
            Some("3200")
        );
    }

    #[test]
    fn appointments_chores_and_photos_come_with_their_pet() {
        let mut p = pair();
        let mimi = p.mimi.clone();
        p.sender
            .create_appointment(
                "a1",
                &Appointment {
                    id: String::new(),
                    entity: mimi.clone(),
                    date: day(2026, 12, 20),
                    time: Some(Time {
                        hour: 9,
                        minute: 15,
                    }),
                    title: "Vaccination".into(),
                    notes: String::new(),
                    linked_field: None,
                    linked_value: None,
                    alert: AppointmentAlert::DayBefore,
                    done: false,
                    group: None,
                    extra: BTreeMap::new(),
                },
            )
            .unwrap();
        p.sender
            .create_chore(
                "c1",
                &Chore {
                    id: String::new(),
                    entity: mimi.clone(),
                    title: "Drops".into(),
                    schedule: ChoreSchedule::weekdays(vec![1]),
                    time: None,
                    start: day(2026, 12, 1),
                    paused: false,
                    ended: false,
                    remind: false,
                    remind_at: None,
                    extra: BTreeMap::new(),
                },
            )
            .unwrap();
        p.sender
            .add_image(&mimi, &crate::axt_records::tests::jpeg())
            .unwrap();
        let kinds = ShareKinds {
            appointments: true,
            tasks: true,
            photos: true,
            ..ShareKinds::default()
        };
        let file = p.file(&p.share(kinds));
        let (_, result) = p.receive(&file);
        assert!(result.skipped.is_empty(), "{:?}", result.skipped);
        let cat = p.only_cat();
        let appointments = p.keeper.open_appointments().unwrap();
        let [a] = appointments.as_slice() else {
            panic!("one appointment");
        };
        assert_eq!(a.entity, cat);
        assert_eq!(a.title, "Vaccination");
        assert_eq!(
            a.time,
            Some(Time {
                hour: 9,
                minute: 15
            })
        );
        assert_eq!(a.alert, AppointmentAlert::DayBefore);
        let chores = p.keeper.chores_of(&cat, false).unwrap();
        let [c] = chores.as_slice() else {
            panic!("one chore");
        };
        assert_eq!(c.title, "Drops");
        assert_eq!(c.schedule.repeat, ChoreRepeat::Weekdays);
        assert_eq!(c.schedule.weekdays, vec![1]);
        assert_eq!(p.keeper.images(&cat).unwrap().len(), 1);
        // A second file changes nothing: each record is linked.
        let again = p.file(&p.share(kinds));
        let (_, second) = p.receive(&again);
        assert_eq!(second.moment, None);
        assert_eq!(p.keeper.open_appointments().unwrap().len(), 1);
        assert_eq!(p.keeper.images(&cat).unwrap().len(), 1);
    }

    #[test]
    fn later_changes_of_related_records_arrive() {
        let mut p = pair();
        let mimi = p.mimi.clone();
        let a = p
            .sender
            .create_appointment(
                "a1",
                &Appointment {
                    id: String::new(),
                    entity: mimi.clone(),
                    date: day(2026, 12, 20),
                    time: None,
                    title: "Vaccination".into(),
                    notes: String::new(),
                    linked_field: None,
                    linked_value: None,
                    alert: AppointmentAlert::None,
                    done: false,
                    group: None,
                    extra: BTreeMap::new(),
                },
            )
            .unwrap();
        let share = p.share(ShareKinds {
            appointments: true,
            measurements: true,
            ..ShareKinds::default()
        });
        let first = p.file(&share);
        p.receive(&first);
        assert_eq!(p.keeper.axt_keys("catlog/taken/").unwrap().len(), 3);
        p.sender
            .update_appointment_group(&Appointment {
                title: "Check-up".into(),
                ..a
            })
            .unwrap();
        let entry = p.sender.field_history(&mimi, "f:weight", false).unwrap()[0].clone();
        p.sender
            .correct_entry(entry.seq, Some("3300"), None)
            .unwrap();
        let second = p.file(&share);
        p.receive(&second);
        let cat = p.only_cat();
        assert_eq!(p.keeper.open_appointments().unwrap()[0].title, "Check-up");
        assert_eq!(
            p.keeper.current(&cat, "f:weight").unwrap().as_deref(),
            Some("3300")
        );
        assert_eq!(
            p.keeper
                .field_history(&cat, "f:weight", false)
                .unwrap()
                .len(),
            1
        );
    }

    #[test]
    fn a_vet_run_that_grows_stays_one_group() {
        let mut p = pair();
        let mimi = p.mimi.clone();
        let tom = format!("cat:{}", new_uuid().unwrap());
        p.sender.create_cat(&tom, "Tom", None, "cat").unwrap();
        let a = p
            .sender
            .create_appointment(
                "a1",
                &Appointment {
                    id: String::new(),
                    entity: mimi.clone(),
                    date: day(2026, 12, 20),
                    time: None,
                    title: "Vaccination".into(),
                    notes: String::new(),
                    linked_field: None,
                    linked_value: None,
                    alert: AppointmentAlert::None,
                    done: false,
                    group: None,
                    extra: BTreeMap::new(),
                },
            )
            .unwrap();
        let mut share = p.share(ShareKinds {
            appointments: true,
            ..ShareKinds::default()
        });
        share.cats.push(tom.clone());
        let first = p.file(&share);
        p.receive(&first);
        p.sender
            .add_to_appointment_group(&a, &[(&tom, "a2")], "a1")
            .unwrap();
        let grouped = Appointment {
            group: Some("a1".into()),
            ..a
        };
        p.sender
            .update_appointment_group(&Appointment {
                title: "Check-up".into(),
                ..grouped.clone()
            })
            .unwrap();
        let second = p.file(&share);
        p.receive(&second);
        let groups = p.keeper.open_appointment_groups().unwrap();
        let [group] = groups.as_slice() else {
            panic!("expected one open appointment group");
        };
        assert_eq!(group.len(), 2);
        assert!(group.iter().all(|a| a.title == "Check-up"));
        // And the next change still finds it.
        p.sender
            .update_appointment_group(&Appointment {
                title: "Booster".into(),
                ..grouped
            })
            .unwrap();
        let third = p.file(&share);
        p.receive(&third);
        let groups = p.keeper.open_appointment_groups().unwrap();
        assert_eq!(groups.len(), 1);
        assert_eq!(groups[0].len(), 2);
        assert!(groups[0].iter().all(|a| a.title == "Booster"));
    }

    #[test]
    fn what_the_keeper_removed_does_not_come_back() {
        let mut p = pair();
        let mimi = p.mimi.clone();
        let a = p
            .sender
            .create_appointment(
                "a1",
                &Appointment {
                    id: String::new(),
                    entity: mimi,
                    date: day(2026, 12, 20),
                    time: None,
                    title: "Vaccination".into(),
                    notes: String::new(),
                    linked_field: None,
                    linked_value: None,
                    alert: AppointmentAlert::None,
                    done: false,
                    group: None,
                    extra: BTreeMap::new(),
                },
            )
            .unwrap();
        let share = p.share(ShareKinds {
            appointments: true,
            ..ShareKinds::default()
        });
        let first = p.file(&share);
        p.receive(&first);
        let mine = p.keeper.open_appointments().unwrap()[0].clone();
        p.keeper.delete_appointment(&mine).unwrap();
        p.sender
            .update_appointment_group(&Appointment {
                title: "Check-up".into(),
                ..a
            })
            .unwrap();
        let second = p.file(&share);
        p.receive(&second);
        assert!(p.keeper.open_appointments().unwrap().is_empty());
    }

    #[test]
    fn an_upper_case_id_is_one_record() {
        let mut p = pair();
        let id = axt_id_of(&p.mimi).to_uppercase();
        let pet_type = crate::axt::axt_type(types::PET).unwrap();
        let key = open_axt_node(&p.keeper).unwrap().public_key();
        let mut pet = crate::axt_records::pet_value(&p.sender, &p.mimi, false, false).unwrap();
        let write = |sender: &Catalog, pet: Pet| {
            open_axt_node(sender)
                .unwrap()
                .write_file(
                    &[axt_protocol::OutgoingRecord::new(
                        &id,
                        &pet_type,
                        pet.into(),
                    )],
                    Some(&key),
                    false,
                )
                .unwrap()
        };
        let first = write(&p.sender, pet.clone());
        p.receive(&first);
        pet.breed = "Thai".into();
        let second = write(&p.sender, pet);
        p.receive(&second);
        let cat = p.only_cat();
        assert_eq!(
            p.keeper.current(&cat, "f:breed").unwrap().as_deref(),
            Some("Thai")
        );
        assert!(
            p.keeper
                .axt_keys("catlog/")
                .unwrap()
                .iter()
                .all(|k| *k == k.to_lowercase())
        );
    }

    #[test]
    fn a_first_contact_waits_for_the_keeper() {
        let mut p = pair();
        let file = p.file(&p.share(ShareKinds::default()));
        let plan = p.plan(&file);
        let result = apply_receive(&mut p.keeper, &plan, false).unwrap();
        assert!(!result.accepted);
        assert!(p.keeper.cats(None).unwrap().is_empty());
        assert!(p.keeper.known_apps().unwrap().is_empty());
    }

    #[test]
    fn relation_targets_are_read_as_branches_and_as_records() {
        let target = AxtRelationRecordTarget {
            id: "abc".into(),
            sender: None,
            r#type: types::PET.into(),
            text: String::new(),
        };
        let relation = AxtRelation {
            id: "r".into(),
            kind: "axt.related".into(),
            target: AxtRelationTarget::RelationRecordTarget(target.clone()),
            note: String::new(),
            start: None,
            end: None,
            attributes: BTreeMap::new(),
        };
        let branch: Value = relation.into();
        let mut plain = branch.clone();
        set_field(&mut plain, "target", target.into());
        for r in [branch, plain] {
            let value = Value::Record(vec![("relations".into(), Value::Array(vec![r]))]);
            assert_eq!(related_record_ids(&value), vec!["abc"]);
        }
        let other = Value::Record(vec![(
            "relations".into(),
            Value::Array(vec![Value::Record(vec![(
                "target".into(),
                Value::Record(vec![
                    ("id".into(), Value::String("x".into())),
                    ("sender".into(), Value::Fixed(vec![0; 32])),
                ]),
            )])]),
        )]);
        assert!(related_record_ids(&other).is_empty());
    }

    #[test]
    fn taken_values_read_back_whole() {
        let pet = Pet {
            name: "Mimi".into(),
            species: "cat".into(),
            breed: String::new(),
            sex: PetSex::Female,
            neutered: Some(true),
            birthday: None,
            microchip: String::new(),
            notes: String::new(),
            relations: Vec::new(),
            extensions: Vec::new(),
        };
        let mut value: Value = pet.into();
        set_field(&mut value, "x", Value::Double(-0.1));
        set_field(&mut value, "y", Value::Float(1.5));
        set_field(
            &mut value,
            "z",
            Value::Map(BTreeMap::from([("k".into(), Value::Long(-3))])),
        );
        set_field(&mut value, "b", Value::Bytes(vec![1, 2]));
        let raw = encode_taken(types::PET, &value).unwrap();
        assert_eq!(decode_taken(&raw), Some((types::PET.to_string(), value)));
        assert_eq!(decode_taken(&raw[..raw.len() - 1]), None);
        assert_eq!(decode_taken(&[]), None);
        // Arrays in arrays, deeper than anything is read.
        let mut deep = vec![4, b'a', b'.', b'b', b'c'];
        for _ in 0..600 {
            deep.push(10);
            deep.extend(1u64.to_le_bytes());
        }
        deep.push(0);
        assert_eq!(decode_taken(&deep), None);
    }

    #[test]
    fn units_convert_to_the_base() {
        assert_eq!(to_base("kg", 3.2), Some((Dimension::Weight, 3200.0)));
        assert_eq!(
            received_unit_dimension("[degF]"),
            Some(Dimension::Temperature)
        );
        assert_eq!(received_unit_dimension("furlong"), None);
        assert_eq!(amount_text(3200.0), "3200");
        assert_eq!(amount_text(37.5), "37.5");
    }

    #[test]
    fn rrules_become_chore_schedules_where_a_chore_can_follow_them() {
        let repeat = |r: &str| schedule_of_rrule(r).map(|s| s.repeat);
        assert_eq!(repeat("FREQ=DAILY"), Some(ChoreRepeat::Daily));
        assert_eq!(
            schedule_of_rrule("FREQ=DAILY;INTERVAL=3").map(|s| s.every),
            Some(3)
        );
        assert_eq!(
            schedule_of_rrule("FREQ=WEEKLY;BYDAY=MO,FR").map(|s| s.weekdays),
            Some(vec![1, 5])
        );
        assert!(schedule_of_rrule("FREQ=MONTHLY;INTERVAL=6").is_some());
        assert!(schedule_of_rrule("FREQ=YEARLY").is_some());
        assert!(schedule_of_rrule("FREQ=DAILY;COUNT=3").is_none());
        assert!(schedule_of_rrule("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO").is_none());
        assert!(schedule_of_rrule("FREQ=WEEKLY;BYDAY=XX").is_none());
        assert!(schedule_of_rrule("FREQ=HOURLY").is_none());
        assert!(schedule_of_rrule("nonsense").is_none());
        assert!(schedule_of_rrule("FREQ=YEARLY;INTERVAL=4000000000").is_none());
        assert!(schedule_of_rrule("FREQ=DAILY;INTERVAL=0").is_none());
    }

    fn record(fields: Vec<(&str, Value)>) -> Value {
        Value::Record(
            fields
                .into_iter()
                .map(|(k, v)| (k.to_string(), v))
                .collect(),
        )
    }

    fn date_time(year: i32, month: i32) -> Value {
        record(vec![
            ("year", Value::Int(year)),
            ("month", Value::Int(month)),
            ("day", Value::Int(1)),
            ("hour", Value::Int(0)),
            ("minute", Value::Int(0)),
            ("second", Value::Int(0)),
            ("millisecond", Value::Int(0)),
            ("zone", Value::Null),
            ("offset_seconds", Value::Null),
            ("instant_ms", Value::Null),
        ])
    }

    #[test]
    fn hostile_values_are_taken_or_skipped_never_a_panic() {
        let mut p = pair();
        let mut share = p.share(ShareKinds::default());
        let file = p.file(&share);
        let (mut plan, _) = p.receive(&file);
        let cat = p.only_cat();
        let sender = plan.records[0].change.sender.clone();
        let weight = |v: f64, at: Value| {
            record(vec![
                ("quantity", Value::String("Weight".into())),
                ("value", Value::Double(v)),
                ("unit", Value::String("kg".into())),
                ("measured_at", at),
            ])
        };
        let task = |due: Value, repeat: &str| {
            record(vec![
                ("title", Value::String("Drops".into())),
                ("due", due),
                ("repeat", Value::String(repeat.into())),
            ])
        };
        let appointment = |start: Value, millis: i64| {
            record(vec![
                ("title", Value::String("Visit".into())),
                ("start", start),
                (
                    "reminders",
                    Value::Array(vec![record(vec![
                        ("days", Value::Int(0)),
                        ("millis", Value::Long(millis)),
                    ])]),
                ),
            ])
        };
        let photo = |media_type: &str| {
            record(vec![
                ("media_type", Value::String(media_type.into())),
                ("content", Value::Bytes(b"no picture".to_vec())),
            ])
        };
        let cases = vec![
            (types::MEASUREMENT, weight(f64::NAN, date_time(2026, 1))),
            (
                types::MEASUREMENT,
                weight(f64::INFINITY, date_time(2026, 1)),
            ),
            (types::MEASUREMENT, weight(1e300, date_time(2026, 1))),
            (types::MEASUREMENT, weight(3.2, date_time(0, 1))),
            (types::MEASUREMENT, weight(3.2, date_time(-5, 1))),
            (types::MEASUREMENT, weight(3.2, date_time(99999, 1))),
            (types::MEASUREMENT, weight(3.2, date_time(2026, 13))),
            (types::MEASUREMENT, Value::Null),
            (
                types::TASK,
                task(date_time(1, 1), "FREQ=DAILY;INTERVAL=999"),
            ),
            (
                types::TASK,
                task(date_time(-100, 1), "FREQ=YEARLY;INTERVAL=1000"),
            ),
            (types::TASK, task(date_time(99999, 1), "garbage")),
            (types::TASK, task(Value::Null, "FREQ=MONTHLY;INTERVAL=1000")),
            (types::TASK, Value::String("no task".into())),
            (types::APPOINTMENT, appointment(date_time(0, 1), i64::MIN)),
            (types::APPOINTMENT, appointment(date_time(262_000, 1), 0)),
            (types::APPOINTMENT, record(vec![])),
            (
                types::PET,
                record(vec![
                    ("name", Value::String("X".into())),
                    (
                        "birthday",
                        record(vec![
                            ("year", Value::Int(i32::MAX)),
                            ("month", Value::Int(-1)),
                            ("day", Value::Int(-1)),
                        ]),
                    ),
                    ("sex", Value::Int(3)),
                ]),
            ),
            (types::PET, record(vec![])),
            (types::DOCUMENT, photo("image/jpeg")),
            (types::DOCUMENT, photo("image/png")),
            ("org.example.Other", record(vec![])),
        ];
        let mut field_choice = BTreeMap::new();
        let mut changes = Vec::new();
        for (i, (type_name, value)) in cases.into_iter().enumerate() {
            let id = format!("00000000-0000-4000-8000-{i:012}");
            plan.assign_choice.insert(id.clone(), Some(cat.clone()));
            field_choice.insert(id.clone(), Some("fielddef:weight".to_string()));
            changes.push(RecordChange {
                sender: sender.clone(),
                id,
                type_name: Some(type_name.into()),
                value: Some(value),
                outcome: Outcome::Applied,
                kind: axt_protocol::RecordChangeKind::Changed,
            });
        }
        let author = plan.author();
        for ch in &changes {
            p.keeper
                .writing_as(&author, |c| {
                    keep_taken(c, ch)?;
                    take(c, &plan, &mut field_choice, ch)
                })
                .unwrap();
        }
        // What was taken reads, sends and plans again.
        let cats = vec![cat.clone()];
        crate::axt_shares::share_records(
            &p.keeper,
            &cats,
            ShareKinds {
                appointments: true,
                measurements: true,
                tasks: true,
                photos: true,
                fields: true,
            },
            true,
            today(),
        )
        .unwrap();
        p.keeper.open_appointments().unwrap();
        for ch in &changes {
            current_value(&p.keeper, &ch.sender, &ch.id).unwrap();
        }
        // And everything withdrawn goes without a panic.
        for ch in &changes {
            let gone = RecordChange {
                value: None,
                outcome: Outcome::Withdrawn,
                ..ch.clone()
            };
            p.keeper
                .writing_as(&author, |c| {
                    keep_taken(c, &gone)?;
                    take(c, &plan, &mut field_choice, &gone)
                })
                .unwrap();
        }
        share.cats.clear();
        let none = p.file(&share);
        p.receive(&none);
    }
}
