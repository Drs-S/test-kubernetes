#!/usr/bin/env bash
set -euo pipefail

echo "=== 1. Vérification système ==="
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    echo "[OK] /dev/kvm accessible en lecture/écriture"
else
    echo "[KO] /dev/kvm inaccessible"
fi

PORT_START=$(cat /proc/sys/net/ipv4/ip_unprivileged_port_start 2>/dev/null || echo "inconnu")
if [ "$PORT_START" -le 80 ] 2>/dev/null; then
    echo "[OK] net.ipv4.ip_unprivileged_port_start = $PORT_START"
else
    echo "[ATTENTION] net.ipv4.ip_unprivileged_port_start = $PORT_START (Traefik port 80 nécessite <= 80)"
fi

echo ""
echo "=== 2. Outils CLI ==="
for cmd in kubectl helm k9s cosign kustomize k6 docker rancher-desktop; do
    if command -v "$cmd" >/dev/null 2>&1; then
        echo "[OK] $cmd -> $(command -v "$cmd")"
    else
        echo "[MANQUANT] $cmd"
    fi
done

echo ""
echo "=== 3. Cluster Kubernetes ==="
if command -v kubectl >/dev/null 2>&1; then
    echo "Contexte courant : $(kubectl config current-context 2>/dev/null || echo 'aucun')"
    kubectl get nodes -o wide 2>/dev/null || echo "[INFO] Cluster non démarré ou inaccessible."
    echo ""
    kubectl get pods -A 2>/dev/null || true
fi

if command -v helm >/dev/null 2>&1; then
    echo ""
    helm version --short
fi
