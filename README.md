# Auto Repair Shop Database (PostgreSQL)

A relational database schema and automated business-logic layer built in **PostgreSQL (PL/pgSQL)** for managing an auto repair shop's core operations—covering customers, vehicles, spare parts inventory, repair orders, invoicing, and partial/full payments.

## Schema Overview

The database consists of 6 normalized tables with strict domain validation (`CHECK` + regular expressions) and referential integrity (`ON DELETE RESTRICT` / `ON DELETE CASCADE`):

| Table | Purpose & Key Constraints |
| :--- | :--- |
| **`Customer`** | Stores client details with unique emails and regex-validated phone numbers (`^09[0-9]{9}$`). |
| **`Vehicle`** | Tracks vehicles by `VIN` (`^VIN[0-9]+$`), unique license plates (`^[0-9]{2}[A-Z][0-9]{3}-IR$`), model year bounds (`1980–2035`), and owner reference (`ON DELETE RESTRICT`). |
| **`Part`** | Manages spare part catalog, non-negative unit prices, and live stock quantities. |
| **`repair_order`** | Logs service orders linked to vehicles and parts, enforcing consistency between `status` (`OPEN`/`CLOSED`) and `closed_at` timestamps. |
| **`Invoice`** | Enforces a 1-to-1 relationship with `repair_order` (`UNIQUE order_id`) and tracks payment state (`UNPAID`, `PARTIAL`, `PAID`). |
| **`Payment`** | Records installment or full payments (`CASH`, `CARD`, `TRANSFER`) with cascading deletion when a parent invoice is removed. |

## Database-Level Business Logic (PL/pgSQL Triggers)

- **`trg_stock` (`BEFORE INSERT OR DELETE` on `repair_order`):** Verifies sufficient spare part stock before creating a repair order, automatically deducts used quantities, and restores inventory if an order is deleted.
- **`trg_invoice` (`BEFORE INSERT OR UPDATE` on `Invoice`):** Automatically computes `total_amount` from `labor_cost + (part_qty × unit_price)` upon creation and blocks manual tampering with invoice totals on updates.
- **`trg_pay_check` (`BEFORE INSERT` on `Payment`):** Rejects payments on already `PAID` invoices and prevents cumulative payments from exceeding the invoice total.
- **`trg_pay_update` (`AFTER INSERT` on `Payment`):** Automatically transitions the parent invoice status to `PARTIAL` or `PAID` based on the cumulative sum of recorded payments.

## Project Structure

- `schema.sql` — Complete PostgreSQL DDL, PL/pgSQL trigger functions, sample seed data, and verification queries.

## How to Run

Requires **PostgreSQL 12+**.

1. Create a new database:

```bash
createdb auto_repair_shop
```

2. Execute the schema and seed script:

```bash
psql -d auto_repair_shop -f schema.sql
```

*(Alternatively, open and execute `schema.sql` directly inside **pgAdmin** or **DBeaver**.)*
