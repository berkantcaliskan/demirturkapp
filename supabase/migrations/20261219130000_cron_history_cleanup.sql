-- pg_cron never deletes its run history and the per-minute jobs add about 2,900 rows a day.
-- Keep seven days for troubleshooting. 00:30 UTC is 03:30 in Europe/Istanbul.
do $$ begin
  if exists(select 1 from pg_extension where extname='pg_cron') then
    execute $job$select cron.schedule('demirturk-cron-history-cleanup','30 0 * * *',
      $sql$delete from cron.job_run_details where start_time < now() - interval '7 days'$sql$)$job$;
  end if;
end $$;
