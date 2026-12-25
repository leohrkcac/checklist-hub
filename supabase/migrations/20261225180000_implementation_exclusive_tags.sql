-- Checklist Hub: exclusive tags for hardware/software, Setup, QA, and instruction.
-- DO NOT apply automatically. Review, then run against project kyluhrimaesmksqhtgpt only.
-- Existing implementations, units, instructions, Setup checks, and QA rows are preserved.
-- Does not unassign or delete any current tag.

begin;

-- ── Instruction: one instruction belongs to at most one implementation ──
do $$
declare
  dup_count integer;
begin
  select count(*) into dup_count
  from (
    select instruction_id
    from public.projects
    where instruction_id is not null
    group by instruction_id
    having count(*) > 1
  ) d;
  if dup_count > 0 then
    raise exception 'Cannot add unique instruction link: % instruction(s) are already linked to more than one implementation. Existing rows were left unchanged.', dup_count;
  end if;
end $$;

create unique index if not exists projects_instruction_id_unique
  on public.projects (instruction_id)
  where instruction_id is not null;

comment on index public.projects_instruction_id_unique is
  'One Implementation Instruction can be tagged to only one implementation';

create or replace function public.reject_instruction_retag()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if TG_OP = 'UPDATE'
     and OLD.instruction_id is not null
     and NEW.instruction_id is distinct from OLD.instruction_id then
    raise exception 'This instruction is already tagged to an implementation. Once assigned, it cannot be assigned to another.'
      using errcode = '23514';
  end if;
  if NEW.instruction_id is not null and exists (
    select 1
    from public.projects p
    where p.instruction_id = NEW.instruction_id
      and p.id is distinct from NEW.id
  ) then
    raise exception 'This instruction is already tagged to another implementation. Once assigned, it cannot be assigned to another.'
      using errcode = '23505';
  end if;
  return NEW;
end;
$$;

drop trigger if exists projects_reject_instruction_retag on public.projects;
create trigger projects_reject_instruction_retag
  before insert or update of instruction_id on public.projects
  for each row
  execute function public.reject_instruction_retag();

-- ── Hardware and software units: listed for a client, tagged to at most one implementation ──
alter table public.client_units
  add column if not exists client_name text not null default '';

update public.client_units u
set client_name = coalesce(nullif(p.client_name, ''), nullif(p.title, ''), '')
from public.projects p
where u.project_id = p.id
  and coalesce(u.client_name, '') = '';

alter table public.client_units
  alter column project_id drop not null;

create index if not exists client_units_client_name_idx on public.client_units (client_name);
create index if not exists client_units_unassigned_idx on public.client_units (client_name)
  where project_id is null;

comment on column public.client_units.client_name is
  'Client this unit is listed for. Assignment to an implementation is client_units.project_id.';
comment on column public.client_units.project_id is
  'Implementation this unit is tagged to. Null means Available. Once set, it cannot be moved to another implementation.';

create or replace function public.reject_project_retag()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if TG_OP = 'UPDATE'
     and OLD.project_id is not null
     and NEW.project_id is distinct from OLD.project_id then
    raise exception 'Already assigned to an implementation. Once assigned, it cannot be assigned to another.'
      using errcode = '23514';
  end if;
  return NEW;
end;
$$;

drop trigger if exists client_units_reject_retag on public.client_units;
create trigger client_units_reject_retag
  before update of project_id on public.client_units
  for each row
  execute function public.reject_project_retag();

drop trigger if exists unit_setup_checks_reject_retag on public.unit_setup_checks;
create trigger unit_setup_checks_reject_retag
  before update of project_id on public.unit_setup_checks
  for each row
  execute function public.reject_project_retag();

drop trigger if exists qa_compliance_items_reject_retag on public.qa_compliance_items;
create trigger qa_compliance_items_reject_retag
  before update of project_id on public.qa_compliance_items
  for each row
  execute function public.reject_project_retag();

drop trigger if exists qa_compliance_checks_reject_retag on public.qa_compliance_checks;
create trigger qa_compliance_checks_reject_retag
  before update of project_id on public.qa_compliance_checks
  for each row
  execute function public.reject_project_retag();

-- Keep setup checks on the same implementation as their unit.
create or replace function public.enforce_setup_check_project()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  unit_project uuid;
begin
  select project_id into unit_project from public.client_units where id = NEW.unit_id;
  if unit_project is null then
    raise exception 'Setup can only be recorded for hardware or software tagged to an implementation.'
      using errcode = '23514';
  end if;
  if NEW.project_id is distinct from unit_project then
    raise exception 'Setup check must stay on the implementation that owns this unit.'
      using errcode = '23514';
  end if;
  return NEW;
end;
$$;

drop trigger if exists unit_setup_checks_match_unit_project on public.unit_setup_checks;
create trigger unit_setup_checks_match_unit_project
  before insert or update of unit_id, project_id on public.unit_setup_checks
  for each row
  execute function public.enforce_setup_check_project();

