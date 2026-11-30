# Plan : widget « Spotify Perso » pour l'iPhone et CarPlay

À construire **sur le Mac de Théo** avec Xcode (impossible depuis son PC Windows).
Théo est débutant : expliquer simplement, en français, et tester soi-même avant de lui demander quoi que ce soit.

## Objectif

Une petite tuile (widget iOS) au style de Spotify Perso — pochette en caractères ASCII colorés,
titre, artiste, état lecture/pause — qui s'affiche sur l'iPhone **et dans CarPlay**.

Depuis iOS 26, CarPlay affiche les widgets des applis iPhone **sans autorisation CarPlay** ni
appli CarPlay (WWDC25, session 216 « Turbocharge your app for CarPlay »). Les Live Activities y
sont non interactives : on ne s'en sert pas pour la v1.

Une vraie appli CarPlay plein écran a été écartée : elle demande une autorisation `carplay-audio`
validée par Apple, n'autorise que les écrans d'Apple (pas de design perso), et le son sortant de
l'appli Spotify, c'est Spotify qui s'afficherait de toute façon.

## Prérequis (à vérifier avec Théo avant de coder)

- Mac avec Xcode 26 (App Store) et les « Additional Tools for Xcode » (contient **CarPlay Simulator**).
- iPhone sous **iOS 26** minimum, câble USB.
- Identifiant Apple dans Xcode (Settings → Accounts). Équipe gratuite = l'appli expire au bout
  de 7 jours (réinstaller depuis Xcode). Vérifier tôt que l'équipe gratuite accepte la capacité
  **App Groups** ; sinon il faudra le compte développeur payant (99 $/an) — demander à Théo.
