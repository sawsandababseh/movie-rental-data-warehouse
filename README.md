# High-Level Data Warehouse Design from an OLTP Movie Rental System

**Data Warehousing / Data Architecture, Dr. Moamin Abughazala**  
**Student: Sawsan Dababsa**

## Contents

- 1. Introduction
- 2. Business Questions
- 3. Dimensional Model Design (3.1 Business Processes, 3.2 Fact Table, 3.3 Dimension Tables, 3.4 Design Decisions)
- 4. Dimensional Model Diagram
- 5. ETL Design (5.1 Extract, 5.2 Transform, 5.3 Load)
- 6. Data Quality Considerations
- 7. Visualizations (answers to the 3 business questions)
- 8. Proof of Re-runnable ETL (new OLTP data reaches the DW)
- 9. Conclusion
- 10. How to Reproduce, Repository Structure and Tools
- Appendix A: DDL of the Data Warehouse
- Appendix B: Key ETL Code
- Appendix C: Proposed Extensions (design only, not implemented)

## 1. Introduction

### 1.1 Purpose of the project

A movie rental business stores its daily activity (customers, films, inventory, rentals, payments, staff, stores and locations) in an operational database. This database is good for running the business, but it is not built for analysis. Managers need to answer questions such as which films are most popular, which store earns more, and how revenue changes over time. The purpose of this project is to act as a data warehouse designer: study the OLTP schema, identify the analytical questions, design a dimensional model (fact and dimension tables), and describe and implement the ETL process that fills it.

The OLTP source is the well-known MySQL sample database sakila (16 tables). In this project the design was also implemented physically, not only on paper: the data warehouse `movie_dw` was created in MySQL, filled by a re-runnable Python (pandas + SQLAlchemy + pymysql) ETL notebook, checked with data quality rules, and visualized with charts.

### 1.2 OLTP versus the proposed Data Warehouse

| Aspect | OLTP (sakila) | Data Warehouse (movie_dw) |
|---|---|---|
| Main purpose | Run daily operations: register customers, rent a film, take a payment | Analysis, reporting and decision making |
| Typical operations | Many small INSERT / UPDATE / DELETE transactions | Large read-only queries with GROUP BY and aggregation; periodic loads |
| Data model | Normalized (3NF): 16 tables, many joins (e.g. rental, inventory, film, film_category, category) | Dimensional (star schema): 1 fact table and 4 denormalized dimension tables |
| Data scope | Current state of the business | Integrated history, organized by subject (rentals) |
| Keys | Operational keys (rental_id, film_id, ...) | Surrogate keys on dimensions (film_key, ...) plus the OLTP key kept as a natural key |
| Optimized for | Fast writes and data integrity | Fast reads and simple queries for analysts |
| Example question | Is inventory item 1 available now? | Which film was rented most, and which store earned the most? |

### 1.3 Source data summary

| Item | Value (original dump) |
|---|---|
| Rentals | 16,044 |
| Payments | 16,044 |
| Films | 1,000 |
| Customers | 599 |
| Stores | 2 |
| Inventory items | 4,581 |
| Categories | 16 |
| Languages | 6 |
| Addresses / Cities / Countries | 603 / 600 / 109 |

After the test rows were added to prove that the ETL is re-runnable (Section 8) the OLTP holds 16,046 rentals, 16,046 payments and 600 customers. The source profiling queries showed: 0 payments with a NULL rental_id, 0 rentals with more than one payment, 0 films in more than one category, and 183 rentals not yet returned.

![Figure 1.1: Source profiling query on the OLTP: pay_null_rental=0, rentals_multi_pay=0, films_multi_cat=0, not_returned=183 (file screenshots/00_source_profiling.png)](screenshots/00_source_profiling.png)
*Figure 1.1: Source profiling query on the OLTP: pay_null_rental=0, rentals_multi_pay=0, films_multi_cat=0, not_returned=183 (file screenshots/00_source_profiling.png)*

## 2. Business Questions

The assignment lists 15 example questions. All 15 are considered below. The warehouse is designed around the 3 questions that the single fact table answers directly and that are visualized in this project (Q1, Q5, Q9, marked as PRIMARY). Most of the others are answered by the same fact table with a different GROUP BY, and the rest need the extensions in Appendix C.

| # | Business question | Why it matters for decision making | Status in this model |
|---|---|---|---|
| 1 | Which films are rented most frequently? | Buy more copies of popular films, plan promotions, decide what to keep in stock | PRIMARY. rental_count x dim_film (chart 7.1) |
| 2 | Which films generate the highest revenue? | Shows the money-makers, which can differ from the most rented films | Answered: revenue x dim_film |
| 3 | Which film categories are most popular? | Guides the category mix of new purchases | Answered: rental_count x dim_film.category (category is inside dim_film) |
| 4 | Which stores generate the highest number of rentals? | Compare store activity and staffing needs | Answered: rental_count x dim_store |
| 5 | Which stores generate the highest revenue? | Judge store performance and decide where to invest | PRIMARY. revenue x dim_store (chart 7.2) |
| 6 | Which customers rent the most films? | Identify loyal customers for rewards | Answered: rental_count x dim_customer |
| 7 | Which customers generate the highest revenue? | Identify the most valuable customers | Answered: revenue x dim_customer |
| 8 | How does rental activity change over time? | Detect seasonality and peaks to plan staff and stock | Answered: rental_count x dim_date |
| 9 | How does revenue change by month, quarter, or year? | Track growth, compare periods, forecast income | PRIMARY. revenue x dim_date (chart 7.3) |
| 10 | Which staff members process the most rentals or payments? | Evaluate staff workload and performance | Not answered by the implemented model. Needs dim_staff (Appendix C) |
| 11 | Which cities or countries generate the highest customer activity? | Choose where to market and open stores | Answered: dim_customer.city / country (location is flattened into the dimension) |
| 12 | What is the average rental duration for films or categories? | Check if the rental period fits real behaviour | Not answered. Needs return_date and rental_duration measure (Appendix C) |
| 13 | Which films are returned late most often? | Reduce losses, set late-fee rules | Not answered. Needs return_date and late flag (Appendix C) |
| 14 | How does store performance differ by location? | Compare cities and countries of the stores | Answered: dim_store.city / country |
| 15 | What are the most active customer locations? | Same idea as Q11, at city / country level | Answered: dim_customer.city / country |

