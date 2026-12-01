# Plan de TP — Découverte de Kubernetes avec Rancher Desktop

> **Pour qui ?** Quelqu'un qui découvre Kubernetes. Chaque étape explique *ce que c'est*, *pourquoi on le fait* et *ce qu'il faut retenir*.

---

## 🗺️ Vue d'ensemble

```
Cluster Kubernetes (k3s, géré par Rancher Desktop)
│
├── Namespaces (étapes 1-3)        → isoler les projets les uns des autres
├── Kyverno (étape 4)              → appliquer des règles automatiquement
├── Registre + cosign (étape 5)    → ne déployer que des images de confiance
├── ArgoCD / GitOps (étape 6)      → le Git = source de vérité du cluster
├── Chart Helm maison (étape 7)    → packager tout ça en un seul outil
├── Secrets / OpenBao (étape 8)    → ne jamais mettre un mot de passe en clair
├── Bases de données (étape 9)     → PostgreSQL dans le cluster, haute dispo
├── Commande simulée (étape 10)    → tout créer en un script
└── Test sans coupure (étape 11)   → zéro interruption pendant une mise à jour
```

---

## 🔑 Glossaire éclair

| Mot | Définition simple |
|---|---|
| **Pod** | La plus petite unité Kubernetes : un ou plusieurs conteneurs qui tournent ensemble |
| **Deployment** | Objet qui gère combien de réplicas d'un Pod doivent tourner et comment les mettre à jour |
| **Service** | Adresse IP stable qui redirige le trafic vers les Pods (car les Pods changent d'IP à chaque redémarrage) |
| **Namespace** | Dossier virtuel qui regroupe des ressources et les sépare des autres |
| **Ingress** | Passerelle HTTP(S) qui route `domaine.com/chemin` vers le bon Service |
| **ConfigMap** | Données de configuration non-sensibles (clés/valeurs) injectées dans un Pod |
| **Secret** | Comme ConfigMap mais chiffré (mots de passe, tokens, certificats) |
| **Helm** | Gestionnaire de paquets pour Kubernetes (un "paquet" = un chart) |
| **CRD** | Custom Resource Definition : étendre Kubernetes avec ses propres types d'objets |
| **Operator** | Un contrôleur Kubernetes qui pilote des applications complexes (ex : bases de données) |

---

## Étape 0 — L'environnement est prêt ✅

### Ce qu'on a installé

| Outil | Rôle |
|---|---|
| **Rancher Desktop** | Fait tourner une VM légère avec k3s dedans. Remplace Docker Desktop. |
| **k3s** | Distribution Kubernetes légère, identique à "vrai" Kubernetes en production |
| **kubectl** | La CLI pour parler au cluster (`kubectl get pods`, `kubectl apply -f …`) |
| **helm** | Installe des applications complexes en une commande |
| **k9s** | Interface terminal pour explorer le cluster en temps réel |
| **cosign** | Signe et vérifie les images de conteneurs |
| **kustomize** | Superpose des patches YAML sans modifier les fichiers d'origine |
| **k6** | Génère du trafic HTTP pour tester la résistance |

### Ce qu'il faut retenir
> Kubernetes ne gère **que** des fichiers YAML qu'on lui envoie avec `kubectl apply -f`.
> Tout ce qu'on fait ici, c'est écrire des YAML et observer ce que Kubernetes en fait.

---

## Étape 1 — Les objets de base

### Ce que c'est
Les briques fondamentales de tout déploiement Kubernetes : Pod, Deployment, Service, Ingress.

### Instructions

```bash
# Crée le fichier de déploiement
mkdir -p k8s-lab/00-bases
```

**`k8s-lab/00-bases/deployment.yaml`** :
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
  namespace: default
spec:
  replicas: 2                   # 2 copies du pod
  selector:
    matchLabels:
      app: hello
  template:
    metadata:
      labels:
        app: hello
    spec:
      containers:
      - name: hello
        image: nginx:1.27
        ports:
        - containerPort: 80
        resources:
          requests:
            cpu: "50m"
            memory: "64Mi"
          limits:
            cpu: "200m"
            memory: "128Mi"
```

**`k8s-lab/00-bases/service.yaml`** :
```yaml
apiVersion: v1
kind: Service
metadata:
  name: hello
  namespace: default
spec:
  selector:
    app: hello           # cible les pods avec ce label
  ports:
  - port: 80
    targetPort: 80
```

```bash
# Applique
kubectl apply -f k8s-lab/00-bases/

# Observe
kubectl get pods
kubectl get svc

# Accède à nginx
kubectl port-forward svc/hello 8080:80
# → ouvre http://localhost:8080

# Supprime un pod et vois que Kubernetes en recrée un automatiquement
kubectl delete pod <nom-du-pod>
kubectl get pods -w    # -w = watch, se rafraîchit en direct
```

### Ce que ça fait
- **Deployment** : Kubernetes surveille en permanence que 2 replicas tournent. Si un pod meurt, il en recrée un. C'est la **réconciliation continue**.
- **Service** : fournit une IP stable (`hello.default.svc.cluster.local`) même quand les pods changent.

### 💡 Ce qu'il faut retenir
> Kubernetes ne gère pas des processus mais des **états désirés**. Tu décris ce que tu veux, Kubernetes fait en sorte que la réalité corresponde. Si tu supprimes un pod, Kubernetes le recrée. Si tu changes le YAML et fais `apply`, Kubernetes met à jour progressivement.

---

## Étape 2 — Namespaces

### Ce que c'est
Un **namespace** est un espace isolé dans le cluster. C'est comme un dossier : les ressources d'un namespace ne "voient" pas celles d'un autre par défaut.

### Pourquoi c'est utile
En production, on met les différents projets ou équipes dans des namespaces différents pour éviter qu'ils se perturbent.

### Instructions

```bash
# Créer deux namespaces
kubectl create namespace projet-a
kubectl create namespace projet-b

# Voir tous les namespaces
kubectl get namespaces

# Déployer nginx dans projet-a seulement
kubectl create deployment web --image=nginx:1.27 --namespace=projet-a

# Lister les pods dans chaque namespace
kubectl get pods -n projet-a
kubectl get pods -n projet-b    # vide !

# -A = tous les namespaces
kubectl get pods -A
```

### 💡 Ce qu'il faut retenir
> Sans namespace, tout va dans `default`. En pratique, on crée un namespace par application, par environnement (dev/prod) ou par équipe. Les noms de ressources sont **uniques par namespace** : deux services peuvent s'appeler `web` s'ils sont dans des namespaces différents.

---

## Étape 3 — Isolation réelle entre namespaces

### Ce que c'est
Par défaut, les pods de namespace différents **peuvent se parler**. Pour vraiment les isoler, il faut :
- **ResourceQuota** : limite la quantité de CPU/RAM utilisable dans un namespace
- **LimitRange** : impose des limites par défaut à chaque pod
- **NetworkPolicy** : règles de pare-feu entre pods

### Instructions

**`k8s-lab/10-isolation/quota.yaml`** :
```yaml
apiVersion: v1
kind: ResourceQuota
metadata:
  name: quota-projet-a
  namespace: projet-a
spec:
  hard:
    requests.cpu: "500m"
    requests.memory: "512Mi"
    limits.cpu: "1"
    limits.memory: "1Gi"
    pods: "10"
```

**`k8s-lab/10-isolation/limitrange.yaml`** :
```yaml
apiVersion: v1
kind: LimitRange
metadata:
  name: limites-defaut
  namespace: projet-a
spec:
  limits:
  - default:
      cpu: "200m"
      memory: "128Mi"
    defaultRequest:
      cpu: "50m"
      memory: "64Mi"
    type: Container
```

**`k8s-lab/10-isolation/netpol.yaml`** (bloquer tout le trafic entrant par défaut) :
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: deny-all
  namespace: projet-a
spec:
  podSelector: {}      # s'applique à tous les pods
  policyTypes:
  - Ingress
  - Egress
```

```bash
kubectl apply -f k8s-lab/10-isolation/

# Vérifier qu'un pod sans limits est quand même contraint
kubectl run test --image=nginx:1.27 -n projet-a
kubectl get pod test -n projet-a -o yaml | grep -A 5 resources

# Vérifier que le quota est consommé
kubectl describe resourcequota -n projet-a
```

### 💡 Ce qu'il faut retenir
> Sans ResourceQuota, un seul namespace peut consommer tout le cluster. Sans NetworkPolicy, n'importe quel pod peut contacter n'importe quel autre. Ces trois objets ensemble constituent le **socle de sécurité de base**.

---

## Étape 4 — Kyverno : les règles automatiques

### Ce que c'est
**Kyverno** est un moteur de politiques pour Kubernetes. Il intercepte chaque objet avant qu'il soit enregistré et peut :
- **Valider** : refuser un objet qui ne respecte pas les règles
- **Muter** : modifier un objet à la volée (ex : ajouter un label manquant)
- **Générer** : créer automatiquement des ressources quand un namespace est créé

### Pourquoi c'est utile
Sans Kyverno, n'importe qui peut créer un pod sans limites de ressources, avec l'image `latest`, en tant que root… Kyverno empêche cela automatiquement.

### Instructions

```bash
# Installer Kyverno avec Helm
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm install kyverno kyverno/kyverno \
  --namespace kyverno --create-namespace \
  --set replicaCount=1

# Attendre que Kyverno soit prêt
kubectl wait pod -l app.kubernetes.io/part-of=kyverno \
  -n kyverno --for=condition=Ready --timeout=120s
```

**`k8s-lab/20-kyverno/no-latest.yaml`** (interdire le tag `:latest`) :
> Note : depuis Kyverno v1.20, on utilise `policies.kyverno.io/v1` (`ValidatingPolicy` avec expressions CEL) à la place de l'ancien `ClusterPolicy`.

```yaml
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: disallow-latest-tag
spec:
  validationActions:
  - Deny     # Deny = bloque, Audit = laisse passer mais enregistre dans les rapports
  matchConstraints:
    resourceRules:
    - apiGroups: [""]
      apiVersions: ["v1"]
      operations: ["CREATE", "UPDATE"]
      resources: ["pods"]
  validations:
  - expression: "object.spec.containers.all(c, !c.image.endsWith(':latest'))"
    message: "Le tag ':latest' est interdit. Spécifiez une version précise."
```

```bash
kubectl apply -f k8s-lab/20-kyverno/no-latest.yaml

# Test : essaie de créer un pod avec :latest → doit être refusé
kubectl run test-latest --image=nginx:latest
# → Error: ... Le tag ':latest' est interdit.

# Test : avec une version précise → accepté
kubectl run test-ok --image=nginx:1.27
```

### 💡 Ce qu'il faut retenir
> Kyverno fonctionne comme un **douanier** à l'entrée du cluster. Chaque ressource passe par lui avant d'être enregistrée. `Deny` bloque, `Audit` laisse passer mais écrit dans les rapports. Commence toujours par `Audit` pour observer l'impact avant d'activer `Deny`.

---

## Étape 5 — Registre privé + signature d'images

### Ce que c'est
Au lieu de tirer les images depuis Docker Hub (externe, hors de ton contrôle), on déploie un **registre privé** dans le cluster. Et avec **cosign**, on signe les images pour prouver qu'elles viennent bien de toi et n'ont pas été modifiées.

### Instructions

```bash
# Déployer un registre privé dans le cluster (fichier déjà prêt)
kubectl apply -f k8s-lab/30-registre/registry.yaml

# Vérifier que le pod et le service tournent
kubectl get pods,svc -n registry

# Générer une paire de clés cosign
cosign generate-key-pair
# → crée cosign.key (privée) et cosign.pub (publique)
# ⚠ Ne jamais commiter cosign.key dans Git !
```

**Signer une image :**
```bash
# Pousser une image vers le registre local
docker pull nginx:1.27
docker tag nginx:1.27 localhost:30500/nginx:1.27
docker push localhost:30500/nginx:1.27

# Signer l'image avec cosign
cosign sign --key cosign.key localhost:30500/nginx:1.27

# Vérifier la signature
cosign verify --key cosign.pub localhost:30500/nginx:1.27
```

**Politique Kyverno : n'accepter que les images signées**
> Note : en Kyverno v1.20, la vérification de signature utilise `ImageValidatingPolicy` (`policies.kyverno.io/v1`).

```yaml
# k8s-lab/20-kyverno/verify-signatures.yaml
apiVersion: policies.kyverno.io/v1
kind: ImageValidatingPolicy
metadata:
  name: verify-image-signature
spec:
  validationActions:
  - Deny
  matchConstraints:
    resourceRules:
    - apiGroups: [""]
      apiVersions: ["v1"]
      operations: ["CREATE", "UPDATE"]
      resources: ["pods"]
  matchImageReferences:
  - glob: "localhost:30500/*"
  attestors:
  - name: cosign
    cosign:
      key:
        data: |-
          -----BEGIN PUBLIC KEY-----
          <contenu de cosign.pub>
          -----END PUBLIC KEY-----
  validations:
  - expression: >-
      images.containers.map(image,
        verifyImageSignatures(image, [attestors.cosign])
      ).all(e, e > 0)
    message: "L'image doit être signée avec cosign."
```

### 💡 Ce qu'il faut retenir
> La chaîne de confiance : **tu construis → tu signes → tu pousses → Kyverno vérifie avant tout déploiement**. Même si quelqu'un modifie l'image dans le registre, la signature ne correspondra plus et le déploiement sera bloqué.

---

## Étape 6 — ArgoCD et GitOps

### Ce que c'est
**GitOps** = le dépôt Git est la **seule source de vérité**. Ce qui est dans Git = ce qui doit tourner dans le cluster. **ArgoCD** surveille le dépôt et applique automatiquement les changements.

### Pourquoi c'est révolutionnaire
Sans GitOps : tu fais `kubectl apply` à la main → difficile de savoir qui a changé quoi, quand, pourquoi.
Avec GitOps : tout changement passe par un commit → historique complet, rollback = `git revert`.

### Instructions

```bash
# Installer ArgoCD
kubectl create namespace argocd
kubectl apply -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# Attendre
kubectl wait pod -l app.kubernetes.io/name=argocd-server \
  -n argocd --for=condition=Ready --timeout=180s

# Accéder à l'interface web
kubectl port-forward svc/argocd-server -n argocd 8080:443
# → https://localhost:8080

# Mot de passe initial
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d && echo
```

**`k8s-lab/40-argocd/app-hello.yaml`** :
```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: hello
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/<TON-COMPTE>/test-kubernetes
    targetRevision: HEAD
    path: k8s-lab/00-bases
  destination:
    server: https://kubernetes.default.svc
    namespace: default
  syncPolicy:
    automated:
      selfHeal: true      # corrige les écarts automatiquement
      prune: true         # supprime les ressources supprimées du Git
```

```bash
kubectl apply -f k8s-lab/40-argocd/app-hello.yaml

# Observer la synchronisation
kubectl get application -n argocd
# → STATUS: Synced, HEALTH: Healthy

# Test de dérive : modifie le cluster à la main
kubectl scale deployment hello --replicas=5
# ArgoCD détecte l'écart et remet à 2 (selfHeal)
```

### 💡 Ce qu'il faut retenir
> Avec `selfHeal: true`, ArgoCD est comme un gardien : si quelqu'un modifie le cluster à la main, ArgoCD **corrige automatiquement** dans la minute. La règle : **si ça ne passe pas par Git, ça ne dure pas**.

---

## Étape 7 — Chart Helm maison

### Ce que c'est
Au lieu de copier-coller les mêmes YAML pour chaque application, on crée un **chart Helm** paramétrable. C'est un template : on lui passe des valeurs, il génère le YAML adapté.

### Instructions

```bash
# Créer la structure du chart
helm create k8s-lab/50-chart-aif-app

# Structure générée :
# k8s-lab/50-chart-aif-app/
#   Chart.yaml          → métadonnées du chart
#   values.yaml         → valeurs par défaut
#   templates/          → les YAML avec des variables {{ .Values.xxx }}
```

**Tester le chart :**
```bash
# Vérifier la syntaxe
helm lint k8s-lab/50-chart-aif-app

# Générer le YAML sans l'appliquer
helm template mon-app k8s-lab/50-chart-aif-app \
  --set image.tag=1.27 \
  --set replicaCount=2

# Déployer
helm install mon-app k8s-lab/50-chart-aif-app \
  --namespace projet-a \
  --set image.tag=1.27

# Mettre à jour (ex: changer le nombre de réplicas)
helm upgrade mon-app k8s-lab/50-chart-aif-app \
  --namespace projet-a \
  --set replicaCount=3

# Historique et rollback
helm history mon-app -n projet-a
helm rollback mon-app 1 -n projet-a
```

### 💡 Ce qu'il faut retenir
> Helm ajoute la notion de **release** (une instance nommée d'un chart). `helm upgrade` met à jour une release, `helm rollback` revient en arrière. C'est l'outil standard pour déployer des applications tierces complexes (ArgoCD, Kyverno, etc. sont tous installés avec Helm).

---

## Étape 8 — Secrets : OpenBao

### Ce que c'est
Ne jamais stocker de mot de passe dans un fichier YAML ou dans Git. **OpenBao** (fork open-source de HashiCorp Vault) est un coffre-fort à secrets. **External Secrets Operator** fait le pont entre OpenBao et les Secrets Kubernetes.

### Instructions

```bash
# Installer OpenBao en mode dev (pour les tests)
helm repo add openbao https://openbao.github.io/openbao-helm/
helm install openbao openbao/openbao \
  --namespace openbao --create-namespace \
  --set "server.dev.enabled=true"

# Accéder à OpenBao
kubectl port-forward svc/openbao -n openbao 8200:8200

# Token de dev (toujours "root" en mode dev)
export VAULT_ADDR='http://127.0.0.1:8200'
export VAULT_TOKEN='root'

# Écrire un secret
bao kv put secret/apps/projet-a/db \
  username=admin \
  password=MonMotDePasse123

# Lire le secret
bao kv get secret/apps/projet-a/db
```

**External Secrets Operator :**
```bash
helm repo add external-secrets https://charts.external-secrets.io
helm install external-secrets external-secrets/external-secrets \
  --namespace external-secrets --create-namespace

# Crée un SecretStore (connexion à OpenBao)
# Crée un ExternalSecret (synchronise un secret précis vers Kubernetes)
# → voir k8s-lab/60-secrets/ pour les manifests complets
```

### 💡 Ce qu'il faut retenir
> Le flux est : **OpenBao** (coffre-fort) → **External Secrets Operator** (pont) → **Secret Kubernetes** (injecté dans les pods). Les développeurs ne voient jamais le mot de passe réel, seulement une référence. Si le mot de passe change dans OpenBao, il se met à jour automatiquement dans le cluster.

---

## Étape 9 — Bases de données avec CloudNativePG

### Ce que c'est
**CloudNativePG** est un opérateur Kubernetes qui gère PostgreSQL : création, réplication, sauvegardes, restauration, haute disponibilité — tout en YAML.

### Instructions

```bash
# Installer l'opérateur
helm repo add cnpg https://cloudnative-pg.github.io/charts
helm install cnpg cnpg/cloudnative-pg \
  --namespace cnpg-system --create-namespace
```

**`k8s-lab/70-bases-de-donnees/cluster.yaml`** :
```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata:
  name: postgres-db
  namespace: projet-a
spec:
  instances: 1           # mettre 2 pour voir la réplication
  storage:
    size: 1Gi
  postgresql:
    parameters:
      max_connections: "100"
```

```bash
kubectl apply -f k8s-lab/70-bases-de-donnees/cluster.yaml

# Observer la création
kubectl get cluster -n projet-a -w

# Se connecter à la base
kubectl exec -it postgres-db-1 -n projet-a -- psql -U postgres

# Tester la haute dispo : supprimer le pod principal
kubectl delete pod postgres-db-1 -n projet-a
# → CloudNativePG recrée le pod et restaure l'état
```

### 💡 Ce qu'il faut retenir
> Sans opérateur, gérer PostgreSQL en production dans Kubernetes est très complexe (volumes, réplication, failover…). CloudNativePG encapsule toute cette complexité dans un seul objet `Cluster`. C'est le principe des **opérateurs** : ils savent comment gérer une application spécifique.

---

## Étape 10 — Automatiser la création d'une instance complète

### Ce que c'est
On assemble tout ce qu'on a appris dans un seul script qui crée une instance complète (namespace + base de données + secrets + déploiement) automatiquement.

### Instructions

**`k8s-lab/80-commande/provision.sh`** :
```bash
#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${1:-mon-app}"
IMAGE_TAG="${2:-1.27}"

echo "=== Création de l'instance : ${NAMESPACE} ==="

# 1. Namespace
kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

# 2. Déploiement via Helm
helm upgrade --install "${NAMESPACE}" k8s-lab/50-chart-aif-app \
  --namespace "${NAMESPACE}" \
  --set image.tag="${IMAGE_TAG}" \
  --wait --timeout 120s

# 3. Vérifier
kubectl get pods -n "${NAMESPACE}"
echo "=== Instance ${NAMESPACE} créée et opérationnelle ==="
```

```bash
chmod +x k8s-lab/80-commande/provision.sh

# Créer deux instances depuis le même script
./k8s-lab/80-commande/provision.sh app-client-a 1.27
./k8s-lab/80-commande/provision.sh app-client-b 1.25

# Vérifier l'isolation
kubectl get pods -A | grep app-client
```

### 💡 Ce qu'il faut retenir
> Le but final est que **créer une nouvelle instance = exécuter une commande**. Tout ce qu'on a appris (namespace, quota, Helm, secrets) est utilisé automatiquement. C'est la base d'une plateforme SaaS multi-tenant.

---

## Étape 11 — Test sans coupure de service

### Ce que c'est
Vérifier qu'on peut mettre à jour une application, déployer une nouvelle instance ou changer une politique **sans interrompre** les requêtes des utilisateurs existants.

### Instructions

```bash
# Lancer un trafic continu sur l'application
kubectl port-forward svc/mon-app 8080:80 -n app-client-a &
k6 run - <<'EOF'
import http from 'k6/http';
export const options = { duration: '5m', vus: 10 };
export default function () { http.get('http://localhost:8080'); }
EOF

# Pendant que k6 tourne, mettre à jour l'image
helm upgrade app-client-a k8s-lab/50-chart-aif-app \
  --namespace app-client-a \
  --set image.tag=1.26 \
  --set replicaCount=2

# Observer le rolling update
kubectl rollout status deployment/app-client-a -n app-client-a
```

**Ce qu'on observe dans k6 :**
- Avec **1 replica** : quelques erreurs pendant la mise à jour (pod tué avant que le nouveau soit prêt)
- Avec **2 replicas** : zéro erreur (Kubernetes bascule le trafic sur le deuxième pod pendant la mise à jour)

**Pour garantir zéro coupure :**
```yaml
# Ajouter dans le Deployment
spec:
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxUnavailable: 0    # jamais moins de N pods disponibles
      maxSurge: 1          # crée 1 pod supplémentaire pendant la mise à jour
```

### 💡 Ce qu'il faut retenir
> Kubernetes fait les mises à jour en **rolling update** par défaut : il crée le nouveau pod, attend qu'il soit prêt, puis supprime l'ancien. Avec `maxUnavailable: 0`, il y a toujours au moins autant de pods qu'avant. C'est pour ça qu'on a **toujours au moins 2 replicas** en production.

---

## Étape 12 — Avancé (optionnel)

Ces étapes nécessitent de reconfigurer Rancher Desktop ou d'avoir plusieurs VMs.

| Sujet | Concept | Complexité |
|---|---|---|
| **Cilium** | Remplacement du réseau k3s par Cilium pour des NetworkPolicies basées sur les DNS | ⭐⭐⭐ |
| **gVisor** | Sandbox de sécurité pour isoler les conteneurs du noyau Linux | ⭐⭐⭐⭐ |
| **Multi-nœuds** | Simuler un vrai cluster avec plusieurs VMs, tester le drain d'un nœud | ⭐⭐⭐ |

> ⚠️ Faire ces étapes sur un cluster propre (réinitialiser Rancher Desktop avant via `Troubleshooting → Reset Kubernetes`).

---

## Étape 13 — Remettre à zéro

```bash
# Option 1 : Reset uniquement Kubernetes (conserve Rancher Desktop installé)
# Rancher Desktop → Troubleshooting → Reset Kubernetes

# Option 2 : Supprimer tout l'environnement
./k8s-lab/scripts/cleanup.sh
```

**Reconstruire rapidement après un reset :**
```bash
# Un seul script qui réinstalle la pile complète
./k8s-lab/scripts/bootstrap.sh   # (à créer à l'étape 6, après ArgoCD)
```

---

## 📌 Tableau de bord — Ordre et durée

| Étape | Sujet | Temps estimé | Outils utilisés |
|---|---|---|---|
| 0 | Environnement | ✅ Fait | Rancher Desktop, kubectl |
| 1 | Pod, Deployment, Service | 1–2h | kubectl |
| 2 | Namespaces | 30 min | kubectl |
| 3 | Isolation (Quota, LimitRange, NetworkPolicy) | 2h | kubectl |
| 4 | Kyverno | 2–3h | helm, kubectl |
| 5 | Registre + cosign | 2–3h | docker, cosign, helm |
| 6 | ArgoCD / GitOps | 3–4h | helm, kubectl, git |
| 7 | Chart Helm maison | 2–3h | helm |
| 8 | Secrets (OpenBao) | 2–3h | helm, bao |
| 9 | Bases de données (CloudNativePG) | 2–3h | helm, kubectl |
| 10 | Commande automatisée | 2h | bash, helm |
| 11 | Test sans coupure | 1–2h | k6 |
| 12 | Avancé (Cilium, gVisor…) | 1–2 jours | selon le sujet |

---

## 🧠 Les 10 choses à retenir sur Kubernetes

1. **On décrit un état désiré**, Kubernetes fait le reste (réconciliation continue).
2. **Tout est un fichier YAML** envoyé avec `kubectl apply -f`.
3. **Les pods sont éphémères** — ne jamais stocker de données dans un pod.
4. **Un Service** donne une adresse stable à des pods qui changent d'IP.
5. **Un Namespace** isole les ressources — toujours en créer un par projet.
6. **Helm** = gestionnaire de paquets. `install` déploie, `upgrade` met à jour, `rollback` revient en arrière.
7. **GitOps** (ArgoCD) = Git est la source de vérité, pas les commandes manuelles.
8. **Kyverno** applique des règles automatiquement à tout ce qui entre dans le cluster.
9. **2 replicas minimum** en production pour les mises à jour sans coupure.
10. **Ne jamais mettre un secret dans Git** — utiliser un coffre-fort comme OpenBao.
