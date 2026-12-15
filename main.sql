-- ============================================================================
-- Auto Repair Shop Database Management System (PostgreSQL)
-- Schema, Constraints, Business-Logic Triggers, and Sample Seed Data
-- ============================================================================

-- 1. Drop Existing Tables (Clean Reset)
DROP TABLE IF EXISTS Payment CASCADE;
DROP TABLE IF EXISTS Invoice CASCADE;
DROP TABLE IF EXISTS repair_order CASCADE;
DROP TABLE IF EXISTS Part CASCADE;
DROP TABLE IF EXISTS Vehicle CASCADE;
DROP TABLE IF EXISTS Customer CASCADE;

-- ============================================================================
-- 2. Table Definitions & Constraints
-- ============================================================================

CREATE TABLE Customer (
    customer_id SERIAL PRIMARY KEY,
    full_name VARCHAR(100) NOT NULL,
    phone CHAR(11) NOT NULL CHECK (phone ~ '^09[0-9]{9}$'), -- Iranian mobile format (11 digits starting with 09)
    email VARCHAR(100) UNIQUE
);

CREATE TABLE Vehicle (
    vin VARCHAR(20) PRIMARY KEY CHECK (vin ~ '^VIN[0-9]+$'),
    plate_no VARCHAR(15) UNIQUE NOT NULL CHECK (plate_no ~ '^[0-9]{2}[A-Z][0-9]{3}-IR$'),
    brand VARCHAR(50),
    model VARCHAR(50),
    model_year INTEGER CHECK (model_year BETWEEN 1980 AND 2035),
    customer_id INTEGER REFERENCES Customer(customer_id) ON DELETE RESTRICT
);

CREATE TABLE Part (
    part_id SERIAL PRIMARY KEY,
    name VARCHAR(100) UNIQUE NOT NULL,
    unit_price DECIMAL(12,2) CHECK (unit_price >= 0),
    stock_qty INTEGER CHECK (stock_qty >= 0)
);

CREATE TABLE repair_order (
    order_id SERIAL PRIMARY KEY,
    opened_at TIMESTAMP NOT NULL,
    status VARCHAR(10) CHECK (status IN ('OPEN', 'CLOSED')),
    closed_at TIMESTAMP,
    labor_cost DECIMAL(12,2) CHECK (labor_cost >= 0),
    part_id INTEGER REFERENCES Part(part_id) ON DELETE RESTRICT,
    part_qty INTEGER CHECK (part_qty > 0),
    vin VARCHAR(20) REFERENCES Vehicle(vin) ON DELETE RESTRICT,
    CONSTRAINT check_status_times CHECK (
        (status = 'OPEN' AND closed_at IS NULL) OR
        (status = 'CLOSED' AND closed_at IS NOT NULL)
    )
);

CREATE TABLE Invoice (
    invoice_id SERIAL PRIMARY KEY,
    order_id INTEGER UNIQUE REFERENCES repair_order(order_id) ON DELETE RESTRICT, -- Max one invoice per repair order
    issued_at TIMESTAMP NOT NULL,
    total_amount DECIMAL(12,2) DEFAULT 0,
    status VARCHAR(10) DEFAULT 'UNPAID' CHECK (status IN ('UNPAID', 'PARTIAL', 'PAID'))
);

CREATE TABLE Payment (
    payment_id SERIAL PRIMARY KEY,
    invoice_id INTEGER REFERENCES Invoice(invoice_id) ON DELETE CASCADE, -- Deleting an invoice cascades to its payments
    paid_at TIMESTAMP NOT NULL,
    amount DECIMAL(12,2) CHECK (amount > 0),
    method VARCHAR(10) CHECK (method IN ('CASH', 'CARD', 'TRANSFER'))
);

-- ============================================================================
-- 3. Trigger Functions & Triggers (Database-Level Business Logic)
-- ============================================================================

-- Stock Inventory Control: validates & deducts stock on insert; restores stock on delete
CREATE OR REPLACE FUNCTION func_stock_control() RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.part_id IS NOT NULL AND NEW.part_qty IS NOT NULL THEN
            IF (SELECT stock_qty FROM Part WHERE part_id = NEW.part_id) < NEW.part_qty THEN
                RAISE EXCEPTION 'Not enough part quantity in stock!';
            END IF;
            UPDATE Part
            SET stock_qty = stock_qty - NEW.part_qty
            WHERE part_id = NEW.part_id;
        END IF;
        RETURN NEW;
    ELSIF TG_OP = 'DELETE' THEN
        IF OLD.part_id IS NOT NULL AND OLD.part_qty IS NOT NULL THEN
            UPDATE Part
            SET stock_qty = stock_qty + OLD.part_qty
            WHERE part_id = OLD.part_id;
        END IF;
        RETURN OLD;
    END IF;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_stock
