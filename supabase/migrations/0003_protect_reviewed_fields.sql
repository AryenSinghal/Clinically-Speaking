-- Check review_status while holding the conflicting row's lock.
create or replace function public.upsert_extracted_fields(p_rows jsonb)
returns integer
language sql
security invoker
set search_path = ''
as $$
  with written as (
    insert into public.field_value as current_value
      (call_id, field_id, value, evidence_quote, evidence_start_ms, evidence_end_ms, confidence)
    select call_id, field_id, value, evidence_quote, evidence_start_ms, evidence_end_ms, confidence
    from jsonb_populate_recordset(null::public.field_value, p_rows)
    on conflict (call_id, field_id) do update set
      value = excluded.value,
      evidence_quote = excluded.evidence_quote,
      evidence_start_ms = excluded.evidence_start_ms,
      evidence_end_ms = excluded.evidence_end_ms,
      confidence = excluded.confidence
    where current_value.review_status = 'pending'
    returning 1
  )
  select count(*)::integer from written;
$$;

revoke execute on function public.upsert_extracted_fields(jsonb) from public, anon, authenticated;
grant execute on function public.upsert_extracted_fields(jsonb) to service_role;
