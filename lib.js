// Fonctions pures, testées par lib.test.js (node lib.test.js)

const base64url = (bytes) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

// Connexion PKCE : un secret aléatoire (verifier) et son empreinte SHA-256 (challenge)
export const randomString = () => base64url(crypto.getRandomValues(new Uint8Array(48)));

export async function challengeFrom(verifier) {
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
  return base64url(new Uint8Array(hash));
}

const hueDistance = (a, b) => Math.abs(((a - b + 540) % 360) - 180);

// Les 3 teintes principales d'une pochette (pixels RGBA), de la plus présente à la moins présente.
// Pixels vifs prioritaires ; gris/noir/blanc ignorés. null si la pochette est sans couleur.
// Une pochette d'une seule couleur donne cette couleur + 2 teintes voisines.
export function paletteFromPixels(data) {
  const bins = new Array(36).fill(0); // 36 tranches de 10°
  for (let i = 0; i < data.length; i += 4) {
    const r = data[i] / 255, g = data[i + 1] / 255, b = data[i + 2] / 255;
    const max = Math.max(r, g, b), chroma = max - Math.min(r, g, b);
    if (chroma < 0.08) continue;
    const sector = max === r ? (g - b) / chroma : max === g ? (b - r) / chroma + 2 : (r - g) / chroma + 4;
    bins[Math.floor((((sector * 60) % 360) + 360) % 360 / 10)] += chroma * max;
  }
  const top = Math.max(...bins);
  if (top === 0) return null;
  const hues = [];
  for (const [weight, i] of bins.map((w, i) => [w, i]).sort((a, b) => b[0] - a[0])) {
    if (weight < top * 0.05 || hues.length === 3) break;
    const hue = i * 10 + 5;
    if (hues.every((h) => hueDistance(h, hue) >= 40)) hues.push(hue);
  }
  while (hues.length < 3) hues.push((hues[0] + 40 * hues.length) % 360);
  return hues;
}

// Teinte à la position t (0..1) le long de la palette, par le chemin le plus court sur le cercle.
export function hueAt(hues, t) {
  const pos = Math.min(Math.max(t, 0), 1) * (hues.length - 1);
  const i = Math.min(Math.floor(pos), hues.length - 2);
  const delta = ((hues[i + 1] - hues[i] + 540) % 360) - 180;
  return Math.round((hues[i] + delta * (pos - i) + 360) % 360);
}

// Lissage : rejoint la cible en ~attackMs quand elle monte, ~releaseMs quand elle descend,
// quelle que soit la vitesse de l'écran (dt en secondes depuis l'image précédente).
export function smooth(current, target, dt, attackMs, releaseMs) {
  const tau = (target > current ? attackMs : releaseMs) / 1000;
  return current + (target - current) * (1 - Math.exp(-dt / tau));
}

// Contraste auto : ramène un niveau 0..1 à sa plage récente, pour que ça bouge fort même à faible volume.
// Départ : { lo: 1, hi: 0 }.
export function stretch({ lo, hi }, v, dt) {
  const drift = 0.18 * dt; // la plage se resserre de 0,18 par seconde
  const newLo = Math.min(v, lo + drift);
  const newHi = Math.max(v, hi - drift);
  return { lo: newLo, hi: newHi, level: (v - newLo) / Math.max(newHi - newLo, 0.15) };
}

// Barres du spectre : montent vite mais en douceur, retombent en ~0,4 s ; échelle calée sur le pic récent.
// Départ : { bars: [], peak: 0 }.
export function nextBars({ bars, peak }, values, dt) {
  const newPeak = Math.max(0, ...values, peak - 0.12 * dt);
  const floor = Math.max(newPeak - 0.45, 0.05); // on montre les ~27 dB sous le pic
  return {
    peak: newPeak,
    bars: values.map((v, i) => {
      const target = Math.min(1, Math.max(0, (v - floor) / 0.45));
      const before = bars[i] ?? 0;
      return target > before ? smooth(before, target, dt, 30, 30) : Math.max(target, before - 2.4 * dt);
    }),
  };
}

// Une gerbe par coup de basse : on tire quand l'effet dépasse 0,55, puis on attend qu'il retombe
// nettement (sous 0,5 et 0,25 sous son sommet) avant de pouvoir retirer. Départ : { armed: true, top: 0 }.
export function nextTrigger({ armed, top }, hit) {
  if (armed && hit > 0.55) return { armed: false, top: hit, fire: true };
  const newTop = Math.max(top, hit);
  return { armed: armed || (hit < 0.5 && hit < newTop - 0.25), top: newTop, fire: false };
}

