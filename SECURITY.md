# Security policy

## Supported versions

The latest release only (see
[releases](https://github.com/seguinGregory/steamos-essentials-kit/releases)).

## Reporting a vulnerability

**Do not open a public issue for a security problem.** This kit downloads and
runs installers with `sudo` on users' machines: a private, coordinated report
matters.

Use [GitHub private vulnerability reporting](https://github.com/seguinGregory/steamos-essentials-kit/security/advisories/new)
(preferred) to report directly and privately to the maintainer. Fixes ship in
a new release; you are credited in the release notes unless you prefer to
stay anonymous.

## Known limitations (documented, not vulnerabilities)

- The Decky installer is downloaded from the mutable `releases/latest` URL of
  the official repo without a pinned sha256 (TOFU) — see README →
  Limitations. A compromise of that upstream repo would compromise the
  install.
- Nova's bundle is sha256-verified before install; Moonlight comes from
  flathub, which signs its own refs.
