# AeroResilience BI — Synthèse EDA NOAA

Période descriptive : janvier 2024 UTC ; fichiers sources : trois stations pilotes.
- Lignes sources en janvier : 3,814.
- Observations uniques en janvier : 3,814.
- Observations uniques avec marge : 3,914.
- Dates non interprétables sur les fichiers annuels : 0.
- Doublons exacts dans la fenêtre élargie : 0.
- Lignes à clé station–instant répétée dans la fenêtre élargie : 0.

## Couverture par station
- JFK : 1157 observations ; couverture horaire 100.00 % ; heures classifiables 25.27 % ; classes défavorable/référence/inconnue = 118/109/930. Deux classes présentes — tester la jointure BTS.
- ORD : 1492 observations ; couverture horaire 100.00 % ; heures classifiables 32.93 % ; classes défavorable/référence/inconnue = 159/255/1078. Deux classes présentes — tester la jointure BTS.
- ATL : 1165 observations ; couverture horaire 100.00 % ; heures classifiables 30.51 % ; classes défavorable/référence/inconnue = 90/193/882. Deux classes présentes — tester la jointure BTS.

## Limites et prochaine étape
- Filtrage QC par couple source–code suivant les règles du projet GHCN Hourly ; les combinaisons non validées restent exclues et les candidats sont conservés pour audit.
- Rafales manquantes non imputées à zéro. Les précipitations restent à documenter par durée d’accumulation.
- Seuils exploratoires : visibilité < 1 km ou rafales ≥ 50 km/h.
- K3 non calculé : nécessite la jointure BTS, une couverture suffisante et des segments comparables.
- Tester la jointure as-of station/UTC avec tolérance 60 min, mesurer la couverture par compagnie et aéroport, puis analyser les classes météo.
