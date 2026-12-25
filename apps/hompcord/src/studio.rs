//! Local gradient editor. Drafts never modify the applied palette.
use crate::app::HompCord;
use crate::i18n::tr;
use crate::style::{bold_font, Theme};
use eframe::egui::{self, vec2, pos2, Color32, Align2, FontId, RichText, Ui, Rect};
use serde::{Serialize, Deserialize};

pub const CHOICE: &str = "studio";
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Palette {
    pub colors: [[u8; 3]; 3],
    pub angle: u16,
    pub intensity: u8,
    pub middle: bool,
    pub light: bool,
}

impl Default for Palette {
    fn default() -> Self {
        Self { colors: [[36, 38, 111], [155, 57, 143], [250, 96, 67]], angle: 110, intensity: 82, middle: true, light: false }
    }
}

impl Palette {
    pub fn theme(&self) -> Theme {
        let mut colors = self.colors.map(|[r,g,b]| Color32::from_rgb(r,g,b));
        if !self.middle { colors[1] = colors[0].lerp_to_gamma(colors[2], 0.5); }
        Theme::preset(if self.light { "light" } else { "dark" })
            .with_client_theme(&colors, (self.angle % 360) as f32, self.intensity.min(100) as f32)
    }
}

#[derive(Clone, Default)]
struct Draft {
    palette: Palette,
    name: String,
}

fn luminance(c: Color32) -> f32 {
    let linear = |v: u8| {
        let s = v as f32 / 255.0;
        if s <= 0.04045 { s / 12.92 } else { ((s + 0.055) / 1.055).powf(2.4) }
    };
    0.2126 * linear(c.r()) + 0.7152 * linear(c.g()) + 0.0722 * linear(c.b())
}

fn ratio(a: Color32, b: Color32) -> f32 {
    let (a, b) = (luminance(a), luminance(b));
    (a.max(b) + 0.05) / (a.min(b) + 0.05)
}

fn backdrop(t: &Theme, c: Color32) -> Color32 {
    c.lerp_to_gamma(t.overlays.color, t.overlays.chat)
}

fn improve(p: &mut Palette) {
    while p.intensity > 0 && contrast(&p.theme()) < 4.5 { p.intensity -= 1; }
}

fn contrast(t: &Theme) -> f32 {
    let Some(g) = t.gradient.as_ref() else { return ratio(t.text_normal, t.bg_primary) };
    (0..=128).map(|i| ratio(t.text_normal, backdrop(t, g.color_along(i as f32 / 128.0))))
        .fold(21.0, f32::min)
}

// A separate mesh avoids replacing the main window's cached theme texture while editing.
fn preview(ui: &mut Ui, t: &Theme) {
    let (rect, _) = ui.allocate_exact_size(vec2(ui.available_width(), 95.0), egui::Sense::hover());
    let Some(g) = t.gradient.as_ref() else { return };
    if !ui.is_rect_visible(rect) { return; }
    let mut mesh = egui::Mesh::default();
    for y in 0..=8u32 {
        for x in 0..=40u32 {
            let p = rect.min + vec2(rect.width()*x as f32/40.0, rect.height()*y as f32/8.0);
            mesh.colored_vertex(p, backdrop(t, g.color_at(p, rect)));
            if x < 40 && y < 8 {
                let i = y*41 + x;
                mesh.add_triangle(i, i+1, i+41);
                mesh.add_triangle(i+1, i+42, i+41);
            }
        }
    }
    let painter = ui.painter().with_clip_rect(rect.intersect(ui.clip_rect()));
    painter.add(egui::Shape::mesh(mesh));
    let left = rect.left() + 22.0;
    painter.text(pos2(left, rect.top()+29.0), Align2::LEFT_CENTER, "#  Homp House", bold_font(18.0), t.header_primary);
    painter.text(pos2(left, rect.top()+62.0), Align2::LEFT_CENTER, tr("This is how your chat text will look."), FontId::proportional(16.0), t.text_normal);
}

