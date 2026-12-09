//! A person's phone and desk as one AXT device set (cat-1047): the desk
//! listens on the local network and shows a join code, the phone scans
//! it and asks to be added, and the desk's keeper compares the phone's
//! short fingerprint before the desk takes it into its set. Other apps
//! then see one sender for both.

use std::net::{IpAddr, SocketAddr, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use axt_protocol::{AxtNode, Callbacks, Connection, ConnectionEvent, Store};

use crate::axt::open_node_on;
use crate::{Catalog, Error, Result};

/// The AXT library's state in a Catalog this store owns: a node that
/// serves a live connection runs on its own thread.
pub struct OwnedAxtStore {
    catalog: Catalog,
}

impl Store for OwnedAxtStore {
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
        // A savepoint, as for the borrowed store: it nests.
        self.catalog
            .db()
            .execute_batch("SAVEPOINT axt")
            .map_err(axt_protocol::Error::store)?;
        match body(self) {
            Ok(value) => {
                self.catalog
                    .db()
                    .execute_batch("RELEASE axt")
                    .map_err(axt_protocol::Error::store)?;
                Ok(value)
            }
            Err(e) => {
                self.catalog
                    .db()
                    .execute_batch("ROLLBACK TO axt; RELEASE axt")
                    .map_err(axt_protocol::Error::store)?;
                Err(e)
            }
        }
    }
}

/// Where adding a phone to the desk's set stands.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum JoinStep {
    /// A phone asks to be added: the keeper compares this short
    /// fingerprint with the one the phone shows, then answers.
    Asking(String),
    /// The phone is in the desk's set.
    Paired,
    /// The phone was not added: the keeper declined, or the connection
    /// failed, with what it said.
    NotPaired(String),
}

/// The desk adding one phone to its AXT device set: listens with a join
/// code on `address` until it is dropped or one phone was answered.
pub struct PhoneJoin {
    code: String,
    address: SocketAddr,
    steps: Receiver<JoinStep>,
    answers: Sender<bool>,
    stop: Arc<AtomicBool>,
}

impl std::fmt::Debug for PhoneJoin {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("PhoneJoin")
            .field("address", &self.address)
            .finish()
    }
}

/// How often the waiting thread looks whether it was stopped.
const TICK: Duration = Duration::from_millis(200);

fn not_paired(e: impl std::fmt::Display) -> JoinStep {
    JoinStep::NotPaired(e.to_string())
}

impl PhoneJoin {
    /// Starts listening for a phone of `catalog` on `address`, a single
    /// address of this machine (the join code shows it), on a free port.
    pub fn start(catalog: &Catalog, address: IpAddr) -> Result<PhoneJoin> {
        let owned = catalog.reopen()?;
        let node = open_node_on(catalog, OwnedAxtStore { catalog: owned })?;
        let node = Arc::new(Mutex::new(node));
        let listener = AxtNode::listen(&node, (address, 0), true, None)
            .map_err(|e| Error::Invalid(format!("AXT: {e}")))?;
        let code = listener
            .join_code()
            .ok_or_else(|| Error::Invalid("AXT: no join code".into()))?
            .to_owned();
        let address = listener
            .local_addr()
            .map_err(|e| Error::Invalid(format!("AXT: {e}")))?;
        let (step_tx, steps) = mpsc::channel();
        let (answers, answer_rx) = mpsc::channel();
        let stop = Arc::new(AtomicBool::new(false));
        let stopped = Arc::clone(&stop);
        thread::spawn(move || {
            let step = match listener.accept(ignore_records()) {
                Ok(connection) if !stopped.load(Ordering::Relaxed) => {
                    serve(&connection, &step_tx, &answer_rx, &stopped)
                }
                Ok(connection) => {
                    connection.close();
                    return;
                }
                Err(e) => not_paired(e),
            };
            let _ = step_tx.send(step);
        });
        Ok(PhoneJoin {
            code,
            address,
            steps,
            answers,
            stop,
        })
    }

    /// The join code to show as a QR code.
    pub fn code(&self) -> &str {
        &self.code
    }

    /// The next step, if one came since the last look.
    pub fn next_step(&self) -> Option<JoinStep> {
        self.steps.try_recv().ok()
    }

    /// The keeper's answer to [`JoinStep::Asking`]: take the phone or not.
    pub fn answer(&self, take: bool) {
        let _ = self.answers.send(take);
    }
}

impl Drop for PhoneJoin {
    /// Stops listening: a thread still waiting for a phone is woken by a
    /// connection of its own, which it closes.
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        let _ = TcpStream::connect_timeout(&self.address, TICK);
    }
}

/// A join connection takes no records: only the set's chain.
fn ignore_records() -> Callbacks<OwnedAxtStore> {
    Callbacks {
        on_record: Box::new(|_, _| Ok(())),
        current_value: Box::new(|_, _, _| Ok(None)),
    }
}

