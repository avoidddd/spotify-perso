# Mode Musique : écoute UNIQUEMENT le son du navigateur (Brave, Chrome, Edge...) et le découpe en fréquences.
# Windows 11 sait capter le son d'un seul programme (WASAPI « process loopback ») : le micro, Discord
# ou les jeux ne font donc pas bouger le fond. Aucun module à installer (ctypes + numpy).
import ctypes
import json
import threading
import time
import uuid
from ctypes import wintypes as wt

import numpy as np

RATE = 48000
FFT = 2048  # ~43 ms de son par analyse (assez pour bien séparer les basses)
EDGES = np.geomspace(30, 16000, 49)  # 48 barres, des basses (30 Hz) aux aigus (16 kHz)
BANDS = {"b": (30, 150), "m": (300, 2000), "h": (4000, 12000)}  # basses, médiums, aigus
BROWSERS = {"brave.exe", "chrome.exe", "msedge.exe", "firefox.exe", "opera.exe", "vivaldi.exe"}
_FREQS = np.fft.rfftfreq(FFT, 1 / RATE)
_WINDOW = np.hanning(FFT)
_BIN = RATE / FFT


def to_level(amplitude):
    """Amplitude -> niveau 0..1 en décibels (-80 dB = 0, -20 dB = 1)."""
    db = 20 * np.log10(np.asarray(amplitude) + 1e-9)
    return np.clip((db + 80) / 60, 0, 1)


def analyse(samples):
    """FFT échantillons mono -> {"b", "m", "h": niveaux 0..1, "s": 48 barres 0..1}."""
    spec = np.abs(np.fft.rfft(samples * _WINDOW)) / FFT
    bars = []
    for lo, hi in zip(EDGES[:-1], EDGES[1:]):
        first = int(lo / _BIN)
        bars.append(spec[first:max(first + 1, int(np.ceil(hi / _BIN)))].max())
    frame = {k: float(to_level(spec[(_FREQS >= lo) & (_FREQS < hi)].max())) for k, (lo, hi) in BANDS.items()}
    frame["s"] = [round(float(v), 2) for v in to_level(bars)]
    return frame


SILENCE = json.dumps(analyse(np.zeros(FFT)))

# ---------- Windows : trouver le navigateur ----------
_kernel32 = ctypes.WinDLL("kernel32")
_kernel32.CreateToolhelp32Snapshot.restype = wt.HANDLE
_kernel32.CreateToolhelp32Snapshot.argtypes = (wt.DWORD, wt.DWORD)
_kernel32.Process32FirstW.argtypes = _kernel32.Process32NextW.argtypes = (wt.HANDLE, ctypes.c_void_p)
_kernel32.CloseHandle.argtypes = (wt.HANDLE,)


class _ProcessEntry(ctypes.Structure):
    _fields_ = [("dwSize", wt.DWORD), ("cntUsage", wt.DWORD), ("pid", wt.DWORD), ("heap", ctypes.c_size_t),
                ("module", wt.DWORD), ("threads", wt.DWORD), ("parent", wt.DWORD), ("priority", ctypes.c_long),
                ("flags", wt.DWORD), ("exe", wt.WCHAR * 260)]


def browser_roots():
    """PID des navigateurs ouverts (le programme principal, dont dépendent tous ses onglets)."""
    snapshot = _kernel32.CreateToolhelp32Snapshot(0x2, 0)  # 0x2 = liste des programmes
    entry = _ProcessEntry(dwSize=ctypes.sizeof(_ProcessEntry))
    processes = {}
    ok = _kernel32.Process32FirstW(snapshot, ctypes.byref(entry))
    while ok:
        processes[entry.pid] = (entry.exe.lower(), entry.parent)
        ok = _kernel32.Process32NextW(snapshot, ctypes.byref(entry))
    _kernel32.CloseHandle(snapshot)
    return [pid for pid, (exe, parent) in processes.items()
            if exe in BROWSERS and processes.get(parent, ("",))[0] != exe]


# ---------- Windows : capter le son d'un programme (WASAPI process loopback) ----------
HRESULT = ctypes.c_long
_ole32 = ctypes.OleDLL("ole32")
_mmdevapi = ctypes.OleDLL("Mmdevapi")


class _Guid(ctypes.Structure):
    _fields_ = [("d1", wt.DWORD), ("d2", wt.WORD), ("d3", wt.WORD), ("d4", ctypes.c_ubyte * 8)]

    @classmethod
    def of(cls, text):
        u = uuid.UUID(text)
        return cls(u.fields[0], u.fields[1], u.fields[2], (ctypes.c_ubyte * 8)(*u.bytes[8:]))


