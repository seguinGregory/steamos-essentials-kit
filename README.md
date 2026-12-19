# steamos-essentials-kit

Installateur unique et idempotent pour une **Steam Machine custom sous SteamOS 3.x**
(PC HTPC) : Decky Loader + plugins. Pilotable en SSH, publiable (zéro donnée perso).

- Plan détaillé : [PLAN.md](PLAN.md)
- Issues draftées : [docs/issues.md](docs/issues.md)

## Ce que fait le kit

1. **Preflight** : détecte SteamOS via `/etc/os-release`, vérifie `sshd` et `sudo -n`
   (avertissements non bloquants — voir « Limites »).
2. Installe les fichiers du kit dans `/opt/steamos-essentials-kit` (ou
   `~/.local/share/steamos-essentials-kit` si `/opt` n'est pas accessible sans root).
3. Installe **Decky Loader** via l'installer officiel
   (`SteamDeckHomebrew/decky-installer`).
4. Installe les plugins marqués `on` dans [config/plugins.list](config/plugins.list)
   (dernier zip de release GitHub → `~/homebrew/plugins/<nom>`), puis redémarre
   `plugin_loader` **uniquement si quelque chose a changé**.
5. `scripts/check.sh` vérifie l'installation (Decky actif, plugins présents, version).

Le kit n'écrit **que** dans `/opt/steamos-essentials-kit` (ou son fallback dans `~`),
dans `~` (`~/homebrew`), et des fichiers **transitoires dans `/tmp`** (déploiement
`--target`, téléchargements) nettoyés après usage. Exception documentée :
**l'installateur officiel Decky**, exécuté via sudo, écrit l'unité systemd
`/etc/systemd/system/plugin_loader.service`. Il est **idempotent** : le relancer ne change rien.

## Prérequis cible (SSH)

- `sshd` actif : `sudo systemctl enable --now sshd`
- sudo : mot de passe setté (`passwd`). Pour un usage **non interactif** (--target,
  scripts), ajouter `deck ALL=(ALL) NOPASSWD:ALL` dans `/etc/sudoers.d/` — sinon
  l'installer Decky (qui demande root, voir « Limites ») sera sauté avec un avertissement.
- Rootfs read-only : l'installer officiel Decky écrit une unité systemd dans `/etc`
  → sur un SteamOS stock, lancer `sudo steamos-readonly disable` avant l'install Decky.
  Le cœur du kit (fichiers + plugins dans `~`) n'en a pas besoin.

## Usage

### Local (sur la Steam Machine)

```bash
./install.sh            # tout installer (confirmation demandée)
./install.sh -y         # sans confirmation
./install.sh --dry-run  # voir sans écrire
./install.sh --no-decky # fichiers du kit uniquement
./uninstall.sh [--purge-decky]
```

### Remote (depuis ton PC, via SSH)

```bash
./install.sh --target deck@steam-machine -y
./uninstall.sh --target deck@steam-machine --purge-decky
```

`--target` fait un `rsync` du repo vers un répertoire temporaire sur la cible,
puis exécute `./install.sh` **sur la cible** via `ssh` (le code s'exécute là-bas,
pas de commandes unitaires envoyées une par une). Le répertoire temporaire est
supprimé ensuite. Nécessite `ssh` et `rsync` sur la machine locale.

### Plugins

Format de `config/plugins.list` : `owner/repo|on|off|description` (`#` = commentaire).

| Plugin | État | Note |
|---|---|---|
| `xXJSONDeruloXx/Decky-Framegen` | `on` | overlay frame generation (OptiScaler) |
| `morwy/hltb-for-deck` | `on` | intégration HowLongToBeat |
| `SteamGridDB/decky-steamgriddb` | `off` | pas de zip de release GitHub → installer depuis le Decky store |
| `EmuDeck/TabMaster` | `off` | pas de zip de release GitHub → builder depuis les sources |

Ajouter un plugin à la main :

```bash
./scripts/install_plugin.sh owner/repo          # dernier zip de release GitHub
./scripts/install_plugin.sh --force owner/repo  # réinstaller
```

Sélection d'asset : si une release publie plusieurs zips, celui dont le nom
contient le nom du repo (casse ignorée) est préféré, sinon le premier zip.
`GITHUB_TOKEN` peut être défini pour augmenter la limite de l'API GitHub — il est
passé à curl via stdin, jamais dans les arguments du processus. L'installation
est atomique (staging dans `~/homebrew/plugins` puis `mv`) : une interruption ne
laisse pas de plugin à moitié copié.

## Diagnostic et protocole de test

```bash
/opt/steamos-essentials-kit/scripts/check.sh   # ou ~/.local/share/... selon l'install
echo $?                                        # 0 = tout vert, non-zéro sinon
```

`check.sh` vérifie : Decky installé, service `plugin_loader` actif, version Decky
(informatif), plugins `on` présents. Protocole de test complet :

1. `./install.sh -y` sur la cible (ou `--target ...` depuis le PC).
2. `check.sh` → exit 0, tout vert.
3. Dans le client Steam (Gaming Mode) : Decky visible, plugins listés dans Decky.
4. Rejouer `./install.sh -y` → no-op (aucun changement, pas de restart).
5. `./uninstall.sh --purge-decky` → retour à l'état initial, puis `check.sh` → KO attendu.

## Désinstallation

- `./uninstall.sh` : supprime les fichiers du kit et les plugins marqués `on`
  (ceux que le kit a installés). Decky Loader est **conservé**.
- `./uninstall.sh --purge-decky` : supprime aussi Decky Loader (`~/homebrew`,
  service `plugin_loader`). Les fichiers root-owned qu'on ne peut pas supprimer
  sans root sont listés avec les commandes manuelles pour finir le purge.

## Limites

- **TOFU assumé pour l'installateur Decky** : il est téléchargé depuis l'URL mutable
  `releases/latest` du dépôt officiel `SteamDeckHomebrew/decky-installer`, en HTTPS,
  vers un fichier `mktemp` (mode 0600) avant exécution. **Pas de pin sha256** : une
  compromission de ce dépôt compromettrait l'install. Tout échec de téléchargement
  ou d'exécution est bloquant (le script s'arrête avec une erreur explicite).
