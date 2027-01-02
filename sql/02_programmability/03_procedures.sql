/* ============================================================================
 * File:         sql/02_programmability/03_procedures.sql
 * Project:      Banking System — Python-Driven UI for Advanced SQL Operations
 * Stack:        MySQL 8.0+ & Streamlit
 * Contributor:  Anjali Gupta
 * Created Date: 2027-01-02
 * Description:  Creates 6 ACID transactional stored procedures inside
 *               `bank_prod` to power `app/pages/2_Operations.py` and
 *               `app/pages/3_Manage_Records.py`:
 *               1) `sp_transfer_funds`        -> Atomic transfer with fee & lock
 *               2) `sp_deposit_or_withdraw`   -> Cash/ATM deposit or withdrawal
 *               3) `sp_toggle_account_status` -> Freeze/unfreeze/close + audit
 *               4) `sp_update_kyc_status`     -> Safe KYC update + audit log
 *               5) `sp_disburse_loan`         -> Loan creation, credit & schedule
 *               6) `sp_pay_loan_emi`          -> Pay oldest overdue/pending EMI
 *
 * Prerequisites:
 *   1. `01_tables.sql`, `02_seed_load.sql`, and `02_functions.sql` executed.
 * ============================================================================ */

USE bank_prod;

DROP PROCEDURE IF EXISTS sp_transfer_funds;
DROP PROCEDURE IF EXISTS sp_deposit_or_withdraw;
DROP PROCEDURE IF EXISTS sp_toggle_account_status;
DROP PROCEDURE IF EXISTS sp_update_kyc_status;
DROP PROCEDURE IF EXISTS sp_disburse_loan;
DROP PROCEDURE IF EXISTS sp_pay_loan_emi;

DELIMITER $$

-- ----------------------------------------------------------------------------
-- 1. ATOMIC FUND TRANSFER (`sp_transfer_funds`)
-- Locks both account rows (FOR UPDATE), applies `fn_calculate_txn_fee`,
-- debits sender, credits receiver, and inserts matching ledger entries.
-- ----------------------------------------------------------------------------


DELIMITER $$

CREATE PROCEDURE sp_transfer_funds (
    IN p_from_acc VARCHAR(20),
    IN p_to_acc   VARCHAR(20),
    IN p_amount   DECIMAL(14,2),
    IN p_channel  VARCHAR(30),
    IN p_location VARCHAR(100)
)
BEGIN
    DECLARE v_from_status  VARCHAR(20);
    DECLARE v_to_status    VARCHAR(20);
    DECLARE v_from_balance DECIMAL(14,2);
    DECLARE v_to_balance   DECIMAL(14,2);
    DECLARE v_fee          DECIMAL(10,2);
    DECLARE v_total_debit  DECIMAL(14,2);
    DECLARE v_txn_debit_id VARCHAR(30);
    DECLARE v_txn_cred_id  VARCHAR(30);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_from_acc = p_to_acc THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Validation Error: Source and destination accounts must differ.';
    END IF;

    IF p_amount IS NULL OR p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Validation Error: Transfer amount must be greater than zero.';
    END IF;

    SET v_fee         = fn_calculate_txn_fee(p_channel, p_amount);
    SET v_total_debit = p_amount + v_fee;

    START TRANSACTION;

    -- Lock source account
    SELECT status, balance INTO v_from_status, v_from_balance
    FROM accounts WHERE account_id = p_from_acc FOR UPDATE;

    IF v_from_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Source account not found.';
    END IF;
    IF v_from_status <> 'ACTIVE' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Source account is not ACTIVE.';
    END IF;
    IF v_from_balance < v_total_debit THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Insufficient balance (including fee).';
    END IF;

    -- Lock destination account
    SELECT status, balance INTO v_to_status, v_to_balance
    FROM accounts WHERE account_id = p_to_acc FOR UPDATE;

    IF v_to_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Destination account not found.';
    END IF;
    IF v_to_status <> 'ACTIVE' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Error: Destination account is not ACTIVE.';
    END IF;

    -- Update balances
    UPDATE accounts SET balance = balance - v_total_debit WHERE account_id = p_from_acc;
    UPDATE accounts SET balance = balance + p_amount      WHERE account_id = p_to_acc;

    -- Generate unique transaction IDs
    SET v_txn_debit_id = CONCAT('TXD', DATE_FORMAT(NOW(), '%y%m%d%H%i%s'), LPAD(FLOOR(RAND() * 999), 3, '0'));
    SET v_txn_cred_id  = CONCAT('TXC', DATE_FORMAT(NOW(), '%y%m%d%H%i%s'), LPAD(FLOOR(RAND() * 999), 3, '0'));

    -- Insert Debit ledger entry
    INSERT INTO transactions (
        transaction_id, account_id, transaction_amount, transaction_date,
        transaction_type, channel, location, merchant_id, login_attempts, balance_after
    ) VALUES (
        v_txn_debit_id, p_from_acc, v_total_debit, NOW(),
        'Debit', COALESCE(p_channel, 'Online'), COALESCE(NULLIF(TRIM(p_location), ''), 'Digital'),
        p_to_acc, 1, v_from_balance - v_total_debit
    );

    -- Insert Credit ledger entry
    INSERT INTO transactions (
        transaction_id, account_id, transaction_amount, transaction_date,
        transaction_type, channel, location, merchant_id, login_attempts, balance_after
    ) VALUES (
        v_txn_cred_id, p_to_acc, p_amount, NOW(),
        'Credit', COALESCE(p_channel, 'Online'), COALESCE(NULLIF(TRIM(p_location), ''), 'Digital'),
        p_from_acc, 1, v_to_balance + p_amount
    );

    COMMIT;

