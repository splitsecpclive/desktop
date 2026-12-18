//! The settings file, the log file and the single running instance.

use std::fs::{self, File};
use std::io::{self, Write};
use std::path::PathBuf;
use std::sync::mpsc::{self, Receiver};

use notify::{Event, RecommendedWatcher, RecursiveMode, Watcher};

const DEFAULT_SERVER: &str = "splitsecpc.live:31120";

const TEMPLATE: &str = "# splitsecpclive: changes apply when the file is saved.
# server = splitsecpc.live:31120
#
# Other servers: take the # off the front of one line and leave the rest.
# The port is optional (31120 when left out).
#
# Back on Air:
# server = vps4954.rackhostvps.com:31120
#
# Revised:
# server = live.splitsecond.dev:31120
";

/// The domain the server had before; it was replaced by `DEFAULT_SERVER`'s.
const OLD_DOMAIN: &str = "splitsecpclive.went.tf";

const FILE_NAME: &str = "settings";

pub fn directory() -> io::Result<PathBuf> {
    let base = if cfg!(windows) {
        std::env::var_os("APPDATA").map(PathBuf::from)
    } else {
        std::env::var_os("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
            .or_else(|| std::env::var_os("HOME").map(|home| PathBuf::from(home).join(".config")))
    };
    let path = base
        .ok_or_else(|| io::Error::other("no home folder"))?
        .join("splitsecpclive");
    fs::create_dir_all(&path)?;
    Ok(path)
}

pub fn path() -> io::Result<PathBuf> {
    Ok(directory()?.join(FILE_NAME))
}

/// Sends `()` whenever the settings file may have changed. The folder is
/// watched, not the file: editors often save by replacing it. The watcher
/// lives as long as the returned value.
pub fn watch() -> io::Result<(RecommendedWatcher, Receiver<()>)> {
    let (changed, changes) = mpsc::channel();
    let mut watcher = notify::recommended_watcher(move |event: notify::Result<Event>| {
        let ours = match event {
            // The log, pid and lock files live in the same folder.
            Ok(event) => event
                .paths
                .iter()
                .any(|path| path.file_name() == Some(FILE_NAME.as_ref())),
            // Missed events: look again to be safe.
            Err(_) => true,
        };
        if ours {
            let _ = changed.send(());
        }
    })
    .map_err(io::Error::other)?;
    watcher
        .watch(&directory()?, RecursiveMode::NonRecursive)
        .map_err(io::Error::other)?;
    Ok((watcher, changes))
}

pub fn log_path() -> io::Result<PathBuf> {
    Ok(directory()?.join("app.log"))
}

pub fn is_first_run() -> bool {
    path().is_ok_and(|path| !path.exists())
}

/// The `server = host:port` line, the port being optional.
fn parse(text: &str) -> Option<String> {
    let value = text.lines().find_map(|line| {
        let (key, value) = line.trim().split_once('=')?;
        (key.trim() == "server").then(|| value.trim())
    })?;
    match value {
        "" => None,
        _ if value.contains(':') => Some(value.into()),
        _ => Some(format!("{value}:31120")),
    }
}

fn moved(text: &str) -> String {
    text.replace(OLD_DOMAIN, "splitsecpc.live")
}

/// Puts the new domain in a settings file that still names the old one.
pub fn update_domain() -> io::Result<()> {
    let path = path()?;
    if !path.exists() {
        return Ok(());
    }
    let text = fs::read_to_string(&path)?;
    let updated = moved(&text);
    if updated != text {
        fs::write(&path, updated)?;
    }
    Ok(())
}

pub fn server() -> io::Result<String> {
    let path = path()?;
    if !path.exists() {
        File::create(&path)?.write_all(TEMPLATE.as_bytes())?;
    }
    Ok(parse(&fs::read_to_string(path)?).unwrap_or_else(|| DEFAULT_SERVER.into()))
}

/// Started afresh each time, so that it cannot grow for ever.
pub fn log_file() -> io::Result<File> {
    File::create(log_path()?)
}

/// `None` if the app already runs. The lock goes with the process. Its ID is
/// kept beside it: Windows does not let others read a locked file.
pub fn only_instance() -> io::Result<Option<File>> {
    let file = File::options()
        .create(true)
        .truncate(false)
        .write(true)
        .open(directory()?.join("lock"))?;
    Ok(file.try_lock().is_ok().then_some(file))
}

pub fn record_pid() -> io::Result<()> {
    fs::write(directory()?.join("pid"), std::process::id().to_string())
}

/// For desktops without a tray, where there is no menu to quit from.
pub fn stop_running() -> io::Result<()> {
    if only_instance()?.is_some() {
        return Ok(());
    }
    let pid: u32 = fs::read_to_string(directory()?.join("pid"))?
        .trim()
        .parse()
        .map_err(io::Error::other)?;
    let mut command = if cfg!(windows) {
        let mut command = std::process::Command::new("taskkill");
        command.args(["/F", "/PID"]);
        command
    } else {
        std::process::Command::new("kill")
    };
    command.arg(pid.to_string()).status().map(|_| ())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn replaces_the_old_domain() {
        assert_eq!(
            moved("server = splitsecpclive.went.tf:5\n# other\n"),
            "server = splitsecpc.live:5\n# other\n"
        );
        assert_eq!(moved(TEMPLATE), TEMPLATE);
    }

    #[test]
    fn reads_the_server_line() {
        assert_eq!(parse(TEMPLATE), None);
        // Every example in the template works once its # is taken off.
        let examples: Vec<_> = TEMPLATE
            .lines()
            .filter_map(|line| line.strip_prefix("# server = "))
            .collect();
        assert_eq!(examples.len(), 3);
        for example in examples {
            assert_eq!(
                parse(&format!("server = {example}")).as_deref(),
                Some(example)
            );
        }
        assert_eq!(
            parse("server = a.example\n").as_deref(),
            Some("a.example:31120")
        );
        assert_eq!(
            parse(" server=a.example:5 ").as_deref(),
            Some("a.example:5")
        );
        assert_eq!(parse("server =\n"), None);
    }
}
