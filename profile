Tenure v1: Worker Profile
Dec 5, 2026 · @Gana
Tenure v1 is a two-week build: a Worker Profile that shows what a persistent agent can do, what it knows, what it learned, and whether it is getting better.
The ask
I run a persistent, always-on agent with dreaming. Its memory lives in Postgres, and its learning is invisible today. I want a simple tool that answers four questions about it, the way you'd review a new hire:
1.  What can it do?
2.  What does it know so far?
3.  What did it learn recently, and from where?
4.  Is it getting better?
It should be open source, quick to build, and demo-ready for LinkedIn.
What to build
The Worker Profile: four screens, one per question.
Screen
Shows
Answers
Capabilities
Skills, tools, schedules and permissions in plain English, in three columns: acts alone, asks first, watches only
What can it do?
Understanding map
Memory as cards grouped by kind (rules, facts, people, current work), each with its source, when it was learned and last used, and its token cost; Verify, Edit and Archive buttons
What does it know?
Learning feed
Each run or dream as one entry: a short summary, the raw diff, what caused it, and a Revert button
What did it learn, and from where?
Progress
Success rate per task type over time, with a marker at each model upgrade
Is it getting better?
Progress is the screen that matters most: it shows whether learning actually helped, not just that memory grew.
How it works
Everything comes from Postgres: three new tables and one trigger. No client library is needed.
Table
Filled by
Holds
memory_history
A trigger on the memory table
Every insert, update and delete, with before and after values, what caused it, and when
runs
The agent: a row when each run starts, the outcome once it is known
Run id, task type, model id and outcome
memory_usage
The context loader
Which memories were loaded into each run
-- Assumes the agent's memory table is called memory, with a bigint id. Adjust to match.

create table runs (
  run_id      text primary key,
  task_type   text not null,
  model_id    text,                       -- marks model upgrades on the Progress chart
  outcome     text check (outcome in ('approved', 'edited', 'rejected')),  -- null until known
  started_at  timestamptz not null default now()
);

create table memory_history (
  id          bigserial primary key,
  memory_id   bigint not null,
  op          text not null,              -- insert, update, delete
  before      jsonb,
  after       jsonb,
  cause       text not null,              -- run, dream, human, rollback
  change_id   text not null,              -- the run id or dream id
  changed_at  timestamptz not null default now()
);

create table memory_usage (
  run_id      text not null references runs (run_id),
  memory_id   bigint not null,
  primary key (run_id, memory_id)
);

create table change_summaries (
  change_id   text primary key,
  summary     text not null,
  created_at  timestamptz not null default now()
);

create index on memory_history (change_id, id);               -- Learning feed, reverts
create index on memory_history (memory_id, changed_at desc);  -- blame per card
create index on memory_usage (memory_id);                     -- last used, unused

create function log_memory_change() returns trigger as $$
begin
  insert into memory_history (memory_id, op, before, after, cause, change_id)
  values (
    case when tg_op = 'DELETE' then old.id else new.id end,
    lower(tg_op),
    case when tg_op <> 'INSERT' then to_jsonb(old) end,
    case when tg_op <> 'DELETE' then to_jsonb(new) end,
    coalesce(nullif(current_setting('tenure.cause', true), ''), 'unknown'),
    coalesce(nullif(current_setting('tenure.change_id', true), ''), 'unknown')
  );
  return null;
end;
$$ language plpgsql;

create trigger memory_audit
after insert or update or delete on memory
for each row execute function log_memory_change();
The agent tags each run or dream at the start of its transaction:
begin;
set local tenure.cause = 'run';          -- or 'dream', 'human' or 'rollback'
set local tenure.change_id = 'run_0142';
-- the agent's memory writes for this run
commit;
• Run lifecycle: insert the runs row when a run starts, with no outcome, then set the outcome when a person approves, edits or rejects. memory_usage rows need that run row to exist first.
• Diff and blame are queries on memory_history, grouped by change_id.
• Revert applies one change's before values in reverse order, in a single transaction tagged as rollback. First check whether any affected memory has a newer change, and warn before overwriting it. If memory.id is generated always as identity, re-inserting deleted rows needs overriding system value.
• Multiple transactions per run: set local lasts one transaction, so set the tags in each one.
• Human edits from the UI go through the same path, tagged as human, and are applied between runs.
• Summaries: a cheap model writes one line per change, cached in change_summaries. The raw diff stays one click away.
• Capabilities reads skills, tools, schedules and permissions from wherever the agent defines them, config files or tables. It needs no history in v1.
• Memory columns: the Understanding map needs kind, source, verified and archived on the memory table; add any that are missing with alter table. Token cost is estimated on the fly as length divided by 4.
• Rust (optional): a small service that reads memory_history, groups changes and serves the UI. Otherwise Python or TypeScript.
Outcome labels
Progress only works if every run gets an outcome. Define them in week 1:
• Approved: sent or applied without changes
• Edited: a person changed it before it went out
• Rejected: discarded, or redone by a person
Not in v1
These wait until 30 days of real use show they are needed: statistical lift per lesson, testing dreams before they go live, trust scoring for untrusted sources, and automatic autonomy levels.
Plan
