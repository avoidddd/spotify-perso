import { randomString, challengeFrom, paletteFromPixels, hueAt, smooth, stretch, nextBars, nextTrigger, burst, stepParticles, mixRadio, formatTime, RAMP } from './lib.js';
import { FONT, asciiView, vinylImage, asciiTitle, typeText, asciiBar } from './ascii.js';
import { THEMES, seasonFor, setDecor } from './saisons.js';

// Spotify refuse "localhost" : on passe toujours par 127.0.0.1
if (location.hostname === 'localhost') location.replace(location.href.replace('localhost', '127.0.0.1'));
// Dossier de la page : http://127.0.0.1:8899/ chez toi, ou https://…github.io/spotify-perso/ en ligne
const REDIRECT_URI = location.origin + location.pathname.replace(/[^/]*$/, '');
const LOCAL = location.hostname === '127.0.0.1'; // le serveur du PC (mode Musique) n'existe qu'en local
// streaming + user-read-email + user-read-private : exigés par le Web Playback SDK
// user-library-modify : bouton ❤ ; user-read-recently-played : « Récemment écoutés »
const SCOPES = 'streaming user-read-email user-read-private user-modify-playback-state user-read-playback-state playlist-read-private playlist-read-collaborative user-library-read user-library-modify user-read-recently-played';
const REPEAT = ['off', 'context', 'track'];

const $ = (id) => document.getElementById(id);
let player = null, deviceId = null, last = null, seeking = false, coverUrl = null, refreshing = null;

// ---------- Messages ----------
const say = (text) => { $('status').textContent = text; };
const fail = (err) => say('⚠ ' + (err?.message || err));

// ---------- Connexion Spotify (Authorization Code + PKCE, aucun secret dans la page) ----------
async function login() {
  const verifier = randomString(), state = randomString();
  sessionStorage.setItem('verifier', verifier);
  sessionStorage.setItem('state', state);
  location.href = 'https://accounts.spotify.com/authorize?' + new URLSearchParams({
    response_type: 'code', client_id: localStorage.getItem('clientId'), scope: SCOPES,
    redirect_uri: REDIRECT_URI, state, code_challenge_method: 'S256', code_challenge: await challengeFrom(verifier),
  });
}

