// Thèmes de saison et d'événement : un décor animé en caractères ASCII (comme l'intro), choisi selon la date.
// Pour en ajouter un : une entrée dans THEMES + une date dans seasonFor.
// glyphs : symboles dessinés ; colors : leurs couleurs (sans effet sur les emojis) ; motion : fall (tombe),
// rise (monte), fly (traverse), firefly (luciole) ; speed et size : [min, max] ; tint : lueur en haut de l'écran.
export const THEMES = {
  'nouvel-an': { label: 'nouvel an', glyphs: ['*', '+', 'x', '.', 'o'], colors: ['#ffd700', '#ff4d6d', '#4dd2ff', '#b388ff', '#7dff9a'], motion: 'fall', count: 70, speed: [60, 140], size: [10, 16], spin: true, tint: '#ffd700' },
  noel: { label: 'noël', glyphs: ['*', '+', '.', 'x'], colors: ['#ffffff', '#e8f4ff'], motion: 'fall', count: 60, speed: [25, 70], size: [10, 20], spin: true, tint: '#ff4d4d' },
  hiver: { label: 'hiver', glyphs: ['*', '+', '.', 'x'], colors: ['#ffffff', '#dff1ff'], motion: 'fall', count: 55, speed: [20, 60], size: [10, 20], spin: true, tint: '#9fd8ff' },
  'saint-valentin': { label: 'saint-valentin', glyphs: ['<3', '♥'], colors: ['#ff4d8d', '#ff8fb8', '#ff2a5f'], motion: 'rise', count: 30, speed: [25, 55], size: [14, 24], spin: false, tint: '#ff6fa8' },
  printemps: { label: 'printemps', glyphs: ['@', '*', 'o', '.'], colors: ['#ffc1dc', '#ffe0ef'], motion: 'fall', count: 30, speed: [20, 50], size: [12, 20], spin: true, tint: '#ffb7d5' },
  'fete-musique': { label: 'fête de la musique', glyphs: ['♪', '♫', '♪', '#'], colors: ['#b388ff', '#ff7ab6', '#7ad7ff', '#ffd36b'], motion: 'rise', count: 35, speed: [30, 70], size: [16, 28], spin: false, tint: '#b388ff' },
  ete: { label: 'été (lucioles)', glyphs: ['.', '*', 'o'], colors: ['#fff27a', '#ffd36b'], motion: 'firefly', count: 35, speed: [10, 30], size: [10, 16], spin: false, tint: '#ffd36b' },
  automne: { label: 'automne', glyphs: ['%', '&', '@', '*'], colors: ['#ff9a3c', '#d9622b', '#ffc15e'], motion: 'fall', count: 26, speed: [30, 70], size: [14, 22], spin: true, tint: '#ff9a3c' },
  halloween: { label: 'halloween', glyphs: ['^v^', '/^v^\\'], colors: ['#ff8c1a'], motion: 'fly', count: 12, speed: [60, 130], size: [14, 22], spin: false, tint: '#ff8c1a' },
};

// Thème du jour : les événements passent avant les saisons.
export function seasonFor(date) {
  const month = date.getMonth() + 1, monthDay = month * 100 + date.getDate();
  if (monthDay >= 1231 || monthDay <= 102) return 'nouvel-an';
  if (month === 12) return 'noel';
  if (monthDay >= 210 && monthDay <= 214) return 'saint-valentin';
  if (monthDay >= 1025 && monthDay <= 1031) return 'halloween';
  if (monthDay === 621) return 'fete-musique';
  if (month <= 2) return 'hiver';
  if (month <= 5) return 'printemps';
  if (month <= 8) return 'ete';
  return 'automne';
}

const pick = (list, rand) => list[Math.floor(rand() * list.length)];
const between = ([min, max], rand) => min + rand() * (max - min);

export function createDecor(theme, w, h, rand = Math.random) {
  return Array.from({ length: theme.count }, () => ({
    x: rand() * w, y: rand() * h, v: between(theme.speed, rand), size: between(theme.size, rand),
    glyph: pick(theme.glyphs, rand), color: pick(theme.colors, rand),
    phase: rand() * Math.PI * 2, angle: rand() * Math.PI * 2, spin: theme.spin ? (rand() - 0.5) * 2 : 0,
  }));
}

// Avance le décor de dt secondes (t = temps total) ; ce qui sort de l'écran revient de l'autre côté.
export function stepDecor(flakes, theme, dt, w, h, t) {
  const margin = 30;
  const wrap = (v, size) => (v > size + margin ? -margin : v < -margin ? size + margin : v);
  return flakes.map((f) => {
    let { x, y } = f;
    if (theme.motion === 'fall') { y += f.v * dt; x += Math.sin(t * 0.8 + f.phase) * 20 * dt; }
    else if (theme.motion === 'rise') { y -= f.v * dt; x += Math.sin(t + f.phase) * 25 * dt; }
    else if (theme.motion === 'fly') { x += f.v * dt; y += Math.sin(t * 3 + f.phase) * 40 * dt; }
    else { x += Math.cos(t * 0.5 + f.phase) * f.v * dt; y += Math.sin(t * 0.7 + f.phase * 2) * f.v * dt; }
    return { ...f, x: wrap(x, w), y: wrap(y, h), angle: f.angle + f.spin * dt };
  });
}

// Lance (ou arrête si name est inconnu, ex. « aucun ») le décor animé sur le canvas.
let running = null;
export function setDecor(canvas, name) {
  if (running) cancelAnimationFrame(running.raf);
  running = null;
  const ctx = canvas.getContext('2d');
  ctx.clearRect(0, 0, canvas.width, canvas.height);
  const theme = THEMES[name];
  if (!theme || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  const current = { raf: 0 };
  let flakes = null, before = performance.now();
  const frame = (now) => {
    current.raf = requestAnimationFrame(frame);
    const dpr = devicePixelRatio || 1, w = canvas.clientWidth, h = canvas.clientHeight;
    if (!w || !h) { before = now; return; } // décor caché (mode Focus) : on attend qu'il réapparaisse
    if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
    }
    const dt = Math.min(0.1, Math.max(0, (now - before) / 1000));
    before = now;
    flakes = stepDecor(flakes ?? createDecor(theme, w, h), theme, dt, w, h, now / 1000);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);
    const glow = ctx.createLinearGradient(0, 0, 0, h * 0.45);
    glow.addColorStop(0, theme.tint + '2e');
    glow.addColorStop(1, theme.tint + '00');
    ctx.globalAlpha = 1;
    ctx.fillStyle = glow;
    ctx.fillRect(0, 0, w, h * 0.45);
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    for (const f of flakes) {
      ctx.globalAlpha = theme.motion === 'firefly' ? 0.25 + 0.75 * Math.abs(Math.sin(now / 700 + f.phase)) : 0.85;
      ctx.fillStyle = f.color;
      ctx.font = `bold ${Math.round(f.size)}px Consolas, "Cascadia Mono", "Lucida Console", monospace`;
      ctx.shadowColor = f.color; // petite lueur, comme les caractères de l'intro
      ctx.shadowBlur = 6;
      ctx.save();
      ctx.translate(f.x, f.y);
      ctx.rotate(f.angle);
      ctx.fillText(f.glyph, 0, 0);
      ctx.restore();
    }
  };
  current.raf = requestAnimationFrame(frame);
  running = current;
}