// Particules du mode Musique : une gerbe qui part du bord de la pochette, chaque grain d'une couleur de la palette.
export function burst(count, { x, y, radius }, hues, rand = Math.random) {
  return Array.from({ length: count }, () => {
    const angle = rand() * Math.PI * 2, speed = 180 + rand() * 320, life = 0.7 + rand() * 0.7;
    return {
      x: x + Math.cos(angle) * radius, y: y + Math.sin(angle) * radius,
      vx: Math.cos(angle) * speed, vy: Math.sin(angle) * speed,
      life, maxLife: life, size: 1.5 + rand() * 3.5, hue: hues[Math.floor(rand() * hues.length)],
    };
  });
}

// Fait avancer les particules de dt secondes (freinage + légère gravité) et retire celles qui sont éteintes.
export function stepParticles(list, dt) {
  const drag = Math.exp(-1.8 * dt);
  return list
    .map((p) => ({ ...p, x: p.x + p.vx * dt, y: p.y + p.vy * dt, vx: p.vx * drag, vy: p.vy * drag + 60 * dt, life: p.life - dt }))
    .filter((p) => p.life > 0);
}

// ---------- ASCII (même style que l'intro du chevalier) ----------
export const RAMP = ' .:;=+*xo%#&@'; // du plus sombre au plus clair, comme l'intro
export const GLITCH = '01<>{}[]#$%&*+=?!~';

// Caractère d'une case selon sa luminosité 0..1. Comme dans l'intro, les cases les plus claires
// prennent les lettres d'un message (ici le titre en cours), lues de gauche à droite.
export function charFor(lum, msg = '', index = 0) {
  if (msg && lum > 0.82) return msg[index % msg.length];
  return RAMP[Math.min(RAMP.length - 1, Math.max(0, Math.floor(lum * RAMP.length)))];
}

// Contraste auto d'une liste de luminosités : 4 % les plus sombres -> 0, 4 % les plus claires -> 1.
export function levels(lums) {
  const sorted = [...lums].sort((a, b) => a - b);
  const lo = sorted[Math.floor(sorted.length * 0.04)] ?? 0;
  const hi = sorted[Math.ceil(sorted.length * 0.96) - 1] ?? 1;
  const span = Math.max(hi - lo, 0.2); // image presque unie : on n'exagère pas le bruit
  return lums.map((v) => Math.min(1, Math.max(0, (v - lo) / span)));
}

// Barre ASCII de `cols` caractères entre crochets : [=====>-----]. Renvoie les 3 morceaux pour les colorer.
export function barParts(frac, cols) {
  const inner = Math.max(1, cols - 2);
  const filled = Math.round(Math.min(1, Math.max(0, frac)) * inner);
  const head = filled < inner ? '>' : '';
  return { done: '='.repeat(filled), head, rest: '-'.repeat(inner - filled - head.length) };
}

// Texte qui se « décode » comme dans l'intro : la partie déjà révélée, puis des caractères au hasard.
export function scramble(text, progress, rand = Math.random) {
  const shown = Math.floor(Math.min(1, Math.max(0, progress)) * text.length);
  let out = text.slice(0, shown);
  for (let i = shown; i < text.length; i++) out += text[i] === ' ' ? ' ' : GLITCH[Math.floor(rand() * GLITCH.length)];
  return out;
}

// 📻 Radio : le titre choisi, puis 2 titres du même genre pour 1 du même artiste.
// genreLists : une liste par genre, mélangées tour à tour. Sans doublon, ni deux versions du même
// morceau (« Titre - Remastered » ou « Titre (Live) » = « Titre »).
export function mixRadio(seed, artistTracks, genreLists, max = 30) {
  const longest = Math.max(0, ...genreLists.map((l) => l.length));
  const genres = [];
  for (let i = 0; i < longest; i++) for (const list of genreLists) if (list[i]) genres.push(list[i]);
  const order = [];
  for (let g = 0, a = 0; g < genres.length || a < artistTracks.length;) {
    if (g < genres.length) order.push(genres[g++]);
    if (g < genres.length) order.push(genres[g++]);
    if (a < artistTracks.length) order.push(artistTracks[a++]);
  }
  const seen = new Set();
  const isNew = (t) => {
    const song = `${t.name.toLowerCase().replace(/\s*[-(].*$/, '')}|${t.artists?.[0]?.name.toLowerCase()}`;
    if (seen.has(t.uri) || seen.has(song)) return false;
    seen.add(t.uri).add(song);
    return true;
  };
  return [seed, ...order].filter(isNew).slice(0, max);
}

export function formatTime(ms) {
  const s = Math.floor(Math.max(0, ms) / 1000);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}
