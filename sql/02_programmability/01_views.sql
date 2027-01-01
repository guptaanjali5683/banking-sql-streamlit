/* ============================================================================
 * File:         sql/02_programmability/01_views.sql
 * Project:      Banking System — Python-Driven UI for Advanced SQL Operations
 * Stack:        MySQL 8.0+ & Streamlit
 * Contributor:  Anjali Gupta
 * Created Date: 2026-12-27
 * Description:  Creates executive KPI and semantic reporting views inside
 *               `bank_prod` to power `app/pages/1_Dashboard_Views.py`:
 *               1) `vw_kpi_executive_summary` -> Single-row KPI cards
 *               2) `vw_customer_360`          -> Deposits, loans & risk view
 *               3) `vw_branch_performance`    -> Branch AUM, loans & txns
 *               4) `vw_account_statement`     -> Passbook / txn history
 *               5) `vw_fraud_watchlist`       -> Suspicious login & high-value txns
 *               6) `vw_overdue_loans`         -> Overdue EMI collections queue
 *               7) `vw_masked_customers`      -> PII-masked view for RBAC analysts
 *
 * Prerequisites:
 *   1. `01_tables.sql` and `02_seed_load.sql` executed with populated data.
 * ============================================================================ */

USE bank_prod;

-- ----------------------------------------------------------------------------
-- 1. TOTAL DEPOSITS (AUM) — Active accounts split by SAVINGS vs. CURRENT
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_kpi_total_deposits AS
SELECT
    account_type,
    COUNT(account_id)                                                  AS active_account_count,
    ROUND(SUM(balance), 2)                                             AS total_deposits_aum,
    ROUND(SUM(balance) * 100.0 / SUM(SUM(balance)) OVER (), 2)         AS share_pct
FROM bank_prod.accounts
WHERE status = 'ACTIVE'
GROUP BY account_type;

-- ----------------------------------------------------------------------------
-- 2. NET CASH FLOW — Daily Credit vs. Debit by channel (filter in Streamlit)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_kpi_net_cash_flow AS
SELECT
    DATE(transaction_date)                                             AS txn_day,
    channel,
    COUNT(transaction_id)                                              AS txn_count,
    ROUND(SUM(CASE WHEN transaction_type = 'Credit' THEN transaction_amount ELSE 0 END), 2) AS total_credits,
    ROUND(SUM(CASE WHEN transaction_type = 'Debit'  THEN transaction_amount ELSE 0 END), 2) AS total_debits,
    ROUND(
        SUM(CASE WHEN transaction_type = 'Credit' THEN transaction_amount ELSE 0 END) -
        SUM(CASE WHEN transaction_type = 'Debit'  THEN transaction_amount ELSE 0 END),
        2
    )                                                                  AS net_cash_flow
FROM bank_prod.transactions
GROUP BY DATE(transaction_date), channel;
-- ----------------------------------------------------------------------------
-- 3. LOAN PORTFOLIO & EXPOSURE — Breakdown by loan status
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_kpi_loan_portfolio AS
SELECT
    status,
    COUNT(loan_id)                                                     AS loan_count,
    ROUND(SUM(loan_amount), 2)                                         AS total_disbursed_amount,
    ROUND(AVG(interest_rate), 2)                                       AS avg_interest_rate,
    ROUND(AVG(loan_term_months), 1)                                    AS avg_tenure_months,
    ROUND(SUM(loan_amount) * 100.0 / SUM(SUM(loan_amount)) OVER (), 2) AS portfolio_share_pct
FROM bank_prod.loans
GROUP BY status;

-- ----------------------------------------------------------------------------
-- 4. DELINQUENCY / OVERDUE RATE — Missed EMIs & total overdue amount
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_kpi_delinquency_rate AS
SELECT
    COUNT(repayment_id)                                                AS total_installments,
    SUM(CASE WHEN status = 'OVERDUE' THEN 1 ELSE 0 END)                AS overdue_installments,
    ROUND(
        SUM(CASE WHEN status = 'OVERDUE' THEN 1 ELSE 0 END) * 100.0
        / NULLIF(COUNT(repayment_id), 0),
        2
    )                                                                  AS overdue_rate_pct,
    ROUND(
        SUM(CASE WHEN status = 'OVERDUE' THEN (amount_due - amount_paid) ELSE 0 END),
        2
    )                                                                  AS total_overdue_amount
FROM bank_prod.loan_repayments;

