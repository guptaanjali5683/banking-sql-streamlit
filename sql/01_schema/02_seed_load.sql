/* ============================================================================
 * File:         sql/01_schema/02_seed_load.sql
 * Project:      Banking System — Python-Driven UI for Advanced SQL Operations
 * Stack:        MySQL 8.0+ & Streamlit
 * Contributor:  Anjali Gupta
 * Created Date: 2026-12-27
 * Description:  1) Bulk-loads raw Kaggle CSVs into `bank_staging` via
 *                  LOAD DATA LOCAL INFILE
 *               2) Seeds Indian `branches` in `bank_prod`
 *               3) Synchronizes Customers -> Accounts -> Transactions -> Loans
 *                  -> Loan Repayments with valid Foreign Key relationships.
 *
 * Prerequisites (run once if not already enabled):
 *   1. In MySQL Workbench: SET GLOBAL local_infile = 1;
 *   2. Connection -> Advanced -> Others: OPT_LOCAL_INFILE=1
 * ============================================================================ */

USE bank_staging;
USE bank_prod;
SELECT * FROM transactions;

-- ----------------------------------------------------------------------------
-- 1. LOAD: CUSTOMERS (Customers.csv)
-- ----------------------------------------------------------------------------
TRUNCATE TABLE stg_customers;

LOAD DATA LOCAL INFILE 'C:/Users/29anj/OneDrive/Desktop/banking-sql-streamlit/data/raw/Customers.csv'
INTO TABLE stg_customers
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS
(@customer_id, @credit_score, @country, @gender, @age, @tenure, @balance,
 @products_number, @credit_card, @active_member, @estimated_salary, @churn)
SET
    customer_id      = NULLIF(TRIM(@customer_id), ''),
    credit_score     = NULLIF(TRIM(@credit_score), ''),
    country          = NULLIF(TRIM(@country), ''),
    gender           = NULLIF(TRIM(@gender), ''),
    age              = NULLIF(TRIM(@age), ''),
    tenure           = NULLIF(TRIM(@tenure), ''),
    balance          = NULLIF(TRIM(@balance), ''),
    products_number  = NULLIF(TRIM(@products_number), ''),
    credit_card      = NULLIF(TRIM(@credit_card), ''),
    active_member    = NULLIF(TRIM(@active_member), ''),
    estimated_salary = NULLIF(TRIM(@estimated_salary), ''),
    churn            = NULLIF(TRIM(REPLACE(@churn, '\r', '')), '');

-- ----------------------------------------------------------------------------
-- 2. LOAD: TRANSACTIONS (bank_transactions_data.csv)
-- ----------------------------------------------------------------------------
TRUNCATE TABLE stg_transactions;

LOAD DATA LOCAL INFILE 'C:/Users/29anj/OneDrive/Desktop/banking-sql-streamlit/data/raw/transactions.csv'
INTO TABLE stg_transactions
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS
(@transaction_id, @account_id, @transaction_amount, @transaction_date,
 @transaction_type, @location, @device_id, @ip_address, @merchant_id,
 @channel, @customer_age, @customer_occupation, @transaction_duration,
 @login_attempts, @account_balance)
SET
    transaction_id       = NULLIF(TRIM(@transaction_id), ''),
    account_id           = NULLIF(TRIM(@account_id), ''),
    transaction_amount   = NULLIF(TRIM(@transaction_amount), ''),
    transaction_date     = NULLIF(TRIM(@transaction_date), ''),
    transaction_type     = NULLIF(TRIM(@transaction_type), ''),
    location             = NULLIF(TRIM(@location), ''),
    device_id            = NULLIF(TRIM(@device_id), ''),
    ip_address           = NULLIF(TRIM(@ip_address), ''),
    merchant_id          = NULLIF(TRIM(@merchant_id), ''),
    channel              = NULLIF(TRIM(@channel), ''),
    customer_age         = NULLIF(TRIM(@customer_age), ''),
    customer_occupation  = NULLIF(TRIM(@customer_occupation), ''),
    transaction_duration = NULLIF(TRIM(@transaction_duration), ''),
    login_attempts       = NULLIF(TRIM(@login_attempts), ''),
    account_balance      = NULLIF(TRIM(REPLACE(@account_balance, '\r', '')), '');
