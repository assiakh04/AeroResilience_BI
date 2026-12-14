\set ON_ERROR_STOP on
\pset pager off
\timing on
-- AeroResilience BI - Data Mart Performance (PostgreSQL 17).
-- Lecture du DW uniquement; creation/rafraichissement dans datamart.
-- Granularites: 1 vol, puis 1 jour x compagnie x origine x destination.
-- Reexecuter apres une mise a jour du DW pour rafraichir l'agregat.
-- Les taux doivent toujours etre calcules a partir des compteurs additifs.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL lock_timeout = '10s';
CREATE SCHEMA IF NOT EXISTS datamart;

\echo === 1. Vue detaillee: un vol ===
CREATE OR REPLACE VIEW datamart.performance AS
SELECT f.id_vol, f.flight_id_source, f.numero_vol,
       f.id_date_vol, d.date_complete AS date_vol,
       d.annee, d.trimestre, d.mois, d.jour, d.jour_semaine, d.weekend,
       f.id_compagnie, c.code_compagnie, c.nom_compagnie,
       f.id_aeroport_origine, o.code_aeroport AS code_origine,
       o.ville AS ville_origine, o.etat AS etat_origine,
       f.id_aeroport_destination, a.code_aeroport AS code_destination,
       a.ville AS ville_destination, a.etat AS etat_destination,
       f.id_heure_depart_prevu, h.heure_complete AS heure_depart_prevue_locale,
       h.tranche_horaire, f.id_avion,
       f.annule, f.deroute, f.retard_depart_15, f.retard_arrivee_15, f.perturbe,
       f.retard_depart_minutes, f.retard_arrivee_minutes,
       f.distance_miles, f.duree_prevue_minutes, f.duree_reelle_minutes,
       f.retard_transporteur_minutes, f.retard_meteo_minutes, f.retard_nas_minutes,
       f.retard_securite_minutes, f.retard_avion_precedent_minutes,
       f.nb_vol,
       CASE WHEN f.annule IS FALSE AND f.deroute IS FALSE
                 AND f.retard_arrivee_15 IS FALSE THEN 1 ELSE 0 END AS k1_num,
       CASE WHEN f.annule IS FALSE AND f.deroute IS FALSE
                 AND f.retard_arrivee_15 IS NOT NULL THEN 1 ELSE 0 END AS k1_den,
       CASE WHEN f.perturbe IS TRUE THEN 1 ELSE 0 END AS k2_num,
       CASE WHEN f.perturbe IS NOT NULL THEN 1 ELSE 0 END AS k2_den
FROM dw.fait_vol f
JOIN dw.dim_date d ON d.id_date = f.id_date_vol
JOIN dw.dim_compagnie c ON c.id_compagnie = f.id_compagnie
JOIN dw.dim_aeroport o ON o.id_aeroport = f.id_aeroport_origine
JOIN dw.dim_aeroport a ON a.id_aeroport = f.id_aeroport_destination
LEFT JOIN dw.dim_heure h ON h.id_heure = f.id_heure_depart_prevu;

\echo === 2. Vue materialisee: jour x compagnie x origine x destination ===
CREATE MATERIALIZED VIEW IF NOT EXISTS datamart.performance_jour AS
SELECT id_date_vol, date_vol, annee, trimestre, mois, jour, jour_semaine, weekend,
       id_compagnie, code_compagnie, nom_compagnie,
       id_aeroport_origine, code_origine, ville_origine, etat_origine,
       id_aeroport_destination, code_destination, ville_destination, etat_destination,
       sum(nb_vol) AS nb_vols,
       sum(k1_num) AS k1_num, sum(k1_den) AS k1_den,
       sum(k2_num) AS k2_num, sum(k2_den) AS k2_den,
       count(*) FILTER (WHERE annule IS TRUE) AS nb_annules,
       count(annule) AS nb_statut_annulation_connu,
       count(*) FILTER (WHERE deroute IS TRUE) AS nb_deroutes,
       count(deroute) AS nb_statut_deroutement_connu,
       count(*) FILTER (WHERE retard_depart_15 IS TRUE) AS nb_retards_depart_15,
       count(retard_depart_15) AS nb_statut_retard_depart_connu,
       count(*) FILTER (WHERE retard_arrivee_15 IS TRUE) AS nb_retards_arrivee_15,
       count(retard_arrivee_15) AS nb_statut_retard_arrivee_connu,
       sum(retard_depart_minutes::numeric) AS somme_retard_depart_minutes,
       count(retard_depart_minutes) AS nb_retards_depart_connus,
       sum(retard_arrivee_minutes::numeric) AS somme_retard_arrivee_minutes,
       count(retard_arrivee_minutes) AS nb_retards_arrivee_connus,
       sum(distance_miles::numeric) AS somme_distance_miles,
       count(distance_miles) AS nb_distances_connues,
       sum(duree_prevue_minutes::numeric) AS somme_duree_prevue_minutes,
       count(duree_prevue_minutes) AS nb_durees_prevues_connues,
       sum(duree_reelle_minutes::numeric) AS somme_duree_reelle_minutes,
       count(duree_reelle_minutes) AS nb_durees_reelles_connues
