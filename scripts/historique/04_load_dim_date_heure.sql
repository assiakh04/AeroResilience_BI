\set ON_ERROR_STOP on
BEGIN;

INSERT INTO dw.dim_date (
    id_date, date_complete, jour, mois, nom_mois, trimestre,
    annee, jour_semaine, numero_jour_semaine, weekend, saison
)
SELECT
    to_char(d, 'YYYYMMDD')::integer,
    d,
    EXTRACT(DAY FROM d)::smallint,
    EXTRACT(MONTH FROM d)::smallint,
    (ARRAY['Janvier','Fevrier','Mars','Avril','Mai','Juin','Juillet',
           'Aout','Septembre','Octobre','Novembre','Decembre'])[EXTRACT(MONTH FROM d)::integer],
    EXTRACT(QUARTER FROM d)::smallint,
    EXTRACT(YEAR FROM d)::smallint,
    (ARRAY['Lundi','Mardi','Mercredi','Jeudi','Vendredi','Samedi','Dimanche'])[EXTRACT(ISODOW FROM d)::integer],
    EXTRACT(ISODOW FROM d)::smallint,
    EXTRACT(ISODOW FROM d) IN (6,7),
    CASE
        WHEN EXTRACT(MONTH FROM d) IN (12,1,2) THEN 'Hiver'
        WHEN EXTRACT(MONTH FROM d) IN (3,4,5) THEN 'Printemps'
        WHEN EXTRACT(MONTH FROM d) IN (6,7,8) THEN 'Ete'
        ELSE 'Automne'
    END
FROM (
    SELECT DATE '2023-12-30' + n AS d
    FROM generate_series(0, DATE '2025-01-02' - DATE '2023-12-30') AS g(n)
) AS dates
ON CONFLICT (id_date) DO NOTHING;

INSERT INTO dw.dim_heure (id_heure, heure, minute, heure_complete, tranche_horaire)
SELECT
    (n / 60) * 100 + n % 60,
    (n / 60)::smallint,
    (n % 60)::smallint,
    make_time(n / 60, n % 60, 0),
    lpad(((n / 240) * 4)::text, 2, '0') || ':00-' ||
    lpad(((n / 240) * 4 + 4)::text, 2, '0') || ':00'
FROM generate_series(0, 1439) AS g(n)
ON CONFLICT (id_heure) DO NOTHING;

COMMIT;

SELECT COUNT(*) AS nb_dates, MIN(date_complete) AS date_min, MAX(date_complete) AS date_max
FROM dw.dim_date;
SELECT COUNT(*) AS nb_heures, MIN(heure_complete) AS heure_min, MAX(heure_complete) AS heure_max
FROM dw.dim_heure;
SELECT tranche_horaire, COUNT(*) AS nb_minutes FROM dw.dim_heure GROUP BY tranche_horaire ORDER BY tranche_horaire;
