// Tests de Radio.mix (mêmes cas que lib.test.js). Lancer : ios/SpotifyPerso/Tests/lancer.sh
import Foundation

@main
struct RadioTests {
    static func song(_ id: String, _ name: String, _ artist: String = "A") -> SimpleTrack {
        SimpleTrack(uri: "spotify:track:" + id, name: name, artist: artist)
    }

    static func check(_ ok: Bool, _ what: String) {
        if !ok { print("ÉCHEC :", what); exit(1) }
    }

    static func main() {
        let seed = song("s", "Seed")
        let radio = Radio.mix(
            seed: seed,
            artistTracks: [song("s", "Seed"), song("a1", "Autre"), song("a2", "Seed - Remastered 2011"), song("a3", "Troisième")],
            genreLists: [[song("g1", "Pop 1", "B"), song("g2", "Pop 2", "C")], [song("h1", "Dance 1", "D"), song("g1", "Pop 1", "B")]])
        // g1 h1 [s doublon] g2 [g1 doublon] a1 [a2 = 2e version de Seed] a3
        check(radio.map { String($0.uri.split(separator: ":")[2]) } == ["s", "g1", "h1", "g2", "a1", "a3"], "ordre de la radio")
        check(Radio.mix(seed: seed, artistTracks: [], genreLists: [], max: 30).count == 1, "rien trouvé : juste le titre choisi")
        check(Radio.mix(seed: seed, artistTracks: (0..<50).map { song("x\($0)", "T\($0)") }, genreLists: [], max: 30).count == 30, "30 titres au plus")
        print("OK : tous les tests de la radio passent")
    }
}
