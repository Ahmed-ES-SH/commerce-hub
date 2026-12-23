-- Verifies the late-payment auto-refund fix. Run against a fresh DB loaded with a schema file:
--   psql -v ON_ERROR_STOP=0 -d <db> -f verify-late-payment-refund.sql
-- Each step prints SUCCEEDED or REJECTED. On v5 expect: 3 REJECTED, 4-6 SUCCEEDED, 7-9 REJECTED.
\set QUIET on
\pset tuples_only on
\pset footer off
INSERT INTO users (id, name, email, password) VALUES (1, 'Owner', 'owner@example.com', 'x'), (2, 'Customer', 'cust@example.com', 'x');
INSERT INTO stores (id, owner_id, name, slug) VALUES (1, 1, 'Store', 'store');
INSERT INTO coupons (id, store_id, code, type, percent_bps, usage_limit) VALUES (1, 1, 'SAVE10', 'percentage', 1000, 100);

CREATE FUNCTION pg_temp.new_order(p_id bigint, p_status text) RETURNS void LANGUAGE sql AS $$
    INSERT INTO orders (id, user_id, store_id, status, subtotal_cents, discount_cents, shipping_cents, tax_cents,
                        grand_total_cents, platform_fee_cents, tax_rate_bps, platform_fee_bps, coupon_id, coupon_code,
                        shipping_address, reserved_until, paid_at, payment_status)
    VALUES (p_id, 2, 1, 'pending_payment', 10000, 1000, 500, 0, 9500, 450, 0, 500, 1, 'SAVE10',
            '{"recipient_name":"C","line1":"1 St","city":"X","postal_code":"1","country":"US"}', now() + interval '30 min', NULL, 'unpaid');
$$;

-- 1. Order 10 uses SAVE10, then expires unpaid (coupon slot freed by the index predicate).
SELECT pg_temp.new_order(10, 'pending_payment');
UPDATE orders SET status = 'expired', expired_at = now() WHERE id = 10;
-- 2. Customer reuses SAVE10 on order 11, pays, order confirmed.
SELECT pg_temp.new_order(11, 'pending_payment');
UPDATE orders SET status = 'confirmed', payment_status = 'paid', paid_at = now() WHERE id = 11;
SELECT 'setup done: order 10 expired, order 11 confirmed with the same coupon';

-- 3. Late payment for order 10 arrives (ORDER_NOT_PAYABLE). Old v4 path: status -> cancelled.
BEGIN;
DO $$ BEGIN
    UPDATE orders SET status = 'cancelled', payment_status = 'refund_pending', paid_at = now(),
                      cancelled_at = now(), refund_requested_at = now() WHERE id = 10;
    RAISE NOTICE 'step 3 old path (expired -> cancelled): update SUCCEEDED';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'step 3 old path (expired -> cancelled): REJECTED: % (%)', SQLERRM, SQLSTATE;
END $$;
ROLLBACK;

-- 4. v5 path: status stays expired, refund runs on the payment axis.
DO $$ BEGIN
    UPDATE orders SET payment_status = 'refund_pending', paid_at = now(), refund_requested_at = now() WHERE id = 10;
    INSERT INTO order_status_history (order_id, axis, from_value, to_value, actor_type, reason) VALUES
        (10, 'payment_status', 'unpaid', 'paid', 'stripe', NULL),
        (10, 'payment_status', 'paid', 'refund_pending', 'system', 'ORDER_NOT_PAYABLE');
    UPDATE orders SET payment_status = 'refunded', refunded_at = now() WHERE id = 10;
    RAISE NOTICE 'step 4 v5 path (expired + refund_pending -> refunded): SUCCEEDED';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'step 4 v5 path: REJECTED: % (%)', SQLERRM, SQLSTATE;
END $$;

-- 5. AMOUNT_MISMATCH on a still-pending order: pending_payment -> cancelled keeps its own coupon slot.
--    (order 13 has no coupon: the customer already holds the SAVE10 slot through order 11)
DO $$ BEGIN
    INSERT INTO orders (id, user_id, store_id, subtotal_cents, discount_cents, shipping_cents, tax_cents,
                        grand_total_cents, platform_fee_cents, tax_rate_bps, platform_fee_bps,
                        shipping_address, reserved_until)
    VALUES (13, 2, 1, 10000, 0, 500, 0, 10500, 500, 0, 500,
            '{"recipient_name":"C","line1":"1 St","city":"X","postal_code":"1","country":"US"}', now() + interval '30 min');
    UPDATE orders SET status = 'cancelled', payment_status = 'refund_pending', paid_at = now(),
                      cancelled_at = now(), refund_requested_at = now() WHERE id = 13;
    RAISE NOTICE 'step 5 pending_payment -> cancelled (AMOUNT_MISMATCH): SUCCEEDED';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'step 5 pending_payment -> cancelled: REJECTED: % (%)', SQLERRM, SQLSTATE;
END $$;

-- 6. confirmed -> cancelled (normal §10.4 cancellation) still works.
DO $$ BEGIN
    UPDATE orders SET status = 'cancelled', payment_status = 'refund_pending', cancelled_at = now(), refund_requested_at = now() WHERE id = 11;
    RAISE NOTICE 'step 6 confirmed -> cancelled: SUCCEEDED';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'step 6 confirmed -> cancelled: REJECTED: % (%)', SQLERRM, SQLSTATE;
END $$;

-- 7. Coupon slot after a paid cancellation is NOT freed (§10.4 / §11 rule): a new order with SAVE10 must fail.
DO $$ BEGIN
    PERFORM pg_temp.new_order(14, 'pending_payment');
    RAISE NOTICE 'step 7 reuse coupon after paid cancellation: SUCCEEDED (slot was freed)';
EXCEPTION WHEN unique_violation THEN
    RAISE NOTICE 'step 7 reuse coupon after paid cancellation: REJECTED by % (slot kept)', SQLERRM;
END $$;

-- 8. Terminal states: cancelled -> confirmed and expired -> confirmed must be rejected.
DO $$ BEGIN
    UPDATE orders SET status = 'confirmed', payment_status = 'paid' WHERE id = 11;
    RAISE NOTICE 'step 8a cancelled -> confirmed: SUCCEEDED';
EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'step 8a cancelled -> confirmed: REJECTED: %', SQLERRM; END $$;
DO $$ BEGIN
    UPDATE orders SET status = 'confirmed', payment_status = 'paid' WHERE id = 10;
    RAISE NOTICE 'step 8b expired -> confirmed: SUCCEEDED';
EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'step 8b expired -> confirmed: REJECTED: %', SQLERRM; END $$;

-- 9. History rows on the status axis must be legal transitions.
DO $$ BEGIN
    INSERT INTO order_status_history (order_id, axis, from_value, to_value, actor_type, reason)
    VALUES (10, 'status', 'expired', 'cancelled', 'system', 'ORDER_NOT_PAYABLE');
    RAISE NOTICE 'step 9 history expired -> cancelled: ACCEPTED';
EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'step 9 history expired -> cancelled: REJECTED: %', SQLERRM; END $$;

SELECT format('final: order %s status=%s payment=%s', id, status, payment_status) FROM orders ORDER BY id;
