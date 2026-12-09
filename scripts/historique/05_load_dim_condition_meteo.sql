\set ON_ERROR_STOP on
BEGIN;
INSERT INTO dw.dim_condition_meteo (code_condition, libelle, description, version_classification)
VALUES
 ('defavorable', 'Defavorable', 'Visibilite < 1 km OU rafales >= 50 km/h.', 'V1'),
 ('reference', 'Reference', 'Visibilite et rafales connues : visibilite >= 1 km ET rafales < 50 km/h.', 'V1'),
 ('inconnue', 'Inconnue', 'Donnees insuffisantes pour determiner la classe dans le perimetre pilote.', 'V1'),
 ('hors_perimetre', 'Hors perimetre', 'Vol hors des aeroports pilotes JFK, ORD et ATL.', 'V1'),
 ('defavorable', 'Defavorable', 'Visibilite < 1 km OU vitesse du vent >= 35 km/h.', 'V2'),
 ('reference', 'Reference', 'Visibilite et vitesse du vent connues : visibilite >= 1 km ET vitesse du vent < 35 km/h.', 'V2'),
 ('inconnue', 'Inconnue', 'Donnees insuffisantes pour determiner la classe dans le perimetre pilote.', 'V2'),
 ('hors_perimetre', 'Hors perimetre', 'Vol hors des aeroports pilotes JFK, ORD et ATL.', 'V2')
ON CONFLICT (code_condition, version_classification) DO NOTHING;
COMMIT;
SELECT id_condition, code_condition, version_classification FROM dw.dim_condition_meteo ORDER BY version_classification, code_condition;
SELECT version_classification, COUNT(*) AS nb_classes FROM dw.dim_condition_meteo GROUP BY version_classification ORDER BY version_classification;
