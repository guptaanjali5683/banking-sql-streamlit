/* ============================================================================
 * File:         sql/01_schema/01_tables.sql
 * Project:      Banking System — Python-Driven UI for Advanced SQL Operations
 * Stack:        MySQL 8.0+ & Streamlit
 * Contributor:  Anjali Gupta
 * Created Date: 2026-12-27
 * Description:  1) Creates isolated schemas: `bank_staging`, `bank_prod`,
 *                  and `bank_audit`
 *               2) Builds 3 permissive staging tables (VARCHAR/TEXT) for safe
 *                  bulk CSV ingestion
 *               3) Creates 6 normalized 3NF production tables (branches,
 *                  customers, accounts, transactions, loans, loan_repayments)
 *                  with PK, FK, and CHECK constraints
 *               4) Creates `bank_audit.audit_log` for triggers & procedures.
 *
 * Prerequisites:
 *   1. MySQL 8.0+ server running.
 *   2. Execute this script before `02_seed_load.sql`.
 * ============================================================================ */
 
-- DROP DATABASE bank_staging;
 -- DROP DATABASE bank_prod;
-- DROP DATABASE bank_audit;

-- 1. DATABASES
CREATE DATABASE IF NOT EXISTS bank_staging
    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE DATABASE IF NOT EXISTS bank_prod
    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE DATABASE IF NOT EXISTS bank_audit
    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- ============================================================================
-- 2. STAGING TABLES (Permissive landing zone for CSV ingestion)
-- ============================================================================
USE bank_staging;

DROP TABLE IF EXISTS stg_customers;
CREATE TABLE stg_customers (
    stg_row_id       BIGINT AUTO_INCREMENT PRIMARY KEY,
    customer_id      VARCHAR(50),
    credit_score     VARCHAR(20),
    country          VARCHAR(50),
    gender           VARCHAR(20),
    age              VARCHAR(10),
    tenure           VARCHAR(10),
    balance          VARCHAR(30),
    products_number  VARCHAR(10),
    credit_card      VARCHAR(10),
    active_member    VARCHAR(10),
    estimated_salary VARCHAR(30),
    churn            VARCHAR(10)
) ENGINE=InnoDB;

DROP TABLE IF EXISTS stg_transactions;
CREATE TABLE stg_transactions (
    stg_row_id           BIGINT AUTO_INCREMENT PRIMARY KEY,
    transaction_id       VARCHAR(50),
    account_id           VARCHAR(50),
    transaction_amount   VARCHAR(30),
    transaction_date     VARCHAR(50),
    transaction_type     VARCHAR(30),
    location             VARCHAR(100),
    device_id            VARCHAR(50),
    ip_address           VARCHAR(50),
    merchant_id          VARCHAR(50),
    channel              VARCHAR(30),
    customer_age         VARCHAR(10),
    customer_occupation  VARCHAR(50),
    transaction_duration VARCHAR(20),
    login_attempts       VARCHAR(10),
    account_balance      VARCHAR(30)
) ENGINE=InnoDB;

DROP TABLE IF EXISTS stg_loans;
CREATE TABLE stg_loans (
    stg_row_id           BIGINT AUTO_INCREMENT PRIMARY KEY,
    age                  VARCHAR(10),
    gender               VARCHAR(20),
    marital_status       VARCHAR(30),
    education_level      VARCHAR(50),
    annual_income        VARCHAR(30),
    monthly_income       VARCHAR(30),
    employment_status    VARCHAR(50),
    debt_to_income_ratio VARCHAR(20),
    credit_score         VARCHAR(20),
    loan_amount          VARCHAR(30),
    loan_purpose         VARCHAR(100),
    interest_rate        VARCHAR(20),
    loan_term            VARCHAR(20),
    installment          VARCHAR(30),
    grade_subgrade       VARCHAR(10),
    num_of_open_accounts VARCHAR(10),
    total_credit_limit   VARCHAR(30),
    current_balance      VARCHAR(30),
    delinquency_history  VARCHAR(10),
    public_records       VARCHAR(10),
    num_of_delinquencies VARCHAR(10),
    loan_paid_back       VARCHAR(10)
) ENGINE=InnoDB;

-- ============================================================================
-- 3. PRODUCTION TABLES (Normalized 3NF Schema with Relationships)
-- ============================================================================
USE bank_prod;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS loan_repayments;
DROP TABLE IF EXISTS loans;
DROP TABLE IF EXISTS transactions;
DROP TABLE IF EXISTS accounts;
DROP TABLE IF EXISTS customers;
DROP TABLE IF EXISTS branches;
SET FOREIGN_KEY_CHECKS = 1;

