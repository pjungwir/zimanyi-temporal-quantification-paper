# Zimányi 2006 — SQL Verification

This repository tests the SQL given in:

> Esteban Zimányi.  *Temporal Aggregates and Temporal Universal
> Quantification in Standard SQL.*  SIGMOD Record, Vol. 35, No. 2,
> June 2006, pages 16–21.
> <https://dl.acm.org/doi/epdf/10.1145/1147376.1147379>

## What the paper is about

SQL provides date and timestamp data types but nothing for *periods* of
validity.  A row like

| SSN       | DNumber | FromDate   | ToDate     |
|-----------|---------|------------|------------|
| 123456789 | D1      | 2002-01-01 | 2003-06-01 |

encodes "employee `123456789` was in department `D1` from January 1,
2002 up to (but not including) June 1, 2003."  The `FromDate` and
`ToDate` columns *look* like ordinary `DATE` columns to the engine, but
they carry a particular semantics that the SQL standard does not know
about.

Various proposals (TSQL2, SQL/Temporal, the Date–Darwen–Lorentzos
six-th-normal-form approach) have tried to give SQL native temporal
support, but none had made it into the standard at the time this
paper was written.  Even today, SQL:2011 doesn't give any direction
for the operations in this paper: temporal aggregates and universal
quantification. Practitioners are therefore stuck building such
queries by hand on top of plain SQL — which is hard.

The paper takes a practitioner's view and shows how to express two
families of temporal queries:

- **Section 3 — temporal aggregation.**  Things like "the maximum
  salary over time" or "the number of employees over time."  The
  recipe is a three-step process: build the periods on which the
  inputs are constant; aggregate over each period; coalesce
  value-equivalent adjacent or overlapping result rows.

- **Section 4 — temporal universal quantification.**  The running
  example is "list the employees that work in *all* projects
  controlled by the department to which they are affiliated."  Four
  cases arise from which of the involved tables (`Affiliation`,
  `Controls`, `WorksOn`) carry valid-time periods:

  1. only `WorksOn` is temporal
  2. only `Controls` and `WorksOn` are temporal
  3. only `Affiliation` and `WorksOn` are temporal
  4. all three are temporal

  Cases 2–4 follow the same three-step pattern as the aggregation
  queries (build periods, evaluate the quantifier on each, coalesce).
  Case 1 admits a two-step shortcut because the only time-varying
  table is `WorksOn`.

The paper's contribution is the SQL expressions themselves.  It does
not claim novelty for the techniques — it is a how-to for working
practitioners.  Section 2 (which the paper credits to Snodgrass's
*Developing Time-Oriented Database Applications in SQL*) supplies the
prerequisites: temporal join, temporal projection, and the coalescing
query that turns "value-equivalent rows whose periods touch or
overlap" into a single maximal row.

## What this repository does

For each of the four cases in Section 4, this repo:

1. defines the schema from Figure 1 (Section 2),
2. inserts sample data that mirrors the diagram the paper draws for
   that case,
3. builds the views from the paper verbatim,
4. coalesces the result using the Section 2.2 query, and
5. compares the actual coalesced output against the expected output
   computed by hand from the diagram, emitting PASS or FAIL.

## Files

| File           | Purpose                                              |
|----------------|------------------------------------------------------|
| `setup.sql`    | Schema (5 tables) + `minDate`/`maxDate` helpers.     |
| `case1.sql`    | Case 1: only `WorksOn` temporal.                     |
| `case2.sql`    | Case 2: `Controls` + `WorksOn` temporal.             |
| `case3.sql`    | Case 3: `Affiliation` + `WorksOn` temporal.          |
| `case4.sql`    | Case 4: all three tables temporal.                   |
| `run.sh`       | Driver: sources `.env`, runs setup, then each case.  |
| `.env`         | Postgres connection parameters (gitignored).         |

## Running it

```sh
./run.sh
```

`.env` must define `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, and
`PGPASSWORD`.  Each case file wraps its work in a `BEGIN; … ROLLBACK;`
so the database is left untouched.

## Findings

All four cases match the paper for the diagram-style sample inputs.

One small bug worth noting: Case 2's `ProjChangesC2` view as printed in
the paper reads

```sql
SELECT DISTINCT SSN, FromDate
FROM Affiliation A, Controls C
WHERE A.DNumber = C.DNumber
```

Both `Affiliation` and `Controls` supply `FromDate`/`ToDate`, so the
column reference is ambiguous in standard SQL and Postgres rejects it.
The obvious intent is the *control* dates (this view collects the days
on which a project starts or stops being controlled by the employee's
department), so `case2.sql` qualifies the reference to `C.FromDate` and
`C.ToDate`.
