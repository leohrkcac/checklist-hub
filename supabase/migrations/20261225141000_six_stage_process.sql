-- Checklist Hub: six-stage process schema, groups, and RLS.
-- DO NOT apply automatically. Review, then run against project kyluhrimaesmksqhtgpt only.
-- Existing projects, tasks, groups, accounts, remarks, and instructions are preserved.
-- Existing checklist items stay on public.tasks (Implementation Checklist / stage 5).

begin;

-- ── Capability flags for the new stage owners ──────────────────────────────
alter table public.groups
  add column if not exists can_setup_units boolean not null default false;
alter table public.groups
  add column if not exists can_qa_compliance boolean not null default false;
alter table public.groups
  add column if not exists can_monitor_golive boolean not null default false;
alter table public.groups
  add column if not exists can_hd_support boolean not null default false;

comment on column public.groups.can_setup_units is
  'Setup Team: install software on listed units, test, and double-check identifying details';
comment on column public.groups.can_qa_compliance is
  'QA Checker: record compliance with standards and procedures';
comment on column public.groups.can_monitor_golive is
  'Implementation Team: 7-day post-go-live monitoring, training evaluations, store sign-off';
comment on column public.groups.can_hd_support is
  'Helpdesk Support: coordinate and update post-go-live issues';

-- Preserve existing groups; add Setup Team and QA Checker if missing.
insert into public.groups (name, description, can_create_implementation, can_assign_implementation, can_execute_checklist, can_setup_units, can_qa_compliance, can_monitor_golive, can_hd_support)
select 'Setup Team', 'Installs software on hardware, tests units, and double-checks serial numbers and other details', false, false, false, true, false, false, false
where not exists (select 1 from public.groups where lower(name) = 'setup team');

insert into public.groups (name, description, can_create_implementation, can_assign_implementation, can_execute_checklist, can_setup_units, can_qa_compliance, can_monitor_golive, can_hd_support)
select 'QA Checker', 'Checks compliance with standards and procedures', false, false, false, false, true, false, false
where not exists (select 1 from public.groups where lower(name) = 'qa checker');

update public.groups
set can_setup_units = true
where lower(name) = 'setup team';

update public.groups
set can_qa_compliance = true
where lower(name) = 'qa checker';

update public.groups
set can_monitor_golive = true
where lower(name) = 'implementation team';

update public.groups
set can_hd_support = true
where lower(name) = 'helpdesk support';

-- ── Helpers (same SECURITY DEFINER pattern as existing capability RPCs) ────
create or replace function public.can_setup_units()
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select public.is_admin()
    or exists (
      select 1
      from public.group_members gm
      join public.groups g on g.id = gm.group_id
      where gm.user_id = auth.uid()
        and coalesce(g.can_setup_units, false)
    );
$$;

create or replace function public.can_qa_compliance()
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select public.is_admin()
    or exists (
      select 1
      from public.group_members gm
      join public.groups g on g.id = gm.group_id
      where gm.user_id = auth.uid()
        and coalesce(g.can_qa_compliance, false)
    );
$$;

create or replace function public.can_monitor_golive()
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select public.is_admin()
    or public.can_execute_checklist()
    or exists (
      select 1
      from public.group_members gm
      join public.groups g on g.id = gm.group_id
      where gm.user_id = auth.uid()
        and coalesce(g.can_monitor_golive, false)
    );
$$;

create or replace function public.can_hd_support()
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select public.is_admin()
    or public.can_assign_implementation()
    or exists (
      select 1
      from public.group_members gm
      join public.groups g on g.id = gm.group_id
      where gm.user_id = auth.uid()
        and coalesce(g.can_hd_support, false)
    );
$$;

