# Checklist Hub six-stage design

This note records the design choices used in the six-stage rebuild. SQL in `supabase/migrations/` is **not** applied to the live project.

## Process order

1. Hardware & Software — Admin lists units
2. Setup — Setup Team installs, tests, and double-checks details
3. QA — QA Checker records compliance
4. Instructions — Sales Travel Order / Client Itinerary, including delivery and implementation schedule
5. Implementation — store setup, Done/Pending checklist, training evaluation
6. Post-Go-Live — 7 calendar days of monitoring, HD Support issues, store sign-off

Existing checklist **Tuan Tuan Greenhills — POS** and its 34 items stay on stage 5 (`public.tasks`). Nothing is deleted.

## Stage 1 unit fields

Each unit is one row in `client_units`:

- `kind`: hardware or software
- `unit_type`: POS Server, Cashier POS, Ordering POS, Printer, Switch Hub, KDS, Dispatch, or Other
- `unit_name`, `serial_number`, `model`, `brand`, `asset_tag`
- `hostname`, `ip_address`, `mac_address`
- `software_name`, `software_version`
- `station`, `location`, `other_details`, `notes`

Admin and Super Admin write the list. Other signed-in stage owners can read it.

## Stage 2 Setup Team recording

Each save appends a `unit_setup_checks` row:

- software installed yes/no and installed version
- hardware works / software works: pending, pass, or fail
- serial, model, and other details confirmed, with the values the Setup Team actually saw
- notes, checker name, timestamp

The latest row is the current result. Earlier rows stay as history.

## Stage 3 QA compliance

QA uses a standards checklist (`qa_compliance_items`) plus evaluations (`qa_compliance_checks`).

The evaluation form keeps the existing labels:

- Evaluator
- Status Closed / Pending
- notes labeled **What was done**

Stored `result` values stay `pass` / `fail`.

QA Checker, Admin, and Super Admin can record compliance. The same rule is applied to existing `task_qa_checks`, including checklists with no group.

Default standards are seeded for implementations that have none: complete unit list, matching serials/models, software on the correct hardware, tests passed, standards followed, ready for Sales instruction.

## Stage 5 training evaluation

One row per trainee in `training_evaluations`:

- trainee name and role
- trainer / Evaluator
- date
- topics covered
- Status Closed / Pending (stored `pass` / `fail`)
- notes labeled **What was done**

The existing implementation checklist remains the Done / Pending list for store setup and training tasks.

## Stage 6 seven-day monitoring

- One `golive_monitors` window per implementation, start date plus 7 calendar days
- One `golive_days` row per day (1–7) with the nine activities:
  1. Monitor actual POS transactions and operations
  2. Validate sales, payments, discounts, and settlements
  3. Check receipt printing and transaction accuracy
  4. Monitor KDS and Dispatch operations
  5. Verify POS-to-HQ synchronization
  6. Validate Back Office reports
  7. Monitor system stability and performance
  8. Document issues, coordinate with HD Support, and track resolutions
  9. Obtain store confirmation and implementation sign-off
- Activities 1–7 are recorded per day as pending / ok / issue
- Activity 8 is `golive_issues` with HD ticket, status open / in progress / resolved, and resolution
- Activity 9 is `golive_signoffs` with store confirmer name and role, implementer, date, and notes

## Ambiguous owners

- Stage 1 **Admin** means Admin and Super Admin roles, not a group.
- Stage 6 has no named owner. Default: Implementation Team records daily monitoring and sign-off; Helpdesk Support updates issue coordination; Admin and Super Admin can do both.
- Instructions stay editable by Sales (create capability) and Admin / Super Admin. Other stage owners can open the form to read the schedule.

## Maintenance

Admin and Super Admin get a Maintenance area with Hardware, Software, Users, and Roles.

- Hardware uses `setup_hardware`, a reusable master seeded with POS Server, Cashier POS, Ordering POS, Printer, Switch Hub, KDS, and Dispatch. Stage 1 picks from this list and still keeps the original unit types, including Other.
- Software reuses `setup_software`. Existing records are unchanged.
- Users reuses the existing Users list. Super Admin still changes Admin/User roles and activate/deactivate. Admin can view accounts.
- Roles shows Super Admin, Admin, and User, plus groups as team roles. Super Admin protections stay: Super Admin accounts cannot be demoted in the UI, and only Super Admin can activate or deactivate.

The hardware master migration is `supabase/migrations/20261225153000_maintenance_hardware_master.sql` and is not applied by this change.

## Add Ons and assignee display names

The Implementation Instruction form includes **Add Ons (for HQ please provide client email address)**. That value is stored in `implementation_instructions.add_ons`.

Assignee chips show a person's name or email. Roles that cannot read other users' profiles resolve those labels through `assignee_display_names()`, which returns only `user_id`, `full_name`, and `email` for assignments on implementations the caller can already view. Profile SELECT stays limited; gender, birthday, and other private profile fields are not exposed.

The SQL for both is `supabase/migrations/20261225170000_instruction_addons_assignee_names.sql` and is not applied by this change.

## Exclusive implementation tags

One implementation is the parent. On New implementation and on the saved implementation record, the user can tag:

1. Hardware and software listed for that client
2. One Setup for that implementation
3. One QA
4. One Linked Implementation Instruction

People assigned to do the work stay separate from those tags. Setup, QA, and the instruction may stay Not assigned and can be tagged later. Stages 5 and 6 stay on the same implementation and are not separate tags.

Once a unit, Setup, QA, or instruction is tagged to one implementation, it cannot be assigned to another. The blocked row stays visible, dimmed, and disabled, with the pill **Already assigned**, and a message that names the implementation that owns it. Unassign is not part of this change.

The SQL is `supabase/migrations/20261225180000_implementation_exclusive_tags.sql` and is not applied by this change. Existing implementations, units, and instructions are preserved. Live data currently has no instruction linked to more than one implementation.

## Dark and light mode

Checklist Hub keeps the current dark look as dark mode and adds a light mode. A visible control on the sign-in screen and in the header switches between them. The choice is stored in the browser. This does not change the database.

## Until the migration is applied

The rebuilt page still runs against the current live schema. New stage tables that are missing show an empty state and a note that the SQL migration must be applied. Existing sign-in, remarks, assign, audit, setup, groups, users, and pending approval keep using the current tables.

Until `20261225170000_instruction_addons_assignee_names.sql` is applied:

- The Add Ons field is visible, but saving a non-empty Add Ons value needs the new column.
- A signed-in user can still see their own name or email on an assignee chip.
- Names for other assignees, for roles that cannot read other profiles, need `assignee_display_names()`.

Until `20261225180000_implementation_exclusive_tags.sql` is applied:

- Existing units stay tagged to their current implementation.
- Setup and QA tag pickers show that the exclusive-tags migration is needed.
- Instruction exclusivity is enforced in the UI. The database unique link and retag triggers start after the migration is applied.