-- ----------------------------------------------------------------------------
-- 3. LOAD: LOANS (loans.csv)
-- ----------------------------------------------------------------------------
TRUNCATE TABLE stg_loans;

LOAD DATA LOCAL INFILE 'C:/Users/29anj/OneDrive/Desktop/banking-sql-streamlit/data/raw/loans.csv'
INTO TABLE stg_loans
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS
(@age, @gender, @marital_status, @education_level, @annual_income,
 @monthly_income, @employment_status, @debt_to_income_ratio, @credit_score,
 @loan_amount, @loan_purpose, @interest_rate, @loan_term, @installment,
 @grade_subgrade, @num_of_open_accounts, @total_credit_limit, @current_balance,
 @delinquency_history, @public_records, @num_of_delinquencies, @loan_paid_back)
SET
    age                  = NULLIF(TRIM(@age), ''),
    gender               = NULLIF(TRIM(@gender), ''),
    marital_status       = NULLIF(TRIM(@marital_status), ''),
    education_level      = NULLIF(TRIM(@education_level), ''),
    annual_income        = NULLIF(TRIM(@annual_income), ''),
    monthly_income       = NULLIF(TRIM(@monthly_income), ''),
    employment_status    = NULLIF(TRIM(@employment_status), ''),
    debt_to_income_ratio = NULLIF(TRIM(@debt_to_income_ratio), ''),
    credit_score         = NULLIF(TRIM(@credit_score), ''),
    loan_amount          = NULLIF(TRIM(@loan_amount), ''),
    loan_purpose         = NULLIF(TRIM(@loan_purpose), ''),
    interest_rate        = NULLIF(TRIM(@interest_rate), ''),
    loan_term            = NULLIF(TRIM(@loan_term), ''),
    installment          = NULLIF(TRIM(@installment), ''),
    grade_subgrade       = NULLIF(TRIM(@grade_subgrade), ''),
    num_of_open_accounts = NULLIF(TRIM(@num_of_open_accounts), ''),
    total_credit_limit   = NULLIF(TRIM(@total_credit_limit), ''),
    current_balance      = NULLIF(TRIM(@current_balance), ''),
    delinquency_history  = NULLIF(TRIM(@delinquency_history), ''),
    public_records       = NULLIF(TRIM(@public_records), ''),
    num_of_delinquencies = NULLIF(TRIM(@num_of_delinquencies), ''),
    loan_paid_back       = NULLIF(TRIM(REPLACE(@loan_paid_back, '\r', '')), '');

-- ----------------------------------------------------------------------------
-- 4. INGESTION ROW-COUNT RECONCILIATION
-- ----------------------------------------------------------------------------
SELECT 'stg_customers'    AS table_name, COUNT(*) AS rows_loaded FROM stg_customers
UNION ALL
SELECT 'stg_transactions' AS table_name, COUNT(*) AS rows_loaded FROM stg_transactions
UNION ALL
SELECT 'stg_loans'        AS table_name, COUNT(*) AS rows_loaded FROM stg_loans;

-- ============================================================================
-- STAGE B: SEED & SYNCHRONIZE `bank_prod` (Strict Parent -> Child Order)
-- ============================================================================
USE bank_prod;

-- Clear production tables in reverse FK order for safe re-runs
SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE loan_repayments;
TRUNCATE TABLE loans;
TRUNCATE TABLE transactions;
TRUNCATE TABLE accounts;
TRUNCATE TABLE customers;
TRUNCATE TABLE branches;
SET FOREIGN_KEY_CHECKS = 1;

