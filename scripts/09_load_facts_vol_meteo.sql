\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';

-- Initial load only: never overwrite existing facts.
LOCK TABLE dw.fait_vol, dw.fait_meteo IN SHARE ROW EXCLUSIVE MODE;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM dw.fait_vol) OR EXISTS (SELECT 1 FROM dw.fait_meteo) THEN
        RAISE EXCEPTION 'Facts already populated. Initial load cancelled; no data overwritten.';
    END IF;
    IF (SELECT count(*) FROM staging.vols_enrichis) <> 547271 OR
       (SELECT count(*) FROM staging.observations_meteo) <> 3914 THEN
        RAISE EXCEPTION 'Unexpected staging row counts';
    END IF;
END $$;

-- Preserve the stable source identifier for the future rotation notebook.
ALTER TABLE dw.fait_vol ADD COLUMN flight_id_source TEXT NOT NULL UNIQUE;

-- Normalize local HHMM values (2400 = midnight next day).
CREATE TEMP TABLE _ar_load_context (dummy integer) ON COMMIT DROP;
CREATE OR REPLACE FUNCTION pg_temp.hhmm_key(n double precision) RETURNS integer
LANGUAGE SQL IMMUTABLE STRICT AS $$
    SELECT CASE WHEN n = 2400 THEN 0
                WHEN n BETWEEN 0 AND 2359 AND n = trunc(n)
                     AND n::integer % 100 < 60 THEN n::integer
                ELSE NULL END;
$$;

INSERT INTO dw.fait_vol (
    flight_id_source, id_date_vol, id_compagnie, id_avion,
    id_aeroport_origine, id_aeroport_destination, numero_vol,
    heure_depart_prevue_source,
    id_date_depart_prevu, id_heure_depart_prevu, id_heure_arrivee_prevue,
    id_heure_depart_reel, id_heure_arrivee_reelle,
    depart_prevu_utc,
    id_condition_meteo_v1, id_condition_meteo_v2,
    id_station, observation_meteo_utc, age_observation_minutes,
    retard_depart_minutes, retard_arrivee_minutes, distance_miles,
    duree_prevue_minutes, duree_reelle_minutes, annule, deroute,
    retard_depart_15, retard_arrivee_15, perturbe,
    retard_transporteur_minutes, retard_meteo_minutes, retard_nas_minutes,
    retard_securite_minutes, retard_avion_precedent_minutes
)
SELECT v.flight_id, dv.id_date, c.id_compagnie, a.id_avion,
       o.id_aeroport, d.id_aeroport,
       v."Flight_Number_Reporting_Airline"::text, v."CRSDepTime"::smallint,
       dd.id_date, hp.id_heure, ha.id_heure, hd.id_heure, hr.id_heure,
       v.scheduled_dep_utc,
       m1.id_condition, m2.id_condition,
       s.id_station, v.timestamp_utc, v.weather_age_min,
       v."DepDelay", v."ArrDelay", v."Distance",
       v."CRSElapsedTime", v."ActualElapsedTime",
       CASE WHEN v."Cancelled" IN (0,1) THEN v."Cancelled" = 1 END,
       CASE WHEN v."Diverted" IN (0,1) THEN v."Diverted" = 1 END,
       CASE WHEN v."DepDel15" IN (0,1) THEN v."DepDel15" = 1 END,
       CASE WHEN v."ArrDel15" IN (0,1) THEN v."ArrDel15" = 1 END,
       CASE WHEN v.k2_known = 1 THEN v.k2_disrupted = 1 END,
       v."CarrierDelay", v."WeatherDelay", v."NASDelay", v."SecurityDelay", v."LateAircraftDelay"
FROM staging.vols_enrichis v
JOIN dw.dim_date dv ON dv.date_complete = v."FlightDate"::date
JOIN dw.dim_compagnie c ON c.code_compagnie = v."Reporting_Airline"
JOIN dw.dim_avion a ON a.tail_number = COALESCE(NULLIF(BTRIM(v."Tail_Number"), ''), 'UNKNOWN')
JOIN dw.dim_aeroport o ON o.code_aeroport = v."Origin"
JOIN dw.dim_aeroport d ON d.code_aeroport = v."Dest"
JOIN dw.dim_condition_meteo m1 ON m1.code_condition = v.weather_class_v1 AND m1.version_classification = 'V1'
JOIN dw.dim_condition_meteo m2 ON m2.code_condition = v.weather_class_v2 AND m2.version_classification = 'V2'
LEFT JOIN dw.dim_station s ON s.code_station = v.station_id
LEFT JOIN dw.dim_heure hp ON hp.id_heure = pg_temp.hhmm_key(v."CRSDepTime"::double precision)
LEFT JOIN dw.dim_date dd ON hp.id_heure IS NOT NULL
    AND dd.date_complete = v."FlightDate"::date + CASE WHEN v."CRSDepTime" = 2400 THEN 1 ELSE 0 END
LEFT JOIN dw.dim_heure ha ON ha.id_heure = pg_temp.hhmm_key(v."CRSArrTime"::double precision)
LEFT JOIN dw.dim_heure hd ON hd.id_heure = pg_temp.hhmm_key(v."DepTime"::double precision)
LEFT JOIN dw.dim_heure hr ON hr.id_heure = pg_temp.hhmm_key(v."ArrTime"::double precision);

