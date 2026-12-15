# llm-asm-rtx3060

ISO UEFI **bare-metal** du moteur d'inférence [llm.asm](https://github.com/alesha-pro/llm.asm)
pour la **NVIDIA RTX 3060** (GA106, SM86), avec un GGUF Qwen3.5-9B : la machine démarre sans
système d'exploitation, charge le modèle depuis le disque par BlockIO, et sert un TUI 1280×800
(avec HUD GPU) plus une API OpenAI sur le réseau (`:8080`).

`llm.asm` est écrit en NASM x86-64 — zéro C, zéro libc, zéro CUDA — avec ses kernels GPU en
SASS SM86 assemblés à la main.

| | |
|---|---|
| Dépôt amont | [alesha-pro/llm.asm](https://github.com/alesha-pro/llm.asm) (MIT) |
| Cible | RTX 3060 · GA106 · `10de:2503` · sm86 |
| ISO publiée | 7 089 094 656 o — SHA-256 `dcdba0ec488f8ae2636659e536264a4f7fd3d7502e3abedb01d8f05d4bd33cd4` |
| Chargeur UEFI | `BOOTX64_QWEN35.EFI`, 708 Kio |
| Modèle testé | Qwen3.5-9B Q4_K_M, 6,98 Go |
| Licence | MIT |

---

## 1. Ce que ce dépôt apporte

La RTX 3060 est **déjà** une cible de l'amont : `00-engine/baremetal/drivers/nvidia_ga10x/pci_ids.inc`
porte `GPU_SKU 0x10de, 0x2503, 1, k_sku_3060, k_tdp_170w`. La 3090 est GA102, la 3060 GA106 :
même ISA SM86, même firmware `gsp_ga10x.bin`, même chemin de code. **Aucun portage n'est à faire.**

Ce dépôt contient la recette exacte et les quatre obstacles qui se dressent en la suivant :

| # | Obstacle | Correctif |
|---|---|---|
| 1 | **nasm 3.x** (Ubuntu 26.04) refuse le projet : `error: unknown warning name: push/pop` sur les `endstruc` de `r610_structs.inc` | compiler **nasm 2.16.03** — la version de la CI amont |
| 2 | `baremetal/tests/fixtures.py` exige les SHA-256 des fichiers de la machine de l'auteur : modèle ASML v2 (`magic ASML`, `14dc92c1…`) et GSP **610.43.02** (`84 277 400` o, `00da3fd9…`) | [`patches/0001-fixtures-accept-real-media.patch`](patches/0001-fixtures-accept-real-media.patch) : garde le calcul SHA-256/CRC32/longueur, prend le magic du fichier, ne compare plus le SHA |
| 3 | le firmware du pilote installé est en **595.112.07** (`72 849 392` o), pas en 610.43.02 | utilisable tel quel : le code détecte à l'exécution `NV_CHANNEL_ALLOC_PARAMS` R610 (376 o) **et** R595 (368 o) — cf. `00-engine/PORTING_SM89.md` |
| 4 | `build/ga102_blobs.inc` exige la source NVIDIA | télécharger `open-gpu-kernel-modules` tag `610.43.02` dans `00-engine/baremetal/build/` |

> `MODEL.DAT` (format ASML) est un vestige du mode M0. En mode Qwen35, le modèle vit dans le
> **superbloc `ASMLGGUF`** posé à 104 Mio + 4096, lu par BlockIO.

---

## 2. État des faits

Ce qui a été **mesuré ici**, et ce qui ne l'a pas été.

| Point | État |
|---|---|
| ISO construite sur cette machine | **oui** — 7 089 094 656 o, superbloc `ASMLGGUF` relu, `GGUF` à `104 Mio + 4096` |
| Chargeur UEFI exécuté | **oui**, dans QEMU/OVMF : `M0 EFI x64 / boot-device filesystem` → `DIR64 checked, loaded image base=…` → `M0 ERROR 0…` — l'arrêt est attendu, QEMU n'a pas de `10de:2503` |
| Boot réel sur une 3060 | **non** — pas encore essayé sur la carte |
| Débit en tokens/s sur 3060 | **non mesuré**. Les chiffres amont sont pris sur une 3090 (105 tok/s sur Qwen3.5-9B) ; la 3060 a ~2,6× moins de bande mémoire (360 contre 936 Go/s) |
| Installation depuis les 4 parties de la release | **oui** — assemblage et SHA-256 vérifiés |

---

## 3. Matériel et prérequis

**Pour booter** : une RTX 3060 (ou toute Ampere GA10x), un PC en UEFI, ≥ 1,5× la taille du GGUF
en RAM pour le constructeur d'ISO, une clé USB **dédiée** de 16 Go ou plus.

**Pour construire** : `nasm` **2.16**, `binutils`, `dosfstools`, `mtools`, `xorriso`, `sgdisk`,
`python3`, `curl`, le firmware GSP de votre pilote (`/lib/firmware/nvidia/*/gsp_ga10x.bin`), et
un GGUF Qwen3.5-9B tenant dans 12 Go (testé : Q4_K_M, 6,98 Go).

> Le 35B-A3B en Q4 fait 20,5 GiB : c'est la taille de la 3090, pas de la 3060.

---

## 4. Écrire la clé et démarrer

### 4.1 Depuis la release, en une commande

```sh
curl -fsSLO https://raw.githubusercontent.com/Silexperience210/llm-asm-rtx3060/main/iso-3060.sh
chmod +x iso-3060.sh
./iso-3060.sh installer
```

`installer` telecharge l'ISO, verifie le SHA-256, liste les disques USB et demande lequel ecrire.
Entree vide a la question = arret sans rien ecrire.

**Deux sources, dans cet ordre :**

1. le fichier complet sur le site — un seul flux de 7,09 Go, **reprise possible** (Range) :
   <https://silexperience.org/firmware/iso/llm-asm-3060.iso>
2. repli : les 4 parties de la release GitHub (un fichier de release est plafonne a 2 Gio)

Les trois etapes se font aussi une par une :

```sh
./iso-3060.sh telecharger            # ISO complète (ou 4 parties), assemblage, SHA-256 vérifié
./iso-3060.sh lister                 # disques USB branchés
./iso-3060.sh ecrire /dev/sdX        # écrit l'ISO sur la clé (efface la clé)
```

> Pas de webflasher dans le navigateur : **WebUSB refuse les interfaces de classe stockage de
> masse** (`isProtectedClass`), et WebSerial ne parle qu'à des ports série. C'est bon pour un
> ESP32 (c'est ce que fait la page /firmware/ du site pour le NerdQAxe++), pas pour une clé USB.

Le script :

- refuse un **disque interne** (transport ≠ `usb`) et une **partition** (`sdc1` au lieu de `sdc`) ;
- refuse un disque plus petit que 7,09 Go ;
- démonte les partitions montées, liste ce qui sera effacé, et demande `OUVRIR` avant d'écrire ;
- relit le début du disque après `dd` et compare le SHA-256.

### 4.2 Construire soi-même

```sh
./build.sh /chemin/vers/qwen3.5-9b-q4_k_m.gguf
```

`build.sh` compile nasm 2.16.03 si le nasm du système est en 3.x, extrait mtools sans root,
clone l'amont, applique le patch, télécharge la source NVIDIA, trouve le firmware du pilote
installé, et lance la construction. Sortie : `llm-asm-3060.iso`.

### 4.3 Démarrer

Menu de boot UEFI → la clé. Le menu de l'amont propose le TUI 1280×800 sur l'écran et sur COM1.
L'OS règle seul sa longueur de contexte (64K → 32K → 16K → 8K → 4K) sur la VRAM réellement libre.

Commandes dans l'OS : `/clear` · `/think` · `/stats` · `/net` · `/help` · `/shell` · `/reboot` · `/shutdown`.

---

## 5. Vérifier

```sh
# 1. le superbloc : doit répondre ASMLGGUF
dd if=llm-asm-3060.iso bs=1 skip=$((104*1024*1024)) count=8

# 2. le modèle commence bien à +4096 : doit répondre GGUF
dd if=llm-asm-3060.iso bs=1 skip=$((104*1024*1024+4096)) count=4

# 3. la taille du modèle inscrite dans le superbloc (u64 à +8) : 6979975392
dd if=llm-asm-3060.iso bs=1 skip=$((104*1024*1024+8)) count=8 | od -An -tu8

# 4. l'empreinte complète
sha256sum llm-asm-3060.iso
# dcdba0ec488f8ae2636659e536264a4f7fd3d7502e3abedb01d8f05d4bd33cd4
```

**Le chargeur, sans carte NVIDIA** (QEMU + OVMF, KVM inutile) :

```sh
cp /usr/share/OVMF/OVMF_VARS_4M.fd ovmf-vars.fd
qemu-system-x86_64 -machine q35 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file=ovmf-vars.fd \
  -cdrom llm-asm-3060.iso -display none -serial stdio -no-reboot
```

Attendu :

```
BdsDxe: starting Boot0002 "UEFI QEMU DVD-ROM"
M0 EFI x64 / boot-device filesystem
DIR64 checked, loaded image base=00000000796AF000
M0 ERROR 0000000000000000
```

`M0 ERROR` est **normal** : il n'y a pas de `10de:2503` sur le bus PCI de QEMU. Ce test valide le
chargeur, pas l'inférence.

---

## 6. Dépannage

| Symptôme | Cause | Correctif |
|---|---|---|
| `unknown warning name: push/pop` dans `r610_structs.inc` | nasm 3.x | mettre nasm **2.16.03** en tête du `PATH` (`build.sh` le fait) |
| `AssertionError` ligne 18 de `fixtures.py` | SHA-256 attendus de la machine de l'auteur | appliquer le patch (voir §1, ligne 2) |
| `extract_ga102_blobs.py` : source absente | `open-gpu-kernel-modules` non téléchargé | extraire `ogkm.tar.gz` dans `00-engine/baremetal/build/` |
| `M0 ERROR` dans QEMU | pas de GPU NVIDIA dans QEMU | normal — tester sur la carte |
| le boot s'arrête avant le TUI sur la carte | le PCI ID n'est pas dans `pci_ids.inc` | ajouter une ligne `GPU_SKU` (voir `PORTING_GPU.md`) |
| pas d'API réseau | contrôleur non géré | le pilote bare-metal vise Realtek `10ec:8168` (XID `0x541`) et Intel `e1000/e1000e` (`8086:100E/10D3/100F/1004`) ; le TUI reste sur l'écran et COM1 |

**Ne pas écrire sur une clé qui porte des données.** `lsblk` affiche `FSTYPE`, `LABEL` et le point
de montage : un disque libellé `SSD externe` avec 117 Go dessus n'est pas une clé vierge.

---

## 7. Limites connues

- **Débit non publié** : mesuré par l'amont sur une 3090 ; pas ici.
- **Contexte** : sur 12 Go de VRAM, l'OS descend la longueur de contexte jusqu'à 4K avant
  d'abandonner.
- **Taille** : 35B-A3B en Q4 (20,5 GiB) ne rentre pas dans 12 Go.
- **Réseau** : pilotes NIC limités (voir §6).
- **ISO en 4 parties** : GitHub plafonne un fichier de release à 2 Gio ; l'ISO fait 7,09 Go.

---

## 8. Références

- Amont : <https://github.com/alesha-pro/llm.asm> (MIT) — `00-engine/README.md`, `PORTING_GPU.md`,
  `PORTING_SM89.md`, `baremetal/README.md`
- Release de ce dépôt : <https://github.com/Silexperience210/llm-asm-rtx3060/releases/latest>
- Fichiers qui comptent :
  - `00-engine/baremetal/drivers/nvidia_ga10x/pci_ids.inc` — table PCI, 3060 en `0x2503`
  - `00-engine/baremetal/qwen35/pack_iso.sh` — superbloc `ASMLGGUF` à 104 Mio
  - `00-engine/baremetal/loader.asm` — chargeur UEFI
  - `00-engine/baremetal/tests/fixtures.py` — contrôles d'intégrité (patchés ici)
- Licence : MIT, comme l'amont.
