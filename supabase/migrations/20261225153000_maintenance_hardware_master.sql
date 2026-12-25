-- Checklist Hub: reusable hardware master for Maintenance and Stage 1.
-- DO NOT apply automatically. Review, then run against project kyluhrimaesmksqhtgpt only.
-- Existing setup_software rows, users, roles, groups, and client_units are preserved.

begin;

create table if not exists public.setup_hardware (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  notes text not null default '',
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index if not exists setup_hardware_created_by_idx on public.setup_hardware (created_by);

comment on table public.setup_hardware is
  'Admin-maintained reusable hardware types/items used by Stage 1 unit listing';

insert into public.setup_hardware (name, notes)
select v.name, v.notes
from (
  values
    ('POS Server', 'Back-office or store POS server'),
    ('Cashier POS', 'Cashier terminal'),
    ('Ordering POS', 'Ordering terminal'),
    ('Printer', 'Receipt or kitchen printer'),
    ('Switch Hub', 'Network switch or hub'),
    ('KDS', 'Kitchen display system'),
    ('Dispatch', 'Dispatch station or console')
) as v(name, notes)
where not exists (
  select 1 from public.setup_hardware h where lower(h.name) = lower(v.name)
);

alter table public.setup_hardware enable row level security;

drop policy if exists setup_hardware_select on public.setup_hardware;
create policy setup_hardware_select on public.setup_hardware
  for select to authenticated
  using (true);

drop policy if exists setup_hardware_insert on public.setup_hardware;
create policy setup_hardware_insert on public.setup_hardware
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists setup_hardware_update on public.setup_hardware;
create policy setup_hardware_update on public.setup_hardware
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists setup_hardware_delete on public.setup_hardware;
create policy setup_hardware_delete on public.setup_hardware
  for delete to authenticated
  using (public.is_admin());

grant select, insert, update, delete on public.setup_hardware to authenticated;

commit;