/// Follows the connection of a phone that scanned the code, asking the
/// keeper when it wants to join; the step it ended with.
fn serve(
    connection: &Connection<OwnedAxtStore>,
    steps: &Sender<JoinStep>,
    answers: &Receiver<bool>,
    stop: &AtomicBool,
) -> JoinStep {
    let mut taken = false;
    loop {
        if stop.load(Ordering::Relaxed) {
            connection.close();
            return not_paired("stopped");
        }
        let Some(event) = connection.next_event_within(TICK) else {
            if connection.is_closed() {
                return if taken {
                    JoinStep::Paired
                } else {
                    not_paired("closed")
                };
            }
            continue;
        };
        match event {
            ConnectionEvent::JoinRequest {
                short_fingerprint, ..
            } => {
                let _ = steps.send(JoinStep::Asking(short_fingerprint));
                let take = loop {
                    match answers.recv_timeout(TICK) {
                        Ok(take) => break take,
                        Err(RecvTimeoutError::Timeout) if !stop.load(Ordering::Relaxed) => {}
                        Err(_) => break false,
                    }
                };
                let answered = if take {
                    connection.accept_join()
                } else {
                    connection.reject_join()
                };
                if let Err(e) = answered {
                    return not_paired(e);
                }
                if !take {
                    return not_paired("declined");
                }
                taken = true;
            }
            ConnectionEvent::Failed { message } => return not_paired(message),
            ConnectionEvent::Closed => {
                return if taken {
                    JoinStep::Paired
                } else {
                    not_paired("closed")
                };
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use std::net::Ipv4Addr;
    use std::time::Instant;

    use axt_protocol::QrPayload;

    use super::*;

    fn catalog() -> (tempfile::TempDir, Catalog) {
        let dir = tempfile::tempdir().unwrap();
        let catalog = Catalog::open(dir.path()).unwrap();
        (dir, catalog)
    }

    fn step(join: &PhoneJoin) -> JoinStep {
        let until = Instant::now() + Duration::from_secs(20);
        loop {
            if let Some(step) = join.next_step() {
                return step;
            }
            assert!(Instant::now() < until, "no step");
            thread::sleep(Duration::from_millis(20));
        }
    }

    /// A phone that scanned `code`: its connection's events until the end.
    fn phone(catalog: &Catalog, code: &str) -> thread::JoinHandle<Vec<String>> {
        let node = open_node_on(
            catalog,
            OwnedAxtStore {
                catalog: catalog.reopen().unwrap(),
            },
        )
        .unwrap();
        let node = Arc::new(Mutex::new(node));
        let code = QrPayload::parse(code).unwrap();
        let connection = AxtNode::connect(&node, &code, ignore_records(), None).unwrap();
        thread::spawn(move || {
            let mut seen = Vec::new();
            while let Some(event) = connection.next_event_within(Duration::from_secs(20)) {
                let joined = matches!(event, ConnectionEvent::Joined);
                seen.push(format!("{event:?}"));
                if joined {
                    connection.close();
                }
                if matches!(event, ConnectionEvent::Closed) {
                    break;
                }
            }
            seen
        })
    }

    /// This machine's LAN address: AXT refuses a join on the loopback
    /// since axt-protocol 0.5.0.
    fn here() -> IpAddr {
        IpAddr::V4(crate::lan::lan_address().expect("a LAN address for the join"))
    }

    #[test]
    fn a_phone_the_keeper_takes_joins_the_desk() {
        let (_d, desk) = catalog();
        let (_p, handset) = catalog();
        let join = PhoneJoin::start(&desk, here()).unwrap();
        assert!(QrPayload::parse(join.code()).unwrap().join);
        let events = phone(&handset, join.code());
        let JoinStep::Asking(fingerprint) = step(&join) else {
            panic!("no question");
        };
        let handset_node = open_node_on(
            &handset,
            OwnedAxtStore {
                catalog: handset.reopen().unwrap(),
            },
        )
        .unwrap();
        assert_eq!(fingerprint, handset_node.short_fingerprint_of_own_key());
        join.answer(true);
        assert_eq!(step(&join), JoinStep::Paired);
        let events = events.join().unwrap();
        assert!(events.iter().any(|e| e == "Joined"), "{events:?}");
    }

    #[test]
    fn a_declined_phone_is_not_paired() {
        let (_d, desk) = catalog();
        let (_p, handset) = catalog();
        let join = PhoneJoin::start(&desk, here()).unwrap();
        let events = phone(&handset, join.code());
        assert!(matches!(step(&join), JoinStep::Asking(_)));
        join.answer(false);
        assert_eq!(step(&join), JoinStep::NotPaired("declined".into()));
        let events = events.join().unwrap();
        assert!(
            events.iter().any(|e| e.starts_with("Rejected")),
            "{events:?}"
        );
    }

    #[test]
    fn stopping_before_a_phone_came_ends_the_wait() {
        let (_d, desk) = catalog();
        let join = PhoneJoin::start(&desk, here()).unwrap();
        let address = join.address;
        drop(join);
        thread::sleep(Duration::from_millis(500));
        assert!(TcpStream::connect_timeout(&address, TICK).is_err());
    }

    #[test]
    fn a_catalog_in_memory_cannot_host() {
        let dir = tempfile::tempdir().unwrap();
        let memory = Catalog::in_memory(dir.path()).unwrap();
        assert!(PhoneJoin::start(&memory, IpAddr::V4(Ipv4Addr::LOCALHOST)).is_err());
    }
}