- **L'installer officiel Decky demande root** : il se relance via `sudo` et écrit
  `/etc/systemd/system/plugin_loader.service`. Sans sudo non-interactif ni terminal,
  `install.sh` **saute l'install Decky avec un avertissement** (les fichiers du kit
  et les plugins dans `~` sont quand même installés) ; relancer `./install.sh` après
  avoir configuré sudo est idempotent. Le preflight affiche cet avertissement sans
  prétendre que sudo marchera.
- **Mises à jour SteamOS** pouvant casser Decky → relancer `./install.sh` (idempotent).
- Plugins sans zip de release GitHub (SteamGridDB, TabMaster) : marqués `off` par
  défaut, à installer via le Decky store ; `install_plugin.sh` échoue proprement
  (« no .zip asset ») si on les force.
- Le restart de `plugin_loader` (service **système**) peut demander root ; le kit
  affiche alors la commande manuelle `sudo systemctl restart plugin_loader`.
- La version Decky affichée par `check.sh` est informative (lecture de
  `~/homebrew/services/.loader.version`) ; « unknown » n'est pas un échec.
- Hors scope : tout le wake (S3/BT/WoL/USB), `decky-padkey` (phase ultérieure).

## Développement

```bash
bats tests/        # suite de tests (mocks curl/sudo/systemctl/ssh/rsync, zéro réseau)
shellcheck -x -P . install.sh uninstall.sh lib/*.sh scripts/*.sh
```

Les tests sont 100 % locaux : `HOME`, répertoire d'install et binaires système sont
mockés ; aucune cible réelle n'est contactée.

## Publiable

Aucune donnée perso commitée : pas de host SSH, pas d'IP, pas de MAC, pas de compte
Steam. Les exemples utilisent des placeholders (`deck@steam-machine`).
