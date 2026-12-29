-- Work Tracker — Seed Data (Cairo & Giza Home Care Pilot)
-- Safe to run after creating your first Senior Manager auth user in Supabase Auth.
-- Replace the manager UUID below with your real auth.users.id when bootstrapping production.

insert into public.teams (
  id, name, late_threshold_min, checkin_window_before_min,
  hq_exit_checkout_window_min, default_periodic_tracking,
  default_periodic_interval_min, low_battery_threshold_pct,
  location_retention_days, allow_visit_address_notes
)
values (
  '11111111-1111-1111-1111-111111111111',
  'Cairo & Giza Home Care',
  15, 60, 30, false, 15, 15, 90, true
)
on conflict (id) do nothing;

-- Default HQ in Maadi, Cairo with the owner-decided 500 m radius
insert into public.hq_locations (id, team_id, name, lat, lng, radius_m, wifi_ssids, active)
values (
  '22222222-2222-2222-2222-222222222222',
  '11111111-1111-1111-1111-111111111111',
  'Maadi Main HQ',
  29.9602,
  31.2569,
  500,
  array['HomeCare-HQ-5G', 'HomeCare-HQ'],
  true
)
on conflict (id) do nothing;

-- Default shift templates (editable in Manager Settings)
insert into public.shift_templates (id, team_id, name, start_time, end_time)
values
  ('33333333-3333-3333-3333-333333333301', '11111111-1111-1111-1111-111111111111', 'Morning', '08:00', '16:00'),
  ('33333333-3333-3333-3333-333333333302', '11111111-1111-1111-1111-111111111111', 'Evening', '16:00', '23:59'),
  ('33333333-3333-3333-3333-333333333303', '11111111-1111-1111-1111-111111111111', 'Night',   '00:00', '08:00')
on conflict (id) do nothing;
