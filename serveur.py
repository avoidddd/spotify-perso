# Petit serveur local : Spotify exige que la page tourne sur http://127.0.0.1:8899/
# Il envoie aussi le son du navigateur découpé en fréquences au mode Musique (adresse /son).
import http.server
import os
import time
import webbrowser

try:
    import son  # mode Musique : capture du son de Windows (WASAPI)
except (ImportError, OSError, AttributeError):  # Mac : ctypes.WinDLL n'existe pas
    son = None

PORT = 8899
URL = f"http://127.0.0.1:{PORT}/"
FRAME_DELAY = 0.02  # 50 envois par seconde vers la page


class Handler(http.server.SimpleHTTPRequestHandler):
    # sans ça, le navigateur peut garder l'ancien style.css après une modif
    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def do_GET(self):
        if self.path != "/son":
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        if son is None:
            self.wfile.write("event: erreur\ndata: Le mode Musique ne marche que sur Windows.\n\n".encode())
            return
        son.start()
        try:
            while True:
                if son.problem():
                    self.wfile.write(f"event: erreur\ndata: Windows refuse d'écouter le navigateur ({son.problem()}).\n\n".encode())
                    return
                self.wfile.write(f"data: {son.latest()}\n\n".encode())
                self.wfile.flush()
                time.sleep(FRAME_DELAY)
        except ConnectionError:
            pass  # page fermée ou rechargée


if __name__ == "__main__":
    os.chdir(os.path.dirname(os.path.abspath(__file__)))
    try:
        server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    except OSError:
        print(f"Le port {PORT} est déjà pris : Spotify Perso est sûrement déjà lancé. J'ouvre juste la page.")
        webbrowser.open(URL)
        raise SystemExit

    print(f"Spotify Perso tourne sur {URL}  (ferme cette fenêtre pour l'arrêter)")
    print("Mode Musique :", "écoute uniquement le son du navigateur" if son else "indisponible (Windows seulement)")
    webbrowser.open(URL)
    server.serve_forever()
