use crate::Message;
use iced::{
    Element,
    Length::Fill,
    Task,
    widget::{button, checkbox, column, container, row, scrollable, text, text_input},
    window::{self, Id},
};
use iced_layershell::reexport::{Anchor, KeyboardInteractivity, Layer, NewLayerShellSettings};
use std::time::{Duration, Instant};
use std::{fs, io, io::Write, os::unix::fs::OpenOptionsExt, path::PathBuf};

const WIDTH: i32 = 380;
const SLIDE: Duration = Duration::from_millis(210);

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Side {
    Tasks,
    Calendar,
}
impl Side {
    fn margin(self, x: i32) -> (i32, i32, i32, i32) {
        match self {
            Self::Tasks => (0, 0, 0, x),
            Self::Calendar => (0, x, 0, 0),
        }
    }
}

pub struct Drawer {
    pub side: Side,
    pub id: Id,
    pub closing: bool,
    pub moving: bool,
    started: Instant,
    from: f32,
}
impl Drawer {
    pub fn open(side: Side) -> (Self, Task<Message>) {
        let id = Id::unique();
        let settings = NewLayerShellSettings {
            namespace: Some(
                match side {
                    Side::Tasks => "desk-tasks",
                    Side::Calendar => "desk-calendar",
                }
                .into(),
            ),
            size: Some((WIDTH as u32, 0)),
            anchor: (match side {
                Side::Tasks => Anchor::Left,
                Side::Calendar => Anchor::Right,
            }) | Anchor::Top
                | Anchor::Bottom,
            layer: Layer::Overlay,
            keyboard_interactivity: KeyboardInteractivity::None,
            exclusive_zone: Some(0),
            margin: Some(side.margin(-WIDTH)),
            ..Default::default()
        };
        (
            Self {
                id,
                side,
                closing: false,
                moving: true,
                started: Instant::now(),
                from: 0.,
            },
            Task::done(Message::NewLayerShell { id, settings }),
        )
    }

    fn position(&self) -> f32 {
        let t = (self.started.elapsed().as_secs_f32() / SLIDE.as_secs_f32()).min(1.);
        let end = if self.closing { 0. } else { 1. };
        end + (self.from - end) * (1. - t).powi(3)
    }

    pub fn toggle(&mut self) {
        self.from = self.position();
        self.started = Instant::now();
        self.moving = true;
        self.closing = !self.closing;
    }

    pub fn frame(slot: &mut Option<Self>) -> Task<Message> {
        let Some(d) = slot else { return Task::none() };
        let id = d.id;
        if d.started.elapsed() >= SLIDE {
            d.moving = false;
            if d.closing {
                *slot = None;
                return window::close(id);
            }
        }
        let offset = ((d.position() - 1.) * WIDTH as f32).round() as i32;
        Task::done(Message::MarginChange {
            id,
            margin: d.side.margin(offset),
        })
    }
}

#[derive(Default)]
pub struct Tasks {
    draft: String,
    path: Option<PathBuf>,
    pub scroll: f32,
    warning: String,
    entries: Vec<(String, bool)>,
}