-- 3.1 BRANCHES
CREATE TABLE branches (
    branch_id    INT AUTO_INCREMENT PRIMARY KEY,
    branch_name  VARCHAR(100) NOT NULL,
    ifsc_code    VARCHAR(20)  NOT NULL UNIQUE,
    city         VARCHAR(60)  NOT NULL,
    state        VARCHAR(60)  NOT NULL,
    created_at   TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- 3.2 CUSTOMERS
CREATE TABLE customers (
    customer_id      INT           NOT NULL PRIMARY KEY,
    credit_score     INT           NULL,
    country          VARCHAR(50)   NULL,
    gender           VARCHAR(20)   NULL,
    age              INT           NULL CHECK (age >= 18),
    tenure_years     INT           NULL DEFAULT 0,
    estimated_salary DECIMAL(14,2) NULL DEFAULT 0.00,
    credit_card      TINYINT(1)    NOT NULL DEFAULT 0,
    active_member    TINYINT(1)    NOT NULL DEFAULT 1,
    kyc_status       VARCHAR(20)   NOT NULL DEFAULT 'VERIFIED',
    churned          TINYINT(1)    NOT NULL DEFAULT 0,
    created_at       TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_kyc_status CHECK (kyc_status IN ('PENDING', 'VERIFIED', 'REJECTED'))
) ENGINE=InnoDB;

-- 3.3 ACCOUNTS (Links Customers & Branches; parent for Transactions & Loans)
CREATE TABLE accounts (
    account_id     VARCHAR(20)   NOT NULL PRIMARY KEY,
    customer_id    INT           NOT NULL,
    branch_id      INT           NOT NULL,
    account_type   VARCHAR(20)   NOT NULL DEFAULT 'SAVINGS',
    balance        DECIMAL(14,2) NOT NULL DEFAULT 0.00,
    status         VARCHAR(20)   NOT NULL DEFAULT 'ACTIVE',
    opened_at      TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_acc_customer FOREIGN KEY (customer_id)
        REFERENCES customers(customer_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_acc_branch FOREIGN KEY (branch_id)
        REFERENCES branches(branch_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_acc_type   CHECK (account_type IN ('SAVINGS', 'CURRENT', 'FD')),
    CONSTRAINT chk_acc_status CHECK (status IN ('ACTIVE', 'FROZEN', 'CLOSED'))
) ENGINE=InnoDB;

-- 3.4 TRANSACTIONS
CREATE TABLE transactions (
    transaction_id       VARCHAR(30)   NOT NULL PRIMARY KEY,
    account_id           VARCHAR(20)   NOT NULL,
    transaction_amount   DECIMAL(14,2) NOT NULL CHECK (transaction_amount > 0),
    transaction_date     DATETIME      NOT NULL,
    transaction_type     VARCHAR(20)   NOT NULL,
    channel              VARCHAR(30)   NULL,
    location             VARCHAR(100)  NULL,
    merchant_id          VARCHAR(30)   NULL,
    device_id            VARCHAR(30)   NULL,
    ip_address           VARCHAR(45)   NULL,
    login_attempts       INT           NOT NULL DEFAULT 1,
    balance_after        DECIMAL(14,2) NULL,
    CONSTRAINT fk_txn_account FOREIGN KEY (account_id)
        REFERENCES accounts(account_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_txn_type CHECK (transaction_type IN ('Credit', 'Debit'))
) ENGINE=InnoDB;

-- 3.5 LOANS
CREATE TABLE loans (
    loan_id              INT           AUTO_INCREMENT PRIMARY KEY,
    customer_id          INT           NOT NULL,
    account_id           VARCHAR(20)   NOT NULL,
    loan_purpose         VARCHAR(100)  NULL,
    loan_amount          DECIMAL(14,2) NOT NULL CHECK (loan_amount > 0),
    interest_rate        DECIMAL(5,2)  NOT NULL CHECK (interest_rate >= 0),
    loan_term_months     INT           NOT NULL CHECK (loan_term_months > 0),
    installment_emi      DECIMAL(12,2) NOT NULL,
    grade_subgrade       VARCHAR(10)   NULL,
    debt_to_income_ratio DECIMAL(6,4)  NULL,
    delinquency_history  INT           NOT NULL DEFAULT 0,
    status               VARCHAR(20)   NOT NULL DEFAULT 'ACTIVE',
    disbursed_date       DATE          NOT NULL DEFAULT '2025-01-01',
    CONSTRAINT fk_loan_customer FOREIGN KEY (customer_id)
        REFERENCES customers(customer_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_loan_account FOREIGN KEY (account_id)
        REFERENCES accounts(account_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_loan_status CHECK (status IN ('ACTIVE', 'CLOSED', 'DEFAULTED'))
) ENGINE=InnoDB;

-- 3.6 LOAN_REPAYMENTS (Schedule linked to Loans)
CREATE TABLE loan_repayments (
    repayment_id   BIGINT        AUTO_INCREMENT PRIMARY KEY,
    loan_id        INT           NOT NULL,
    installment_no INT           NOT NULL,
    due_date       DATE          NOT NULL,
    paid_date      DATE          NULL,
    amount_due     DECIMAL(12,2) NOT NULL,
    amount_paid    DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    status         VARCHAR(20)   NOT NULL DEFAULT 'PENDING',
    CONSTRAINT fk_repay_loan FOREIGN KEY (loan_id)
        REFERENCES loans(loan_id) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT chk_repay_status CHECK (status IN ('PAID', 'PENDING', 'OVERDUE'))
) ENGINE=InnoDB;

-- ============================================================================
-- 4. AUDIT TABLE (Populated automatically by triggers & stored procedures)
-- ============================================================================
USE bank_audit;

DROP TABLE IF EXISTS audit_log;
CREATE TABLE audit_log (
    audit_id    BIGINT       AUTO_INCREMENT PRIMARY KEY,
    table_name  VARCHAR(60)  NOT NULL,
    record_id   VARCHAR(60)  NOT NULL,
    action_type VARCHAR(30)  NOT NULL,
    old_value   TEXT         NULL,
    new_value   TEXT         NULL,
    changed_by  VARCHAR(100) NOT NULL DEFAULT 'system',
    reason      VARCHAR(255) NULL,
    changed_at  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;