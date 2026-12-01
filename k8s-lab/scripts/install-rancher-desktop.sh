#!/usr/bin/env bash
set -euo pipefail

# Installation officielle de Rancher Desktop sur Debian/Ubuntu (.deb)
# Source : https://docs.rancherdesktop.io/getting-started/installation/#linux

echo "=== 1. Vérification de l'accès /dev/kvm ==="
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    echo "OK : /dev/kvm est accessible en lecture/écriture."
else
    echo "ATTENTION : droits insuffisants sur /dev/kvm. Ajout de $USER au groupe kvm..."
    sudo usermod -a -G kvm "$USER"
    echo "Un redémarrage de session (ou reboot) sera nécessaire pour appliquer le groupe kvm."
fi

echo "=== 2. Autorisation des ports privilégiés (>= 80) pour Traefik ==="
sudo sysctl -w net.ipv4.ip_unprivileged_port_start=80
echo "net.ipv4.ip_unprivileged_port_start=80" | sudo tee /etc/sysctl.d/99-rancher-desktop.conf >/dev/null
echo "OK : net.ipv4.ip_unprivileged_port_start=80 configuré et persisté."

echo "=== 3. Ajout du dépôt APT Rancher Desktop ==="
curl -fsSL https://download.opensuse.org/repositories/isv:/Rancher:/stable/deb/Release.key \
    | gpg --dearmor \
    | sudo dd status=none of=/usr/share/keyrings/isv-rancher-stable-archive-keyring.gpg

echo 'deb [signed-by=/usr/share/keyrings/isv-rancher-stable-archive-keyring.gpg] https://download.opensuse.org/repositories/isv:/Rancher:/stable/deb/ ./' \
    | sudo dd status=none of=/etc/apt/sources.list.d/isv-rancher-stable.list

echo "=== 4. Installation de Rancher Desktop ==="
sudo apt update
sudo apt install -y rancher-desktop

echo ""
echo "=== Installation terminée ==="
echo "Lancez maintenant Rancher Desktop :"
echo "  rancher-desktop &"
echo "Puis dans Preferences :"
echo "  - Virtual Machine : 4 CPU, 8 Go RAM"
echo "  - Container Engine : dockerd (moby) (ou containerd)"
echo "  - Kubernetes : activé, Traefik activé"
echo "Ensuite, exécutez : ./k8s-lab/scripts/verify-env.sh"
