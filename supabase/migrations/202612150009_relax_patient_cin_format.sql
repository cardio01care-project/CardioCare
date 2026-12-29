-- v1 payload contains 1-64 bytes of CIN plus a 16-byte AES-GCM tag.
alter table private.patient_identity_staging
  drop constraint if exists patient_identity_staging_cin_encrypted_check,
  add constraint patient_identity_staging_cin_encrypted_check
    check (cin_encrypted ~ '^v1:[0-9a-f]{24}:([0-9a-f]{2}){17,80}$');
