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
- Contrôles finaux : 10/10 réussis.

## Limites
- Périmètre janvier 2024 local, trois stations, seuils météo exploratoires ; pas de conclusion annuelle ni causale.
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
