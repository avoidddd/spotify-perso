#!/bin/zsh
# Tests de la radio, sur le Mac (pas besoin du simulateur) : ./ios/SpotifyPerso/Tests/lancer.sh
cd ${0:a:h}/.. && out=$(mktemp -d) && \
swiftc -swift-version 6 -parse-as-library -o $out/tests Tests/RadioTests.swift Shared/Radio.swift Shared/Spotify.swift Shared/Model.swift Shared/Config.swift \
  -Xfrontend -disable-availability-checking 2>&1 | grep error; $out/tests
