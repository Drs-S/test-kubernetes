#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GRN='\033[0;32m'
YLW='\033[1;33m'
NC='\033[0m'

ok()   { echo -e "${GRN}[OK]${NC} $*"; }
warn() { echo -e "${YLW}[SKIP]${NC} $*"; }
info() { echo -e "  -> $*"; }

echo -e "${RED}╔══════════════════════════════════════════════╗${NC}"
echo -e "${RED}║  CLEANUP — Environnement Kubernetes / TP    ║${NC}"
echo -e "${RED}╚══════════════════════════════════════════════╝${NC}"
echo ""
echo "Ce script va supprimer :"
echo "  • Rancher Desktop (paquet .deb + dépôt APT + données)"
echo "  • Les outils CLI installés dans ~/.local/bin"
echo "    (kubectl, helm, k9s, cosign, kustomize, k6)"
echo "  • Le réglage sysctl Traefik (port 80)"
echo "  • Les données résiduelles de Rancher Desktop (~/.local/share/rancher-desktop, etc.)"
echo ""
read -rp "Continuer ? [o/N] " CONFIRM
[[ "${CONFIRM,,}" == "o" ]] || { echo "Annulé."; exit 0; }
echo ""

# ─── 1. Arrêt de Rancher Desktop ──────────────────────────────────────────────
echo "=== 1. Arrêt de Rancher Desktop ==="
if command -v rdctl >/dev/null 2>&1; then
    rdctl shutdown 2>/dev/null && ok "rdctl shutdown" || warn "rdctl shutdown a échoué (déjà arrêté ?)"
elif pgrep -x rancher-desktop >/dev/null 2>&1; then
    pkill -x rancher-desktop 2>/dev/null && ok "processus rancher-desktop tué" || warn "pkill échoué"
else
    warn "Rancher Desktop n'est pas en cours d'exécution"
fi
sleep 2

# ─── 2. Désinstallation du paquet .deb ────────────────────────────────────────
echo ""
echo "=== 2. Désinstallation du paquet rancher-desktop ==="
if dpkg -l rancher-desktop 2>/dev/null | grep -q "^ii"; then
    sudo apt remove --autoremove -y rancher-desktop && ok "paquet supprimé"
else
    warn "paquet rancher-desktop non installé"
fi

# ─── 3. Suppression du dépôt APT et de la clé GPG ────────────────────────────
echo ""
echo "=== 3. Nettoyage du dépôt APT ==="
APT_LIST="/etc/apt/sources.list.d/isv-rancher-stable.list"
GPG_KEY="/usr/share/keyrings/isv-rancher-stable-archive-keyring.gpg"

if [ -f "${APT_LIST}" ]; then
    sudo rm -f "${APT_LIST}" && ok "dépôt APT supprimé : ${APT_LIST}"
else
    warn "dépôt APT absent"
fi

if [ -f "${GPG_KEY}" ]; then
    sudo rm -f "${GPG_KEY}" && ok "clé GPG supprimée : ${GPG_KEY}"
else
    warn "clé GPG absente"
fi

sudo apt update -qq 2>/dev/null && ok "cache APT rafraîchi"

# ─── 4. Données résiduelles de Rancher Desktop ────────────────────────────────
echo ""
echo "=== 4. Suppression des données Rancher Desktop ==="
RD_DIRS=(
    "${HOME}/.local/share/rancher-desktop"
    "${HOME}/.config/rancher-desktop"
    "${HOME}/.cache/rancher-desktop"
    "${HOME}/.rd"
)
for d in "${RD_DIRS[@]}"; do
    if [ -e "${d}" ]; then
        rm -rf "${d}" && ok "supprimé : ${d}"
    else
        warn "absent  : ${d}"
    fi
done

# ─── 5. Outils CLI installés dans ~/.local/bin ────────────────────────────────
echo ""
echo "=== 5. Suppression des outils CLI ==="
CLI_TOOLS=(kubectl helm k9s cosign kustomize k6)
for tool in "${CLI_TOOLS[@]}"; do
    BIN="${HOME}/.local/bin/${tool}"
    if [ -f "${BIN}" ]; then
        rm -f "${BIN}" && ok "supprimé : ${BIN}"
    else
        warn "absent  : ${BIN}"
    fi
done

# ─── 6. Réglage sysctl Traefik ────────────────────────────────────────────────
echo ""
echo "=== 6. Annulation du réglage sysctl (port 80) ==="
SYSCTL_FILE="/etc/sysctl.d/99-rancher-desktop.conf"
if [ -f "${SYSCTL_FILE}" ]; then
    sudo rm -f "${SYSCTL_FILE}" && ok "fichier sysctl supprimé"
    sudo sysctl -w net.ipv4.ip_unprivileged_port_start=1024 2>/dev/null \
        && ok "net.ipv4.ip_unprivileged_port_start restauré à 1024"
else
    warn "fichier sysctl absent (déjà supprimé ou jamais créé)"
fi

# ─── 7. Résumé ────────────────────────────────────────────────────────────────
echo ""
echo -e "${GRN}╔════════════════════════════════════╗${NC}"
echo -e "${GRN}║  Nettoyage terminé ✓               ║${NC}"
echo -e "${GRN}╚════════════════════════════════════╝${NC}"
echo ""
echo "Ce qui reste intact (non touché par ce script) :"
echo "  • Le dossier du projet : $(pwd)/.."
echo "  • git, docker (paquets système)"
echo "  • ~/.bashrc (la ligne PATH ajoutée manuellement, si présente)"
echo ""
echo "Pour supprimer aussi la ligne PATH de ~/.bashrc :"
echo "  sed -i '/\.local\/bin/d' ~/.bashrc"
