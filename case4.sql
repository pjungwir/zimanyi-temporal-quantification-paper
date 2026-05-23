-- Case 4 of Section 4: All three tables are temporal.
--
--   A   ├──────────E,D──────────┤
--   C1     ├──D,PR1──┤
--   C2          ├──D,PR2──┤
--   W1        ├──E,PR1──┤
--   W2          ├──E,PR2──┤
--
-- For our specific data:
--   A   E,D    [2020-01-01, 2020-12-01)
--   C1  D,PR1  [2020-02-01, 2020-07-01)
--   C2  D,PR2  [2020-04-01, 2020-09-01)
--   W1  E,PR1  [2020-03-01, 2020-08-01)
--   W2  E,PR2  [2020-04-01, 2020-10-01)
--
-- Sub-periods (within A) statuses, where the question is "for every project
-- P that D controls during this sub-period, does there exist a single
-- WorksOn row covering the entire sub-period for E,P?"
--   [01-01, 02-01)  C={} (D controls nothing here)                  ✓ (vacuous)
--   [02-01, 03-01)  C={PR1}, but no W covers (W1 starts 03-01)       ×
--   [03-01, 04-01)  C={PR1}, W1 covers PR1                          ✓
--   [04-01, 07-01)  C={PR1,PR2}, W1 covers PR1, W2 covers PR2       ✓
--   [07-01, 09-01)  C={PR2}, W2 covers PR2                          ✓
--   [09-01, 12-01)  C={}                                            ✓ (vacuous)
-- Coalesced result: [01-01, 02-01) and [03-01, 12-01).

\set ON_ERROR_STOP on
\pset null '<NULL>'

BEGIN;

TRUNCATE Affiliation, Controls, Salary, WorksOn, Employee;

INSERT INTO Employee(SSN, FirstName, LastName, BirthDate, Address)
VALUES ('111111111', 'Eve', 'Example', DATE '1980-01-01', 'Bruxelles');

INSERT INTO Affiliation(SSN, DNumber, FromDate, ToDate) VALUES
    ('111111111', 'D1', DATE '2020-01-01', DATE '2020-12-01');

INSERT INTO Controls(PNumber, DNumber, FromDate, ToDate) VALUES
    ('PR1', 'D1', DATE '2020-02-01', DATE '2020-07-01'),
    ('PR2', 'D1', DATE '2020-04-01', DATE '2020-09-01');

INSERT INTO WorksOn(SSN, PNumber, FromDate, ToDate) VALUES
    ('111111111', 'PR1', DATE '2020-03-01', DATE '2020-08-01'),
    ('111111111', 'PR2', DATE '2020-04-01', DATE '2020-10-01');

DROP VIEW IF EXISTS TempUnivC4     CASCADE;
DROP VIEW IF EXISTS ProjPeriodsC4  CASCADE;
DROP VIEW IF EXISTS ProjChangesC4  CASCADE;
DROP VIEW IF EXISTS Aff_Cont_WO    CASCADE;
DROP VIEW IF EXISTS Aff_Cont       CASCADE;

CREATE VIEW Aff_Cont(SSN, DNumber, PNumber, FromDate, ToDate) AS
SELECT DISTINCT A.SSN, A.DNumber, C.PNumber,
       maxDate(A.FromDate, C.FromDate),
       minDate(A.ToDate,   C.ToDate)
FROM Affiliation A, Controls C
WHERE A.DNumber = C.DNumber
  AND maxDate(A.FromDate, C.FromDate) < minDate(A.ToDate, C.ToDate);

CREATE VIEW Aff_Cont_WO(SSN, DNumber, PNumber, FromDate, ToDate) AS
SELECT DISTINCT A.SSN, A.DNumber, W.PNumber,
       maxDate(A.FromDate, W.FromDate),
       minDate(A.ToDate,   W.ToDate)
FROM Aff_Cont A, WorksOn W
WHERE A.PNumber = W.PNumber AND A.SSN = W.SSN
  AND maxDate(A.FromDate, W.FromDate) < minDate(A.ToDate, W.ToDate);

CREATE VIEW ProjChangesC4(SSN, DNumber, Day) AS
SELECT DISTINCT SSN, DNumber, FromDate FROM Aff_Cont
UNION
SELECT DISTINCT SSN, DNumber, ToDate   FROM Aff_Cont
UNION
SELECT DISTINCT SSN, DNumber, FromDate FROM Aff_Cont_WO
UNION
SELECT DISTINCT SSN, DNumber, ToDate   FROM Aff_Cont_WO
UNION
SELECT SSN, DNumber, FromDate FROM Affiliation
UNION
SELECT SSN, DNumber, ToDate   FROM Affiliation;