> **Note:** Result: the implemented model answers 12 of the 15 questions (Q1 to Q9, Q11, Q14, Q15). Q10, Q12 and Q13 are explained as future extensions in Appendix C. The project requirement is that the fact table is built for 3 questions only: Q1, Q5 and Q9.

### 2.1 Why these 3 questions were selected for the fact table

- Each one uses a different dimension (film, store, time), so together they prove that the fact table works with the model's key analysis axes.
- They use the two main measures of the business: number of rentals (rental_count) and money (revenue).
- They are core questions for a rental company: what is popular, where do we earn, and how does income evolve.
- The data supports them with no ambiguity (checked on the source: every payment belongs to exactly one rental, every film has exactly one category).
- They can be answered by one table at one grain, which keeps the design simple and correct.

## 3. Dimensional Model Design

### 3.1 Selected Business Processes

The main business processes found in the OLTP schema are listed below, with the decision taken for each.

| Business process | OLTP tables | Decision |
|---|---|---|
| Film rental (a customer takes a film copy from a store) | rental, inventory, film, customer, store | SELECTED. Core process. Becomes fact_rental |
| Payment (a customer pays for a rental) | payment | Folded into the rental fact as the measure revenue (payments map 1:1 to rentals in this data). A separate fact_payment is proposed for the future (Appendix C) |
| Inventory / film availability | inventory | Not a fact in this project. It is used as a bridge to get the film and the store of each rental. A periodic snapshot is proposed in Appendix C |
| Customer rental activity | rental + customer | Not a separate fact. It is obtained from fact_rental grouped by dim_customer (Q6, Q7) |
| Staff handling | staff | Not selected (staff questions Q10 are outside the 3 selected questions). Proposed as dim_staff in Appendix C |

### 3.2 Fact Table: fact_rental

| Property | Description |
|---|---|
| Business process | Film rental |
| Fact table type | Transaction fact table (one row per event) |
| Grain | One row = one rental (one rental_id). The lowest level of detail, so any report can be rolled up from it |
| Primary key | rental_id, a degenerate dimension (the OLTP rental number kept in the fact; it needs no dimension table) |
| Foreign keys | date_key to dim_date, film_key to dim_film, store_key to dim_store, customer_key to dim_customer |
| Measures | rental_count (always 1, additive: SUM = number of rentals); revenue (DECIMAL(8,2), additive: sum of the payments of that rental, 0 if unpaid) |
| Source OLTP tables | rental (rental_id, rental_date, customer_id, inventory_id), inventory (film_id, store_id), payment (amount) |
| Related dimensions | dim_date, dim_film, dim_store, dim_customer |
| Questions answered | Q1, Q5, Q9 (selected) and Q2, Q3, Q4, Q6, Q7, Q8, Q11, Q14, Q15 |

#### Columns of fact_rental

| Column | Type | Key | Meaning |
|---|---|---|---|
| rental_id | INT | PK (degenerate) | OLTP rental number |
| date_key | INT | FK to dim_date | Rental date as YYYYMMDD |
| film_key | INT | FK to dim_film | Surrogate key of the rented film |
| store_key | INT | FK to dim_store | Surrogate key of the store that owns the rented copy |
| customer_key | INT | FK to dim_customer | Surrogate key of the customer |
| rental_count | TINYINT, default 1 | Measure | 1 per rental; SUM gives the number of rentals |
| revenue | DECIMAL(8,2), default 0 | Measure | Total amount paid for the rental |

#### Why revenue can safely be stored in the rental fact

Storing a payment amount in a rental-grain table is only correct when one rental has at most one payment (otherwise the amount would be repeated or mixed). This was verified on the source data: 0 payments have a NULL rental_id and 0 rentals have more than one payment. For safety the ETL still sums payments per rental_id (groupby + sum), so even a rental with two payments would give a correct revenue. The data quality check 'total revenue matches' proves that no money is lost or duplicated.

#### Shared (conformed) dimensions between fact tables

The implemented model has one fact table, so no dimension is shared between facts yet. The four dimensions were designed as conformed dimensions, so that future facts can reuse them: a fact_payment would use dim_date, dim_customer and dim_store, and an inventory snapshot would use dim_date, dim_film and dim_store. This allows drill-across reports between the facts.

### 3.3 Dimension Tables

All dimensions use a surrogate key (AUTO_INCREMENT) as primary key, except dim_date which uses the smart key YYYYMMDD. The OLTP key is kept as a UNIQUE natural key; it is used by the ETL to detect which rows are new.

#### dim_date

| Item | Description |
|---|---|
| Purpose | Time analysis: group rentals and revenue by day, month, quarter, year (Q8, Q9) |
| Primary key | date_key INT, smart key YYYYMMDD (for example 20050524) |
| Attributes | full_date, year, quarter, month, month_name, day, day_name |
| Source OLTP tables | rental (rental_date). No OLTP table exists for dates; the dimension is generated from the dates in the data |
| Rows | One row per distinct day that has rentals: 42 (41 original days + 1 test day) |

#### dim_film

| Item | Description |
|---|---|
| Purpose | Film analysis: popularity, revenue and category/language/rating breakdown (Q1, Q2, Q3) |
| Primary key | film_key INT AUTO_INCREMENT (surrogate). film_id is the UNIQUE natural key |
| Attributes | film_id, title, category, language, rating, rental_rate, rental_duration, length, release_year |
| Source OLTP tables | film, film_category, category, language |
| Design note | Category and language are denormalized (copied into the dimension), which keeps the schema a star and avoids extra joins |
| Rows | 1,000 |

#### dim_store

| Item | Description |
|---|---|
| Purpose | Store performance and location analysis (Q4, Q5, Q14) |
| Primary key | store_key INT AUTO_INCREMENT (surrogate). store_id is the UNIQUE natural key |
| Attributes | store_id, address, district, city, country |
| Source OLTP tables | store, address, city, country |
| Design note | Location is flattened into the dimension (no separate dim_location) |
| Rows | 2 (store 1: Lethbridge, Canada; store 2: Woodridge, Australia) |

