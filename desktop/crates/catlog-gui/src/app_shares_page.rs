//! Shares with apps and the preview of a received AXT file on the desk
//! (cat-1043), the same model, wording and choices as the phone's.

use std::net::IpAddr;
use std::time::Duration;

use catlog_core::Catalog;
use catlog_core::axt_protocol::Value;
use catlog_core::axt_receive::{
    NEW_FIELD_CHOICE, ReceivePlan, ReceivedRecord, received_unit_dimension,
};
use catlog_core::axt_set::{JoinStep, PhoneJoin};
use catlog_core::axt_shares::AppShare;
use catlog_core::fields::{FieldScope, FieldType};
use egui::{RichText, Ui};

use crate::codes;
use crate::l10n::L10n;
use crate::labels::field_def_name;
use crate::theme::PALETTE;

/// What the keeper asked for on the Shares page this frame.
#[derive(Debug, Clone, PartialEq)]
pub enum SharesAction {
    None,
    /// Save the share being edited and send its file.
    Send(AppShare),
    OpenAxtFile,
}

/// A destructive step waiting for its confirmation on the page.
#[derive(Debug, Clone, PartialEq, Eq)]
enum Confirm {
    Stop(String),
    Unblock(String),
}

/// The Shares page: the apps, one share open for editing at a time.
#[derive(Debug, Default)]
pub struct SharesPage {
    editing: Option<AppShare>,
    confirm: Option<Confirm>,
    /// What the last file written said.
    pub result: Option<String>,
    /// A phone being added to the desk's AXT device set (cat-1047).
    pub pairing: Option<PhoneJoin>,
    /// The fingerprint of the phone that asks, until the keeper answers.
    asking: Option<String>,
    /// The keeper answered; the phone's end is awaited.
    answered: bool,
    /// The address to listen on instead of the LAN one; tests use the
    /// loopback.
    pub bind: Option<IpAddr>,
    /// How often the phone's steps are looked for while pairing. A delay
    /// under the harness's frame time counts as immediate there, so tests
    /// set it long and step the frames themselves.
    pub poll_every: Option<Duration>,
}

fn danger(ui: &mut Ui, text: &str) -> bool {
    ui.button(RichText::new(text).color(PALETTE.red)).clicked()
}

impl SharesPage {
    pub fn show(&mut self, ui: &mut Ui, store: &Catalog, t: &L10n) -> SharesAction {
        let mut action = SharesAction::None;
        ui.heading(t.shares_with_apps());
        ui.label(t.app_shares_explainer());
        ui.add_space(8.0);
        if ui.button(t.open_axt_file()).clicked() {
            action = SharesAction::OpenAxtFile;
        }
        if let Some(result) = &self.result {
            ui.label(result);
        }
        self.show_pairing(ui, store, t);
        ui.add_space(8.0);
        let blocked = store.blocked_apps().unwrap_or_default();
        let mut apps = store.known_apps().unwrap_or_default();
        for share in store.app_shares().unwrap_or_default() {
            apps.insert(share.receiver.clone(), share.app_name.clone());
        }
        apps.retain(|key, _| !blocked.contains_key(key));
        if apps.is_empty() {
            ui.label(RichText::new(t.no_apps_yet()).weak());
        }
        for (key, name) in &apps {
            let shared = store.app_share(key).map_or(0, |s| s.cats.len());
            ui.horizontal(|ui| {
                ui.strong(name);
                ui.label(RichText::new(t.axt_shared_count(shared as i64)).weak());
                if self.editing.as_ref().map(|s| &s.receiver) != Some(key)
                    && ui.button(t.edit_label()).clicked()
                {
                    self.editing = Some(store.app_share(key).unwrap_or_else(|| AppShare {
                        receiver: key.clone(),
                        app_name: name.clone(),
                        ..AppShare::default()
                    }));
                    self.confirm = None;
                }
            });
            if self.editing.as_ref().map(|s| &s.receiver) == Some(key)
                && let Some(a) = self.edit(ui, store, t)
            {
                action = a;
            }
        }
        if !blocked.is_empty() {
            ui.add_space(12.0);
            ui.strong(t.blocked_apps());
            for (key, name) in &blocked {
                ui.horizontal(|ui| {
                    ui.label(name);
                    if self.confirm.as_ref() == Some(&Confirm::Unblock(key.clone())) {
                        ui.label(t.unblock_app_title(name));
                        if ui.button(t.unblock_app()).clicked() {
                            let _ = store.unblock_app(key);
                            self.confirm = None;
                        }
                        if ui.button(t.cancel()).clicked() {
                            self.confirm = None;
                        }
                    } else if ui.button(t.unblock_app()).clicked() {
                        self.confirm = Some(Confirm::Unblock(key.clone()));
                    }
                });
            }
        }
        action
    }

