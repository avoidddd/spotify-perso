// Rendu ASCII de la page, dans le style de l'intro du chevalier : images converties en caractères
// colorés (.:;=+*xo%#&@), légère lueur, et effet de « décodage » en glitch quand ça change.
import { GLITCH, charFor, levels, barParts, scramble } from './lib.js';

export const FONT = 'Consolas, "Cascadia Mono", "Lucida Console", Menlo, monospace';
const CELL_RATIO = 2; // une case de texte est environ 2 fois plus haute que large
const GLYPH_WIDTH = 0.55; // largeur d'un caractère Consolas, en fraction de la taille de police
const REVEAL_S = 0.9;
const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches;

// Image (ou canvas) -> cases { r, g, b, lum }, recadrée pour remplir la grille (comme object-fit: cover).
// Lève une erreur si l'image vient d'un site qui interdit la lecture de ses pixels (CORS).
function sample(img, cols, rows) {
  const canvas = document.createElement('canvas');
  canvas.width = cols;
  canvas.height = rows;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  const iw = img.naturalWidth || img.width, ih = img.naturalHeight || img.height;
  const target = cols / (rows * CELL_RATIO);
  let sw = iw, sh = ih;
  if (iw / ih > target) sw = ih * target; else sh = iw / target;
  ctx.drawImage(img, (iw - sw) / 2, (ih - sh) / 2, sw, sh, 0, 0, cols, rows);
  const data = ctx.getImageData(0, 0, cols, rows).data;
  const lums = [];
  for (let i = 0; i < data.length; i += 4) lums.push((0.2126 * data[i] + 0.7152 * data[i + 1] + 0.0722 * data[i + 2]) / 255);
  return levels(lums).map((lum, k) => ({ r: data[k * 4], g: data[k * 4 + 1], b: data[k * 4 + 2], lum }));
}

// Canvas net sur les écrans haute densité ; renvoie le contexte en pixels CSS
function fit(canvas) {
  const dpr = devicePixelRatio || 1;
  const w = canvas.clientWidth, h = canvas.clientHeight;
  if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
  }
  const ctx = canvas.getContext('2d');
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  return { ctx, w, h };
}

// Lueur : l'image floutée ajoutée par-dessus elle-même, comme le « bloom » de l'intro
export function bloom(ctx, canvas, strength, radius = 6) {
  if (strength <= 0) return;
  ctx.save();
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.globalAlpha = strength;
  ctx.globalCompositeOperation = 'lighter';
  ctx.filter = `blur(${radius}px)`;
  ctx.drawImage(canvas, 0, 0);
  ctx.restore();
}

// t = secondes depuis le début du décodage. Une case apparaît en glitch pâle, puis se fixe à settle[i].
function paint(canvas, grid, { msg, t, alpha, glow }) {
  const { ctx, w, h } = fit(canvas);
  ctx.clearRect(0, 0, w, h);
  if (!grid || !w || !h) return;
  const { cols, rows, cells, settle } = grid;
  const cw = w / cols, ch = h / rows;
  ctx.font = `bold ${Math.min(ch, cw / GLYPH_WIDTH).toFixed(1)}px ${FONT}`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  const frame = Math.floor(t * 24);
  for (let i = 0; i < cells.length; i++) {
    const { r, g, b, lum } = cells[i];
    if (lum < 0.06 || t < settle[i] - 0.3) continue;
    const settled = t >= settle[i];
    const c = settled ? charFor(lum, msg, i) : GLITCH[(i * 7 + frame) % GLITCH.length];
    if (c === ' ') continue;
    const lift = settled ? 0.25 * lum : 0.6; // une pointe de blanc fait briller ; le glitch est pâle
    ctx.globalAlpha = alpha * (0.35 + 0.65 * lum);
    ctx.fillStyle = `rgb(${(r + (255 - r) * lift) | 0},${(g + (255 - g) * lift) | 0},${(b + (255 - b) * lift) | 0})`;
    ctx.fillText(c, (i % cols + 0.5) * cw, (Math.floor(i / cols) + 0.5) * ch);
  }
  ctx.globalAlpha = 1;
  bloom(ctx, canvas, glow);
}