impl HompCord {
    pub(crate) fn theme_studio(&mut self, ui: &mut Ui, t: &Theme) {
        let id = egui::Id::new("studio_draft");
        let mut draft = ui.data(|d| d.get_temp::<Draft>(id))
            .unwrap_or_else(|| Draft { palette: self.prefs.studio.clone(), name: String::new() });
        let mut save = false;
        let mut apply = false;
        egui::Frame::none().fill(t.bg_secondary).rounding(14.0).inner_margin(16.0).show(ui, |ui| {
            ui.set_width(ui.available_width());
            ui.horizontal_wrapped(|ui| {
                ui.label(RichText::new("Theme Studio").font(bold_font(20.0)).color(t.header_primary));
                if self.prefs.theme_color.as_deref() == Some(CHOICE) && self.theme_report.is_none() {
                    ui.label(RichText::new(tr("Active")).color(t.header_secondary));
                }
            });
            ui.add_space(7.0);
            let palette = &mut draft.palette;
            let sample = palette.theme();
            preview(ui, &sample);
            let score = contrast(&sample);
            ui.add_space(4.0);
            ui.horizontal_wrapped(|ui| {
                let good = score >= 4.5;
                let msg = if good { tr("Good contrast") } else { tr("Low contrast") };
                let tone = if good { t.header_primary } else { t.danger };
                ui.label(RichText::new(format!("{msg}   {:.2}:1", (score*100.0).floor()/100.0)).color(tone).strong())
                    .on_hover_text(tr("Lowest estimated text contrast across this preview. Aim for 4.5:1 or higher."));
                if !good && ui.button(tr("Improve contrast")).clicked() {
                    improve(palette);
                }
            });
            ui.add_space(5.0);
            ui.horizontal_wrapped(|ui| {
                for index in 0..3 {
                    if index == 1 && !palette.middle { continue; }
                    let rgb = &mut palette.colors[index];
                    ui.color_edit_button_srgb(rgb);
                    ui.monospace(format!("#{:02X}{:02X}{:02X}", rgb[0],rgb[1],rgb[2]));
                }
                ui.checkbox(&mut palette.middle, tr("Middle colour"));
                ui.checkbox(&mut palette.light, tr("Light theme"));
            });
            ui.horizontal_wrapped(|ui| {
                ui.add(egui::Slider::new(&mut palette.angle, 0..=360).suffix("°").text(tr("Angle")));
                ui.add(egui::Slider::new(&mut palette.intensity, 0..=100).suffix("%").text(tr("Intensity")));
            });
            ui.add_space(5.0);
            let css = self.theme_report.is_some();
            if css { ui.label(tr("Disable the local CSS theme and QuickCSS before applying a gradient.")); }
            ui.horizontal_wrapped(|ui| {
                apply = ui.add_enabled(!css, egui::Button::new(tr("Apply theme")).fill(t.accent)).clicked();
                if ui.button(tr("Discard changes")).clicked() { *palette = self.prefs.studio.clone(); }
                if ui.button(tr("Reset")).clicked() { *palette = Palette::default(); }
            });
            ui.separator();
            ui.horizontal_wrapped(|ui| {
                ui.add(egui::TextEdit::singleline(&mut draft.name).char_limit(28).desired_width(165.0).hint_text(tr("Preset name")));
                let name = draft.name.trim();
                let exists = self.prefs.studio_presets.contains_key(name);
                let can_save = !name.is_empty() && (exists || self.prefs.studio_presets.len() < 12);
                if ui.add_enabled(can_save, egui::Button::new(tr(if exists { "Update preset" } else { "Save preset" }))).clicked() {
                    self.prefs.studio_presets.insert(name.to_owned(), palette.clone());
                    save = true;
                }
                ui.label(format!("{}/12", self.prefs.studio_presets.len()));
            });
            let mut remove = None;
            ui.horizontal_wrapped(|ui| {
                for (name, saved) in &self.prefs.studio_presets {
                    ui.horizontal(|ui| {
                        let (r, _) = ui.allocate_exact_size(vec2(12.0,12.0), egui::Sense::hover());
                        let [r0,g,b] = saved.colors[0];
                        ui.painter().rect_filled(Rect::from_min_size(r.min, r.size()), 6.0, Color32::from_rgb(r0,g,b));
                        if ui.button(name.as_str()).clicked() {
                            *palette = saved.clone();
                            draft.name = name.clone();
                        }
                        if ui.small_button("×").on_hover_text(tr("Delete preset")).clicked() { remove = Some(name.clone()); }
                    });
                }
            });
            if let Some(name) = remove { self.prefs.studio_presets.remove(&name); save = true; }
        });
        if apply {
            self.prefs.studio = draft.palette.clone();
            self.prefs.theme_color = Some(CHOICE.to_owned());
            self.apply_theme();
        }
        if save || apply { crate::features::save_prefs(self.config_dir.as_deref(), &self.prefs); }
        ui.data_mut(|d| d.insert_temp(id, draft));
        ui.add_space(16.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn contrast_limits() {
        assert!((ratio(Color32::BLACK, Color32::WHITE) - 21.0).abs() < 0.001);
        assert_eq!(ratio(Color32::RED, Color32::RED), 1.0);
        assert!(ratio(Color32::from_gray(119), Color32::WHITE) < 4.5);
    }
    #[test]
    fn contrast_correction_preserves_the_chosen_colours() {
        let mut draft = Palette { colors: [[255,255,255];3], intensity: 100, ..Default::default() };
        let before = contrast(&draft.theme());
        let original = draft.clone();
        improve(&mut draft);
        assert_eq!(draft.colors, original.colors);
        assert!(contrast(&draft.theme()) >= before);
        assert!(contrast(&draft.theme()) >= 4.5);
    }

    #[test]
    fn studio_presets_roundtrip() {
        let mut prefs: crate::features::LocalPrefs = serde_json::from_str("{}").unwrap();
        let p = Palette { light: true, angle: 235, middle: false, ..Default::default() };
        prefs.studio_presets.insert("Dawn".into(),p.clone());
        let restored: crate::features::LocalPrefs = serde_json::from_str(&serde_json::to_string(&prefs).unwrap()).unwrap();
        assert_eq!(restored.studio_presets["Dawn"],p);
        assert_eq!(p.theme().gradient.unwrap().angle,235.0);
    }
}
