-- Case 2 of Section 4: Only Controls and WorksOn are temporal.
--
--   C1  ├─D,PR1─┤
--   C2       ├──D,PR2──┤
--   W1  ├─E,PR1─┤             Affiliation(E,D) non-temporal
--   W2       ├──E,PR2──┤
--
-- Universal-quantifier question: same as Case 1, but now control and
-- work intervals partition time into sub-periods.
--
-- For our specific data:
--   C1  PR1 [2020-01-01, 2020-06-01)
--   C2  PR2 [2020-03-01, 2020-09-01)
--   W1  PR1 [2020-02-01, 2020-07-01)
--   W2  PR2 [2020-04-01, 2020-08-01)
--
-- The sub-period statuses (E in every controlled project?) are:
--   [01-01, 02-01)  C={PR1}, W={}             ×
--   [02-01, 03-01)  C={PR1}, W={PR1}          ✓
--   [03-01, 04-01)  C={PR1,PR2}, W={PR1}      × (missing PR2)
--   [04-01, 06-01)  C={PR1,PR2}, W={PR1,PR2}  ✓
--   [06-01, 07-01)  C={PR2}, W={PR1,PR2}      ✓
--   [07-01, 08-01)  C={PR2}, W={PR2}          ✓
--   [08-01, 09-01)  C={PR2}, W={}             ×
-- Coalesced result: [02-01, 03-01) and [04-01, 08-01).

\set ON_ERROR_STOP on
\pset null '<NULL>'

BEGIN;

TRUNCATE Affiliation, Controls, Salary, WorksOn, Employee;

INSERT INTO Employee(SSN, FirstName, LastName, BirthDate, Address)
VALUES ('111111111', 'Eve', 'Example', DATE '1980-01-01', 'Bruxelles');

INSERT INTO Affiliation(SSN, DNumber, FromDate, ToDate) VALUES
    ('111111111', 'D1', DATE '0001-01-01', DATE '3000-01-01');

INSERT INTO Controls(PNumber, DNumber, FromDate, ToDate) VALUES
    ('PR1', 'D1', DATE '2020-01-01', DATE '2020-06-01'),
    ('PR2', 'D1', DATE '2020-03-01', DATE '2020-09-01');

INSERT INTO WorksOn(SSN, PNumber, FromDate, ToDate) VALUES
    ('111111111', 'PR1', DATE '2020-02-01', DATE '2020-07-01'),
    ('111111111', 'PR2', DATE '2020-04-01', DATE '2020-08-01');

-- Views from the paper (Case 2, first step).
DROP VIEW IF EXISTS TempUnivC2     CASCADE;
DROP VIEW IF EXISTS ProjPeriodsC2  CASCADE;
DROP VIEW IF EXISTS ProjChangesC2  CASCADE;

-- Note: the paper writes "SELECT DISTINCT SSN, FromDate FROM Affiliation A,
-- Controls C ..." which is ambiguous in standard SQL (both tables have
-- FromDate/ToDate).  Following the intent — these are the dates on which
-- a project starts/stops being controlled by the employee's department —
-- we use C.FromDate and C.ToDate.
CREATE VIEW ProjChangesC2(SSN, Day) AS
SELECT DISTINCT A.SSN, C.FromDate
  FROM Affiliation A, Controls C
  WHERE A.DNumber = C.DNumber
UNION
SELECT DISTINCT A.SSN, C.ToDate
  FROM Affiliation A, Controls C
  WHERE A.DNumber = C.DNumber
UNION
SELECT DISTINCT SSN, FromDate FROM WorksOn
UNION
SELECT SSN, ToDate FROM WorksOn;