END$$

-- ----------------------------------------------------------------------------
-- 2. DEPOSIT OR WITHDRAW (`sp_deposit_or_withdraw`)
-- Handles Credit (deposit) or Debit (withdrawal) with balance validation.
-- ----------------------------------------------------------------------------
CREATE PROCEDURE sp_deposit_or_withdraw (
    IN p_account_id VARCHAR(20),
    IN p_txn_type   VARCHAR(20),
    IN p_amount     DECIMAL(14,2),
    IN p_channel    VARCHAR(30),
    IN p_location   VARCHAR(100)
)
BEGIN
    DECLARE v_status      VARCHAR(20);
    DECLARE v_balance     DECIMAL(14,2);
    DECLARE v_new_balance DECIMAL(14,2);
    DECLARE v_txn_id      VARCHAR(30);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_txn_type NOT IN ('Credit', 'Debit') THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: txn_type must be Credit or Debit.';
    END IF;
    
    IF p_amount IS NULL OR p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Amount must be greater than zero.';
    END IF;

    START TRANSACTION;

    SELECT status, balance INTO v_status, v_balance
    FROM accounts WHERE account_id = p_account_id FOR UPDATE;

    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Account not found.';
    END IF;
    
    IF v_status <> 'ACTIVE' THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Account is not ACTIVE.';
    END IF;

    IF p_txn_type = 'Debit' THEN
        IF v_balance < p_amount THEN
            SIGNAL SQLSTATE '45000' 
				SET MESSAGE_TEXT = 'Error: Insufficient balance for withdrawal.';
        END IF;
        
        SET v_new_balance = v_balance - p_amount;
    ELSE
        SET v_new_balance = v_balance + p_amount;
    END IF;

    UPDATE accounts SET balance = v_new_balance 
    WHERE account_id = p_account_id;

    SET v_txn_id = CONCAT('TXN', DATE_FORMAT(NOW(), '%y%m%d%H%i%s'), LPAD(FLOOR(RAND() * 999), 3, '0'));

    INSERT INTO transactions (
        transaction_id, account_id, transaction_amount, transaction_date,
        transaction_type, channel, location, login_attempts, balance_after
    ) VALUES (
        v_txn_id, p_account_id, p_amount, NOW(),
        p_txn_type, COALESCE(p_channel, 'Branch'), COALESCE(p_location, 'Mumbai'), 1, v_new_balance
    );

    COMMIT;

    SELECT
        v_txn_id      AS transaction_id,
        p_account_id  AS account_id,
        p_txn_type    AS transaction_type,
        p_amount      AS amount,
        v_new_balance AS updated_balance,
        'SUCCESS'     AS status;
END$$


-- ----------------------------------------------------------------------------
-- 3. TOGGLE ACCOUNT STATUS (`sp_toggle_account_status`)
-- Freezes, unfreezes, or closes an account and records the reason in audit_log.
-- ----------------------------------------------------------------------------
CREATE PROCEDURE sp_toggle_account_status (
    IN p_account_id VARCHAR(20),
    IN p_new_status VARCHAR(20),
    IN p_reason     VARCHAR(255)
)
BEGIN
    DECLARE v_old_status VARCHAR(20);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_new_status NOT IN ('ACTIVE', 'FROZEN', 'CLOSED') THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Status must be ACTIVE, FROZEN, or CLOSED.';
    END IF;

    START TRANSACTION;

    SELECT status INTO v_old_status FROM accounts 
    WHERE account_id = p_account_id FOR UPDATE;

    IF v_old_status IS NULL THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Account not found.';
    END IF;

    UPDATE accounts SET status = p_new_status 
    WHERE account_id = p_account_id;

    INSERT INTO bank_audit.audit_log (
        table_name, record_id, action_type, old_value, new_value, changed_by, reason
    ) VALUES (
        'accounts', p_account_id, 'STATUS_CHANGE', v_old_status, p_new_status,
        CURRENT_USER(), COALESCE(p_reason, 'Updated via Streamlit console')
    );

    COMMIT;

    SELECT 
		p_account_id AS account_id,
		v_old_status AS old_status, 
        p_new_status AS new_status, 
        'SUCCESS' AS status;