create or replace function public.can_view_project(p_project_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select exists (
    select 1
    from public.projects p
    where p.id = p_project_id
      and (
        public.is_admin()
        or public.can_create_implementation()
        or public.can_assign_implementation()
        or public.can_execute_checklist()
        or public.can_setup_units()
        or public.can_qa_compliance()
        or public.can_monitor_golive()
        or public.can_hd_support()
        or p.user_id = auth.uid()
        or public.is_project_assignee(p.id)
      )
  );
$$;

revoke all on function public.can_setup_units() from public;
revoke all on function public.can_qa_compliance() from public;
revoke all on function public.can_monitor_golive() from public;
revoke all on function public.can_hd_support() from public;
revoke all on function public.can_view_project(uuid) from public;
grant execute on function public.can_setup_units() to authenticated;
grant execute on function public.can_qa_compliance() to authenticated;
grant execute on function public.can_monitor_golive() to authenticated;
grant execute on function public.can_hd_support() to authenticated;
grant execute on function public.can_view_project(uuid) to authenticated;

-- Stage owners need to see the client implementation they work on.
drop policy if exists projects_select_access on public.projects;
create policy projects_select_access on public.projects
  for select to authenticated
  using (
    public.is_admin()
    or public.can_create_implementation()
    or public.can_assign_implementation()
    or public.can_execute_checklist()
    or public.can_setup_units()
    or public.can_qa_compliance()
    or public.can_monitor_golive()
    or public.can_hd_support()
    or user_id = auth.uid()
    or exists (
      select 1 from public.project_assignees a
      where a.project_id = projects.id and a.user_id = auth.uid()
    )
  );

drop policy if exists tasks_select_access on public.tasks;
create policy tasks_select_access on public.tasks
  for select to authenticated
  using (public.can_view_project(project_id));

-- ── Stage 1: Admin lists hardware and software units ──────────────────────
create table if not exists public.client_units (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  kind text not null check (kind in ('hardware', 'software')),
  unit_type text not null,
  unit_name text not null default '',
  serial_number text not null default '',
  model text not null default '',
  brand text not null default '',
  asset_tag text not null default '',
  hostname text not null default '',
  ip_address text not null default '',
  mac_address text not null default '',
  software_name text not null default '',
  software_version text not null default '',
  station text not null default '',
  location text not null default '',
  other_details text not null default '',
  notes text not null default '',
  listed_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists client_units_project_id_idx on public.client_units (project_id);
create index if not exists client_units_listed_by_idx on public.client_units (listed_by);

comment on table public.client_units is
  'Stage 1 Admin inventory: every hardware and software unit that needs setup for one client implementation';

-- ── Stage 2: Setup Team install, test, and double-check ───────────────────
create table if not exists public.unit_setup_checks (
  id uuid primary key default gen_random_uuid(),
  unit_id uuid not null references public.client_units(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  software_installed boolean not null default false,
  software_version_installed text not null default '',
  hardware_works text not null default 'pending' check (hardware_works in ('pending', 'pass', 'fail')),
  software_works text not null default 'pending' check (software_works in ('pending', 'pass', 'fail')),
  serial_confirmed boolean not null default false,
  model_confirmed boolean not null default false,
  other_details_confirmed boolean not null default false,
  confirmed_serial text not null default '',
  confirmed_model text not null default '',
  confirmed_other_details text not null default '',
  notes text not null default '',
  checked_by uuid references auth.users(id),
  checked_by_name text,
  checked_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index if not exists unit_setup_checks_unit_id_idx on public.unit_setup_checks (unit_id);
create index if not exists unit_setup_checks_project_id_idx on public.unit_setup_checks (project_id);
create index if not exists unit_setup_checks_checked_by_idx on public.unit_setup_checks (checked_by);

comment on table public.unit_setup_checks is
  'Stage 2 Setup Team results: software install, hardware/software tests, and detail double-checks. History is append-only.';

-- ── Stage 3: QA compliance ────────────────────────────────────────────────
create table if not exists public.qa_compliance_items (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  title text not null,
  notes text not null default '',
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists qa_compliance_items_project_id_idx on public.qa_compliance_items (project_id);

create table if not exists public.qa_compliance_checks (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.qa_compliance_items(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  tester_id uuid references auth.users(id),
  tester_email text,
  tester_name text,
  checked_at timestamptz not null default now(),
  result text not null check (result in ('pass', 'fail')),
  notes text,
  attempt_no integer,
  created_at timestamptz not null default now()
);

create index if not exists qa_compliance_checks_item_id_idx on public.qa_compliance_checks (item_id);
create index if not exists qa_compliance_checks_project_id_idx on public.qa_compliance_checks (project_id);
create index if not exists qa_compliance_checks_tester_id_idx on public.qa_compliance_checks (tester_id);

comment on table public.qa_compliance_items is
  'Stage 3 standards and procedures checklist for one client implementation';
comment on table public.qa_compliance_checks is
  'Stage 3 QA evaluations. UI labels stay Evaluator / Closed-Pending / What was done; stored result remains pass/fail.';

-- Seed default QA standards for existing implementations that have none.
insert into public.qa_compliance_items (project_id, title, notes, sort_order)
select p.id, v.title, v.notes, v.sort_order
from public.projects p
cross join (
  values
    (10, 'Unit list is complete', 'Every required hardware and software unit is listed with identifying details.'),
    (20, 'Serial numbers and models match', 'Setup Team double-check matches the Admin inventory.'),
    (30, 'Software installed on the correct hardware', 'Each unit has the intended software build.'),
    (40, 'Hardware and software tests passed', 'Units work after Setup Team testing.'),
    (50, 'Standards and procedures followed', 'Work complies with company setup standards and procedures.'),
    (60, 'Ready for Sales Implementation Instruction', 'QA confirms the client package can proceed to scheduling.')
) as v(sort_order, title, notes)
where not exists (
  select 1 from public.qa_compliance_items q where q.project_id = p.id
);

-- ── Stage 5: training evaluation per trainee ──────────────────────────────
create table if not exists public.training_evaluations (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  trainee_name text not null,
  trainee_role text not null default '',
  trainer_name text not null default '',
  evaluator_id uuid references auth.users(id),
  evaluator_name text,
  evaluated_at timestamptz not null default now(),
  topics text not null default '',
  result text not null check (result in ('pass', 'fail')),
  notes text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists training_evaluations_project_id_idx on public.training_evaluations (project_id);
create index if not exists training_evaluations_evaluator_id_idx on public.training_evaluations (evaluator_id);

comment on table public.training_evaluations is
  'Stage 5 training evaluation per trainee. Status Closed/Pending is stored as pass/fail.';

-- ── Stage 6: 7-day post-go-live monitoring ─────────────────────────────────
create table if not exists public.golive_monitors (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null unique references public.projects(id) on delete cascade,
  start_date date not null,
  recommended_days integer not null default 7 check (recommended_days = 7),
  status text not null default 'in_progress' check (status in ('in_progress', 'signed_off')),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists golive_monitors_created_by_idx on public.golive_monitors (created_by);

create table if not exists public.golive_days (
  id uuid primary key default gen_random_uuid(),
  monitor_id uuid not null references public.golive_monitors(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  day_number integer not null check (day_number between 1 and 7),
  monitor_date date not null,
  pos_transactions text not null default 'pending' check (pos_transactions in ('pending', 'ok', 'issue')),
  sales_payments text not null default 'pending' check (sales_payments in ('pending', 'ok', 'issue')),
  receipts text not null default 'pending' check (receipts in ('pending', 'ok', 'issue')),
  kds_dispatch text not null default 'pending' check (kds_dispatch in ('pending', 'ok', 'issue')),
  hq_sync text not null default 'pending' check (hq_sync in ('pending', 'ok', 'issue')),
  back_office text not null default 'pending' check (back_office in ('pending', 'ok', 'issue')),
  stability text not null default 'pending' check (stability in ('pending', 'ok', 'issue')),
  notes text not null default '',
  recorded_by uuid references auth.users(id),
  recorded_by_name text,
  updated_at timestamptz not null default now(),
  unique (monitor_id, day_number)
);

create index if not exists golive_days_monitor_id_idx on public.golive_days (monitor_id);
create index if not exists golive_days_project_id_idx on public.golive_days (project_id);
create index if not exists golive_days_recorded_by_idx on public.golive_days (recorded_by);

create table if not exists public.golive_issues (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  monitor_id uuid references public.golive_monitors(id) on delete set null,
  day_id uuid references public.golive_days(id) on delete set null,
  title text not null,
  description text not null default '',
  hd_ticket text not null default '',
  status text not null default 'open' check (status in ('open', 'in_progress', 'resolved')),
  resolution text not null default '',
  reported_by uuid references auth.users(id),
  reported_by_name text,
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists golive_issues_project_id_idx on public.golive_issues (project_id);
create index if not exists golive_issues_monitor_id_idx on public.golive_issues (monitor_id);
create index if not exists golive_issues_day_id_idx on public.golive_issues (day_id);
create index if not exists golive_issues_reported_by_idx on public.golive_issues (reported_by);

create table if not exists public.golive_signoffs (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null unique references public.projects(id) on delete cascade,
  monitor_id uuid references public.golive_monitors(id) on delete set null,
  store_confirmer_name text not null,
  store_confirmer_role text not null default '',
  implementer_name text not null default '',
  signed_at timestamptz not null default now(),
  notes text not null default '',
  recorded_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index if not exists golive_signoffs_monitor_id_idx on public.golive_signoffs (monitor_id);
create index if not exists golive_signoffs_recorded_by_idx on public.golive_signoffs (recorded_by);

comment on table public.golive_monitors is
  'Stage 6 post-go-live monitoring window. Recommended duration is 7 calendar days.';
comment on table public.golive_days is
  'One row per monitoring day covering the nine post-go-live activities.';
comment on table public.golive_issues is
  'Issues found during post-go-live monitoring, coordinated with HD Support.';
comment on table public.golive_signoffs is
  'Store confirmation and implementation sign-off after monitoring.';

-- ── RLS ───────────────────────────────────────────────────────────────────
alter table public.client_units enable row level security;
alter table public.unit_setup_checks enable row level security;
alter table public.qa_compliance_items enable row level security;
alter table public.qa_compliance_checks enable row level security;
alter table public.training_evaluations enable row level security;
alter table public.golive_monitors enable row level security;
alter table public.golive_days enable row level security;
alter table public.golive_issues enable row level security;
alter table public.golive_signoffs enable row level security;

-- Stage 1 units
drop policy if exists client_units_select on public.client_units;
create policy client_units_select on public.client_units
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists client_units_insert on public.client_units;
create policy client_units_insert on public.client_units
  for insert to authenticated
  with check (public.is_admin() and public.can_view_project(project_id));

drop policy if exists client_units_update on public.client_units;
create policy client_units_update on public.client_units
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists client_units_delete on public.client_units;
create policy client_units_delete on public.client_units
  for delete to authenticated
  using (public.is_admin());

-- Stage 2 setup checks
drop policy if exists unit_setup_checks_select on public.unit_setup_checks;
create policy unit_setup_checks_select on public.unit_setup_checks
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists unit_setup_checks_insert on public.unit_setup_checks;
create policy unit_setup_checks_insert on public.unit_setup_checks
  for insert to authenticated
  with check (
    public.can_setup_units()
    and public.can_view_project(project_id)
    and (checked_by is null or checked_by = auth.uid())
  );

-- Stage 3 QA items and checks
drop policy if exists qa_compliance_items_select on public.qa_compliance_items;
create policy qa_compliance_items_select on public.qa_compliance_items
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists qa_compliance_items_write on public.qa_compliance_items;
create policy qa_compliance_items_write on public.qa_compliance_items
  for all to authenticated
  using (public.is_admin() or public.can_qa_compliance())
  with check (public.is_admin() or public.can_qa_compliance());

drop policy if exists qa_compliance_checks_select on public.qa_compliance_checks;
create policy qa_compliance_checks_select on public.qa_compliance_checks
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists qa_compliance_checks_insert on public.qa_compliance_checks;
create policy qa_compliance_checks_insert on public.qa_compliance_checks
  for insert to authenticated
  with check (
    public.can_qa_compliance()
    and public.can_view_project(project_id)
    and (tester_id is null or tester_id = auth.uid())
  );

-- Stage 5 training
drop policy if exists training_evaluations_select on public.training_evaluations;
create policy training_evaluations_select on public.training_evaluations
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists training_evaluations_insert on public.training_evaluations;
create policy training_evaluations_insert on public.training_evaluations
  for insert to authenticated
  with check (
    (public.can_monitor_golive() or public.can_execute_checklist() or public.is_project_assignee(project_id))
    and public.can_view_project(project_id)
    and (evaluator_id is null or evaluator_id = auth.uid())
  );

-- Stage 6 monitoring
drop policy if exists golive_monitors_select on public.golive_monitors;
create policy golive_monitors_select on public.golive_monitors
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists golive_monitors_insert on public.golive_monitors;
create policy golive_monitors_insert on public.golive_monitors
  for insert to authenticated
  with check (public.can_monitor_golive() and public.can_view_project(project_id));

drop policy if exists golive_monitors_update on public.golive_monitors;
create policy golive_monitors_update on public.golive_monitors
  for update to authenticated
  using (public.can_monitor_golive())
  with check (public.can_monitor_golive());

drop policy if exists golive_days_select on public.golive_days;
create policy golive_days_select on public.golive_days
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists golive_days_insert on public.golive_days;
create policy golive_days_insert on public.golive_days
  for insert to authenticated
  with check (public.can_monitor_golive() and public.can_view_project(project_id));

drop policy if exists golive_days_update on public.golive_days;
create policy golive_days_update on public.golive_days
  for update to authenticated
  using (public.can_monitor_golive())
  with check (public.can_monitor_golive());

drop policy if exists golive_issues_select on public.golive_issues;
create policy golive_issues_select on public.golive_issues
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists golive_issues_insert on public.golive_issues;
create policy golive_issues_insert on public.golive_issues
  for insert to authenticated
  with check (
    (public.can_monitor_golive() or public.can_hd_support())
    and public.can_view_project(project_id)
  );

drop policy if exists golive_issues_update on public.golive_issues;
create policy golive_issues_update on public.golive_issues
  for update to authenticated
  using (public.can_monitor_golive() or public.can_hd_support())
  with check (public.can_monitor_golive() or public.can_hd_support());

drop policy if exists golive_signoffs_select on public.golive_signoffs;
create policy golive_signoffs_select on public.golive_signoffs
  for select to authenticated
  using (public.can_view_project(project_id));

drop policy if exists golive_signoffs_insert on public.golive_signoffs;
create policy golive_signoffs_insert on public.golive_signoffs
  for insert to authenticated
  with check (public.can_monitor_golive() and public.can_view_project(project_id));

drop policy if exists golive_signoffs_update on public.golive_signoffs;
create policy golive_signoffs_update on public.golive_signoffs
  for update to authenticated
  using (public.can_monitor_golive())
  with check (public.can_monitor_golive());

-- Fix known issue: evaluations failed unless Super Admin or a member of the
-- checklist group. Existing checklist has no group. Stage 3 needs QA Checker
-- plus Admin / Super Admin. Also allow viewing for anyone who can see the project.
drop policy if exists task_qa_checks_select_access on public.task_qa_checks;
create policy task_qa_checks_select_access on public.task_qa_checks
  for select to authenticated
  using (
    exists (
      select 1
      from public.tasks t
      where t.id = task_qa_checks.task_id
        and public.can_view_project(t.project_id)
    )
  );

drop policy if exists task_qa_checks_insert_access on public.task_qa_checks;
create policy task_qa_checks_insert_access on public.task_qa_checks
  for insert to authenticated
  with check (
    exists (
      select 1
      from public.tasks t
      join public.projects p on p.id = t.project_id
      where t.id = task_qa_checks.task_id
        and (
          public.is_admin()
          or public.can_qa_compliance()
          or public.in_group(p.group_id)
        )
    )
  );

-- Grants for Data API
grant select, insert, update, delete on public.client_units to authenticated;
grant select, insert, update, delete on public.unit_setup_checks to authenticated;
grant select, insert, update, delete on public.qa_compliance_items to authenticated;
grant select, insert, update, delete on public.qa_compliance_checks to authenticated;
grant select, insert, update, delete on public.training_evaluations to authenticated;
grant select, insert, update, delete on public.golive_monitors to authenticated;
grant select, insert, update, delete on public.golive_days to authenticated;
grant select, insert, update, delete on public.golive_issues to authenticated;
grant select, insert, update, delete on public.golive_signoffs to authenticated;

commit;
