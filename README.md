# tunnelD

Private, encrypted networks for the places you look after. tunnelD is a rebranded build of [NetBird](https://github.com/netbirdio/netbird), an independent open source project. NetBird GmbH does not make, endorse or support tunnelD.

This repository holds no copy of NetBird. It holds the tool that turns a NetBird release into a tunnelD release, the tests, and the automation.

| Folder | What it does |
|---|---|
| `brand.json` | Name, addresses and network adapter name. Change the web addresses here before the first release. |
| `rebrand/` | Rewrites names and addresses. Stops if upstream moved something it relies on. |
| `apps/` | Builds the Windows, Mac, Linux and Android apps, then installs and opens each one. |
| `release/` | Creates signing keys, finds new versions, builds, tests and signs. |
| `server/` | Installs and runs hubs on a VPS with Docker and Caddy. One separate hub per customer. |
| `brand/` | Logo files and icons. |
| `tests/` | Two devices exchanging real traffic, attacks on the updater, version choice. |
| `.github/workflows/` | Checks for a new NetBird release every six hours. |

## How a release happens

1. A stable NetBird release has been public for 48 hours.
2. The server is built from the unmodified source. The device program is rebranded.
3. NetBird's own tests run on the rebranded code.
4. Two test devices connect directly, then through the relay, and their traffic is checked on the wire.
5. The files are signed. An altered file and a file signed by a stranger must both be refused.
6. Only then is the version published. If any step fails, nothing is published and an issue is opened.

## Signing keys

Run `release/new-keys.sh` once. Keep `root-key.pem` offline. The signing key and the revocation list expire after one year, and updates stop until they are renewed.

## Licences

NetBird's client is BSD 3-Clause. Its server (`management`, `signal`, `relay`, `combined`) is AGPL 3.0 and is used unmodified. The NetBird Android app is GPL 3.0 and its dashboard is AGPL 3.0, so a tunnelD version of either must have its source published. Every release links to the exact source it was built from.
