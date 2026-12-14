\set ON_ERROR_STOP on
\pset pager off
\timing on
-- AeroResilience BI / PostgreSQL 17. K3 conforme au notebook 03.
-- Reexecution: rafraichit les agregats de cette version, sans modifier dw.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL TIME ZONE 'UTC';
SET LOCAL lock_timeout = '10s';
CREATE SCHEMA IF NOT EXISTS datamart;

\echo === 1. Vols pilotes, une ligne par vol ===
CREATE OR REPLACE VIEW datamart.meteo AS
SELECT f.id_vol, f.flight_id_source, f.id_date_vol, d.date_complete AS date_vol,
       d.annee, d.mois, d.jour, d.jour_semaine,
       f.id_compagnie, c.code_compagnie, f.id_aeroport_origine,
       a.code_aeroport AS code_origine, f.id_aeroport_destination,
       dest.code_aeroport AS code_destination,
       f.id_heure_depart_prevu, h.heure_complete AS heure_depart_prevue_locale,
       (h.heure::integer / 4)*4 AS debut_tranche_4h,
       f.depart_prevu_utc, f.id_station, s.code_station, f.observation_meteo_utc,
       m.id_observation, f.age_observation_minutes,
       c1.code_condition AS classe_v1, c2.code_condition AS classe_v2,
       m.temperature_c, m.visibilite_km, m.vitesse_vent_kmh, m.rafales_kmh,
       m.precipitations_mm, f.annule, f.deroute, f.perturbe,
       f.retard_depart_minutes, f.retard_arrivee_minutes,
       f.nb_vol,
       CASE WHEN f.annule IS FALSE AND f.deroute IS FALSE AND f.retard_arrivee_15 IS FALSE THEN 1 ELSE 0 END AS k1_num,
       CASE WHEN f.annule IS FALSE AND f.deroute IS FALSE AND f.retard_arrivee_15 IS NOT NULL THEN 1 ELSE 0 END AS k1_den,
       CASE WHEN f.perturbe IS TRUE THEN 1 ELSE 0 END AS k2_num,
       CASE WHEN f.perturbe IS NOT NULL THEN 1 ELSE 0 END AS k2_den
FROM dw.fait_vol f
JOIN dw.dim_date d ON d.id_date=f.id_date_vol
JOIN dw.dim_compagnie c ON c.id_compagnie=f.id_compagnie
JOIN dw.dim_aeroport a ON a.id_aeroport=f.id_aeroport_origine
JOIN dw.dim_aeroport dest ON dest.id_aeroport=f.id_aeroport_destination
JOIN dw.dim_condition_meteo c1 ON c1.id_condition=f.id_condition_meteo_v1
JOIN dw.dim_condition_meteo c2 ON c2.id_condition=f.id_condition_meteo_v2
LEFT JOIN dw.dim_heure h ON h.id_heure=f.id_heure_depart_prevu
LEFT JOIN dw.dim_station s ON s.id_station=f.id_station
LEFT JOIN dw.fait_meteo m ON m.id_station=f.id_station AND m.instant_utc=f.observation_meteo_utc
WHERE a.code_aeroport IN ('JFK','ORD','ATL');

-- Observation-level dataset: do not count the same observation once per flight.
CREATE OR REPLACE VIEW datamart.meteo_observations AS
SELECT m.id_observation, s.code_station, s.nom_station, s.latitude, s.longitude,
       m.instant_utc, d.date_complete AS date_utc, h.heure_complete AS heure_utc,
       c1.code_condition AS classe_v1, c2.code_condition AS classe_v2,
       m.temperature_c, m.visibilite_km, m.vitesse_vent_kmh, m.rafales_kmh,
       m.precipitations_mm, m.nb_observation
FROM dw.fait_meteo m JOIN dw.dim_station s USING(id_station)
JOIN dw.dim_date d USING(id_date) JOIN dw.dim_heure h USING(id_heure)
JOIN dw.dim_condition_meteo c1 ON c1.id_condition=m.id_condition_meteo_v1
JOIN dw.dim_condition_meteo c2 ON c2.id_condition=m.id_condition_meteo_v2;