CREATE VIEW ProjPeriodsC4(SSN, DNumber, FromDate, ToDate) AS
SELECT P1.SSN, P1.DNumber, P1.Day, P2.Day
FROM ProjChangesC4 P1, ProjChangesC4 P2
WHERE P1.SSN = P2.SSN AND P1.DNumber = P2.DNumber
  AND P1.Day < P2.Day
  AND NOT EXISTS (
    SELECT * FROM ProjChangesC4 P3
    WHERE P1.SSN = P3.SSN AND P1.DNumber = P3.DNumber
      AND P1.Day < P3.Day AND P3.Day < P2.Day
  );

CREATE VIEW TempUnivC4(SSN, FromDate, ToDate) AS
SELECT DISTINCT P.SSN, P.FromDate, P.ToDate
FROM ProjPeriodsC4 P
WHERE NOT EXISTS (
    SELECT * FROM Controls C
    WHERE P.DNumber = C.DNumber
      AND C.FromDate <= P.FromDate AND P.ToDate <= C.ToDate
      AND NOT EXISTS (
        SELECT * FROM WorksOn W
        WHERE C.PNumber = W.PNumber AND P.SSN = W.SSN
          AND W.FromDate <= P.FromDate
          AND P.ToDate <= W.ToDate
      )
);

DROP VIEW IF EXISTS CoalescedC4 CASCADE;
CREATE VIEW CoalescedC4(SSN, FromDate, ToDate) AS
SELECT DISTINCT F.SSN, F.FromDate, L.ToDate
FROM TempUnivC4 F, TempUnivC4 L
WHERE F.FromDate < L.ToDate
  AND F.SSN = L.SSN
  AND NOT EXISTS (
    SELECT * FROM TempUnivC4 M
    WHERE M.SSN = F.SSN
      AND F.FromDate < M.FromDate AND M.FromDate <= L.ToDate
      AND NOT EXISTS (
        SELECT * FROM TempUnivC4 M1
        WHERE M1.SSN = F.SSN
          AND M1.FromDate < M.FromDate
          AND M.FromDate <= M1.ToDate
      )
  )
  AND NOT EXISTS (
    SELECT * FROM TempUnivC4 M2
    WHERE M2.SSN = F.SSN
      AND ( (M2.FromDate < F.FromDate AND F.FromDate <= M2.ToDate)
         OR (M2.FromDate <= L.ToDate AND L.ToDate < M2.ToDate) )
  );

CREATE TEMP TABLE expected_c4 (SSN CHAR(9), FromDate DATE, ToDate DATE);
INSERT INTO expected_c4 VALUES
    ('111111111', DATE '2020-01-01', DATE '2020-02-01'),
    ('111111111', DATE '2020-03-01', DATE '2020-12-01');

CREATE TEMP TABLE actual_c4 AS SELECT * FROM CoalescedC4;

\echo '--- Case 4 ---'
\echo 'Inputs (Affiliation):'
SELECT * FROM Affiliation;
\echo 'Inputs (Controls):'
SELECT * FROM Controls ORDER BY FromDate;
\echo 'Inputs (WorksOn):'
SELECT * FROM WorksOn ORDER BY FromDate;
\echo 'Aff_Cont:'
SELECT * FROM Aff_Cont ORDER BY FromDate;
\echo 'Aff_Cont_WO:'
SELECT * FROM Aff_Cont_WO ORDER BY FromDate;
\echo 'ProjPeriodsC4:'
SELECT * FROM ProjPeriodsC4 ORDER BY SSN, FromDate;
\echo 'TempUnivC4 (raw):'
SELECT * FROM TempUnivC4 ORDER BY SSN, FromDate;
\echo 'Actual coalesced result:'
SELECT * FROM actual_c4 ORDER BY SSN, FromDate;
\echo 'Expected:'
SELECT * FROM expected_c4 ORDER BY SSN, FromDate;
\echo 'Verdict:'
SELECT CASE
    WHEN (SELECT count(*) FROM (
              (SELECT * FROM expected_c4) EXCEPT
              (SELECT * FROM actual_c4)
          ) d) = 0
     AND (SELECT count(*) FROM (
              (SELECT * FROM actual_c4) EXCEPT
              (SELECT * FROM expected_c4)
          ) d) = 0
    THEN 'PASS — Case 4 matches the paper for this input'
    ELSE 'FAIL — Case 4 does NOT match the paper for this input'
END AS verdict;

ROLLBACK;
