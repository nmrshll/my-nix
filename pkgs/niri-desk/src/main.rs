mod calendar;
mod theme;
use calendar::{Calendar, Change};
use drawer::Side;
mod drawer;
use drawer::{Drawer, Edit, Tasks};
mod layout;
mod selector;

use iced::{
    Element, Subscription, Task, event,
    futures::SinkExt,
    keyboard::{self, Key, key::Named},
    widget::{column, container, scrollable, text},
    window::{self, Id},
};
use iced_layershell::{
    reexport::{Anchor, KeyboardInteractivity, Layer, NewLayerShellSettings},
    settings::{LayerShellSettings, StartMode},
    to_layer_message,
};
use layout::Layout;
use selector::Selector;
use std::{io, os::unix::net::UnixDatagram, path::PathBuf};

#[derive(Default)]
struct Desk {
    drawer: Option<Drawer>,
    tasks: Tasks,
    calendar: Calendar,
    restore_scroll: bool,
    super_down: bool,
    from_binding: bool,
    hud: Option<(Id, Selector)>,
}

#[to_layer_message(multi)]
#[derive(Clone, Debug)]
enum Message {
    Command(String),
    Frame,
    CheckRelease(Id),
    Date(Change),
    Scroll(f32),
    Dismiss,
    Edit(Edit),
    Event(iced::Event),
    Click(Id),
}

fn socket() -> PathBuf {
    PathBuf::from(std::env::var_os("XDG_RUNTIME_DIR").expect("run in a Niri session"))
        .join("niri-desk.sock")
}

fn commands() -> impl iced::futures::Stream<Item = Message> {
    iced::stream::channel(32, async |mut tx| {
        let listener = tokio::net::UnixDatagram::bind(socket()).expect("bind desktop controls");
        let mut buf = [0; 32];
        while let Ok(len) = listener.recv(&mut buf).await {
            let command = String::from_utf8_lossy(&buf[..len]).into_owned();
            if tx.send(Message::Command(command)).await.is_err() {
                break;
            }
        }
    })
}