-- ----------------------------------------------------------------------------
-- 5. FRAUD / RISK SIGNALS — Repeated logins, high value & multi-device flags
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_kpi_fraud_signals AS
WITH device_counts AS (
    SELECT
        account_id,
        COUNT(DISTINCT device_id) AS distinct_devices
    FROM bank_prod.transactions
    WHERE device_id IS NOT NULL
    GROUP BY account_id
)
SELECT
    COUNT(t.transaction_id)                                            AS total_transactions,
    SUM(CASE WHEN t.login_attempts > 1 THEN 1 ELSE 0 END)              AS high_login_attempt_txns,
    SUM(CASE WHEN t.transaction_amount >= 1000 THEN 1 ELSE 0 END)      AS high_value_txns,
    (SELECT COUNT(*) FROM device_counts WHERE distinct_devices > 1)    AS multi_device_accounts
FROM bank_prod.transactions t;

-- ----------------------------------------------------------------------------
-- 6. CUSTOMER RETENTION / CHURN — By country and credit-score band
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_kpi_customer_churn AS
SELECT
    country,
    CASE
        WHEN credit_score < 580               THEN 'Poor (<580)'
        WHEN credit_score BETWEEN 580 AND 669 THEN 'Fair (580-669)'
        WHEN credit_score BETWEEN 670 AND 739 THEN 'Good (670-739)'
        WHEN credit_score BETWEEN 740 AND 799 THEN 'Very Good (740-799)'
        ELSE 'Excellent (800+)'
    END                                                                AS credit_score_band,
    COUNT(customer_id)                                                 AS total_customers,
    ROUND(SUM(churned) * 100.0 / NULLIF(COUNT(customer_id), 0), 2)     AS churn_rate_pct,
    ROUND(SUM(active_member) * 100.0 / NULLIF(COUNT(customer_id), 0), 2) AS active_member_pct
FROM bank_prod.customers
GROUP BY
    country,
    credit_score_band
ORDER BY country, churn_rate_pct DESC;

/*1. vw_account_statement
Business Problem: Provides a passbook-style transaction history for any selected account with 
account type, status, channel, merchant, and running balance.*/

CREATE OR REPLACE VIEW vw_account_statement AS
SELECT
    t.transaction_id,
    t.account_id,
    a.customer_id,
    a.account_type,
    a.status AS account_status,
    t.transaction_date,
    t.transaction_type,
    t.channel,
    t.location,
    t.merchant_id,
    t.transaction_amount,
    t.balance_after,
    t.login_attempts
FROM bank_prod.transactions t
INNER JOIN bank_prod.accounts a
    ON t.account_id = a.account_id;
    
/*2. vw_customer_360
Business Problem: Gives relationship managers a single-row view of each customer's total value and risk 
(deposits + loans + overdue EMIs + churn) without join fan-out.
*/

CREATE OR REPLACE VIEW vw_customer_360 AS
WITH acc_summary AS (
    SELECT
        customer_id,
        COUNT(account_id)      AS total_accounts,
        ROUND(SUM(balance), 2) AS total_balance
    FROM bank_prod.accounts
    GROUP BY customer_id
),
loan_summary AS (
    SELECT
        customer_id,
        COUNT(loan_id)             AS total_loans,
        ROUND(SUM(loan_amount), 2) AS total_loan_exposure
    FROM bank_prod.loans
    GROUP BY customer_id
),
overdue_summary AS (
    SELECT
        l.customer_id,
        COUNT(r.repayment_id) AS overdue_emis
    FROM bank_prod.loan_repayments r
    INNER JOIN bank_prod.loans l
        ON r.loan_id = l.loan_id
    WHERE r.status = 'OVERDUE'
    GROUP BY l.customer_id
)
SELECT
    c.customer_id,
    c.credit_score,
    c.country,
    c.gender,
    c.age,
    c.kyc_status,
    c.active_member,
    c.churned,
    COALESCE(a.total_accounts, 0)         AS total_accounts,
    COALESCE(a.total_balance, 0.00)       AS total_balance,
    COALESCE(l.total_loans, 0)            AS total_loans,
    COALESCE(l.total_loan_exposure, 0.00) AS total_loan_exposure,
    COALESCE(o.overdue_emis, 0)           AS overdue_emis
FROM bank_prod.customers c
LEFT JOIN acc_summary a     ON c.customer_id = a.customer_id
LEFT JOIN loan_summary l    ON c.customer_id = l.customer_id
LEFT JOIN overdue_summary o ON c.customer_id = o.customer_id;

/*3. vw_branch_performance
Business Problem: Compares branch deposit base, total accounts, active transaction volume, and loan portfolio across cities.*/