-- Long format: two records per pilot flight; never sum across versions.
CREATE OR REPLACE VIEW datamart.meteo_classes AS
SELECT m.*, v.version_classification, v.classe_meteo,
       (m.classe_v1 IN ('defavorable','reference') AND m.classe_v2 IN ('defavorable','reference')) AS classee_deux_versions
FROM datamart.meteo m CROSS JOIN LATERAL
 (VALUES ('V1'::text,m.classe_v1),('V2'::text,m.classe_v2)) v(version_classification,classe_meteo);

\echo === 2. Agregat quotidien: version x jour x origine x compagnie x classe ===
CREATE MATERIALIZED VIEW IF NOT EXISTS datamart.meteo_jour AS
SELECT version_classification,id_date_vol,date_vol,code_origine,code_compagnie,classe_meteo,
       sum(nb_vol) AS nb_vols, sum(k1_num) AS k1_num,sum(k1_den) AS k1_den,
       sum(k2_num) AS k2_num,sum(k2_den) AS k2_den,
       count(id_observation) AS nb_vols_avec_observation,
       sum(retard_arrivee_minutes::numeric) AS somme_retard_arrivee_minutes,
       count(retard_arrivee_minutes) AS nb_retards_arrivee_connus
FROM datamart.meteo_classes GROUP BY 1,2,3,4,5,6 WITH NO DATA;
REFRESH MATERIALIZED VIEW datamart.meteo_jour;
CREATE UNIQUE INDEX IF NOT EXISTS idx_ar_dm_meteo_jour ON datamart.meteo_jour
(version_classification,id_date_vol,code_origine,code_compagnie,classe_meteo);
ANALYZE datamart.meteo_jour;

\echo === 3. Strates K3: origine x compagnie x tranche locale de 4h ===
-- Population propre: classifiable pour cette version. Population commune:
-- classifiable dans les deux versions, avant intersection des strates admissibles.
CREATE MATERIALIZED VIEW IF NOT EXISTS datamart.meteo_strates AS
SELECT p.population, version_classification, code_origine,code_compagnie,debut_tranche_4h,
       count(*) FILTER (WHERE classe_meteo='defavorable') AS n_defavorable,
       count(*) FILTER (WHERE classe_meteo='reference') AS n_reference,
       sum(CASE WHEN classe_meteo='defavorable' THEN k2_num ELSE 0 END) AS d_defavorable,
       sum(CASE WHEN classe_meteo='reference' THEN k2_num ELSE 0 END) AS d_reference
FROM datamart.meteo_classes
CROSS JOIN LATERAL (VALUES ('propre'::text,TRUE),('commune'::text,classee_deux_versions)) p(population,inclure)
WHERE p.inclure AND k2_den=1 AND classe_meteo IN ('defavorable','reference')
      AND debut_tranche_4h IS NOT NULL
GROUP BY 1,2,3,4,5 WITH NO DATA;
REFRESH MATERIALIZED VIEW datamart.meteo_strates;
CREATE UNIQUE INDEX IF NOT EXISTS idx_ar_dm_meteo_strates ON datamart.meteo_strates
(population,version_classification,code_origine,code_compagnie,debut_tranche_4h);
ANALYZE datamart.meteo_strates;

CREATE OR REPLACE VIEW datamart.meteo_k3_strates AS
WITH s AS (
 SELECT t.*, n_defavorable+n_reference AS n_total,
        n_defavorable>=20 AND n_reference>=20 AS admissible,
        100.0*d_defavorable/nullif(n_defavorable,0) AS tp_defavorable_pct,
        100.0*d_reference/nullif(n_reference,0) AS tp_reference_pct
 FROM datamart.meteo_strates t
)
SELECT s.*, CASE WHEN s.population='propre' THEN s.admissible
 ELSE s.admissible AND coalesce(o.admissible,FALSE) END AS retenue,
 s.tp_defavorable_pct-s.tp_reference_pct AS ecart_pp