#### dim_customer

| Item | Description |
|---|---|
| Purpose | Customer behaviour and customer location analysis (Q6, Q7, Q11, Q15) |
| Primary key | customer_key INT AUTO_INCREMENT (surrogate). customer_id is the UNIQUE natural key |
| Attributes | customer_id, full_name (first + last name), email, active, city, country |
| Source OLTP tables | customer, address, city, country |
| Rows | 600 (599 original + 1 test customer) |

### 3.4 Design Decisions and Dimensions from the Assignment List that were not Implemented

#### Star schema, snowflake or hybrid?

A star schema was chosen. In a snowflake, category and language would be separate tables joined to dim_film, and city and country would be separate tables joined to dim_store and dim_customer. That needs more joins and makes queries harder for analysts, and the saved storage is small. The warehouse is meant for reading, so simplicity and speed matter more, and the star schema was selected (the film's category and language, and the city and country of stores and customers, are stored inside their dimension).

| Possible dimension (from the assignment) | Decision | Reason |
|---|---|---|
| Date | Implemented: dim_date | Needed by Q8, Q9 |
| Customer | Implemented: dim_customer | Needed by Q6, Q7, Q11, Q15 |
| Film | Implemented: dim_film | Needed by Q1, Q2, Q3 |
| Category | Merged into dim_film (attribute category) | Each film has exactly one category (verified), so no bridge table is needed; keeps the star schema |
| Store | Implemented: dim_store | Needed by Q4, Q5, Q14 |
| Location | Merged into dim_store and dim_customer (city, country) | Avoids a snowflake; location is a hierarchy inside each dimension |
| Language | Merged into dim_film (attribute language) | Low-cardinality attribute (6 values) |
| Staff | Not implemented (proposed dim_staff) | Only needed for Q10, which is outside the 3 selected questions |
| Actor | Not implemented (proposed actor bridge table) | Film-to-actor is many-to-many; it needs a bridge table and is not needed by the 3 selected questions |

| Dimension | Built from OLTP tables | Where in the model |
|---|---|---|
| Date | rental (rental_date) | dim_date |
| Customer | customer, address, city, country | dim_customer |
| Film | film, film_category, category, language | dim_film |
| Category | category, film_category | attribute of dim_film |
| Language | language | attribute of dim_film |
| Store | store, address, city, country | dim_store |
| Location | address, city, country | attributes of dim_store and dim_customer |
| Staff | staff (+ address, city, country) | not implemented, proposed dim_staff |
| Actor | actor, film_actor | not implemented, proposed dim_actor + bridge |

| Possible fact (from the assignment) | Decision |
|---|---|
| Film rental transactions | Implemented: fact_rental |
| Payment transactions | Merged into fact_rental as the measure revenue; a separate fact_payment is proposed (Appendix C) |
| Inventory / film availability | Not implemented; periodic snapshot proposed (Appendix C) |
| Customer rental activity | Not a separate fact; derived from fact_rental grouped by customer |

Why only one fact table? The project goal is that the fact table answers 3 business questions. One well-defined, verified fact table with a clear grain is more correct and easier to defend than several tables with overlapping measures.

Why is the model re-runnable? Every dimension keeps the OLTP key as a UNIQUE natural key, and the fact table uses rental_id as primary key. The ETL appends only rows whose key does not already exist in the warehouse.

## 4. Dimensional Model Diagram

Star schema with the fact table (fact_rental) in the center and the four dimensions around it. Every line is a many-to-one foreign key from the fact table to a dimension (crow's foot on the fact side).

![Figure 4.1: EER diagram of the star schema, generated by MySQL Workbench (Database > Reverse Engineer) from the real movie_dw schema (file screenshots/02_model_eer.png)](screenshots/02_model_eer.png)
*Figure 4.1: EER diagram of the star schema, generated by MySQL Workbench (Database > Reverse Engineer) from the real movie_dw schema (file screenshots/02_model_eer.png)*

The Workbench model file is movie_dw_model.mwb. The warehouse tables as listed in MySQL Workbench:

![Figure 4.2: The warehouse tables in MySQL Workbench (file screenshots/02_model_tables.png)](screenshots/02_model_tables.png)
*Figure 4.2: The warehouse tables in MySQL Workbench (file screenshots/02_model_tables.png)*

## 5. ETL Design

The ETL is implemented in the Jupyter notebook etl_movie_dw.ipynb (VS Code), using pandas, SQLAlchemy and pymysql, which are the tools of the course. The source is the MySQL schema sakila and the target is the MySQL schema movie_dw. The empty warehouse tables are created once by 01_create_dw_tables.sql.

![Figure 5.0a: The OLTP source schema sakila after importing the dump (file screenshots/01_import_tables.png)](screenshots/01_import_tables.png)
*Figure 5.0a: The OLTP source schema sakila after importing the dump (file screenshots/01_import_tables.png)*

![Figure 5.0b: Row counts of the imported OLTP data, original dump: 16,044 rentals (file screenshots/01_import_counts.png)](screenshots/01_import_counts.png)
*Figure 5.0b: Row counts of the imported OLTP data, original dump: 16,044 rentals (file screenshots/01_import_counts.png)*

### 5.1 Extract

Only the tables and columns that are needed are read, with pandas read_sql and an SQLAlchemy engine (mysql+pymysql). Reading just the needed columns is faster, and it avoids problems: for example address has a binary column (location) that is not needed, so it is not selected.

| OLTP table | Columns extracted | Why it is needed |
|---|---|---|
| rental | rental_id, rental_date, inventory_id, customer_id | The business event itself: one row per fact row; gives the date and the customer |
| payment | payment_id, rental_id, amount | Source of the measure revenue |
| inventory | inventory_id, film_id, store_id | A rental stores only the inventory copy; inventory gives the film and the store of the rental |
| film | film_id, title, language_id, rental_duration, rental_rate, length, rating, release_year | Film attributes for dim_film |
| film_category | film_id, category_id | Link between film and category |
| category | category_id, name | Category name for dim_film |
| language | language_id, name | Language name for dim_film |
| store | store_id, address_id | Store dimension and the link to its address |
| customer | customer_id, first_name, last_name, email, active, address_id | Customer dimension |
| address | address_id, address, district, city_id | Location detail of stores and customers |
| city | city_id, city, country_id | City names |
| country | country_id, country | Country names |

Not extracted (and why): staff (no staff questions are selected), actor and film_actor (no actor analysis is selected), and the column rental.return_date (late-return questions are not selected). They are covered in Appendix C.

![Figure 5.1: Extract step output: 12 tables read into DataFrames (after the test data: 16,046 rentals, 600 customers) (file screenshots/03_extract_after_new_data.png)](screenshots/03_extract_after_new_data.png)
*Figure 5.1: Extract step output: 12 tables read into DataFrames (after the test data: 16,046 rentals, 600 customers) (file screenshots/03_extract_after_new_data.png)*

### 5.2 Transform

| Transformation (assignment list) | How it is done in this project |
|---|---|
| Joining related OLTP tables | dim_film = film + film_category + category + language; dim_store = store + address + city + country; dim_customer = customer + address + city + country (pandas merge, left joins) |
| Combining first and last name | full_name = first_name.strip().title() + ' ' + last_name.strip().title() |
| Cleaning missing, duplicated, invalid data | info(), duplicated() and isna() checks; drop_duplicates on rental_id, payment_id and every natural key; missing category or language filled with 'Unknown'; missing email filled with 'Unknown'; fact rows with no film, store or customer are removed; text values stripped |
| Converting IDs to surrogate keys | After the dimensions are loaded, their surrogate keys are read back and merged into the fact by the natural key (film_id, store_id, customer_id) |
| Creating date keys | date_key = rental_date formatted as YYYYMMDD (integer). Only the rental date is used because the selected questions need it |
| Calculating measures | rental_count = 1 per rental; revenue = SUM(payment.amount) grouped by rental_id (a rental without payment gets 0). Rental duration is a proposed extension (Appendix C) |
| Standardizing text | strip() on titles and languages; title case for customer names; 'Unknown' for missing values |
| Many-to-many (film-category) | Verified that each film has exactly one category, so the category is stored directly in dim_film. A film-actor many-to-many would need a bridge table (Appendix C) |
| Missing return dates | Not needed by the selected questions (return_date is not extracted). 183 rentals have no return date in the source. A proposed extension keeps them as NULL, never as a fake date (Appendix C) |
| Late-return detection | Proposed: return_date minus rental_date compared with film.rental_duration (Appendix C) |
| Preparing for historical changes | Surrogate keys on all dimensions allow Slowly Changing Dimensions (SCD) in the future. In this project each dimension is Type 1 (existing rows are not changed); see Section 5.3 |

#### Fact table preparation (core logic)

```python
payment_per_rental = payment.groupby("rental_id", as_index=False)["amount"].sum().rename(columns={"amount": "revenue"})

fact = (rental.merge(inventory, on="inventory_id", how="left")
              .merge(payment_per_rental, on="rental_id", how="left"))

fact["revenue"]      = fact["revenue"].fillna(0).round(2)   # rental without payment -> 0
fact["rental_count"] = 1
fact["date_key"]     = fact["rental_date"].dt.strftime("%Y%m%d").astype(int)
fact = fact.dropna(subset=["film_id", "store_id", "customer_id"])
```

### 5.3 Load

#### Loading order

Order: dim_date, dim_film, dim_store, dim_customer, and then fact_rental last.

#### Why dimensions are loaded before the fact table

The fact table contains foreign keys that point to the dimensions. The database enforces them (FOREIGN KEY constraints), and the fact rows need the surrogate keys that exist only after the dimension rows are inserted. Loading the fact first would fail or create orphan rows.

#### How surrogate keys are generated and used

The dimension tables define the key as AUTO_INCREMENT, so MySQL creates film_key, store_key and customer_key when a new row is inserted. The ETL then reads the mapping (natural key to surrogate key) back from the warehouse (SELECT film_key, film_id FROM dim_film, and the same for store and customer) and merges it into the fact rows on the natural key, then prints the number of fact rows with a missing surrogate key (it must be 0).

#### How new records are inserted (incremental, re-runnable load)

One function is used for every table. It reads the natural keys that already exist in the warehouse, keeps only the rows that are not there, and appends only those. Running the notebook again therefore adds nothing twice, and new OLTP rows are added automatically.

```python
def load_new_rows(df, table, natural_key):
    existing = pd.read_sql(f"SELECT {natural_key} FROM {table}", con=dw_engine)
    new_rows = df[~df[natural_key].isin(existing[natural_key])]
    if len(new_rows) > 0:
        new_rows.to_sql(name=table, con=dw_engine, if_exists="append", index=False)
    print(f"{table:14s} new rows added: {len(new_rows):6d}   (already in DW: {len(existing)})")
```

#### How changed records are handled

Implemented: the facts are historical events (a rental never changes), so existing fact rows are not updated, and new rentals are only added. For dimensions, the current load is Type 1 style: a row is identified by its natural key, and already loaded rows are left unchanged. Proposed (not implemented, concept from the course): Type 2 SCD. When a tracked attribute changes (for example a customer moves to another city), the old row is closed (end date, current flag = N) and a new row with a new surrogate key is inserted, so old facts keep the old attribute values. Type 1 would simply overwrite the old value.

#### How data quality checks are applied

Before the load: the missing-surrogate-key count is printed (it must be 0), and duplicates, NULLs and invalid rows are cleaned in the Transform step. After the load: the 8 reconciliation checks of Section 6 compare the warehouse with the OLTP source.

![Figure 5.2: Row counts of the warehouse tables after the load (file screenshots/04_row_counts.png)](screenshots/04_row_counts.png)
*Figure 5.2: Row counts of the warehouse tables after the load (file screenshots/04_row_counts.png)*

![Figure 5.3: Section 4 of the notebook: row counts and the last 5 rows of fact_rental (file screenshots/05_dw_data.png)](screenshots/05_dw_data.png)
*Figure 5.3: Section 4 of the notebook: row counts and the last 5 rows of fact_rental (file screenshots/05_dw_data.png)*

Final row counts of the warehouse (after the test data): dim_date 42, dim_film 1,000, dim_store 2, dim_customer 600, fact_rental 16,046.

| Warehouse table | Rows |
|---|---|
| dim_date | 42 |
| dim_film | 1,000 |
| dim_store | 2 |
| dim_customer | 600 |
| fact_rental | 16,046 |

## 6. Data Quality Considerations

Data quality rules checked during and after the ETL. The notebook runs 8 automated checks that compare the warehouse with the OLTP source; all 8 returned PASS.

| # | Rule | How it is checked | Why | Result |
|---|---|---|---|---|
| 1 | Completeness: every rental is in the fact table | COUNT(rental) = COUNT(fact_rental) | No lost rentals | PASS (16,046 = 16,046) |
| 2 | Accuracy: money is the same in both systems | SUM(payment.amount) = SUM(fact_rental.revenue) | No lost or duplicated revenue | PASS (67,414.54 = 67,414.54) |
| 3 | Dimension completeness (film) | COUNT(film) = COUNT(dim_film) | Every film is available for analysis | PASS (1,000) |
| 4 | Dimension completeness (store) | COUNT(store) = COUNT(dim_store) | Same | PASS (2) |
| 5 | Dimension completeness (customer) | COUNT(customer) = COUNT(dim_customer) | Same | PASS (600) |
| 6 | Referential integrity: no orphan foreign keys | LEFT JOIN fact to the 4 dimensions, count NULLs | Every fact row can be joined to all dimensions | PASS (0 orphans) |
| 7 | Uniqueness: no duplicated rental_id | COUNT(*) - COUNT(DISTINCT rental_id) = 0 | A re-run must not duplicate facts | PASS (0) |
| 8 | Validity: no negative revenue | COUNT(revenue < 0) = 0 | Amounts must be valid | PASS (0) |

Additional rules applied inside the Transform step:

- Duplicates: drop_duplicates on rental_id, payment_id and the natural keys of every dimension.
- Missing values: category, language and email are replaced by 'Unknown'; a rental without payment gets revenue 0 (the source has none); fact rows without film, store or customer are removed.
- Consistency: text is trimmed and customer names are title-cased; dates are converted to real datetime values.
- Key integrity: the number of fact rows with a missing surrogate key is printed and must be 0.
- Return dates: 183 rentals are not yet returned (NULL return_date in the source). The selected model does not use return_date; a future extension must keep NULL as 'not returned', not as an invented date.

![Figure 6.1: Data quality results, all 8 checks PASS (file screenshots/09_quality.png)](screenshots/09_quality.png)
*Figure 6.1: Data quality results, all 8 checks PASS (file screenshots/09_quality.png)*

## 7. Visualizations (answers to the 3 business questions)

Each chart is produced from the data warehouse (not from the OLTP) with a SQL query on the fact table joined to one dimension, then drawn with pandas/matplotlib. The values below were computed from the final warehouse state (16,046 rentals).

### 7.1 Q1: Which films are rented most frequently?

Measure rental_count by dim_film.

```sql
SELECT fl.title, SUM(f.rental_count) AS rentals
FROM fact_rental f JOIN dim_film fl ON f.film_key = fl.film_key
GROUP BY fl.title
ORDER BY rentals DESC, fl.title
LIMIT 10
```

| Rank | Film | Category | Rentals |
|---|---|---|---|
| 1 | BUCKET BROTHERHOOD | Travel | 34 |
| 2 | ROCKETEER MOTHER | Foreign | 33 |
| 3 | FORWARD TEMPLE | Games | 32 |
| 4 | GRIT CLOCKWORK | Games | 32 |
| 5 | JUGGLER HARDLY | Animation | 32 |
| 6 | RIDGEMONT SUBMARINE | New | 32 |
| 7 | SCALAWAG DUCK | Music | 32 |
| 8 | APACHE DIVINE | Family | 31 |
| 9 | GOODFELLAS SALUTE | Sci-Fi | 31 |
| 10 | HOBBIT ALIEN | Drama | 31 |

Answer: BUCKET BROTHERHOOD is the most rented film (34 rentals), followed by ROCKETEER MOTHER (33). The top 10 are very close (31 to 34 rentals), so popularity is spread over many films and no single film dominates. The top 10 films come from 9 different categories (Games appears twice).

![Figure 7.1a: Top 10 most rented films (file screenshots/06_q1.png)](screenshots/06_q1.png)
*Figure 7.1a: Top 10 most rented films (file screenshots/06_q1.png)*

![Figure 7.1b: Q1 result table (file screenshots/06_q1_1.png)](screenshots/06_q1_1.png)
*Figure 7.1b: Q1 result table (file screenshots/06_q1_1.png)*

### 7.2 Q5: Which stores generate the highest revenue?

Measure revenue by dim_store.

```sql
SELECT s.store_id, s.city, SUM(f.revenue) AS revenue
FROM fact_rental f JOIN dim_store s ON f.store_key = s.store_key
GROUP BY s.store_id, s.city
ORDER BY revenue DESC
```

| Store | City, country | Rentals | Revenue |
|---|---|---|---|
| Store 2 | Woodridge, Australia | 8,121 | 33,726.77 |
| Store 1 | Lethbridge, Canada | 7,925 | 33,687.77 |

Answer: Store 2 (Woodridge) earns more (33,726.77 versus 33,687.77, a difference of 39.00, about 0.1 percent) and also has more rentals (8,121 versus 7,925). The two stores perform almost the same.

![Figure 7.2a: Revenue by store (file screenshots/07_q5.png)](screenshots/07_q5.png)
*Figure 7.2a: Revenue by store (file screenshots/07_q5.png)*

![Figure 7.2b: Q5 result table (file screenshots/07_q5_5.png)](screenshots/07_q5_5.png)
*Figure 7.2b: Q5 result table (file screenshots/07_q5_5.png)*

### 7.3 Q9: How does revenue change over time?

Measure revenue by dim_date (grouped by year and month).

```sql
SELECT d.year, d.month, SUM(f.revenue) AS revenue
FROM fact_rental f JOIN dim_date d ON f.date_key = d.date_key
GROUP BY d.year, d.month
ORDER BY d.year, d.month
```

| Month | Rentals | Revenue |
|---|---|---|
| 2005-05 | 1,156 | 4,823.44 |
| 2005-06 | 2,311 | 9,629.89 |
| 2005-07 | 6,709 | 28,368.91 |
| 2005-08 | 5,686 | 24,070.14 |
| 2006-02 | 182 | 514.18 |
| 2026-12 (test data) | 2 | 7.98 |

Answer: revenue grows sharply from May to July 2005 (4,823.44 to 28,368.91), which is the peak, then drops slightly in August (24,070.14). The source data has almost no activity in February 2006 (514.18). The last point, December 2026 (7.98), is not real history: it comes from the 2 test rentals inserted to prove that the ETL picks up new data (Section 8).

![Figure 7.3a: Monthly revenue (file screenshots/08_q9.png)](screenshots/08_q9.png)
*Figure 7.3a: Monthly revenue (file screenshots/08_q9.png)*

![Figure 7.3b: Q9 result table (file screenshots/08_q9_9.png)](screenshots/08_q9_9.png)
*Figure 7.3b: Q9 result table (file screenshots/08_q9_9.png)*

### 7.4 Other questions answered by the same fact table (examples)

The same star schema answers the other questions by changing the dimension in GROUP BY. For example, by category (Q3) the most rented categories are Sports (1,179 rentals, revenue 5,314.21), Animation (1,166; 4,656.30), Action (1,112; 4,375.85), Sci-Fi (1,101; 4,756.98) and Family (1,096; 4,226.07).

```sql
SELECT fl.category, SUM(f.rental_count) AS rentals, SUM(f.revenue) AS revenue
FROM fact_rental f JOIN dim_film fl ON f.film_key = fl.film_key
GROUP BY fl.category ORDER BY rentals DESC
```

## 8. Proof of Re-runnable ETL (new OLTP data reaches the DW)

The project requirement is that the data warehouse must follow the OLTP: when new data is inserted into the OLTP, running the ETL again must add it to the warehouse, correctly and without duplicates. This was tested in three steps.

### Step 1: Re-run with no new data

The notebook was run again on an unchanged OLTP. Every table reported 0 new rows, so nothing was duplicated.

![Figure 8.1a: Re-run without new data, dimensions: 0 new rows (file screenshots/12_rerun_zero_dims.png)](screenshots/12_rerun_zero_dims.png)
*Figure 8.1a: Re-run without new data, dimensions: 0 new rows (file screenshots/12_rerun_zero_dims.png)*

![Figure 8.1b: Re-run without new data, fact table: 0 new rows, 0 missing surrogate keys (file screenshots/12_rerun_zero_fact.png)](screenshots/12_rerun_zero_fact.png)
*Figure 8.1b: Re-run without new data, fact table: 0 new rows, 0 missing surrogate keys (file screenshots/12_rerun_zero_fact.png)*

### Step 2: Insert new data into the OLTP

The script 02_test_new_data.sql inserts into sakila: 2 new rentals, 2 new payments (4.99 and 2.99) and 1 new customer. The OLTP then has 16,046 rentals, 16,046 payments and 600 customers.

![Figure 8.2a: 02_test_new_data.sql in Workbench: OLTP counts after inserting the new data, 16,046 / 16,046 / 600 (file screenshots/10_new_data_oltp.png)](screenshots/10_new_data_oltp.png)
*Figure 8.2a: 02_test_new_data.sql in Workbench: OLTP counts after inserting the new data, 16,046 / 16,046 / 600 (file screenshots/10_new_data_oltp.png)*

![Figure 8.2b: The same script run in Workbench, with the movie_dw and sakila schemas and the insert statements in the output log (file screenshots/10_new_data_oltp_2.png)](screenshots/10_new_data_oltp_2.png)
*Figure 8.2b: The same script run in Workbench, with the movie_dw and sakila schemas and the insert statements in the output log (file screenshots/10_new_data_oltp_2.png)*

### Step 3: Re-run the ETL

After running the notebook again, only the new rows were added: dim_date +1 (the new day), dim_customer +1, fact_rental +2, and 0 rows with a missing surrogate key. The old rows were not touched. The quality checks passed again with the new totals (16,046 rentals, revenue 67,414.54, 600 customers).

| Table | New rows added | Already in DW before |
|---|---|---|
| dim_date | 1 | 41 |
| dim_film | 0 | 1,000 |
| dim_store | 0 | 2 |
| dim_customer | 1 | 599 |
| fact_rental | 2 | 16,044 |

![Figure 8.3a: Re-run after new data, dimensions: dim_date +1, dim_customer +1 (file screenshots/11_rerun_new_data_dims.png)](screenshots/11_rerun_new_data_dims.png)
*Figure 8.3a: Re-run after new data, dimensions: dim_date +1, dim_customer +1 (file screenshots/11_rerun_new_data_dims.png)*

![Figure 8.3b: Re-run after new data, fact table: fact_rental +2, 0 missing surrogate keys (file screenshots/11_rerun_new_data_fact.png)](screenshots/11_rerun_new_data_fact.png)
*Figure 8.3b: Re-run after new data, fact table: fact_rental +2, 0 missing surrogate keys (file screenshots/11_rerun_new_data_fact.png)*

> **Note:** Revenue check: the original total revenue was 67,406.56. After the test data (4.99 + 2.99 = 7.98) it is 67,414.54, and the warehouse shows the same number, so the new money is correct.

## 9. Conclusion

This project reorganized the operational sakila movie rental database into a dimensional data warehouse. The solution is a star schema with one transaction fact table, fact_rental (grain: one rental; measures: rental_count and revenue), and four conformed dimensions: dim_date, dim_film, dim_store and dim_customer. Category and language were folded into dim_film, and city and country into dim_store and dim_customer, to keep the model simple and fast to query.

The warehouse answers the three selected business questions (Q1 most rented films, Q5 store revenue, Q9 revenue over time) and, with different groupings of the same fact table, 12 of the 15 questions in the assignment. The remaining questions (staff, rental duration, late returns) are supported by clearly described extensions.

The ETL (Extract with read_sql, Transform with pandas, Load with to_sql) loads dimensions before the fact table, uses surrogate keys, and is incremental and re-runnable: after new OLTP rows were inserted, only those rows were added, with no duplicates. Eight automated data quality checks prove that the warehouse matches the source in row counts, total revenue, key integrity, uniqueness and validity.

For decision making, managers can see which films to stock, which store and period earn the most, and how revenue evolves, from one clean, simple and verified source instead of the complex operational schema.

### Limitations

- Revenue lives in the rental fact. This is correct for this data (1 payment per rental) but a separate fact_payment would be needed if a rental could have several payments at different dates.
- Dimensions are loaded as Type 1 (new rows only); history of changed attributes is not kept (SCD Type 2 is described but not implemented).
- Staff, rental duration, late returns and actors are not implemented (Appendix C).
- The December 2026 point in the revenue chart comes from the test records.

## 10. How to Reproduce, Repository Structure and Tools

### 10.1 Tools used (from the course)

| Tool | Use |
|---|---|
| MySQL Server 8 + MySQL Workbench | OLTP and DW databases, running SQL scripts, EER diagram (Reverse Engineer) |
| Python 3.14 + pandas 3.1 | Extract and Transform with DataFrames |
| SQLAlchemy + pymysql | Connection to MySQL (create_engine with mysql+pymysql) |
| Jupyter notebook in Visual Studio Code | ETL notebook |
| matplotlib (through pandas plot) | Charts |

### 10.2 Repository structure

```text
movie_dw/
|-- README.md                       this report
|-- Movie_Rental_DW_Report.docx     the same report as a Word file
|-- 01_create_dw_tables.sql         creates the empty DW tables (star schema)
|-- 02_test_new_data.sql            inserts new OLTP rows to test the re-run
|-- etl_movie_dw.ipynb              ETL notebook: Extract, Transform, Load, checks, charts
|-- movie_dw_model.mwb              MySQL Workbench model (EER diagram)
`-- screenshots/                    evidence of every step
```

### 10.3 Steps to run

- 1. Install MySQL Server and MySQL Workbench; install Python, VS Code (with the Python and Jupyter extensions); run: pip install pandas sqlalchemy pymysql matplotlib.
- 2. In Workbench, create the schema sakila and import the OLTP dump (fileDB.sql) into it; create the schema movie_dw (empty).
- 3. Open 01_create_dw_tables.sql in Workbench and run it (all statements) to create the DW tables.
- 4. Open etl_movie_dw.ipynb in VS Code, write your MySQL password in the PASSWORD variable of the first code cell (the repository contains the placeholder YOUR_PASSWORD only), and press Run All.
- 5. To test incremental loading: run 02_test_new_data.sql in Workbench, then Run All again. Only the new rows are added.

> **Note:** Security: the notebook in the repository contains the placeholder YOUR_PASSWORD, not a real password. Never commit a real password.

### 10.4 Screenshot index

| File | Shows |
|---|---|
| 01_import_tables.png | sakila tables after importing the dump |
| 01_import_counts.png | COUNT query on the imported OLTP data (original 16,044 rentals) |
| 02_model_eer.png | EER diagram of the star schema (Workbench) |
| 02_model_tables.png | DW tables in Workbench |
| 03_extract_after_new_data.png | Extract step: 12 tables |
| 04_row_counts.png | Row counts of the DW tables |
| 05_dw_data.png | Section 4: row counts and last 5 fact rows |
| 06_q1.png / 06_q1_1.png | Chart Q1 / its result table |
| 07_q5.png / 07_q5_5.png | Chart Q5 / its result table |
| 08_q9.png / 08_q9_9.png | Chart Q9 / its result table |
| 09_quality.png | 8 data quality checks |
| 10_new_data_oltp.png | OLTP counts after new data |
| 10_new_data_oltp_2.png | Workbench view of the inserted test data |
| 11_rerun_new_data_dims.png / _fact.png | ETL re-run after new data (dimensions / fact) |
| 00_source_profiling.png | Source profiling query on the OLTP |
| 12_rerun_zero_dims.png / _fact.png | ETL re-run with no new data (dimensions / fact) |

## Appendix A: DDL of the Data Warehouse (01_create_dw_tables.sql)

```sql
-- =====================================================================
-- 01_create_dw_tables.sql
-- Creates the empty Data Warehouse tables (star schema) in movie_dw.
-- Run ONCE in MySQL Workbench. Running it again resets the DW (empties it).
-- =====================================================================
USE movie_dw;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS fact_rental;
DROP TABLE IF EXISTS dim_customer;
DROP TABLE IF EXISTS dim_store;
DROP TABLE IF EXISTS dim_film;
DROP TABLE IF EXISTS dim_date;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- Dimension: Date  (smart key YYYYMMDD, same idea as Date_Key in the slides)
-- ---------------------------------------------------------------------
CREATE TABLE dim_date (
    date_key    INT          NOT NULL PRIMARY KEY,
    full_date   DATE         NOT NULL,
    year        SMALLINT     NOT NULL,
    quarter     TINYINT      NOT NULL,
    month       TINYINT      NOT NULL,
    month_name  VARCHAR(15)  NOT NULL,
    day         TINYINT      NOT NULL,
    day_name    VARCHAR(15)  NOT NULL
);

-- ---------------------------------------------------------------------
-- Dimension: Film  (film + film_category + category + language)
-- film_key = surrogate key (generated by MySQL), film_id = OLTP business key
-- ---------------------------------------------------------------------
CREATE TABLE dim_film (
    film_key         INT          NOT NULL AUTO_INCREMENT PRIMARY KEY,
    film_id          INT          NOT NULL UNIQUE,
    title            VARCHAR(128) NOT NULL,
    category         VARCHAR(25)  NOT NULL,
    language         VARCHAR(20)  NOT NULL,
    rating           VARCHAR(10),
    rental_rate      DECIMAL(4,2),
    rental_duration  TINYINT,
    length           SMALLINT,
    release_year     SMALLINT
);

-- ---------------------------------------------------------------------
-- Dimension: Store  (store + address + city + country)
-- ---------------------------------------------------------------------
CREATE TABLE dim_store (
    store_key  INT          NOT NULL AUTO_INCREMENT PRIMARY KEY,
    store_id   INT          NOT NULL UNIQUE,
    address    VARCHAR(50),
    district   VARCHAR(20),
    city       VARCHAR(50),
    country    VARCHAR(50)
);

-- ---------------------------------------------------------------------
-- Dimension: Customer  (customer + address + city + country)
-- ---------------------------------------------------------------------
CREATE TABLE dim_customer (
    customer_key  INT          NOT NULL AUTO_INCREMENT PRIMARY KEY,
    customer_id   INT          NOT NULL UNIQUE,
    full_name     VARCHAR(100) NOT NULL,
    email         VARCHAR(50),
    active        TINYINT,
    city          VARCHAR(50),
    country       VARCHAR(50)
);

-- ---------------------------------------------------------------------
-- Fact: Rental
-- Grain: ONE ROW = ONE RENTAL (one rental_id)
-- Measures: rental_count (always 1), revenue (sum of payments of the rental)
-- ---------------------------------------------------------------------
CREATE TABLE fact_rental (
    rental_id     INT           NOT NULL PRIMARY KEY,   -- degenerate dimension
    date_key      INT           NOT NULL,
    film_key      INT           NOT NULL,
    store_key     INT           NOT NULL,
    customer_key  INT           NOT NULL,
    rental_count  TINYINT       NOT NULL DEFAULT 1,
    revenue       DECIMAL(8,2)  NOT NULL DEFAULT 0,
    CONSTRAINT fk_fact_date     FOREIGN KEY (date_key)     REFERENCES dim_date (date_key),
    CONSTRAINT fk_fact_film     FOREIGN KEY (film_key)     REFERENCES dim_film (film_key),
    CONSTRAINT fk_fact_store    FOREIGN KEY (store_key)    REFERENCES dim_store (store_key),
    CONSTRAINT fk_fact_customer FOREIGN KEY (customer_key) REFERENCES dim_customer (customer_key)
);
```

## Appendix B: Key ETL Code

The full code is in etl_movie_dw.ipynb. The main parts are shown here.

#### Connection

```python
import pandas as pd
import matplotlib.pyplot as plt
from urllib.parse import quote_plus
from sqlalchemy import create_engine

PASSWORD = "YOUR_PASSWORD"
USER, HOST, PORT = "root", "127.0.0.1", 3306
pw = quote_plus(PASSWORD)
src_engine = create_engine(f"mysql+pymysql://{USER}:{pw}@{HOST}:{PORT}/sakila")     # OLTP
dw_engine  = create_engine(f"mysql+pymysql://{USER}:{pw}@{HOST}:{PORT}/movie_dw")   # DW
```

#### Dimensions

```python
# dim_date: one row per distinct rental day
days = rental["rental_date"].dt.normalize().drop_duplicates().sort_values()
dim_date = pd.DataFrame({"full_date": days}).reset_index(drop=True)
dim_date["date_key"]   = dim_date["full_date"].dt.strftime("%Y%m%d").astype(int)
dim_date["year"]       = dim_date["full_date"].dt.year
dim_date["quarter"]    = dim_date["full_date"].dt.quarter
dim_date["month"]      = dim_date["full_date"].dt.month
dim_date["month_name"] = dim_date["full_date"].dt.month_name()
dim_date["day"]        = dim_date["full_date"].dt.day
dim_date["day_name"]   = dim_date["full_date"].dt.day_name()

# dim_film: film + category + language
dim_film = (film.merge(film_category, on="film_id", how="left")
                .merge(category, on="category_id", how="left")
                .merge(language, on="language_id", how="left"))

# dim_store: store + address + city + country
dim_store = (store.merge(address, on="address_id", how="left")
                  .merge(city, on="city_id", how="left")
                  .merge(country, on="country_id", how="left"))

# dim_customer: customer + address + city + country
dim_customer = (customer.merge(address[["address_id", "city_id"]], on="address_id", how="left")
                        .merge(city, on="city_id", how="left")
                        .merge(country, on="country_id", how="left"))
dim_customer["full_name"] = (dim_customer["first_name"].str.strip().str.title() + " "
                             + dim_customer["last_name"].str.strip().str.title())
```

#### Load order

```python
load_new_rows(dim_date,     "dim_date",     "date_key")
load_new_rows(dim_film,     "dim_film",     "film_id")
load_new_rows(dim_store,    "dim_store",    "store_id")
load_new_rows(dim_customer, "dim_customer", "customer_id")
# ... surrogate key mapping (Section 5.3) ...
load_new_rows(fact_rental, "fact_rental", "rental_id")
```

#### Test data script (02_test_new_data.sql)

Inserts 2 rentals (inventory items 1 and 2), 2 payments (4.99 and 2.99) and 1 new customer into sakila. Expected OLTP counts afterwards: 16,046 rentals, 16,046 payments, 600 customers. The script is included in the repository.

## Appendix C: Proposed Extensions (design only, not implemented)

These items cover the parts of the assignment that go beyond the 3 selected questions. They are design proposals only; they are NOT implemented in the delivered warehouse.

| Extension | Short design | Answers |
|---|---|---|
| dim_staff | staff_id, full_name, store; source: staff. Add staff_key to fact_rental (from rental.staff_id) | Q10 |
| fact_payment | Grain: one payment; measure: amount; dimensions: dim_date, dim_customer, dim_store, dim_staff (shares the first three with fact_rental) | Revenue by payment date |
| Return date / late returns | Add return_date_key, rental duration = return_date - rental_date, late flag = duration > film.rental_duration. NULL return_date (183 rentals) means not returned: keep NULL, never invent a date | Q12, Q13 |
| Inventory snapshot | Periodic snapshot fact: film x store x day; measures: copies in stock / rented | Film availability |
| dim_actor + bridge | bridge_film_actor (film_key, actor_key) because film-actor is many-to-many; source: actor, film_actor | Actor popularity |
| SCD Type 2 | Add start_date, end_date, is_current to dimensions; a change closes the old row and inserts a new one with a new surrogate key | History of changes |