async function requestToken(params) {
  const res = await fetch('https://accounts.spotify.com/api/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ client_id: localStorage.getItem('clientId'), ...params }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw Object.assign(new Error(data.error_description || data.error || 'connexion refusée'), { refused: true });
  const old = JSON.parse(localStorage.getItem('tokens') || '{}');
  localStorage.setItem('tokens', JSON.stringify({
    access: data.access_token,
    refresh: data.refresh_token || old.refresh,
    expires: Date.now() + (data.expires_in - 60) * 1000,
    scope: data.scope ?? old.scope,
  }));
  return data.access_token;
}

// Une connexion faite avant l'ajout d'une fonction n'a pas toutes les autorisations : il faut se reconnecter
function hasAllScopes() {
  const granted = (JSON.parse(localStorage.getItem('tokens') || '{}').scope || '').split(' ');
  return SCOPES.split(' ').every((s) => granted.includes(s));
}

async function getToken() {
  const t = JSON.parse(localStorage.getItem('tokens') || 'null');
  if (!t) throw new Error('Pas connecté');
  if (Date.now() < t.expires) return t.access;
  // un seul renouvellement à la fois : Spotify invalide l'ancien jeton de renouvellement
  refreshing ??= requestToken({ grant_type: 'refresh_token', refresh_token: t.refresh })
    .catch((err) => { if (err.refused) logout('Connexion expirée, reconnecte-toi.'); throw err; }) // coupure réseau : on garde la connexion
    .finally(() => { refreshing = null; });
  return refreshing;
}

function logout(message = '') {
  localStorage.removeItem('tokens');
  player?.disconnect();
  showSetup();
  say(message);
}

async function api(path, options = {}) {
  const res = await fetch('https://api.spotify.com/v1' + path, {
    ...options,
    headers: { Authorization: 'Bearer ' + await getToken(), 'Content-Type': 'application/json' },
  });
  const text = await res.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { /* réponse non JSON (erreur serveur) : on affiche le code */ }
  if (!res.ok) throw Object.assign(new Error(data?.error?.message || 'Erreur Spotify ' + res.status), { status: res.status });
  return data;
}

// ---------- Lecteur (Web Playback SDK : Premium obligatoire) ----------
// Le SDK a besoin de la protection Widevine : absente sur iPhone et dans Safari -> mode télécommande
async function canPlayHere() {
  try {
    await navigator.requestMediaKeySystemAccess('com.widevine.alpha', [{
      initDataTypes: ['cenc'], audioCapabilities: [{ contentType: 'audio/mp4; codecs="mp4a.40.2"' }],
    }]);
    return true;
  } catch {
    return false;
  }
}

async function startPlayer() {
  if (!(await canPlayHere())) return startRemote();
  window.onSpotifyWebPlaybackSDKReady = () => {
    player = new Spotify.Player({
      name: 'Spotify Perso',
      getOAuthToken: (give) => getToken().then(give, fail),
      volume: $('volume').value / 100,
    });
    player.addListener('ready', ({ device_id }) => {
      deviceId = device_id;
      say('');
      // la musique qui joue ailleurs (téléphone, appli) passe ici
      const transfer = () => api('/me/player', { method: 'PUT', body: JSON.stringify({ device_ids: [device_id] }) });
      transfer().catch(() => setTimeout(() => transfer().catch(fail), 1500)); // Spotify met parfois 1 s à voir le nouvel appareil
    });
    player.addListener('not_ready', () => say('Lecteur déconnecté, recharge la page.'));
    player.addListener('player_state_changed', render);
    player.addListener('initialization_error', ({ message }) =>
      say('⚠ Ce navigateur ne peut pas lire Spotify (protection DRM). Dans Brave : active Widevine (voir LISEZMOI). ' + message));
    player.addListener('authentication_error', () => logout('Connexion refusée, reconnecte-toi.'));
    player.addListener('account_error', () => say('⚠ Spotify Premium est obligatoire pour écouter ici.'));
    player.addListener('playback_error', ({ message }) => say('⚠ Erreur de lecture : ' + message));
    player.connect();
  };
  const sdk = document.createElement('script');
  sdk.src = 'https://sdk.scdn.co/spotify-player.js';
  sdk.onerror = () => say('⚠ Impossible de charger le lecteur Spotify (connexion internet ?).');
  document.head.append(sdk);
}

async function play(body) {
  if (!deviceId && remote) deviceId = await findRemoteDevice();
  if (!deviceId) return say(remote ? '📱 Ouvre l\'appli Spotify sur ton téléphone, puis réessaie.' : 'Le lecteur démarre encore, réessaie dans 2 secondes.');
  await player.activateElement(); // autorise le son (règle des navigateurs : il faut un clic)
  await api('/me/player/play?device_id=' + deviceId, { method: 'PUT', body: JSON.stringify(body) });
  if (remote) refreshSoon();
}

// ---------- 📱 Télécommande (iPhone, Safari…) : le son sort de l'appli Spotify officielle ----------
// La page affiche ce qui joue et le pilote par l'API, comme Spotify Connect.
const REMOTE_POLL_MS = 2000;
let remote = false;

async function refreshRemote() {
  const p = await api('/me/player'); // vide (null) si rien ne joue nulle part
  if (p?.device?.id) deviceId = p.device.id;
  if (p?.item?.type !== 'track') return; // rien, ou un podcast
  render({
    position: p.progress_ms, duration: p.item.duration_ms, paused: !p.is_playing,
    shuffle: p.shuffle_state, repeat_mode: REPEAT.indexOf(p.repeat_state), track_window: { current_track: p.item },
  });
}
const refreshSoon = () => setTimeout(() => refreshRemote().catch(fail), 500); // Spotify met ~0,5 s à appliquer

async function findRemoteDevice() {
  const { devices = [] } = await api('/me/player/devices');
  return (devices.find((d) => d.is_active) ?? devices.find((d) => d.type === 'Smartphone') ?? devices[0])?.id ?? null;
}

function startRemote() {
  remote = true;
  document.body.classList.add('remote');
  const send = (method, path) => api('/me/player/' + path, { method }).then(refreshSoon);
  player = { // mêmes fonctions que le lecteur du SDK, pour que tous les boutons marchent pareil
    activateElement: async () => {},
    togglePlay: () => send('PUT', last && !last.paused ? 'pause' : 'play'),
    nextTrack: () => send('POST', 'next'),
    previousTrack: () => send('POST', 'previous'),
    seek: (ms) => send('PUT', 'seek?position_ms=' + Math.round(ms)),
    setVolume: async () => {}, // l'iPhone garde la main sur le volume (boutons du téléphone)
    disconnect: () => clearInterval(remoteTimer),
  };
  const hello = '📱 Mode télécommande : le son sort de ton appli Spotify. Ouvre-la si rien ne bouge.';
  say(hello);
  setTimeout(() => { if ($('status').textContent === hello) say(''); }, 6000); // sur téléphone il cache la liste
  refreshRemote().catch(fail);
  const remoteTimer = setInterval(() => { if (!document.hidden) refreshRemote().catch(() => {}); }, REMOTE_POLL_MS);
}

function render(state) {
  if (!state) return; // lecture passée sur un autre appareil
  const track = state.track_window.current_track;
  last = {
    position: state.position, duration: state.duration, paused: state.paused, at: performance.now(),
    uri: track.uri, shuffle: state.shuffle, repeat: state.repeat_mode,
  };
  markPlaying();
  const artists = track.artists.map((a) => a.name).join(', ');
  typeText($('title'), track.name);
  typeText($('artist'), artists);
  $('play').setAttribute('aria-label', state.paused ? 'Lecture' : 'Pause');
  $('play').classList.toggle('paused', state.paused);
  document.body.classList.toggle('playing', !state.paused); // le vinyle tourne, le bras se pose
  $('shuffle').setAttribute('aria-pressed', state.shuffle);
  $('repeat').setAttribute('aria-pressed', state.repeat_mode > 0);
  $('repeat').dataset.mode = REPEAT[state.repeat_mode];
  $('seek').max = state.duration;
  $('dur').textContent = formatTime(state.duration);
  // onglet du navigateur : titre en cours + pochette en icône
  document.title = `${state.paused ? '⏸' : '▶'} ${track.name} · ${artists}`;
  const images = [...track.album.images].sort((a, b) => (b.width || 0) - (a.width || 0));
  if (images.length) {
    setCover(images[0].url, track.name);
    $('favicon').href = images.at(-1).url;
  }
  if (track.uri !== likeUri) checkLiked(track.uri).catch(fail);
  tick();
}

// ---------- ❤ Titre en cours dans les titres likés ----------
let likeUri = null;

async function checkLiked(uri) {
  likeUri = uri;
  $('like').hidden = false;
  $('like').setAttribute('aria-pressed', 'false'); // pas l'état du titre d'avant pendant la vérification
  const [saved] = await api('/me/library/contains?uris=' + encodeURIComponent(uri));
  if (likeUri === uri) $('like').setAttribute('aria-pressed', saved);
}

async function toggleLike() {
  const uri = likeUri; // le titre peut changer pendant la requête
  if (!uri) return;
  const saved = $('like').getAttribute('aria-pressed') === 'true';
  await api('/me/library?uris=' + encodeURIComponent(uri), { method: saved ? 'DELETE' : 'PUT' });
  if (likeUri === uri) $('like').setAttribute('aria-pressed', !saved);
}

// ---------- 🔀 Aléatoire et 🔁 répétition (désactivé → toute la liste → ce titre) ----------
function needDevice() {
  if (!deviceId) throw new Error('Le lecteur démarre encore, réessaie dans 2 secondes.');
}

async function toggleShuffle() {
  needDevice();
  await api(`/me/player/shuffle?state=${!last?.shuffle}&device_id=${deviceId}`, { method: 'PUT' });
}

async function nextRepeat() {
  needDevice();
  await api(`/me/player/repeat?state=${REPEAT[((last?.repeat ?? 0) + 1) % 3]}&device_id=${deviceId}`, { method: 'PUT' });
}

// Avance la barre entre deux messages du lecteur
function tick() {
  if (!last || seeking) return;
  const position = Math.min(last.duration, last.position + (last.paused ? 0 : performance.now() - last.at));
  $('seek').value = position;
  $('pos').textContent = formatTime(position);
  asciiBar($('seek-bar'), last.duration ? position / last.duration : 0);
}

// 3 teintes de la pochette : basses, médiums, aigus (violet, rose, bleu si la pochette est en noir et blanc)
const DEFAULT_HUES = [265, 320, 200];
let paletteHues = DEFAULT_HUES;

function setPalette(hues) {
  paletteHues = hues ?? DEFAULT_HUES;
  paletteHues.forEach((h, i) => document.body.style.setProperty(`--c${i + 1}`, `hsl(${h} 75% 60%)`));
  if (hues) document.body.style.setProperty('--cover-accent', `hsl(${hues[0]} 70% 62%)`);
  else document.body.style.removeProperty('--cover-accent');
}

// Pochette et fond en ASCII (même style que l'intro) + couleurs tirées de la pochette.
// Les lettres du titre apparaissent dans les zones les plus claires de la pochette, comme dans l'intro.
const coverView = asciiView($('cover'), { cell: 6.5, glow: 0.55 });
const bgView = asciiView($('bg-ascii'), { cell: 15, glow: 0.35 });
const idleCover = vinylImage(); // en attendant un titre : un vinyle à étiquette rouge
let coverImg = null, coverMsg = ''; // pochette du titre en cours
bgView.set(idleCover);

// 💿 Mode Vinyle : la pochette devient l'étiquette d'un disque qui tourne pendant la lecture,
// et le bras de platine se pose dessus (rotation et bras en CSS : body.vinyl / body.playing)
function showCover() {
  const vinyl = document.body.classList.contains('vinyl');
  coverView.set(vinyl ? vinylImage(240, coverImg) : coverImg ?? idleCover, coverMsg);
}
function setVinyl(on) {
  document.body.classList.toggle('vinyl', on);
  $('vinyl-toggle').setAttribute('aria-pressed', on);
  localStorage.setItem('vinyl', on ? 'oui' : '');
  showCover();
}
$('vinyl-toggle').onclick = () => setVinyl(!document.body.classList.contains('vinyl'));
setVinyl(localStorage.getItem('vinyl') === 'oui');

function setCover(url, title = '') {
  if (url === coverUrl) return;
  coverUrl = url;
  const img = new Image();
  img.crossOrigin = 'anonymous';
  img.onload = () => {
    if (url !== coverUrl) return; // un autre titre est arrivé pendant le chargement
    coverImg = img;
    coverMsg = (title + ' · ').toUpperCase();
    showCover();
    bgView.set(img);
    try {
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 24;
      const ctx = canvas.getContext('2d');
      ctx.drawImage(img, 0, 0, 24, 24);
      setPalette(paletteFromPixels(ctx.getImageData(0, 0, 24, 24).data));
    } catch { /* image non lisible (CORS) : on garde les couleurs actuelles */ }
  };
  img.src = url;
}

// ---------- Bibliothèque ----------
function libraryItem(name, imageUrl, onClick, subtitle = '', icon = '♥') {
  const button = document.createElement('button');
  button.className = 'item';
  const pic = document.createElement(imageUrl ? 'img' : 'span');
  pic.className = 'pic';
  if (imageUrl) { pic.src = imageUrl; pic.alt = ''; pic.loading = 'lazy'; } else pic.textContent = icon;
  const label = document.createElement('span');
  label.textContent = name;
  if (subtitle) {
    const small = document.createElement('small');
    small.textContent = subtitle;
    label.append(small);
  }
  button.append(pic, label);
  button.onclick = () => onClick().catch(fail);
  return button;
}

// Une ligne par titre ; elle se colore quand c'est le titre en cours
function trackItem(track, onClick) {
  const subtitle = `${track.artists.map((a) => a.name).join(', ')} · ${formatTime(track.duration_ms)}`;
  const button = libraryItem(track.name, track.album?.images?.at(-1)?.url, onClick, subtitle);
  button.dataset.uri = track.uri;
  button.classList.toggle('playing', track.uri === last?.uri);
  return button;
}

function markPlaying() {
  for (const b of document.querySelectorAll('.item[data-uri]')) b.classList.toggle('playing', b.dataset.uri === last?.uri);
}

async function loadLibrary() {
  // shortcut: 50 premières playlists seulement, ajouter la pagination (champ next) si besoin
  const { items } = await api('/me/playlists?limit=50');
  $('library').replaceChildren(
    libraryItem('Titres likés', null, () => openTracks({
      name: 'Titres likés', path: '/me/tracks?limit=50',
      // shortcut: lance 100 titres à partir du clic (limite d'une requête de lecture), pas toute la liste
      playAt: (list, i) => play({ uris: list.slice(i, i + 100).map((t) => t.uri) }),
    })),
    libraryItem('Récemment écoutés', null, () => openTracks({
      name: 'Récemment écoutés', path: '/me/player/recently-played?limit=50',
      playAt: (list, i) => play({ uris: list.slice(i, i + 100).map((t) => t.uri) }),
    }), '', '↺'),
    ...items.filter(Boolean).map((p) => libraryItem(p.name, p.images?.[0]?.url, () => openTracks({
      name: p.name, image: p.images?.[0]?.url, path: `/playlists/${p.id}/items?limit=50`,
      playAt: (list, i) => play(list.length ? { context_uri: p.uri, offset: { uri: list[i].uri } } : { context_uri: p.uri }),
    }))),
  );
}

// ---------- Vue d'une playlist : tous ses titres ----------
let openedList = 0; // si on clique vite sur une autre playlist, l'ancienne arrête de se charger

async function openTracks({ name, image, path, playAt }) {
  const id = ++openedList;
  const tracks = [];
  $('pl-name').textContent = name;
  $('pl-cover').hidden = !image;
  if (image) $('pl-cover').src = image;
  $('pl-count').textContent = 'Chargement…';
  $('tracks').replaceChildren();
  $('play-all').onclick = () => playAt(tracks, 0).catch(fail);
  showView('playlist');
  try {
    for (let next = path; next && id === openedList;) {
      const page = await api(next);
      if (id !== openedList) return;
      if (!page.items.length) break; // « récemment écoutés » peut renvoyer une page vide avec un lien suivant
      const fresh = page.items.map((e) => e.item ?? e.track).filter((t) => t?.uri && !t.is_local);
      const start = tracks.length;
      tracks.push(...fresh);
      $('tracks').append(...fresh.map((t, k) => trackItem(t, () => playAt(tracks, start + k))));
      next = page.next?.replace('https://api.spotify.com/v1', '');
      $('pl-count').textContent = `${tracks.length} titre${tracks.length > 1 ? 's' : ''}…`;
    }
    if (id === openedList) $('pl-count').textContent = `${tracks.length} titre${tracks.length > 1 ? 's' : ''}`;
  } catch (err) {
    if (id !== openedList) return; // une autre playlist a été ouverte entre-temps
    if (err.status !== 403) throw err;
    $('pl-count').textContent = 'Spotify ne montre pas les titres des playlists créées par d\'autres (règle 2026). Tu peux quand même la lire.';
  }
}

// ---------- Recherche ----------
let searchTimer = null;

// Colonne de gauche : bibliothèque, résultats de recherche ou titres d'une playlist
function showView(view) {
  $('library').hidden = view !== 'library';
  $('results').hidden = view !== 'results';
  $('playlist-view').hidden = view !== 'playlist';
  $('list-title').hidden = view === 'playlist';
  $('list-title').textContent = view === 'results' ? 'Résultats' : 'Ma bibliothèque';
}
$('back').onclick = () => showView('library');

async function search(query) {
  // règle Spotify 2026 : 10 résultats maximum par recherche
  const { tracks } = await api('/search?' + new URLSearchParams({ q: query, type: 'track', limit: 10 }));
  if ($('search').value.trim() !== query) return; // Théo a continué à taper : réponse périmée
  const found = tracks.items.filter(Boolean);
  // un clic joue ce titre, puis une radio de titres similaires
  $('results').replaceChildren(...found.map((t) => trackItem(t, () => playRadio(t))));
  if (!found.length) $('results').textContent = 'Aucun résultat.';
  showView('results');
}

// 📻 Radio : Spotify a fermé ses « recommandations » aux nouvelles applis (2024), alors on cherche
// nous-mêmes des titres du même genre (filtre genre: de la recherche) et des mêmes artistes.
async function playRadio(track) {
  say('Radio en préparation…');
  const searchTracks = (q, offset = 0) => api('/search?' + new URLSearchParams({ q, type: 'track', limit: 10, offset }))
    .then((r) => r.tracks.items.filter(Boolean), () => []);
  const { genres = [] } = await api('/artists/' + track.artists[0].id).catch(() => ({}));
  const variety = () => Math.floor(Math.random() * 3) * 10; // pas toujours les 10 mêmes titres d'un genre
  const [artistLists, genreLists] = await Promise.all([
    Promise.all(track.artists.slice(0, 3).map((a) => searchTracks(`artist:"${a.name}"`))),
    Promise.all(genres.slice(0, 3).map((g) => searchTracks(`genre:"${g}"`, variety()))),
  ]);
  const list = mixRadio(track, artistLists.flat(), genreLists);
  await play({ uris: list.map((t) => t.uri) });
  say(list.length > 1 ? `Radio : ${list.length - 1} titres proches de « ${track.name} » à suivre` : '');
}

$('search').oninput = () => {
  clearTimeout(searchTimer);
  const query = $('search').value.trim();
  if (!query) return showView('library');
  searchTimer = setTimeout(() => search(query).catch(fail), 350); // attend la fin de la frappe
};

// ---------- Mode Musique : le fond bouge avec la musique ----------
// serveur.py écoute uniquement le son du navigateur (son.py) et envoie basses, médiums, aigus et
// 48 barres de fréquences sur /son. Aucune autorisation à donner dans le navigateur.
const SILENT = { b: 0, m: 0, h: 0, s: new Array(48).fill(0) };
let music = null;

function startMusic() {
  if (music) return;
  const current = { source: new EventSource('/son'), raf: 0, frame: null };
  current.source.onmessage = (e) => { current.frame = JSON.parse(e.data); };
  current.source.addEventListener('erreur', (e) => { stopMusic(); say('⚠ ' + e.data); });
  current.source.onerror = () => {
    if (!current.frame) say('⚠ Le son du PC n\'arrive pas : ferme la fenêtre noire et relance Lancer.bat.');
  };
  music = current;
  animateMusic(current);
}

function animateMusic(current) {
  const canvas = $('viz');
  const move = matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 1;
  let bands = { b: { lo: 1, hi: 0 }, m: { lo: 1, hi: 0 }, h: { lo: 1, hi: 0 } };
  let fx = { bass: 0, mid: 0, high: 0, fast: 0, slow: 0, hit: 0 };
  let spectrum = { bars: [], peak: 0 };
  let sparks = [], trigger = { armed: true, top: 0 };
  let before = performance.now();
  const frame = (now) => {
    current.raf = requestAnimationFrame(frame);
    const dt = Math.min(0.1, Math.max(0, (now - before) / 1000));
    before = now;
    // seulement pendant que TA musique joue : YouTube ou une autre appli ne comptent pas quand elle est en pause
    const f = last && !last.paused && current.frame ? current.frame : SILENT;
    bands = { b: stretch(bands.b, f.b, dt), m: stretch(bands.m, f.m, dt), h: stretch(bands.h, f.h, dt) };
    const fast = smooth(fx.fast, bands.b.level, dt, 10, 120);
    const slow = smooth(fx.slow, bands.b.level, dt, 400, 400);
    const onset = Math.min(1, Math.max(0, (fast - slow) * 3)); // coup de basse = montée soudaine
    fx = {
      fast, slow,
      bass: smooth(fx.bass, bands.b.level, dt, 40, 180),
      mid: smooth(fx.mid, bands.m.level, dt, 250, 500),
      high: smooth(fx.high, bands.h.level, dt, 40, 250),
      hit: smooth(fx.hit, onset, dt, 20, 250),
    };
    spectrum = nextBars(spectrum, f.s, dt);
    // basses : le fond et la pochette grossissent ; médiums : le fond tangue ; aigus : la pochette brille
    // chaque gamme de son allume un halo de sa couleur (pochette : --c1 basses, --c2 médiums, --c3 aigus)
    $('bg').style.transform = `scale(${1.1 + move * (fx.bass * 0.15 + fx.hit * 0.25)}) rotate(${move * fx.mid * 6}deg)`;
    $('cover').style.transform = `scale(${1 + move * (fx.hit * 0.08 + fx.bass * 0.03)})`;
    $('cover').style.filter = `brightness(${(1 + fx.high * 0.8).toFixed(3)})`;
    $('glow-b').style.opacity = Math.min(1, fx.bass * 0.4 + fx.hit * 0.6).toFixed(3);
    $('glow-m').style.opacity = (fx.mid * 0.6).toFixed(3);
    $('glow-h').style.opacity = (fx.high * 0.6).toFixed(3);
    drawBars(canvas, spectrum.bars);
    // ✨ une gerbe de particules à chaque coup de basse (une seule par coup)
    trigger = nextTrigger(trigger, fx.hit);
    if (move && trigger.fire) {
      const r = $('cover').getBoundingClientRect();
      sparks = [...sparks, ...burst(24, { x: r.left + r.width / 2, y: r.top + r.height / 2, radius: r.width / 2 }, paletteHues)].slice(-400);
    }
    sparks = stepParticles(sparks, dt);
    drawSparks($('sparks'), sparks);
  };
  current.raf = requestAnimationFrame(frame);
}

// Adapte la taille du canvas à l'écran (net sur les écrans haute densité)
function fitCanvas(canvas) {
  const dpr = devicePixelRatio || 1;
  const w = Math.round(canvas.clientWidth * dpr), h = Math.round(canvas.clientHeight * dpr);
  if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
  const ctx = canvas.getContext('2d');
  ctx.clearRect(0, 0, w, h);
  return { ctx, w, h, dpr };
}

// Étincelles en caractères * + x . (comme la poussière de lettres de l'intro)
const SPARK_GLYPHS = '*+x.';
function drawSparks(canvas, list) {
  const { ctx, dpr } = fitCanvas(canvas);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.globalCompositeOperation = 'lighter'; // les grains se superposent en brillant
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  for (const p of list) {
    ctx.globalAlpha = p.life / p.maxLife;
    ctx.fillStyle = `hsl(${p.hue} 90% 70%)`;
    ctx.font = `bold ${Math.round(8 + p.size * 3)}px ${FONT}`;
    ctx.fillText(SPARK_GLYPHS[Math.floor(p.size) % SPARK_GLYPHS.length], p.x, p.y);
  }
  ctx.setTransform(1, 0, 0, 1, 0, 0);
}

// Spectre en caractères en bas de l'écran, en miroir : basses au centre, aigus sur les bords.
// Chaque colonne monte du plus sombre (;) au plus clair (@) ; couleur selon la fréquence (teintes de la pochette).
const CELL_PX = 14;
function drawBars(canvas, bars) {
  const { ctx, w, h, dpr } = fitCanvas(canvas);
  const size = CELL_PX * dpr, rows = Math.floor(h / size), step = w / (2 * bars.length);
  ctx.font = `bold ${size}px ${FONT}`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'bottom';
  bars.forEach((v, i) => {
    const n = Math.max(1, Math.round(v * rows));
    ctx.fillStyle = `hsl(${hueAt(paletteHues, i / (bars.length - 1))} 85% ${55 + v * 25}%)`;
    for (let k = 0; k < n; k++) {
      const glyph = RAMP[Math.min(RAMP.length - 1, 3 + Math.floor((k / Math.max(1, n - 1)) * (RAMP.length - 4)))];
      ctx.globalAlpha = (0.3 + 0.7 * v) * (k === n - 1 ? 1 : 0.45 + (0.4 * k) / n);
      for (const x of [w / 2 + (i + 0.5) * step, w / 2 - (i + 0.5) * step]) ctx.fillText(glyph, x, h - k * size);
    }
  });
  ctx.globalAlpha = 1;
}

function stopMusic() {
  if (!music) return;
  music.source.close();
  cancelAnimationFrame(music.raf);
  music = null;
  $('bg').style.transform = '';
  $('cover').style.transform = '';
  $('cover').style.filter = '';
  for (const id of ['glow-b', 'glow-m', 'glow-h']) $(id).style.opacity = '';
  for (const id of ['viz', 'sparks']) $(id).getContext('2d').clearRect(0, 0, $(id).width, $(id).height);
}

// ---------- Modes d'ambiance (les couleurs de chaque mode sont dans style.css) ----------
if (!LOCAL) $('moods').querySelector('[data-mood="musique"]').remove(); // en ligne : pas de serveur pour écouter le son
if (!document.documentElement.requestFullscreen) $('fullscreen').hidden = true; // iPhone : pas de plein écran
const MOODS = [...$('moods').children].map((b) => b.dataset.mood);

function setMood(mood) {
  document.body.dataset.mood = mood;
  localStorage.setItem('mood', mood);
  for (const b of $('moods').children) b.setAttribute('aria-pressed', b.dataset.mood === mood);
  if (mood === 'musique') startMusic(); else stopMusic();
}
$('moods').onclick = (e) => {
  const button = e.target.closest('button');
  if (button) setMood(button.dataset.mood);
};
const savedMood = localStorage.getItem('mood');
setMood(MOODS.includes(savedMood) ? savedMood : 'pochette'); // ancien mode « energie » supprimé : retour à Pochette

// ---------- 🎉 Thèmes de saison et d'événement (décor dans saisons.js) ----------
function applySeason(choice) {
  localStorage.setItem('season', choice);
  const name = choice === 'auto' ? seasonFor(new Date()) : choice;
  document.body.dataset.season = name;
  setDecor($('season'), name);
}
$('season-pick').replaceChildren(...[
  ['auto', `auto · ${THEMES[seasonFor(new Date())].label}`],
  ...Object.entries(THEMES).map(([name, theme]) => [name, theme.label]),
  ['aucun', 'aucun décor'],
].map(([value, text]) => new Option(text, value)));
const savedSeason = localStorage.getItem('season');
$('season-pick').value = savedSeason in THEMES || savedSeason === 'aucun' ? savedSeason : 'auto';
$('season-pick').onchange = () => {
  applySeason($('season-pick').value);
  $('season-pick').blur(); // sinon les flèches du clavier changent de saison au lieu de titre
};
applySeason($('season-pick').value);

// ---------- ⛶ Plein écran : juste la pochette et le fond ----------
function toggleFullscreen() {
  if (document.fullscreenElement) document.exitFullscreen().catch(fail);
  else document.documentElement.requestFullscreen().catch(fail);
}
document.onfullscreenchange = () => document.body.classList.toggle('full', Boolean(document.fullscreenElement));

// ---------- 🧊 Pochette 3D qui suit la souris, avec un reflet ----------
if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
  const wrap = $('cover-wrap');
  wrap.onpointermove = (e) => {
    const r = wrap.getBoundingClientRect();
    const x = (e.clientX - r.left) / r.width - 0.5, y = (e.clientY - r.top) / r.height - 0.5;
    wrap.style.transform = `perspective(900px) rotateY(${x * 18}deg) rotateX(${-y * 18}deg)`;
    wrap.style.setProperty('--mx', `${(x + 0.5) * 100}%`);
    wrap.style.setProperty('--my', `${(y + 0.5) * 100}%`);
    wrap.classList.add('tilted');
  };
  wrap.onpointerleave = () => { wrap.style.transform = ''; wrap.classList.remove('tilted'); };
}

