\set ON_ERROR_STOP on
BEGIN READ ONLY;
SELECT 'dim_date' AS table_dw, count(*) AS nb_lignes FROM dw.dim_date
UNION ALL SELECT 'dim_heure', count(*) FROM dw.dim_heure
UNION ALL SELECT 'dim_aeroport', count(*) FROM dw.dim_aeroport
UNION ALL SELECT 'dim_compagnie', count(*) FROM dw.dim_compagnie
UNION ALL SELECT 'dim_avion', count(*) FROM dw.dim_avion
UNION ALL SELECT 'dim_station', count(*) FROM dw.dim_station
UNION ALL SELECT 'dim_condition_meteo', count(*) FROM dw.dim_condition_meteo
UNION ALL SELECT 'fait_vol', count(*) FROM dw.fait_vol
UNION ALL SELECT 'fait_meteo', count(*) FROM dw.fait_meteo
UNION ALL SELECT 'fait_transition', count(*) FROM dw.fait_transition
UNION ALL SELECT 'staging.vols_enrichis', count(*) FROM staging.vols_enrichis
UNION ALL SELECT 'staging.observations_meteo', count(*) FROM staging.observations_meteo;
WITH k AS (
 SELECT count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS FALSE) AS n1,
 count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS NOT NULL) AS d1,
 count(*) FILTER (WHERE perturbe IS TRUE) AS n2, count(perturbe) AS d2 FROM dw.fait_vol
)
SELECT 'K1' AS kpi,n1 AS numerateur,d1 AS denominateur,round(100.0*n1/NULLIF(d1,0),4) AS taux_pct FROM k
UNION ALL SELECT 'K2',n2,d2,round(100.0*n2/NULLIF(d2,0),4) FROM k;
SELECT count(depart_prevu_utc) AS nb_depart_prevu_utc,
 count(observation_meteo_utc) AS nb_vols_avec_observation,
 count(*) FILTER (WHERE id_heure_depart_prevu IS NULL) AS nb_heures_depart_invalides
FROM dw.fait_vol;
SELECT count(*) AS nb_vols_sans_avion FROM dw.fait_vol f JOIN dw.dim_avion a USING (id_avion) WHERE a.tail_number='UNKNOWN';
SELECT c.version_classification,c.code_condition,count(*) AS nb_vols
FROM dw.fait_vol f CROSS JOIN LATERAL (VALUES (f.id_condition_meteo_v1),(f.id_condition_meteo_v2)) x(id_condition)
JOIN dw.dim_condition_meteo c USING (id_condition) GROUP BY 1,2 ORDER BY 1,2;
COMMIT;
