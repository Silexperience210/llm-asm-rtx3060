# llm-asm-rtx3060

Construire l'ISO UEFI bare-metal de [llm.asm](https://github.com/alesha-pro/llm.asm) pour une
**NVIDIA RTX 3060** (GA106, SM86), avec un GGUF Qwen3.5-9B, et vérifier qu'elle démarre.

llm.asm est un moteur d'inférence écrit en NASM x86-64, avec ses kernels GPU en SASS SM86
assemblés à la main. Il démarre en UEFI sans système d'exploitation, charge le modèle depuis le
disque par BlockIO, et sert un TUI 1280×800 (avec un HUD GPU) ainsi qu'une API OpenAI sur le
réseau (`:8080`).

## Ce que ce dépôt apporte

La RTX 3060 est **déjà** une cible de l'amont : `00-engine/baremetal/drivers/nvidia_ga10x/pci_ids.inc`
porte `GPU_SKU 0x10de, 0x2503, 1, k_sku_3060, k_tdp_170w` (GA106), la 3090 étant GA102 — même ISA
SM86, même firmware `gsp_ga10x.bin`, même chemin de code. Il n'y a donc rien à porter.

Ce dépôt contient la recette exacte et les quatre obstacles rencontrés en la construisant :

| # | Obstacle | Solution |
|---|---|---|
| 1 | nasm **3.x** (Ubuntu 26.04) refuse le projet : `unknown warning name: push/pop` sur les `endstruc` de `r610_structs.inc` | compiler **nasm 2.16.03** (la CI amont utilise le 2.16 d'ubuntu-latest) |
| 2 | `baremetal/tests/fixtures.py` exige les SHA-256 des fichiers de la machine de l'auteur : modèle ASML v2 (`magic ASML`, `14dc92c1…`) et GSP **610.43.02** (84 277 400 o, `00da3fd9…`) | `patches/0001-fixtures-accept-real-media.patch` : garder le calcul SHA-256/CRC32/longueur, prendre le magic du fichier, ne plus comparer le SHA |
| 3 | le firmware du pilote installé est en **595.112.07** (72 849 392 o), pas en 610.43.02 | utilisable : le code détecte à l'exécution `NV_CHANNEL_ALLOC_PARAMS` R610 (376 o) **et** R595 (368 o), cf. `00-engine/PORTING_SM89.md` |
| 4 | `build/ga102_blobs.inc` exige la source NVIDIA | télécharger `open-gpu-kernel-modules` tag `610.43.02` dans `00-engine/baremetal/build/` |

`MODEL.DAT` (format ASML) reste un vestige du mode M0 : en mode Qwen35, le modèle vit dans le
superbloc `ASMLGGUF` posé à 104 Mio + 4096, lu par BlockIO.

## Prérequis

- `nasm` : **2.16** (voir `build.sh`, qui compile 2.16.03 si le nasm du système est en 3.x)
- `binutils`, `dosfstools`, `mtools`, `xorriso`, `sgdisk`, `python3`, `curl`
- le firmware GSP de votre pilote : `/lib/firmware/nvidia/<version>/gsp_ga10x.bin`
- un GGUF **Qwen3.5-9B** tenant dans 12 Go (testé : Q4_K_M, 6,98 Go). Le 35B-A3B en Q4 fait
  20,5 GiB : c'est la taille de la 3090, pas de la 3060.
- une clé USB **dédiée** de 16 Go ou plus

## Construire

```sh
./build.sh /chemin/vers/qwen3.5-9b-q4_k_m.gguf
```

Produit `llm-asm-3060.iso` (~7,1 Go, `BOOTX64_QWEN35.EFI` de 708 Ko, superbloc `ASMLGGUF`).

## Vérifier

```sh
# superbloc : doit renvoyer ASMLGGUF, puis GGUF à +4096, puis la taille du modèle en u64 à +8
dd if=llm-asm-3060.iso bs=1 skip=$((104*1024*1024)) count=8
```

Boot UEFI exercé dans QEMU/OVMF (KVM non nécessaire) :

```sh
qemu-system-x86_64 -machine q35 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file=ovmf-vars.fd \
  -cdrom llm-asm-3060.iso -display none -serial stdio -no-reboot
```

Attendu : `M0 EFI x64 / boot-device filesystem`, `DIR64 checked, loaded image base=…`, puis
`M0 ERROR 0000000000000000`. **C'est normal** : QEMU n'a pas de `10de:2503` sur le bus PCI, la
détection s'arrête là. Ce test valide le chargeur, pas l'inférence.

## Booter sur la carte

```sh
lsblk -o NAME,SIZE,TRAN,FSTYPE,MOUNTPOINT,LABEL     # d'abord : identifier la clé, vérifier qu'elle est vide
sudo dd if=llm-asm-3060.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

Écrire sur une clé l'efface entièrement. Au boot, l'OS règle seul sa longueur de contexte
(64K → 32K → 16K → 8K → 4K) sur la VRAM réellement libre, et expose le TUI + l'API LAN.

## Limites connues

- aucune mesure de débit n'est publiée ici : les chiffres amont sont pris sur une 3090
  (105 tok/s sur Qwen3.5-9B). La 3060 a ~2,6× moins de bande mémoire (360 contre 936 Go/s) —
  à mesurer, pas à annoncer.
- le pilote réseau bare-metal ne vise que le Realtek `10ec:8168` avec XID `0x541`, et l'Intel
  `e1000/e1000e` (`8086:100E/10D3/100F/1004`) : sur d'autres contrôleurs, pas d'API LAN
  (le TUI reste utilisable sur l'écran et sur COM1).

## Licence

MIT, comme l'amont : [alesha-pro/llm.asm](https://github.com/alesha-pro/llm.asm).
