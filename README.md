# steamos-essentials-kit

Installateur unique et idempotent pour une **Steam Machine custom sous SteamOS 3.x**
(PC HTPC) : Decky Loader + plugins. Pilotable en SSH.

- Plan détaillé : [PLAN.md](PLAN.md)
- Issues draftées : [docs/issues.md](docs/issues.md)

## Usage

### Local (sur la Steam Machine)

```bash
./install.sh            # tout installer (confirmation demandée)
./install.sh -y         # sans confirmation
./install.sh --dry-run  # voir sans écrire
./uninstall.sh [--purge-decky]
```

### Remote (depuis ton PC, via SSH)

```bash
./install.sh --target deck@steam-machine
```

Options : `--no-decky`, `--target user@host`.

## Prérequis cible (SSH)

- `sshd` actif : `sudo systemctl enable --now sshd`
- sudo non-interactif : mot de passe setté (`passwd`) ou `NOPASSWD` dans sudoers

## Publiable

Aucune donnée perso committée : pas de host SSH, pas de MAC, pas de compte Steam.
Seuls des fichiers `.example` dans `config/`.
