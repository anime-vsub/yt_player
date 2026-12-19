//! Tiny frame-palette analyzer for the player's YouTube-style ambient light.
//!
//! The UI decodes a sampled video frame to a small RGBA buffer (or sends a
//! poster fallback) and asks Rust for five glow colors: the dominant color plus
//! the colors bleeding from the left, right, bottom and top edges. Everything
//! is pure math over bytes so it is cheap enough to run every couple of seconds.

#[derive(Clone, Copy, Default)]
struct Accumulator {
    r: f64,
    g: f64,
    b: f64,
    weight: f64,
}

impl Accumulator {
    fn add(&mut self, r: u8, g: u8, b: u8, weight: f64) {
        self.r += f64::from(r) * weight;
        self.g += f64::from(g) * weight;
        self.b += f64::from(b) * weight;
        self.weight += weight;
    }

    fn color_or(&self, fallback: u32) -> (u8, u8, u8) {
        if self.weight <= f64::EPSILON {
            return unpack(fallback);
        }
        (
            (self.r / self.weight).round().clamp(0.0, 255.0) as u8,
            (self.g / self.weight).round().clamp(0.0, 255.0) as u8,
            (self.b / self.weight).round().clamp(0.0, 255.0) as u8,
        )
    }
}

fn unpack(color: u32) -> (u8, u8, u8) {
    (
        ((color >> 16) & 0xFF) as u8,
        ((color >> 8) & 0xFF) as u8,
        (color & 0xFF) as u8,
    )
}

fn pack((r, g, b): (u8, u8, u8)) -> u32 {
    (u32::from(r) << 16) | (u32::from(g) << 8) | u32::from(b)
}

/// Push a sampled color toward a saturated mid-tone so the glow stays vivid
/// instead of collapsing into muddy grey/black when the frame is dark.
fn normalize((r, g, b): (u8, u8, u8)) -> u32 {
    let rf = f64::from(r);
    let gf = f64::from(g);
    let bf = f64::from(b);
    let luma = 0.2126 * rf + 0.7152 * gf + 0.0722 * bf;
    let sat_boost = 1.28;
    let mut nr = luma + (rf - luma) * sat_boost;
    let mut ng = luma + (gf - luma) * sat_boost;
    let mut nb = luma + (bf - luma) * sat_boost;

    // Keep the glow from going pitch-black or washing out to white.
    let new_luma = 0.2126 * nr + 0.7152 * ng + 0.0722 * nb;
    let target_luma = new_luma.clamp(58.0, 205.0);
    if new_luma > 0.001 {
        let scale = target_luma / new_luma;
        nr *= scale;
        ng *= scale;
        nb *= scale;
    } else {
        nr = 58.0;
        ng = 58.0;
        nb = 58.0;
    }
    pack((
        nr.round().clamp(0.0, 255.0) as u8,
        ng.round().clamp(0.0, 255.0) as u8,
        nb.round().clamp(0.0, 255.0) as u8,
    ))
}

fn pixel_weight(r: u8, g: u8, b: u8) -> f64 {
    let luma = (0.2126 * f64::from(r) + 0.7152 * f64::from(g) + 0.0722 * f64::from(b)) / 255.0;
    // Skip letterbox black; favor colorful, well-lit pixels.
    if luma < 0.025 {
        return 0.0;
    }
    let max = r.max(g).max(b);
    let min = r.min(g).min(b);
    let sat = f64::from(max - min) / 255.0;
    0.12 + sat * 1.5 + luma * 0.45
}

const FALLBACK: u32 = 0x1B2430;

