import Foundation

/// 📻 Radio (port de playRadio dans app.js et de mixRadio dans lib.js) : Spotify a fermé ses
/// « recommandations » aux nouvelles applis, alors on cherche nous-mêmes des titres du même genre
/// et des mêmes artistes.
enum Radio {
    /// Le titre choisi, puis 2 titres du même genre pour 1 du même artiste. Sans doublon, ni deux versions
    /// du même morceau (« Titre - Remastered » ou « Titre (Live) » = « Titre »).
    static func mix(seed: SimpleTrack, artistTracks: [SimpleTrack], genreLists: [[SimpleTrack]], max: Int = 30) -> [SimpleTrack] {
        let longest = genreLists.map(\.count).max() ?? 0
        var genres: [SimpleTrack] = []
        for i in 0..<longest { for list in genreLists where i < list.count { genres.append(list[i]) } }
        var order: [SimpleTrack] = []
        var g = 0, a = 0
        while g < genres.count || a < artistTracks.count {
            if g < genres.count { order.append(genres[g]); g += 1 }
            if g < genres.count { order.append(genres[g]); g += 1 }
            if a < artistTracks.count { order.append(artistTracks[a]); a += 1 }
        }
        var seen = Set<String>()
        var out: [SimpleTrack] = []
        for track in [seed] + order {
            let song = songKey(track)
            if seen.contains(track.uri) || seen.contains(song) { continue }
            seen.insert(track.uri)
            seen.insert(song)
            out.append(track)
        }
        return Array(out.prefix(max))
    }

    /// « Titre - Remastered 2011|artiste » -> « titre|artiste » (comme la regex /\s*[-(].*$/ de lib.js)
    static func songKey(_ track: SimpleTrack) -> String {
        var name = track.name.lowercased()
        if let cut = name.firstIndex(where: { $0 == "-" || $0 == "(" }) {
            name = String(name[..<cut]).trimmingCharacters(in: .whitespaces)
        }
        return "\(name)|\(track.artist.lowercased())"
    }

    /// Lance une radio à partir du titre en cours.
    static func start(from track: NowPlaying) async throws {
        guard let uri = track.uri else { return }
        let artists = Array((track.artists ?? []).prefix(3))
        var found: [String] = []
        if let id = artists.first?.id { found = (try? await Spotify.genres(ofArtist: id)) ?? [] }
        let genres = found
        let variety = Int.random(in: 0..<3) * 10 // pas toujours les 10 mêmes titres d'un genre
        async let byArtist = withTaskGroup(of: (Int, [SimpleTrack]).self) { group in
            for (i, artist) in artists.enumerated() {
                group.addTask { (i, await Spotify.searchTracks("artist:\"\(artist.name)\"")) }
            }
            // dans l'ordre des artistes, comme Promise.all dans app.js
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }.sorted { $0.key < $1.key }.flatMap(\.value)
        }
        async let byGenre = withTaskGroup(of: (Int, [SimpleTrack]).self) { group in
            for (i, genre) in genres.prefix(3).enumerated() {
                group.addTask { (i, await Spotify.searchTracks("genre:\"\(genre)\"", offset: variety)) }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }.sorted { $0.key < $1.key }.map(\.value)
        }
        let seed = SimpleTrack(uri: uri, name: track.title, artist: artists.first?.name ?? track.artist)
        let list = mix(seed: seed, artistTracks: await byArtist, genreLists: await byGenre)
        Journal.note("radio : \(list.count - 1) titres proches de « \(track.title) »")
        try await Spotify.play(uris: list.map(\.uri))
    }
}