    /// Stops listening for a phone.
    pub fn stop_pairing(&mut self) {
        self.pairing = None;
        self.asking = None;
        self.answered = false;
    }

    /// Adding a phone: the button, then the join code until a phone
    /// asks, then the keeper's question with the phone's fingerprint.
    fn show_pairing(&mut self, ui: &mut Ui, store: &Catalog, t: &L10n) {
        ui.add_space(8.0);
        let Some(pairing) = &self.pairing else {
            if ui.button(t.add_phone()).clicked() {
                let address = self
                    .bind
                    .or_else(|| catlog_core::lan::lan_address().map(IpAddr::V4));
                match address {
                    Some(address) => match PhoneJoin::start(store, address) {
                        Ok(pairing) => {
                            self.result = None;
                            self.pairing = Some(pairing);
                        }
                        Err(e) => self.result = Some(e.to_string()),
                    },
                    None => self.result = Some(t.connect_to_wifi_first().to_owned()),
                }
            }
            return;
        };
        ui.ctx()
            .request_repaint_after(self.poll_every.unwrap_or(Duration::from_millis(100)));
        match pairing.next_step() {
            Some(JoinStep::Asking(fingerprint)) => self.asking = Some(fingerprint),
            Some(JoinStep::Paired) => {
                self.result = Some(t.devices_paired().to_owned());
                self.stop_pairing();
                return;
            }
            Some(JoinStep::NotPaired(_)) => {
                self.result = Some(t.devices_not_paired().to_owned());
                self.stop_pairing();
                return;
            }
            None => {}
        }
        ui.strong(t.add_phone());
        if let Some(fingerprint) = self.asking.clone() {
            ui.label(RichText::new(t.add_phone_ask(&fingerprint)).size(18.0));
            ui.horizontal(|ui| {
                if ui.button(t.add_phone_take()).clicked() {
                    pairing.answer(true);
                    self.asking = None;
                    self.answered = true;
                }
                if ui.button(t.cancel()).clicked() {
                    pairing.answer(false);
                    self.asking = None;
                    self.answered = true;
                }
            });
            return;
        }
        if self.answered {
            ui.spinner();
            return;
        }
        ui.label(t.add_phone_scan());
        ui.label(
            RichText::new(format!(
                "{} › {} › {}",
                t.sync(),
                t.shares_with_apps(),
                t.pair_with_computer()
            ))
            .weak(),
        );
        codes::qr(ui, pairing.code(), 220.0);
        if ui.button(t.cancel()).clicked() {
            self.stop_pairing();
        }
    }

