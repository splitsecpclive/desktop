//! The player's side of splitsecpclive: sits in the tray and relays the game's
//! traffic from localhost to the server, so that the game needs no patch.

// No console window on Windows.
#![windows_subsystem = "windows"]

#[macro_use]
extern crate splitsecpclive_protocol;

use splitsecpclive_protocol::{logging, relay};

mod install;
mod settings;
#[cfg_attr(unix, path = "tray_unix.rs")]
#[cfg_attr(windows, path = "tray_windows.rs")]
mod tray;

use std::io;
use std::net::{ToSocketAddrs, UdpSocket};
use std::process::ExitCode;
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::Duration;

/// Where the game looks, on this machine.
const LISTEN: &str = "127.0.0.1:31120";
const RETRY: Duration = Duration::from_secs(10);
const PROBE: Duration = Duration::from_secs(30);
/// Quiet time after a settings event before the file is read.
const SETTLE: Duration = Duration::from_millis(300);

/// A copy of the game's own first packet (`prudp.rs` in the protocol crate), which any server answers.
const SYN: [u8; 15] = [0x3f, 0x31, 0x20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x62];

/// What the tray shows.
pub type Status = Arc<Mutex<String>>;

fn answers(server: &str) -> bool {
    let probe = || -> io::Result<()> {
        let remote = server
            .to_socket_addrs()?
            .next()
            .ok_or_else(|| io::Error::other("no address"))?;
        let socket = UdpSocket::bind(if remote.is_ipv4() {
            "0.0.0.0:0"
        } else {
            "[::]:0"
        })?;
        socket.set_read_timeout(Some(Duration::from_secs(3)))?;
        socket.connect(remote)?;
        socket.send(&SYN)?;
        socket.recv(&mut [0; 64]).map(|_| ())
    };
    probe().is_ok()
}

/// One server's relay and its status probe, until `end`.
struct Running {
    stop: relay::Stop,
    /// Dropped to cut the waits between probes and between relay retries short.
    wake: Vec<Sender<()>>,
    threads: Vec<JoinHandle<()>>,
}

impl Running {
    /// Stops both and waits until the relay's ports are free again.
    fn end(self) {
        self.stop.stop();
        drop(self.wake);
        for thread in self.threads {
            let _ = thread.join();
        }
    }
}

/// `true` once `wake` is dropped; otherwise after `delay`.
fn ended(wake: &Receiver<()>, delay: Duration) -> bool {
    !matches!(wake.recv_timeout(delay), Err(RecvTimeoutError::Timeout))
}

/// Keeps the relay running, waiting out a network or server that is not there.
fn serve(server: &str, status: &Status) -> Running {
    *status.lock().expect("status lock") = format!("connecting to {server}");
    let stop = relay::Stop::new();
    let (probe_wake, probe_ended) = mpsc::channel();
    let (retry_wake, retry_ended) = mpsc::channel();
    let probe = {
        let (server, status) = (server.to_owned(), Arc::clone(status));
        thread::spawn(move || loop {
            let state = if answers(&server) {
                "connected to"
            } else {
                "no answer from"
            };
            *status.lock().expect("status lock") = format!("{state} {server}");
            if ended(&probe_ended, PROBE) {
                return;
            }
        })
    };
    let relay = {
        let (server, status, stop) = (server.to_owned(), Arc::clone(status), stop.clone());
        thread::spawn(move || loop {
            match relay::run_until(LISTEN, &server, &stop) {
                Ok(()) => return,
                Err(error) => {
                    log_error!("Relay stopped: {error}");
                    // Not something that waiting mends.
                    if error.kind() == io::ErrorKind::AddrInUse {
                        *status.lock().expect("status lock") =
                            "port 31120 is taken (already running?)".into();
                        return;
                    }
                }
            }
            if ended(&retry_ended, RETRY) {
                return;
            }
        })
    };
    Running {
        stop,
        wake: vec![probe_wake, retry_wake],
        threads: vec![probe, relay],
    }
}

/// The next server the settings name, once they name another; `None` if the
/// watch has ended.
fn next_server(changes: &Receiver<()>, server: &str) -> Option<String> {
    loop {
        changes.recv().ok()?;
        // One save is often several events: take them all before reading.
        while changes.recv_timeout(SETTLE).is_ok() {}
        match settings::server() {
            Ok(next) if next != server => return Some(next),
            Ok(_) => {}
            Err(error) => log_warn!("Reading the settings failed: {error}"),
        }
    }
}

/// Relays to the server the settings name, moving to a new one whenever the
/// settings file is saved with another.
fn follow_settings(mut server: String, status: Status) {
    let watch = settings::watch()
        .inspect_err(|error| log_warn!("Settings changes need a restart: {error}"))
        .ok();
    loop {
        let running = serve(&server, &status);
        let Some(next) = watch
            .as_ref()
            .and_then(|(_watcher, changes)| next_server(changes, &server))
        else {
            // Not watching: this relay runs until the app ends.
            loop {
                thread::park();
            }
        };
        log_info!("Settings changed; server {next}");
        running.end();
        server = next;
    }
}

fn run() -> io::Result<()> {
    // Before the check for another instance: that one may be the old copy.
    let replaced = install::replace_user_copy();
    // Held for as long as the app runs, so that there is only one.
    let Some(_only) = settings::only_instance()? else {
        return Ok(());
    };
    settings::record_pid()?;
    logging::set_up(logging::Level::Info, Some(settings::log_file()?));
    if let Err(error) = replaced {
        log_warn!("Removing the earlier copy failed: {error}");
    }
    // The first start puts the app where it can be found again.
    if settings::is_first_run() {
        if let Err(error) = install::install() {
            log_error!("Installing failed: {error}");
        }
    }
    if let Err(error) = settings::update_domain() {
        log_warn!("Updating the server's domain failed: {error}");
    }
    let server = settings::server()?;
    log_info!("Starting; server {server}");
    let status: Status = Arc::new(Mutex::new(format!("connecting to {server}")));
    let following = Arc::clone(&status);
    thread::spawn(move || follow_settings(server, following));
    tray::run(status)
}

fn main() -> ExitCode {
    let result = match std::env::args().nth(1).as_deref() {
        None => run(),
        Some("--install") => install::install(),
        Some("--uninstall") => install::uninstall(),
        Some("--stop") => settings::stop_running(),
        Some(other) => Err(io::Error::other(format!("unknown option {other}"))),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            log_error!("Error: {error}");
            ExitCode::FAILURE
        }
    }
}