BEFORE INSERT OR DELETE ON repair_order
FOR EACH ROW EXECUTE FUNCTION func_stock_control();

-- Automatic Invoice Calculation & Tamper Protection
CREATE OR REPLACE FUNCTION func_invoice_auto_calc() RETURNS TRIGGER AS $$
DECLARE
    v_labor DECIMAL(12,2);
    v_p_price DECIMAL(12,2);
    v_p_qty INTEGER;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.total_amount IS DISTINCT FROM OLD.total_amount THEN
            RAISE EXCEPTION 'Manually changing the invoice total amount is not allowed.';
        END IF;
        RETURN NEW;
    END IF;

    SELECT COALESCE(labor_cost, 0), COALESCE(part_qty, 0)
    INTO v_labor, v_p_qty
    FROM repair_order
    WHERE order_id = NEW.order_id;

    SELECT COALESCE(unit_price, 0)
    INTO v_p_price
    FROM Part
    WHERE part_id = (SELECT part_id FROM repair_order WHERE order_id = NEW.order_id);

    NEW.total_amount := v_labor + (v_p_qty * COALESCE(v_p_price, 0));
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_invoice
BEFORE INSERT OR UPDATE ON Invoice
FOR EACH ROW EXECUTE FUNCTION func_invoice_auto_calc();

-- Payment Validation: prevents overpayment and duplicate payments on paid invoices
CREATE OR REPLACE FUNCTION func_payment_logic() RETURNS TRIGGER AS $$
DECLARE
    v_total DECIMAL(12,2);
    v_paid DECIMAL(12,2);
    v_status VARCHAR(10);
BEGIN
    SELECT total_amount, status INTO v_total, v_status
    FROM Invoice
    WHERE invoice_id = NEW.invoice_id;

    SELECT COALESCE(SUM(amount), 0) INTO v_paid
    FROM Payment
    WHERE invoice_id = NEW.invoice_id;

    IF v_status = 'PAID' THEN
        RAISE EXCEPTION 'This invoice has already been paid.';
    END IF;

    IF (v_paid + NEW.amount) > v_total THEN
        RAISE EXCEPTION 'Total payments exceed the invoice amount.';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_pay_check
BEFORE INSERT ON Payment
FOR EACH ROW EXECUTE FUNCTION func_payment_logic();

-- Invoice Status Synchronization after each valid payment
CREATE OR REPLACE FUNCTION func_after_payment() RETURNS TRIGGER AS $$
BEGIN
    UPDATE Invoice
    SET status = CASE
        WHEN (SELECT COALESCE(SUM(amount), 0)
              FROM Payment
              WHERE invoice_id = NEW.invoice_id) >= total_amount THEN 'PAID'
        ELSE 'PARTIAL'
    END
    WHERE invoice_id = NEW.invoice_id;

    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_pay_update
AFTER INSERT ON Payment
FOR EACH ROW EXECUTE FUNCTION func_after_payment();

-- ============================================================================
-- 4. Sample Seed Data
-- ============================================================================

INSERT INTO Customer (full_name, phone, email) VALUES
('Ali Ahmadi', '09121111111', 'ali@example.com'),
('Sara Mohammadi', '09122222222', 'sara@example.com'),
('Reza Karimi', '09123333333', 'reza@example.com');

INSERT INTO Vehicle (vin, plate_no, brand, model, model_year, customer_id) VALUES
('VIN1001', '11A111-IR', 'Honda', 'Accord', 2012, 1),
('VIN1002', '22B222-IR', 'Chrysler', '300', 2016, 2),
('VIN1003', '33C333-IR', 'Honda', 'Civic', 2018, 3);

INSERT INTO Part (name, unit_price, stock_qty) VALUES
('Brake Pad Set', 80.00, 5),
('Oil Filter', 12.00, 10),
('AC Gas Can', 25.00, 3);

INSERT INTO repair_order (opened_at, status, labor_cost, part_id, part_qty, vin) VALUES
(NOW(), 'OPEN', 120.00, 1, 2, 'VIN1001'),
(NOW(), 'OPEN', 50.00, 2, 1, 'VIN1002');

-- ============================================================================
-- 5. Verification Queries
-- ============================================================================

SELECT * FROM Customer;
SELECT * FROM Vehicle;
SELECT * FROM Part;
SELECT * FROM repair_order;
SELECT * FROM Invoice;
SELECT * FROM Payment;
