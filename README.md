# Mercator vers CISO Assistant

Copie automatique des applications, des serveurs et des prestataires de [Mercator](https://github.com/sourcentis/mercator) dans [CISO Assistant](https://github.com/intuitem/ciso-assistant-community), par leurs API REST, sous Windows.

La cartographie est saisie une seule fois. Elle sert ensuite aux analyses de risque et au suivi des prestataires, sans ressaisie.

![Actifs copiés de Mercator dans CISO Assistant](captures/actifs.png)

*Données fictives.*

## Sommaire

[Fonctions](#fonctions) · [Correspondance](#correspondance) · [Prérequis](#prérequis) · [Installation](#installation) · [Configuration](#configuration) · [Exemple](#exemple) · [Fonctionnement](#fonctionnement) · [Dépannage](#dépannage) · [Limites](#limites) · [Sécurité](#sécurité) · [GLPI](#et-glpi-)

## Fonctions

- Applications, serveurs logiques (VM), serveurs physiques et prestataires.
- Liens conservés : application → VM → serveur physique.
- Besoins de sécurité (confidentialité, intégrité, disponibilité, traçabilité), RTO et RPO des applications.
- Mode simulation, qui n'écrit rien.
- Relançable sans créer de doublons : chaque fiche porte une référence `MERCATOR-…`.
- Aucune écriture dans Mercator et aucune suppression dans CISO Assistant.

## Correspondance

| Mercator | CISO Assistant | Référence |
| --- | --- | --- |
| Application | Actif principal | `MERCATOR-APP-<id>` |
| Serveur logique | Actif support, rattaché à ses applications | `MERCATOR-VM-<id>` |
| Serveur physique | Actif support, rattaché à ses VM | `MERCATOR-PHY-<id>` |
| Entité de type `Externe` | Entité (tiers) | `MERCATOR-ENT-<id>` |

### Champs copiés

| Fiche | Champs |
| --- | --- |
| Application | Nom, description, besoins de sécurité, RTO, RPO |
| Serveur logique et physique | Nom, description, système d'exploitation, adresse IP, liens |
| Prestataire | Nom, description, point de contact, niveau de sécurité |

Dans CISO Assistant, les champs sans équivalent sont ajoutés à la description. La traçabilité de Mercator correspond au critère Preuve.

## Prérequis

- Windows avec PowerShell 5.1.
- Mercator, avec un compte dédié en lecture seule (rôle `Auditor`).
- CISO Assistant, avec un domaine déjà créé et un jeton d'accès (*Personal Access Token*) d'un compte dédié. Le groupe `Analyste` du domaine suffit. Le domaine doit être créé avec ses groupes d'utilisateurs.
- Les deux adresses en HTTPS, avec un certificat reconnu par Windows.

## Installation

1. Copier `Mercator_vers_CISO.ps1` et `Mercator_vers_CISO.config.psd1` dans un dossier réservé, par exemple `C:\Mercator\CISO`.
2. Remplir `Mercator_vers_CISO.config.psd1` (voir [Configuration](#configuration)).
3. Enregistrer les identifiants, dans PowerShell ouvert en administrateur :

```powershell
cd C:\Mercator\CISO
powershell -ExecutionPolicy Bypass -File .\Mercator_vers_CISO.ps1 -Configurer
```

4. Vérifier ce qui serait fait, puis lancer la copie :

```powershell
powershell -ExecutionPolicy Bypass -File .\Mercator_vers_CISO.ps1 -Simulation
powershell -ExecutionPolicy Bypass -File .\Mercator_vers_CISO.ps1
```

Sauvegarder la base de CISO Assistant avant la première copie réelle.

5. Planifier la copie chaque nuit à 3 h sous le compte SYSTEM :

```powershell
$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -ExecutionPolicy Bypass -File C:\Mercator\CISO\Mercator_vers_CISO.ps1'
Register-ScheduledTask -TaskName 'Mercator vers CISO Assistant' -Action $a -Trigger (New-ScheduledTaskTrigger -Daily -At 03:00) -User 'SYSTEM' -RunLevel Highest
```

## Configuration

| Paramètre | Description |
| --- | --- |
| `MercatorApi` | Adresse de l'API Mercator, terminée par `/api` |
| `CisoApi` | Adresse de l'API CISO Assistant, terminée par `/api` |
| `Domaine` | Nom exact du domaine qui reçoit les fiches |
| `TypesPrestataires` | Valeurs du champ Type des entités Mercator à envoyer, `Externe` par défaut |
| `EnvoyerBesoins` | `$false` pour garder les besoins de sécurité saisis dans CISO Assistant |

Exemple :

```powershell
@{
    MercatorApi       = 'https://mercator.exemple.fr/api'
    CisoApi           = 'https://ciso.exemple.fr/api'
    Domaine           = 'Exemple SARL'
    TypesPrestataires = @('Externe')
    EnvoyerBesoins    = $true
}
```

### Options du script

| Option | Effet |
| --- | --- |
| *(aucune)* | Lance la copie |
| `-Simulation` | Affiche les fiches à créer ou à modifier, sans rien envoyer |
| `-Configurer` | Demande les identifiants et réserve le dossier à SYSTEM et aux administrateurs |

## Exemple

```text
[INFO] === Début ===
[INFO] Mercator : 4 applications, 5 serveurs logiques, 1 serveurs physiques, 3 prestataires
[INFO] Créer    MERCATOR-APP-1  Gestion commerciale
[INFO] Créer    MERCATOR-VM-1  SRV-AD
[INFO] Reprendre MERCATOR-VM-2  SRV-ERP
[...]
[INFO] === Fin : 12 créée(s), 1 modifiée(s), 0 identique(s), 0 à vérifier, 0 erreur(s) ===
```

Un serveur garde le lien vers son application et vers son hyperviseur :

![Fiche d'un serveur avec ses liens](captures/erp.png)

Les prestataires se trouvent dans Gestion des tiers, Entités :

![Prestataires dans CISO Assistant](captures/tiers.png)

## Fonctionnement

- Une fiche déjà présente avec le même nom et sans référence est reprise au lieu d'être créée en double. Avec une autre référence, elle est seulement signalée.
- Une fiche n'est renvoyée que si elle a changé dans Mercator. `etat.json` garde l'empreinte du dernier envoi. Une modification faite à la main dans CISO Assistant est donc remplacée au prochain changement de la fiche dans Mercator.
- Les niveaux de sécurité gardent le même chiffre dans les deux outils. Sur l'échelle `1-4` de CISO Assistant, un besoin `0` de Mercator devient `1`. Sur une échelle qui s'arrête à 3, le niveau 4 est affiché 3.
- Une description vide dans Mercator n'efface pas celle de CISO Assistant.
- Les liens ajoutés à la main vers d'autres actifs sont conservés.
- Une fiche disparue de Mercator est signalée dans le journal. Elle peut être liée à une analyse de risque, la suppression reste donc manuelle.

| Code de sortie | Signification |
| --- | --- |
| `0` | Terminé |
| `1` | Arrêt : configuration, connexion ou erreur imprévue |
| `2` | Terminé avec des fiches en erreur, voir `Mercator_vers_CISO.log` |

### Fichiers créés

| Fichier | Contenu |
| --- | --- |
| `identifiants.dat` | Compte Mercator et jeton CISO Assistant, chiffrés avec DPAPI pour la machine |
| `etat.json` | Empreinte des fiches envoyées. S'il est perdu, les fiches sont renvoyées, sans doublon |
| `Mercator_vers_CISO.log` | Journal de toutes les copies |

## Dépannage

| Message ou problème | Solution |
| --- | --- |
| `Identifiants absents` | Lancer le script avec `-Configurer` |
| `HTTP 401` sur Mercator | Vérifier le compte et son mot de passe |
| `HTTP 401` sur CISO Assistant | Le jeton est faux ou expiré, en générer un autre puis relancer `-Configurer` |
| `HTTP 403` | Vérifier le rôle `Auditor` dans Mercator et le groupe `Analyste` du domaine dans CISO Assistant |
| `Domaine … 0 trouvé(s)` | Le nom doit être identique à celui de CISO Assistant et le compte doit avoir accès à ce domaine |
| `HTTP 429` | Le script attend et réessaie. Voir [Limites](#limites) si le message revient souvent |
| `existe déjà avec une autre référence` | Deux fiches portent le même nom, renommer ou relier l'une des deux à la main |
| Aucun prestataire copié | Vérifier le champ Type des entités dans Mercator et `TypesPrestataires` |
| Erreur de certificat | Installer l'autorité de certification dans le magasin de l'ordinateur, pas seulement celui de l'utilisateur |

## Mise à jour et retrait

Pour mettre à jour, remplacer seulement `Mercator_vers_CISO.ps1`, puis lancer une simulation.

Pour retirer le script, supprimer la tâche planifiée et le dossier, puis révoquer le jeton dans CISO Assistant et désactiver le compte Mercator. Les fiches déjà copiées restent dans CISO Assistant.

```powershell
Unregister-ScheduledTask -TaskName 'Mercator vers CISO Assistant'
```

## Limites

- Mercator accepte 60 requêtes par minute par défaut, et le script en fait une par serveur logique. Il attend si la limite est atteinte. Pour un grand parc, augmenter `API_RATE_LIMIT` dans la configuration de Mercator.
- Les postes de travail, le réseau et les contrats ne sont pas copiés.
- Le lien entre un prestataire et ses applications n'est pas créé.

## Sécurité

- `identifiants.dat` est chiffré pour la machine et le dossier est réservé à SYSTEM et aux administrateurs. Ne pas élargir ces droits.
- Le jeton CISO Assistant a les droits de son propriétaire et une date d'expiration. Utiliser un compte dédié et noter la date de renouvellement.
- Ne jamais publier `identifiants.dat`, `etat.json`, le journal ni la configuration remplie.

## Et GLPI ?

Pour alimenter Mercator depuis GLPI, utiliser le connecteur officiel [mercator-glpi](https://github.com/sourcentis/mercator-glpi) :

```text
GLPI  →  mercator-glpi  →  Mercator  →  Mercator_vers_CISO.ps1  →  CISO Assistant
```

Pendant les essais, trois points demandaient de l'attention sur un Mercator déjà rempli :

- Une synchronisation complète voulait renommer en `[OLD]` les applications saisies à la main et absentes de GLPI. Commencer par `--dry-run` et limiter les types avec `--type`.
- Une machine mise à la corbeille dans GLPI était annoncée comme supprimée dans Mercator.
- Les fournisseurs de GLPI ne sont pas repris. Les prestataires se saisissent dans Mercator.

## Tutoriel

[GLPI, Mercator et CISO Assistant : saisir son inventaire une seule fois](https://www.gabinhocity.eu/synchroniser-glpi-mercator-ciso-assistant/) (en ligne à partir du 31 décembre 2026).

## Projet associé

[Export Mercator](https://github.com/gabinhocity/export_mercator) sauvegarde la cartographie pour la consulter hors ligne.

## Essais

Le détail des essais, avec ce qui reste à vérifier, se trouve dans [ESSAIS.md](ESSAIS.md). Les changements sont dans [CHANGELOG.md](CHANGELOG.md).

Un problème peut être signalé dans les [issues](https://github.com/gabinhocity/mercator_vers_ciso/issues). Retirer du journal les noms, les adresses et les contacts avant de le publier.

## Auteur

[@gabinhocity](https://github.com/gabinhocity) — projet indépendant, sans lien avec les éditeurs de Mercator et de CISO Assistant.

## Licence

[MIT](LICENSE).
