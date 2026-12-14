# AeroResilience BI — Audit, optimisation et Data Marts (V2)

État du lot de janvier 2024 au 14 décembre 2026. Environnement : PostgreSQL 17.5. Cette note complète la documentation initiale du Data Warehouse ; elle ne remplace pas le dictionnaire existant.

## 1. Scripts et ordre d'exécution

Sur un DW déjà alimenté et validé par les scripts 07 à 10 :

| Script | Rôle |
|---|---|
| `scripts/11_audit_data_quality.sql` | Audit en lecture seule des faits, clés et jointures |
| `scripts/12_optimize_dw.sql` | Statistiques, plans d'exécution et index candidats |
| `scripts/13_create_datamart_performance.sql` | Vue détaillée et agrégat de performance |
| `scripts/14_create_datamart_meteo.sql` | Vues et agrégats météo, calcul K3 (version corrigée) |
| `scripts/16_validate_datamarts_partiel.sql` | Réconciliation et validation en lecture seule |

Le script 15 est réservé au Data Mart Résilience, non encore réalisé. Les scripts 13 et 14 rafraîchissent leurs vues matérialisées existantes ; une migration explicite sera nécessaire si leur définition change. Après une modification des données du DW, rafraîchir les agrégats et relancer la validation. Ne pas réexécuter le chargement initial sur une base restaurée simplement pour accéder aux Data Marts.

## 2. Audit qualité du DW

Résultats de l'exécution réelle du script 11 : 547 271 vols et 3 914 observations météo, sans doublon ni différence de mesures contrôlées avec le staging. Les 28 contraintes FK recensées (16 pour les vols, 5 pour la météo et 7 pour les transitions) sont validées. Les contrôles métier, temporels sur les valeurs disponibles et d'association météo ne signalent aucun écart. Les contrôles portant sur les transitions ne sont pas concluants, la table étant vide.

Limites observées : 5 293 immatriculations inconnues ; 491 164 départs prévus UTC absents ; arrivées prévues et horaires réels UTC absents pour les 547 271 vols ; 6 températures et 3 173 rafales manquantes ; précipitations absentes pour les 3 914 observations. Ces valeurs ne doivent pas être imputées arbitrairement. La couverture météo est limitée aux départs ATL, JFK et ORD (56 107 vols).

## 3. Optimisation SQL

| Requête | Avant (ms) | Après (ms) | Index utilisé après |
|---|---:|---:|---|
| JFK, du 8 au 14 janvier | 289,248 | 1,916 | `idx_ar_vol_orig_date` |
| DL, du 8 au 14 janvier | 24,713 | 8,563 | `idx_ar_vol_comp_date` |
| Météo V2 défavorable, du 8 au 14 janvier | 134,089 | 3,522 | `idx_ar_vol_meteo_v2_date` |

Mesure : `Execution Time` de `EXPLAIN ANALYZE`. Les trois index ont été utilisés par le planificateur. Leurs tailles observées sont respectivement 4 000, 3 848 et 416 kB (environ 8,07 Mio au total). Les volumes restent inchangés. Ces mesures avant/après sont exploratoires, sans répétition ni neutralisation des caches ; elles ne constituent pas une estimation isolée de l'effet causal des index. Pour un benchmark, répéter les tests dans des conditions comparables et publier la médiane et la dispersion.

## 4. Couche décisionnelle : objets, grains et usages

| Objet dans `datamart` | Type | Grain / usage |
|---|---|---|
| `performance` | Vue | Un vol ; analyse détaillée, heure et axes métier |
| `performance_jour` | Vue matérialisée | Jour × compagnie × origine × destination ; 235 565 lignes, 547 271 vols représentés |
| `meteo` | Vue | Un vol pilote ; 56 107 lignes |
| `meteo_observations` | Vue | Une observation station × instant UTC ; 3 914 lignes |
| `meteo_classes` | Vue | Un vol pilote × version V1/V2 ; 112 214 lignes |
| `meteo_jour` | Vue matérialisée | Version × jour × origine × compagnie × classe ; 2 940 lignes |
| `meteo_strates` | Vue matérialisée | Population × version × origine × compagnie × tranche locale de 4 h |
| `meteo_k3_strates` | Vue | Même grain ; admissibilité, rétention et écart de taux |
| `meteo_k3` | Vue | Population × version × niveau (global, aéroport ou compagnie) × groupe |
| `meteo_k3_brut` | Vue | Une version ; comparaison non standardisée |

