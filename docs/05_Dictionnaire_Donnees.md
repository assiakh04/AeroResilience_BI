# 05 — Dictionnaire des données et contrat KPI

Les noms correspondent aux scripts DW utilisés. Les champs sont regroupés par rôle ; `\d dw.nom_table` dans psql fournit les types et contraintes exacts de la base restaurée.

## Dimensions

| Table | Clé primaire | Attributs et rôle |
|---|---|---|
| dim_date | id_date | date_complete, jour, mois, nom_mois, trimestre, annee, jour_semaine, numero_jour_semaine, weekend, saison ; clé YYYYMMDD |
| dim_heure | id_heure | heure, minute, heure_complete, tranche_horaire ; clé HHMM entière, 1 440 minutes et tranches de 4 h |
| dim_aeroport | id_aeroport | code_aeroport (unique), nom_aeroport, ville, etat, pays, latitude, longitude, fuseau_horaire |
| dim_compagnie | id_compagnie | code_compagnie (unique), nom_compagnie |
| dim_avion | id_avion | tail_number (unique), UNKNOWN technique |
| dim_station | id_station | code_station (unique), nom_station, latitude, longitude, altitude (m) |
| dim_condition_meteo | id_condition | code_condition, libelle, description, version_classification ; unicité code/version |

## fait_vol

| Champ(s) | Sémantique / unité |
|---|---|
| id_vol | BIGINT, clé technique |
| flight_id_source | TEXT unique non nul ; lien avec staging.vols_enrichis.flight_id |
| id_date_vol, id_compagnie, id_avion, id_aeroport_origine, id_aeroport_destination | FK des rôles métier |
| numero_vol, heure_depart_prevue_source | Numéro du vol et HHMM source ; participent à la clé métier avec date, compagnie et aéroports |
| id_date_depart_prevu, id_date_arrivee_prevue, id_date_depart_reel, id_date_arrivee_reelle | FK date des événements locaux ; seule la date de départ prévu est alimentée au chargement initial |
| id_heure_depart_prevu, id_heure_arrivee_prevue, id_heure_depart_reel, id_heure_arrivee_reelle | FK heure locale ; valeurs absentes conservées NULL |
| depart_prevu_utc, arrivee_prevue_utc, depart_reel_utc, arrivee_reelle_utc | TIMESTAMPTZ ; seul depart_prevu_utc est alimenté dans le pilote à ce stade |
| id_condition_meteo_v1, id_condition_meteo_v2 | FK distinctes vers dim_condition_meteo |
| id_station, observation_meteo_utc, age_observation_minutes | Observation météo associée, âge en minutes, NULL hors périmètre |
| retard_depart_minutes, retard_arrivee_minutes | Retards signés en minutes ; valeurs négatives possibles (avance) |
| distance_miles, duree_prevue_minutes, duree_reelle_minutes | Distance en miles, durées en minutes |
| annule, deroute, retard_depart_15, retard_arrivee_15, perturbe | Booléens ; NULL = inconnu/non applicable, pas FALSE |
| retard_transporteur_minutes, retard_meteo_minutes, retard_nas_minutes, retard_securite_minutes, retard_avion_precedent_minutes | Causes de retard BTS en minutes ; ne pas assimiler NULL à 0 |
| nb_vol | 1 par vol |

## fait_meteo

| Champ(s) | Sémantique / unité |
|---|---|
| id_observation | BIGINT, clé primaire |
| id_station, instant_utc | FK station et instant exact TIMESTAMPTZ ; paire unique |
| id_date, id_heure | FK date et minute UTC |
| id_condition_meteo_v1, id_condition_meteo_v2 | Deux versions de classification |
| temperature_c, visibilite_km | °C, km |
| vitesse_vent_kmh, rafales_kmh | km/h |
| precipitations_mm | mm ; non alimenté |
| nb_observation | 1 par observation |

Jointure vol-météo : `f.id_station = m.id_station AND f.observation_meteo_utc = m.instant_utc`. Ne pas joindre seulement sur date ou station. Plusieurs vols peuvent partager une observation : compter les observations distinctes si nécessaire.

## fait_transition (structure uniquement)

| Champ(s) | Sémantique |
|---|---|
| id_transition | BIGINT, PK |
| id_vol_precedent, id_vol_suivant | FK fait_vol ; paire unique, vols différents |
| id_date, id_heure, id_avion, id_compagnie, id_aeroport_escale | FK ; convention de date/heure de transition à fixer avant chargement |
| retard_arrivee_precedent_minutes, retard_depart_suivant_minutes | Retards signés en minutes |
| intervalle_prevu_minutes, escale_reelle_minutes | Durées entre vols ; calcul et règles de validation à documenter |
| persistance_retard | Booléen ; définition métier à fixer avec l'équipe rotations |
| nb_transition | 1 par transition |

## Stations et classification

| Aéroport | Station | Fuseau IANA |
|---|---|---|
| JFK | USW00094789 | America/New_York |
| ORD | USW00094846 | America/Chicago |
| ATL | USW00013874 | America/New_York |

V1 : défavorable si visibilité < 1 km ou rafales ≥ 50 km/h ; référence si les deux mesures sont connues et respectent les seuils inverses. V2 : vitesse du vent ≥ 35 km/h remplace les rafales. Si aucun critère défavorable n'est établi et qu'une mesure nécessaire manque, classe inconnue. Hors périmètre : départ hors des trois aéroports pilotes (pour les vols). Seuils exploratoires, pas normes réglementaires.

## Contrats KPI

- **K1 — ponctualité** : vols non annulés, non déroutés, statut de retard à l'arrivée connu, avec retard < 15 min / tous les vols non annulés et non déroutés dont ce statut est connu. Référence : 75,9389 %.
- **K2 — perturbation** : vols annulés, déroutés ou arrivant avec au moins 15 min de retard / vols au statut de perturbation connu. Dans le DW : `COUNT(*) FILTER (WHERE perturbe IS TRUE) / NULLIF(COUNT(perturbe),0)` (multiplication par 100.0 avant division). Référence : 27,1001 %.
- **K3 — écart standardisé de perturbation météo** : différence entre taux K2 des classes défavorable et référence, en points de pourcentage. Strates = origine × compagnie × tranche horaire locale de 4 h ; minimum 20 vols au statut K2 connu par classe et par strate ; poids communs proportionnels au volume combiné des deux classes dans les strates retenues. Exclure inconnue et hors périmètre ; documenter la couverture et le support commun. Références exploratoires du notebook : V1 9,81 points ; V2 vent 35 km/h 15,15 points. Recalcul SQL/BI encore à réaliser.

Ne jamais agréger les taux en faisant la moyenne simple des pourcentages : recalculer à partir des numérateurs et dénominateurs. Un dénominateur nul donne NULL/BLANK. Les KPI de rotation et récupération restent à définir et valider selon le cahier des charges, non à considérer comme nuls.
