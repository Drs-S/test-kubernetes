# AI Factory — Plan d'essais Kubernetes sur Rancher Desktop

**Date :** 2026-11-30
**But :** prendre la main sur Kubernetes et rejouer en local, à petite échelle, ce que le plan SaaS demande en C8 (cluster), C9 (bases), C10 (catalogue) et C11 (déploiement). On apprend les outils, on prouve les mécanismes, et on repère ce qu'un poste seul ne peut pas prouver.

**Règle de travail :** chaque étape se termine par une preuve (une commande dont on garde la sortie), pas par « ça a l'air de marcher ». On note les résultats dans le journal en fin de document.

---

## 0. Ce que Rancher Desktop permet, et ne permet pas

Rancher Desktop lance **un seul nœud k3s** dans une machine virtuelle. C'est suffisant pour apprendre les objets Kubernetes et les outils (ArgoCD, Kyverno, CloudNativePG, External Secrets, Helm). Ce n'est pas suffisant pour tout prouver.

| Sujet du plan | Faisable en local ? | Remarque |
|---|---|---|
| Namespaces, quotas, RBAC, Pod Security | Oui | Identique à la cible |
| NetworkPolicy standard (refus par défaut) | Oui | k3s applique les `NetworkPolicy` standard |
| Règles Cilium (`toFQDNs`, L7) | Partiellement | Demande de remplacer le réseau par défaut de k3s par Cilium : voir étape 11, à faire en dernier |
| Kyverno (politiques, `verifyImages`) | Oui | Avec un registre local et `cosign` |
| ArgoCD, GitOps, Helm | Oui | Avec un dépôt Git local ou GitLab |
| CloudNativePG (base par application) | Oui | Une instance, pas de vrai HA sur un seul nœud |
| External Secrets + OpenBao | Oui | OpenBao en mode dev pour les essais |
| gVisor | Difficile | Demande d'installer `runsc` dans la machine virtuelle de Rancher Desktop. À traiter comme un essai à part, sur une vraie VM Linux |
| Groupes de nœuds `preview` / `prod` | Simulé | Un seul nœud : on peut tester les étiquettes, taints et règles, pas la séparation physique |
| Panne d'un nœud, `drain`, haute disponibilité | Non | Il faut au moins 3 nœuds (VM OpenNebula de test) |
| OpenNebula, WAF, GPU | Non | Hors périmètre du poste |

---

## 1. Préparer Rancher Desktop

