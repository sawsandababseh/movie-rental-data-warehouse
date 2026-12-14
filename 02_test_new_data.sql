-- =====================================================================
-- 02_test_new_data.sql
-- Simulates NEW business activity in the OLTP database (sakila).
-- Run it AFTER the first ETL run, then run the ETL notebook again:
-- the new rows must appear in the Data Warehouse (and nothing is duplicated).
-- =====================================================================
USE sakila;

-- Test A: a new rental + its payment for an EXISTING customer and film
INSERT INTO rental (rental_date, inventory_id, customer_id, return_date, staff_id)
VALUES (NOW(), 1, 1, NULL, 1);
SET @rid1 = LAST_INSERT_ID();
INSERT INTO payment (customer_id, staff_id, rental_id, amount, payment_date)
VALUES (1, 1, @rid1, 4.99, NOW());

-- Test B (optional): a NEW customer who rents a film (tests a new dimension row)
INSERT INTO customer (store_id, first_name, last_name, email, address_id, active, create_date)
VALUES (1, 'TEST', 'STUDENT', 'test.student@example.com', 5, 1, NOW());
SET @cid = LAST_INSERT_ID();
INSERT INTO rental (rental_date, inventory_id, customer_id, return_date, staff_id)
VALUES (NOW(), 2, @cid, NULL, 1);
SET @rid2 = LAST_INSERT_ID();
INSERT INTO payment (customer_id, staff_id, rental_id, amount, payment_date)
VALUES (@cid, 1, @rid2, 2.99, NOW());

-- Expected in OLTP now: rental 16046, payment 16046, customer 600
SELECT (SELECT COUNT(*) FROM rental)   AS rentals,
       (SELECT COUNT(*) FROM payment)  AS payments,
       (SELECT COUNT(*) FROM customer) AS customers;
