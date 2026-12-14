// Noctalia, built-in dark mode (pure_black_dark = false).
// https://github.com/noctalia-dev/noctalia/blob/a7117a5f49069c0f539a000b96eadbd76d655309/src/theme/builtin_palettes.cpp#L668-L688
use iced::{
    Theme, color,
    theme::{
        Palette,
        palette::{Extended, Pair},
    },
};

pub fn noctalia() -> Theme {
    Theme::custom_with_fn(
        "Noctalia",
        Palette {
            background: color!(0x15162e),
            text: color!(0xece9f4),
            primary: color!(0xf7e9a8),
            success: color!(0xa0ddc0),
            warning: color!(0xf7e9a8),
            danger: color!(0xed8296),
        },
        |p| {
            let mut colors = Extended::generate(p);
            colors.primary.base = Pair::new(p.primary, color!(0x302c1e));
            colors.primary.strong = Pair::new(p.success, color!(0x1d3029));
            colors.secondary.base = Pair::new(color!(0xb3b8ed), color!(0x252740));
            colors.background.weak = Pair::new(color!(0x20213d), p.text);
            colors.background.strong = Pair::new(color!(0x3e4166), p.text);
            colors
        },
    )
}
