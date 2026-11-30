// Lancer : node lib.test.js
import assert from 'node:assert/strict';
import { randomString, challengeFrom, paletteFromPixels, hueAt, smooth, stretch, nextBars, nextTrigger, burst, stepParticles, mixRadio, formatTime, RAMP, GLITCH, charFor, levels, barParts, scramble } from './lib.js';
import { THEMES, seasonFor, createDecor, stepDecor } from './saisons.js';

// Exemple officiel de la norme PKCE (RFC 7636, annexe B)
assert.equal(
  await challengeFrom('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
  'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
);
const v = randomString();
assert.match(v, /^[A-Za-z0-9_-]{64}$/);
assert.notEqual(v, randomString());

// Palette de la pochette
const px = (...colors) => new Uint8ClampedArray(colors.flatMap((c) => [...c, 255]));
const red = [255, 0, 0], blue = [0, 0, 255], green = [0, 200, 0], grey = [128, 128, 128];
assert.deepEqual(paletteFromPixels(px(red, red, red, blue, blue, green)), [5, 245, 125]); // plus présente d'abord
assert.deepEqual(paletteFromPixels(px(red)), [5, 45, 85]); // une seule couleur : + 2 teintes voisines
assert.equal(paletteFromPixels(px(grey, [0, 0, 0], [255, 255, 255])), null); // noir et blanc : pas de couleur
assert.equal(paletteFromPixels(px(...Array(100).fill(red), blue))[1], 45); // couleur trop rare (1 %) ignorée

assert.equal(hueAt([0, 120, 240], 0), 0);
assert.equal(hueAt([0, 120, 240], 0.5), 120);
assert.equal(hueAt([0, 120, 240], 1), 240);
assert.equal(hueAt([350, 10, 10], 0.25), 0); // passe par 0°, pas par 180°

// Lissage indépendant de la vitesse de l'écran
assert.ok(Math.abs(smooth(0, 1, 0.1, 100, 100) - (1 - Math.exp(-1))) < 1e-9);
let at60 = 0, at144 = 0;
for (let i = 0; i < 60; i++) at60 = smooth(at60, 1, 1 / 60, 200, 200);
for (let i = 0; i < 144; i++) at144 = smooth(at144, 1, 1 / 144, 200, 200);
assert.ok(Math.abs(at60 - at144) < 1e-9, '60 Hz et 144 Hz donnent le même mouvement');
assert.ok(smooth(1, 0, 0.05, 10, 500) > 0.9, 'descente plus lente que la montée');

// Contraste auto : un son faible qui varie bouge autant qu'un son fort
const dt = 1 / 60;
const swing = (base) => [base, base + 0.2, base, base + 0.2].reduce((s, x) => stretch(s, x, dt), { lo: 1, hi: 0 });
assert.ok(Math.abs(swing(0.2).level - swing(0.6).level) < 0.01);
assert.ok(swing(0.6).level > 0.9, 'le haut de la plage donne ~1');
assert.equal([0.5, 0.5, 0.5].reduce((s, x) => stretch(s, x, dt), { lo: 1, hi: 0 }).level, 0); // son constant : 0

// Barres
const empty = { bars: [], peak: 0 };
assert.deepEqual(nextBars(empty, [0, 0, 0], dt).bars, [0, 0, 0]); // silence : barres vides
let lit = empty;
for (let i = 0; i < 30; i++) lit = nextBars(lit, [0.8, 0.2, 0.5], dt);
assert.ok(lit.bars[0] > 0.99 && lit.bars[1] === 0 && lit.bars[2] > 0.2 && lit.bars[2] < 0.6, lit.bars);
assert.ok(nextBars(empty, [0.8], dt).bars[0] < 0.6, 'monte en douceur, pas d\'un coup');
assert.ok(Math.abs(nextBars(lit, [0, 0, 0], dt).bars[0] - (lit.bars[0] - 0.04)) < 1e-9, 'retombe doucement');

// Déclencheur : une gerbe par coup, même quand l'effet ne redescend jamais très bas entre deux coups
const fires = (hits) => hits.reduce((acc, h) => {
  const next = nextTrigger(acc.state, h);
  return { state: next, count: acc.count + (next.fire ? 1 : 0) };
}, { state: { armed: true, top: 0 }, count: 0 }).count;
assert.equal(fires([0.2, 0.7, 0.8, 0.6, 0.4, 0.35, 0.7, 0.8, 0.5, 0.35, 0.72]), 3); // 3 coups (creux à 0,35)
assert.equal(fires([0.7, 0.75, 0.8, 0.78, 0.8]), 1); // effet qui reste haut : une seule gerbe
assert.equal(fires([0.1, 0.3, 0.5, 0.2]), 0); // jamais assez fort
assert.equal(fires([0.6, 0.9, 0.6, 0.58, 0.56]), 1); // la fin d'un coup ne relance pas de gerbe

// Particules : partent du bord de la pochette, vers l'extérieur, puis s'éteignent
let seed = 1;
const rand = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
const sparks = burst(10, { x: 0, y: 0, radius: 100 }, [10, 20], rand);
assert.equal(sparks.length, 10);
assert.ok(sparks.every((p) => Math.abs(Math.hypot(p.x, p.y) - 100) < 1e-9 && [10, 20].includes(p.hue)));
const moved = stepParticles(sparks, 0.1);
assert.ok(moved.every((p, i) => Math.hypot(p.x, p.y) > Math.hypot(sparks[i].x, sparks[i].y)), 's\'éloignent');
assert.deepEqual(stepParticles(sparks, 2), []); // toutes éteintes après 2 s
assert.equal(sparks[0].life, sparks[0].maxLife, 'pas de modification de la liste d\'origine');

// Thème selon la date
const day = (m, d) => seasonFor(new Date(2026, m - 1, d));
assert.equal(day(11, 30), 'automne');
assert.equal(day(12, 1), 'noel');
assert.equal(day(12, 31), 'nouvel-an');
assert.equal(day(1, 1), 'nouvel-an');
assert.equal(day(1, 3), 'hiver');
assert.equal(day(2, 14), 'saint-valentin');
assert.equal(day(3, 1), 'printemps');
assert.equal(day(6, 21), 'fete-musique');
assert.equal(day(7, 1), 'ete');
assert.equal(day(10, 31), 'halloween');
assert.equal(day(10, 24), 'automne');
for (const m of [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]) assert.ok(THEMES[day(m, 15)], 'chaque mois a un thème');

// Décor : reste dans l'écran (avec une marge) et avance dans le bon sens
for (const [name, theme] of Object.entries(THEMES)) {
  let flakes = createDecor(theme, 800, 600, rand);
  assert.equal(flakes.length, theme.count, name);
  for (let i = 0; i < 600; i++) flakes = stepDecor(flakes, theme, 1 / 60, 800, 600, i / 60);
  assert.ok(flakes.every((f) => f.x >= -30 && f.x <= 830 && f.y >= -30 && f.y <= 630), name + ' reste à l\'écran');
}
const snow = createDecor(THEMES.hiver, 800, 600, rand).map((f) => ({ ...f, y: 100 }));
assert.ok(stepDecor(snow, THEMES.hiver, 0.5, 800, 600, 0).every((f) => f.y > 100), 'la neige tombe');
const hearts = createDecor(THEMES['saint-valentin'], 800, 600, rand).map((f) => ({ ...f, y: 300 }));
assert.ok(stepDecor(hearts, THEMES['saint-valentin'], 0.5, 800, 600, 0).every((f) => f.y < 300), 'les cœurs montent');

// ASCII
assert.equal(charFor(0), ' ');
assert.equal(charFor(1), '@');
assert.equal(charFor(0.5), RAMP[6]);
assert.equal(charFor(0.95, 'ABC', 4), 'B'); // case très claire : lettre du titre
assert.equal(charFor(0.95), '@'); // sans titre : le dégradé normal
assert.deepEqual(levels([0.4, 0.5, 0.6]).map((v) => Math.round(v * 10)), [0, 5, 10]); // étiré sur 0..1
assert.ok(levels([0.5, 0.5, 0.5]).every((v) => v >= 0 && v <= 1)); // image unie : pas de division par 0
for (const [frac, cols] of [[0, 12], [0.5, 12], [1, 12], [0.3, 3], [2, 20], [-1, 20]]) {
  const { done, head, rest } = barParts(frac, cols);
  assert.equal((done + head + rest).length, cols - 2, `barre ${frac} ${cols} : toujours la même largeur`);
}
assert.deepEqual(barParts(0.5, 12), { done: '=====', head: '>', rest: '----' });
assert.deepEqual(barParts(1, 12), { done: '==========', head: '', rest: '' });
assert.equal(scramble('play()', 1), 'play()');
assert.equal(scramble('ab cd', 0).length, 5);
assert.equal(scramble('ab cd', 0)[2], ' '); // les espaces restent des espaces
assert.ok(scramble('abcdef', 0.5).startsWith('abc'));
assert.ok([...scramble('abcdef', 0, () => 0.99).slice(0)].every((c) => GLITCH.includes(c)));

// Radio : titre choisi d'abord, 2 du genre pour 1 de l'artiste, pas de doublon ni de 2e version
const song = (id, name, artist = 'A') => ({ uri: 'spotify:track:' + id, name, artists: [{ name: artist }] });
const seedSong = song('s', 'Seed');
const radio = mixRadio(
  seedSong,
  [song('s', 'Seed'), song('a1', 'Autre'), song('a2', 'Seed - Remastered 2011'), song('a3', 'Troisième')],
  [[song('g1', 'Pop 1', 'B'), song('g2', 'Pop 2', 'C')], [song('h1', 'Dance 1', 'D'), song('g1', 'Pop 1', 'B')]],
);
// g1 h1 [s doublon] g2 [g1 doublon] a1 [a2 = 2e version de Seed] a3
assert.deepEqual(radio.map((t) => t.uri.split(':')[2]), ['s', 'g1', 'h1', 'g2', 'a1', 'a3']);
assert.equal(mixRadio(seedSong, [], [], 30).length, 1); // rien trouvé : juste le titre choisi
assert.equal(mixRadio(seedSong, Array.from({ length: 50 }, (_, i) => song('x' + i, 'T' + i)), [], 30).length, 30);

assert.equal(formatTime(0), '0:00');
assert.equal(formatTime(65_400), '1:05');
assert.equal(formatTime(-5), '0:00');

console.log('OK : tous les tests passent');
