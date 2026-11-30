# Lancer : py test_son.py
import numpy as np

from son import FFT, RATE, analyse

t = np.arange(FFT) / RATE
bass = analyse(0.5 * np.sin(2 * np.pi * 60 * t))
treble = analyse(0.5 * np.sin(2 * np.pi * 6000 * t))
silence = analyse(np.zeros(FFT))

assert len(bass["s"]) == 48
assert bass["b"] > 0.9 and bass["h"] < 0.2, bass
assert treble["h"] > 0.9 and treble["b"] < 0.2, treble
assert bass["s"].index(max(bass["s"])) < 10, "la basse allume les barres de gauche"
assert treble["s"].index(max(treble["s"])) > 35, "l'aigu allume les barres de droite"
assert silence == {"b": 0.0, "m": 0.0, "h": 0.0, "s": [0.0] * 48}
print("OK : tests du son passent")
