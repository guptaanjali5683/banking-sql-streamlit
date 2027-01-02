/* ============================================================================
 * File:         sql/02_programmability/02_functions.sql
 * Project:      Banking System — Python-Driven UI for Advanced SQL Operations
 * Stack:        MySQL 8.0+ & Streamlit
 * Contributor:  Anjali Gupta
 * Created Date: 2027-01-01
 * Description:  Creates 6 deterministic custom SQL functions inside `bank_prod`
 *               to power `app/pages/4_Calculator.py` directly via SELECT queries:
 *               1) `fn_calculate_emi`             -> Reducing-balance monthly EMI
 *               2) `fn_check_min_balance`         -> Minimum balance compliance
 *               3) `fn_check_loan_eligibility`    -> Credit/DTI/delinquency check
 *               4) `fn_calculate_txn_fee`         -> Channel-based fee slabs
 *               5) `fn_calculate_risk_score`      -> Live txn risk classification
 *               6) `fn_calculate_simple_interest` -> Daily accrued interest
 *
 * Prerequisites:
 *   1. `01_tables.sql` and `02_seed_load.sql` executed.
 * ============================================================================ */

USE bank_prod;

DROP FUNCTION IF EXISTS fn_calculate_emi;
DROP FUNCTION IF EXISTS fn_check_min_balance;
DROP FUNCTION IF EXISTS fn_check_loan_eligibility;
DROP FUNCTION IF EXISTS fn_calculate_txn_fee;
DROP FUNCTION IF EXISTS fn_calculate_risk_score;
DROP FUNCTION IF EXISTS fn_calculate_simple_interest;

DELIMITER $$

-- ----------------------------------------------------------------------------
-- 1. MONTHLY EMI CALCULATOR (`fn_calculate_emi`)
-- Formula: EMI = [P * r * (1 + r)^n] / [(1 + r)^n - 1]
--          where r = annual_rate / (12 * 100), n = tenure_months
-- ----------------------------------------------------------------------------
CREATE FUNCTION fn_calculate_emi (
    p_principal     DECIMAL(14,2),
    p_annual_rate   DECIMAL(5,2),
    p_tenure_months INT
)
RETURNS DECIMAL(12,2)
DETERMINISTIC
NO SQL
BEGIN
    DECLARE v_monthly_rate DOUBLE;
    DECLARE v_factor       DOUBLE;
    DECLARE v_emi          DECIMAL(12,2);

    -- Guard against NULL or non-positive principal / tenure
    IF p_principal IS NULL OR p_principal <= 0
       OR p_tenure_months IS NULL OR p_tenure_months <= 0 THEN
        RETURN 0.00;
    END IF;

    -- Zero-interest edge case (avoids division by zero)
    IF p_annual_rate IS NULL OR p_annual_rate = 0 THEN
        RETURN ROUND(p_principal / p_tenure_months, 2);
    END IF;

    SET v_monthly_rate = p_annual_rate / (12 * 100);
    SET v_factor       = POW(1 + v_monthly_rate, p_tenure_months);
    SET v_emi          = ROUND((p_principal * v_monthly_rate * v_factor) / (v_factor - 1), 2);

    RETURN v_emi;
END$$

-- ----------------------------------------------------------------------------
-- 2. MINIMUM BALANCE COMPLIANCE CHECK (`fn_check_min_balance`)
-- Thresholds:
--   - SAVINGS : 1000.00  (update to 10000.00 for metro INR rules)
--   - CURRENT : 5000.00  (update to 25000.00 for metro INR rules)
--   - FD      : No minimum balance penalty ('OK')
-- ----------------------------------------------------------------------------
CREATE FUNCTION fn_check_min_balance (
    p_account_type VARCHAR(20),
    p_balance      DECIMAL(14,2)
)
RETURNS VARCHAR(25)
DETERMINISTIC
NO SQL
BEGIN
    DECLARE v_type VARCHAR(20);

    SET v_type = UPPER(TRIM(COALESCE(p_account_type, '')));

    IF v_type = 'SAVINGS' THEN
        RETURN IF(COALESCE(p_balance, 0.00) >= 1000.00, 'OK', 'PENALTY_APPLICABLE');
    ELSEIF v_type = 'CURRENT' THEN
        RETURN IF(COALESCE(p_balance, 0.00) >= 5000.00, 'OK', 'PENALTY_APPLICABLE');
    ELSEIF v_type = 'FD' THEN
        RETURN 'OK';
    ELSE
        RETURN 'UNKNOWN_ACCOUNT_TYPE';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 3. LOAN ELIGIBILITY CHECK (`fn_check_loan_eligibility`)
