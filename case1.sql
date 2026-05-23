-- Case 1 of Section 4: Only WorksOn is temporal.
--
-- Diagram from the paper:
--   W1     ├──E,P1──┤            Affiliation(E,D)  (non-temporal)
--   W2          ├──E,P2──┤        Controls(D,P1)    (non-temporal)
--   Result   ✕      ✓     ✕       Controls(D,P2)    (non-temporal)
--
-- Universal-quantifier question: "List the employees that work in all
-- projects controlled by the department to which they are affiliated."
--
-- The middle sub-period is the overlap of W1 and W2: E is in P1 and P2
-- simultaneously.  The other two sub-periods are × (one project missing).

\set ON_ERROR_STOP on
\pset null '<NULL>'

BEGIN;

TRUNCATE Affiliation, Controls, Salary, WorksOn, Employee;

INSERT INTO Employee(SSN, FirstName, LastName, BirthDate, Address)
VALUES ('111111111', 'Eve', 'Example', DATE '1980-01-01', 'Bruxelles');

-- Non-temporal rows get sentinel dates so the same schema can be reused.
INSERT INTO Affiliation(SSN, DNumber, FromDate, ToDate) VALUES
    ('111111111', 'D1', DATE '0001-01-01', DATE '3000-01-01');

INSERT INTO Controls(PNumber, DNumber, FromDate, ToDate) VALUES
    ('PR1', 'D1', DATE '0001-01-01', DATE '3000-01-01'),
    ('PR2', 'D1', DATE '0001-01-01', DATE '3000-01-01');

INSERT INTO WorksOn(SSN, PNumber, FromDate, ToDate) VALUES
    ('111111111', 'PR1', DATE '2020-01-01', DATE '2020-06-01'),
    ('111111111', 'PR2', DATE '2020-04-01', DATE '2020-08-01');

-- View from the paper (Case 1 first step).
DROP VIEW IF EXISTS TempUnivC1 CASCADE;
CREATE VIEW TempUnivC1(SSN, FromDate, ToDate) AS
SELECT DISTINCT W1.SSN, W1.FromDate, W2.ToDate
FROM WorksOn W1, WorksOn W2, Affiliation A
WHERE W1.SSN = W2.SSN AND W1.SSN = A.SSN
  AND W1.FromDate < W2.ToDate
  AND NOT EXISTS (
    SELECT * FROM Controls C
    WHERE A.DNumber = C.DNumber
      AND NOT EXISTS (
        SELECT * FROM WorksOn W
        WHERE C.PNumber = W.PNumber AND A.SSN = W.SSN
          AND W.FromDate <= W1.FromDate
          AND W2.ToDate <= W.ToDate
      )
  );

-- The second (and final) step: coalesce TempUnivC1 (Section 2.2).
DROP VIEW IF EXISTS CoalescedC1 CASCADE;
CREATE VIEW CoalescedC1(SSN, FromDate, ToDate) AS
SELECT DISTINCT F.SSN, F.FromDate, L.ToDate
FROM TempUnivC1 F, TempUnivC1 L
WHERE F.FromDate < L.ToDate
  AND F.SSN = L.SSN
  AND NOT EXISTS (
    SELECT * FROM TempUnivC1 M
    WHERE M.SSN = F.SSN
      AND F.FromDate < M.FromDate AND M.FromDate <= L.ToDate
      AND NOT EXISTS (
        SELECT * FROM TempUnivC1 M1
        WHERE M1.SSN = F.SSN
          AND M1.FromDate < M.FromDate
          AND M.FromDate <= M1.ToDate
      )
  )
  AND NOT EXISTS (
    SELECT * FROM TempUnivC1 M2
    WHERE M2.SSN = F.SSN
      AND ( (M2.FromDate < F.FromDate AND F.FromDate <= M2.ToDate)
         OR (M2.FromDate <= L.ToDate AND L.ToDate < M2.ToDate) )
  );

-- Expected universal-quantifier periods for this data:
--   E is in both PR1 and PR2 during [2020-04-01, 2020-06-01)
CREATE TEMP TABLE expected_c1 (SSN CHAR(9), FromDate DATE, ToDate DATE);
INSERT INTO expected_c1 VALUES
    ('111111111', DATE '2020-04-01', DATE '2020-06-01');

CREATE TEMP TABLE actual_c1 AS
    SELECT * FROM CoalescedC1;

\echo '--- Case 1 ---'
\echo 'Inputs:'
SELECT * FROM WorksOn ORDER BY FromDate;
\echo 'TempUnivC1 (raw, before coalescing):'
SELECT * FROM TempUnivC1 ORDER BY SSN, FromDate;
\echo 'Actual coalesced result:'
SELECT * FROM actual_c1 ORDER BY SSN, FromDate;
\echo 'Expected:'
SELECT * FROM expected_c1 ORDER BY SSN, FromDate;
\echo 'Verdict:'
SELECT CASE
    WHEN (SELECT count(*) FROM (
              (SELECT * FROM expected_c1) EXCEPT
              (SELECT * FROM actual_c1)
          ) d) = 0
     AND (SELECT count(*) FROM (
              (SELECT * FROM actual_c1) EXCEPT
              (SELECT * FROM expected_c1)
          ) d) = 0
    THEN 'PASS — Case 1 matches the paper for this input'
    ELSE 'FAIL — Case 1 does NOT match the paper for this input'
END AS verdict;

ROLLBACK;
