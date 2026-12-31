#!/bin/sh
# Fabrication HositKeep.
# Usage :
#   ./build.sh            -> .deb rootless (jailbreak / TrollStore)
#   ./build.sh sideload   -> dylib seule, à injecter dans un IPA Instagram
# Prérequis : Theos installé (https://theos.dev), SDK iOS 16.5 dans ~/theos/sdks
set -eu
cd "$(dirname "$0")"

if [ -z "${THEOS:-}" ]; then
    if [ -d "$HOME/theos" ]; then
        THEOS="$HOME/theos"
        export THEOS
    else
        echo "Erreur : Theos introuvable. Installe Theos puis relance." >&2
        exit 1
    fi
fi

# Vérifications avant compilation (syntaxe, compatibilité entre fichiers)
python3 tests/verify.py

case "${1:-deb}" in
    deb)
        make clean
        make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
        echo "Paquet fabriqué dans packages/"
        ls -1 packages/
        ;;
    sideload)
        make clean
        make FINALPACKAGE=1
        echo "Dylib fabriquée :"
        find .theos -name 'HositKeep.dylib' -print
        ;;
    *)
        echo "Usage : ./build.sh [deb|sideload]" >&2
        exit 1
        ;;
esac
