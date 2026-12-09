\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE tmp_station_mapping (
    airport VARCHAR(10) PRIMARY KEY,
    station_id VARCHAR(30) NOT NULL UNIQUE,
    timezone VARCHAR(100) NOT NULL,
    station_name_reference VARCHAR(200) NOT NULL
) ON COMMIT DROP;
\copy tmp_station_mapping (airport, station_id, timezone, station_name_reference) FROM 'C:/Users/user/AeroResilience_BI-main/data/reference/k3_v2/noaa_airport_station_mapping.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
DO $$
BEGIN
    IF (SELECT count(*) FROM tmp_station_mapping) <> 3 OR
       EXISTS (SELECT 1 FROM tmp_station_mapping WHERE airport NOT IN ('JFK','ORD','ATL')) THEN
        RAISE EXCEPTION 'Unexpected pilot station mapping';
    END IF;
END $$;
INSERT INTO dw.dim_station (code_station, nom_station)
SELECT station_id, station_name_reference FROM tmp_station_mapping
ORDER BY station_id
ON CONFLICT (code_station) DO UPDATE SET nom_station = EXCLUDED.nom_station;
INSERT INTO dw.dim_aeroport (code_aeroport, fuseau_horaire)
SELECT airport, timezone FROM tmp_station_mapping
ORDER BY airport
ON CONFLICT (code_aeroport) DO UPDATE SET fuseau_horaire = EXCLUDED.fuseau_horaire;
COMMIT;
SELECT id_station, code_station, nom_station FROM dw.dim_station ORDER BY code_station;
SELECT code_aeroport, fuseau_horaire FROM dw.dim_aeroport WHERE code_aeroport IN ('JFK','ORD','ATL') ORDER BY code_aeroport;
SELECT 'dim_date' AS dimension, count(*) AS nb_lignes FROM dw.dim_date
UNION ALL SELECT 'dim_heure', count(*) FROM dw.dim_heure
UNION ALL SELECT 'dim_condition_meteo', count(*) FROM dw.dim_condition_meteo
UNION ALL SELECT 'dim_station', count(*) FROM dw.dim_station
UNION ALL SELECT 'dim_aeroport', count(*) FROM dw.dim_aeroport
UNION ALL SELECT 'dim_compagnie', count(*) FROM dw.dim_compagnie
UNION ALL SELECT 'dim_avion', count(*) FROM dw.dim_avion;
