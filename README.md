# steamos-essentials-kit

Installateur unique et idempotent pour une **Steam Machine custom sous SteamOS 3.x**
(PC HTPC) : Decky Loader + plugins + règles système de veille S3 / réveil Bluetooth +
le plugin [`decky-padkey`](../decky-padkey) (binding manette → compte Steam).

- Plan détaillé : [PLAN.md](PLAN.md)
- Issues draftées : [docs/issues.md](docs/issues.md)

## Usage

```bash
./install.sh            # tout installer (confirmation demandée)
./install.sh -y         # sans confirmation
./install.sh --dry-run  # voir sans écrire
./uninstall.sh [--purge-decky]
```

Options : `--no-decky`, `--no-wake`, `--no-padkey`, `--bt-id VID:PID` (répétable),
`--plugin-source <path|url>` (installer decky-padkey depuis un clone local en dev).

## Prérequis BIOS/UEFI (à la main)

ErP/EuP = **Disabled**, Resume by USB / USB wake from S3 = **Enabled**. Si la carte
mère coupe l'USB en S3 malgré tout : fallback = dongle Xbox 2.4 GHz ou Wake-on-LAN.

## Publiable

Aucune donnée perso committée : pas de host SSH, pas de MAC, pas de compte Steam.
Seuls des fichiers `.example` dans `config/`.
