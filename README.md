# AeroResilience BI

Projet académique de Business Intelligence consacré à la ponctualité, aux perturbations des vols et à la résilience opérationnelle du réseau aérien américain. État de référence : 9 décembre 2026 (données étudiées : janvier 2024).

## Objectifs et périmètre

- Mesurer la ponctualité et les perturbations à l'échelle du réseau BTS : 547 271 vols, 334 aéroports, 15 compagnies.
- Étudier l'association entre conditions météorologiques et perturbations sur les départs de JFK, ORD et ATL : 56 107 vols et 3 914 observations NOAA préparées, marge temporelle incluse.
- Étudier ensuite les rotations d'avions, la propagation des retards et la récupération opérationnelle. Cette dernière phase n'est pas encore réalisée.

## Architecture

```text
BTS (CSV) + NOAA GHCNh (PSV) + référentiel stations
    -> Python / Pandas : EDA, contrôle qualité, intégration
    -> Parquet : data/processed/k3_v2/
    -> Python / PyArrow / Psycopg2 : COPY vers PostgreSQL
    -> staging : 2 tables
    -> dw : constellation (7 dimensions, 3 faits)
    -> datamart : à construire
    -> OLAP / Power BI : à réaliser
```

DuckDB fait partie des outils disponibles dans l'environnement Python ; le stockage persistant du DW est PostgreSQL 17.5. Power BI et les data marts ne sont pas encore livrés.

## Démarrage rapide : restaurer le DW

Le fichier `backups/aeroresilience_dw.backup` (40 915 715 octets) contient les schémas, les données et les contraintes. Sa restauration a été testée sur une base indépendante. Voir [Guide de restauration](docs/06_Guide_Restauration.md). Les autres membres peuvent travailler sans réexécuter l'ETL. Le fichier de sauvegarde doit être transmis séparément du code si exclu de Git.

## Environnement Python (si ETL ou rotations nécessaires)

Python 3.11 et les dépendances fixées dans `requirements.txt`. Exemple Windows CMD, depuis la racine :

```cmd
conda create -n aeroresilience_clean python=3.11 pip -y
conda activate aeroresilience_clean
set PYTHONNOUSERSITE=1
python -m pip install -r requirements.txt
python -m ipykernel install --user --name aeroresilience_clean --display-name "AeroResilience Clean" --env PYTHONNOUSERSITE 1
```

Sélectionner ce kernel dans VS Code. Adapter les chemins absolus éventuellement présents dans les notebooks au poste utilisé. Exécuter les notebooks dans l'ordre 01, 02, 03 uniquement si une régénération est nécessaire. Le script 07 charge les Parquet ; le 08 complète les dimensions ; le 09 réalise le chargement initial des faits. Ne pas les relancer sur une base restaurée. La reconstruction entièrement à partir de zéro nécessite également le DDL initial des dimensions, qui n'est pas présent dans l'arborescence remise.

## Organisation

| Dossier | Contenu |
|---|---|
| `data/raw/` | CSV BTS janvier 2024 et trois fichiers NOAA annuels 2024 |
| `data/reference/` | Correspondances aéroport / station / fuseau |
| `data/processed/` | EDA, graphiques, rapports et exports |
| `data/processed/k3_v2/` | Exports de référence V1/V2 et deux Parquet d'alimentation |
| `notebooks/` | 01 EDA BTS, 02 EDA NOAA V2, 03 intégration BTS–NOAA V2 |
| `scripts/` | Scripts SQL et Python de chargement |
| `backups/` | Sauvegarde PostgreSQL |
| `docs/` | Rapports d'analyse et documentation technique |

## Résultats vérifiés

| Indicateur | Valeur |
|---|---:|
| K1 — ponctualité | 398 960 / 525 370 = 75,9389 % |
| K2 — perturbation | 148 311 / 547 271 = 27,1001 % |
| Vols associés à une observation météo | 56 107 |
| K3 standardisé V1 (notebook) | 9,81 points |
| K3 standardisé V2, seuil 35 km/h (notebook) | 15,15 points |

K3 provient des résultats d'intégration et n'a pas encore été recalculé dans le DW. Il s'agit d'une association exploratoire, non d'un effet causal.

## Documentation

- [Data Warehouse](docs/04_Data_Warehouse.md)
- [Dictionnaire des données et KPI](docs/05_Dictionnaire_Donnees.md)
- [Guide de restauration](docs/06_Guide_Restauration.md)
- [Répartition des tâches et interfaces](docs/07_Repartition_Taches.md)
- [Rapport d'intégration V2](docs/k3_v2/03_Integration_BTS_NOAA_summary.md)

## Limites

Janvier 2024 seulement pour les vols ; météo limitée à trois aéroports. Horaires UTC de départ prévu disponibles uniquement dans le périmètre pilote ; autres horodatages UTC et dates d'arrivée/départ réels à compléter. `fait_transition` est vide. Les précipitations ne sont pas standardisées. Certains noms et métadonnées d'aéroports et de compagnies restent absents. `UNKNOWN` est un avion technique et ne doit jamais être utilisé pour reconstruire une rotation. Ne jamais convertir une mesure manquante en zéro sans justification.