FROM s LEFT JOIN s o ON o.population=s.population AND o.version_classification<>s.version_classification
 AND o.code_origine=s.code_origine AND o.code_compagnie=s.code_compagnie
 AND o.debut_tranche_4h=s.debut_tranche_4h;

-- K3 non additif: recompute from weighted numerator / support.
-- Groups without admissible strata yield NULL, not zero.
CREATE OR REPLACE VIEW datamart.meteo_k3 AS
SELECT population,version_classification,
       CASE WHEN grouping(code_origine)=0 THEN 'aeroport'
            WHEN grouping(code_compagnie)=0 THEN 'compagnie' ELSE 'global' END AS niveau,
       code_origine,code_compagnie, 20 AS min_n,
       count(*) AS strates_total,count(*) FILTER(WHERE retenue) AS strates_admissibles,
       coalesce(sum(n_defavorable) FILTER(WHERE retenue),0) AS n_defavorable,
       coalesce(sum(n_reference) FILTER(WHERE retenue),0) AS n_reference,
       coalesce(sum(n_total) FILTER(WHERE retenue),0) AS n_support,
       sum(n_total) AS n_classifies_stratifies,
       100.0*coalesce(sum(n_total) FILTER(WHERE retenue),0)/nullif(sum(n_total),0) AS couverture_support_pct,
       sum(n_total*tp_defavorable_pct) FILTER(WHERE retenue)/nullif(sum(n_total) FILTER(WHERE retenue),0) AS tp_defavorable_std_pct,
       sum(n_total*tp_reference_pct) FILTER(WHERE retenue)/nullif(sum(n_total) FILTER(WHERE retenue),0) AS tp_reference_std_pct,
       sum(n_total*ecart_pp) FILTER(WHERE retenue)/nullif(sum(n_total) FILTER(WHERE retenue),0) AS k3_pp
FROM datamart.meteo_k3_strates
GROUP BY population,version_classification,GROUPING SETS ((),(code_origine),(code_compagnie));

CREATE OR REPLACE VIEW datamart.meteo_k3_brut AS
WITH a AS (
 SELECT version_classification,
       sum(k2_num) FILTER (WHERE classe_meteo='defavorable') AS d_def,
       sum(k2_den) FILTER (WHERE classe_meteo='defavorable') AS n_def,
       sum(k2_num) FILTER (WHERE classe_meteo='reference') AS d_ref,
       sum(k2_den) FILTER (WHERE classe_meteo='reference') AS n_ref
 FROM datamart.meteo_jour GROUP BY 1
)
SELECT a.*,100.0*d_def/nullif(n_def,0) AS tp_defavorable_pct,
 100.0*d_ref/nullif(n_ref,0) AS tp_reference_pct,
 100.0*d_def/nullif(n_def,0)-100.0*d_ref/nullif(n_ref,0) AS ecart_brut_pp FROM a;

