
-- Car Rental Database Full Schema and Sample Data
CREATE DATABASE IF NOT EXISTS car_rental CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE car_rental;

-- =======================
-- Reference Tables
-- =======================
CREATE TABLE country (
  country_code  VARCHAR(2) PRIMARY KEY,
  country_name  VARCHAR(100) NOT NULL
) ENGINE=InnoDB;

CREATE TABLE state_region (
  state_code    VARCHAR(3) PRIMARY KEY,
  state_name    VARCHAR(100) NOT NULL,
  country_code  VARCHAR(2) NOT NULL,
  FOREIGN KEY (country_code) REFERENCES country(country_code)
) ENGINE=InnoDB;

INSERT INTO country VALUES
('US','United States'),('CA','Canada'),('MX','Mexico'),('UK','United Kingdom'),('FR','France');

INSERT INTO state_region VALUES
('NY','New York','US'),('NC','North Carolina','US'),
('CA','California','US'),('QC','Quebec','CA');

-- =======================
-- Customers
-- =======================
CREATE TABLE customer (
  customer_id BIGINT AUTO_INCREMENT PRIMARY KEY,
  first_name VARCHAR(20) NOT NULL,
  last_name VARCHAR(20) NOT NULL,
  user_name VARCHAR(30),
  email VARCHAR(100),
  phone VARCHAR(20),
  address_line1 VARCHAR(120) NOT NULL,
  address_line2 VARCHAR(120),
  city VARCHAR(50) NOT NULL,
  state_code VARCHAR(3),
  country_code VARCHAR(2) NOT NULL,
  region VARCHAR(50) NOT NULL,
  postal_code VARCHAR(10),
  zip_code VARCHAR(10),
  drivers_license_no VARCHAR(20),
  birth_date DATE,
  is_customer BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  FOREIGN KEY (country_code) REFERENCES country(country_code),
  FOREIGN KEY (state_code) REFERENCES state_region(state_code)
);

INSERT INTO customer (first_name, last_name, user_name, email, phone, address_line1, city, state_code, country_code, region, postal_code, zip_code, drivers_license_no, birth_date)
VALUES 
('John','Doe','jdoe','jdoe@email.com','5551234567','123 Main St','Hickory','NC','US','Southeast','28601','28601','D123456','2000-05-21'),
('Jane','Smith','jsmith','jsmith@email.com','5559876543','456 Oak Ave','Raleigh','NC','US','Southeast','27513','27513','S654321','1998-08-15');

