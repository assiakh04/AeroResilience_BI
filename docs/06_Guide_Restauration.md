# 06 — Guide de restauration PostgreSQL

## Prérequis

Installer PostgreSQL 17 (sauvegarde produite avec 17.5), disposer d'un serveur démarré, d'un compte habilité à créer une base et du fichier `backups/aeroresilience_dw.backup`. Exécuter les commandes depuis la racine du projet. Remplacer `postgres`, le port ou le chemin des exécutables si votre installation diffère. Ne jamais transmettre le mot de passe du serveur de l'auteur.

## Windows CMD

```cmd
"C:\Program Files\PostgreSQL\17\bin\pg_restore.exe" -l backups\aeroresilience_dw.backup
"C:\Program Files\PostgreSQL\17\bin\createdb.exe" -h localhost -U postgres aeroresilience_dw
"C:\Program Files\PostgreSQL\17\bin\pg_restore.exe" -h localhost -U postgres --exit-on-error --single-transaction --no-owner --no-privileges -d aeroresilience_dw backups\aeroresilience_dw.backup
"C:\Program Files\PostgreSQL\17\bin\psql.exe" -h localhost -U postgres -d aeroresilience_dw
```

Les commandes supposent une base cible inexistante. Si elle existe déjà, choisir un autre nom libre et le remplacer partout. Une seconde restauration dans une base déjà remplie échoue sur les schémas existants : ne pas utiliser `--clean` sur une base de travail.

## macOS / Linux (outils dans PATH)

```bash
pg_restore -l backups/aeroresilience_dw.backup
createdb -h localhost -U postgres aeroresilience_dw
pg_restore -h localhost -U postgres --exit-on-error --single-transaction --no-owner --no-privileges -d aeroresilience_dw backups/aeroresilience_dw.backup
psql -h localhost -U postgres -d aeroresilience_dw
```

Si les outils ne sont pas dans PATH, utiliser le chemin de l'installation locale PostgreSQL 17. Le rôle administrateur sur macOS peut porter un autre nom.

## Vérification

Dans psql :

```sql
\dt dw.*
SELECT 'fait_vol' AS table_fait, COUNT(*) FROM dw.fait_vol UNION ALL SELECT 'fait_meteo', COUNT(*) FROM dw.fait_meteo UNION ALL SELECT 'fait_transition', COUNT(*) FROM dw.fait_transition;
\i scripts/10_validate_dw.sql
```

Attendu à l'état initial : 10 tables DW, 547 271 vols, 3 914 observations, 0 transition ; K1 75,9389 %, K2 27,1001 %. Le script est en lecture seule et les volumes de transition sont informatifs (évolueront après reconstruction).

## Connexion analytique

Serveur : localhost (ou hôte effectivement partagé), port usuel 5432, base : aeroresilience_dw. Pour Power BI Desktop, utiliser le connecteur PostgreSQL et sélectionner les tables/vues requises ; préférer les data marts et un compte en lecture seule pour la restitution. Une base `localhost` est propre à chaque membre ; les changements ne se synchronisent pas automatiquement.

## Réintégration des travaux

Partager les scripts SQL versionnés, et éventuellement les fichiers d'entrée indispensables, plutôt que d'échanger des sauvegardes concurrentes. L'intégrateur exécute les scripts dans une base de test, valide et applique sur la base commune puis produit une sauvegarde actualisée. Conserver l'original comme référence. Ne pas relancer 07–09 sur une base restaurée : 09 est un chargement initial et refuse des faits déjà alimentés.