_IID_UNKNOWN = _Guid.of("00000000-0000-0000-C000-000000000046")
_IID_AGILE = _Guid.of("94EA2B94-E9CC-49E0-C0FF-EE64CA8F5B90")
_IID_HANDLER = _Guid.of("41D949AB-9862-444A-80F6-C261334DA5EB")
_IID_AUDIO_CLIENT = _Guid.of("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2")
_IID_CAPTURE_CLIENT = _Guid.of("C8ADBD64-E71E-48A0-A4DE-185C395CD317")


class _LoopbackParams(ctypes.Structure):
    _fields_ = [("pid", wt.DWORD), ("mode", ctypes.c_int)]


class _ActivationParams(ctypes.Structure):
    _fields_ = [("kind", ctypes.c_int), ("loopback", _LoopbackParams)]


class _Blob(ctypes.Structure):
    _fields_ = [("size", wt.ULONG), ("data", ctypes.c_void_p)]


class _PropVariant(ctypes.Structure):
    _fields_ = [("vt", wt.USHORT), ("r1", wt.USHORT), ("r2", wt.USHORT), ("r3", wt.USHORT), ("blob", _Blob)]


class _WaveFormat(ctypes.Structure):
    _pack_ = 1
    _fields_ = [("tag", wt.WORD), ("channels", wt.WORD), ("rate", wt.DWORD), ("bytes_per_sec", wt.DWORD),
                ("block", wt.WORD), ("bits", wt.WORD), ("extra", wt.WORD)]


class _ComObject(ctypes.Structure):
    _fields_ = [("vtable", ctypes.c_void_p)]


_mmdevapi.ActivateAudioInterfaceAsync.argtypes = (
    wt.LPCWSTR, ctypes.POINTER(_Guid), ctypes.POINTER(_PropVariant), ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p))
_alive = []  # objets passés à Windows : on les garde en mémoire


def _method(obj, index, *argtypes):
    """Méthode numéro `index` d'une interface COM, prête à appeler avec obj en premier argument."""
    vtable = ctypes.cast(obj, ctypes.POINTER(ctypes.POINTER(ctypes.c_void_p)))[0]
    fn = ctypes.WINFUNCTYPE(HRESULT, ctypes.c_void_p, *argtypes)(vtable[index])

    def call(*args):
        hr = fn(obj, *args)
        if hr < 0:
            raise OSError(f"erreur audio Windows 0x{hr & 0xFFFFFFFF:08X}")
        return hr
    return call


def _completion_handler(done):
    """Petit objet COM que Windows appelle quand l'activation est finie."""
    known = {bytes(_IID_UNKNOWN), bytes(_IID_AGILE), bytes(_IID_HANDLER)}

    def query(this, iid, out):
        if bytes(iid.contents) in known:
            out[0] = this
            return 0
        out[0] = None
        return -2147467262  # E_NOINTERFACE

    funcs = (ctypes.WINFUNCTYPE(HRESULT, ctypes.c_void_p, ctypes.POINTER(_Guid), ctypes.POINTER(ctypes.c_void_p))(query),
             ctypes.WINFUNCTYPE(wt.ULONG, ctypes.c_void_p)(lambda this: 1),
             ctypes.WINFUNCTYPE(wt.ULONG, ctypes.c_void_p)(lambda this: 1),
             ctypes.WINFUNCTYPE(HRESULT, ctypes.c_void_p, ctypes.c_void_p)(lambda this, op: done.set() or 0))
    vtable = (ctypes.c_void_p * 4)(*[ctypes.cast(f, ctypes.c_void_p) for f in funcs])
    handler = _ComObject(ctypes.cast(vtable, ctypes.c_void_p))
    _alive.append((funcs, vtable, handler))
    return handler


