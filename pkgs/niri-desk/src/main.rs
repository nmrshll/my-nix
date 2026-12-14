mod layout;
use layout::Layout;
fn main() -> std::io::Result<()> {
    let layout = Layout::read()?;
    if let Some(id) = std::env::args().nth(1) {
        return layout.focus(id.parse().map_err(std::io::Error::other)?);
    }
    for (col, windows) in &layout.columns {
        for (row, window) in windows.iter().enumerate() {
            println!("{} {} {} {:?}", col, row + 1, window.id, window.title);
        }
    }
    Ok(())
}
