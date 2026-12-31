//! Phone and tablet navigation. Only display names and stable IDs enter this UI.
use egui::{pos2, vec2, Color32, Context, Event, PointerButton, RawInput, Rect, RichText};
use serde::Deserialize;
use std::{
    ffi::{c_char, c_void, CStr, CString},
    panic::{catch_unwind, AssertUnwindSafe},
};

#[derive(Default, Deserialize)]
#[serde(default)]
struct Snapshot {
    home: bool,
    demo: bool,
    connected: bool,
    selected: String,
    guilds: Vec<Row>,
    channels: Vec<Row>,
    accent: u32,
}
#[derive(Deserialize)]
struct Row {
    id: String,
    title: String,
}

#[derive(Default)]
struct Mobile {
    ctx: Context,
    data: Snapshot,
    events: Vec<Event>,
    action: CString,
}

type Upload = extern "C" fn(*mut c_void, u32, u32, u32, u32, bool, *const u8);
type Draw = extern "C" fn(*mut c_void, *const c_void, usize, *const u32, usize, f32, f32, f32, f32);
const _: () = assert!(std::mem::size_of::<egui::epaint::Vertex>() == 32);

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
        let data = &self.data;
        let mut action = String::new();
        let output=self.ctx.run(input,|ctx|{
            let accent=if data.accent==0 {Color32::from_rgb(105,94,245)} else {
                let [_,r,g,b]=data.accent.to_be_bytes();Color32::from_rgb(r,g,b)
            };
            let surface=Color32::from_rgb(19,20,30);
            let card=Color32::from_rgb(36,38,55);
            let soft=Color32::from_rgb(180,184,209);
            let label=|s:&str,sz:f32| RichText::new(s).color(Color32::WHITE).size(sz);
            egui::CentralPanel::default().frame(egui::Frame::none().fill(surface).inner_margin(16.)).show(ctx,|ui|{
                ui.spacing_mut().item_spacing=vec2(8.,8.);
                ui.style_mut().visuals.widgets.inactive.rounding=12.0.into();
                if !data.home {
                    egui::ScrollArea::vertical().show(ui,|ui|{
                        ui.add_space((h*0.21-40.).max(12.));
                        ui.vertical_centered(|ui|{
                            ui.set_max_width((w-32.).min(460.));
                            ui.label(label("HompCord",36.).strong());
                            ui.label(RichText::new("Чати й сервери Discord").size(17.).color(soft));
                            ui.add_space(25.);
                            for (text,id,fill) in [("Увійти через Discord","login",accent),("Спробувати демо","demo",card)]{
                                if ui.add_sized([ui.available_width(),54.],egui::Button::new(label(text,17.)).fill(fill)).clicked(){ action=id.into(); }
                            }
                            ui.add_space(12.);
                            ui.label(RichText::new("Демо працює без облікового запису. HompCord — сторонній клієнт. Discord може обмежити ваш акаунт.").size(14.).color(soft));
                        });
                    });
                    return;
                }
                ui.horizontal(|ui|{
                    ui.label(label("HompCord",25.).strong());
                    ui.label(RichText::new(if data.demo {"ДЕМО"} else if data.connected {"Онлайн"} else {"Підключення…"}).color(soft));
                });
                ui.add_space(6.);
                egui::ScrollArea::horizontal().id_salt("guilds").show(ui,|ui|{
                    ui.horizontal(|ui|{
                        for (id,title) in std::iter::once(("","Особисті")).chain(data.guilds.iter().map(|r|(r.id.as_str(),r.title.as_str()))) {
                            let fill=if data.selected==id {accent} else {card};
                            if ui.add(egui::Button::new(label(title,16.)).min_size(vec2(64.,48.)).fill(fill)).clicked(){action=format!("guild:{id}");}
                        }
                    });
                });
                ui.add_space(8.);
                ui.label(RichText::new(if data.selected.is_empty() {"РОЗМОВИ"} else {"КАНАЛИ"}).color(soft).size(13.));
                if data.channels.is_empty() {
                    ui.label(RichText::new("Тут поки немає доступних чатів").color(soft));
                }
                egui::ScrollArea::vertical().id_salt(("channels",&data.selected)).show_rows(ui,50.,data.channels.len(),|ui,range|{
                    for row in &data.channels[range] {
                        let btn=egui::Button::new(label(&row.title,17.)).fill(card).truncate();
                        if ui.add_sized([ui.available_width(),50.],btn).clicked(){action=format!("channel:{}",row.id);}
                    }
                });
            });
        });
        self.action = CString::new(action).unwrap_or_default();
        output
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
        serde_json::from_str(r##"{"home":true,"demo":true,"selected":"10","guilds":[{"id":"10","title":"Homp House"}],"channels":[{"id":"18446744073709551001","title":"# новини"}]}"##).unwrap()
    }

    #[test]
    fn channel_id_survives_a_tablet_rotation_and_tap() {
        let mut ui = Mobile {
            data: snapshot(),
            ..Mobile::default()
        };
        ui.frame(1024., 768., 2., 0.);
        ui.frame(768., 1024., 2., 0.1);
        ui.touch(0, 190., 166.);
        ui.frame(768., 1024., 2., 0.2);
        ui.touch(2, 190., 166.);
        ui.frame(768., 1024., 2., 0.3);
        assert_eq!(ui.action.to_bytes(), b"channel:18446744073709551001");
        ui.frame(768., 1024., 2., 0.4);
        assert!(ui.action.to_bytes().is_empty());
    }

    #[test]
    fn tapping_direct_messages_clears_guild() {
        let mut ui = Mobile {
            data: snapshot(),
            ..Mobile::default()
        };
        ui.frame(390., 844., 3., 0.);
        ui.touch(0, 40., 87.);
        ui.frame(390., 844., 3., 0.1);
        ui.touch(2, 40., 87.);
        ui.frame(390., 844., 3., 0.2);
        assert_eq!(ui.action.to_bytes(), b"guild:");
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