    /// The share being edited: cats, what goes along, private, and its
    /// buttons. An action when Send was pressed.
    fn edit(&mut self, ui: &mut Ui, store: &Catalog, t: &L10n) -> Option<SharesAction> {
        let mut action = None;
        let mut close = false;
        let mut confirm = self.confirm.clone();
        let share = self.editing.as_mut()?;
        egui::Frame::group(ui.style()).show(ui, |ui| {
            ui.strong(t.cats());
            for cat in store.cats(None).unwrap_or_default() {
                let mut on = share.cats.contains(&cat.id);
                if crate::icons::check_box(ui, &mut on, &cat.name).changed() {
                    share.cats.retain(|id| id != &cat.id);
                    if on {
                        share.cats.push(cat.id.clone());
                    }
                }
            }
            ui.add_space(6.0);
            ui.strong(t.share_what_goes());
            let kinds = &mut share.kinds;
            crate::icons::check_box(ui, &mut kinds.appointments, t.share_kind_appointments());
            crate::icons::check_box(ui, &mut kinds.measurements, t.share_kind_measurements());
            crate::icons::check_box(ui, &mut kinds.tasks, t.share_kind_chores());
            crate::icons::check_box(ui, &mut kinds.photos, t.photos());
            crate::icons::check_box(ui, &mut kinds.fields, t.share_kind_fields());
            crate::icons::check_box(ui, &mut share.include_private, t.include_private());
            ui.add_space(6.0);
            ui.horizontal(|ui| {
                if ui.button(t.save()).clicked() {
                    let _ = store.save_app_share(share);
                    close = true;
                }
                if ui.button(t.send_axt_file()).clicked() {
                    let _ = store.save_app_share(share);
                    action = Some(SharesAction::Send(share.clone()));
                }
                if ui.button(t.cancel()).clicked() {
                    close = true;
                }
                if store.app_share(&share.receiver).is_some() {
                    let receiver = share.receiver.clone();
                    if confirm.as_ref() == Some(&Confirm::Stop(receiver.clone())) {
                        ui.label(t.stop_sharing_body());
                        if danger(ui, t.stop_sharing()) {
                            let _ = store.remove_app_share(&receiver);
                            confirm = None;
                            close = true;
                        }
                    } else if danger(ui, t.stop_sharing()) {
                        confirm = Some(Confirm::Stop(receiver));
                    }
                }
            });
        });
        self.confirm = confirm;
        if close {
            self.editing = None;
        }
        action
    }
}

/// What the keeper decided on the preview this frame.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PreviewAction {
    None,
    Take,
    Block,
}

/// The preview of a received AXT file: the app, a first contact, the
/// records with their suggested matches, Take and Block.
#[derive(Default)]
pub struct AxtPreview {
    pub plan: Option<ReceivePlan>,
    confirm_block: bool,
}

fn text_of<'a>(value: Option<&'a Value>, field: &str) -> &'a str {
    match value.and_then(|v| v.field(field)) {
        Some(Value::String(s)) => s,
        _ => "",
    }
}

fn number_of(value: Option<&Value>, field: &str) -> String {
    match value.and_then(|v| v.field(field)) {
        Some(Value::Double(d)) => d.to_string(),
        Some(Value::Float(f)) => f.to_string(),
        Some(Value::Int(i)) => i.to_string(),
        Some(Value::Long(l)) => l.to_string(),
        _ => String::new(),
    }
}

/// A choice of a Cat, "none" being the first entry with its own words.
fn cat_choice(ui: &mut Ui, id: &str, store: &Catalog, choice: &mut Option<String>, none: &str) {
    let cats = store.cats(None).unwrap_or_default();
    let shown = choice
        .as_ref()
        .and_then(|c| cats.iter().find(|v| &v.id == c))
        .map_or_else(|| none.to_string(), |v| v.name.clone());
    egui::ComboBox::from_id_salt(id)
        .selected_text(shown)
        .show_ui(ui, |ui| {
            ui.selectable_value(choice, None, none);
            for cat in &cats {
                ui.selectable_value(choice, Some(cat.id.clone()), &cat.name);
            }
        });
}

/// A choice of a Clowder, "none" being the first entry with its own words.
fn clowder_choice(ui: &mut Ui, id: &str, store: &Catalog, choice: &mut Option<String>, none: &str) {
    let clowders = store.clowders().unwrap_or_default();
    let shown = choice
        .as_ref()
        .and_then(|c| clowders.iter().find(|v| &v.id == c))
        .map_or_else(|| none.to_string(), |v| v.name.clone());
    egui::ComboBox::from_id_salt(id)
        .selected_text(shown)
        .show_ui(ui, |ui| {
            ui.selectable_value(choice, None, none);
            for clowder in &clowders {
                ui.selectable_value(choice, Some(clowder.id.clone()), &clowder.name);
            }
        });
}

impl AxtPreview {
    /// A preview of `plan`, nothing decided yet.
    pub fn of(plan: ReceivePlan) -> Self {
        Self {
            plan: Some(plan),
            confirm_block: false,
        }
    }