/// Returns `[left, right, bottom, top, primary]` as `0xRRGGBB` values.
/// Invalid/empty buffers return an empty list so the caller keeps the last
/// palette instead of flashing black.
pub fn analyze(rgba: &[u8], width: u32, height: u32) -> Vec<u32> {
    let w = width as usize;
    let h = height as usize;
    if w == 0 || h == 0 || rgba.len() < w.saturating_mul(h).saturating_mul(4) {
        return Vec::new();
    }

    let mut all = Accumulator::default();
    let mut left = Accumulator::default();
    let mut right = Accumulator::default();
    let mut top = Accumulator::default();
    let mut bottom = Accumulator::default();

    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            let alpha = rgba[i + 3];
            if alpha < 16 {
                continue;
            }
            let (r, g, b) = (rgba[i], rgba[i + 1], rgba[i + 2]);
            let weight = pixel_weight(r, g, b);
            if weight <= 0.0 {
                continue;
            }
            all.add(r, g, b, weight);
            let x_pct = (x * 100) / w;
            let y_pct = (y * 100) / h;
            if x_pct < 22 {
                left.add(r, g, b, weight);
            }
            if x_pct >= 78 {
                right.add(r, g, b, weight);
            }
            if y_pct < 18 {
                top.add(r, g, b, weight);
            }
            if y_pct >= 74 {
                bottom.add(r, g, b, weight);
            }
        }
    }

    let primary = normalize(all.color_or(FALLBACK));
    let p = unpack(primary);
    vec![
        normalize(left.color_or(primary)),
        normalize(right.color_or(primary)),
        normalize(bottom.color_or(primary)),
        normalize(top.color_or(primary)),
        pack(p),
    ]
}

/// Soften a tiny RGBA frame with two separable box-blur passes and encode it
/// as a PNG for the Flutter side to scale behind the player (YouTube-style
/// ambient canvas). Borders clamp to the nearest edge pixel so the glow never
/// fades to black at the frame edges.
pub fn blurred_png(rgba: &[u8], width: u32, height: u32) -> Vec<u8> {
    let w = width as usize;
    let h = height as usize;
    if w == 0 || h == 0 || rgba.len() < w.saturating_mul(h).saturating_mul(4) {
        return Vec::new();
    }

    let mut pixels = Vec::with_capacity(w * h);
    for chunk in rgba.chunks_exact(4).take(w * h) {
        pixels.push([
            f32::from(chunk[0]),
            f32::from(chunk[1]),
            f32::from(chunk[2]),
        ]);
    }
    let radius = (w.min(h) / 6).max(2);
    let first = box_blur(&pixels, w, h, radius);
    let second = box_blur(&first, w, h, radius);

    let mut rgb = Vec::with_capacity(w * h * 3);
    for [r, g, b] in second {
        rgb.push(r.round().clamp(0.0, 255.0) as u8);
        rgb.push(g.round().clamp(0.0, 255.0) as u8);
        rgb.push(b.round().clamp(0.0, 255.0) as u8);
    }

    let mut out = Vec::new();
    {
        let mut encoder = png::Encoder::new(&mut out, width, height);
        encoder.set_color(png::ColorType::Rgb);
        encoder.set_depth(png::BitDepth::Eight);
        encoder.set_compression(png::Compression::Fast);
        let Ok(mut writer) = encoder.write_header() else {
            return Vec::new();
        };
        if writer.write_image_data(&rgb).is_err() {
            return Vec::new();
        }
    }
    out
}

