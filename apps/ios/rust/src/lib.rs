//! Phone and tablet navigation. Only display names and stable IDs enter this UI.
use egui::{
    pos2, vec2, Align2, Color32, Context, Event, FontFamily, FontId, PointerButton, RawInput, Rect,
    RichText, Sense,
};
use serde::Deserialize;
use std::{
    ffi::{c_char, c_void, CStr, CString},
    panic::{catch_unwind, AssertUnwindSafe},
};

#[derive(Default, Deserialize)]
#[serde(default)]
struct Snapshot {
    home: bool,
    title: String,
    active: String,
    selected: String,
    background: u32,
    foreground: u32,
    muted: u32,
    channels: Vec<Row>,
}
#[derive(Deserialize)]
struct Row {
    id: String,
    title: String,
    #[serde(default)]
    kind: i32,
}

#[derive(Default)]
struct Mobile {
    ctx: Context,
    fonts_ready: bool,
    data: Snapshot,
    events: Vec<Event>,
    action: CString,
}

type Upload = extern "C" fn(*mut c_void, u32, u32, u32, u32, bool, *const u8);
type Draw = extern "C" fn(*mut c_void, *const c_void, usize, *const u32, usize, f32, f32, f32, f32);
const _: () = assert!(std::mem::size_of::<egui::epaint::Vertex>() == 32);

fn icons() -> FontFamily {
    FontFamily::Name("lucide".into())
}
fn rgb(value: u32, fallback: u32) -> Color32 {
    let [_, r, g, b] = if value == 0 { fallback } else { value }.to_be_bytes();
    Color32::from_rgb(r, g, b)
}

impl Mobile {
    fn touch(&mut self, phase: i32, x: f32, y: f32) {
        let pos = pos2(x, y);
        self.events.push(Event::PointerMoved(pos));
        if phase == 0 || phase == 2 {
            self.events.push(Event::PointerButton {
                pos,
                button: PointerButton::Primary,
                pressed: phase == 0,
                modifiers: Default::default(),
            });
        }
        if phase == 2 || phase == 3 {
            self.events.push(Event::PointerGone);
        }
    }
    fn frame(&mut self, w: f32, h: f32, scale: f32, time: f64) -> egui::FullOutput {
        let mut input = RawInput {
            screen_rect: Some(Rect::from_min_size(pos2(0., 0.), vec2(w, h))),
            time: Some(time),
            events: std::mem::take(&mut self.events),
            ..Default::default()
        };
        input
            .viewports
            .get_mut(&egui::ViewportId::ROOT)
            .unwrap()
            .native_pixels_per_point = Some(scale);
        if !self.fonts_ready {
            let mut fonts = egui::FontDefinitions::default();
            fonts.font_data.insert(
                "lucide".into(),
                egui::FontData::from_static(include_bytes!(
                    "../../../../packaging/macos/lucide-hompcord.ttf"
                )),
            );
            fonts.families.insert(icons(), vec!["lucide".into()]);
            self.ctx.set_fonts(fonts);
            self.fonts_ready = true;
        }
        let data = &self.data;
        let mut action = String::new();
        let output = self.ctx.run(input, |ctx| {
            egui::CentralPanel::default()
                .frame(egui::Frame::none().fill(rgb(data.background, 0x121214)))
                .show(ctx, |ui| {
                    if data.home {
                        data.sidebar(ui, w, &mut action);
                    } else {
                        entry(ui, w, h, &mut action);
                    }
                });
        });
        self.action = CString::new(action).unwrap_or_default();
        output
    }
}

fn entry(ui: &mut egui::Ui, w: f32, h: f32, action: &mut String) {
    let accent = rgb(0, 0x5865f2);
    let card = rgb(0, 0x28282d);
    let soft = rgb(0, 0x96979e);
    let label = |s: &str, sz: f32| RichText::new(s).color(Color32::WHITE).size(sz);
    ui.spacing_mut().item_spacing = vec2(8., 8.);
    ui.style_mut().visuals.widgets.inactive.rounding = 8.0.into();
    const NOTE: &str = concat!(
        "Демо працює без облікового запису. ",
        "HompCord — сторонній клієнт. Discord може обмежити ваш акаунт."
    );
    egui::Frame::none().inner_margin(16.).show(ui, |ui| {
        egui::ScrollArea::vertical().show(ui, |ui| {
            ui.add_space((h * 0.21 - 40.).max(12.));
            ui.vertical_centered(|ui| {
                ui.set_max_width((w - 32.).min(460.));
                ui.label(label("HompCord", 36.).strong());
                ui.label(
                    RichText::new("Чати й сервери Discord")
                        .size(17.)
                        .color(soft),
                );
                ui.add_space(25.);
                for (text, id, fill) in [
                    ("Увійти через Discord", "login", accent),
                    ("Спробувати демо", "demo", card),
                ] {
                    if ui
                        .add_sized(
                            [ui.available_width(), 54.],
                            egui::Button::new(label(text, 17.)).fill(fill),
                        )
                        .clicked()
                    {
                        *action = id.into();
                    }
                }
                ui.add_space(12.);
                ui.label(RichText::new(NOTE).size(14.).color(soft));
            });
        });
    });
}

