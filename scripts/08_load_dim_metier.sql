\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';

-- Preserve all airport roles and check consistency before choosing attributes.
CREATE TEMP TABLE tmp_airports ON COMMIT DROP AS
SELECT "Origin" AS code, NULLIF(BTRIM("OriginCityName"), '') AS city,
       NULLIF(BTRIM("OriginState"), '') AS state
FROM staging.vols_enrichis
UNION
SELECT "Dest", NULLIF(BTRIM("DestCityName"), ''), NULLIF(BTRIM("DestState"), '')
FROM staging.vols_enrichis;

DO $$
BEGIN
    IF (SELECT count(*) FROM staging.vols_enrichis) <> 547271 OR
       (SELECT count(*) FROM staging.observations_meteo) <> 3914 THEN
        RAISE EXCEPTION 'Unexpected staging volumes';
    END IF;
    IF EXISTS (SELECT 1 FROM tmp_airports WHERE code IS NULL OR BTRIM(code) = '') OR
       EXISTS (SELECT 1 FROM tmp_airports GROUP BY code
               HAVING count(DISTINCT city) > 1 OR count(DISTINCT state) > 1) THEN
        RAISE EXCEPTION 'Airport code or metadata conflict';
    END IF;
    IF (SELECT count(DISTINCT code) FROM tmp_airports) <> 334 OR
       (SELECT count(DISTINCT "Reporting_Airline") FROM staging.vols_enrichis) <> 15 OR
       (SELECT count(DISTINCT NULLIF(BTRIM("Tail_Number"), '')) FROM staging.vols_enrichis) <> 5604 OR
       (SELECT count(*) FROM staging.vols_enrichis WHERE NULLIF(BTRIM("Tail_Number"), '') IS NULL) <> 5293 THEN
        RAISE EXCEPTION 'Unexpected BTS dimension counts';
    END IF;
    IF EXISTS (SELECT 1 FROM staging.vols_enrichis WHERE NULLIF(BTRIM("Reporting_Airline"), '') IS NULL OR BTRIM("Tail_Number") = 'UNKNOWN') THEN
        RAISE EXCEPTION 'Invalid carrier or collision with technical aircraft code';
    END IF;
END $$;

INSERT INTO dw.dim_aeroport (code_aeroport, ville, etat)
SELECT code, regexp_replace(MAX(city), ', [A-Z]{2}$', ''), MAX(state)
FROM tmp_airports GROUP BY code ORDER BY code
ON CONFLICT (code_aeroport) DO UPDATE
SET ville = COALESCE(EXCLUDED.ville, dim_aeroport.ville),
    etat = COALESCE(EXCLUDED.etat, dim_aeroport.etat);

INSERT INTO dw.dim_compagnie (code_compagnie)
SELECT DISTINCT "Reporting_Airline" FROM staging.vols_enrichis
ORDER BY "Reporting_Airline"
ON CONFLICT (code_compagnie) DO NOTHING;

INSERT INTO dw.dim_avion (tail_number)
SELECT DISTINCT COALESCE(NULLIF(BTRIM("Tail_Number"), ''), 'UNKNOWN')
FROM staging.vols_enrichis ORDER BY 1
ON CONFLICT (tail_number) DO NOTHING;

-- Station metadata verified in the original 2024 NOAA PSV files in the project archive.
UPDATE dw.dim_station AS d
SET latitude = s.lat, longitude = s.lon, altitude = s.elev
FROM (VALUES
    ('USW00013874', 33.6297, -84.4422, 308.2),
    ('USW00094789', 40.6392, -73.7639, 2.7),
    ('USW00094846', 41.9603, -87.9317, 204.8)
) AS s(code, lat, lon, elev)
WHERE d.code_station = s.code;

DO $$
BEGIN
    IF (SELECT count(*) FROM dw.dim_date) <> 370 OR
       (SELECT count(*) FROM dw.dim_heure) <> 1440 OR
       (SELECT count(*) FROM dw.dim_condition_meteo) <> 8 OR
       (SELECT count(*) FROM dw.dim_station) <> 3 OR
       (SELECT count(*) FROM dw.dim_aeroport) <> 334 OR
       (SELECT count(*) FROM dw.dim_compagnie) <> 15 OR
       (SELECT count(*) FROM dw.dim_avion) <> 5605 THEN
        RAISE EXCEPTION 'Unexpected final dimension counts';
    END IF;
    IF EXISTS (SELECT 1 FROM staging.vols_enrichis v
        LEFT JOIN dw.dim_aeroport o ON o.code_aeroport = v."Origin"
        LEFT JOIN dw.dim_aeroport d ON d.code_aeroport = v."Dest"
        LEFT JOIN dw.dim_compagnie c ON c.code_compagnie = v."Reporting_Airline"
        LEFT JOIN dw.dim_avion a ON a.tail_number = COALESCE(NULLIF(BTRIM(v."Tail_Number"), ''), 'UNKNOWN')
        WHERE o.id_aeroport IS NULL OR d.id_aeroport IS NULL OR c.id_compagnie IS NULL OR a.id_avion IS NULL) THEN
        RAISE EXCEPTION 'Missing dimension mapping for a flight';
    END IF;
    IF EXISTS (SELECT 1 FROM staging.observations_meteo m
        LEFT JOIN dw.dim_station s ON s.code_station = m.station_id
        WHERE s.id_station IS NULL) THEN
        RAISE EXCEPTION 'Missing weather station mapping';
    END IF;
END $$;
COMMIT;

SELECT 'dim_date' AS dimension, count(*) AS nb_lignes FROM dw.dim_date
UNION ALL SELECT 'dim_heure', count(*) FROM dw.dim_heure
UNION ALL SELECT 'dim_condition_meteo', count(*) FROM dw.dim_condition_meteo
UNION ALL SELECT 'dim_station', count(*) FROM dw.dim_station
UNION ALL SELECT 'dim_aeroport', count(*) FROM dw.dim_aeroport
UNION ALL SELECT 'dim_compagnie', count(*) FROM dw.dim_compagnie
UNION ALL SELECT 'dim_avion', count(*) FROM dw.dim_avion;

SELECT id_avion, tail_number FROM dw.dim_avion WHERE tail_number = 'UNKNOWN';
SELECT code_station, latitude, longitude, altitude FROM dw.dim_station ORDER BY code_station;