fn box_blur(src: &[[f32; 3]], w: usize, h: usize, radius: usize) -> Vec<[f32; 3]> {
    let mut tmp = vec![[0.0f32; 3]; w * h];
    let mut out = vec![[0.0f32; 3]; w * h];
    let r = radius as isize;
    let max_x = w as isize - 1;
    let max_y = h as isize - 1;

    for y in 0..h {
        for x in 0..w {
            let mut sr = 0.0f32;
            let mut sg = 0.0f32;
            let mut sb = 0.0f32;
            let mut n = 0.0f32;
            for dx in -r..=r {
                let sx = (x as isize + dx).clamp(0, max_x) as usize;
                let p = src[y * w + sx];
                sr += p[0];
                sg += p[1];
                sb += p[2];
                n += 1.0;
            }
            tmp[y * w + x] = [sr / n, sg / n, sb / n];
        }
    }
    for y in 0..h {
        for x in 0..w {
            let mut sr = 0.0f32;
            let mut sg = 0.0f32;
            let mut sb = 0.0f32;
            let mut n = 0.0f32;
            for dy in -r..=r {
                let sy = (y as isize + dy).clamp(0, max_y) as usize;
                let p = tmp[sy * w + x];
                sr += p[0];
                sg += p[1];
                sb += p[2];
                n += 1.0;
            }
            out[y * w + x] = [sr / n, sg / n, sb / n];
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn solid(w: usize, h: usize, r: u8, g: u8, b: u8) -> Vec<u8> {
        let mut out = Vec::with_capacity(w * h * 4);
        for _ in 0..w * h {
            out.extend_from_slice(&[r, g, b, 255]);
        }
        out
    }

    #[test]
    fn solid_color_produces_five_matching_glow_colors() {
        let colors = analyze(&solid(4, 4, 40, 130, 230), 4, 4);
        assert_eq!(colors.len(), 5);
        for color in colors {
            let (r, g, b) = unpack(color);
            assert!(b > r, "blue should dominate red: {color:#08x}");
            assert!(b >= g, "blue should be strongest: {color:#08x}");
        }
    }

    #[test]
    fn edge_regions_follow_the_frame_edges() {
        // Left half red, right half blue.
        let (w, h) = (8, 4);
        let mut rgba = Vec::with_capacity(w * h * 4);
        for _y in 0..h {
            for x in 0..w {
                if x < w / 2 {
                    rgba.extend_from_slice(&[220, 30, 30, 255]);
                } else {
                    rgba.extend_from_slice(&[30, 60, 220, 255]);
                }
            }
        }
        let colors = analyze(&rgba, w as u32, h as u32);
        assert_eq!(colors.len(), 5);
        let (lr, _lg, lb) = unpack(colors[0]);
        let (rr, _rg, rb) = unpack(colors[1]);
        assert!(lr > lb, "left edge should stay red: {:#08x}", colors[0]);
        assert!(rb > rr, "right edge should stay blue: {:#08x}", colors[1]);
    }

    #[test]
    fn invalid_buffers_are_rejected() {
        assert!(analyze(&[], 0, 10).is_empty());
        assert!(analyze(&[1, 2, 3], 2, 2).is_empty());
        assert!(blurred_png(&[], 0, 10).is_empty());
        assert!(blurred_png(&[1, 2, 3], 2, 2).is_empty());
    }

    #[test]
    fn blurred_frame_is_a_soft_png_with_same_dimensions() {
        let (w, h) = (12usize, 8usize);
        let mut rgba = Vec::with_capacity(w * h * 4);
        for _y in 0..h {
            for x in 0..w {
                if x < w / 2 {
                    rgba.extend_from_slice(&[220, 30, 30, 255]);
                } else {
                    rgba.extend_from_slice(&[30, 60, 220, 255]);
                }
            }
        }
        let png = blurred_png(&rgba, w as u32, h as u32);
        assert!(png.starts_with(b"\x89PNG\r\n\x1a\n"));

        let decoder = png::Decoder::new(std::io::Cursor::new(&png));
        let mut reader = decoder.read_info().expect("valid png header");
        let mut buf = vec![0; reader.output_buffer_size()];
        let info = reader.next_frame(&mut buf).expect("decodable png");
        assert_eq!(info.width, w as u32);
        assert_eq!(info.height, h as u32);

        let left = &buf[0..3];
        let right = &buf[((w - 1) * 3)..((w - 1) * 3 + 3)];
        assert!(left[0] > left[2], "left edge should stay red: {left:?}");
        assert!(
            right[2] > right[0],
            "right edge should stay blue: {right:?}"
        );
    }
}
