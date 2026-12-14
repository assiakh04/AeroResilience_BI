\set ON_ERROR_STOP on
\pset pager off
-- AeroResilience BI: validation des deux marts disponibles, sans ecriture.
-- La validation du mart resilience reste conditionnee aux rotations.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL TIME ZONE 'UTC';

\echo === 1. Volumes et grain ===
SELECT 'DW vols' AS objet,count(*) AS lignes FROM dw.fait_vol
UNION ALL SELECT 'Performance detail',count(*) FROM datamart.performance
UNION ALL SELECT 'Performance jour',count(*) FROM datamart.performance_jour
UNION ALL SELECT 'Meteo detail',count(*) FROM datamart.meteo
UNION ALL SELECT 'Meteo observations',count(*) FROM datamart.meteo_observations
UNION ALL SELECT 'Meteo classes (2 versions)',count(*) FROM datamart.meteo_classes
UNION ALL SELECT 'Meteo jour',count(*) FROM datamart.meteo_jour;

\echo === 2. Reconciliation des agregats au grain complet ===
-- Comparaison de toutes les cellules, y compris groupes manquants/supplementaires.
WITH src AS (
 SELECT id_date_vol,id_compagnie,id_aeroport_origine,id_aeroport_destination,
 count(*) n,
 count(*) FILTER(WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS FALSE) k1n,
 count(*) FILTER(WHERE annule IS FALSE AND deroute IS FALSE AND retard_arrivee_15 IS NOT NULL) k1d,
 count(*) FILTER(WHERE perturbe IS TRUE) k2n,count(perturbe) k2d,
 sum(retard_depart_minutes::numeric) sd,count(retard_depart_minutes) nd,
 sum(retard_arrivee_minutes::numeric) sa,count(retard_arrivee_minutes) na
 FROM dw.fait_vol GROUP BY 1,2,3,4
), dst AS (
 SELECT id_date_vol,id_compagnie,id_aeroport_origine,id_aeroport_destination,
 nb_vols n,k1_num k1n,k1_den k1d,k2_num k2n,k2_den k2d,
 somme_retard_depart_minutes sd,nb_retards_depart_connus nd,
 somme_retard_arrivee_minutes sa,nb_retards_arrivee_connus na
 FROM datamart.performance_jour
), diff AS ((SELECT * FROM src EXCEPT ALL SELECT * FROM dst)
 UNION ALL (SELECT * FROM dst EXCEPT ALL SELECT * FROM src))
SELECT count(*) AS differences_performance FROM diff \gset
\echo Differences performance (attendu 0): :differences_performance

WITH src AS (
 SELECT v.version_classification,f.id_date_vol,d.date_complete AS date_vol,a.code_aeroport AS code_origine,c.code_compagnie,v.classe_meteo,
 count(*) n,
 count(*) FILTER(WHERE f.annule IS FALSE AND f.deroute IS FALSE AND f.retard_arrivee_15 IS FALSE) k1n,
 count(*) FILTER(WHERE f.annule IS FALSE AND f.deroute IS FALSE AND f.retard_arrivee_15 IS NOT NULL) k1d,
 count(*) FILTER(WHERE f.perturbe IS TRUE) k2n,count(f.perturbe) k2d,
 count(m.id_observation) no,sum(f.retard_arrivee_minutes::numeric) sa,count(f.retard_arrivee_minutes) na
 FROM dw.fait_vol f JOIN dw.dim_date d ON d.id_date=f.id_date_vol
 JOIN dw.dim_aeroport a ON a.id_aeroport=f.id_aeroport_origine
 JOIN dw.dim_compagnie c USING(id_compagnie)
 JOIN dw.dim_condition_meteo c1 ON c1.id_condition=f.id_condition_meteo_v1
 JOIN dw.dim_condition_meteo c2 ON c2.id_condition=f.id_condition_meteo_v2
 LEFT JOIN dw.fait_meteo m ON m.id_station=f.id_station AND m.instant_utc=f.observation_meteo_utc
 CROSS JOIN LATERAL (VALUES ('V1'::text,c1.code_condition),('V2'::text,c2.code_condition)) v(version_classification,classe_meteo)
 WHERE a.code_aeroport IN ('ATL','JFK','ORD') GROUP BY 1,2,3,4,5,6
), dst AS (
 SELECT version_classification,id_date_vol,date_vol,code_origine,code_compagnie,classe_meteo,
 nb_vols,k1_num,k1_den,k2_num,k2_den,nb_vols_avec_observation,
 somme_retard_arrivee_minutes,nb_retards_arrivee_connus FROM datamart.meteo_jour
), diff AS ((SELECT * FROM src EXCEPT ALL SELECT * FROM dst)
 UNION ALL (SELECT * FROM dst EXCEPT ALL SELECT * FROM src))
