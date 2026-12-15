#!/usr/bin/env bash
# llm.asm — image de disque UEFI bare-metal pour RTX 3060 : telecharger, verifier, ecrire sur une cle USB.
#
#   ./iso-3060.sh installer [dossier]       tout en un : telecharge, verifie, demande le disque, ecrit
#   ./iso-3060.sh telecharger [dossier]     telecharge l'image, verifie le SHA-256
#   ./iso-3060.sh ecrire /dev/sdX           ecrit llm-asm-3060-usb.img sur la cle (efface la cle)
#   ./iso-3060.sh lister                    montre les disques USB branches
#
# L'artefact est une IMAGE DE DISQUE (MBR protecteur + GPT + partition EFI FAT32), pas une ISO :
# une ISO El Torito ne boote pas depuis une cle USB. L'image fait 7 090 470 912 octets
# (7,09 Go) ; GitHub plafonne un fichier de release a 2 Gio, elle voyage donc en 4 parties.
set -euo pipefail

VERSION="v1.0.0"
DEPOT="Silexperience210/llm-asm-rtx3060"
SHA256="2c3da792630edd7d5f3ad7efea9346bf535182baa3618456b34675d30113572b"
TAILLE=7090470912
IMAGE="llm-asm-3060-usb.img"
PARTIES="llm-asm-3060-usb.img.part-00 llm-asm-3060-usb.img.part-01 llm-asm-3060-usb.img.part-02 llm-asm-3060-usb.img.part-03"
BASE="https://github.com/${DEPOT}/releases/download/${VERSION}"
IMAGE_SITE="https://silexperience.org/firmware/iso/llm-asm-3060-usb.img"

die() { echo "erreur: $*" >&2; exit 1; }
say() { echo "==> $*"; }

verifier_image() {
    local f="$1"
    [ -f "$f" ] || die "fichier absent: $f"
    local t
    t=$(stat -c%s "$f")
    [ "$t" = "$TAILLE" ] || die "$f fait $t octets, attendu $TAILLE"
    say "empreinte de l'image (7 Go, ~20 s)…"
    local h
    h=$(sha256sum "$f" | cut -d' ' -f1)
    [ "$h" = "$SHA256" ] || die "SHA-256 different : $h (attendu $SHA256)"
    say "empreinte OK : $SHA256"
}

telecharger() {
    local dossier="${1:-$PWD}"
    mkdir -p "$dossier"
    cd "$dossier"

    # 1. le fichier complet depuis le site (un seul flux, reprise possible par Range)
    if [ ! -f "$IMAGE" ] || [ "$(stat -c%s "$IMAGE" 2>/dev/null)" != "$TAILLE" ]; then
        say "téléchargement de l'image complète (reprise possible) : $IMAGE_SITE"
        curl -fL -C - --retry 3 -m 7200 -o "$IMAGE" "$IMAGE_SITE" \
            || say "le téléchargement direct a échoué — repli sur les 4 parties de la release"
    fi
    if [ -f "$IMAGE" ] && [ "$(stat -c%s "$IMAGE")" = "$TAILLE" ]; then
        verifier_image "$IMAGE"
        say "prêt : $dossier/$IMAGE"
        echo
        echo "Écrire sur une clé (l'efface entièrement) :"
        echo "  $0 ecrire /dev/sdX"
        return 0
    fi

    # 2. repli : les 4 parties de la release (GitHub plafonne un fichier a 2 Gio)
    say "repli : 4 parties de la release"
    for p in $PARTIES; do
        local h
        h=$(curl -fsSLI -m 30 "${BASE}/${p}" 2>/dev/null | grep -i '^content-length:' | tail -1 | tr -d '\r' | awk '{print $2}')
        if [ -f "$p" ] && [ "$(stat -c%s "$p")" = "${h:-x}" ]; then
            say "$p deja present ($(stat -c%s "$p") octets)"
            continue
        fi
        say "téléchargement de $p${h:+ ($((h / 1048576)) Mio)}"
        curl -fL --retry 3 -m 7200 -o "$p" "${BASE}/${p}" || die "échec du téléchargement de $p"
    done
    say "assemblage des 4 parties"
    cat llm-asm-3060-usb.img.part-00 llm-asm-3060-usb.img.part-01 \
        llm-asm-3060-usb.img.part-02 llm-asm-3060-usb.img.part-03 > "$IMAGE"
    verifier_image "$IMAGE"
    say "prêt : $dossier/$IMAGE"
    echo
    echo "Écrire sur une clé (l'efface entièrement) :"
    echo "  $0 ecrire /dev/sdX"
}