// Une zone qui affiche une image en ASCII. cell = largeur d'une case en pixels CSS.
// set(image, message) : nouvelle image avec décodage ; elle se redessine seule si la zone change de taille.
export function asciiView(canvas, { cell = 7, alpha = 1, glow = 0.55 } = {}) {
  let img = null, msg = '', grid = null, raf = 0;
  const build = () => {
    const w = canvas.clientWidth, h = canvas.clientHeight;
    if (!img || !w || !h) return false;
    const cols = Math.max(8, Math.round(w / cell)), rows = Math.max(4, Math.round(h / (cell * CELL_RATIO)));
    const cells = sample(img, cols, rows);
    const settle = cells.map((_, i) => 0.1 + Math.random() * 0.5 + (0.25 * (i % cols)) / cols); // balayage gauche -> droite
    grid = { cols, rows, cells, settle };
    return true;
  };
  const draw = (t) => paint(canvas, grid, { msg, t, alpha, glow });
  const rebuild = () => {
    try {
      if (build()) draw(Infinity);
    } catch (err) {
      console.warn('Image illisible en ASCII :', err);
    }
  };
  new ResizeObserver(() => { if (!raf) rebuild(); }).observe(canvas);
  return {
    set(image, message = '') {
      img = image;
      msg = message;
      cancelAnimationFrame(raf);
      raf = 0;
      try {
        if (!build()) return;
      } catch (err) {
        console.warn('Image illisible en ASCII :', err);
        return;
      }
      if (reduced()) return draw(Infinity);
      const start = performance.now();
      const frame = (now) => {
        const t = Math.max(0, (now - start) / 1000);
        if (t >= REVEAL_S) {
          raf = 0;
          return draw(Infinity);
        }
        draw(t);
        raf = requestAnimationFrame(frame);
      };
      raf = requestAnimationFrame(frame);
    },
  };
}

// Un vinyle. Sans `label` : étiquette rouge comme la plume du chevalier (pochette d'attente).
// Avec `label` (la pochette du titre) : elle devient l'étiquette, et pas de reflet dessiné
// car le disque tourne (le reflet fixe est ajouté en CSS, mode Vinyle).
export function vinylImage(size = 240, label = null) {
  const c = document.createElement('canvas');
  c.width = c.height = size;
  const ctx = c.getContext('2d');
  const m = size / 2;
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, size, size);
  // sillons plus clairs avec une pochette : en ASCII le contraste est calé sur le plus clair de l'image,
  // et une pochette claire rendrait des sillons sombres invisibles
  const grooves = label ? ['#5b6170', '#7d8496'] : ['#2b2e36', '#3a3e49'];
  for (let r = m * 0.96, k = 0; r > m * 0.36; r -= size / 90, k++) {
    ctx.beginPath();
    ctx.arc(m, m, r, 0, Math.PI * 2);
    ctx.fillStyle = grooves[k % 2];
    ctx.fill();
  }
  if (label) {
    const r = m * 0.4, iw = label.naturalWidth || label.width, ih = label.naturalHeight || label.height, side = Math.min(iw, ih);
    ctx.save();
    ctx.beginPath();
    ctx.arc(m, m, r, 0, Math.PI * 2);
    ctx.clip();
    ctx.drawImage(label, (iw - side) / 2, (ih - side) / 2, side, side, m - r, m - r, 2 * r, 2 * r);
    ctx.restore();
  } else {
    const shine = ctx.createConicGradient(-0.6, m, m); // reflet de lampe sur les sillons
    shine.addColorStop(0, 'rgba(255,255,255,0)');
    shine.addColorStop(0.08, 'rgba(255,255,255,0.55)');
    shine.addColorStop(0.16, 'rgba(255,255,255,0)');
    shine.addColorStop(0.5, 'rgba(255,255,255,0)');
    shine.addColorStop(0.58, 'rgba(255,255,255,0.35)');
    shine.addColorStop(0.66, 'rgba(255,255,255,0)');
    ctx.beginPath();
    ctx.arc(m, m, m * 0.96, 0, Math.PI * 2);
    ctx.fillStyle = shine;
    ctx.fill();
    ctx.beginPath();
    ctx.arc(m, m, m * 0.34, 0, Math.PI * 2);
    ctx.fillStyle = '#ff3b2f';
    ctx.fill();
    ctx.beginPath();
    ctx.arc(m, m, m * 0.2, 0, Math.PI * 2);
    ctx.fillStyle = '#ff8a6a';
    ctx.fill();
  }
  ctx.beginPath();
  ctx.arc(m, m, m * 0.05, 0, Math.PI * 2);
  ctx.fillStyle = '#000';
  ctx.fill();
  return c;
}

