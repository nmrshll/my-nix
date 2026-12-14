use crate::layout::Layout;

pub struct Selector {
    pub layout: Layout,
    pub column: usize,
    pub row: usize,
}

impl Selector {
    pub fn new(layout: Layout) -> Self {
        Self {
            layout,
            column: 0,
            row: 0,
        }
    }

    pub fn tap(&mut self, digit: usize) -> bool {
        let Some(windows) = self.layout.columns.get(&digit) else {
            return false;
        };
        self.row = if self.column == digit {
            (self.row + 1) % windows.len()
        } else {
            0
        };
        self.column = digit;
        true
    }

    pub fn selected(&self) -> u64 {
        self.layout.columns[&self.column][self.row].id
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn repeat_wrap_and_reset() {
        let mut s = Selector::new(
            Layout::parse(
                1,
                br#"[
        {"id":1,"workspace_id":1,"layout":{"pos_in_scrolling_layout":[1,1]}},
        {"id":2,"workspace_id":1,"layout":{"pos_in_scrolling_layout":[1,2]}},
        {"id":3,"workspace_id":1,"layout":{"pos_in_scrolling_layout":[1,3]}},
        {"id":4,"workspace_id":1,"layout":{"pos_in_scrolling_layout":[2,1]}},
        {"id":5,"workspace_id":1,"layout":{"pos_in_scrolling_layout":[2,2]}}
        ]"#,
            )
            .unwrap(),
        );
        for (digit, id) in [(1, 1), (1, 2), (1, 3), (1, 1), (2, 4), (2, 5), (1, 1)] {
            assert!(s.tap(digit));
            assert_eq!(s.selected(), id);
        }
        assert!(!s.tap(9));
    }
}
