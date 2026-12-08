# AeroResilience BI — Synthèse EDA BTS

## Périmètre
- Source : `On_Time_Reporting_Carrier_On_Time_Performance_(1987_present)_2024_1.csv`.
- 547,271 enregistrements, 110 colonnes.
- Période : 2024-01-01 00:00:00 à 2024-01-31 00:00:00.
- Compagnies : 15; appareils identifiés : 5604.

## Qualité
- Doublons exacts : 0; lignes avec clé métier répétée : 0.
- Colonnes entièrement vides : 17.
- Dates invalides : 0.
- Vols annulés : 20,389; déroutés : 1,512.
- Identifiants appareil renseignés : 99.03%.
- Couverture des champs nécessaires aux rotations parmi les vols réalisés : 100.00% (ne prouve pas la continuité).
- Contrôles présentant un nombre non nul : 0. Voir le rapport détaillé.

## Indicateurs pilotes
- K1 : 75.94% (398,960/525,370; 21,901 exclus).
- K2 : 27.10% (148,311/547,271; 0 indéterminés).
- K9 : comparaison exploratoire sur segments communs ; 15 compagnies avec écart estimable.
- K3 : 56,107 départs des aéroports pilotes (10.25% du trafic), dont 56,107 départs convertibles en UTC ; jointure météo à réaliser.
- K4 à K8 : reconstruction et validation des séquences à réaliser.

## Recommandations pour l’ETL
1. Conserver les statuts et les valeurs manquantes structurelles ; ne pas imputer les retards à zéro.
2. Exclure les colonnes hors périmètre analytique par sélection documentée, sans modifier les fichiers bruts.
3. Valider le grain, les dates, les identifiants, les durées et les contrôles de cohérence.
4. Préparer un référentiel complet des fuseaux horaires, reconstruire les rotations sur le réseau entier et documenter les ruptures/censures.
5. Explorer NOAA, contrôler les unités, les codes qualité, la couverture et les doublons puis tester la jointure temporelle.
6. Étendre le périmètre historique seulement après validation du pilote ; recalibrer les cibles sur des périodes comparables.

## Limites
Les taux sont descriptifs et provisoires. Les causes déclarées ne prouvent pas de causalité. Le périmètre couvre janvier 2024 et trois stations météo pilotes ; aucune conclusion annuelle ni validation complète de la résilience n’est revendiquée.