impl Snapshot {
    fn sidebar(&self, ui: &mut egui::Ui, w: f32, action: &mut String) {
        let soft = rgb(self.muted, 0x96979e);
        let normal = rgb(self.foreground, 0xefeff1);
        ui.spacing_mut().item_spacing = vec2(0., 0.);
        let (header, _) = ui.allocate_exact_size(vec2(w, 52.), Sense::hover());
        let p = ui.painter();
        p.line_segment(
            [header.left_bottom(), header.right_bottom()],
            (1., normal.linear_multiply(0.1)),
        );
        p.with_clip_rect(Rect::from_min_max(header.min, pos2(w - 48., 52.)))
            .text(
                pos2(16., 26.),
                Align2::LEFT_CENTER,
                &self.title,
                FontId::proportional(18.),
                normal,
            );
        let search = Rect::from_min_size(pos2(w - 48., 2.), vec2(48., 48.));
        p.text(
            search.center(),
            Align2::CENTER_CENTER,
            "\u{E721}",
            FontId::new(20., icons()),
            soft,
        );
        if ui
            .interact(search, ui.id().with("search"), Sense::click())
            .clicked()
        {
            *action = "search".into();
        }
        if self.channels.is_empty() {
            ui.add_space(18.);
            ui.centered_and_justified(|ui| {
                ui.label(RichText::new("Немає доступних чатів").color(soft))
            });
        }
        egui::ScrollArea::vertical()
            .id_salt(("channels", &self.selected))
            .show_rows(ui, 44., self.channels.len(), |ui, range| {
                for row in &self.channels[range] {
                    let category = matches!(row.kind, 4 | -4);
                    let active = !category && row.id == self.active;
                    let (rect, response) =
                        ui.allocate_exact_size(vec2(ui.available_width(), 44.), Sense::click());
                    let p = ui.painter_at(rect);
                    if active || response.is_pointer_button_down_on() {
                        p.rect_filled(rect.shrink2(vec2(8., 2.)), 8., normal.linear_multiply(0.1));
                    }
                    let tint = if active { normal } else { soft };
                    let glyph = match row.kind {
                        1 | 3 => "\u{F102A}",
                        4 => "\u{E70D}",
                        -4 => "\u{E76C}",
                        2 | 13 => "\u{F1010}",
                        5 => "\u{F1002}",
                        15 => "\u{F1003}",
                        _ => "\u{F1001}",
                    };

                    let y = rect.center().y;
                    p.text(
                        pos2(26., y),
                        Align2::CENTER_CENTER,
                        glyph,
                        FontId::new(if category { 14. } else { 20. }, icons()),
                        tint,
                    );
                    p.text(
                        pos2(44., y),
                        Align2::LEFT_CENTER,
                        &row.title,
                        FontId::proportional(if category { 14. } else { 17. }),
                        if category { soft } else { normal },
                    );
                    if response.clicked() {
                        let event = if category { "category" } else { "channel" };
                        *action = format!("{event}:{}", row.id);
                    }
                }
            });
    }
}

// UIKit owns one opaque handle per view. All calls are synchronous on the main
// thread. Upload and draw callbacks copy their slices before returning.
#[no_mangle]
pub extern "C" fn hc_ui_new() -> *mut c_void {
    Box::into_raw(Box::new(Mobile::default())).cast()
}
#[no_mangle]
pub unsafe extern "C" fn hc_ui_free(handle: *mut c_void) {
    if !handle.is_null() {
        drop(Box::from_raw(handle.cast::<Mobile>()));
    }
}
#[no_mangle]
pub unsafe extern "C" fn hc_ui_input(handle: *mut c_void, phase: i32, x: f32, y: f32) {
    if let Some(ui) = handle.cast::<Mobile>().as_mut() {
        ui.touch(phase, x, y);
    }
}
#[no_mangle]
pub unsafe extern "C" fn hc_ui_render(
    handle: *mut c_void,
    json: *const c_char,
    w: f32,
    h: f32,
    scale: f32,
    time: f64,
    view: *mut c_void,
    upload: Upload,
    draw: Draw,
) -> *const c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let ui = handle.cast::<Mobile>().as_mut()?;
        if !json.is_null() {
            ui.data = serde_json::from_slice(CStr::from_ptr(json).to_bytes()).ok()?;
        }
        let output = ui.frame(w, h, scale, time);
        for (_, delta) in output.textures_delta.set {
            let [x, y] = delta.pos.unwrap_or_default();
            let [width, height] = delta.image.size();
            let pixels = match delta.image {
                egui::ImageData::Font(a) => a.srgba_pixels().collect::<Vec<_>>(),
                egui::ImageData::Color(a) => a.pixels.clone(),
            };
            upload(
                view,
                x as u32,
                y as u32,
                width as u32,
                height as u32,
                delta.pos.is_none(),
                pixels.as_ptr().cast(),
            );
        }
        for shape in ui.ctx.tessellate(output.shapes, output.pixels_per_point) {
            if let egui::epaint::Primitive::Mesh(mesh) = shape.primitive {
                let r = shape.clip_rect;
                if !mesh.indices.is_empty() {
                    draw(
                        view,
                        mesh.vertices.as_ptr().cast(),
                        mesh.vertices.len(),
                        mesh.indices.as_ptr(),
                        mesh.indices.len(),
                        r.min.x,
                        r.min.y,
                        r.max.x,
                        r.max.y,
                    );
                }
            }
        }
        Some(ui.action.as_ptr())
    }))
    .ok()
    .flatten()
    .unwrap_or(std::ptr::null())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn demo_button_works_on_phone_and_tablet() {
        for (w, h) in [(320., 568.), (390., 844.), (1024., 768.)] {
            let mut ui = Mobile::default();
            assert!(!ui.frame(w, h, 2., 0.).textures_delta.set.is_empty());
            let y = h * 0.21 + 158.;
            ui.touch(0, w / 2., y);
            ui.frame(w, h, 2., 0.1);
            ui.touch(2, w / 2., y);
            ui.frame(w, h, 2., 0.2);
            assert_eq!(ui.action.to_str().unwrap(), "demo", "width {w}");
        }
    }
}

