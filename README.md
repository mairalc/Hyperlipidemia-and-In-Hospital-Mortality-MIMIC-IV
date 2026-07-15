# Hyperlipidemia as a Risk Factor for In-Hospital Mortality in Emergency Department Patients with Acute Myocardial Infarction or Cerebrovascular Accident: A MIMIC-IV Retrospective Cohort Study

## Author

- Maira Luchini Costa, MSc
- University of Lucerne, Switzerland

## Project Overview

This project was completed as part of the master's course **Analysis of Routinely Collected Healthcare Data** in May 2025 in the MSc in Health Sciences (Major in Health Economics and Policy) at the University of Lucerne. It involved conducting a retrospective cohort study using the MIMIC-IV database, from cohort selection and data preparation to statistical analysis and interpretation of the results.

The study investigates whether hyperlipidemia is independently associated with in-hospital mortality among emergency department patients diagnosed with acute myocardial infarction (AMI) and/or cerebrovascular accident (stroke) using data from the MIMIC-IV database.

The repository includes:

- `README.md` – project overview and study information.
- `analysis.R` – complete data extraction, cleaning, and statistical analysis pipeline.
- `data_access_and_preparation.md` – instructions for obtaining and preparing the required datasets.
- `abstract.pdf` –  the study abstract and the accompanying Table 1 (baseline characteristics) and Table 2 (multivariable Firth's logistic regression results).

---

## Data Source

This project uses data from the Medical Information Mart for Intensive Care IV (MIMIC-IV) database.

Because MIMIC-IV data are protected and require credentialed access, the data files are not included in this repository.

Users wishing to reproduce the analysis must obtain access to MIMIC-IV and download the required datasets independently.

Required files:

- diagnosis.csv.gz
- admissions.csv.gz
- patients.csv.gz
- edstays.csv.gz
- omr.csv.gz
- icd10cmtoicd9gem_quotes_removed.csv

Instructions for obtaining and preparing the data are provided in:

```
docs/data_access_and_preparation.md
```

---

## Study Population

The study included emergency department patients with:

- Acute myocardial infarction (AMI)
- Cerebrovascular accident (stroke)

Patients were identified using ICD-9 and ICD-10 diagnostic codes.

Final analytical sample:

- 5,237 emergency department admissions

---

## Statistical Analysis

The following analyses were performed:

- Descriptive statistics
- Comparison of baseline characteristics by hyperlipidemia status
- Wilcoxon rank-sum test for age
- Correlation and multicollinearity assessment
- Univariable logistic regression
- Multivariable Firth's logistic regression

The primary outcome was:

- In-hospital mortality

The primary exposure was:

- Hyperlipidemia

Covariates included:

- Age
- Sex
- Race
- Marital status
- BMI category
- Blood pressure category
- Number of comorbidities

---

## Software

Analyses were performed using:

- R

Packages used include:

- dplyr
- readr
- DBI
- RSQLite
- tidyverse
- forcats
- tableone
- officer
- flextable
- rstatix
- logistf
- tidyr
- tibble

---

## Citation

If you use or build upon this code, please cite:

Costa ML. Hyperlipidemia as a Risk Factor for In-Hospital Mortality in Emergency Department Patients with Acute Myocardial Infarction or Cerebrovascular Accident: A MIMIC-IV Retrospective Cohort Study.