-- 4. SEED: BRANCHES (10 Indian Branches)
INSERT INTO branches (branch_name, ifsc_code, city, state) VALUES
    ('Mumbai Fort Main',      'BANK0001001', 'Mumbai',    'Maharashtra'),
    ('Kandivali West',        'BANK0001002', 'Mumbai',    'Maharashtra'),
    ('Pune Shivajinagar',     'BANK0001003', 'Pune',      'Maharashtra'),
    ('Delhi Connaught Place', 'BANK0001004', 'New Delhi', 'Delhi'),
    ('Bengaluru Indiranagar', 'BANK0001005', 'Bengaluru', 'Karnataka'),
    ('Hyderabad Banjara',     'BANK0001006', 'Hyderabad', 'Telangana'),
    ('Chennai Anna Nagar',    'BANK0001007', 'Chennai',   'Tamil Nadu'),
    ('Kolkata Park Street',   'BANK0001008', 'Kolkata',   'West Bengal'),
    ('Ahmedabad Navrangpura', 'BANK0001009', 'Ahmedabad', 'Gujarat'),
    ('Jaipur C-Scheme',       'BANK0001010', 'Jaipur',    'Rajasthan');

-- 5. LOAD: CUSTOMERS (From bank_staging.stg_customers)
INSERT IGNORE INTO customers (
    customer_id, credit_score, country, gender, age,
    tenure_years, estimated_salary, credit_card, active_member, kyc_status, churned
)
SELECT
    CAST(customer_id AS UNSIGNED),
    CAST(credit_score AS UNSIGNED),
    country,
    gender,
    CAST(age AS UNSIGNED),
    COALESCE(CAST(tenure AS UNSIGNED), 0),
    COALESCE(CAST(estimated_salary AS DECIMAL(14,2)), 0.00),
    COALESCE(CAST(credit_card AS UNSIGNED), 0),
    COALESCE(CAST(active_member AS UNSIGNED), 1),
    'VERIFIED',
    COALESCE(CAST(churn AS UNSIGNED), 0)
FROM bank_staging.stg_customers
WHERE customer_id IS NOT NULL
  AND CAST(age AS UNSIGNED) >= 18;

-- 6. LOAD: ACCOUNTS (Bridge table linking distinct AccountIDs -> Customers & Branches)
SET @total_customers = (SELECT COUNT(*) FROM customers);
SET @total_branches  = (SELECT COUNT(*) FROM branches);

INSERT IGNORE INTO accounts (
    account_id, customer_id, branch_id, account_type, balance, status
)
WITH distinct_stg_accounts AS (
    SELECT
        TRIM(account_id) AS account_id,
        COALESCE(MAX(CAST(account_balance AS DECIMAL(14,2))), 0.00) AS latest_balance,
        ROW_NUMBER() OVER (ORDER BY TRIM(account_id)) AS acc_rn
    FROM bank_staging.stg_transactions
    WHERE account_id IS NOT NULL
    GROUP BY TRIM(account_id)
),
indexed_customers AS (
    SELECT
        customer_id,
        ROW_NUMBER() OVER (ORDER BY customer_id) AS cust_rn
    FROM customers
),
indexed_branches AS (
    SELECT
        branch_id,
        ROW_NUMBER() OVER (ORDER BY branch_id) AS br_rn
    FROM branches
)
SELECT
    a.account_id,
    c.customer_id,
    b.branch_id,
    CASE WHEN MOD(a.acc_rn, 5) = 0 THEN 'CURRENT' ELSE 'SAVINGS' END AS account_type,
    a.latest_balance,
    'ACTIVE' AS status
FROM distinct_stg_accounts a
INNER JOIN indexed_customers c
    ON c.cust_rn = MOD(a.acc_rn - 1, @total_customers) + 1
INNER JOIN indexed_branches b
    ON b.br_rn   = MOD(a.acc_rn - 1, @total_branches) + 1;

 -- 2.4 Populate `transactions` (Foreign key to `accounts` guaranteed valid)