-- UTC dates and minutes for weather; keep exact observation timestamp.
-- Precipitation is deliberately NULL (not standardized in notebook 02).
INSERT INTO dw.fait_meteo (
    id_station, id_date, id_heure, instant_utc,
    id_condition_meteo_v1, id_condition_meteo_v2,
    temperature_c, visibilite_km, vitesse_vent_kmh, rafales_kmh, precipitations_mm
)
SELECT s.id_station, d.id_date, h.id_heure, w.timestamp_utc,
       m1.id_condition, m2.id_condition,
       w.temperature_c, w.visibility_km, w.wind_speed_kmh, w.wind_gust_kmh, NULL
FROM staging.observations_meteo w
JOIN dw.dim_station s ON s.code_station = w.station_id
JOIN dw.dim_date d ON d.date_complete = (w.timestamp_utc AT TIME ZONE 'UTC')::date
JOIN dw.dim_heure h ON h.id_heure = EXTRACT(HOUR FROM (w.timestamp_utc AT TIME ZONE 'UTC'))::int * 100
                                    + EXTRACT(MINUTE FROM (w.timestamp_utc AT TIME ZONE 'UTC'))::int
JOIN dw.dim_condition_meteo m1 ON m1.code_condition = w.weather_class_v1 AND m1.version_classification = 'V1'
JOIN dw.dim_condition_meteo m2 ON m2.code_condition = w.weather_class_v2 AND m2.version_classification = 'V2';

-- Abort and roll back if a join lost a row or a KPI changed.
DO $$
BEGIN
    IF (SELECT count(*) FROM dw.fait_vol) <> 547271 OR
       (SELECT count(*) FROM dw.fait_meteo) <> 3914 THEN
        RAISE EXCEPTION 'Fact counts differ from staging';
    END IF;
    IF EXISTS (SELECT 1 FROM dw.fait_vol f JOIN staging.vols_enrichis v ON v.flight_id = f.flight_id_source
       WHERE (f.perturbe IS DISTINCT FROM CASE WHEN v.k2_known = 1 THEN v.k2_disrupted = 1 END)
          OR (f.id_station IS NULL AND v.station_id IS NOT NULL)
          OR (f.id_heure_depart_prevu IS NULL AND pg_temp.hhmm_key(v."CRSDepTime"::double precision) IS NOT NULL)
          OR (f.id_date_depart_prevu IS NULL AND f.id_heure_depart_prevu IS NOT NULL)) THEN
        RAISE EXCEPTION 'Flight mapping check failed';
    END IF;
    IF EXISTS (SELECT 1 FROM dw.fait_vol f
        LEFT JOIN dw.fait_meteo m ON m.id_station = f.id_station AND m.instant_utc = f.observation_meteo_utc
        WHERE f.observation_meteo_utc IS NOT NULL AND
          (m.id_observation IS NULL OR m.id_condition_meteo_v1 <> f.id_condition_meteo_v1
           OR m.id_condition_meteo_v2 <> f.id_condition_meteo_v2
           OR f.age_observation_minutes IS NULL OR f.age_observation_minutes NOT BETWEEN 0 AND 60)) THEN
        RAISE EXCEPTION 'Weather match check failed';
    END IF;
    IF (SELECT count(*) FROM dw.fait_vol WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS NOT NULL)
         <> (SELECT sum(k1_eligible) FROM staging.vols_enrichis)
       OR (SELECT count(*) FROM dw.fait_vol WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS FALSE)
         <> (SELECT sum(k1_punctual) FROM staging.vols_enrichis)
       OR (SELECT count(perturbe) FROM dw.fait_vol) <> (SELECT sum(k2_known) FROM staging.vols_enrichis)
       OR (SELECT count(*) FROM dw.fait_vol WHERE perturbe IS TRUE) <> (SELECT sum(k2_disrupted) FROM staging.vols_enrichis) THEN
        RAISE EXCEPTION 'K1 or K2 differs from staging';
    END IF;
END $$;

COMMIT;

SELECT 'fait_vol' AS table_fait, count(*) AS nb_lignes FROM dw.fait_vol
UNION ALL SELECT 'fait_meteo', count(*) FROM dw.fait_meteo
UNION ALL SELECT 'fait_transition', count(*) FROM dw.fait_transition;

SELECT 'K1' AS kpi,
       count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS FALSE) AS numerateur,
       count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS NOT NULL) AS denominateur,
       round(100.0 * count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS FALSE)
           / NULLIF(count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS NOT NULL),0), 4) AS taux_pct
FROM dw.fait_vol
UNION ALL
SELECT 'K2', count(*) FILTER (WHERE perturbe IS TRUE), count(perturbe),
       round(100.0 * count(*) FILTER (WHERE perturbe IS TRUE) / NULLIF(count(perturbe),0), 4)
FROM dw.fait_vol;

SELECT count(depart_prevu_utc) AS nb_depart_prevu_utc,
       count(observation_meteo_utc) AS nb_vols_avec_observation,
       count(*) FILTER (WHERE id_heure_depart_prevu IS NULL) AS nb_horaires_depart_invalides
FROM dw.fait_vol;

SELECT c.version_classification, c.code_condition, count(*) AS nb_vols
FROM dw.fait_vol f
CROSS JOIN LATERAL (VALUES (f.id_condition_meteo_v1), (f.id_condition_meteo_v2)) AS x(id_condition)
JOIN dw.dim_condition_meteo c ON c.id_condition = x.id_condition
GROUP BY c.version_classification, c.code_condition ORDER BY 1,2;