#[cfg(test)]
mod navigation_tests {
    use super::*;

    fn snapshot() -> Snapshot {
        serde_json::from_str(r##"{"home":true,"selected":"10","title":"Homp House","channels":[{"id":"11","title":"Text Channels","kind":4},{"id":"18446744073709551001","title":"новини"}]}"##).unwrap()
    }

    #[test]
    fn channel_id_survives_a_tablet_rotation_and_tap() {
        let mut ui = Mobile {
            data: snapshot(),
            ..Mobile::default()
        };
        ui.frame(1024., 768., 2., 0.);
        ui.frame(768., 1024., 2., 0.1);
        ui.touch(0, 190., 118.);
        ui.frame(768., 1024., 2., 0.2);
        ui.touch(2, 190., 118.);
        ui.frame(768., 1024., 2., 0.3);
        assert_eq!(ui.action.to_bytes(), b"channel:18446744073709551001");
        ui.frame(768., 1024., 2., 0.4);
        assert!(ui.action.to_bytes().is_empty());
    }

    #[test]
    fn tapping_category_returns_its_id() {
        let mut ui = Mobile {
            data: snapshot(),
            ..Mobile::default()
        };
        ui.frame(390., 844., 3., 0.);
        ui.touch(0, 40., 74.);
        ui.frame(390., 844., 3., 0.1);
        ui.touch(2, 40., 74.);
        ui.frame(390., 844., 3., 0.2);
        assert_eq!(ui.action.to_bytes(), b"category:11");
    }

    #[test]
    fn search_and_channel_taps_stay_separate_at_phone_widths() {
        for w in [248., 320., 390.] {
            let mut ui = Mobile {
                data: snapshot(),
                ..Mobile::default()
            };
            ui.frame(w, 460., 3., 0.);
            ui.touch(0, w - 22., 25.);
            ui.frame(w, 460., 3., 0.1);
            ui.touch(2, w - 22., 25.);
            ui.frame(w, 460., 3., 0.2);
            assert_eq!(ui.action.to_bytes(), b"search");
        }
    }

    #[test]
    fn metal_receives_atlas_then_valid_vertex_and_index_buffers() {
        #[derive(Default)]
        struct Stats {
            atlas: bool,
            batches: usize,
            valid: bool,
        }
        extern "C" fn upload(
            view: *mut c_void,
            _: u32,
            _: u32,
            w: u32,
            h: u32,
            full: bool,
            pixels: *const u8,
        ) {
            let s = unsafe { &mut *view.cast::<Stats>() };
            s.atlas |= full && w > 0 && h > 0 && !pixels.is_null();
        }
        extern "C" fn draw(
            view: *mut c_void,
            v: *const c_void,
            n: usize,
            indices: *const u32,
            count: usize,
            _: f32,
            _: f32,
            _: f32,
            _: f32,
        ) {
            let s = unsafe { &mut *view.cast::<Stats>() };
            s.batches += 1;
            s.valid &= s.atlas
                && !v.is_null()
                && n > 0
                && count % 3 == 0
                && unsafe { std::slice::from_raw_parts(indices, count) }
                    .iter()
                    .all(|i| (*i as usize) < n);
        }
        let handle = hc_ui_new();
        let mut stats = Stats {
            valid: true,
            ..Stats::default()
        };
        let view = std::ptr::addr_of_mut!(stats).cast();
        unsafe {
            let result = hc_ui_render(
                handle,
                c"{}".as_ptr(),
                390.,
                844.,
                3.,
                0.,
                view,
                upload,
                draw,
            );
            assert!(!result.is_null());
            assert!(hc_ui_render(
                handle,
                c"{".as_ptr(),
                390.,
                844.,
                3.,
                0.1,
                view,
                upload,
                draw
            )
            .is_null());
            hc_ui_free(handle);
        }
        assert!(stats.valid && stats.batches > 0);
    }
}