END$$

-- ----------------------------------------------------------------------------
-- 4. UPDATE KYC STATUS (`sp_update_kyc_status`)
-- Safely updates customer KYC status and writes to `bank_audit.audit_log`.
-- ----------------------------------------------------------------------------
CREATE PROCEDURE sp_update_kyc_status (
    IN p_customer_id INT,
    IN p_new_status  VARCHAR(20),
    IN p_reason      VARCHAR(255)
)
BEGIN
    DECLARE v_old_status VARCHAR(20);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_new_status NOT IN ('PENDING', 'VERIFIED', 'REJECTED') THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: KYC status must be PENDING, VERIFIED, or REJECTED.';
    END IF;

    START TRANSACTION;

    SELECT kyc_status INTO v_old_status FROM customers 
    WHERE customer_id = p_customer_id FOR UPDATE;

    IF v_old_status IS NULL THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Customer not found.';
    END IF;

    UPDATE customers SET kyc_status = p_new_status 
    WHERE customer_id = p_customer_id;

    INSERT INTO bank_audit.audit_log (
        table_name, record_id, action_type, old_value, new_value, changed_by, reason
    ) VALUES (
        'customers', CAST(p_customer_id AS CHAR), 'KYC_UPDATE', v_old_status, p_new_status,
        CURRENT_USER(), COALESCE(p_reason, 'KYC updated via Streamlit console')
    );

    COMMIT;

    SELECT 
		p_customer_id AS customer_id, 
		v_old_status AS old_kyc, 
		p_new_status AS new_kyc, 
		'SUCCESS' AS status;
    
END$$

-- ----------------------------------------------------------------------------
-- 5. DISBURSE NEW LOAN (`sp_disburse_loan`)
-- Computes EMI using `fn_calculate_emi`, inserts loan, credits account,
-- logs the credit transaction, and generates the first 3 repayment rows.
-- ----------------------------------------------------------------------------
CREATE PROCEDURE sp_disburse_loan (
    IN p_customer_id INT,
    IN p_account_id  VARCHAR(20),
    IN p_purpose     VARCHAR(100),
    IN p_amount      DECIMAL(14,2),
    IN p_rate        DECIMAL(5,2),
    IN p_term_months INT
)
BEGIN
    DECLARE v_acc_status  VARCHAR(20);
    DECLARE v_acc_balance DECIMAL(14,2);
    DECLARE v_emi         DECIMAL(12,2);
    DECLARE v_loan_id     INT;
    DECLARE v_txn_id      VARCHAR(30);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_amount IS NULL OR p_amount <= 0 OR p_term_months IS NULL OR p_term_months <= 0 THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Loan amount and term must be positive.';
    END IF;

    SET v_emi = fn_calculate_emi(p_amount, p_rate, p_term_months);

    START TRANSACTION;

    SELECT status, balance INTO v_acc_status, v_acc_balance
    FROM accounts WHERE account_id = p_account_id AND customer_id = p_customer_id FOR UPDATE;

    IF v_acc_status IS NULL THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Account does not exist for this customer.';
    END IF;
    
    IF v_acc_status <> 'ACTIVE' THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Target account must be ACTIVE.';
    END IF;

    INSERT INTO loans (
        customer_id, account_id, loan_purpose, loan_amount, interest_rate,
        loan_term_months, installment_emi, status, disbursed_date
    ) VALUES (
        p_customer_id, p_account_id, p_purpose, p_amount, p_rate,
        p_term_months, v_emi, 'ACTIVE', CURDATE()
    );

    SET v_loan_id = LAST_INSERT_ID();

    UPDATE accounts SET balance = balance + p_amount 
    WHERE account_id = p_account_id;

    SET v_txn_id = CONCAT('TXL', DATE_FORMAT(NOW(), '%y%m%d%H%i%s'), LPAD(FLOOR(RAND() * 999), 3, '0'));

    INSERT INTO transactions (
        transaction_id, account_id, transaction_amount, transaction_date,
        transaction_type, channel, location, login_attempts, balance_after
    ) VALUES (
        v_txn_id, p_account_id, p_amount, NOW(),
        'Credit', 'Branch', CONCAT('Loan Disbursal #', v_loan_id), 1, v_acc_balance + p_amount
    );

    -- Seed first 3 monthly repayment rows
    INSERT INTO loan_repayments (loan_id, installment_no, due_date, amount_due, amount_paid, status)
    VALUES
        (v_loan_id, 1, DATE_ADD(CURDATE(), INTERVAL 1 MONTH), v_emi, 0.00, 'PENDING'),
        (v_loan_id, 2, DATE_ADD(CURDATE(), INTERVAL 2 MONTH), v_emi, 0.00, 'PENDING'),
        (v_loan_id, 3, DATE_ADD(CURDATE(), INTERVAL 3 MONTH), v_emi, 0.00, 'PENDING');

    COMMIT;

    SELECT
        v_loan_id               AS loan_id,
        p_account_id            AS credited_account,
        p_amount                AS disbursed_amount,
        v_emi                   AS monthly_emi,
        v_acc_balance + p_amount AS updated_balance,
        'SUCCESS'               AS status;
