/* Generated from the captured source catalog. Do not edit by hand.
   Snapshot: fmcg_initial
   Source schema SHA-256: 5228bbbe761bfabe13f450e2c9295f50cd362c153c8961f5425720ff4a2bb007
   Raw payload columns preserve source names and SQL types; no foreign keys are added.
*/
USE [fmcg];
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF SCHEMA_ID(N'raw') IS NULL THROW 51000, 'Schema raw does not exist. Run sql/00_schemas.sql first.', 1;
IF OBJECT_ID(N'raw.categories', N'U') IS NOT NULL THROW 51001, 'Table raw.categories already exists; refusing to overwrite it.', 1;
IF OBJECT_ID(N'raw.cities', N'U') IS NOT NULL THROW 51001, 'Table raw.cities already exists; refusing to overwrite it.', 1;
IF OBJECT_ID(N'raw.countries', N'U') IS NOT NULL THROW 51001, 'Table raw.countries already exists; refusing to overwrite it.', 1;
IF OBJECT_ID(N'raw.customers', N'U') IS NOT NULL THROW 51001, 'Table raw.customers already exists; refusing to overwrite it.', 1;
IF OBJECT_ID(N'raw.employees', N'U') IS NOT NULL THROW 51001, 'Table raw.employees already exists; refusing to overwrite it.', 1;
IF OBJECT_ID(N'raw.products', N'U') IS NOT NULL THROW 51001, 'Table raw.products already exists; refusing to overwrite it.', 1;
IF OBJECT_ID(N'raw.sales', N'U') IS NOT NULL THROW 51001, 'Table raw.sales already exists; refusing to overwrite it.', 1;

CREATE TABLE [raw].[categories] (
    [category_id] int NOT NULL,
    [category_name] nvarchar(45) NOT NULL,
    [_loaded_at] datetime2(7) NOT NULL CONSTRAINT [DF_raw_categories_loaded_at] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_raw_categories] PRIMARY KEY CLUSTERED ([category_id])
);
CREATE TABLE [raw].[cities] (
    [city_id] int NOT NULL,
    [city_name] nvarchar(45) NOT NULL,
    [zipcode] nvarchar(10) NULL,
    [country_id] int NULL,
    [_loaded_at] datetime2(7) NOT NULL CONSTRAINT [DF_raw_cities_loaded_at] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_raw_cities] PRIMARY KEY CLUSTERED ([city_id])
);
CREATE TABLE [raw].[countries] (
    [country_id] int NOT NULL,
    [country_name] nvarchar(45) NOT NULL,
    [country_code] nvarchar(2) NULL,
    [_loaded_at] datetime2(7) NOT NULL CONSTRAINT [DF_raw_countries_loaded_at] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_raw_countries] PRIMARY KEY CLUSTERED ([country_id])
);
CREATE TABLE [raw].[customers] (
    [customer_id] int NOT NULL,
    [first_name] nvarchar(45) NULL,
    [middle_initial] nvarchar(1) NULL,
    [last_name] nvarchar(45) NULL,
    [city_id] int NULL,
    [address] nvarchar(90) NULL,
    [_loaded_at] datetime2(7) NOT NULL CONSTRAINT [DF_raw_customers_loaded_at] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_raw_customers] PRIMARY KEY CLUSTERED ([customer_id])
);
CREATE TABLE [raw].[employees] (
    [employee_id] int NOT NULL,
    [first_name] nvarchar(45) NULL,
    [middle_initial] nvarchar(1) NULL,
    [last_name] nvarchar(45) NULL,
    [birth_date] date NULL,
    [gender] nvarchar(10) NULL,
    [city_id] int NULL,
    [hire_date] datetime2(7) NULL,
    [_loaded_at] datetime2(7) NOT NULL CONSTRAINT [DF_raw_employees_loaded_at] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_raw_employees] PRIMARY KEY CLUSTERED ([employee_id])
);
CREATE TABLE [raw].[products] (
    [product_id] int NOT NULL,
    [product_name] nvarchar(45) NOT NULL,
    [price] decimal(12,4) NULL,
    [category_id] int NULL,
    [product_class] nvarchar(15) NULL,
    [modify_date] datetime2(7) NULL,
    [resistant] nvarchar(15) NULL,
    [is_allergic] nvarchar(20) NULL,
    [vitality_days] int NULL,
    [_loaded_at] datetime2(7) NOT NULL CONSTRAINT [DF_raw_products_loaded_at] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_raw_products] PRIMARY KEY CLUSTERED ([product_id])
);
CREATE TABLE [raw].[sales] (
    [sales_id] int NOT NULL,
    [salesperson_id] int NULL,
    [customer_id] int NULL,
    [product_id] int NULL,
    [quantity] int NULL,
    [discount] decimal(10,2) NULL,
    [total_price] decimal(12,2) NULL,
    [sales_date] datetime2(7) NULL,
    [transaction_number] nvarchar(25) NULL,
    [_loaded_at] datetime2(7) NOT NULL CONSTRAINT [DF_raw_sales_loaded_at] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_raw_sales] PRIMARY KEY CLUSTERED ([sales_id])
);
COMMIT TRANSACTION;
