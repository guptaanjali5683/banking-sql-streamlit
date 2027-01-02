/* ============================================================================
 * File:         sql/02_programmability/04_triggers.sql
 * Project:      Banking System — Python-Driven UI for Advanced SQL Operations
 * Stack:        MySQL 8.0+ & Streamlit
 * Contributor:  Anjali Gupta
 * Created Date: 2027-01-03
 * Description:  Creates database triggers inside `bank_prod` to enforce
 *               account integrity at the engine level and automatically log
 *               audit trails and fraud alerts into `bank_audit.audit_log`.
 *               Triggers Created:
 *               1) `trg_accounts_before_update_guard` (BEFORE UPDATE) -> Blocks
 *                  negative balances and balance changes on FROZEN/CLOSED accounts
 *               2) `trg_accounts_after_update_audit`  (AFTER UPDATE)  -> Logs
 *                  balance and status changes into `bank_audit.audit_log`
 *               3) `trg_customers_kyc_audit`          (AFTER UPDATE)  -> Logs
 *                  `kyc_status` updates with CURRENT_USER() attribution
 *               4) `trg_transactions_fraud_flag`      (AFTER INSERT)  -> Logs
 *                  `FRAUD_ALERT` on high login attempts or high-value txns
 *
 * Prerequisites:
 *   1. `01_tables.sql` and `02_seed_load.sql` executed.
 * ============================================================================ */

USE bank_prod;

DROP TRIGGER IF EXISTS trg_accounts_before_update_guard;
DROP TRIGGER IF EXISTS trg_accounts_after_update_audit;
DROP TRIGGER IF EXISTS trg_customers_kyc_audit;
DROP TRIGGER IF EXISTS trg_transactions_fraud_flag;

DELIMITER $$

-- ----------------------------------------------------------------------------
-- 1. BEFORE UPDATE GUARD ON ACCOUNTS (`trg_accounts_before_update_guard`)
-- Blocks negative balances and prevents balance modifications on FROZEN/CLOSED
-- accounts (while still allowing status changes to ACTIVE/FROZEN/CLOSED).
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_accounts_before_update_guard
BEFORE UPDATE ON accounts
FOR EACH ROW
BEGIN
    IF NEW.balance < 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Integrity Error: Account balance cannot be negative.';
    END IF;

    IF OLD.status IN ('FROZEN', 'CLOSED')
       AND OLD.balance <> NEW.balance THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Integrity Error: Cannot modify balance of a FROZEN or CLOSED account.';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 2. AFTER UPDATE AUDIT ON ACCOUNTS (`trg_accounts_after_update_audit`)
-- Records balance adjustments and status transitions into `bank_audit.audit_log`.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_accounts_after_update_audit
AFTER UPDATE ON accounts
FOR EACH ROW
BEGIN
    IF NOT (OLD.status <=> NEW.status) THEN
        INSERT INTO bank_audit.audit_log (
            table_name, record_id, action_type, old_value, new_value, changed_by, reason
        ) VALUES (
            'accounts', NEW.account_id, 'STATUS_CHANGE',
            OLD.status, NEW.status, CURRENT_USER(), 'Triggered on account status update'
        );
    END IF;

    IF NOT (OLD.balance <=> NEW.balance) THEN
        INSERT INTO bank_audit.audit_log (
            table_name, record_id, action_type, old_value, new_value, changed_by, reason
        ) VALUES (
            'accounts', NEW.account_id, 'BALANCE_UPDATE',
            CAST(OLD.balance AS CHAR), CAST(NEW.balance AS CHAR),
            CURRENT_USER(), 'Triggered on account balance update'
        );
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 3. AFTER UPDATE AUDIT ON CUSTOMERS (`trg_customers_kyc_audit`)
-- Tracks every `kyc_status` change with user attribution and timestamp.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_customers_kyc_audit
AFTER UPDATE ON customers
FOR EACH ROW
BEGIN
    IF NOT (OLD.kyc_status <=> NEW.kyc_status) THEN
        INSERT INTO bank_audit.audit_log (
            table_name, record_id, action_type, old_value, new_value, changed_by, reason
        ) VALUES (
            'customers', CAST(NEW.customer_id AS CHAR), 'KYC_AUDIT',
            OLD.kyc_status, NEW.kyc_status, CURRENT_USER(), 'Triggered on customer KYC update'
        );
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 4. AFTER INSERT FRAUD ALERT ON TRANSACTIONS (`trg_transactions_fraud_flag`)
-- Automatically flags high-risk incoming transactions into `bank_audit.audit_log`.
-- ----------------------------------------------------------------------------
CREATE TRIGGER trg_transactions_fraud_flag
AFTER INSERT ON transactions
FOR EACH ROW
BEGIN
    IF NEW.login_attempts >= 3 OR NEW.transaction_amount >= 2000.00 THEN
        INSERT INTO bank_audit.audit_log (
            table_name, record_id, action_type, old_value, new_value, changed_by, reason
        ) VALUES (
            'transactions',
            NEW.transaction_id,
            'FRAUD_ALERT',
            NULL,
            CONCAT('Account: ', NEW.account_id, ' | Amount: ', NEW.transaction_amount, ' | Login Attempts: ', NEW.login_attempts),
            CURRENT_USER(),
            CASE
                WHEN NEW.login_attempts >= 3 THEN 'High login attempts (>= 3)'
                ELSE 'High-value transaction (>= 2000.00)'
            END
        );
    END IF;
END$$

DELIMITER ;

-- ----------------------------------------------------------------------------
-- 5. VERIFICATION
-- ----------------------------------------------------------------------------
SELECT
    TRIGGER_NAME,
    EVENT_MANIPULATION AS trigger_event,
    ACTION_TIMING      AS timing,
    EVENT_OBJECT_TABLE AS target_table
FROM information_schema.TRIGGERS
WHERE TRIGGER_SCHEMA = 'bank_prod'
ORDER BY TRIGGER_NAME;