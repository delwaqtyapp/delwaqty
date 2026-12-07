-- Acceptance proof for the numeric build path. This file exists to be applied
-- last: 1004 sorts between 000_baseline.sql and 215_*.sql in a filename walk, and
-- job 146305204308 is the before-picture (000, then 1004, then 215). It does
-- nothing, and it is deleted in the final commit of the PR that carries it.
select 'chain order proof' as proof, 1004 as number;
