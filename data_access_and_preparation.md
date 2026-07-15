# Data Access and Preparation

This project uses the MIMIC-IV database.

## Step 1. Obtain Access to MIMIC-IV

To access the database:

1. Create a PhysioNet account.
2. Complete the required human subjects research training.
3. Apply for credentialed access to MIMIC-IV.
4. Accept the data use agreement.

More information is available on the PhysioNet website.

---

## Step 2. Download the Required Files

Download the following files from MIMIC-IV:

- diagnosis.csv.gz
- admissions.csv.gz
- patients.csv.gz
- edstays.csv.gz
- omr.csv.gz

The following file is also required:

- icd10cmtoicd9gem_quotes_removed.csv

This file contains General Equivalence Mappings (GEMs) used to map ICD-10 codes to ICD-9 codes.

---

## Step 3. Organise the Files

Place all files in your working directory.

For example:

```
project_folder/

diagnosis.csv.gz
admissions.csv.gz
patients.csv.gz
edstays.csv.gz
omr.csv.gz
icd10cmtoicd9gem_quotes_removed.csv
analysis.R
```

---

## Step 4. Update File Paths

The original script uses:

```r
setwd("/Users/Maira/Downloads/")
```

Replace this with the path to your local project directory.

The SQLite database path should also be updated:

```r
DBFile <- "/Users/Maira/Downloads/exam_2.db"
```

---

## Step 5. Run the Script

Run the R script from top to bottom.

The script performs:

- Data import
- Cohort selection
- Data cleaning
- Variable creation
- Statistical analyses
- Table generation
- Logistic regression modelling

Several intermediate datasets are generated during the analysis.

---

## Notes

The MIMIC-IV dataset cannot be redistributed.

Only the code used to generate the study cohort and perform the statistical analyses is provided in this repository.
