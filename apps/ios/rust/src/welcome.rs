//! Welcome screen in logical points. Metal supplies the two bundled image textures.
use super::*;

fn font(name: &'static str, size: f32) -> FontId {
    FontId::new(size, FontFamily::Name(name.into()))
}

pub(super) fn fonts(defs: &mut egui::FontDefinitions) {
    for (name, bytes) in [
        (
            "headline",
            include_bytes!("../assets/OpenSans-ExtraBold.ttf").as_slice(),
        ),
        (
            "medium",
            include_bytes!("../assets/OpenSans-SemiBold.ttf").as_slice(),
        ),
    ] {
        defs.font_data
            .insert(name.into(), egui::FontData::from_static(bytes));
        defs.families
            .insert(FontFamily::Name(name.into()), vec![name.into()]);
    }
}

struct Layout {
    art: Rect,
    controls: Rect,
    wide: bool,
}
impl Layout {
    fn new(w: f32, h: f32) -> Self {
        let wide = w >= 640. && w > h;
        let inset = if wide { w * 0.46 } else { 0. };
        let width = (w - inset - 40.).clamp(1., 440.);
        let centre = (w + inset) / 2.;
        let bottom = if wide {
            (h / 2. + 161.).min(h)
        } else {
            h.min(918.)
        };
        let controls = Rect::from_center_size(pos2(centre, bottom - 110.), vec2(width, 204.));
        let art_height = if wide {
            h
        } else {
            (controls.top() - 144.).clamp(1., w * 0.92)
        };
        let art = if wide {
            Rect::from_center_size(
                pos2(inset * 0.5, h * 0.5),
                vec2(inset, art_height.min(inset)),
            )
        } else {
            Rect::from_center_size(
                pos2(w / 2., art_height / 2. + 16.),
                vec2(w.min(840.), art_height),
            )
        };
        Self {
            art,
            controls,
            wide,
        }
    }
    fn button(&self, i: usize) -> Rect {
        Rect::from_min_size(
            self.controls.min + vec2(0., i as f32 * 61.),
            vec2(self.controls.width(), 51.),
        )
    }
}

fn artwork(p: &egui::Painter, r: Rect) {
    let aspect = r.width() / r.height() / 1.5;
    let crop = vec2(aspect.min(1.), (1. / aspect).min(1.));
    let mut mesh = egui::Mesh::with_texture(egui::TextureId::User(1));
    for (row, (v, alpha)) in [(0., 0), (0.16, 255), (0.75, 255), (1., 0)]
        .into_iter()
        .enumerate()
    {
        for u in [0., 1.] {
            mesh.vertices.push(egui::epaint::Vertex {
                pos: r.min + vec2(u, v) * r.size(),
                uv: pos2(0.5, 0.5) + vec2(u - 0.5, v - 0.5) * crop,
                color: Color32::from_white_alpha(alpha),
                ..Default::default()
            });
        }
        if row > 0 {
            let i = 2 * row as u32;
            mesh.add_triangle(i - 2, i - 1, i);
            mesh.add_triangle(i, i - 1, i + 1);
        }
    }
    p.add(mesh);
}

pub(super) fn entry(ui: &mut egui::Ui, w: f32, h: f32, action: &mut String) {
    let layout = Layout::new(w, h);
    let p = ui.painter().clone();
    let white = Color32::WHITE;
    let muted = Color32::from_rgb(185, 187, 198);
    artwork(&p, layout.art);
    let brand = layout.art.center_top() + vec2(0., if layout.wide { 22. } else { 5. });
    p.image(
        egui::TextureId::User(2),
        Rect::from_center_size(brand - vec2(59., 0.), vec2(31., 31.)),
        Rect::from_min_max(pos2(0., 0.), pos2(1., 1.)),
        white,
    );
    p.text(
        brand + vec2(20., 0.),
        Align2::CENTER_CENTER,
        "HompCord",
        font("headline", 21.),
        white,
    );

    let cx = layout.controls.center().x;
    let top = layout.controls.top();
    let title_y = if layout.wide {
        top - 82.
    } else {
        (top + layout.art.bottom()) * 0.5 - 30.
    };
    p.text(
        pos2(cx, title_y),
        Align2::CENTER_CENTER,
        "Вітаємо в HompCord!",
        font("headline", (layout.controls.width() / 11.8).min(31.)),
        white,
    );
    for (i, line) in [
        "Твої сервери, друзі й чати Discord",
        "у власному оформленні.",
    ]
    .iter()
    .enumerate()
    {
        p.text(
            pos2(cx, title_y + 36. + i as f32 * 21.),
            Align2::CENTER_CENTER,
            line,
            font("medium", (layout.controls.width() / 18.).min(16.)),
            muted,
        );
    }
    for (i, (title, id, fill)) in [
        ("Увійти в HompCord", "login", rgb(0, 0x5865f2)),
        ("Вебрежим Discord", "web", rgb(0, 0x303137)),
        ("Спробувати демо", "demo", Color32::TRANSPARENT),
    ]
    .into_iter()
    .enumerate()
    {
        let rect = layout.button(i);
        let response = ui.interact(rect, ui.id().with(id), Sense::click());
        p.rect_filled(
            rect,
            rect.height() / 2.,
            if response.is_pointer_button_down_on() {
                rgb(0, 0x494d9b)
            } else {
                fill
            },
        );
        p.text(
            rect.center(),
            Align2::CENTER_CENTER,
            title,
            font("medium", 17.),
            if i == 2 { rgb(0, 0xb2baff) } else { white },
        );
        if response.clicked() {
            *action = id.into();
        }
    }
    p.text(
        pos2(cx, top + 186.),
        Align2::CENTER_CENTER,
        "HompCord — неофіційний клієнт Discord",
        font("medium", 12.),
        rgb(0, 0x989aa5),
    );
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn entry_actions_across_sizes() {
        for (w, h) in [(320., 500.), (390., 768.), (760., 354.), (1024., 768.)] {
            let mut ui = Mobile::default();
            let layout = Layout::new(w, h);
            ui.frame(w, h, 3., 0.);
            for (i, expected) in ["login", "web", "demo"].into_iter().enumerate() {
                let touch = layout.button(i).center();
                assert!(touch.y < h && touch.y > 0.);
                let t = i as f64;
                ui.touch(0, touch.x, touch.y);
                ui.frame(w, h, 3., t + 0.1);
                ui.touch(2, touch.x, touch.y);
                ui.frame(w, h, 3., t + 0.2);
                assert_eq!(ui.action.to_str().unwrap(), expected);
            }
        }
    }
}
