\set ON_ERROR_STOP on
\pset pager off
\timing on
-- AeroResilience: diagnostic avant/apres de trois index candidats.
-- Executer sur la base principale en dehors de tout chargement concurrent.
-- Aucune ligne metier n'est modifiee. Les index et statistiques sont modifies.
-- Les mesures avant/apres sont exploratoires (cache non controle).
-- Si les index existent deja, la premiere mesure n'est plus sans ces index.
\echo === 1. Statistiques et index existants ===
ANALYZE dw.fait_vol;
ANALYZE dw.dim_aeroport;
ANALYZE dw.dim_compagnie;
ANALYZE dw.dim_condition_meteo;
SELECT indexname, indexdef FROM pg_indexes
WHERE schemaname = 'dw' AND tablename = 'fait_vol' ORDER BY indexname;
SELECT count(*) AS index_candidats_deja_presents FROM pg_indexes
WHERE schemaname = 'dw' AND tablename = 'fait_vol' AND indexname IN
('idx_ar_vol_orig_date','idx_ar_vol_comp_date','idx_ar_vol_meteo_v2_date');
\echo === 2. Plans AVANT ===
\echo --- AVANT: Q1 - JFK sur 7 jours ---
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT id_date_vol, count(*) AS nb_vols,
       count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE
                         AND retard_arrivee_15 IS FALSE) AS k1_num,
       count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE
                         AND retard_arrivee_15 IS NOT NULL) AS k1_den,
       count(*) FILTER (WHERE perturbe IS TRUE) AS k2_num,
       count(perturbe) AS k2_den
FROM dw.fait_vol
WHERE id_aeroport_origine = (SELECT id_aeroport FROM dw.dim_aeroport WHERE code_aeroport = 'JFK')
  AND id_date_vol BETWEEN 20240108 AND 20240114
GROUP BY id_date_vol ORDER BY id_date_vol;
\echo --- AVANT: Q2 - DL sur 7 jours ---
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT id_date_vol, count(*) AS nb_vols,
       avg(retard_arrivee_minutes) AS retard_moyen,
       count(*) FILTER (WHERE perturbe IS TRUE) AS k2_num,
       count(perturbe) AS k2_den
FROM dw.fait_vol
WHERE id_compagnie = (SELECT id_compagnie FROM dw.dim_compagnie WHERE code_compagnie = 'DL')
  AND id_date_vol BETWEEN 20240108 AND 20240114
GROUP BY id_date_vol ORDER BY id_date_vol;
\echo --- AVANT: Q3 - Meteo V2 defavorable sur 7 jours ---
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT id_date_vol, count(*) AS nb_vols,
       count(*) FILTER (WHERE perturbe IS TRUE) AS k2_num,
       count(perturbe) AS k2_den
FROM dw.fait_vol
WHERE observation_meteo_utc IS NOT NULL
  AND id_condition_meteo_v2 = (SELECT id_condition FROM dw.dim_condition_meteo
      WHERE version_classification = 'V2' AND code_condition = 'defavorable')
  AND id_date_vol BETWEEN 20240108 AND 20240114
GROUP BY id_date_vol ORDER BY id_date_vol;

\echo === 3. Creation des index candidats ===
BEGIN;
SET LOCAL lock_timeout = '10s';
CREATE INDEX IF NOT EXISTS idx_ar_vol_orig_date
    ON dw.fait_vol (id_aeroport_origine, id_date_vol);
CREATE INDEX IF NOT EXISTS idx_ar_vol_comp_date
    ON dw.fait_vol (id_compagnie, id_date_vol);
CREATE INDEX IF NOT EXISTS idx_ar_vol_meteo_v2_date
    ON dw.fait_vol (id_condition_meteo_v2, id_date_vol)
    WHERE observation_meteo_utc IS NOT NULL;
COMMIT;
ANALYZE dw.fait_vol;
\echo === 4. Plans APRES ===
\echo --- APRES: Q1 - JFK sur 7 jours ---
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT id_date_vol, count(*) AS nb_vols,
       count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE
                         AND retard_arrivee_15 IS FALSE) AS k1_num,
       count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE
                         AND retard_arrivee_15 IS NOT NULL) AS k1_den,
       count(*) FILTER (WHERE perturbe IS TRUE) AS k2_num,
       count(perturbe) AS k2_den
FROM dw.fait_vol
WHERE id_aeroport_origine = (SELECT id_aeroport FROM dw.dim_aeroport WHERE code_aeroport = 'JFK')
  AND id_date_vol BETWEEN 20240108 AND 20240114
GROUP BY id_date_vol ORDER BY id_date_vol;
\echo --- APRES: Q2 - DL sur 7 jours ---
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT id_date_vol, count(*) AS nb_vols,
       avg(retard_arrivee_minutes) AS retard_moyen,
       count(*) FILTER (WHERE perturbe IS TRUE) AS k2_num,
       count(perturbe) AS k2_den
FROM dw.fait_vol
WHERE id_compagnie = (SELECT id_compagnie FROM dw.dim_compagnie WHERE code_compagnie = 'DL')
  AND id_date_vol BETWEEN 20240108 AND 20240114
GROUP BY id_date_vol ORDER BY id_date_vol;
\echo --- APRES: Q3 - Meteo V2 defavorable sur 7 jours ---
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT id_date_vol, count(*) AS nb_vols,
       count(*) FILTER (WHERE perturbe IS TRUE) AS k2_num,
       count(perturbe) AS k2_den
FROM dw.fait_vol
WHERE observation_meteo_utc IS NOT NULL
  AND id_condition_meteo_v2 = (SELECT id_condition FROM dw.dim_condition_meteo
      WHERE version_classification = 'V2' AND code_condition = 'defavorable')
  AND id_date_vol BETWEEN 20240108 AND 20240114
GROUP BY id_date_vol ORDER BY id_date_vol;

\echo === 5. Taille des index candidats ===
SELECT indexrelname AS index_name, pg_size_pretty(pg_relation_size(indexrelid)) AS taille
FROM pg_stat_user_indexes
WHERE schemaname = 'dw' AND relname = 'fait_vol'
  AND indexrelname IN ('idx_ar_vol_orig_date','idx_ar_vol_comp_date','idx_ar_vol_meteo_v2_date')
ORDER BY indexrelname;
\echo === 6. Controle des volumes ===
SELECT 'fait_vol' AS table_fait, count(*) AS nb_lignes FROM dw.fait_vol
UNION ALL SELECT 'fait_meteo', count(*) FROM dw.fait_meteo
UNION ALL SELECT 'fait_transition', count(*) FROM dw.fait_transition;
\timing off
\echo === FIN : analyser les plans et les temps avant de conclure ===