#[derive(Debug, Clone)]
pub enum Edit {
    Draft(String),
    Add,
    Check(usize, bool),
    Remove(usize),
}
impl Tasks {
    pub fn load(path: PathBuf) -> io::Result<Self> {
        let entries = match fs::read(&path) {
            Ok(bytes) => serde_json::from_slice(&bytes)?,
            Err(e) if e.kind() == io::ErrorKind::NotFound => Vec::new(),
            Err(e) => return Err(e),
        };
        Ok(Self {
            entries,
            path: Some(path),
            ..Default::default()
        })
    }
    pub fn open() -> Self {
        let root = std::env::var_os("XDG_DATA_HOME")
            .filter(|s| !s.is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                PathBuf::from(std::env::var_os("HOME").unwrap()).join(".local/share")
            });
        Self::load(root.join("niri-desk/tasks.json")).unwrap_or_else(|e| Self {
            warning: format!("Cannot load tasks ({e}). Changes only last this session."),
            ..Default::default()
        })
    }
    fn save(&self, path: &PathBuf) -> io::Result<()> {
        fs::create_dir_all(path.parent().unwrap())?;
        let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
        let mut f = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&tmp)?;
        let result = (|| {
            f.write_all(&serde_json::to_vec(&self.entries)?)?;
            f.sync_all()?;
            fs::rename(&tmp, path)
        })();
        if result.is_err() {
            let _ = fs::remove_file(tmp);
        }
        result
    }
    pub fn edit(&mut self, edit: Edit) {
        match edit {
            Edit::Draft(s) => {
                self.draft = s;
                return;
            }
            Edit::Add if !self.draft.trim().is_empty() => {
                self.entries.push((self.draft.trim().into(), false));
                self.draft.clear()
            }
            Edit::Check(i, b) => {
                if let Some(entry) = self.entries.get_mut(i) {
                    entry.1 = b
                }
            }
            Edit::Remove(i) if i < self.entries.len() => {
                self.entries.remove(i);
            }
            _ => return,
        }
        if let Some(path) = &self.path {
            self.warning = match self.save(path) {
                Ok(()) => String::new(),
                Err(e) => format!("Unsaved changes: {e}"),
            };
        }
    }
    pub fn view(&self) -> Element<'_, Message> {
        let mut list = column![].spacing(14);
        for (i, (label, done)) in self.entries.iter().enumerate() {
            list = list.push(
                row![
                    checkbox(*done)
                        .label(label.as_str())
                        .width(Fill)
                        .on_toggle(move |b| Message::Edit(Edit::Check(i, b))),
                    button("×")
                        .style(button::text)
                        .on_press(Message::Edit(Edit::Remove(i)))
                ]
                .spacing(10),
            );
        }
        let left = self.entries.iter().filter(|(_, done)| !*done).count();
        container(
            column![
                row![
                    text("Tasks").size(30).width(Fill),
                    button("Close")
                        .style(button::secondary)
                        .on_press(Message::Dismiss)
                ],
                text(format!("{left} remaining")),
                row![
                    text_input("New task", &self.draft)
                        .on_input(|s| Message::Edit(Edit::Draft(s)))
                        .on_submit(Message::Edit(Edit::Add))
                        .padding(9),
                    button("Add").on_press(Message::Edit(Edit::Add)).padding(9)
                ]
                .spacing(8),
                scrollable(list.padding(iced::Padding::default().right(14)))
                    .height(Fill)
                    .id("tasks")
                    .on_scroll(|v| Message::Scroll(v.absolute_offset().y)),
                text(self.warning.as_str()).size(13)
            ]
            .spacing(20),
        )
        .padding(22)
        .width(Fill)
        .height(Fill)
        .into()
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn saved_items_survive_reload_but_drafts_stay_in_memory() {
        let dir = std::env::temp_dir().join(format!("niri-desk-test-{}", std::process::id()));
        std::fs::create_dir(&dir).unwrap();
        let path = dir.join("tasks.json");
        let mut tasks = Tasks::load(path.clone()).unwrap();
        tasks.edit(Edit::Draft("test".into()));
        tasks.edit(Edit::Add);
        tasks.edit(Edit::Check(0, true));
        tasks.edit(Edit::Draft("draft".into()));
        let restored = Tasks::load(path.clone()).unwrap();
        assert_eq!(restored.entries, [("test".to_string(), true)]);
        assert!(restored.draft.is_empty());
        std::fs::write(&path, b"bad data").unwrap();
        assert!(Tasks::load(path.clone()).is_err());
        assert_eq!(std::fs::read(&path).unwrap(), b"bad data");
        std::fs::remove_file(path).unwrap();
        std::fs::remove_dir(dir).unwrap();
    }
    #[test]
    fn edit_tasks() {
        let mut t = Tasks::default();
        t.edit(Edit::Add);
        assert!(t.entries.is_empty());
        t.edit(Edit::Draft("  Plan day ".into()));
        t.edit(Edit::Add);
        t.edit(Edit::Check(0, true));
        assert_eq!(t.entries, [("Plan day".to_string(), true)]);
        t.edit(Edit::Remove(0));
        assert!(t.entries.is_empty());
    }
}
