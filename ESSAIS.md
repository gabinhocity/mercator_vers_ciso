# Journal d'essais

29 décembre 2026 : Mercator 2026.12.28, CISO Assistant 4.5.1 (édition communautaire), Windows 11, PowerShell 5.1. Données fictives : 4 applications, 5 serveurs logiques, 1 serveur physique et 3 prestataires.

| Essai | Résultat |
| --- | --- |
| Simulation | 12 fiches à créer, 1 à reprendre, rien d'écrit dans l'état |
| Première copie | 12 créées, 1 reprise (serveur saisi à la main dans CISO Assistant), 0 erreur, environ 3 s |
| Deuxième copie | 13 identiques, aucun envoi |
| Lien ajouté à la main sur un serveur repris | Conservé |
| Contact modifié dans Mercator | Mis à jour |
| Serveur supprimé dans Mercator | Signalé, conservé dans CISO Assistant |
| Serveur restauré dans Mercator | 13 identiques |
| Serveur et prestataire supprimés dans CISO Assistant | Recréés, liens rétablis |
| Fichier `etat.json` perdu | 13 fiches renvoyées, aucun doublon |
| Domaine inexistant | Arrêt, code 1 |
| Compte CISO Assistant limité au groupe Analyste du domaine | Création et modification acceptées |
| Compte Mercator avec le rôle Auditor | Lecture acceptée |

## Essais avec des serveurs simulés

Un faux Mercator et un faux CISO Assistant ont servi à tester la version 1.0.0 avec 120 applications, 150 serveurs logiques, 3 serveurs physiques et 105 prestataires.

| Essai | Résultat |
| --- | --- |
| Première copie | 378 créées, 0 erreur, 300 liens |
| Deuxième copie | 378 identiques, aucun doublon |
| HTTP 429 pendant une lecture et pendant une création | Attente puis reprise, aucun doublon |
| Échelles `1-4`, `0-4` et `0-3` | Un besoin 3 reste affiché 3 |
| Champs facultatifs absents de la réponse | Copie terminée |

## Corrigé pendant les essais

- Les niveaux de sécurité étaient affichés avec un cran de trop. L'API attend un rang de 0 à 4 et non le chiffre affiché. Le script lit maintenant l'échelle réglée dans CISO Assistant.
- Une description vide dans Mercator effaçait celle de CISO Assistant.
- Un champ facultatif absent de la réponse de Mercator arrêtait le script.
- La recherche des liens parcourait toute la liste pour chaque fiche.

Ces deux dernières corrections ont été contrôlées avec les serveurs simulés, pas avec les vraies applications.

## Reste à vérifier

- La saisie des identifiants avec `-Configurer` : le fichier chiffré a été préparé autrement pendant les essais.
- La tâche planifiée sous le compte SYSTEM.
- Les adresses en HTTPS : les essais ont été faits en HTTP sur un réseau local.
- Un parc de plus de 100 fiches sur de vraies applications.
- Les échelles de sécurité `1-3`, `1-5` et `FIPS-199`.