// ---------- 🌙 Écran de veille : après 1 min sans bouger, il ne reste que la pochette et le fond ----------
const IDLE_MS = 60_000;
let idleTimer = 0;
function wake() {
  document.body.classList.remove('veille');
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => document.body.classList.add('veille'), IDLE_MS);
}
for (const type of ['pointermove', 'pointerdown', 'keydown', 'wheel']) addEventListener(type, wake, { passive: true });
wake();

// ---------- ⌨️ Raccourcis clavier ----------
let volumeBeforeMute = 50;
function showVolume() {
  const value = Number($('volume').value);
  asciiBar($('vol-bar'), value / 100);
  $('vol-pct').textContent = value + '%';
}
function setVolume(value) {
  $('volume').value = Math.min(100, Math.max(0, value));
  showVolume();
  player?.setVolume($('volume').value / 100).catch(fail);
}
function toggleMute() {
  const volume = Number($('volume').value);
  if (volume > 0) { volumeBeforeMute = volume; setVolume(0); } else setVolume(volumeBeforeMute);
}
const SHORTCUTS = {
  ' ': () => $('play').click(),
  ArrowRight: () => $('next').click(),
  ArrowLeft: () => $('prev').click(),
  ArrowUp: () => setVolume(Number($('volume').value) + 10),
  ArrowDown: () => setVolume(Number($('volume').value) - 10),
  m: toggleMute,
  f: toggleFullscreen,
};
document.addEventListener('keydown', (e) => {
  const action = SHORTCUTS[e.key.length === 1 ? e.key.toLowerCase() : e.key];
  if (!action || $('app').hidden || e.ctrlKey || e.altKey || e.metaKey) return;
  if (e.target.closest('input:not([type=range]), select, textarea')) return; // on tape dans la recherche
  if (e.repeat && !e.key.startsWith('Arrow')) return; // touche maintenue : seul le volume se répète
  e.preventDefault(); // sinon Espace « clique » aussi le dernier bouton touché
  action();
});

