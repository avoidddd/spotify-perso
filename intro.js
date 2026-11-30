// Intro du chevalier (galop, cabrage, épée, étoile) jouée par-dessus la page à l'ouverture,
// puis le flash blanc s'efface sur le site. Clic ou touche : passer l'intro.
// Images : ~/tools/ascii-art/launch/knight.py --record (30 par seconde), copiées dans intro/.
// Pas d'intro au retour de la connexion Spotify (?code=…) ni si le système demande moins d'animations.
const FRAMES = 138;
const FPS = 30;
const FLASH_START = 3.73; // moment du flash blanc dans knight.py : les bords de l'écran blanchissent avec lui
const FLASH_END = 4.33;
const FADE_MS = 700;
const LOAD_LIMIT_MS = 4000; // images normally load in well under a second from the local server

function smooth(a, b, x) {
  const k = Math.min(Math.max((x - a) / (b - a), 0), 1);
  return k * k * (3 - 2 * k);
}

function playIntro() {
  const params = new URLSearchParams(location.search);
  if (params.has('code') || params.has('error')) return;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;

  const layer = document.createElement('div');
  layer.style.cssText = `position:fixed;inset:0;z-index:9999;background:#000;cursor:pointer;transition:opacity ${FADE_MS}ms`;
  const canvas = document.createElement('canvas');
  canvas.width = 960;
  canvas.height = 760;
  canvas.style.cssText = 'width:100%;height:100%;object-fit:contain;display:block';
  layer.append(canvas);
  document.body.append(layer);
  const ctx = canvas.getContext('2d');

  let done = false;
  const finish = () => {
    if (done) return;
    done = true;
    removeEventListener('keydown', skipKey, true);
    layer.style.background = '#fff';
    layer.style.opacity = '0';
    setTimeout(() => layer.remove(), FADE_MS);
  };
  // the key that skips the intro must not also reach the player shortcuts (Espace = pause, etc.)
  const skipKey = (e) => {
    e.preventDefault();
    e.stopImmediatePropagation();
    finish();
  };
  layer.addEventListener('click', finish);
  addEventListener('keydown', skipKey, true);

  const imgs = Array.from({ length: FRAMES }, (_, i) => {
    const img = new Image();
    img.src = `intro/${String(i).padStart(3, '0')}.jpg`;
    return img;
  });
  // safety net: whatever happens (slow load, error), the site never stays hidden behind the intro
  setTimeout(finish, LOAD_LIMIT_MS + (FRAMES / FPS) * 1000);
  Promise.all(imgs.map((img) => img.decode())).then(() => {
    const start = performance.now();
    const tick = (now) => {
      if (done) return;
      try {
        // the first frame's timestamp can be a hair before `start`: clamp to 0
        const t = Math.max(0, (now - start) / 1000);
        const i = Math.floor(t * FPS);
        if (i >= FRAMES) return finish();
        ctx.drawImage(imgs[i], 0, 0);
        const v = Math.round(255 * smooth(FLASH_START, FLASH_END, t));
        layer.style.background = `rgb(${v},${v},${v})`;
        requestAnimationFrame(tick);
      } catch (err) {
        console.warn('Intro interrompue :', err);
        finish();
      }
    };
    requestAnimationFrame(tick);
  }, (err) => {
    console.warn('Intro ignorée : images introuvables dans intro/', err);
    done = true;
    removeEventListener('keydown', skipKey, true);
    layer.remove();
  });
}

playIntro();
