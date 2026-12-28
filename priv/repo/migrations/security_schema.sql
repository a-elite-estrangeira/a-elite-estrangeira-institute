DECLARE
  v_count NUMBER;
BEGIN
  FOR c IN (
    SELECT constraint_name
    FROM user_constraints
    WHERE table_name = 'SECURITY_KPI_EVENT'
      AND constraint_type = 'C'
      AND constraint_name <> 'CK_SECURITY_KPI_EVENT_TYPE'
      AND search_condition_vc LIKE '%''lock''%'
  ) LOOP
    EXECUTE IMMEDIATE 'ALTER TABLE security_kpi_event DROP CONSTRAINT "'
      || c.constraint_name || '"';
  END LOOP;

  UPDATE security_kpi_event SET event_type = 'screen_locked'
   WHERE event_type = 'lock';
  UPDATE security_kpi_event SET event_type = 'screen_unlocked'
   WHERE event_type = 'unlock';
  UPDATE security_kpi_event SET event_type = 'session_paused'
   WHERE event_type = 'pause';
  UPDATE security_kpi_event SET event_type = 'session_resumed'
   WHERE event_type = 'resume';
  COMMIT;

  SELECT COUNT(*) INTO v_count
  FROM user_constraints
  WHERE table_name = 'SECURITY_KPI_EVENT'
    AND constraint_name = 'CK_SECURITY_KPI_EVENT_TYPE';
  IF v_count = 0 THEN
    EXECUTE IMMEDIATE 'ALTER TABLE security_kpi_event '
      || 'ADD CONSTRAINT ck_security_kpi_event_type CHECK (event_type IN ('
      || '''grant_issued'', ''grant_expired'', ''screen_locked'', '
      || '''screen_unlocked'', ''session_paused'', ''session_resumed'', '
      || '''copy_denied'', ''export_gate_denied'', '
      || '''export_gate_approved'', ''admin_block''))';
  END IF;

  SELECT COUNT(*) INTO v_count
  FROM user_tab_columns
  WHERE table_name = 'SECURITY_KPI_EVENT'
    AND column_name = 'MEMBER_REF_HASH'
    AND nullable = 'N';
  IF v_count > 0 THEN
    EXECUTE IMMEDIATE 'ALTER TABLE security_kpi_event '
      || 'MODIFY (member_ref_hash NULL)';
  END IF;

  SELECT COUNT(*) INTO v_count
  FROM user_tab_columns
  WHERE table_name = 'JOB_POSTING'
    AND column_name = 'FIRST_SEEN_AT'
    AND data_default IS NULL;
  IF v_count > 0 THEN
    EXECUTE IMMEDIATE 'ALTER TABLE job_posting '
      || 'MODIFY (first_seen_at DEFAULT SYSTIMESTAMP)';
  END IF;

  SELECT COUNT(*) INTO v_count
  FROM user_tab_columns
  WHERE table_name = 'JOB_POSTING'
    AND column_name = 'LAST_SEEN_AT'
    AND data_default IS NULL;
  IF v_count > 0 THEN
    EXECUTE IMMEDIATE 'ALTER TABLE job_posting '
      || 'MODIFY (last_seen_at DEFAULT SYSTIMESTAMP)';
  END IF;
END;
/
