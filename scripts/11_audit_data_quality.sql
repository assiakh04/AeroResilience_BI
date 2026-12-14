\set ON_ERROR_STOP on
\pset pager off
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL TIME ZONE 'UTC';
\echo === 1. Volumes et contraintes ===
SELECT 'fait_vol' AS objet, count(*) AS lignes FROM dw.fait_vol
UNION ALL SELECT 'fait_meteo', count(*) FROM dw.fait_meteo
UNION ALL SELECT 'fait_transition', count(*) FROM dw.fait_transition
UNION ALL SELECT 'staging.vols_enrichis', count(*) FROM staging.vols_enrichis
UNION ALL SELECT 'staging.observations_meteo', count(*) FROM staging.observations_meteo;
SELECT c.conrelid::regclass AS table_dw, count(*) AS nb_fk,
       count(*) FILTER (WHERE NOT c.convalidated) AS fk_non_validees
FROM pg_constraint c JOIN pg_namespace n ON n.oid=c.connamespace
WHERE n.nspname='dw' AND c.contype='f' GROUP BY 1 ORDER BY 1;
-- Les FK validees, PK et UNIQUE constituent les garanties structurelles.
\echo === 2. Unicite et tracabilite ===
WITH checks AS (
 SELECT 'Vols: doublons identifiant source' AS controle, count(*)-count(DISTINCT flight_id_source) AS anomalies FROM dw.fait_vol
 UNION ALL SELECT 'Vols: doublons cle metier', count(*)-count(DISTINCT (id_date_vol,id_compagnie,numero_vol,id_aeroport_origine,id_aeroport_destination,heure_depart_prevue_source)) FROM dw.fait_vol
 UNION ALL SELECT 'Meteo: doublons station/instant', count(*)-count(DISTINCT (id_station,instant_utc)) FROM dw.fait_meteo
 UNION ALL SELECT 'Vols source sans fait', count(*) FROM staging.vols_enrichis s LEFT JOIN dw.fait_vol f ON f.flight_id_source=s.flight_id WHERE f.id_vol IS NULL
 UNION ALL SELECT 'Faits vol sans source', count(*) FROM dw.fait_vol f LEFT JOIN staging.vols_enrichis s ON f.flight_id_source=s.flight_id WHERE s.flight_id IS NULL
 UNION ALL SELECT 'Meteo source sans fait', count(*) FROM staging.observations_meteo s LEFT JOIN dw.dim_station d ON d.code_station=s.station_id LEFT JOIN dw.fait_meteo m ON m.id_station=d.id_station AND m.instant_utc=s.timestamp_utc WHERE m.id_observation IS NULL
 UNION ALL SELECT 'Faits meteo sans source', count(*) FROM dw.fait_meteo m JOIN dw.dim_station d USING(id_station) LEFT JOIN staging.observations_meteo s ON s.station_id=d.code_station AND s.timestamp_utc=m.instant_utc WHERE s.station_id IS NULL
) SELECT *, CASE WHEN anomalies=0 THEN 'OK' ELSE 'A VERIFIER' END AS statut FROM checks;
\echo === 3. Concordance des mesures avec le staging ===
SELECT count(*) AS lignes_comparees,
 count(*) FILTER (WHERE f.retard_depart_minutes IS DISTINCT FROM s."DepDelay") AS ecart_retard_depart,
 count(*) FILTER (WHERE f.retard_arrivee_minutes IS DISTINCT FROM s."ArrDelay") AS ecart_retard_arrivee,
 count(*) FILTER (WHERE f.distance_miles IS DISTINCT FROM s."Distance") AS ecart_distance,
 count(*) FILTER (WHERE f.duree_prevue_minutes IS DISTINCT FROM s."CRSElapsedTime" OR f.duree_reelle_minutes IS DISTINCT FROM s."ActualElapsedTime") AS ecart_durees,
 count(*) FILTER (WHERE f.annule IS DISTINCT FROM CASE WHEN s."Cancelled" IN (0,1) THEN s."Cancelled"=1 END OR f.deroute IS DISTINCT FROM CASE WHEN s."Diverted" IN (0,1) THEN s."Diverted"=1 END) AS ecart_statuts,
 count(*) FILTER (WHERE f.perturbe IS DISTINCT FROM CASE WHEN s.k2_known=1 THEN s.k2_disrupted=1 END) AS ecart_k2,
 count(*) FILTER (WHERE f.retard_arrivee_15 IS DISTINCT FROM CASE WHEN s."ArrDel15" IN (0,1) THEN s."ArrDel15"=1 END OR f.retard_depart_15 IS DISTINCT FROM CASE WHEN s."DepDel15" IN (0,1) THEN s."DepDel15"=1 END) AS ecart_retard_15,
 count(*) FILTER (WHERE d.date_complete IS DISTINCT FROM s."FlightDate"::date OR c.code_compagnie IS DISTINCT FROM s."Reporting_Airline" OR a.tail_number IS DISTINCT FROM COALESCE(NULLIF(BTRIM(s."Tail_Number"),''),'UNKNOWN') OR o.code_aeroport IS DISTINCT FROM s."Origin" OR dest.code_aeroport IS DISTINCT FROM s."Dest") AS ecart_dimensions
