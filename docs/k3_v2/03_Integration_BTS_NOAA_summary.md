# AeroResilience BI — Intégration BTS–NOAA

- Vols nationaux conservés : 547,271.
- Vols pilotes : 56,107 (10.25 % du réseau).
- Horodatages UTC valides : 56,107.
- Observation météo dans les 60 min : 56,107 (100.00 %).
- Mesure K3 valide dans les 60 min : 56,107 (100.00 %).
- Classe météo connue : 12,940 (23.06 %).
- Écart brut défavorable moins référence : 6.41 points.
- K3 standardisé : 9.81 points (NaN signifie non estimable).
- Taux standardisé défavorable : 43.11 % ; référence : 33.30 %.
- Support commun : 51/134 strates ; 10,921 vols ; 84.40 % des vols classés de statut connu, 19.46 % de tous les vols pilotes.
- Contrôles finaux : 14/14 réussis.

## Comparaison des versions (mêmes observations)
- V1_rafales_50 : couverture classe 23.06 % ; support 10,921 vols (19.46 %) ; K3 9.81 points.
- V2_vent_25 : couverture classe 100.00 % ; support 53,013 vols (94.49 %) ; K3 14.58 points.
- V2_vent_30 : couverture classe 100.00 % ; support 47,209 vols (84.14 %) ; K3 16.20 points.
- V2_vent_35 : couverture classe 100.00 % ; support 43,157 vols (76.92 %) ; K3 15.15 points.
- V2_vent_40 : couverture classe 100.00 % ; support 39,154 vols (69.78 %) ; K3 11.79 points.

## Limites
- Périmètre janvier 2024 local, trois stations, seuils météo exploratoires ; pas de conclusion annuelle ni causale.
- V2 utilise la vitesse de vent mesurée plutôt que les rafales ; le seuil de 35 km/h et ses variantes sont exploratoires. La comparaison ne prouve ni la causalité ni une équivalence physique des critères.
- Les rafales manquantes ne sont pas imputées ; les classes inconnues sont exclues de K3 et leur taux de perturbation est documenté.
- Les groupes comparables sont définis par origine, compagnie, tranche horaire locale de 4 h ; minimum 20 vols par classe, poids communs de volume combiné. Les autres segmentations sont des analyses de sensibilité.
- Les facteurs non contrôlés (destination, congestion, jour, etc.) et la dépendance entre vols exposés à une même observation limitent l’interprétation.
- Les données NOAA commencent en 2024 ; la couverture aux limites est mesurée, sans inventer de mesures.
- Aucun vol hors périmètre météo n'est supprimé. Les horaires nationaux et les rotations seront validés à l'étape suivante.

## Livrables
- Table nationale : bts_noaa_flights_enriched.parquet
- Table pilote : bts_noaa_pilot_enriched.csv
- Rapports de couverture, K3 et sensibilité : integration_*.csv
- Graphiques : integration_figures/
