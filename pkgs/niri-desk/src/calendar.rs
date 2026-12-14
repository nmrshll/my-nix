use crate::Message;
use chrono::{Datelike, Local, Months, NaiveDate};
use iced::{
    Element,
    Length::Fill,
    widget::{button, column, container, row, text},
};

pub struct Calendar {
    selected: NaiveDate,
}

impl Default for Calendar {
    fn default() -> Self {
        Self {
            selected: Local::now().date_naive(),
        }
    }
}

#[derive(Clone, Debug)]
pub enum Change {
    Previous,
    Next,
    Pick(NaiveDate),
}

impl Calendar {
    pub fn change(&mut self, c: Change) {
        let month = Months::new(1);
        self.selected = match c {
            Change::Previous => self.selected.checked_sub_months(month),
            Change::Next => self.selected.checked_add_months(month),
            Change::Pick(d) => Some(d),
        }
        .unwrap_or(self.selected);
    }

    pub fn view(&self) -> Element<'_, Message> {
        let first = self.selected.with_day(1).unwrap();
        let start = first.weekday().num_days_from_monday();
        let today = Local::now().date_naive();
        let mut body = column![
            row![
                text("Calendar").size(30).width(Fill),
                button("Close")
                    .style(button::secondary)
                    .on_press(Message::Dismiss)
            ],
            row![
                button("<").on_press(Message::Date(Change::Previous)),
                text(first.format("%B %Y").to_string())
                    .width(Fill)
                    .center()
                    .size(19),
                button(">").on_press(Message::Date(Change::Next))
            ]
            .align_y(iced::Center),
        ]
        .spacing(19);
        let mut labels = row![].spacing(4);
        for label in ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"] {
            labels = labels.push(text(label).size(14).width(Fill).center());
        }
        body = body.push(labels);
        for week in 0..6 {
            let mut days = row![].spacing(4);
            for cell in week * 7..week * 7 + 7 {
                if let Some(date) = (cell + 1u32)
                    .checked_sub(start)
                    .and_then(|n| first.with_day(n))
                {
                    let selected = date == self.selected;
                    days = days.push(
                        button(text(date.day().to_string()).center().width(Fill))
                            .padding(6)
                            .width(Fill)
                            .style(if selected {
                                button::primary
                            } else if date == today {
                                button::secondary
                            } else {
                                button::text
                            })
                            .on_press(Message::Date(Change::Pick(date))),
                    );
                } else {
                    days = days.push(iced::widget::Space::new().width(Fill))
                }
            }
            body = body.push(days);
        }
        container(
            body.push(text(self.selected.format("%A, %-d %B").to_string()).size(22))
                .push(button("Today").on_press(Message::Date(Change::Pick(today)))),
        )
        .padding(22)
        .width(Fill)
        .height(Fill)
        .into()
    }
}
#[test]
fn handles_leap_year_and_year_boundary() {
    let mut c = Calendar {
        selected: NaiveDate::from_ymd_opt(2023, 12, 31).unwrap(),
    };
    c.change(Change::Next);
    c.change(Change::Next);
    assert_eq!(c.selected.to_string(), "2024-02-29");
    c.change(Change::Previous);
    assert_eq!(c.selected.to_string(), "2024-01-29");
}