FROM dw.fait_vol f JOIN staging.vols_enrichis s ON s.flight_id=f.flight_id_source
JOIN dw.dim_date d ON d.id_date=f.id_date_vol JOIN dw.dim_compagnie c USING(id_compagnie)
JOIN dw.dim_avion a USING(id_avion) JOIN dw.dim_aeroport o ON o.id_aeroport=f.id_aeroport_origine
JOIN dw.dim_aeroport dest ON dest.id_aeroport=f.id_aeroport_destination;
SELECT count(*) AS lignes_comparees,
 count(*) FILTER (WHERE m.temperature_c IS DISTINCT FROM s.temperature_c OR m.visibilite_km IS DISTINCT FROM s.visibility_km OR m.vitesse_vent_kmh IS DISTINCT FROM s.wind_speed_kmh OR m.rafales_kmh IS DISTINCT FROM s.wind_gust_kmh) AS ecart_mesures,
 count(*) FILTER (WHERE c1.code_condition IS DISTINCT FROM s.weather_class_v1 OR c2.code_condition IS DISTINCT FROM s.weather_class_v2) AS ecart_classes
FROM dw.fait_meteo m JOIN dw.dim_station d USING(id_station)
JOIN staging.observations_meteo s ON s.station_id=d.code_station AND s.timestamp_utc=m.instant_utc
JOIN dw.dim_condition_meteo c1 ON c1.id_condition=m.id_condition_meteo_v1
JOIN dw.dim_condition_meteo c2 ON c2.id_condition=m.id_condition_meteo_v2;
\echo === 4. Coherence temporelle et metier (ecarts a examiner) ===
SELECT count(*) FILTER (WHERE id_heure_depart_prevu IS NULL) AS heure_prevue_absente,
 count(*) FILTER (WHERE distance_miles<0 OR duree_prevue_minutes<0 OR duree_reelle_minutes<0) AS valeurs_negatives_interdites,
 count(*) FILTER (WHERE retard_arrivee_minutes IS NOT NULL AND retard_arrivee_15 IS NOT NULL AND retard_arrivee_15 <> (retard_arrivee_minutes>=15)) AS ecart_arr15,
 count(*) FILTER (WHERE retard_depart_minutes IS NOT NULL AND retard_depart_15 IS NOT NULL AND retard_depart_15 <> (retard_depart_minutes>=15)) AS ecart_dep15,
 count(*) FILTER (WHERE (annule IS TRUE OR deroute IS TRUE OR retard_arrivee_15 IS TRUE) AND perturbe IS DISTINCT FROM TRUE) AS ecart_perturbation,
 count(*) FILTER (WHERE arrivee_prevue_utc<depart_prevu_utc) AS arrivee_prevue_avant_depart,
 count(*) FILTER (WHERE arrivee_reelle_utc<depart_reel_utc) AS arrivee_reelle_avant_depart
FROM dw.fait_vol;
SELECT count(*) FILTER (WHERE d.date_complete<>(m.instant_utc AT TIME ZONE 'UTC')::date OR h.id_heure<>extract(hour FROM m.instant_utc AT TIME ZONE 'UTC')::int*100+extract(minute FROM m.instant_utc AT TIME ZONE 'UTC')::int) AS ecart_date_heure_utc
FROM dw.fait_meteo m JOIN dw.dim_date d USING(id_date) JOIN dw.dim_heure h USING(id_heure);
\echo === 5. Qualite de la jointure meteo ===
SELECT count(*) FILTER (WHERE f.observation_meteo_utc IS NOT NULL AND m.id_observation IS NULL) AS observation_introuvable,
 count(*) FILTER (WHERE f.observation_meteo_utc IS NOT NULL AND (f.age_observation_minutes IS NULL OR f.age_observation_minutes NOT BETWEEN 0 AND 60)) AS age_hors_tolerance,
 count(*) FILTER (WHERE f.observation_meteo_utc IS NOT NULL AND (f.depart_prevu_utc IS NULL OR abs(extract(epoch FROM (f.depart_prevu_utc-f.observation_meteo_utc))/60.0-f.age_observation_minutes)>0.001)) AS ecart_age_calcule,
 count(*) FILTER (WHERE m.id_observation IS NOT NULL AND (f.id_condition_meteo_v1<>m.id_condition_meteo_v1 OR f.id_condition_meteo_v2<>m.id_condition_meteo_v2)) AS ecart_classes,
 count(*) FILTER (WHERE c1.version_classification<>'V1' OR c2.version_classification<>'V2') AS ecart_versions,
 count(*) FILTER (WHERE (o.code_aeroport IN ('ATL','JFK','ORD')) IS DISTINCT FROM (c2.code_condition<>'hors_perimetre')) AS ecart_perimetre,
 count(*) FILTER (WHERE f.observation_meteo_utc IS NOT NULL AND d.code_station IS DISTINCT FROM CASE o.code_aeroport WHEN 'ATL' THEN 'USW00013874' WHEN 'JFK' THEN 'USW00094789' WHEN 'ORD' THEN 'USW00094846' END) AS ecart_station
