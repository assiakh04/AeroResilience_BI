"""AeroResilience BI: load V2 Parquet files into PostgreSQL staging.
Run from the project root. No existing tables are dropped or overwritten.
"""
import csv
import io
import math
from pathlib import Path
from getpass import getpass
import sys

import pyarrow as pa
import pyarrow.parquet as pq
import psycopg2
from psycopg2 import sql

ROOT = Path.cwd()
SOURCE = ROOT / 'data' / 'processed' / 'k3_v2'
JOBS = [
    ('vols_enrichis', 'bts_noaa_flights_enriched.parquet', 547271, ['flight_id']),
    ('observations_meteo', 'noaa_observations_prepared.parquet', 3914, ['station_id', 'timestamp_utc']),
]
NULL_MARKER = r'\N'


def pg_type(t):
    if pa.types.is_dictionary(t):
        return pg_type(t.value_type)
    if pa.types.is_boolean(t):
        return 'BOOLEAN'
    if pa.types.is_unsigned_integer(t):
        return 'NUMERIC(20,0)' if t.bit_width == 64 else 'BIGINT'
    if pa.types.is_integer(t):
        return 'BIGINT'
    if pa.types.is_floating(t):
        return 'DOUBLE PRECISION'
    if pa.types.is_decimal(t):
        return 'NUMERIC'
    if pa.types.is_timestamp(t):
        return 'TIMESTAMPTZ' if t.tz else 'TIMESTAMP'
    if pa.types.is_date(t):
        return 'DATE'
    if pa.types.is_time(t):
        return 'TIME'
    if pa.types.is_string(t) or pa.types.is_large_string(t) or pa.types.is_null(t):
        return 'TEXT'
    raise TypeError(f'Type Parquet non pris en charge: {t}')


def csv_value(v):
    if v is None or (isinstance(v, float) and math.isnan(v)):
        return NULL_MARKER
    if isinstance(v, str):
        if v == NULL_MARKER or '\x00' in v:
            raise ValueError('Valeur texte incompatible avec COPY: controle requis.')
    return v


def load(cur, table, pf, expected, keys):
    fields = list(pf.schema_arrow)
    names = [f.name for f in fields]
    if len(set(names)) != len(names) or not all(k in names for k in keys):
        raise ValueError(f'Colonnes ou cle manquantes dans {table}')
    if any(len(n.encode('utf-8')) > 63 for n in names):
        raise ValueError('Nom de colonne trop long pour PostgreSQL')
    relation = sql.Identifier('staging', table)
    definitions = sql.SQL(', ').join(
        sql.SQL('{} {}').format(sql.Identifier(f.name), sql.SQL(pg_type(f.type)))
        for f in fields
    )
    cur.execute(sql.SQL('CREATE TABLE {} ({})').format(relation, definitions))
    cols = sql.SQL(', ').join(map(sql.Identifier, names))
    cmd = sql.SQL('COPY {} ({}) FROM STDIN WITH (FORMAT CSV, NULL {})').format(
        relation, cols, sql.Literal(NULL_MARKER)
    ).as_string(cur)
    count = 0
    for batch in pf.iter_batches(batch_size=25000):
        stream = io.StringIO(newline='')
        writer = csv.writer(stream, lineterminator='\r\n')
        arrays = [col.to_pylist() for col in batch.columns]
        writer.writerows(tuple(csv_value(v) for v in row) for row in zip(*arrays))
        stream.seek(0)
        cur.copy_expert(cmd, stream)
        count += batch.num_rows
        print(f'  {table}: {count:,} / {expected:,}', flush=True)
    cur.execute(sql.SQL('SELECT count(*) FROM {}').format(relation))
    actual = cur.fetchone()[0]
    if actual != expected or count != expected:
        raise ValueError(f'Volume incorrect: {table}: {actual}, attendu {expected}')
    # Primary key on the source grain: validates non-null and unique keys.
    key_cols = sql.SQL(', ').join(map(sql.Identifier, keys))
    cur.execute(sql.SQL('ALTER TABLE {} ADD PRIMARY KEY ({})').format(relation, key_cols))
    return actual


def main():
    files = []
    for table, filename, expected, keys in JOBS:
        path = SOURCE / filename
        if not path.is_file():
            raise FileNotFoundError(f'Fichier absent: {path}')
        pf = pq.ParquetFile(path)
        actual = pf.metadata.num_rows
        print(f'{filename}: {actual:,} lignes, {len(pf.schema_arrow)} colonnes')
        if actual != expected:
            raise ValueError(f'Volume inattendu pour {filename}: {actual}, attendu {expected}. Verifier la version du fichier.')
        # Preflight checks before opening the database connection.
        for f in pf.schema_arrow:
            pg_type(f.type)
        files.append((table, pf, expected, keys))
    password = getpass('Mot de passe PostgreSQL (postgres): ')
    conn = psycopg2.connect(host='127.0.0.1', port=5432, dbname='aeroresilience_dw', user='postgres', password=password, connect_timeout=10)
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute("SET LOCAL TIME ZONE 'UTC'")
                cur.execute('CREATE SCHEMA IF NOT EXISTS staging')
                for table, *_ in files:
                    cur.execute('SELECT to_regclass(%s)', ('staging.' + table,))
                    if cur.fetchone()[0] is not None:
                        raise RuntimeError(f'staging.{table} existe deja. Aucune table ne sera ecrasee; verifier son contenu.')
                totals = [(table, load(cur, table, pf, expected, keys)) for table, pf, expected, keys in files]
        print('\nCOMMIT - chargement termine avec succes.')
        for table, count in totals:
            print(f'staging.{table}: {count} lignes')
        print('Les tables du schema dw sont inchangees.')
    finally:
        conn.close()


if __name__ == '__main__':
    try:
        main()
    except Exception as exc:
        print(f'ERREUR: {exc}', file=sys.stderr)
        print('Aucun chargement partiel valide. Verifier le message.', file=sys.stderr)
        sys.exit(1)
