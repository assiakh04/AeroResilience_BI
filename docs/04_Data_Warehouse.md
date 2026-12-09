# 04 — Conception et réalisation du Data Warehouse

## Choix du modèle

La constellation sépare trois processus métier de grains différents tout en mutualisant les dimensions conformes. Une table unique mélangerait vols, observations météo et transitions, avec risque de duplication des mesures. Les dimensions de date, heure et condition météo jouent plusieurs rôles ; les jointures doivent expliciter ces rôles.

| Fait | Grain | Dimensions référencées |
|---|---|---|
| `dw.fait_vol` | Un vol BTS | Date, heure, compagnie, avion, aéroport (origine/destination), station (facultative), condition météo V1/V2 |
| `dw.fait_meteo` | Une observation par station et instant UTC | Station, date UTC, heure UTC, condition météo V1/V2 |
| `dw.fait_transition` | Une paire de vols consécutifs validée dans une rotation | Date, heure, avion, compagnie, aéroport d'escale ; deux FK vers fait_vol |

## Schémas PostgreSQL

- `staging` : `vols_enrichis` (547 271 × 68), `observations_meteo` (3 914 × 52).
- `dw` : tables dimensionnelles et faits, clés primaires, étrangères et contraintes d'unicité.
- `datamart` : schéma créé, livrables analytiques à construire.

## Chargement réalisé

| Table | Lignes |
|---|---:|
| dim_date | 370 |
| dim_heure | 1 440 |
| dim_aeroport | 334 |
| dim_compagnie | 15 |
| dim_avion | 5 605 |
| dim_station | 3 |
| dim_condition_meteo | 8 |
| fait_vol | 547 271 |
| fait_meteo | 3 914 |
| fait_transition | 0 |

Total dimensions : 7 775. Les 5 605 entrées avion incluent 5 604 immatriculations et `UNKNOWN` (5 293 vols sans immatriculation). Les trois stations ont leurs coordonnées et altitude renseignées. Les volumes ci-dessus sont ceux obtenus dans la console PostgreSQL.

## ETL et traçabilité

1. EDA BTS et NOAA : contrôle des données, doublons, valeurs manquantes, cohérence et faisabilité des KPI.
2. Intégration : correspondance origine/station, départ prévu converti en UTC dans le pilote ; dernière observation disponible antérieure ou égale au départ, tolérance de 60 minutes ; conservation de tous les vols nationaux.
3. Export Parquet : `bts_noaa_flights_enriched.parquet` et `noaa_observations_prepared.parquet` dans `data/processed/k3_v2/`.
4. Script 07 : chargement massif transactionnel vers staging via COPY.
5. Scripts 04–06 : dimensions temporelles, conditions, stations ; script 08 : dimensions métier et métadonnées stations.
6. Script 09 : jointures vers dimensions, chargement initial des faits Vol et Météo, contrôles de volumes, cohérence météo et reproduction de K1/K2. `flight_id_source` conserve l'identifiant de staging et permet la liaison future des rotations.

## Validation et restauration

COMMIT obtenu pour les scripts 07, 08 et 09. Sauvegarde custom créée via pg_dump 17.5 ; catalogue lisible (98 entrées). Restauration effectuée dans `aeroresilience_test` : 10 tables DW retrouvées, volumes des trois faits identiques. Ce test ne constitue pas une comparaison exhaustive ligne par ligne de toutes les tables. Le script `scripts/10_validate_dw.sql` permet de compléter les contrôles de référence sans modifier les données.

## Travaux restants

Reconstruction des horaires nationaux, rotations et propagation, alimentation de `fait_transition`, validation finale de l'ensemble du DW, data marts, OLAP, modèle Power BI et restitution. Conserver une distinction explicite entre données manquantes et vols hors périmètre météo. Ne pas attribuer de causalité aux écarts météo observés.