// ---------- Écrans ----------
function showSetup() {
  $('app').hidden = true;
  $('setup').hidden = false;
  const hasClient = Boolean(localStorage.getItem('clientId'));
  $('client-form').hidden = hasClient;
  $('login-box').hidden = !hasClient;
}

function showApp() {
  $('setup').hidden = true;
  $('app').hidden = false;
  say('Démarrage du lecteur…');
  loadLibrary().catch(fail);
  startPlayer().catch(fail);
}

// ---------- Boutons ----------
$('redirect').textContent = REDIRECT_URI;
$('client-form').onsubmit = (e) => {
  e.preventDefault();
  const id = $('client-id').value.trim();
  if (!/^[0-9a-f]{32}$/i.test(id)) return say('⚠ Un Client ID fait 32 caractères (chiffres et lettres a à f).');
  localStorage.setItem('clientId', id);
  say('');
  showSetup();
};
$('login').onclick = () => login().catch(fail);
$('change-client').onclick = () => { localStorage.removeItem('clientId'); showSetup(); };
$('logout').onclick = () => logout();
$('play').onclick = () => player?.activateElement().then(() => player.togglePlay()).catch(fail);
$('prev').onclick = () => player?.previousTrack().catch(fail);
$('next').onclick = () => player?.nextTrack().catch(fail);
$('shuffle').onclick = () => toggleShuffle().catch(fail);
$('repeat').onclick = () => nextRepeat().catch(fail);
$('like').onclick = () => toggleLike().catch(fail);
$('fullscreen').onclick = toggleFullscreen;
$('seek').oninput = () => {
  seeking = true;
  $('pos').textContent = formatTime($('seek').value);
  asciiBar($('seek-bar'), $('seek').value / ($('seek').max || 1));
};
$('seek').onchange = () => { seeking = false; player?.seek(Number($('seek').value)).catch(fail); };
$('volume').oninput = () => {
  showVolume();
  player?.setVolume($('volume').value / 100).catch(fail);
};
setInterval(tick, 500);
asciiBar($('seek-bar'), 0);
showVolume();
asciiTitle($('banner'), ['SPOTIFY', 'PERSO']);

