# Home building planner

A single-page planner for building our house. Open `index.html` in any browser, no install needed.

- **Overview**: a blueprint drawing of the house that fills in as each construction phase finishes, plus budget, tasks and materials at a glance
- **Budget**: planned vs spent per category, and an expense ledger (₹)
- **Timeline**: construction phases on a Gantt chart, with a marker for today
- **Tasks**: to-dos with due dates and priority
- **Rooms & materials**: room sizes in sq.ft, flooring and paint, plus a materials list with costs
- **Project**: house name, budget, plot size, and backup/restore

## Database

Data lives in the Supabase project **homemaking** (Mumbai region). Each family member signs in with their own email and password.
The first person creates the house; others are invited by email from **Family & project** and join automatically when they sign up.
Row-level security means only members of a house can read or change its data. Changes show up live on everyone's screen.

The Supabase URL and publishable key in `index.html` are meant to be public; security comes from the database rules in `supabase/schema.sql`.