def _open_capture(pid):
    """Capture du son du programme `pid` et de ses sous-programmes, en 48 kHz stéréo 16 bits."""
    params = _ActivationParams(1, _LoopbackParams(pid, 0))  # 1 = capture par programme, 0 = avec ses sous-programmes
    prop = _PropVariant(vt=65, blob=_Blob(ctypes.sizeof(params), ctypes.cast(ctypes.pointer(params), ctypes.c_void_p)))
    done = threading.Event()
    handler = _completion_handler(done)
    operation = ctypes.c_void_p()
    _mmdevapi.ActivateAudioInterfaceAsync("VAD\\Process_Loopback", ctypes.byref(_IID_AUDIO_CLIENT), ctypes.byref(prop),
                                          ctypes.addressof(handler), ctypes.byref(operation))
    if not done.wait(5):
        raise OSError("Windows n'a pas répondu")
    result, client = HRESULT(), ctypes.c_void_p()
    _method(operation, 3, ctypes.POINTER(HRESULT), ctypes.POINTER(ctypes.c_void_p))(ctypes.byref(result), ctypes.byref(client))
    if result.value < 0:
        raise OSError(f"capture refusée 0x{result.value & 0xFFFFFFFF:08X}")
    fmt = _WaveFormat(1, 2, RATE, RATE * 4, 4, 16, 0)
    flags = 0x00020000 | 0x80000000 | 0x08000000  # loopback + conversion automatique du format
    _method(client, 3, ctypes.c_int, wt.DWORD, ctypes.c_longlong, ctypes.c_longlong, ctypes.POINTER(_WaveFormat), ctypes.c_void_p)(
        0, flags, 2_000_000, 0, ctypes.byref(fmt), None)
    capture = ctypes.c_void_p()
    _method(client, 14, ctypes.POINTER(_Guid), ctypes.POINTER(ctypes.c_void_p))(ctypes.byref(_IID_CAPTURE_CLIENT), ctypes.byref(capture))
    _method(client, 10)()  # Start
    return client, capture


# ---------- Écoute en continu ----------
_frames = {}  # pid du navigateur -> (heure, volume récent, dernière analyse)
_active = set()
errors = {}  # pid -> message, si Windows refuse la capture
_lock = threading.Lock()
_started = False


def _capture(pid):
    try:
        _ole32.CoInitializeEx(None, 0)  # COM en mode multi-thread pour ce thread
        client, capture = _open_capture(pid)
        packet = _method(capture, 5, ctypes.POINTER(ctypes.c_uint32))
        get = _method(capture, 3, ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_uint32),
                      ctypes.POINTER(wt.DWORD), ctypes.c_void_p, ctypes.c_void_p)
        give_back = _method(capture, 4, ctypes.c_uint32)
        size, data, count, flags = ctypes.c_uint32(), ctypes.c_void_p(), ctypes.c_uint32(), wt.DWORD()
        buffer, volume = np.zeros(FFT), 0.0
        while True:
            chunks = []
            packet(ctypes.byref(size))
            while size.value:
                get(ctypes.byref(data), ctypes.byref(count), ctypes.byref(flags), None, None)
                n = count.value
                if flags.value & 0x2 or not data.value:  # 0x2 = paquet silencieux
                    chunks.append(np.zeros(n))
                else:
                    pcm = np.ctypeslib.as_array(ctypes.cast(data, ctypes.POINTER(ctypes.c_int16)), shape=(n * 2,))
                    chunks.append(pcm.reshape(-1, 2).mean(axis=1) / 32768)  # copie avant de rendre le paquet
                give_back(n)
                packet(ctypes.byref(size))
            if chunks:
                block = np.concatenate(chunks)
                buffer = np.concatenate([buffer, block])[-FFT:]
                volume = max(float(np.abs(block).max(initial=0)), volume * 0.98)
                _frames[pid] = (time.monotonic(), volume, analyse(buffer))
            time.sleep(0.01)
    except Exception as err:  # navigateur fermé ou capture refusée : on n'arrête pas le serveur
        errors[pid] = str(err)
        print(f"(son) navigateur {pid} : {err}")
    finally:
        _active.discard(pid)
        _frames.pop(pid, None)


def _watch():
    """Cherche les navigateurs toutes les 5 s (un navigateur relancé change de numéro)."""
    while True:
        for pid in browser_roots():
            if pid not in _active:
                _active.add(pid)
                threading.Thread(target=_capture, args=(pid,), daemon=True).start()
        time.sleep(5)


def start():
    """Lance l'écoute (une seule fois)."""
    global _started
    with _lock:
        if not _started:
            _started = True
            threading.Thread(target=_watch, daemon=True).start()


def problem():
    """Message d'erreur si aucune capture ne marche, sinon None."""
    return None if _frames or not errors else next(iter(errors.values()))


def latest():
    """Analyse du navigateur le plus fort (son des 0,3 dernières secondes), en JSON."""
    now = time.monotonic()
    recent = [f for f in list(_frames.values()) if now - f[0] < 0.3]
    return json.dumps(max(recent, key=lambda f: f[1])[2]) if recent else SILENCE
