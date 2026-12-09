# 07 — Répartition proposée et interfaces de travail

Répartition par rôle (noms des membres à compléter par l'équipe). État de départ commun : sauvegarde PostgreSQL du 9 décembre 2026.

| Membre | Périmètre | Livrables attendus |
|---|---|---|
| 1 — Data Engineering / DW | ETL, dimensions, faits Vol et Météo, documentation, intégration finale | Scripts, sauvegarde, dictionnaire, validation et README |
| 2 — Rotations / résilience | Horaires UTC, reconstruction des rotations, propagation et récupération | Notebook/script, référentiel fuseaux documenté, script d'enrichissement et chargement fait_transition, rapport qualité |
| 3 — Data Marts / OLAP | Modèle analytique, agrégations, KPI et requêtes multidimensionnelles | SQL versionné dans datamart, résultats de contrôle, documentation des grains et des KPI, démonstration roll-up/drill-down/slice/dice |
| 4 — Power BI | Modèle sémantique, mesures et restitution | Rapport PBIX, mesures DAX documentées, tableaux de bord, captures et guide d'utilisation |

## Contrat membre 2

- Partir de staging et fait_vol ; joindre par `flight_id_source = flight_id`, conserver `id_vol` et ne pas recréer les vols.
- Déterminer les fuseaux IANA du réseau et reconstruire les dates et heures UTC prévues/réelles en tenant compte des passages de minuit, annulations et détournements. Valider la cohérence avec les durées et retards disponibles.
- Exclure UNKNOWN des rotations ; vérifier l'ordre temporel et la continuité destination précédente = origine suivante ; documenter les cas ambigus et les exclusions, sans créer artificiellement des transitions en sautant des vols non exploitables.
- Fixer avec l'équipe les conventions d'escale, de persistance et de récupération, les seuils et le traitement des limites de période. Livrer un script transactionnel, des statistiques de couverture et des tests d'intégrité.

## Contrat membre 3

- Construire d'abord des data marts de ponctualité/perturbation et météo à partir du DW disponible. Propositions de noms : `datamart.dm_performance`, `datamart.dm_meteo` ; grain exact à documenter. Le mart rotations viendra après le membre 2.
- Respecter les rôles origine/destination, dates locales/UTC, classifications V1/V2 et les règles K1–K3 du dictionnaire. Exposer numérateurs et dénominateurs pour les taux. Valider K1/K2 globaux et comparer K3 au notebook.
- Documenter les opérations OLAP avec exemples SQL (`GROUP BY`, `ROLLUP`, filtres) et résultats. Ne pas moyenner des taux de groupes.

## Contrat membre 4

- Peut commencer maintenant avec les deux faits disponibles et leurs dimensions ; privilégier ensuite les vues stables livrées par le membre 3.
- Pages proposées : performance nationale, météo du pilote et comparaison V1/V2, résilience/rotations après livraison du membre 2.
- Montrer période, périmètre, unités, dénominateurs et couverture ; gérer NULL/BLANK et filtres. Éviter les relations ambiguës entre les multiples rôles de date, heure, aéroport et condition météo.
- Vérifier les indicateurs globaux contre PostgreSQL. Livrer le PBIX et préciser les paramètres de connexion, sans identifiants secrets.

## Coordination

Les membres 2, 3 et 4 peuvent travailler en parallèle sur une restauration locale. Les modifications de ces copies ne se synchronisent pas. Le membre 1 intègre les scripts dans une base de test, valide les dépendances et actualise la sauvegarde commune. Aucun membre ne doit modifier les noms des tables/colonnes existantes sans accord et migration documentée. Les analyses rotations et leur visualisation restent dépendantes de la livraison du membre 2.
