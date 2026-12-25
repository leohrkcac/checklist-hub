-- Checklist Hub: Add Ons on Implementation Instructions, and assignee display names.
-- DO NOT apply automatically. Review, then run against project kyluhrimaesmksqhtgpt only.
-- Existing instruction records, assignments, and profile rows are preserved.
-- Does not widen profiles SELECT. Ordinary users still cannot read other profiles'
-- private details (gender, birthday, role, active flag).

begin;

-- ── Stage 4: Add Ons line from the Sales Travel Order / Client Itinerary ──
alter table public.implementation_instructions
  add column if not exists add_ons text not null default '';

comment on column public.implementation_instructions.add_ons is
  'Add Ons (for HQ please provide client email address)';

-- ── Assignee chips: people who can view an implementation may see who is assigned ──
drop policy if exists project_assignees_select on public.project_assignees;
create policy project_assignees_select on public.project_assignees
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or public.is_admin()
    or public.can_assign_implementation()
    or public.can_view_project(project_id)
  );

-- Narrow lookup: display name/email only, and only for assignees on projects
-- the caller can already view. Does not return gender, birthday, role, or is_active.
create or replace function public.assignee_display_names()
returns table (
  user_id uuid,
  full_name text,
  email text
)
language sql
stable
security definer
set search_path = public
as $$
  select distinct
    p.user_id,
    coalesce(p.full_name, '') as full_name,
    coalesce(p.email, '') as email
  from public.project_assignees a
  join public.profiles p on p.user_id = a.user_id
  where (select auth.uid()) is not null
    and (
      a.user_id = (select auth.uid())
      or public.is_admin()
      or public.can_assign_implementation()
      or public.can_view_project(a.project_id)
    );
$$;

revoke all on function public.assignee_display_names() from public;
revoke all on function public.assignee_display_names() from anon;
grant execute on function public.assignee_display_names() to authenticated;

comment on function public.assignee_display_names() is
  'Returns assignee user_id, full_name, and email for assignments the caller can already see. Does not expose other profile fields.';

commit;