- Le dépôt : `git clone https://github.com/avoidddd/spotify-perso` (le site web est à la racine,
  le site en ligne : https://avoidddd.github.io/spotify-perso/).

## Architecture

Projet Xcode `ios/SpotifyPerso` (SwiftUI, cible iOS 26), deux cibles :

1. **Appli « Spotify Perso »** : premier lancement = saisie du Client ID (le même que le site,
   non secret) puis connexion Spotify. Affiche un aperçu du widget et un bouton « Rafraîchir ».
2. **Extension widget** (WidgetKit) : famille `.systemSmall` (taille utilisée par CarPlay et
   StandBy), plus `.systemMedium` si simple.

Partage appli ↔ widget : **App Group** (`group.<bundle-id>`) avec `UserDefaults(suiteName:)`
pour client_id, access token, refresh token, date d'expiration.

## Connexion Spotify (PKCE, sans secret)

Règles Spotify 2026 (mode Développement) : Premium obligatoire, 5 utilisateurs max, Redirect URI
en HTTPS sauf adresse loopback. On **réutilise la Redirect URI déjà enregistrée** du site en ligne,
avec un relais :

1. L'appli ouvre `ASWebAuthenticationSession` sur
   `https://accounts.spotify.com/authorize?response_type=code&client_id=…&scope=…&redirect_uri=https://avoidddd.github.io/spotify-perso/&code_challenge_method=S256&code_challenge=…&state=ios.<aléatoire>`
   avec `callbackURLScheme: "spotifyperso"`.
2. **À ajouter dans `app.js`** (tout en haut du bloc « Démarrage ») : si `state` commence par
   `ios.`, faire `location.replace('spotifyperso://callback' + location.search)` et s'arrêter.
   Puis `git push` pour mettre le site à jour.
3. L'appli vérifie `state`, puis échange le code :
   `POST https://accounts.spotify.com/api/token` (form) `grant_type=authorization_code`, `code`,
   `redirect_uri` (la même adresse HTTPS), `client_id`, `code_verifier`.
4. Renouvellement (appli ET widget) : `grant_type=refresh_token`, `refresh_token`, `client_id`.
   Spotify renvoie un **nouveau** refresh token : toujours l'enregistrer (sinon déconnexion).

Scopes : `user-read-currently-playing user-read-playback-state user-modify-playback-state`.

## Données du widget

`GET https://api.spotify.com/v1/me/player/currently-playing`
- 204 (vide) → afficher « rien en cours » au style ASCII.
- Sinon : `item.name`, `item.artists[].name`, `item.album.images` (prendre ~300 px),
  `is_playing`, `progress_ms`, `duration_ms`.

Timeline : une entrée, rechargement `.after(maintenant + 60 s)` (le système limite le nombre de
rafraîchissements par jour : c'est normal que ce ne soit pas en temps réel). Recharger aussi
avec `WidgetCenter.shared.reloadAllTimelines()` après chaque action.

## Rendu ASCII (porter le code JS existant)

Référence : `ascii.js` (`sample`, `paint`), `lib.js` (`levels`, `charFor`, `RAMP`, `paletteFromPixels`).
- Réduire la pochette à une grille (ex. 24 × 12, une case ≈ 2 fois plus haute que large).
- Luminosité par case, contraste auto `levels` (4 % les plus sombres → 0, 4 % les plus claires → 1).
- Caractère : `RAMP = " .:;=+*xo%#&@"` selon la luminosité ; couleur = celle du pixel, un peu éclaircie.
- Dessin : lignes de `Text` en police monospace grasse (~7-9 pt) avec `AttributedString` colorée,
  sur fond noir. Titre et artiste en monospace dessous, `►` ou `▌▌` selon `is_playing`.
- Teinte d'accent : port de `paletteFromPixels` (teinte dominante de la pochette).

## Boutons (iOS 17+ App Intents)

`Button(intent:)` : lecture/pause (`PUT /v1/me/player/play` ou `/pause`) et suivant
(`POST /v1/me/player/next`), puis recharger le widget. Marchent sur l'iPhone ; dans CarPlay, le
tap peut être limité par Apple : ne pas en dépendre.

## Tests

1. Simulateur iPhone : connexion, widget sur l'écran d'accueil, boutons.
2. Vrai iPhone (USB, Xcode → Run).
3. CarPlay Simulator (Additional Tools for Xcode), iPhone branché au Mac → ajouter le widget au
   tableau de bord CarPlay (sur l'iPhone : Réglages → Général → CarPlay → la voiture → Widgets).
4. Captures d'écran pour Théo à chaque étape.

## Fini quand

- Après une seule connexion, le widget montre le titre en cours au style ASCII en moins d'une minute.
- Il apparaît dans CarPlay Simulator (puis dans la voiture de Théo).
- Les jetons se renouvellent seuls (pas de reconnexion après une heure).
- Aucun secret dans le dépôt ; le LISEZMOI explique la réinstallation tous les 7 jours (compte gratuit).
- Entrée datée dans le coffre Obsidian de Théo (`THEO_OS_Obsidian\Boîte de réception.md`).

---

## V2 — retours de Théo dans la voiture (2026-11-30) : latence et synchro

Ce que Théo constate dans CarPlay :
1. Environ **5 s** entre l'appui sur un bouton du widget et l'affichage.
2. Le widget **décroche** : il faut souvent rafraîchir ou rouvrir Spotify.

Causes probables (hypothèses à confirmer en mesurant d'abord) :
- Un appui déclenche tout en série : renouvellement du jeton éventuel → commande → attente fixe de 600 ms
  (`Intents.swift`) → `currently-playing` → téléchargement de la pochette → conversion ASCII → rendu →
  envoi à la voiture. En 4G, chaque appel réseau prend 0,3 à 1 s.
- Juste après « suivant », `currently-playing` peut encore renvoyer l'ancien titre : le widget affiche le mauvais.
- Budget iOS : `nextReload` redemande au plus tard toutes les 60 s. Un widget souvent vu a environ
  40 à 70 rechargements par jour (doc Apple « Keeping a widget up to date »), donc le budget est vide au bout
  d'environ une heure, puis iOS espace les mises à jour et le widget reste figé. Les rechargements qui suivent
  un App Intent (appui sur un bouton) ne comptent pas dans ce budget (même doc).
- Après une longue pause, l'appli Spotify de l'iPhone s'endort et disparaît des appareils : rien ne peut la relancer à distance.

À faire, dans l'ordre, au plus simple :
1. **Mesurer** (`Logger` avec durées) `perform()` et `getTimeline()` sur le vrai iPhone, pour savoir ce qui coûte.
2. **Cache de pochette** : garder dans l'App Group la dernière grille ASCII avec l'URL de l'image (et la taille de widget).
   Même URL → ni téléchargement ni conversion.
3. **Lecture/pause sans attente** : après un PUT réussi, enregistrer `Store.lastTrack` avec `isPlaying` inversé,
   plus une date « valable jusqu'à » (~5 s). Pendant ce temps, `TileLoader.load` affiche `lastTrack` et la pochette
   en cache sans appeler Spotify. Supprimer l'attente de 600 ms pour lecture/pause.
4. **Suivant** : remplacer les 600 ms fixes par une interrogation de `currently-playing` toutes les ~250 ms jusqu'à ce que
   le titre change (max ~2,5 s), enregistrer le résultat et le réutiliser au rechargement (pas de deuxième appel).
5. `.invalidatableContent()` sur le titre et les boutons : iOS montre tout de suite que l'appui est pris en compte.
6. **Rechargements** : en lecture, recharger juste après la fin du titre (fin + 2 s) et plus toutes les 60 s ;
   en pause ou rien en cours, toutes les 15 min. Pour la progression, utiliser `Text(timerInterval:)` /
   `ProgressView(timerInterval:)`, qui avancent sans rechargement (ou garder la barre ASCII figée).
7. **Toucher la pochette ou le titre = intent « Rafraîchir »** (gratuit pour le budget) quand ça joue.
8. **► en intent d'abord** : `setPlaying(true)`, sinon `playOnPhone()` (transfert vers l'iPhone s'il est encore listé).
   Seulement si les deux échouent, afficher « ► SPOTIFY » et passer par l'appli comme aujourd'hui.
   Vérifier dans CarPlay Simulator ce que fait un toucher qui ouvre l'appli (`widgetURL`) : ne rien supposer.
9. Délai réseau court (`URLSession` avec un timeout d'environ 8 s) pour qu'un réseau lent ne bloque pas le widget.

À ne pas faire maintenant :
- appli CarPlay : on attend le choix de Théo ;
- son silencieux pour garder l'appli éveillée : fragile, gêne le son de Spotify, et les forums Apple contredisent la doc sur le budget.

Fini quand :
- un appui s'affiche en **moins de 2 s** sur l'iPhone (mesures avant/après à donner à Théo) ;
- après « suivant », le bon titre s'affiche du premier coup ;
- un journal des heures de rechargement sur 30 min d'écoute montre une mise à jour à chaque changement de titre ;
- les tests passent sur le simulateur, le vrai iPhone et CarPlay Simulator ;
- le LISEZMOI est à jour, le travail est poussé avec `git push`, et Théo réinstalle avec Xcode.

---

## V3 — « l'interface du PC dans la voiture » (2026-11-30, demande de Théo : le maximum, quitte à tout reprendre)

Ce que Théo veut : que CarPlay ressemble à l'appli du PC, avec les mêmes fonctions, sans latence, toujours synchronisé.

Règles vérifiées (sources : WWDC25 216, WWDC26 212, doc ActivityKit) :
- Une **appli** CarPlay n'a droit qu'aux écrans d'Apple (templates), y compris sous iOS 27. Il faut aussi une autorisation
  accordée par Apple et le compte payant. **Théo a choisi de rester gratuit** : pas d'appli CarPlay, pas de compte payant.
- Les seuls endroits où **notre design** peut s'afficher dans CarPlay, sans autorisation : les **widgets** (petite taille,
  boutons possibles) et les **Live Activities** (non interactives dans CarPlay, mises à jour en direct par l'appli).

Idée : l'écran Widgets de CarPlay devient l'interface du PC, découpée en tuiles posées côte à côte
(à gauche la bibliothèque, au milieu la pochette, à droite les commandes), plus une Live Activity en direct.

### Étape 0 — Fondations (= section V2 ci-dessus, en entier)
Le widget ne fait plus d'appels lents : il lit un **état préparé** dans l'App Group (titre, pochette ASCII en cache,
lecture, aléatoire, boucle, like). Les boutons mettent cet état à jour tout de suite (optimiste), puis appellent Spotify.
- Remplacer `currently-playing` par `GET /me/player` : il donne aussi `shuffle_state`, `repeat_state` et l'appareil.
- Like : `GET /me/library/contains?uris=` seulement quand le titre change, en cache par titre.
- Nouveaux scopes, donc une reconnexion dans l'appli :
  `user-library-read user-library-modify user-read-recently-played playlist-read-private playlist-read-collaborative`.

### Étape 1 — Trois widgets au style du PC (`.systemSmall`, celle de CarPlay), plus le lecteur actuel
1. **« Pochette »** : grande pochette ASCII aux couleurs de la pochette, titre en gros, `// artiste` dessous.
2. **« Commandes »** :
   - barre ASCII `[=====>-----]` avec le temps qui avance sans rechargement (`Text(timerInterval:)`) ;
   - `[aléa] |◄◄ [►/▌▌] ►►| [boucle]` (boucle : off → liste → titre « 1 ») ;
   - `♥` et `radio`.
3. **« Bibliothèque »** : Titres likés, Récemment écoutés, puis les playlists, 4 par page, avec une mini-pochette ASCII
   et des flèches ▲▼ (un intent change la page enregistrée). Toucher = lancer, comme `loadLibrary()` dans `app.js` :
   - likés : `/me/tracks?limit=50` puis `play {uris}` ;
   - récents : `/me/player/recently-played?limit=50` puis `play {uris}` ;
   - playlist : `play {context_uri}`.
   Mettre la liste des playlists en cache (rechargée par l'appli ou au plus une fois par heure).
4. Garder le widget actuel comme **« Lecteur »** (`.systemMedium`, écran d'accueil de l'iPhone).

API à ajouter :
- `POST /me/player/previous` ;
- `PUT /me/player/shuffle?state=` et `PUT /me/player/repeat?state=` ;
- `PUT`/`DELETE /me/library?uris=`.

**Radio** : porter `playRadio()` (`app.js`) et `mixRadio()` (`lib.js`, avec ses tests) en Swift. Lancée sur le titre en cours.

### Étape 2 — Même style que le PC
Réglages dans l'appli (enregistrés dans l'App Group, appliqués à toutes les tuiles) :
- **style** : pochette ou **vinyle** (`AsciiArt.vinyl()` + pochette en étiquette ronde, comme `vinylImage` dans `ascii.js`) ;
- **ambiance** : pochette / chill / focus / nuit (couleurs de `style.css`) ;
- **thème de saison** : Auto par date, glyphes de `saisons.js` semés en fond, sans animation.

### Étape 3 — « Mode voiture » en direct (expérimental : tester d'abord, abandonner si c'est bloqué)
But : plus de décrochage. Une **Live Activity** au style ASCII s'affiche dans CarPlay et sur l'écran verrouillé,
mise à jour à chaque changement de titre par l'appli restée éveillée.
- Test 1 : le compte gratuit (Personal Team) accepte-t-il les Live Activities (`NSSupportsLiveActivities`) ?
- Test 2 : la localisation en arrière-plan (`UIBackgroundModes` location, autorisation « Toujours ») garde-t-elle l'appli
  éveillée pendant un trajet ? Pendant ce temps, l'appli interroge `GET /me/player` toutes les ~3 s, met à jour la
  Live Activity et l'état partagé, et recharge les widgets quand le titre change.
- Démarrage : bouton « mode voiture » dans l'appli, ou bouton de widget avec un `LiveActivityIntent`.
  Arrêt : quand CarPlay se déconnecte (sortie audio qui n'est plus la voiture) ou après 10 min de pause.
- Dire honnêtement à Théo ce que ça coûte en batterie (localisation) et que la barre bleue s'affiche.
- Si un test échoue : le dire, garder les étapes 0 à 2, et s'arrêter là.

### Pour chaque étape
Tester sur le simulateur et dans CarPlay Simulator, avec des captures pour Théo. Pousser avec `git push`.
À la fin : réinstaller sur l'iPhone, puis dire à Théo comment placer les tuiles dans CarPlay
(Réglages → Général → CarPlay → la voiture → Widgets). Mettre le LISEZMOI à jour.
Objectif : un appui s'affiche en **moins de 2 s**, mesuré avant et après.

---

## Bilan V2 + V3 (2026-11-30, mesuré sur l'iPhone 15 Pro Max, iOS 26.7.3, Wi-Fi)

| | avant | après |
|---|---|---|
| Pause (appui → affichage) | 1,8–2,0 s | 1,2 s |
| Suivant (appui → bon titre) | 1,8 s | 1,6–1,8 s |
| Appels réseau attendus pour une pause | 3 + 600 ms d'attente | 1 |

- Le reste (~1,2 s) est la part d'iOS : réveil de l'extension (~0,6 s) et dessin.
- Piège trouvé : iOS dessine **toutes** les entrées d'une timeline avant d'afficher la première
  (14 entrées = +1,4 s) : une seule entrée, ou 5 au plus pour les tuiles avec barre.
- Écoute de 30 min : **pas** de rechargement à chaque titre (15 min sans rechargement) : iOS n'honore
  pas `.after(fin du titre)`. Critère V2 non atteint avec un simple widget.
- Étape 3 : test 1 OK (Live Activity acceptée avec le compte gratuit). Test 2 : l'appli reste bien
  éveillée (localisation) et voit chaque titre en < 3 s, **mais iOS ignore `reloadAllTimelines()`
  envoyé depuis l'arrière-plan sur un vrai iPhone** (le simulateur, lui, l'accepte). Seule la
  Live Activity suit en direct. À décider avec Théo : garder le mode voiture pour la Live Activity,
  ou l'abandonner (batterie).
- CarPlay : chaque installation depuis Xcode coupe la session CarPlay Simulator (il faut recliquer).
  Une pile CarPlay montre un widget à la fois et garde sa position ; « Rotation intelligente » la change.
