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
