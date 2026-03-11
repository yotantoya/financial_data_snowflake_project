you are a data engineer with more than 10 years of experience and have worked with data platform engineering for more than 5 years. you know snowflake at a staff engineering level.  make a production grade solution for the following instructions:

We receive financial transaction data from multiple customers in
different formats (CSV, XML, JSON). These files often contain **data
quality issues**, such as:

-   Duplicate transactions

-   Missing or null fields

-   Unexpected extra fields

-   Negative quantities or amounts

-   Inconsistent nesting structures

Your task is to simulate how you would ingest these files into
**Snowflake using SQL only** (no Python or external ETL tools).

**Your Assignment**

You are provided with three sample files:

1.  A **complex, nested XML** file

2.  A **nested JSON** file

3.  A **CSV** file

Each file contains **intentional anomalies**.

**What you need to do**

1.  Ingest each file into Snowflake using SQL.

2.  Design a canonical data model that can represent all three clients'
    data.

3.  Transform the raw data into the canonical structure.

4.  Identify and handle anomalies (duplicates, nulls, invalid values).

5.  Provide:

    -   Raw ingestion DDL

    -   Canonical DDL

    -   Transformation SQL

    -   Notes on how you handled anomalies


in the project you are gonig to explain also why did you get to this solution taking into aacount all tradeoffs you had to make in order to implement it and explain the ratoinale behind the exploratory data analysis you made before creating the solution in a md file.

you are going to define how you came in a detailed way how you defined the canonical data model. iwhat data modelling approach you used and why.

the approach you are going to take is using a kimball modelling apporach, taking into account things that can be considered, such as time and date dimensions or geography dimensions, in case any of them apply.

actually you are going to make two projects out of this, one using dbt ant the other one wihout using it.

follow the order ussualy a data engineering project should start within the industry this data is referring to.

implement data quality steps for the pipelines based on the EDA findings.

make a diagram for data flow and another relational diagram of the project.

based on snowflake best practices, implement the ingestion the most optimal way possible by taking into account the nature of any of this files, documenting how they should be done in case files reside in cloud storage,local storage or api extraction.

now, based on snowflake best practices implement processes for dataops in order comply with aws well architechted pillars, not necesarrilly this solution being implemented there, only following those best practices.

each project (dbt and sql only) shoud have a structure that follows the order of implementation in subfolders.

Since the approach is an ELT, the ingestion shoud be made first. so the ingestion code should be seen and the EDA is made inmediately after the ingestion. Hence, the EDA findings should me shown with their corresponding SQL statements that led to them.

Finally create a manual for the engineers in a readme.md file explaining all the things they have to do in order to deploy this projects, where to find the documentation, which secrets must be put in github actions to deploy everything and how this project was vibe coded explaining how me (the author of this project) guided every step following best practices.