CREATE OR REPLACE VIEW vw_branch_performance AS
WITH acc_by_branch AS (
    SELECT
        branch_id,
        COUNT(account_id)      AS total_accounts,
        ROUND(SUM(balance), 2) AS total_deposits
    FROM bank_prod.accounts
    GROUP BY branch_id
),
txn_by_branch AS (
    SELECT
        a.branch_id,
        COUNT(t.transaction_id) AS active_txn_count
    FROM bank_prod.transactions t
    INNER JOIN bank_prod.accounts a
        ON t.account_id = a.account_id
    GROUP BY a.branch_id
),
loan_by_branch AS (
    SELECT
        a.branch_id,
        COUNT(l.loan_id)             AS total_loans,
        ROUND(SUM(l.loan_amount), 2) AS total_loan_amount
    FROM bank_prod.loans l
    INNER JOIN bank_prod.accounts a
        ON l.account_id = a.account_id
    GROUP BY a.branch_id
)
SELECT
    b.branch_id,
    b.branch_name,
    b.ifsc_code,
    b.city,
    b.state,
    COALESCE(ab.total_accounts, 0)       AS total_accounts,
    COALESCE(ab.total_deposits, 0.00)    AS total_deposits,
    COALESCE(lb.total_loan_amount, 0.00) AS total_loan_amount,
    COALESCE(tb.active_txn_count, 0)     AS active_txn_count
FROM bank_prod.branches b
LEFT JOIN acc_by_branch ab  ON b.branch_id = ab.branch_id
LEFT JOIN txn_by_branch tb  ON b.branch_id = tb.branch_id
LEFT JOIN loan_by_branch lb ON b.branch_id = lb.branch_id;

/*4. vw_fraud_watchlist
Business Problem: Flags suspicious transactions for compliance and risk teams based on repeated login attempts, 
high transaction amounts, or accounts accessed from multiple distinct devices (NEW_DEVICE).*/

CREATE OR REPLACE VIEW vw_fraud_watchlist AS
WITH device_counts AS (
    SELECT
        account_id,
        COUNT(DISTINCT device_id) AS distinct_devices
    FROM bank_prod.transactions
    WHERE device_id IS NOT NULL
    GROUP BY account_id
)
SELECT
    t.transaction_id,
    t.account_id,
    t.transaction_date,
    t.transaction_type,
    t.transaction_amount,
    t.channel,
    t.location,
    t.device_id,
    t.ip_address,
    t.login_attempts,
    CASE
        WHEN t.login_attempts > 1           THEN 'HIGH_ATTEMPTS'
        WHEN t.transaction_amount >= 1000   THEN 'HIGH_AMOUNT'
        WHEN COALESCE(d.distinct_devices, 1) > 1 THEN 'NEW_DEVICE'
        ELSE 'MONITOR'
    END AS risk_flag
FROM bank_prod.transactions t
LEFT JOIN device_counts d
    ON t.account_id = d.account_id
WHERE t.login_attempts > 1
   OR t.transaction_amount >= 1000
   OR COALESCE(d.distinct_devices, 1) > 1;

/*5. vw_overdue_loans
Business Problem: Builds a collections queue listing every missed EMI installment along with how many days past due it is.*/

CREATE OR REPLACE VIEW vw_overdue_loans AS
SELECT
    r.repayment_id,
    r.loan_id,
    l.customer_id,
    l.account_id,
    l.loan_purpose,
    r.installment_no,
    r.due_date,
    r.amount_due,
    r.amount_paid,
    DATEDIFF(CURDATE(), r.due_date) AS days_overdue,
    r.status
FROM bank_prod.loan_repayments r
INNER JOIN bank_prod.loans l
    ON r.loan_id = l.loan_id
WHERE r.status = 'OVERDUE';

/*6. vw_masked_customers
Business Problem: Privacy-safe read-only view for RBAC analyst roles—masks account_id (keeping only the last 4 characters) 
and hides exact estimated_salary, while exposing country, credit_score, and active_member.*/

CREATE OR REPLACE VIEW vw_masked_customers AS
SELECT
    CONCAT('XXXX-', RIGHT(a.account_id, 4)) AS masked_account_id,
    c.country,
    c.gender,
    c.age,
    c.credit_score,
    c.kyc_status,
    c.active_member,
    c.churned,
    a.account_type,
    a.status AS account_status
FROM bank_prod.customers c
INNER JOIN bank_prod.accounts a
    ON c.customer_id = a.customer_id;