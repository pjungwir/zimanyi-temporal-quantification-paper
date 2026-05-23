-- Schema from Section 2 of Zimanyi (2006)
-- Tables for "Temporal Aggregates and Temporal Universal Quantification in Standard SQL"

DROP TABLE IF EXISTS Affiliation CASCADE;
DROP TABLE IF EXISTS Controls    CASCADE;
DROP TABLE IF EXISTS Salary      CASCADE;
DROP TABLE IF EXISTS WorksOn     CASCADE;
DROP TABLE IF EXISTS Employee    CASCADE;

CREATE TABLE Employee (
    SSN       CHAR(9) PRIMARY KEY,
    FirstName VARCHAR(50),
    LastName  VARCHAR(50),
    BirthDate DATE,
    Address   VARCHAR(200)
);

-- For non-temporal cases (Cases 1, 2, 3 for some tables), we keep the
-- FromDate/ToDate columns but fill them with sentinel values
-- (FromDate='0001-01-01', ToDate='3000-01-01') so that any temporal
-- predicate involving them is trivially satisfied. This matches the
-- paper's convention that the sentinel '3000-01-01' denotes "currently
-- valid" rows.

CREATE TABLE Affiliation (
    SSN      CHAR(9)  NOT NULL,
    DNumber  VARCHAR(10) NOT NULL,
    FromDate DATE NOT NULL,
    ToDate   DATE NOT NULL,
    CHECK (FromDate < ToDate)
);

CREATE TABLE Controls (
    PNumber  VARCHAR(10) NOT NULL,
    DNumber  VARCHAR(10) NOT NULL,
    FromDate DATE NOT NULL,
    ToDate   DATE NOT NULL,
    CHECK (FromDate < ToDate)
);

CREATE TABLE Salary (
    SSN      CHAR(9) NOT NULL,
    Amount   NUMERIC(12, 2) NOT NULL,
    FromDate DATE NOT NULL,
    ToDate   DATE NOT NULL,
    CHECK (FromDate < ToDate)
);

CREATE TABLE WorksOn (
    SSN      CHAR(9) NOT NULL,
    PNumber  VARCHAR(10) NOT NULL,
    FromDate DATE NOT NULL,
    ToDate   DATE NOT NULL,
    CHECK (FromDate < ToDate)
);

-- The min/max helpers from Section 2.1
CREATE OR REPLACE FUNCTION minDate(one DATE, two DATE) RETURNS DATE AS $$
    SELECT CASE WHEN one < two THEN one ELSE two END;
$$ LANGUAGE SQL IMMUTABLE;

CREATE OR REPLACE FUNCTION maxDate(one DATE, two DATE) RETURNS DATE AS $$
    SELECT CASE WHEN one > two THEN one ELSE two END;
$$ LANGUAGE SQL IMMUTABLE;
