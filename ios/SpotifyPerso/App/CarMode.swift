import ActivityKit
import AVFoundation
import CoreLocation
import Observation
import WidgetKit

/// « Mode voiture » (étape 3, expérimental) : l'appli reste éveillée grâce à la localisation en arrière-plan
/// (barre/pastille bleue visible, coûte de la batterie), demande l'état à Spotify toutes les 3 s, met à jour
/// la Live Activity et recharge les widgets à chaque changement de titre.
/// Arrêt : CarPlay déconnecté (la sortie audio n'est plus la voiture) ou 10 min sans lecture.
@MainActor
@Observable
final class CarMode {
    static let shared = CarMode()

    private(set) var running = false
    private(set) var status = ""
    /// Nombre de rechargements des widgets demandés par le mode voiture (pour le journal)
    private(set) var reloads = 0

    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var activityStarted = false

    func start() {
        guard !running else { return }
        running = true
        status = "Démarrage…"
        Journal.note("mode voiture : démarré")
        // La localisation garde l'appli éveillée en arrière-plan (autorisation « lorsque l'app est active » suffit
        // si on la démarre au premier plan ; iOS affiche alors la pastille bleue)
        location.requestWhenInUseAuthorization()
        background = CLBackgroundActivitySession()
        updates = Task {
            do {
                for try await _ in CLLocationUpdate.liveUpdates(.automotiveNavigation) {
                    if Task.isCancelled { break } // les positions ne servent à rien d'autre : on ne les garde pas
                }
            } catch {
                Journal.note("mode voiture : localisation indisponible (\(error.localizedDescription))")
            }
        }
        startActivity()
        loop = Task { await poll() }
    }

    /// iOS n'accepte de créer une Live Activity que si l'appli est au premier plan : on la crée dès l'appui sur
    /// le bouton (avec le dernier titre connu, ou « rien en cours »), les mises à jour suivent en arrière-plan.
    private func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            status = "Live Activities désactivées (Réglages → Spotify Perso)"
            return
        }
        let track = Store.player?.track
            ?? NowPlaying(title: "Spotify Perso", artist: "rien en cours", isPlaying: false, progressMs: 0, durationMs: 0)
        let content = ActivityContent(state: CarActivityAttributes.ContentState(track: track, grid: nil), staleDate: nil)
        do {
            _ = try Activity.request(attributes: CarActivityAttributes(), content: content, pushType: nil)
            activityStarted = true
            Journal.note("mode voiture : Live Activity créée")
        } catch {
            Journal.note("mode voiture : Live Activity refusée (\(error.localizedDescription))")
            status = "Live Activity refusée : \(error.localizedDescription)"
        }
    }

    func stop(_ why: String) {
        guard running else { return }
        loop?.cancel()
        updates?.cancel()
        background?.invalidate()
        background = nil
        activityStarted = false
        Task { await Self.endActivities() }
        running = false
        status = "Arrêté : \(why)"
        Journal.note("mode voiture : arrêt (\(why)), \(reloads) rechargements des widgets")
    }

    // La Live Activity est retrouvée par la liste des activités de l'appli (l'objet ne passe pas d'un fil à l'autre)
    private nonisolated static func updateActivities(_ content: ActivityContent<CarActivityAttributes.ContentState>) async {
        for activity in Activity<CarActivityAttributes>.activities { await activity.update(content) }
    }

    private nonisolated static func endActivities() async {
        for activity in Activity<CarActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private var carConnected: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio }
    }

    private func poll() async {
        var shown: String? // « titre|lecture » déjà publié
        var idleSince: Date?
        var sawCar = false
        var carMissing = 0
        while !Task.isCancelled {
            let track = try? await Spotify.player()
            let key = "\(track?.uri ?? "rien")|\(track?.isPlaying ?? false)"
            if key != shown {
                shown = key
                await publish(track)
            }
            // 10 min sans lecture : on arrête (batterie)
            if track?.isPlaying == true { idleSince = nil } else { idleSince = idleSince ?? Date() }
            if let idleSince, Date().timeIntervalSince(idleSince) > 600 { stop("10 min sans lecture"); return }
            // CarPlay débranché (seulement si on l'a vu branché : à la maison, pas d'arrêt)
            if carConnected { sawCar = true; carMissing = 0 } else if sawCar { carMissing += 1 }
            if carMissing >= 3 { stop("CarPlay déconnecté"); return }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    /// Nouveau titre ou lecture/pause : état partagé, Live Activity, widgets.
    private func publish(_ track: NowPlaying?) async {
        _ = try? await Player.refresh() // ♥, file d'attente, pochette du suivant préparée
        var grid: AsciiGrid?
        if let url = track?.imageURL {
            grid = await ArtCache.grid(for: url, cols: 12, rows: 5, message: "", variant: Look.current.style.rawValue)
        }
        if let track {
            let content = ActivityContent(state: CarActivityAttributes.ContentState(track: track, grid: grid), staleDate: nil)
            if activityStarted { await Self.updateActivities(content) }
        }
        reloads += 1
        WidgetCenter.shared.reloadAllTimelines()
        status = track.map { "\($0.isPlaying ? "►" : "▌▌") \($0.title)" } ?? "Rien en cours"
        Journal.note("mode voiture : \(status) → widgets rechargés")
    }
}
