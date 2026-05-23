-- Case 3 of Section 4: Only Affiliation and WorksOn are temporal.
--
--   A   ├──────────E,D──────────┤
--   W1     ├──E,PR1──┤          Controls(D,PR1) non-temporal
--   W2          ├──E,PR2──┤      Controls(D,PR2) non-temporal
--
-- For our specific data:
--   A   E,D     [2020-01-01, 2020-09-01)
--   W1  E,PR1   [2020-02-01, 2020-07-01)
--   W2  E,PR2   [2020-04-01, 2020-08-01)
--   Controls: (PR1,D) and (PR2,D), non-temporal
--
-- Sub-periods (within A) statuses:
--   [01-01, 02-01)  C={PR1,PR2}, W={}             ×
--   [02-01, 04-01)  C={PR1,PR2}, W={PR1}          ×
--   [04-01, 07-01)  C={PR1,PR2}, W={PR1,PR2}     ✓
--   [07-01, 08-01)  C={PR1,PR2}, W={PR2}          ×
--   [08-01, 09-01)  C={PR1,PR2}, W={}             ×
-- Coalesced result: [04-01, 07-01).

\set ON_ERROR_STOP on
\pset null '<NULL>'

BEGIN;

TRUNCATE Affiliation, Controls, Salary, WorksOn, Employee;

INSERT INTO Employee(SSN, FirstName, LastName, BirthDate, Address)
VALUES ('111111111', 'Eve', 'Example', DATE '1980-01-01', 'Bruxelles');

INSERT INTO Affiliation(SSN, DNumber, FromDate, ToDate) VALUES
    ('111111111', 'D1', DATE '2020-01-01', DATE '2020-09-01');

INSERT INTO Controls(PNumber, DNumber, FromDate, ToDate) VALUES
    ('PR1', 'D1', DATE '0001-01-01', DATE '3000-01-01'),
    ('PR2', 'D1', DATE '0001-01-01', DATE '3000-01-01');

INSERT INTO WorksOn(SSN, PNumber, FromDate, ToDate) VALUES
    ('111111111', 'PR1', DATE '2020-02-01', DATE '2020-07-01'),
    ('111111111', 'PR2', DATE '2020-04-01', DATE '2020-08-01');

DROP VIEW IF EXISTS TempUnivC3     CASCADE;
DROP VIEW IF EXISTS ProjPeriodsC3  CASCADE;
DROP VIEW IF EXISTS ProjChangesC3  CASCADE;
DROP VIEW IF EXISTS Aff_WO         CASCADE;

CREATE VIEW Aff_WO(SSN, DNumber, FromDate, ToDate) AS
SELECT DISTINCT A.SSN, A.DNumber,
       maxDate(A.FromDate, W.FromDate),
       minDate(A.ToDate,   W.ToDate)
FROM Affiliation A, WorksOn W
WHERE A.SSN = W.SSN
  AND maxDate(A.FromDate, W.FromDate) < minDate(A.ToDate, W.ToDate);

CREATE VIEW ProjChangesC3(SSN, DNumber, Day) AS
SELECT DISTINCT SSN, DNumber, FromDate FROM Aff_WO
UNION
SELECT DISTINCT SSN, DNumber, ToDate   FROM Aff_WO
UNION
SELECT SSN, DNumber, FromDate FROM Affiliation
UNION
SELECT SSN, DNumber, ToDate   FROM Affiliation;

CREATE VIEW ProjPeriodsC3(SSN, DNumber, FromDate, ToDate) AS
SELECT P1.SSN, P1.DNumber, P1.Day, P2.Day
FROM ProjChangesC3 P1, ProjChangesC3 P2
WHERE P1.SSN = P2.SSN
  AND P1.DNumber = P2.DNumber
  AND P1.Day < P2.Day
  AND NOT EXISTS (
    SELECT * FROM ProjChangesC3 P3
    WHERE P1.SSN = P3.SSN
      AND P1.DNumber = P3.DNumber
      AND P1.Day < P3.Day AND P3.Day < P2.Day
  );

CREATE VIEW TempUnivC3(SSN, FromDate, ToDate) AS
SELECT DISTINCT P.SSN, P.FromDate, P.ToDate
FROM ProjPeriodsC3 P
WHERE NOT EXISTS (
    SELECT * FROM Controls C
    WHERE P.DNumber = C.DNumber
      AND NOT EXISTS (
        SELECT * FROM WorksOn W
        WHERE C.PNumber = W.PNumber AND P.SSN = W.SSN
          AND W.FromDate <= P.FromDate
          AND P.ToDate <= W.ToDate
      )
);

DROP VIEW IF EXISTS CoalescedC3 CASCADE;
CREATE VIEW CoalescedC3(SSN, FromDate, ToDate) AS
SELECT DISTINCT F.SSN, F.FromDate, L.ToDate
FROM TempUnivC3 F, TempUnivC3 L
WHERE F.FromDate < L.ToDate
  AND F.SSN = L.SSN
  AND NOT EXISTS (
    SELECT * FROM TempUnivC3 M
    WHERE M.SSN = F.SSN
      AND F.FromDate < M.FromDate AND M.FromDate <= L.ToDate
      AND NOT EXISTS (
        SELECT * FROM TempUnivC3 M1
        WHERE M1.SSN = F.SSN
          AND M1.FromDate < M.FromDate
          AND M.FromDate <= M1.ToDate
      )
  )
  AND NOT EXISTS (
    SELECT * FROM TempUnivC3 M2
    WHERE M2.SSN = F.SSN
      AND ( (M2.FromDate < F.FromDate AND F.FromDate <= M2.ToDate)
         OR (M2.FromDate <= L.ToDate AND L.ToDate < M2.ToDate) )
  );

CREATE TEMP TABLE expected_c3 (SSN CHAR(9), FromDate DATE, ToDate DATE);
INSERT INTO expected_c3 VALUES
    ('111111111', DATE '2020-04-01', DATE '2020-07-01');

CREATE TEMP TABLE actual_c3 AS SELECT * FROM CoalescedC3;

\echo '--- Case 3 ---'
\echo 'Inputs (Affiliation):'
SELECT * FROM Affiliation;
\echo 'Inputs (WorksOn):'
SELECT * FROM WorksOn ORDER BY FromDate;
\echo 'Aff_WO:'
SELECT * FROM Aff_WO ORDER BY FromDate;
\echo 'ProjPeriodsC3:'
SELECT * FROM ProjPeriodsC3 ORDER BY SSN, FromDate;
\echo 'TempUnivC3 (raw):'
SELECT * FROM TempUnivC3 ORDER BY SSN, FromDate;
\echo 'Actual coalesced result:'
SELECT * FROM actual_c3 ORDER BY SSN, FromDate;
\echo 'Expected:'
SELECT * FROM expected_c3 ORDER BY SSN, FromDate;
\echo 'Verdict:'
SELECT CASE
    WHEN (SELECT count(*) FROM (
              (SELECT * FROM expected_c3) EXCEPT
              (SELECT * FROM actual_c3)
          ) d) = 0
     AND (SELECT count(*) FROM (
              (SELECT * FROM actual_c3) EXCEPT
              (SELECT * FROM expected_c3)
          ) d) = 0
    THEN 'PASS — Case 3 matches the paper for this input'
    ELSE 'FAIL — Case 3 does NOT match the paper for this input'
END AS verdict;

ROLLBACK;
