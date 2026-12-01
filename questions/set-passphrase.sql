-- Set (or change) the facilitator passphrase.
-- Replace the words inside the quotes with your own passphrase, then Run.
-- Use at least four random words, e.g. 'purple kettle harbour seven'.
-- Don't save this query with your passphrase in it afterwards.

insert into public.wct_facilitator (id, pass_hash)
values (1, extensions.crypt('CHANGE THIS TO YOUR PASSPHRASE', extensions.gen_salt('bf')))
on conflict (id) do update set pass_hash = excluded.pass_hash;
