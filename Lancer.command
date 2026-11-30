#!/bin/bash
# Mac : double-clique pour lancer Spotify Perso (il faut Python 3 : https://www.python.org/downloads/)
# Première fois seulement, dans le Terminal : chmod +x Lancer.command
cd "$(dirname "$0")"
python3 serveur.py
