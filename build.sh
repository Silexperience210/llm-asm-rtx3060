#!/usr/bin/env bash
# Construit l'ISO UEFI bare-metal llm.asm pour une NVIDIA RTX 3060 (GA106, SM86).
#
#   ./build.sh /chemin/vers/qwen3.5-9b-q4_k_m.gguf [sortie.iso]
#
# Tout ce qui est téléchargé ou compilé reste sous $WORK (défaut : ./work).
set -euo pipefail

MODEL="${1:-}"
OUT="${2:-$PWD/llm-asm-3060.iso}"
WORK="${WORK:-$PWD/work}"
UPSTREAM="https://github.com/alesha-pro/llm.asm.git"
NVIDIA_TAG="610.43.02"
HERE="$(cd "$(dirname "$0")" && pwd)"

die() { echo "erreur: $*" >&2; exit 1; }
say() { echo "==> $*"; }

[ -n "$MODEL" ] || die "usage: ./build.sh <modele.gguf> [sortie.iso]"
[ -f "$MODEL" ] || die "modele introuvable: $MODEL"
mkdir -p "$WORK"

# --- 1. nasm 2.16 (le 3.x ne compile pas le projet : « unknown warning name: push/pop »)
need_nasm="$(command -v nasm || true)"
if [ -n "$need_nasm" ] && "$need_nasm" -v | head -1 | grep -q "version 2.16"; then
    say "nasm 2.16 deja present : $(nasm -v | head -1)"
else
    if [ ! -x "$WORK/nasm216/bin/nasm" ]; then
        say "compilation de nasm 2.16.03 (le nasm systeme est une 3.x ou absent)"
        cd "$WORK"
        curl -fsSL "https://www.nasm.us/pub/nasm/releasebuilds/2.16.03/nasm-2.16.03.tar.xz" -o nasm216.tar.xz
        tar -xf nasm216.tar.xz
        (cd nasm-2.16.03 && ./configure --prefix="$WORK/nasm216" >/dev/null && make -j"$(nproc)" >/dev/null && make install >/dev/null)
        cd "$HERE"
    fi
    export PATH="$WORK/nasm216/bin:$PATH"
    say "nasm utilise : $(nasm -v | head -1)"
fi

# --- 2. mtools (mcopy/mmd, utilises par pack_iso.sh) — installe sans root si absent
if ! command -v mcopy >/dev/null; then
    say "mtools absent : extraction du paquet dans $WORK/mtools"
    mkdir -p "$WORK/mtools/deb" "$WORK/mtools/root"
    (cd "$WORK/mtools/deb" && apt-get download mtools >/dev/null)
    dpkg -x "$WORK"/mtools/deb/mtools_*.deb "$WORK/mtools/root"
    export PATH="$WORK/mtools/root/usr/bin:$PATH"
fi

# --- 3. depot amont + patch fixtures
if [ ! -d "$WORK/llm.asm/.git" ]; then
    say "clonage de l'amont"
    git clone -q --depth 1 "$UPSTREAM" "$WORK/llm.asm"
fi
cd "$WORK/llm.asm"
if ! grep -q "VERSION LOCALE" 00-engine/baremetal/tests/fixtures.py; then
    say "application du patch fixtures (accepte un GGUF et le firmware du pilote local)"
    git apply "$HERE/patches/0001-fixtures-accept-real-media.patch"
fi
cd 00-engine/baremetal

# --- 4. source NVIDIA (blobs ga102)
if [ ! -d "build/open-gpu-kernel-modules-$NVIDIA_TAG" ]; then
    say "telechargement des sources open-gpu-kernel-modules $NVIDIA_TAG"
    mkdir -p build
    curl -fsSL "https://codeload.github.com/NVIDIA/open-gpu-kernel-modules/tar.gz/refs/tags/$NVIDIA_TAG" -o build/ogkm.tar.gz
    tar -xzf build/ogkm.tar.gz -C build
fi

# --- 5. firmware GSP du pilote installe
GSP="$(ls -1 /lib/firmware/nvidia/*/gsp_ga10x.bin 2>/dev/null | sort -V | tail -1 || true)"
[ -n "$GSP" ] || die "aucun gsp_ga10x.bin sous /lib/firmware/nvidia/*/"
say "firmware GSP : $GSP ($(stat -c%s "$GSP") octets)"

# --- 6. construction
cd "$WORK/llm.asm/00-engine"
say "construction de l'ISO (le modele est ecrit dedans : ~1 min + temps d'ecriture)"
make iso MODEL="$MODEL" TARGET=nvidia-ga10x GSP_FIRMWARE="$GSP" OUT="$OUT"

say "termine : $OUT ($(stat -c%s "$OUT") octets)"
echo
echo "Verifications :"
echo "  superbloc : $(dd if="$OUT" bs=1 skip=$((104*1024*1024)) count=8 2>/dev/null)"
echo "  magic du modele a 104 Mio + 4096 : $(dd if="$OUT" bs=1 skip=$((104*1024*1024+4096)) count=4 2>/dev/null)"