1. Installer Rancher Desktop. Dans les préférences :
   - **Kubernetes** : activer, choisir une version de k3s proche de celle visée pour la production. Noter la version dans le journal.
   - **Machine virtuelle** : 4 CPU et 8 Go de mémoire au minimum (ArgoCD + Kyverno + CloudNativePG + OpenBao consomment).
   - **Moteur de conteneurs** : choisir `dockerd (moby)` si on veut construire une image et l'utiliser tout de suite dans le cluster, sans registre. Avec `containerd`, utiliser `nerdctl`.
   - **Traefik** : le laisser actif au début (il sert d'entrée HTTP pour les essais).
2. Installer les outils : `kubectl`, `helm`, `k9s` (interface terminal), `cosign`, `kustomize` (optionnel), `hey` ou `k6` (charge).
3. Vérifier :
   ```bash
   kubectl config current-context        # rancher-desktop
   kubectl get nodes -o wide
   kubectl get pods -A
   helm version
   ```
4. Créer un dossier de travail versionné dans Git :
   ```
   k8s-lab/
     00-bases/        # manifestes simples
     10-isolation/    # quotas, réseau, RBAC
     20-kyverno/
     30-registre/
     40-argocd/
     50-chart-aif-app/
     60-secrets/
     70-bases-de-donnees/
     80-commande/
     90-tests-coupure/
     JOURNAL.md
   ```

**Preuve :** `kubectl get nodes` montre un nœud `Ready` ; la version de k3s est notée.

---

## 2. Premiers pas : les objets de base

Objectif : savoir créer, lire, casser et réparer une application.

1. Créer un namespace `lab` et y déployer `nginx` : `Deployment` (2 réplicas), `Service`, `Ingress`.
2. Lire : `kubectl get`, `describe`, `logs`, `exec`, `port-forward`, et `k9s`.
3. Mettre à jour l'image : observer la **mise à jour progressive** (`kubectl rollout status`, `rollout undo`).
4. Casser volontairement : mauvaise image (`ImagePullBackOff`), limite mémoire trop basse (`OOMKilled`), sonde de disponibilité fausse. Lire les messages et corriger.
5. Ajouter une `readinessProbe`, une `livenessProbe` et un `PodDisruptionBudget`.

**Preuve :** une mise à jour d'image se fait sans qu'une requête `curl` en boucle échoue ; un `rollout undo` ramène la version précédente.

---

## 3. Cloisonnement par namespace (preuve de C8)

On reproduit le modèle `<espace>--<app>--<env>` avec deux faux clients : `acme--crm--prod` et `beta--n8n--prod`.

1. Créer les deux namespaces avec leurs étiquettes (`espace`, `app`, `env`).
2. Poser dans chacun :
   - une `ResourceQuota` (processeur, mémoire, stockage, nombre de pods) et un `LimitRange` ;
   - le label Pod Security `restricted` (`pod-security.kubernetes.io/enforce: restricted`) ;
   - une `NetworkPolicy` de **refus par défaut** (entrée et sortie), puis une autorisation précise : entrée depuis l'entrée HTTP, sortie DNS ;
   - un `ServiceAccount` sans droit, et un `Role` limité au seul namespace.
3. Tests à écrire et conserver sous forme de script :
   - un pod de `acme` **ne peut pas** joindre un service de `beta` (`curl` expire) ;
   - un pod créé en `root` ou en `privileged` est **refusé** ;
   - un pod qui dépasse la quota est **refusé** ;
   - le compte de service de `acme` ne peut pas lister les pods de `beta` (`kubectl auth can-i --as=...`).

**Preuve :** le script d'isolation passe en entier ; on garde sa sortie. C'est la version locale de la preuve demandée en C8.

---

## 4. Kyverno : politiques de démarrage

1. Installer Kyverno avec Helm dans son namespace.
2. Écrire les politiques dans l'ordre suivant, **chacune d'abord en mode `Audit`**, puis en `Enforce` après lecture des rapports (`kubectl get policyreport -A`) :
   1. limites de ressources obligatoires ;
   2. interdiction de `hostPath`, `hostNetwork`, `NodePort`, `LoadBalancer` ;
   3. image obligatoirement tirée du registre autorisé, référencée par empreinte (`@sha256:...`) ;
   4. `runtimeClassName: gvisor` obligatoire (à mettre en `Audit` seulement tant que gVisor n'est pas installé, voir étape 12) ;
   5. un namespace `preview` n'accepte que des pods destinés aux nœuds `preview`.
3. Tester chaque politique avec un pod volontairement non conforme, puis conforme.

**Preuve :** pour chaque politique, un pod fautif est refusé avec le message attendu, et un pod conforme passe. Les rapports d'audit sont conservés.

---

## 5. Registre local et signature des images

1. Lancer un registre dans le cluster (chart Helm `registry` ou un `Deployment` simple), ou utiliser le registre de GitLab si l'instance de test existe déjà.
2. Pousser une image d'essai par empreinte.
3. Générer une paire de clés `cosign`, signer l'image : `cosign sign --key cosign.key <image>@sha256:...`.
4. Écrire la politique Kyverno `verifyImages` avec la clé publique, en `Audit` puis `Enforce`.
5. Tester : image signée acceptée ; image non signée refusée ; image modifiée après signature refusée.

**Preuve :** les trois cas de l'étape 5.5 donnent le résultat attendu. C'est le mécanisme qui protège le catalogue (C10).

---

## 6. ArgoCD et GitOps

1. Installer ArgoCD avec Helm (namespace `argocd`). Ouvrir l'interface (`port-forward`).
2. Créer un dépôt Git de déploiement (local, ou un projet GitLab de test).
3. Créer une `Application` ArgoCD qui déploie `nginx` depuis ce dépôt. Observer : `Synced`, `Healthy`.
4. Modifier le dépôt : ArgoCD détecte l'écart et synchronise. Modifier le cluster à la main : observer la **dérive** et la correction automatique (`selfHeal`).
5. Passer à un `ApplicationSet` : un dossier par application dans le dépôt, une `Application` créée automatiquement.
6. (Plus tard) restreindre ArgoCD aux commits signés (`signatureKeys`) : ajouter une clé GPG, vérifier qu'un commit non signé est refusé.

**Preuve :** ajouter un dossier au dépôt crée un nouveau namespace et une application en marche, sans toucher aux autres ; supprimer le dossier supprime l'application.

---

## 7. Le chart maison `aif-app`

Objectif : un seul modèle qui applique toutes les règles de l'étape 3 à chaque instance.

1. Créer le chart `aif-app` : `Namespace` (avec étiquettes), `ResourceQuota`, `LimitRange`, `NetworkPolicy`, `ServiceAccount`, `Deployment`, `Service`, `Ingress`, `PodDisruptionBudget`.
2. Écrire `values.schema.json` : il refuse les valeurs hors limites (ressources, image sans empreinte, domaine invalide).
3. Valeurs minimales : espace, application, environnement, image + empreinte, ressources, domaine.
4. Vérifier : `helm lint`, `helm template`, `helm install --dry-run`.
5. Déployer deux instances (`acme--crm--prod`, `beta--n8n--prod`) à partir du **même chart** avec des valeurs différentes.

**Preuve :** les deux instances passent le script d'isolation de l'étape 3 sans réglage manuel ; une valeur invalide est rejetée par le schéma.

---

## 8. Secrets : OpenBao et External Secrets

1. Installer OpenBao en mode développement (seulement pour les essais) et External Secrets Operator.
2. Créer un chemin `secret/apps/acme/crm/prod/*` et un rôle limité à ce chemin.
3. Dans `acme--crm--prod`, créer un `SecretStore` lié à ce rôle et un `ExternalSecret`.
4. Vérifier que le `Secret` Kubernetes apparaît, et que **le rôle de `beta` ne peut pas lire le chemin de `acme`**.
5. Changer la valeur dans OpenBao : constater la mise à jour dans le cluster.

**Preuve :** lecture autorisée dans son propre chemin, refusée dans celui d'un autre namespace.

---

## 9. Bases de données : CloudNativePG

1. Installer l'opérateur CloudNativePG.
2. Créer un `Cluster` PostgreSQL (une instance ; deux si la machine le permet, pour voir la réplication).
3. Créer une base et un rôle par application (`crm_acme`, `n8n_beta`) avec les droits limités à leur base.
4. Tester : le rôle `crm_acme` ne peut pas se connecter à la base `n8n_beta`, ni lire ses tables.
5. Sauvegardes : configurer une sauvegarde vers un stockage compatible S3 local (MinIO dans le cluster) et **restaurer** dans un cluster neuf.
6. Faire échouer l'instance principale (supprimer son pod) et observer la reprise.

**Preuve :** isolation des rôles vérifiée ; une restauration rejouée avec succès (la sauvegarde seule ne prouve rien).

---

## 10. Simuler la commande d'une application

On rejoue le schéma « Commande d'un CRM » sans portail.

1. Le dépôt de déploiement contient un dossier par instance, avec un fichier de valeurs pour `aif-app`.
2. Un script (qui joue le rôle du plan de contrôle) :
   1. valide les valeurs ;
   2. crée la base et le rôle SQL ;
   3. écrit les secrets dans OpenBao ;
   4. crée le dossier de l'instance dans Git (commit signé) ;
   5. attend que ArgoCD passe l'application à `Healthy` ;
   6. teste l'adresse HTTP.
3. Mesurer : le temps entre le commit et l'application joignable.
4. Tester la suppression : retirer le dossier, vérifier que le namespace, la base et les secrets disparaissent (ou sont conservés si c'est la règle voulue).

**Preuve :** une instance complète est créée par le script en quelques minutes, sans commande manuelle dans le cluster. Garder le script : il servira de modèle au code du plan de contrôle (C11).

---

## 11. Ajouter une application sans coupure

Réponse pratique à la question « l'admin peut ajouter une app au catalogue sans interrompre le service ».

1. Lancer une charge continue sur `acme--crm--prod` : `hey -z 10m -q 20 http://...`.
2. Pendant ce temps :
   - ajouter une nouvelle instance (étape 10) ;
   - mettre à jour l'image d'une autre instance ;
   - ajouter une politique Kyverno en `Audit`, puis la passer en `Enforce`.
3. Relever : nombre d'erreurs, latence maximale.
4. Refaire avec un seul réplica et comparer.

**Preuve :** zéro erreur sur l'application sous charge avec deux réplicas et un `PodDisruptionBudget` ; le résultat avec un seul réplica est noté (il justifie la règle de forfait).

---

## 12. Essais avancés (à faire en dernier, séparément)

Ces essais modifient le cluster lui-même. Les faire sur une installation propre (réinitialiser Rancher Desktop avant) ou sur des VM Linux de test.

1. **Cilium** : désactiver le réseau par défaut de k3s (flannel et contrôleur de politiques) dans la configuration de Rancher Desktop, installer Cilium, puis tester `CiliumNetworkPolicy` avec `toFQDNs` (sortie autorisée vers un seul domaine). La procédure dépend de la version de Rancher Desktop et de k3s : vérifier la documentation à jour avant de commencer.
2. **gVisor** : installer `runsc` et déclarer une `RuntimeClass` `gvisor`. Dans la machine virtuelle de Rancher Desktop c'est difficile ; préférer une VM Linux avec k3s. Vérifier qu'un pod avec `runtimeClassName: gvisor` démarre et que `dmesg` y montre le noyau de gVisor.
3. **Nœuds `preview` / `prod`** : sur un cluster de plusieurs VM, étiqueter, poser des `taints`, tester la règle Kyverno de placement.
4. **Panne de nœud et `drain`** : sur trois VM ou plus.

**Preuve :** chaque essai est décrit dans le journal, avec ce qui a marché et ce qui n'a pas marché.

---

## 13. Remettre à zéro

À prévoir dès le début, pour ne pas craindre de casser :
- `Rancher Desktop → Troubleshooting → Reset Kubernetes` remet le cluster à l'état initial (les images locales restent).
- Garder tous les manifestes et le chart dans Git : reconstruire doit prendre quelques minutes grâce à un script `bootstrap.sh` (installation d'ArgoCD, Kyverno, CloudNativePG, External Secrets, OpenBao).
- Ne jamais mettre de secret réel dans ces dépôts d'essai.

---

## 14. Ordre conseillé et durée indicative

| Étape | Contenu | Durée indicative |
|---|---|---|
| 1–2 | Préparation et objets de base | 1 jour |
| 3 | Cloisonnement par namespace | 1 jour |
| 4–5 | Kyverno, registre, signature | 2 jours |
| 6–7 | ArgoCD et chart `aif-app` | 2 à 3 jours |
| 8–9 | Secrets et bases de données | 2 jours |
| 10–11 | Commande simulée et essai sans coupure | 1 à 2 jours |
| 12 | Cilium, gVisor, multi-nœuds | 2 à 4 jours, selon les VM disponibles |

Les durées sont des ordres de grandeur pour quelqu'un qui découvre ces outils, à ajuster après la première semaine.

---

## 15. Ce que ces essais doivent apporter au plan SaaS

À reporter dans le plan détaillé une fois les essais faits :
- les versions exactes des outils qui fonctionnent ensemble ;
- le chart `aif-app` et ses valeurs, base du chantier C10/C11 ;
- le script de commande simulée, base du code du plan de contrôle ;
- la liste de ce qui n'a pas pu être prouvé en local (gVisor, multi-nœuds, haute disponibilité) et qui devra l'être sur l'environnement de test sur OpenNebula ;
- une estimation de la mémoire et du processeur consommés par la pile de base, pour dimensionner les nœuds.

---

## Journal des essais

| Date | Étape | Ce que j'ai fait | Résultat / preuve | Problème rencontré |
|---|---|---|---|---|
| | | | | |
