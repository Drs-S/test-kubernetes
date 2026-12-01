#!/usr/bin/env bash
set -euo pipefail

BIN_DIR="${HOME}/.local/bin"
mkdir -p "${BIN_DIR}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

echo "=== Installation des outils CLI dans ${BIN_DIR} ==="

# 1. kubectl
if ! command -v kubectl >/dev/null 2>&1; then
    echo "-> Installation de kubectl..."
    KUBECTL_VER="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
    curl -fsSL "https://dl.k8s.io/release/${KUBECTL_VER}/bin/linux/amd64/kubectl" -o "${BIN_DIR}/kubectl"
    chmod +x "${BIN_DIR}/kubectl"
else
    echo "-> kubectl déjà présent : $(command -v kubectl)"
fi

# 2. helm
if ! command -v helm >/dev/null 2>&1; then
    echo "-> Installation de helm..."
    curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 -o "${TMP_DIR}/get_helm.sh"
    chmod +x "${TMP_DIR}/get_helm.sh"
    HELM_INSTALL_DIR="${BIN_DIR}" USE_SUDO="false" "${TMP_DIR}/get_helm.sh"
else
    echo "-> helm déjà présent : $(command -v helm)"
fi

# 3. k9s
if ! command -v k9s >/dev/null 2>&1; then
    echo "-> Installation de k9s..."
    curl -fsSL https://github.com/derailed/k9s/releases/latest/download/k9s_Linux_amd64.tar.gz -o "${TMP_DIR}/k9s.tar.gz"
    tar -xzf "${TMP_DIR}/k9s.tar.gz" -C "${TMP_DIR}" k9s
    mv "${TMP_DIR}/k9s" "${BIN_DIR}/k9s"
    chmod +x "${BIN_DIR}/k9s"
else
    echo "-> k9s déjà présent : $(command -v k9s)"
fi

# 4. cosign
if ! command -v cosign >/dev/null 2>&1; then
    echo "-> Installation de cosign..."
    curl -fsSL https://github.com/sigstore/cosign/releases/latest/download/cosign-linux-amd64 -o "${BIN_DIR}/cosign"
    chmod +x "${BIN_DIR}/cosign"
else
    echo "-> cosign déjà présent : $(command -v cosign)"
fi

# 5. kustomize
if ! command -v kustomize >/dev/null 2>&1; then
    echo "-> Installation de kustomize..."
    (cd "${TMP_DIR}" && curl -fsSL https://raw.githubusercontent.com/kubernetes-sigs/kustomize/master/hack/install_kustomize.sh | bash)
    mv "${TMP_DIR}/kustomize" "${BIN_DIR}/kustomize"
    chmod +x "${BIN_DIR}/kustomize"
else
    echo "-> kustomize déjà présent : $(command -v kustomize)"
fi

# 6. k6 (test de charge)
if ! command -v k6 >/dev/null 2>&1; then
    echo "-> Installation de k6..."
    K6_URL="$(curl -fsSL https://api.github.com/repos/grafana/k6/releases/latest | grep -o 'https://github.com/grafana/k6/releases/download/[^"]*linux-amd64.tar.gz' | head -n 1)"
    curl -fsSL "${K6_URL}" -o "${TMP_DIR}/k6.tar.gz"
    tar -xzf "${TMP_DIR}/k6.tar.gz" -C "${TMP_DIR}"
    mv "${TMP_DIR}"/k6-*-linux-amd64/k6 "${BIN_DIR}/k6"
    chmod +x "${BIN_DIR}/k6"
else
    echo "-> k6 déjà présent : $(command -v k6)"
fi

echo ""
echo "=== Terminé ==="
