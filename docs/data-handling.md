# Data Handling

- Structured history lives in the local database, born
  with the institute; the schema is guaranteed on boot
  from `priv/repo/migrations/`, one schema file per
  station.
- The skeleton files are the curated reading; the database
  is the record. Divergence is declared by hash.
- Contact values are not history: phone and location are
  recorded only as declared, without the value.
- DwB data does not copy from inside to outside; the only
  export route is the governed dissemination gate.
- Secrets never enter code, docs, logs or memory files;
  secret-like text is refused by the governed memory path.
