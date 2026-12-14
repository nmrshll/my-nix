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

const WIDTH: i32 = 380;
const SLIDE: Duration = Duration::from_millis(210);

pub struct Drawer {
    pub id: Id,
    pub closing: bool,
    pub moving: bool,
    started: Instant,
    from: f32,
}
impl Drawer {
    pub fn open() -> (Self, Task<Message>) {
        let id = Id::unique();
        let settings = NewLayerShellSettings {
            namespace: Some("desk-tasks".into()),
            size: Some((WIDTH as u32, 0)),
            anchor: Anchor::Left | Anchor::Top | Anchor::Bottom,
            layer: Layer::Overlay,
            keyboard_interactivity: KeyboardInteractivity::None,
            exclusive_zone: Some(0),
            margin: Some((0, 0, 0, -WIDTH)),
            ..Default::default()
        };
        (
            Self {
                id,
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
            margin: (0, 0, 0, offset),
        })
    }
}

#[derive(Default)]
pub struct Tasks {
    draft: String,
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
    pub fn edit(&mut self, edit: Edit) {
        match edit {
            Edit::Draft(s) => self.draft = s,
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
            _ => {}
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
                    button("×").on_press(Message::Edit(Edit::Remove(i)))
                ]
                .spacing(10),
            );
        }
        let left = self.entries.iter().filter(|(_, done)| !*done).count();
        container(
            column![
                row![
                    text("Tasks").size(30).width(Fill),
                    button("Close").on_press(Message::Dismiss)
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
                scrollable(list)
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
