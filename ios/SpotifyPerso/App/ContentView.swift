import AuthenticationServices
import CryptoKit
import SwiftUI
import WidgetKit

struct ContentView: View {
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.scenePhase) private var phase
    @State private var clientID = Store.clientID ?? ""
    @State private var connected = Store.tokens != nil || Store.demo
    @State private var small: TileEntry?
    @State private var medium: TileEntry?
    @State private var cover: TileEntry?
    @State private var controls: TileEntry?
    @State private var library: LibraryEntry?
    @State private var look = Look.current
    @State private var status = ""
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("SPOTIFY\nPERSO")
                    .font(.system(size: 40, weight: .black, design: .monospaced))
                    .foregroundStyle(Color(red: 1, green: 0.23, blue: 0.18))
                if connected { preview } else { setup }
                if !status.isEmpty {
                    Text(status).foregroundStyle(.orange)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fontDesign(.monospaced)
        .background(Color.black.ignoresSafeArea())
        .task {
            #if DEBUG
            // Test du relais du site (développement seulement) : -relaytest <adresse>
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-relaytest"), i + 1 < args.count, let url = URL(string: args[i + 1]) {
                try? await Task.sleep(for: .seconds(1)) // la fenêtre doit être affichée
                do {
                    let back = try await webAuth.authenticate(using: url, callback: .customScheme(Config.callbackScheme),
                                                              preferredBrowserSession: .ephemeral, additionalHeaderFields: [:])
                    status = "RELAIS OK : \(back.absoluteString)"
                } catch {
                    status = "RELAIS ÉCHEC : \(error.localizedDescription)"
                }
                return
            }
            #endif
            if connected { await refresh() }
        }
        .onChange(of: phase) {
            if phase == .active && connected { Task { await refresh() } }
        }
    }

    // ---------- Premier lancement ----------

    private var setup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("1. Colle le Client ID de ton appli Spotify (le même que sur le site).")
            TextField("Client ID", text: $clientID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(Color.white.opacity(0.1), in: .rect(cornerRadius: 10))
            Text("2. Connecte-toi. Spotify revient sur le site, qui te renvoie ici.")
            Button {
                Task { await login() }
            } label: {
                Text(busy ? "Connexion…" : "Se connecter avec Spotify")
                    .bold()
                    .frame(maxWidth: .infinity)
                    .padding(14)
                    .background(Color(red: 0.12, green: 0.84, blue: 0.38), in: .capsule)
                    .foregroundStyle(.black)
            }
            .disabled(busy || clientID.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .font(.callout)
    }

    // ---------- Une fois connecté ----------

    private var preview: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let tokens = Store.tokens, !tokens.hasAllScopes {
                // Connexion faite avant le ♥ et la bibliothèque : il manque des autorisations
                VStack(alignment: .leading, spacing: 8) {
                    Text("✨ Nouvelles fonctions (♥, bibliothèque, radio) : reconnecte-toi une fois.")
                    Button {
                        Task { await login() }
                    } label: {
                        Text(busy ? "Connexion…" : "Se reconnecter").bold().frame(maxWidth: .infinity).padding(12)
                            .background(Color(red: 0.12, green: 0.84, blue: 0.38), in: .capsule)
                            .foregroundStyle(.black)
                    }
                    .disabled(busy)
                }
                .font(.callout)
            }
            Text("Aperçu du widget").font(.headline)
            tile(small, .systemSmall, width: 170)
            tile(medium, .systemMedium, width: 364)
            appearance
            carMode
            Text("Tuiles CarPlay").font(.headline)
            LazyVGrid(columns: [GridItem(.fixed(170)), GridItem(.fixed(170))], alignment: .leading, spacing: 12) {
                frame { cover.map { CoverTileView(entry: $0) } }
                frame { controls.map { ControlsTileView(entry: $0) } }
                frame { library.map { LibraryTileView(entry: $0) } }
            }
            Button {
                Task { await refresh() }
            } label: {
                Text(busy ? "…" : "Rafraîchir").bold().frame(maxWidth: .infinity).padding(12)
                    .background(Color.white.opacity(0.12), in: .capsule)
            }
            .disabled(busy)
            VStack(alignment: .leading, spacing: 8) {
                Text("Ajouter le widget").font(.headline)
                Text("Écran d'accueil : appui long sur le fond → Modifier → Ajouter un widget → Spotify Perso.")
                Text("CarPlay : Réglages → Général → CarPlay → ta voiture → Widgets.")
                Text("Il se met à jour environ chaque minute (c'est iOS qui décide).")
            }
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.7))
            Button("Se déconnecter", role: .destructive) {
                Store.tokens = nil
                Store.demo = false
                connected = false
                WidgetCenter.shared.reloadAllTimelines()
            }
            .font(.footnote)
        }
    }

    /// Mode voiture (expérimental) : garde l'appli éveillée pour que CarPlay reste à jour.
    private var carMode: some View {
        let car = CarMode.shared
        return VStack(alignment: .leading, spacing: 8) {
            Text("Mode voiture (expérimental)").font(.headline)
            Text("Garde l'appli éveillée pendant le trajet : le widget et CarPlay suivent chaque titre, et une Live Activity s'affiche. Utilise la localisation (pastille bleue, plus de batterie). S'arrête tout seul quand CarPlay se déconnecte ou après 10 min sans musique.")
                .font(.footnote).foregroundStyle(.white.opacity(0.7))
            Button {
                if car.running { car.stop("arrêté à la main") } else { car.start() }
            } label: {
                Text(car.running ? "Arrêter le mode voiture" : "Démarrer le mode voiture").bold()
                    .frame(maxWidth: .infinity).padding(12)
                    .background(car.running ? Color.white.opacity(0.12) : Color(red: 0.12, green: 0.84, blue: 0.38), in: .capsule)
                    .foregroundStyle(car.running ? .white : .black)
            }
            if !car.status.isEmpty { Text(car.status).font(.footnote).foregroundStyle(.orange) }
        }
    }

    /// Style, ambiance et thème de saison : appliqués à toutes les tuiles (comme sur le PC).
    private var appearance: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Apparence").font(.headline)
            Picker("Style", selection: $look.style) {
                Text("pochette").tag(Look.Style.pochette)
                Text("vinyle").tag(Look.Style.vinyle)
            }
            .pickerStyle(.segmented)
            Picker("Ambiance", selection: $look.mood) {
                ForEach(Look.Mood.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Text("Saison").font(.callout)
                Spacer()
                Picker("Saison", selection: $look.season) {
                    Text("auto (\(Season.themes[Season.name(for: Date())]?.label ?? ""))").tag("auto")
                    Text("aucune").tag("aucun")
                    ForEach(Season.order, id: \.self) { Text(Season.themes[$0]?.label ?? $0).tag($0) }
                }
            }
        }
        .onChange(of: look) {
            Look.current = look
            Task { await refresh() }
        }
    }

    /// Cadre d'une petite tuile (taille réelle d'un widget)
    private func frame<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(11)
            .seasonBackdrop()
            .frame(width: 170, height: 170)
            .background(Color.black)
            .clipShape(.rect(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.15)))
    }

    private func tile(_ entry: TileEntry?, _ family: WidgetFamily, width: Double) -> some View {
        ZStack {
            Color.black
            if let entry {
                TileView(entry: entry, family: family)
                    .padding(family == .systemMedium ? 14 : 11)
                    .seasonBackdrop()
            } else {
                ProgressView()
            }
        }
        .frame(width: width, height: 170)
        .clipShape(.rect(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.15)))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func refresh() async {
        busy = true
        defer { busy = false }
        async let s = TileLoader.load(.systemSmall)
        async let m = TileLoader.load(.systemMedium)
        async let c = TileLoader.load(cols: TileLoader.coverSize.cols, rows: TileLoader.coverSize.rows)
        async let k = TileLoader.load(cols: TileLoader.controlsSize.cols, rows: TileLoader.controlsSize.rows)
        async let l = LibraryEntry.load()
        let (newSmall, newMedium) = await (s, m)
        (cover, controls, library) = await (c, k, l)
        small = newSmall
        medium = newMedium
        if newSmall.kind == .disconnected && !Store.demo {
            connected = false
            status = "Connexion expirée, reconnecte-toi."
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    // ---------- Connexion Spotify (PKCE, sans secret) ----------

    private func login() async {
        busy = true
        defer { busy = false }
        status = ""
        Store.clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let verifier = Self.randomString(48)
        let state = "ios." + Self.randomString(16) // « ios. » : le site sait qu'il doit renvoyer ici
        let challenge = Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
        url.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: Store.clientID),
            .init(name: "scope", value: Config.scopes),
            .init(name: "redirect_uri", value: Config.redirectURI),
            .init(name: "state", value: state),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: challenge),
        ]
        do {
            let callback = try await webAuth.authenticate(
                using: url.url!, callback: .customScheme(Config.callbackScheme),
                preferredBrowserSession: .shared, additionalHeaderFields: [:])
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let value = { (name: String) in items.first { $0.name == name }?.value }
            if let error = value("error") {
                status = "Connexion annulée : \(error)"
                return
            }
            guard value("state") == state, let code = value("code") else {
                status = "Réponse de connexion invalide, réessaie."
                return
            }
            try await Spotify.requestToken([
                "grant_type": "authorization_code", "code": code,
                "redirect_uri": Config.redirectURI, "code_verifier": verifier,
            ])
            connected = true
            await refresh()
        } catch ASWebAuthenticationSessionError.canceledLogin {
            status = "Connexion annulée."
        } catch {
            status = "⚠ " + error.localizedDescription
        }
    }

    private static func randomString(_ bytes: Int) -> String {
        var data = Data(count: bytes)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
        return base64url(data)
    }

    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
