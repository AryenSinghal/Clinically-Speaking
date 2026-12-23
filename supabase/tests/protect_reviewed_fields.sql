-- Run against a migrated test database. All fixture changes roll back.
begin;
do $$
declare
  study_uuid uuid;
  call_uuid uuid;
  batch jsonb;
  reviewed jsonb;
  affected integer;
begin
  insert into study(title) values ('Review regression') returning id into study_uuid;
  insert into call(kind) values ('screening') returning id into call_uuid;
  insert into form_field(study_id, section, key, label, type)
    select study_uuid, 'test', k, k, 'text'
    from unnest(array['pending','confirmed','corrected']) as k;

  select jsonb_agg(jsonb_build_object('call_id', call_uuid, 'field_id', id,
    'value', 'initial', 'evidence_quote', 'first', 'evidence_start_ms', 10,
    'evidence_end_ms', 20, 'confidence', 0.9))
    into batch from form_field where study_id = study_uuid;
  affected := upsert_extracted_fields(batch);
  if affected <> 3 then raise exception 'Expected three inserts'; end if;

  -- Prepare stale AI output before the reviewer saves.
  select jsonb_agg(jsonb_build_object('call_id', call_uuid, 'field_id', id,
    'value', 'new', 'evidence_quote', 'second', 'confidence', 0.5))
    into batch from form_field where study_id = study_uuid;
  update field_value v set review_status = f.key,
    value = case when f.key = 'corrected' then 'human' else v.value end
    from form_field f where v.field_id = f.id and v.call_id = call_uuid;
  select jsonb_agg(v order by id) into reviewed from field_value v
    where call_id = call_uuid and review_status <> 'pending';

  affected := upsert_extracted_fields(batch);
  if affected <> 1 or not exists (
    select from field_value where call_id = call_uuid and review_status = 'pending'
      and value = 'new' and evidence_quote = 'second' and confidence = 0.5
      and evidence_start_ms is null and evidence_end_ms is null
  ) then raise exception 'Expected only the pending field to update'; end if;
  if reviewed is distinct from (select jsonb_agg(v order by id) from field_value v
    where call_id = call_uuid and review_status <> 'pending')
  then raise exception 'Reviewed fields changed'; end if;
end $$;
rollback;
