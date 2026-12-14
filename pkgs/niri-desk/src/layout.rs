use serde::Deserialize;
use std::{collections::BTreeMap, io, process::Command};

#[derive(Deserialize)]
struct Workspace {
    id: u64,
    is_focused: bool,
}
#[derive(Deserialize)]
struct Position {
    pos_in_scrolling_layout: Option<(usize, usize)>,
}
#[derive(Deserialize)]
pub struct Window {
    pub id: u64,
    pub title: Option<String>,
    workspace_id: Option<u64>,
    layout: Position,
}
pub struct Layout {
    workspace: u64,
    pub columns: BTreeMap<usize, Vec<Window>>,
}

fn msg(args: &[&str]) -> io::Result<Vec<u8>> {
    let out = Command::new("niri").arg("msg").args(args).output()?;
    if !out.status.success() {
        return Err(io::Error::other(
            String::from_utf8_lossy(&out.stderr).into_owned(),
        ));
    }
    Ok(out.stdout)
}

impl Layout {
    pub fn read() -> io::Result<Self> {
        let workspaces: Vec<Workspace> = serde_json::from_slice(&msg(&["-j", "workspaces"])?)?;
        let id = workspaces
            .into_iter()
            .find(|w| w.is_focused)
            .ok_or_else(|| io::Error::other("no focused workspace"))?
            .id;
        Self::parse(id, &msg(&["-j", "windows"])?)
    }

    pub(crate) fn parse(workspace: u64, data: &[u8]) -> io::Result<Self> {
        let mut columns = BTreeMap::<usize, Vec<Window>>::new();
        for window in serde_json::from_slice::<Vec<Window>>(data)? {
            if let Some((col, _)) = window.layout.pos_in_scrolling_layout
                && window.workspace_id == Some(workspace)
            {
                columns.entry(col).or_default().push(window);
            }
        }
        for windows in columns.values_mut() {
            windows.sort_by_key(|w| w.layout.pos_in_scrolling_layout);
        }
        Ok(Self { workspace, columns })
    }

    pub fn still_present(&self, current: &Self, id: u64) -> bool {
        self.workspace == current.workspace
            && current.columns.values().flatten().any(|w| w.id == id)
    }

    pub fn focus(&self, id: u64) -> io::Result<()> {
        if self.still_present(&Self::read()?, id) {
            msg(&["action", "focus-window", "--id", &id.to_string()])?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const WINDOWS:&[u8] = br#"[
    {"id":7,"workspace_id":1,"layout":{"pos_in_scrolling_layout":[1,2]}},
    {"id":8,"workspace_id":1,"layout":{"pos_in_scrolling_layout":null}},
    {"id":9,"workspace_id":2,"layout":{"pos_in_scrolling_layout":[1,1]}},
    {"id":4,"workspace_id":1,"layout":{"pos_in_scrolling_layout":[2,1],"tile_pos_in_workspace_view":null}},
    {"id":2,"workspace_id":1,"layout":{"pos_in_scrolling_layout":[1,1]}}
    ]"#;
    #[test]
    fn logical_order_includes_offscreen_tiles_only_on_current_workspace() {
        let l = Layout::parse(1, WINDOWS).unwrap();
        assert_eq!(
            l.columns
                .values()
                .flatten()
                .map(|w| w.id)
                .collect::<Vec<_>>(),
            [2, 7, 4]
        );
    }
    #[test]
    fn reject_focus_after_close_or_workspace_change() {
        let l = Layout::parse(1, WINDOWS).unwrap();
        assert!(l.still_present(&l, 4));
        assert!(!l.still_present(&Layout::parse(1, b"[]").unwrap(), 4));
        assert!(!l.still_present(&Layout::parse(2, WINDOWS).unwrap(), 9));
    }
}