FROM datamart.performance
GROUP BY id_date_vol, date_vol, annee, trimestre, mois, jour, jour_semaine, weekend,
         id_compagnie, code_compagnie, nom_compagnie,
         id_aeroport_origine, code_origine, ville_origine, etat_origine,
         id_aeroport_destination, code_destination, ville_destination, etat_destination
WITH NO DATA;
-- IF NOT EXISTS permet la reexecution de cette version, pas une migration de schema.
REFRESH MATERIALIZED VIEW datamart.performance_jour;
CREATE UNIQUE INDEX IF NOT EXISTS idx_ar_dm_perf_grain
ON datamart.performance_jour (id_date_vol,id_compagnie,id_aeroport_origine,id_aeroport_destination);
ANALYZE datamart.performance_jour;

\echo === 3. Controles bloquants (volumes, unicite, KPI par jour) ===
DO $$
BEGIN
  IF (SELECT count(*) FROM datamart.performance) <> (SELECT count(*) FROM dw.fait_vol)
     OR EXISTS (SELECT id_vol FROM datamart.performance GROUP BY id_vol HAVING count(*) > 1) THEN
    RAISE EXCEPTION 'Vue detaillee: perte ou duplication de vols';
  END IF;
  IF EXISTS (
    WITH source_dw AS (
      SELECT id_date_vol, count(*) AS n,
        count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS FALSE) AS k1n,
        count(*) FILTER (WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS NOT NULL) AS k1d,
        count(*) FILTER (WHERE perturbe IS TRUE) AS k2n,
        count(perturbe) AS k2d,
        sum(retard_depart_minutes::numeric) AS sd, count(retard_depart_minutes) AS nd,
        sum(retard_arrivee_minutes::numeric) AS sa, count(retard_arrivee_minutes) AS na
      FROM dw.fait_vol GROUP BY id_date_vol
    ), mart AS (
      SELECT id_date_vol, sum(nb_vols) AS n, sum(k1_num) AS k1n, sum(k1_den) AS k1d,
        sum(k2_num) AS k2n, sum(k2_den) AS k2d,
        sum(somme_retard_depart_minutes) AS sd, sum(nb_retards_depart_connus) AS nd,
        sum(somme_retard_arrivee_minutes) AS sa, sum(nb_retards_arrivee_connus) AS na
      FROM datamart.performance_jour GROUP BY id_date_vol
    )
    SELECT 1 FROM source_dw s FULL JOIN mart m USING (id_date_vol)
    WHERE s.id_date_vol IS NULL OR m.id_date_vol IS NULL
       OR ROW(s.n,s.k1n,s.k1d,s.k2n,s.k2d,s.sd,s.nd,s.sa,s.na)
          IS DISTINCT FROM ROW(m.n,m.k1n,m.k1d,m.k2n,m.k2d,m.sd,m.nd,m.sa,m.na)
  ) THEN
    RAISE EXCEPTION 'Agregat: divergence de volume, KPI ou retard par jour';
  END IF;
END $$;
COMMIT;

\echo === 4. Volumes et KPI globaux ===
SELECT (SELECT count(*) FROM datamart.performance) AS lignes_detail,
       count(*) AS lignes_agregees, sum(nb_vols) AS vols_representes
FROM datamart.performance_jour;
SELECT sum(k1_num) AS k1_num, sum(k1_den) AS k1_den,
       round(100.0*sum(k1_num)/nullif(sum(k1_den),0),4) AS k1_pct,
       sum(k2_num) AS k2_num, sum(k2_den) AS k2_den,
       round(100.0*sum(k2_num)/nullif(sum(k2_den),0),4) AS k2_pct,
       round(sum(somme_retard_arrivee_minutes)/nullif(sum(nb_retards_arrivee_connus),0),2) AS retard_arr_moyen_min
FROM datamart.performance_jour;

\echo === 5. Exemple decisionnel: performance par compagnie ===
SELECT code_compagnie, sum(nb_vols) AS nb_vols,
       round(100.0*sum(k1_num)/nullif(sum(k1_den),0),2) AS k1_pct,
       round(100.0*sum(k2_num)/nullif(sum(k2_den),0),2) AS k2_pct,
       round(sum(somme_retard_arrivee_minutes)/nullif(sum(nb_retards_arrivee_connus),0),2) AS retard_arr_moyen_min
FROM datamart.performance_jour GROUP BY code_compagnie ORDER BY nb_vols DESC;
\echo === 6. Exemple decisionnel: dix aeroports de depart les plus actifs ===
SELECT code_origine, sum(nb_vols) AS nb_vols,
       round(100.0*sum(k1_num)/nullif(sum(k1_den),0),2) AS k1_pct,
       round(100.0*sum(k2_num)/nullif(sum(k2_den),0),2) AS k2_pct
FROM datamart.performance_jour GROUP BY code_origine ORDER BY nb_vols DESC, code_origine LIMIT 10;
\timing off
\echo === FIN DATA MART PERFORMANCE ===