\echo === 4. Controles bloquants ===
DO $$
DECLARE n_pilote bigint;
BEGIN
 SELECT count(*) INTO n_pilote FROM dw.fait_vol f JOIN dw.dim_aeroport a ON a.id_aeroport=f.id_aeroport_origine
 WHERE a.code_aeroport IN ('JFK','ORD','ATL');
 IF (SELECT count(*) FROM datamart.meteo)<>n_pilote OR
 EXISTS(SELECT id_vol FROM datamart.meteo GROUP BY 1 HAVING count(*)<>1) THEN
 RAISE EXCEPTION 'Perte ou duplication des vols pilotes'; END IF;
 IF (SELECT count(*) FROM datamart.meteo_observations)<>(SELECT count(*) FROM dw.fait_meteo) OR
 EXISTS(SELECT 1 FROM datamart.meteo WHERE observation_meteo_utc IS NOT NULL AND id_observation IS NULL) THEN
 RAISE EXCEPTION 'Perte ou erreur de jointure des observations'; END IF;
 IF (SELECT count(*) FROM datamart.meteo_classes)<>2*n_pilote THEN
 RAISE EXCEPTION 'Volume des versions incorrect'; END IF;
 IF EXISTS (WITH src AS (SELECT version_classification,sum(nb_vol) n,sum(k1_num) a,sum(k1_den) b,sum(k2_num) c,sum(k2_den) d FROM datamart.meteo_classes GROUP BY 1),
 dst AS (SELECT version_classification,sum(nb_vols) n,sum(k1_num) a,sum(k1_den) b,sum(k2_num) c,sum(k2_den) d FROM datamart.meteo_jour GROUP BY 1)
 SELECT 1 FROM src FULL JOIN dst USING(version_classification) WHERE ROW(src.n,src.a,src.b,src.c,src.d) IS DISTINCT FROM ROW(dst.n,dst.a,dst.b,dst.c,dst.d)) THEN
 RAISE EXCEPTION 'Agregation quotidienne incoherente'; END IF;
 IF EXISTS (SELECT 1 FROM datamart.meteo_k3 WHERE abs(k3_pp)>100 OR (n_support=0 AND k3_pp IS NOT NULL) OR abs(k3_pp-(tp_defavorable_std_pct-tp_reference_std_pct))>0.00000001) THEN
 RAISE EXCEPTION 'K3 hors bornes ou incoherent'; END IF;
 IF EXISTS (SELECT 1 FROM datamart.meteo_k3_strates a LEFT JOIN datamart.meteo_k3_strates b ON b.population=a.population AND b.version_classification<>a.version_classification AND b.code_origine=a.code_origine AND b.code_compagnie=a.code_compagnie AND b.debut_tranche_4h=a.debut_tranche_4h WHERE a.population='commune' AND a.retenue AND (b.retenue IS DISTINCT FROM TRUE OR a.n_total IS DISTINCT FROM b.n_total)) THEN
 RAISE EXCEPTION 'Support partage incoherent'; END IF;
END $$;
COMMIT;

\echo === 5. Volumes et couverture par version ===
SELECT (SELECT count(*) FROM datamart.meteo) AS vols_pilotes,
 (SELECT count(*) FROM datamart.meteo_observations) AS observations,
 (SELECT count(*) FROM datamart.meteo_jour) AS lignes_jour_deux_versions;
SELECT version_classification,classe_meteo,sum(nb_vols) AS nb_vols,
 round(100.0*sum(k2_num)/nullif(sum(k2_den),0),4) AS perturbation_pct
FROM datamart.meteo_jour GROUP BY 1,2 ORDER BY 1,2;
\echo === 6. K3 brut et standardise (supports propres) ===
SELECT b.version_classification,round(b.ecart_brut_pp,4) AS ecart_brut_pp,
 k.strates_admissibles,k.n_support,round(k.couverture_support_pct,4) AS couverture_support_pct,
 round(k.tp_defavorable_std_pct,4) AS tp_defavorable_std_pct,
 round(k.tp_reference_std_pct,4) AS tp_reference_std_pct,round(k.k3_pp,4) AS k3_pp
FROM datamart.meteo_k3_brut b LEFT JOIN datamart.meteo_k3 k USING(version_classification)
WHERE k.population='propre' AND k.niveau='global' ORDER BY 1;
\echo === 7. K3 sur support partage V1/V2 ===
SELECT version_classification,strates_admissibles,n_support,round(k3_pp,4) AS k3_pp
FROM datamart.meteo_k3 WHERE population='commune' AND niveau='global' ORDER BY 1;
\echo === 8. K3 par aeroport (supports propres) ===
SELECT version_classification,code_origine,strates_admissibles,n_support,round(k3_pp,4) AS k3_pp
FROM datamart.meteo_k3 WHERE population='propre' AND niveau='aeroport' ORDER BY 1,2;
\timing off
\echo === FIN DATA MART METEO ===