// ---------- Démarrage : retour de la page de connexion Spotify ? ----------
const params = new URLSearchParams(location.search);
if (params.get('state')?.startsWith('ios.')) {
  // Connexion lancée par l'appli iPhone « Spotify Perso » (widget) : on lui renvoie la réponse
  location.replace('spotifyperso://callback' + location.search);
} else if (params.has('code') || params.has('error')) {
  history.replaceState(null, '', location.pathname);
  if (params.get('error')) {
    showSetup();
    say('⚠ Connexion annulée : ' + params.get('error'));
  } else if (!sessionStorage.getItem('state') || params.get('state') !== sessionStorage.getItem('state')) {
    showSetup();
    say('⚠ Réponse de connexion invalide, réessaie.');
  } else {
    requestToken({
      grant_type: 'authorization_code', code: params.get('code'),
      redirect_uri: REDIRECT_URI, code_verifier: sessionStorage.getItem('verifier'),
    }).then(showApp, (err) => { showSetup(); fail(err); });
  }
} else if (localStorage.getItem('tokens') && localStorage.getItem('clientId')) {
  if (hasAllScopes()) showApp();
  else {
    showSetup();
    say('✨ Nouvelles fonctions (❤, récemment écoutés) : reconnecte-toi une fois avec le bouton.');
  }
} else {
  showSetup();
}
