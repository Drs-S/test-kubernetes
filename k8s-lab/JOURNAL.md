# Journal des essais — AI Factory (Rancher Desktop)

## Environnement hôte

- **OS :** Debian GNU/Linux 13 (trixie), `x86_64`
- **CPU / RAM :** 8 cœurs, 13 GiB RAM
- **Accès `/dev/kvm` :** OK (`rw` pour l'utilisateur courant)
- **VM Rancher Desktop :** Alpine Linux v3.24, kernel 6.18.60-0-virt (amd64)
- **IP interne VM :** `192.168.5.15`
- **Container Engine :** Docker 29.9.2 (moby)
- **Nœud k3s :** `lima-rancher-desktop` — `control-plane` / `Ready`

## Versions des outils

| Outil | Version |
|---|---|
| Rancher Desktop | v1.25.0 |
| k3s (Kubernetes) | v1.37.2+k3s1 |
| `kubectl` | v1.37.3 |
| `helm` | v3.22.1 |
| `k9s` | v0.51.0 |
| `cosign` | v3.1.6 |
| `kustomize` | v5.8.3 |
| `k6` | v2.4.0 |
| `docker` (client) | 29.9.3-rd |

## Composants système k3s actifs

| Composant | Namespace | Statut |
|---|---|---|
| coredns | kube-system | Running |
| local-path-provisioner | kube-system | Running |
| metrics-server | kube-system | Running |
| traefik (ingress) | kube-system | Running |
| svclb-traefik | kube-system | Running |

## Journal des essais

| Date | Étape | Ce que j'ai fait | Résultat / preuve | Problème rencontré |
|---|---|---|---|---|
| 2026-11-30 | 1 | Installation de Rancher Desktop v1.25.0 (`.deb`, dépôt openSUSE) | Paquet installé, dépôt APT configuré | — |
| 2026-11-30 | 2 | Installation des outils CLI dans `~/.local/bin` | `kubectl`, `helm`, `k9s`, `cosign`, `kustomize`, `k6` tous opérationnels | `hey` indisponible → remplacé par `k6` |
| 2026-11-30 | 3 | Premier démarrage de Rancher Desktop | Nœud `lima-rancher-desktop` Ready, Traefik Running, CoreDNS Running | Délai de ~2 min avant que l'API server k3s soit joignable |
| 2026-11-30 | 4 | Vérification de l'environnement | `kubectl get nodes` → Ready, tous les pods kube-system Running | — |