### Mesures et règles d'agrégation

- K1 = `100.0 * SUM(k1_num) / NULLIF(SUM(k1_den), 0)` : arrivées sans retard de 15 minutes parmi les vols non annulés, non déroutés dont le statut de retard à l'arrivée est connu.
- K2 = `100.0 * SUM(k2_num) / NULLIF(SUM(k2_den), 0)` : vols perturbés parmi les vols dont le statut de perturbation est connu.
- Retard moyen à l'arrivée sur `performance_jour` : `SUM(somme_retard_arrivee_minutes) / NULLIF(SUM(nb_retards_arrivee_connus), 0)` (minutes, valeurs signées disponibles).
- Ne pas moyenner des pourcentages ni des moyennes de groupes sans pondération. Les compteurs et sommes sont additifs à grain compatible.
- Ne jamais sommer les vols des deux versions météo : filtrer `version_classification`. Pour les statistiques météorologiques par observation, utiliser `meteo_observations`, pas les mesures répétées par vol.
- K3 : écart en points de pourcentage entre les taux de perturbation défavorable et de référence, standardisé par strate (origine × compagnie × tranche locale de 4 h), avec au moins 20 vols au statut de perturbation connu par classe. Poids proportionnel à la taille totale des deux classes dans la strate retenue. Support propre par version ou commun aux deux versions ; ne pas confondre ces populations. K3 n'est pas additif : recalculer à partir des strates retenues en conservant les poids, et ne pas additionner les niveaux global/aéroport/compagnie de `meteo_k3`.
- V1 utilise visibilité et rafales ; V2 visibilité et vitesse du vent. La couverture de classification pilote est de 23,06 % en V1 et 100 % en V2. Une association descriptive ne prouve pas la causalité.

## 5. Résultats de validation du lot

| Indicateur | Référence validée |
|---|---:|
| K1 national | 75,9389 % (398 960 / 525 370) |
| K2 national | 27,1001 % (148 311 / 547 271) |
| Retard moyen à l'arrivée | 10,35 min |
| K3 V1 support propre | 9,8108 pp (51 strates ; 10 921 vols) |
| K3 V2 support propre | 15,1470 pp (46 strates ; 43 157 vols) |
| K3 V1 support commun | 9,7345 pp (42 strates ; 10 156 vols) |
| K3 V2 support commun | 8,5312 pp (42 strates ; 10 156 vols) |

Script 16 : zéro différence au grain complet des agrégats Performance et Météo sur les mesures testées ; zéro anomalie de duplication contrôlée ; K1/K2/K3 concordants. La validation est partielle à l'échelle du projet, car `dw.fait_transition` contient zéro ligne.

## 6. Restauration et transmission

Sauvegarde locale : `backups/aeroresilience_dw_v2_datamarts.backup` (40 936 659 octets, 117 entrées au catalogue, format Custom). Elle inclut les trois schémas, les tables, contraintes, séquences, sept vues, trois vues matérialisées et six nouveaux index. Le catalogue a été lu avec succès ; le test de restauration V2 doit encore être confirmé.

Utiliser PostgreSQL 17 (ou une version compatible plus récente) et les outils clients appropriés. Dans CMD, à la racine du dépôt, avec les exécutables PostgreSQL dans le PATH :

```cmd
createdb -h localhost -U postgres aeroresilience_test_v2
pg_restore -h localhost -U postgres --exit-on-error -d aeroresilience_test_v2 backups/aeroresilience_dw_v2_datamarts.backup
psql -h localhost -U postgres -d aeroresilience_test_v2 -v ON_ERROR_STOP=1 -f scripts/16_validate_datamarts_partiel.sql
```

Utiliser une base cible neuve ; ne pas relancer la restauration sur une base déjà restaurée. Partager la sauvegarde séparément du dépôt GitHub. Les collègues peuvent utiliser `datamart.performance_jour` et `datamart.meteo_jour` pour l'OLAP et les premiers dashboards, ainsi que `datamart.meteo_k3` pour les résultats standardisés prédéfinis. Prévoir un rôle PostgreSQL en lecture seule pour les outils BI.

## 7. Travaux restants

Reconstruction des rotations, alimentation et audit de `fait_transition`, Data Mart Résilience, validation intégrale, analyses OLAP, benchmark comparatif Power BI / Apache Superset / Metabase et dashboards. Superset est un candidat, pas encore un vainqueur mesuré. Aucun résultat de benchmark BI n'est disponible dans cette note.