-- =======================
-- Vehicles
-- =======================
CREATE TABLE vehicle (
  vehicle_id BIGINT AUTO_INCREMENT PRIMARY KEY,
  vin VARCHAR(17) UNIQUE,
  make VARCHAR(40) NOT NULL,
  model VARCHAR(60) NOT NULL,
  model_year SMALLINT NOT NULL,
  color VARCHAR(30),
  vehicle_type VARCHAR(40),
  transmission ENUM('Automatic','Manual') DEFAULT 'Automatic',
  seats TINYINT,
  mileage INT,
  daily_rate DECIMAL(10,2) NOT NULL,
  location_code VARCHAR(20),
  status ENUM('AVAILABLE','RENTED','MAINTENANCE','UNAVAILABLE') DEFAULT 'AVAILABLE',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

INSERT INTO vehicle (vin, make, model, model_year, color, vehicle_type, transmission, seats, mileage, daily_rate, location_code)
VALUES
('1HGCM82633A123456','Honda','Civic',2021,'Blue','Sedan','Automatic',5,12000,49.99,'Hickory-01'),
('1N4AL3AP2GC123457','Nissan','Altima',2020,'Silver','Sedan','Automatic',5,25000,44.99,'Hickory-01'),
('2FMPK4J98LBA12345','Ford','Escape',2022,'Red','SUV','Automatic',5,8000,59.99,'Hickory-01'),
('1C4PJLCB6JD123458','Jeep','Cherokee',2021,'Black','SUV','Automatic',5,15000,64.99,'Hickory-02'),
('1FTFW1RG1MFB12345','Ford','F-150',2021,'White','Truck','Automatic',5,10000,79.99,'Hickory-02');

-- =======================
-- Rental Agreements
-- =======================
CREATE TABLE rental_agreement (
  rental_id BIGINT AUTO_INCREMENT PRIMARY KEY,
  customer_id BIGINT NOT NULL,
  agreement_no VARCHAR(30) UNIQUE NOT NULL,
  start_datetime DATETIME NOT NULL,
  end_datetime DATETIME NOT NULL,
  pickup_location VARCHAR(50),
  dropoff_location VARCHAR(50),
  base_amount DECIMAL(10,2) DEFAULT 0.00,
  tax_amount DECIMAL(10,2) DEFAULT 0.00,
  fee_amount DECIMAL(10,2) DEFAULT 0.00,
  total_amount DECIMAL(10,2) DEFAULT 0.00,
  status ENUM('PENDING','ACTIVE','CLOSED','CANCELLED') DEFAULT 'PENDING',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  FOREIGN KEY (customer_id) REFERENCES customer(customer_id)
);

CREATE TABLE rental_agreement_item (
  rental_item_id BIGINT AUTO_INCREMENT PRIMARY KEY,
  rental_id BIGINT NOT NULL,
  vehicle_id BIGINT NOT NULL,
  daily_rate DECIMAL(10,2) NOT NULL,
  planned_days INT NOT NULL,
  planned_amount DECIMAL(10,2) AS (daily_rate * planned_days) STORED,
  FOREIGN KEY (rental_id) REFERENCES rental_agreement(rental_id) ON DELETE CASCADE,
  FOREIGN KEY (vehicle_id) REFERENCES vehicle(vehicle_id)
);

-- Sample rental
INSERT INTO rental_agreement (customer_id, agreement_no, start_datetime, end_datetime, pickup_location, dropoff_location, status)
VALUES (1, 'RA-2025-000001', '2025-10-20 10:00:00', '2025-10-23 10:00:00', 'Hickory-01', 'Hickory-01', 'ACTIVE');

SET @rid = LAST_INSERT_ID();

INSERT INTO rental_agreement_item (rental_id, vehicle_id, daily_rate, planned_days)
VALUES (@rid, 3, 59.99, 3);

UPDATE rental_agreement ra
JOIN (
  SELECT rental_id, SUM(planned_amount) AS base FROM rental_agreement_item GROUP BY rental_id
) x ON ra.rental_id = x.rental_id
SET ra.base_amount = x.base,
    ra.tax_amount = ROUND(x.base * 0.08,2),
    ra.fee_amount = 15.00,
    ra.total_amount = ROUND(x.base * 1.08,2) + 15.00;

UPDATE vehicle SET status='RENTED' WHERE vehicle_id=3;

-- =======================
-- Payments
-- =======================
CREATE TABLE payment (
  payment_id BIGINT AUTO_INCREMENT PRIMARY KEY,
  rental_id BIGINT NOT NULL,
  customer_id BIGINT NOT NULL,
  amount DECIMAL(10,2) NOT NULL,
  currency CHAR(3) DEFAULT 'USD',
  payment_time DATETIME DEFAULT CURRENT_TIMESTAMP,
  status ENUM('AUTHORIZED','CAPTURED','REFUNDED','FAILED') DEFAULT 'CAPTURED',
  reference_code VARCHAR(64),
  FOREIGN KEY (rental_id) REFERENCES rental_agreement(rental_id),
  FOREIGN KEY (customer_id) REFERENCES customer(customer_id)
);

INSERT INTO payment (rental_id, customer_id, amount, reference_code)
VALUES (@rid, 1, (SELECT total_amount FROM rental_agreement WHERE rental_id=@rid), 'PAY-1001');