CREATE VIEW ProjPeriodsC2(SSN, FromDate, ToDate) AS
SELECT P1.SSN, P1.Day, P2.Day
FROM ProjChangesC2 P1, ProjChangesC2 P2
WHERE P1.SSN = P2.SSN AND P1.Day < P2.Day
  AND NOT EXISTS (
    SELECT * FROM ProjChangesC2 P3
    WHERE P1.SSN = P3.SSN
      AND P1.Day < P3.Day AND P3.Day < P2.Day
  );

CREATE VIEW TempUnivC2(SSN, FromDate, ToDate) AS
SELECT DISTINCT P.SSN, P.FromDate, P.ToDate
FROM ProjPeriodsC2 P, Affiliation A
WHERE P.SSN = A.SSN
  AND NOT EXISTS (
    SELECT * FROM Controls C
    WHERE A.DNumber = C.DNumber
      AND C.FromDate <= P.FromDate AND P.ToDate <= C.ToDate
      AND NOT EXISTS (
        SELECT * FROM WorksOn W
        WHERE C.PNumber = W.PNumber AND P.SSN = W.SSN
          AND W.FromDate <= P.FromDate
          AND P.ToDate <= W.ToDate
      )
  );

-- Coalesce TempUnivC2.
DROP VIEW IF EXISTS CoalescedC2 CASCADE;
CREATE VIEW CoalescedC2(SSN, FromDate, ToDate) AS
SELECT DISTINCT F.SSN, F.FromDate, L.ToDate
FROM TempUnivC2 F, TempUnivC2 L
WHERE F.FromDate < L.ToDate
  AND F.SSN = L.SSN
  AND NOT EXISTS (
    SELECT * FROM TempUnivC2 M
    WHERE M.SSN = F.SSN
      AND F.FromDate < M.FromDate AND M.FromDate <= L.ToDate
      AND NOT EXISTS (
        SELECT * FROM TempUnivC2 M1
        WHERE M1.SSN = F.SSN
          AND M1.FromDate < M.FromDate
          AND M.FromDate <= M1.ToDate
      )
  )
  AND NOT EXISTS (
    SELECT * FROM TempUnivC2 M2
    WHERE M2.SSN = F.SSN
      AND ( (M2.FromDate < F.FromDate AND F.FromDate <= M2.ToDate)
         OR (M2.FromDate <= L.ToDate AND L.ToDate < M2.ToDate) )
  );

CREATE TEMP TABLE expected_c2 (SSN CHAR(9), FromDate DATE, ToDate DATE);
INSERT INTO expected_c2 VALUES
    ('111111111', DATE '2020-02-01', DATE '2020-03-01'),
    ('111111111', DATE '2020-04-01', DATE '2020-08-01');

CREATE TEMP TABLE actual_c2 AS SELECT * FROM CoalescedC2;

\echo '--- Case 2 ---'
\echo 'Inputs (Controls):'
SELECT * FROM Controls ORDER BY FromDate;
\echo 'Inputs (WorksOn):'
SELECT * FROM WorksOn ORDER BY FromDate;
\echo 'ProjPeriodsC2:'
SELECT * FROM ProjPeriodsC2 ORDER BY SSN, FromDate;
\echo 'TempUnivC2 (raw):'
SELECT * FROM TempUnivC2 ORDER BY SSN, FromDate;
\echo 'Actual coalesced result:'
SELECT * FROM actual_c2 ORDER BY SSN, FromDate;
\echo 'Expected:'
SELECT * FROM expected_c2 ORDER BY SSN, FromDate;
\echo 'Verdict:'
SELECT CASE
    WHEN (SELECT count(*) FROM (
              (SELECT * FROM expected_c2) EXCEPT
              (SELECT * FROM actual_c2)
          ) d) = 0
     AND (SELECT count(*) FROM (
              (SELECT * FROM actual_c2) EXCEPT
              (SELECT * FROM expected_c2)
          ) d) = 0
    THEN 'PASS — Case 2 matches the paper for this input'
    ELSE 'FAIL — Case 2 does NOT match the paper for this input'
END AS verdict;

ROLLBACK;