impl Desk {
    fn subscription(&self) -> Subscription<Message> {
        Subscription::batch([
            Subscription::run(commands),
            if self.drawer.as_ref().is_some_and(|d| d.moving) {
                iced::time::every(std::time::Duration::from_millis(16)).map(|_| Message::Frame)
            } else {
                Subscription::none()
            },
            event::listen_with(|event, _, id| match event {
                iced::Event::Mouse(iced::mouse::Event::ButtonPressed(_)) => {
                    Some(Message::Click(id))
                }
                iced::Event::Keyboard(_) => Some(Message::Event(event)),
                _ => None,
            }),
        ])
    }
    fn finish(&mut self, commit: bool) -> Task<Message> {
        let Some((id, s)) = self.hud.take() else {
            return Task::none();
        };
        if commit && let Err(e) = s.layout.focus(s.selected()) {
            eprintln!("focus: {e}")
        }
        window::close(id)
    }
    fn update(&mut self, msg: Message) -> Task<Message> {
        use keyboard::Event::*;
        match msg {
            Message::Click(id)
                if self
                    .drawer
                    .as_ref()
                    .is_some_and(|d| d.id == id && d.side == Side::Tasks) =>
            {
                return Task::done(Message::KeyboardInteractivityChange {
                    id,
                    keyboard_interactivity: KeyboardInteractivity::Exclusive,
                });
            }
            Message::Scroll(y) => {
                // The new scrollable reports zero on its first layout.
                if std::mem::take(&mut self.restore_scroll) && self.tasks.scroll > 0. {
                    use iced::widget::operation::{AbsoluteOffset, scroll_to};
                    return scroll_to(
                        "tasks",
                        AbsoluteOffset {
                            x: 0.,
                            y: self.tasks.scroll,
                        },
                    );
                }
                self.tasks.scroll = y;
            }
            Message::Frame => return Drawer::frame(&mut self.drawer),
            Message::Dismiss => {
                if let Some(d) = &mut self.drawer
                    && !d.closing
                {
                    d.toggle()
                }
            }
            Message::Date(c) => self.calendar.change(c),
            Message::Edit(e) => self.tasks.edit(e),
            Message::CheckRelease(id)
                if !self.super_down
                    && self.hud.as_ref().is_some_and(|(active, _)| *active == id) =>
            {
                return self.finish(true);
            }
            Message::Command(cmd) => match cmd.strip_prefix("key-").unwrap_or(&cmd) {
                "tasks" | "calendar" | "swipe-left" | "swipe-right" => {
                    let side = match cmd.as_str() {
                        "tasks" | "swipe-right" => Side::Tasks,
                        _ => Side::Calendar,
                    };
                    if let Some(d) = &mut self.drawer {
                        if cmd.starts_with("swipe-") {
                            // A reverse swipe dismisses the current drawer first.
                            if (d.side == side) == d.closing {
                                d.toggle()
                            }
                            return Task::none();
                        }
                        if d.side == side {
                            d.toggle();
                            return Task::none();
                        }
                    }
                    let (drawer, task) = Drawer::open(side);
                    self.restore_scroll = side == Side::Tasks;
                    return match self.drawer.replace(drawer) {
                        Some(old) => Task::batch([window::close(old.id), task]),
                        None => task,
                    };
                }
                "confirm" => return self.finish(true),
                "cancel" => return self.finish(false),
                "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" => {
                    let digit = cmd.strip_prefix("key-").unwrap_or(&cmd).parse().unwrap();
                    if let Some((_, selector)) = &mut self.hud {
                        if !selector.tap(digit) {
                            return self.finish(false);
                        }
                    } else {
                        let Ok(layout) = Layout::read() else {
                            return Task::none();
                        };
                        let mut s = Selector::new(layout);
                        if !s.tap(digit) {
                            return Task::none();
                        }
                        let id = Id::unique();
                        self.super_down = false;
                        self.from_binding = cmd.starts_with("key-");
                        self.hud = Some((id, s));
                        return Task::done(Message::NewLayerShell {
                            id,
                            settings: NewLayerShellSettings {
                                namespace: Some("niri-selector".into()),
                                layer: Layer::Overlay,
                                size: Some((440, 300)),
                                anchor: Anchor::empty(),
                                exclusive_zone: Some(0),
                                keyboard_interactivity: KeyboardInteractivity::Exclusive,
                                ..Default::default()
                            },
                        });
                    }
                }
                _ => {}
            },
            Message::Event(iced::Event::Keyboard(key)) => match key {
                KeyPressed {
                    key: Key::Named(Named::Escape),
                    ..
                } => {
                    return if self.hud.is_some() {
                        self.finish(false)
                    } else {
                        Task::done(Message::Dismiss)
                    };
                }
                KeyPressed {
                    key: Key::Named(Named::Enter),
                    ..
                } => return self.finish(true),
                // Entering a new layer can report an initial empty modifier set.
                ModifiersChanged(mods) => {
                    if self.super_down && !mods.logo() {
                        return self.finish(true);
                    }
                    self.super_down = mods.logo();
                    // A quick chord may have ended before the HUD got focus.
                    // Allow the initial Wayland modifier events to settle. Stale
                    // timers must never confirm a subsequent selection.
                    if self.from_binding
                        && !mods.logo()
                        && let Some((id, _)) = &self.hud
                    {
                        let id = *id;
                        return Task::perform(
                            async {
                                tokio::time::sleep(std::time::Duration::from_millis(180)).await
                            },
                            move |_| Message::CheckRelease(id),
                        );
                    }
                }
                KeyReleased {
                    key: Key::Named(Named::Super),
                    ..
                } => return self.finish(true),
                _ => {}
            },
            _ => {}
        }
        Task::none()
    }
    fn view(&self, id: Id) -> Element<'_, Message> {
        if self.drawer.as_ref().is_some_and(|d| d.id == id) {
            return match self.drawer.as_ref().unwrap().side {
                Side::Tasks => self.tasks.view(),
                Side::Calendar => self.calendar.view(),
            };
        }
        let Some((hid, s)) = &self.hud else {
            return text("").into();
        };
        if *hid != id {
            return text("").into();
        }
        let windows = &s.layout.columns[&s.column];
        let mut rows = column![
            text(format!(
                "Column {}    ·    {} of {}",
                s.column,
                s.row + 1,
                windows.len()
            ))
            .size(18)
        ]
        .spacing(10);
        // Keep the selection visible even for very tall stacks.
        let start = s.row.saturating_sub(2).min(windows.len().saturating_sub(5));
        for (index, w) in windows.iter().enumerate().skip(start).take(5) {
            let title = w.title.as_deref().unwrap_or("Untitled");
            let label = text(format!("{}     {}", index + 1, title))
                .wrapping(iced::widget::text::Wrapping::None);
            let item = container(label).clip(true).width(iced::Fill).padding(9);
            rows = rows.push(if index == s.row {
                item.style(|t: &iced::Theme| {
                    let pair = t.extended_palette().primary.base;
                    container::Style::default()
                        .background(pair.color)
                        .color(pair.text)
                        .border(iced::border::rounded(6))
                })
            } else {
                item
            });
        }
        container(scrollable(rows)).padding(24).into()
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let cmd = std::env::args().nth(1).unwrap_or_default();
    if let Some(digit) = cmd.strip_prefix("key-")
        && matches!(digit.as_bytes(), [b'1'..=b'9'])
    {
        UnixDatagram::unbound()?.send_to(cmd.as_bytes(), socket())?;
        return Ok(());
    }
    match cmd.as_str() {
        "inspect" => {
            for (col, windows) in Layout::read()?.columns {
                for (row, w) in windows.iter().enumerate() {
                    println!("{} {} {} {:?}", col, row + 1, w.id, w.title)
                }
            }
        }
        "serve" => {
            let path = socket();
            if UnixDatagram::unbound()?.connect(&path).is_ok() {
                return Err("already running".into());
            }
            if let Err(e) = std::fs::remove_file(&path)
                && e.kind() != io::ErrorKind::NotFound
            {
                return Err(e.into());
            }
            iced_layershell::daemon(
                || Desk {
                    tasks: Tasks::open(),
                    ..Default::default()
                },
                || "niri-desk".into(),
                Desk::update,
                Desk::view,
            )
            .theme(|_: &Desk, _:Id| Some(theme::noctalia()))
            .subscription(Desk::subscription)
            .settings(iced_layershell::Settings {
                layer_settings: LayerShellSettings {
                    start_mode: StartMode::Background,
                    ..Default::default()
                },
                ..Default::default()
            })
            .run()?;
        }
        "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" | "tasks" | "calendar" | "swipe-left" | "swipe-right" | "confirm" | "cancel" => {
            UnixDatagram::unbound()?.send_to(cmd.as_bytes(), socket())?;
        }
        _ => return Err("usage: niri-desk serve|inspect|tasks|calendar|swipe-left|swipe-right|1..9|confirm|cancel".into()),
    }
    Ok(())
}