// Grand titre en ASCII : le texte est écrit en gros puis converti en caractères (une ligne par entrée)
export function asciiTitle(canvas, lines, cell = 4) {
  const big = document.createElement('canvas');
  const longest = Math.max(...lines.map((l) => l.length));
  big.width = longest * 62 + 40;
  big.height = lines.length * 100 + 20;
  const ctx = big.getContext('2d');
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, big.width, big.height);
  ctx.fillStyle = '#fff';
  ctx.font = `bold 104px ${FONT}`;
  ctx.textBaseline = 'middle';
  lines.forEach((line, i) => ctx.fillText(line, 20, 60 + i * 100));
  canvas.style.aspectRatio = `${big.width} / ${big.height}`;
  asciiView(canvas, { cell, glow: 0.7 }).set(big);
}

// Texte qui se décode lettre par lettre (comme « play() » dans l'intro). Ne refait rien si le texte est le même.
const typing = new WeakMap();
export function typeText(el, text) {
  if (el.dataset.text === text) return;
  el.dataset.text = text;
  cancelAnimationFrame(typing.get(el));
  if (reduced() || !text) {
    el.textContent = text;
    return;
  }
  const start = performance.now(), duration = Math.min(900, 150 + text.length * 35);
  const frame = (now) => {
    const p = (now - start) / duration;
    el.textContent = p >= 1 ? text : scramble(text, p);
    if (p < 1) typing.set(el, requestAnimationFrame(frame));
  };
  typing.set(el, requestAnimationFrame(frame));
}

// Barre ASCII [=====>-----] qui remplit la largeur de `el`
const bars = new WeakMap();
function charWidth(el) {
  const probe = document.createElement('span');
  probe.textContent = 'M'.repeat(20);
  probe.style.cssText = 'position:absolute;visibility:hidden;white-space:pre';
  el.append(probe);
  const width = probe.getBoundingClientRect().width / 20;
  probe.remove();
  return width || 8;
}
export function asciiBar(el, frac) {
  let bar = bars.get(el);
  if (!bar) {
    const parts = ['open', 'done', 'head', 'rest', 'close'].map((name) => {
      const span = document.createElement('span');
      span.className = 'b-' + name;
      return span;
    });
    parts[0].textContent = '[';
    parts[4].textContent = ']';
    el.replaceChildren(...parts);
    bar = { parts, frac: 0, cw: charWidth(el) };
    bars.set(el, bar);
    new ResizeObserver(() => asciiBar(el, bar.frac)).observe(el);
  }
  bar.frac = frac;
  const cols = Math.max(4, Math.floor(el.clientWidth / bar.cw));
  const { done, head, rest } = barParts(frac, cols);
  bar.parts[1].textContent = done;
  bar.parts[2].textContent = head;
  bar.parts[3].textContent = rest;
}