    pub fn show(&mut self, ui: &mut Ui, store: &Catalog, t: &L10n) -> PreviewAction {
        let mut action = PreviewAction::None;
        let Some(plan) = self.plan.as_mut() else {
            return action;
        };
        let app = plan.app_name();
        ui.heading(t.axt_from_app(&app));
        ui.label(RichText::new(t.axt_key_line(&plan.preview.short_fingerprint)).weak());
        let first = plan.preview.first_contact;
        if first {
            ui.label(t.axt_first_contact());
        }
        ui.add_space(8.0);
        let records: Vec<ReceivedRecord> = plan.records.clone();
        let removed = records.iter().filter(|r| r.withdrawn()).count();
        let defs = store.field_defs(Some(FieldScope::Cat)).unwrap_or_default();
        for r in records.iter().filter(|r| !r.withdrawn()) {
            let value = r.value();
            let id = r.id().to_string();
            ui.horizontal(|ui| match r.type_name() {
                Some(catlog_core::axt::types::PET) => {
                    ui.strong(text_of(value, "name"));
                    if let Some(choice) = plan.pet_choice.get_mut(&id) {
                        cat_choice(ui, &format!("pet:{id}"), store, choice, t.new_cat());
                    }
                }
                Some(catlog_core::axt::types::PLACE) => {
                    ui.label(format!(
                        "{} · {}",
                        t.clowder_label(),
                        text_of(value, "name")
                    ));
                    if let Some(choice) = plan.place_choice.get_mut(&id) {
                        clowder_choice(ui, &format!("place:{id}"), store, choice, t.new_clowder());
                    }
                }
                Some(catlog_core::axt::types::PERSON) => {
                    ui.label(text_of(value, "display_name"));
                }
                Some(catlog_core::axt::types::MEASUREMENT) => {
                    let unit = text_of(value, "unit");
                    ui.label(format!(
                        "{}: {} {}",
                        text_of(value, "quantity"),
                        number_of(value, "value"),
                        unit
                    ));
                    match received_unit_dimension(unit) {
                        None => {
                            ui.label(RichText::new(t.axt_unit_unknown(unit)).weak());
                        }
                        Some(d) => {
                            if let Some(choice) = plan.field_choice.get_mut(&id) {
                                let quantity = text_of(value, "quantity").to_string();
                                let name_of = |c: &Option<String>| match c.as_deref() {
                                    None => t.axt_leave_out().to_string(),
                                    Some(NEW_FIELD_CHOICE) => t.axt_new_field(&quantity),
                                    Some(c) => defs
                                        .iter()
                                        .find(|f| f.id == c)
                                        .map_or_else(String::new, |f| field_def_name(t, f)),
                                };
                                let shown = name_of(choice);
                                egui::ComboBox::from_id_salt(format!("field:{id}"))
                                    .selected_text(shown)
                                    .show_ui(ui, |ui| {
                                        for def in defs.iter().filter(|f| {
                                            f.field_type == FieldType::UnitValue
                                                && f.unit_dimension() == d
                                        }) {
                                            ui.selectable_value(
                                                choice,
                                                Some(def.id.clone()),
                                                field_def_name(t, def),
                                            );
                                        }
                                        ui.selectable_value(
                                            choice,
                                            Some(NEW_FIELD_CHOICE.to_string()),
                                            t.axt_new_field(&quantity),
                                        );
                                        ui.selectable_value(choice, None, t.axt_leave_out());
                                    });
                            }
                        }
                    }
                }
                Some(catlog_core::axt::types::DOCUMENT) => {
                    ui.label(format!("{} · {}", t.photos(), text_of(value, "title")));
                }
                _ => {
                    ui.label(text_of(value, "title"));
                }
            });
            if let Some(choice) = plan.assign_choice.get_mut(&id) {
                ui.horizontal(|ui| {
                    ui.label(RichText::new(t.axt_choose_cat()).weak());
                    cat_choice(ui, &format!("cat:{id}"), store, choice, t.axt_leave_out());
                });
            }
        }
        if removed > 0 {
            ui.label(RichText::new(t.axt_removed_by_app(removed as i64)).weak());
        }
        ui.add_space(12.0);
        ui.horizontal(|ui| {
            let take = if first {
                t.axt_accept_and_take()
            } else {
                t.axt_take()
            };
            if ui.button(take).clicked() {
                action = PreviewAction::Take;
            }
            if self.confirm_block {
                ui.label(t.block_app_body());
                if danger(ui, t.block_app()) {
                    action = PreviewAction::Block;
                }
                if ui.button(t.cancel()).clicked() {
                    self.confirm_block = false;
                }
            } else if danger(ui, t.block_app()) {
                self.confirm_block = true;
            }
        });
        action
    }
}