FROM dw.fait_vol f LEFT JOIN dw.fait_meteo m ON m.id_station=f.id_station AND m.instant_utc=f.observation_meteo_utc
JOIN dw.dim_condition_meteo c1 ON c1.id_condition=f.id_condition_meteo_v1 JOIN dw.dim_condition_meteo c2 ON c2.id_condition=f.id_condition_meteo_v2
JOIN dw.dim_aeroport o ON o.id_aeroport=f.id_aeroport_origine LEFT JOIN dw.dim_station d ON d.id_station=f.id_station;
\echo === 6. Valeurs manquantes et couverture (indicateurs, pas des erreurs) ===
SELECT count(*) AS total_vols, count(*) FILTER (WHERE a.tail_number='UNKNOWN') AS avion_inconnu,
 count(*) FILTER (WHERE depart_prevu_utc IS NULL) AS dep_prevu_utc_absent,
 count(*) FILTER (WHERE arrivee_prevue_utc IS NULL) AS arr_prevue_utc_absente,
 count(*) FILTER (WHERE depart_reel_utc IS NULL) AS dep_reel_utc_absent,
 count(*) FILTER (WHERE arrivee_reelle_utc IS NULL) AS arr_reelle_utc_absente,
 count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_minutes IS NULL) AS retard_arr_absent_vol_regulier,
 count(*) FILTER (WHERE observation_meteo_utc IS NOT NULL) AS vols_couverts_meteo
FROM dw.fait_vol f JOIN dw.dim_avion a USING(id_avion);
SELECT count(*) AS total_obs, count(*)-count(temperature_c) AS temperature_absente, count(*)-count(visibilite_km) AS visibilite_absente,
 count(*)-count(vitesse_vent_kmh) AS vent_absent, count(*)-count(rafales_kmh) AS rafales_absentes, count(*)-count(precipitations_mm) AS precipitations_absentes FROM dw.fait_meteo;
\echo === 7. KPI de reference ===
WITH k AS (SELECT 'K1' AS kpi, count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS FALSE) AS num, count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS NOT NULL) AS den, 398960 AS ref_num,525370 AS ref_den FROM dw.fait_vol
UNION ALL SELECT 'K2',count(*) FILTER (WHERE perturbe IS TRUE),count(perturbe),148311,547271 FROM dw.fait_vol)
SELECT kpi,num,den,round(100.0*num/nullif(den,0),4) AS taux_pct, CASE WHEN num=ref_num AND den=ref_den THEN 'OK' ELSE 'A VERIFIER' END AS statut FROM k;
\echo === 8. Transitions (controle conditionnel) ===
SELECT count(*) AS nb_transitions, CASE WHEN count(*)=0 THEN 'EN ATTENTE DES ROTATIONS' ELSE 'CONTROLES PRELIMINAIRES' END AS statut FROM dw.fait_transition;
SELECT count(*) FILTER (WHERE p.id_avion<>s.id_avion OR t.id_avion<>p.id_avion OR a.tail_number='UNKNOWN') AS avion_incoherent,
 count(*) FILTER (WHERE p.id_aeroport_destination<>s.id_aeroport_origine OR t.id_aeroport_escale<>s.id_aeroport_origine) AS rupture_geographique,
 count(*) FILTER (WHERE p.annule IS TRUE OR s.annule IS TRUE OR p.deroute IS TRUE OR s.deroute IS TRUE) AS vols_annules_ou_deroutes,
 count(*) FILTER (WHERE p.arrivee_reelle_utc IS NULL OR s.depart_reel_utc IS NULL) AS utc_reel_incomplet,
 count(*) FILTER (WHERE t.retard_arrivee_precedent_minutes IS DISTINCT FROM p.retard_arrivee_minutes OR t.retard_depart_suivant_minutes IS DISTINCT FROM s.retard_depart_minutes) AS ecart_retards
FROM dw.fait_transition t JOIN dw.fait_vol p ON p.id_vol=t.id_vol_precedent JOIN dw.fait_vol s ON s.id_vol=t.id_vol_suivant JOIN dw.dim_avion a ON a.id_avion=t.id_avion;
-- La convention de persistance et les fenetres de rotation restent a valider avec l'equipe.
COMMIT;
\echo === FIN AUDIT : aucune donnee modifiee ===