END$$

-- ----------------------------------------------------------------------------
-- 6. PAY LOAN EMI (`sp_pay_loan_emi`)
-- Pays the oldest OVERDUE or PENDING installment, debits the account, logs
-- the debit transaction, and marks the loan CLOSED if no installments remain.
-- ----------------------------------------------------------------------------
CREATE PROCEDURE sp_pay_loan_emi (
    IN p_loan_id    INT,
    IN p_account_id VARCHAR(20)
)
BEGIN
    DECLARE v_repay_id    BIGINT;
    DECLARE v_amount_due  DECIMAL(12,2);
    DECLARE v_acc_status  VARCHAR(20);
    DECLARE v_acc_balance DECIMAL(14,2);
    DECLARE v_remaining   INT DEFAULT 0;
    DECLARE v_txn_id      VARCHAR(30);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    -- Find oldest unpaid installment
    SELECT repayment_id, amount_due INTO v_repay_id, v_amount_due
    FROM loan_repayments
    WHERE loan_id = p_loan_id
      AND status IN ('OVERDUE', 'PENDING')
    ORDER BY due_date ASC, installment_no ASC
    LIMIT 1
    FOR UPDATE;

    IF v_repay_id IS NULL THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Info: No pending or overdue EMIs found for this loan.';
    END IF;

    SELECT status, balance INTO v_acc_status, v_acc_balance
    FROM accounts WHERE account_id = p_account_id FOR UPDATE;

    IF v_acc_status IS NULL OR v_acc_status <> 'ACTIVE' THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Account is missing or not ACTIVE.';
    END IF;
    
    IF v_acc_balance < v_amount_due THEN
        SIGNAL SQLSTATE '45000' 
			SET MESSAGE_TEXT = 'Error: Insufficient balance to pay EMI.';
    END IF;

    -- Debit account
    UPDATE accounts SET balance = balance - v_amount_due 
    WHERE account_id = p_account_id;

    -- Mark installment paid
    UPDATE loan_repayments
    SET amount_paid = v_amount_due, paid_date = CURDATE(), status = 'PAID'
    WHERE repayment_id = v_repay_id;

    -- Log debit transaction
    SET v_txn_id = CONCAT('TXE', DATE_FORMAT(NOW(), '%y%m%d%H%i%s'), LPAD(FLOOR(RAND() * 999), 3, '0'));
    INSERT INTO transactions (
        transaction_id, account_id, transaction_amount, transaction_date,
        transaction_type, channel, location, login_attempts, balance_after
    ) VALUES (
        v_txn_id, p_account_id, v_amount_due, NOW(),
        'Debit', 'Online', CONCAT('EMI Payment Loan #', p_loan_id), 1, v_acc_balance - v_amount_due
    );

    -- Close loan if all installments are now paid
    SELECT COUNT(*) INTO v_remaining
    FROM loan_repayments
    WHERE loan_id = p_loan_id AND status IN ('OVERDUE', 'PENDING');

    IF v_remaining = 0 THEN
        UPDATE loans SET status = 'CLOSED' WHERE loan_id = p_loan_id;
    END IF;

    COMMIT;

    SELECT
        v_repay_id                   AS repayment_id,
        p_loan_id                    AS loan_id,
        v_amount_due                 AS amount_paid,
        v_acc_balance - v_amount_due AS updated_balance,
        v_remaining                  AS remaining_emis,
        IF(v_remaining = 0, 'CLOSED', 'ACTIVE') AS loan_status,
        'SUCCESS'                    AS status;
END$$

DELIMITER ;