SELECT count(*) AS differences_meteo FROM diff \gset
\echo Differences meteo (attendu 0): :differences_meteo

\echo === 3. Indicateurs nationaux et references du lot janvier 2024 ===
WITH m AS (SELECT sum(nb_vols) n,sum(k1_num) a,sum(k1_den) b,sum(k2_num) c,sum(k2_den) d FROM datamart.performance_jour)
SELECT n AS vols,a AS k1_num,b AS k1_den,round(100.0*a/nullif(b,0),4) k1_pct,
 c AS k2_num,d AS k2_den,round(100.0*c/nullif(d,0),4) k2_pct,
 CASE WHEN ROW(n,a,b,c,d)=ROW(547271,398960,525370,148311,547271) THEN 'OK' ELSE 'A EXAMINER' END statut FROM m;

\echo === 4. K3: concordance avec les references du notebook (4 decimales) ===
WITH ref(population,version_classification,strates,n_support,k3_pp) AS (VALUES
 ('propre','V1',51,10921,9.8108::numeric),('propre','V2',46,43157,15.1470::numeric),
 ('commune','V1',42,10156,9.7345::numeric),('commune','V2',42,10156,8.5312::numeric))
SELECT r.population,r.version_classification,k.strates_admissibles,k.n_support,
 round(k.k3_pp,4) AS k3_sql,r.k3_pp AS k3_ref,
 CASE WHEN k.strates_admissibles=r.strates AND k.n_support=r.n_support AND abs(k.k3_pp-r.k3_pp)<=0.00005 THEN 'OK' ELSE 'A EXAMINER' END statut
FROM ref r LEFT JOIN datamart.meteo_k3 k ON k.population=r.population AND k.version_classification=r.version_classification AND k.niveau='global'
ORDER BY 1,2;

\echo === 5. Identifiants et doubles comptes ===
SELECT 'performance: id_vol dupliques' controle,count(*) anomalies FROM (SELECT id_vol FROM datamart.performance GROUP BY 1 HAVING count(*)<>1) t
UNION ALL SELECT 'meteo: id_vol dupliques',count(*) FROM (SELECT id_vol FROM datamart.meteo GROUP BY 1 HAVING count(*)<>1) t
UNION ALL SELECT 'meteo: observation dupliquee',count(*) FROM (SELECT id_observation FROM datamart.meteo_observations GROUP BY 1 HAVING count(*)<>1) t
UNION ALL SELECT 'meteo: versions par vol incorrectes',count(*) FROM (SELECT id_vol FROM datamart.meteo_classes GROUP BY 1 HAVING count(*)<>2 OR count(DISTINCT version_classification)<>2) t;

\echo === 6. Etat des transitions ===
SELECT count(*) nb_transitions, CASE WHEN count(*)=0 THEN 'EN ATTENTE DES ROTATIONS' ELSE 'AUDIT RESILIENCE A REALISER' END statut FROM dw.fait_transition;
COMMIT;
\echo === FIN VALIDATION PARTIELLE : aucune donnee modifiee ===