-- Rules:
--   - ELIGIBLE      : score >= 700 AND dti <= 0.40 AND delinquencies = 0
--   - MANUAL_REVIEW : score BETWEEN 620 AND 699 AND dti <= 0.50 AND delinquencies <= 1
--   - REJECTED      : All other cases
-- ----------------------------------------------------------------------------
CREATE FUNCTION fn_check_loan_eligibility (
    p_credit_score           INT,
    p_dti_ratio              DECIMAL(6,4),
    p_existing_delinquencies INT
)
RETURNS VARCHAR(20)
DETERMINISTIC
NO SQL
BEGIN
    IF p_credit_score >= 700
       AND p_dti_ratio <= 0.4000
       AND p_existing_delinquencies = 0 THEN
        RETURN 'ELIGIBLE';
    ELSEIF p_credit_score BETWEEN 620 AND 699
       AND p_dti_ratio <= 0.5000
       AND p_existing_delinquencies <= 1 THEN
        RETURN 'MANUAL_REVIEW';
    ELSE
        RETURN 'REJECTED';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 4. TRANSACTION FEE CALCULATOR (`fn_calculate_txn_fee`)
-- Slabs:
--   - Online / UPI : 0.00 (free)
--   - ATM          : 0.00 if <= 500, else 25.00 flat fee
--   - Branch       : 0.00 if <= 1000, else 0.5% of amount
--   - Other        : 0.00
-- ----------------------------------------------------------------------------
CREATE FUNCTION fn_calculate_txn_fee (
    p_channel VARCHAR(30),
    p_amount  DECIMAL(14,2)
)
RETURNS DECIMAL(10,2)
DETERMINISTIC
NO SQL
BEGIN
    DECLARE v_channel VARCHAR(30);

    IF p_amount IS NULL OR p_amount <= 0 THEN
        RETURN 0.00;
    END IF;

    SET v_channel = UPPER(TRIM(COALESCE(p_channel, '')));

    IF v_channel IN ('ONLINE', 'UPI') THEN
        RETURN 0.00;
    ELSEIF v_channel = 'ATM' THEN
        RETURN IF(p_amount <= 500.00, 0.00, 25.00);
    ELSEIF v_channel = 'BRANCH' THEN
        RETURN IF(p_amount <= 1000.00, 0.00, ROUND(p_amount * 0.005, 2));
    ELSE
        RETURN 0.00;
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 5. LIVE TRANSACTION RISK SCORE (`fn_calculate_risk_score`)
-- Rules:
--   - HIGH   : login_attempts >= 3 OR (balance > 0 AND amount >= balance * 0.80) OR amount >= 2000
--   - MEDIUM : login_attempts = 2 OR amount >= 1000
--   - LOW    : All other transactions
-- ----------------------------------------------------------------------------
CREATE FUNCTION fn_calculate_risk_score (
    p_login_attempts  INT,
    p_amount          DECIMAL(14,2),
    p_account_balance DECIMAL(14,2)
)
RETURNS VARCHAR(10)
DETERMINISTIC
NO SQL
BEGIN
    IF COALESCE(p_login_attempts, 0) >= 3
       OR (COALESCE(p_account_balance, 0.00) > 0 AND COALESCE(p_amount, 0.00) >= p_account_balance * 0.80)
       OR COALESCE(p_amount, 0.00) >= 2000.00 THEN
        RETURN 'HIGH';
    ELSEIF COALESCE(p_login_attempts, 0) = 2
       OR COALESCE(p_amount, 0.00) >= 1000.00 THEN
        RETURN 'MEDIUM';
    ELSE
        RETURN 'LOW';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 6. SIMPLE INTEREST CALCULATOR (`fn_calculate_simple_interest`)
-- Formula: Interest = (balance * annual_rate * days) / (365 * 100)
-- ----------------------------------------------------------------------------
CREATE FUNCTION fn_calculate_simple_interest (
    p_balance     DECIMAL(14,2),
    p_annual_rate DECIMAL(5,2),
    p_days        INT
)
RETURNS DECIMAL(12,2)
DETERMINISTIC
NO SQL
BEGIN
    IF p_balance IS NULL OR p_balance <= 0
       OR p_annual_rate IS NULL OR p_annual_rate <= 0
       OR p_days IS NULL OR p_days <= 0 THEN
        RETURN 0.00;
    END IF;

    RETURN ROUND((p_balance * p_annual_rate * p_days) / (365 * 100), 2);
END$$

DELIMITER ;