INSERT IGNORE INTO transactions (
    transaction_id, account_id, transaction_amount, transaction_date,
    transaction_type, channel, location, merchant_id, device_id,
    ip_address, login_attempts, balance_after
)
SELECT
    t.transaction_id,
    t.account_id,
    CAST(t.transaction_amount AS DECIMAL(14,2)),
    STR_TO_DATE(t.transaction_date, '%c/%e/%Y %H:%i'),
    t.transaction_type,
    t.channel,
    t.location,
    t.merchant_id,
    t.device_id,
    t.ip_address,
    COALESCE(CAST(t.login_attempts AS UNSIGNED), 1),
    CAST(t.account_balance AS DECIMAL(14,2))
FROM bank_staging.stg_transactions t
INNER JOIN accounts a ON t.account_id = a.account_id
WHERE t.transaction_id IS NOT NULL
  AND CAST(t.transaction_amount AS DECIMAL(14,2)) > 0;   
    


-- 2. Re-run 2.5 Synchronize Loans WITH LIMIT 1000
SET @total_acc := (SELECT COUNT(*) FROM accounts);

INSERT INTO loans (
    customer_id, account_id, loan_purpose, loan_amount, interest_rate,
    loan_term_months, installment_emi, grade_subgrade, debt_to_income_ratio,
    delinquency_history, status
)
WITH acc_indexed AS (
    SELECT account_id, customer_id, ROW_NUMBER() OVER (ORDER BY account_id) AS rn
    FROM accounts
),
loans_indexed AS (
    SELECT
        *,
        ROW_NUMBER() OVER (ORDER BY stg_row_id) AS l_rn
    FROM bank_staging.stg_loans
    WHERE loan_amount IS NOT NULL
      AND CAST(loan_amount AS DECIMAL(14,2)) > 0
      AND CAST(loan_term AS UNSIGNED) > 0
    LIMIT 1000
)
SELECT
    a.customer_id,
    a.account_id,
    l.loan_purpose,
    CAST(l.loan_amount AS DECIMAL(14,2)),
    COALESCE(CAST(l.interest_rate AS DECIMAL(5,2)), 10.50),
    CAST(l.loan_term AS UNSIGNED),
    COALESCE(
        CAST(l.installment AS DECIMAL(12,2)),
        ROUND(CAST(l.loan_amount AS DECIMAL(14,2)) / CAST(l.loan_term AS UNSIGNED), 2)
    ),
    l.grade_subgrade,
    CAST(l.debt_to_income_ratio AS DECIMAL(6,4)),
    COALESCE(CAST(l.delinquency_history AS UNSIGNED), 0),
    CASE WHEN TRIM(l.loan_paid_back) = '1' THEN 'CLOSED' ELSE 'ACTIVE' END
FROM loans_indexed l
INNER JOIN acc_indexed a
    ON a.rn = MOD(l.l_rn - 1, @total_acc) + 1;

-- 3. Re-run 2.6 Generate 3 EMIs per loan (1,000 * 3 = 3,000 rows)
INSERT INTO loan_repayments (
    loan_id, installment_no, due_date, paid_date, amount_due,
    amount_paid, status
)
SELECT
    l.loan_id,
    n.inst_no,
    DATE_ADD(l.disbursed_date, INTERVAL n.inst_no MONTH) AS due_date,
    CASE
        WHEN l.status = 'CLOSED' OR n.inst_no = 1
            THEN DATE_ADD(l.disbursed_date, INTERVAL n.inst_no MONTH)
        ELSE NULL
    END AS paid_date,
    l.installment_emi,
    CASE
        WHEN l.status = 'CLOSED' OR n.inst_no = 1 THEN l.installment_emi
        ELSE 0.00
    END AS amount_paid,
    CASE
        WHEN l.status = 'CLOSED' OR n.inst_no = 1 THEN 'PAID'
        WHEN DATE_ADD(l.disbursed_date, INTERVAL n.inst_no MONTH) < CURDATE() THEN 'OVERDUE'
        ELSE 'PENDING'
    END AS status
FROM loans l
CROSS JOIN (
    SELECT 1 AS inst_no UNION ALL SELECT 2 UNION ALL SELECT 3
) n;