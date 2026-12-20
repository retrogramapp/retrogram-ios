// Retro photo filters, applied pixel by pixel so they work in every
// browser (including Safari) and get "baked into" the uploaded photo.

export const FILTERS = {
  normal: { label: 'Normal' },
  sunday: { label: 'Sunday', warmth: 18, saturation: 1.15, contrast: 1.05, fade: 0.06, vignette: 0.25 },
  coast:  { label: 'Coast',  warmth: -16, saturation: 1.05, contrast: 1.1, brightness: 6 },
  honey:  { label: 'Honey',  warmth: 30, saturation: 0.9, contrast: 0.95, fade: 0.14, tint: [255, 220, 150, 0.08] },
  dusk:   { label: 'Dusk',   contrast: 1.2, saturation: 1.1, tint: [180, 60, 140, 0.1], vignette: 0.45 },
  faded:  { label: 'Faded',  contrast: 0.85, saturation: 0.8, fade: 0.2, brightness: 8 },
  polar:  { label: 'Polar',  warmth: -22, saturation: 0.7, brightness: 14, contrast: 1.05 },
  ember:  { label: 'Ember',  warmth: 22, contrast: 1.35, saturation: 1.2, vignette: 0.6 },
  mist:   { label: 'Mist',   brightness: 16, fade: 0.12, saturation: 0.85, tint: [255, 190, 200, 0.07] },
  noir:   { label: 'Noir',   saturation: 0, contrast: 1.3, vignette: 0.4 },
};

const clamp = v => (v < 0 ? 0 : v > 255 ? 255 : v);

// Applies a filter to a canvas context in place.
export function applyFilter(ctx, w, h, name) {
  const f = FILTERS[name];
  if (!f || name === 'normal') return;
  const {
    brightness = 0, contrast = 1, saturation = 1, warmth = 0,
    fade = 0, tint = null, vignette = 0,
  } = f;

  // Per-channel lookup tables for brightness / contrast / fade / warmth.
  const lut = [new Uint8ClampedArray(256), new Uint8ClampedArray(256), new Uint8ClampedArray(256)];
  for (let i = 0; i < 256; i++) {
    let v = (i - 128) * contrast + 128 + brightness;
    v = v * (1 - fade) + 255 * fade * 0.55; // lift the blacks
    lut[0][i] = clamp(v + warmth);
    lut[1][i] = clamp(v + warmth * 0.25);
    lut[2][i] = clamp(v - warmth);
  }

  const img = ctx.getImageData(0, 0, w, h);
  const d = img.data;
  const cx = w / 2, cy = h / 2, maxD2 = cx * cx + cy * cy;
  const [tr, tg, tb, ta] = tint || [0, 0, 0, 0];

  for (let y = 0, i = 0; y < h; y++) {
    const dy2 = (y - cy) * (y - cy);
    for (let x = 0; x < w; x++, i += 4) {
      let r = lut[0][d[i]], g = lut[1][d[i + 1]], b = lut[2][d[i + 2]];
      if (saturation !== 1) {
        const l = 0.299 * r + 0.587 * g + 0.114 * b;
        r = l + (r - l) * saturation;
        g = l + (g - l) * saturation;
        b = l + (b - l) * saturation;
      }
      if (ta) {
        r = r * (1 - ta) + tr * ta;
        g = g * (1 - ta) + tg * ta;
        b = b * (1 - ta) + tb * ta;
      }
      if (vignette) {
        const k = 1 - vignette * Math.pow(((x - cx) * (x - cx) + dy2) / maxD2, 1.4);
        r *= k; g *= k; b *= k;
      }
      d[i] = clamp(r); d[i + 1] = clamp(g); d[i + 2] = clamp(b);
    }
  }
  ctx.putImageData(img, 0, 0);
}

// Loads a File into a bitmap/image we can draw.
export async function loadImage(file) {
  if (window.createImageBitmap) {
    try { return await createImageBitmap(file, { imageOrientation: 'from-image' }); } catch { /* fall back */ }
  }
  return new Promise((res, rej) => {
    const img = new Image();
    img.onload = () => res(img);
    img.onerror = () => rej(new Error("Couldn't read that image."));
    img.src = URL.createObjectURL(file);
  });
}

// Crops to a square, resizes, and applies a filter. Returns a canvas.
// crop = { zoom: 1+, x: 0..1, y: 0..1 } where x/y is the center of the square.
export function cropRect(source, crop = {}) {
  const { zoom = 1, x = 0.5, y = 0.5 } = crop;
  const sw = source.width, sh = source.height, s = Math.min(sw, sh) / zoom;
  const sx = Math.min(Math.max(x * sw - s / 2, 0), sw - s);
  const sy = Math.min(Math.max(y * sh - s / 2, 0), sh - s);
  return { sx, sy, s };
}

export function renderSquare(source, size, filterName, crop) {
  const c = document.createElement('canvas');
  c.width = c.height = size;
  const ctx = c.getContext('2d', { willReadFrequently: true });
  const { sx, sy, s } = cropRect(source, crop);
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(source, sx, sy, s, s, 0, 0, size, size);
  applyFilter(ctx, size, size, filterName);
  return c;
}

export function canvasToBlob(canvas, quality = 0.88) {
  return new Promise(res => canvas.toBlob(res, 'image/jpeg', quality));
}