lister() {
    say "disques USB branchés"
    local disques
    disques=$(lsblk -dn -o NAME,TRAN | awk '$2 == "usb" {print $1}')
    [ -n "$disques" ] || { echo "  aucun disque USB"; return 0; }
    for d in $disques; do
        echo "== /dev/$d"
        lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT "/dev/$d" | sed 's/^/  /'
    done
    echo
    echo "Prendre le disque NU (ex. sdb), pas une partition (sdb1)."
    echo "Si le disque porte des données (FSTYPE/LABEL/point de montage), ce n'est pas la bonne clé."
}

installer() {
    local dossier="${1:-$HOME/llm-asm-3060}"
    say "tout en un : telechargement, verification, ecriture"
    telecharger "$dossier"
    echo
    lister
    echo
    local cible
    read -r -p "Disque cible (ex. /dev/sdb) — Entree pour s'arreter : " cible
    [ -n "$cible" ] || { say "arret : l'image reste dans $dossier, relancer « $0 ecrire /dev/sdX » plus tard"; return 0; }
    ecrire "$cible"
}

ecrire() {
    local cible="${1:-}"
    [ -n "$cible" ] || die "usage: $0 ecrire /dev/sdX (voir « $0 lister »)"
    [ -b "$cible" ] || die "$cible n'est pas un disque (bloc) — voir « $0 lister »"

    local type
    type=$(lsblk -ndo TYPE "$cible" | head -1)
    [ "$type" = "disk" ] || die "$cible est de type '$type', pas un disque complet — donner le disque nu (ex. /dev/sdb), pas une partition"

    local transport
    transport=$(lsblk -ndo TRAN "$cible" 2>/dev/null || echo "")
    [ "$transport" = "usb" ] || die "$cible n'est pas sur USB (transport '$transport') — refus d'écrire sur un disque interne"

    [ -f "$IMAGE" ] || die "$IMAGE introuvable dans $PWD : lancer d'abord « $0 telecharger »"

    local taille_disque
    taille_disque=$(lsblk -bndo SIZE "$cible" | head -1)
    say "$cible : $(lsblk -ndo MODEL "$cible" 2>/dev/null || echo disque) — $((taille_disque / 1000000000)) Go"
    [ "$taille_disque" -ge "$TAILLE" ] || die "$cible est trop petit pour une image de $(($TAILLE / 1000000000)) Go"

    verifier_image "$IMAGE"

    montages=$(lsblk -nprl -o MOUNTPOINT "$cible" | grep -v '^$' || true)
    if [ -n "$montages" ]; then
        echo "Partitions montées sur $cible :" >&2
        echo "$montages" | sed 's/^/  /' >&2
        read -r -p "Démonter ? [o/N] " r
        [ "$r" = "o" ] || die "abandon"
        umount ${montages} 2>/dev/null || say "un démontage a échoué"
    fi

    echo
    echo "TOUT ce qui est sur $cible sera effacé :"
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT "$cible" | sed 's/^/  /'
    read -r -p "Écrire $IMAGE sur $cible ? [taper OUVRIR] " conf
    [ "$conf" = "OUVRIR" ] || die "abandon (rien d'écrit)"

    say "écriture (7 Go, quelques minutes)…"
    dd if="$IMAGE" of="$cible" bs=4M status=progress conv=fsync || die "dd a échoué"
    sync
    say "relecture et comparaison"
    local h
    h=$(head -c "$TAILLE" "$cible" | sha256sum | cut -d' ' -f1)
    [ "$h" = "$SHA256" ] || die "la clé ne relit pas la même empreinte : $h"
    say "clé vérifiée. Redémarrer sur la clé (menu de boot UEFI) pour lancer llm.asm."
    say "Reconstituer la clé avec balenaEtcher ou dd depuis llm-asm-3060-usb.img marche aussi."
}

case "${1:-}" in
    installer)   shift; installer "${1:-}" ;;
    telecharger) shift; telecharger "${1:-}" ;;
    ecrire)      shift; ecrire "${1:-}" ;;
    lister)      lister ;;
    *) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