-- ── Setup tag: one Setup record belongs to at most one implementation ──
create table if not exists public.implementation_setups (
  id uuid primary key default gen_random_uuid(),
  label text not null,
  client_name text not null default '',
  branch text not null default '',
  project_id uuid unique references public.projects(id) on delete restrict,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists implementation_setups_project_id_idx on public.implementation_setups (project_id);
create index if not exists implementation_setups_client_name_idx on public.implementation_setups (client_name);
create index if not exists implementation_setups_created_by_idx on public.implementation_setups (created_by);

comment on table public.implementation_setups is
  'Stage 2 Setup tagged to at most one implementation. project_id null means Not assigned.';

insert into public.implementation_setups (label, client_name, branch, project_id)
select
  'Setup — ' || coalesce(nullif(p.client_name, ''), p.title) || case when coalesce(p.branch, '') <> '' then ', ' || p.branch else '' end,
  coalesce(p.client_name, ''),
  coalesce(p.branch, ''),
  p.id
from public.projects p
where not exists (
  select 1 from public.implementation_setups s where s.project_id = p.id
);

drop trigger if exists implementation_setups_reject_retag on public.implementation_setups;
create trigger implementation_setups_reject_retag
  before update of project_id on public.implementation_setups
  for each row
  execute function public.reject_project_retag();

-- ── QA tag: one QA record belongs to at most one implementation ──
create table if not exists public.implementation_qas (
  id uuid primary key default gen_random_uuid(),
  label text not null,
  client_name text not null default '',
  project_id uuid unique references public.projects(id) on delete restrict,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists implementation_qas_project_id_idx on public.implementation_qas (project_id);
create index if not exists implementation_qas_client_name_idx on public.implementation_qas (client_name);
create index if not exists implementation_qas_created_by_idx on public.implementation_qas (created_by);

comment on table public.implementation_qas is
  'Stage 3 QA tagged to at most one implementation. An implementation has at most one QA. project_id null means Not assigned.';

insert into public.implementation_qas (label, client_name, project_id)
select
  'QA check — ' || coalesce(nullif(p.client_name, ''), p.title),
  coalesce(p.client_name, ''),
  p.id
from public.projects p
where not exists (
  select 1 from public.implementation_qas q where q.project_id = p.id
);

drop trigger if exists implementation_qas_reject_retag on public.implementation_qas;
create trigger implementation_qas_reject_retag
  before update of project_id on public.implementation_qas
  for each row
  execute function public.reject_project_retag();

-- One implementation has at most one Setup and one QA (unique project_id above).
-- A Setup or QA row can be tagged to only one implementation (single project_id).

-- ── RLS ──
alter table public.implementation_setups enable row level security;
alter table public.implementation_qas enable row level security;

drop policy if exists client_units_select on public.client_units;
create policy client_units_select on public.client_units
  for select to authenticated
  using (
    (project_id is not null and public.can_view_project(project_id))
    or (project_id is null and (public.is_admin() or public.can_create_implementation() or public.can_setup_units() or public.can_qa_compliance()))
  );

drop policy if exists client_units_insert on public.client_units;
create policy client_units_insert on public.client_units
  for insert to authenticated
  with check (
    public.is_admin()
    and (project_id is null or public.can_view_project(project_id))
  );

drop policy if exists client_units_update on public.client_units;
create policy client_units_update on public.client_units
  for update to authenticated
  using (public.is_admin() or public.can_create_implementation())
  with check (public.is_admin() or public.can_create_implementation());

drop policy if exists implementation_setups_select on public.implementation_setups;
create policy implementation_setups_select on public.implementation_setups
  for select to authenticated
  using (
    (project_id is not null and public.can_view_project(project_id))
    or (project_id is null and (public.is_admin() or public.can_create_implementation() or public.can_setup_units()))
  );

drop policy if exists implementation_setups_insert on public.implementation_setups;
create policy implementation_setups_insert on public.implementation_setups
  for insert to authenticated
  with check (public.is_admin() or public.can_create_implementation() or public.can_assign_implementation());

drop policy if exists implementation_setups_update on public.implementation_setups;
create policy implementation_setups_update on public.implementation_setups
  for update to authenticated
  using (public.is_admin() or public.can_create_implementation() or public.can_assign_implementation())
  with check (public.is_admin() or public.can_create_implementation() or public.can_assign_implementation());

drop policy if exists implementation_qas_select on public.implementation_qas;
create policy implementation_qas_select on public.implementation_qas
  for select to authenticated
  using (
    (project_id is not null and public.can_view_project(project_id))
    or (project_id is null and (public.is_admin() or public.can_create_implementation() or public.can_qa_compliance()))
  );

drop policy if exists implementation_qas_insert on public.implementation_qas;
create policy implementation_qas_insert on public.implementation_qas
  for insert to authenticated
  with check (public.is_admin() or public.can_create_implementation() or public.can_assign_implementation());

drop policy if exists implementation_qas_update on public.implementation_qas;
create policy implementation_qas_update on public.implementation_qas
  for update to authenticated
  using (public.is_admin() or public.can_create_implementation() or public.can_assign_implementation())
  with check (public.is_admin() or public.can_create_implementation() or public.can_assign_implementation());

grant select, insert, update, delete on public.implementation_setups to authenticated;
grant select, insert, update, delete on public.implementation_qas to authenticated;

revoke all on function public.reject_instruction_retag() from public;
revoke all on function public.reject_project_retag() from public;
revoke all on function public.enforce_setup_check_project() from public;

commit;
