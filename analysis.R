# =============================================================================
# 1. PROJECT SETUP
# =============================================================================

rm(list = ls())

# =============================================================================
# 2. LOAD REQUIRED PACKAGES
# =============================================================================

install.packages("dplyr")
library(dplyr)

install.packages("readr")
library(readr)

setwd("/Users/Maira/Downloads/")

# To join the tables
install.packages("DBI")
library(DBI)
install.packages("RSQLite")
library(RSQLite)

# =============================================================================
# 3. CONNECT TO SQLITE DATABASE
# =============================================================================

DBFile <- "/Users/Maira/Downloads/exam_2.db"

con = dbConnect(RSQLite::SQLite(), dbname=DBFile) #important! Here you first connect with your database file

# =============================================================================
# 4. IMPORT MIMIC-IV TABLES
# =============================================================================

# Load the ICD table MIMIC IV ED
diagnoses_icd <- read_csv("diagnosis.csv.gz")
dbWriteTable(con, "diagnoses_icd", diagnoses_icd, overwrite = TRUE)

# Load the admissions table MIMIC IV
admissions <- read_csv("admissions.csv.gz")
dbWriteTable(con, "admissions", admissions)

# Load the patients table MIMIC IV
patients <- read_csv("patients.csv.gz")
dbWriteTable(con, "patients", patients)

# Load the ed stays table MIMIC IV
edstays <- read_csv("edstays.csv.gz")
dbWriteTable(con, "edstays", edstays)

# Online Medical Record (omr) table (MIMIC IV) - with Blood pressure, Weight, BMI, and Height
omr <- read_csv("omr.csv.gz") 
dbWriteTable(con, "omr", omr)

# =============================================================================
# 5. IMPORT ICD-10 TO ICD-9 GENERAL EQUIVALENCE MAPPINGS
# =============================================================================

# General Equivalence Mappings (GEMs) - ICD 10 to ICD 9
icd10_to_icd9 <- read_csv("icd10cmtoicd9gem_quotes_removed.csv")

dbWriteTable(con, "icd10_to_icd9", icd10_to_icd9)

# =============================================================================
# 6. EXPLORE ICD CODES
# =============================================================================

# Most common ICD codes
common_icd_codes <- dbGetQuery(con, "
  SELECT icd_code, COUNT(*) AS frequency
  FROM diagnoses_icd
  GROUP BY icd_code
  ORDER BY frequency DESC
  LIMIT 10
")
print(common_icd_codes)


# How many patients in the diagnoses dataset = 205,129
query_patient_count <- "
  SELECT COUNT(DISTINCT subject_id) 
  FROM diagnoses_icd
"
dbGetQuery(con, query_patient_count)


# Run the query
result <- dbGetQuery(con, "
  SELECT icd_code, COUNT(*) AS count
  FROM diagnoses_icd
  GROUP BY icd_code
  ORDER BY count DESC
  LIMIT 10
")

print(result)

# =============================================================================
# 7. IDENTIFY AMI AND STROKE PATIENTS
# =============================================================================

# GEM for AMI
query <- "
 SELECT DISTINCT icd9cm
FROM icd10_to_icd9
WHERE icd10cm LIKE 'I21%';
"
dbGetQuery(con, query)


# GEM for stroke
query <- "
SELECT DISTINCT icd9cm
FROM icd10_to_icd9
WHERE icd10cm LIKE 'I61%'
   OR icd10cm LIKE 'I63%'
"

dbGetQuery(con, query)


#Sample with AMI patients + stroke (n = 5261) 

dbExecute(con, "
  CREATE TABLE AMI_stroke_patients AS
  SELECT d.*
  FROM diagnoses_icd d
  WHERE d.subject_id IN (
    SELECT DISTINCT subject_id
    FROM diagnoses_icd
    WHERE UPPER(icd_code) LIKE '410%' 
       OR UPPER(icd_code) LIKE 'I21%' 
       OR UPPER(icd_code) LIKE 'I61%' 
       OR UPPER(icd_code) LIKE 'I63%' 
       OR icd_code IN (
         '431', '43391', '43321', '43301', '43311', '43381',
         '43401', '43411', '43491', '43331'
       )
  )
")


AMI_stroke_patients<- dbReadTable(con, "AMI_stroke_patients")

query <- "
  SELECT COUNT(DISTINCT subject_id)
  FROM AMI_stroke_patients
"
dbGetQuery(con, query)

# =============================================================================
# 8. PREPARE OMR DATA (BMI AND BLOOD PRESSURE)
# =============================================================================

# Improve omr table - create columns for BMI and blood pressure
install.packages("tidyverse")
library(tidyverse)

# Reshaping the omr table to wide format
omr_wide <- omr %>%
  pivot_wider(names_from = result_name, values_from = result_value)


library(dplyr)

# Get the latest blood pressure and BMI for each subject_id
latest_bmi_bp <- omr_wide %>%
  group_by(subject_id) %>%
  arrange(chartdate, .by_group = TRUE) %>%
  summarise(
    latest_blood_pressure = last(`Blood Pressure`, order_by = chartdate),
    latest_bmi = last(`BMI (kg/m2)`, order_by = chartdate),
    .groups = "drop"
  )

# This is already the clean 1-row-per-subject table
omr_wide_with_latest <- latest_bmi_bp

# Save the latest_bmi_bp dataframe (omr_wide_with_latest) as a table in the database
dbWriteTable(con, "omr_wide_with_latest", omr_wide_with_latest)


### patients with both BP AND BMI data in AMI_stroke_patients = 3895
# Join the two tables by subject_id
ami_with_omr <- AMI_stroke_patients %>%
  left_join(omr_wide_with_latest, by = "subject_id")

# Count how many patients have each variable
ami_with_omr %>%
  summarise(
    n_total = n_distinct(subject_id),
    n_with_bp = n_distinct(subject_id[!is.na(latest_blood_pressure)]),
    n_with_bmi = n_distinct(subject_id[!is.na(latest_bmi)]),
    n_with_both = n_distinct(subject_id[!is.na(latest_blood_pressure) & !is.na(latest_bmi)])
  )

ami_with_omr <- ami_with_omr %>%
  select(subject_id, latest_blood_pressure, latest_bmi)

dbWriteTable(con, "ami_with_omr", ami_with_omr)


# Remove duplicates and keep only one row per subject_id - 23,211 ids
ami_with_omr_no_duplicates <- ami_with_omr %>%
  distinct(subject_id, .keep_all = TRUE)

dbWriteTable(con, "ami_with_omr_no_duplicates", ami_with_omr_no_duplicates)

# =============================================================================
# 9. CREATE ANALYTICAL STUDY SAMPLE
# =============================================================================

# Only the columns I am interested in
dbExecute(con, "
  CREATE TABLE AMI_stroke_sample AS
  SELECT 
      ami.subject_id,
      i.icd_code,
      a.deathtime,
      a.dischtime,
      a.marital_status,
      a.race,
      p.gender,
      p.anchor_age,
      o.latest_blood_pressure,
      o.latest_bmi
  FROM 
      AMI_stroke_patients ami
  JOIN 
      diagnoses_icd i ON ami.subject_id = i.subject_id
  LEFT JOIN 
      admissions a ON ami.subject_id = a.subject_id
  LEFT JOIN 
      patients p ON ami.subject_id = p.subject_id
  LEFT JOIN 
      ami_with_omr_no_duplicates o ON ami.subject_id = o.subject_id;
")

AMI_stroke_sample <- dbReadTable(con, "AMI_stroke_sample")

length(unique(AMI_stroke_sample$subject_id))
# 5261

# =============================================================================
# 10. CREATE IN-HOSPITAL MORTALITY VARIABLE
# =============================================================================

# Create variable mortality (1 or 0)
AMI_stroke_sample$mortality <- ifelse(
  !is.na(AMI_stroke_sample$deathtime) & 
    AMI_stroke_sample$deathtime <= AMI_stroke_sample$dischtime,
  1, 0
)

# How many patients died and how many survived - died: 661
library(dplyr)

mortality_count <- AMI_stroke_sample %>%
  group_by(subject_id) %>%
  summarise(mortality = max(mortality))  # max ensures we consider the patient's overall mortality status

# Count unique patients by mortality status
mortality_summary <- mortality_count %>%
  count(mortality)

# Show the results
mortality_summary

# =============================================================================
# 11. IDENTIFY HYPERLIPIDEMIA PATIENTS
# =============================================================================

# GEM for hyperlipidemia
query <- "
  SELECT DISTINCT icd9cm
  FROM icd10_to_icd9
  WHERE icd10cm IN ('E780', 'E7800', 'E7801', 'E781', 'E782', 'E783', 'E784', 'E7849', 'E785');
"
dbGetQuery(con, query)

# Number of patients with AMI & stroke and hyperlipidemia = 626
query <- "
SELECT COUNT(DISTINCT a.subject_id) AS n_hyperlipidemia
FROM diagnoses_icd d
JOIN AMI_stroke_sample a ON d.subject_id = a.subject_id
WHERE d.icd_code IN (
  'E780', 'E7800', 'E7801', 'E781', 'E782', 'E783', 'E784', 'E7849', 'E785',
  '2720', '2721', '2722', '2723', '2724'
)
"
dbGetQuery(con, query)

# add a hyperlipidemia variable
# Define the ICD codes for hyperlipidemia
hyperlipidemia_icds <- c(
  "E780", "E7800", "E7801", "E781", "E782", "E783", "E784", "E7849", "E785",
  "2720", "2721", "2722", "2723", "2724"
)

# Identify patients with those ICD codes
hyperlipidemia_patients <- diagnoses_icd %>%
  filter(icd_code %in% hyperlipidemia_icds) %>%
  distinct(subject_id)

# Add the new variable to your main dataset
AMI_stroke_sample <- AMI_stroke_sample %>%
  mutate(hyperlipidemia = ifelse(subject_id %in% hyperlipidemia_patients$subject_id, 1, 0))

## How many hyperlipidemia patients died - 74
hyperlipidemia_mortality_count <- AMI_stroke_sample %>%
  filter(hyperlipidemia == 1, mortality == 1) %>%
  distinct(subject_id) %>%
  count()

print(hyperlipidemia_mortality_count)

# Count number of hyperlipidemia patients who survived - 624
survivors_with_hyperlipidemia <- AMI_stroke_sample %>%
  filter(hyperlipidemia == 1, mortality == 0) %>%
  summarise(n_survived = n_distinct(subject_id))

print(survivors_with_hyperlipidemia)

# =============================================================================
# 12. DESCRIBE BMI AND BLOOD PRESSURE AVAILABILITY
# =============================================================================

### How many patients have BP AND BMI in AMI_stroke_sample
# Logical vectors for each condition
has_bmi <- !is.na(AMI_stroke_sample$latest_bmi)
has_bp  <- !is.na(AMI_stroke_sample$latest_blood_pressure)

# Unique subject IDs per case
bmi_only     <- unique(AMI_stroke_sample$subject_id[has_bmi & !has_bp])
bp_only      <- unique(AMI_stroke_sample$subject_id[!has_bmi & has_bp])
both_bp_bmi  <- unique(AMI_stroke_sample$subject_id[has_bmi & has_bp])
neither      <- unique(AMI_stroke_sample$subject_id[!has_bmi & !has_bp])

# Print counts
cat("Patients with only BMI: ", length(bmi_only), "\n") #665
cat("Patients with only BP: ", length(bp_only), "\n") #602
cat("Patients with both: ", length(both_bp_bmi), "\n") #511
cat("Patients with neither: ", length(neither), "\n") #397


# TABLE ONE with this table

## Distribution of AGE = not normally distributed

shapiro.test(sample(AMI_stroke_sample$anchor_age, 5000))


install.packages("forcats")   # Only if not already installed
library(forcats)
library(dplyr)

# =============================================================================
# 13. CREATE BMI AND BLOOD PRESSURE CATEGORIES
# =============================================================================

# Categorize BMI and Blood Pressure
AMI_stroke_sample <- AMI_stroke_sample %>%
  mutate(
    bmi_category = case_when(
      `latest_bmi` < 18.5 ~ "Underweight",
      `latest_bmi` >= 18.5 & `latest_bmi` < 25 ~ "Normal weight",
      `latest_bmi` >= 25 & `latest_bmi` < 30 ~ "Pre-obesity",
      `latest_bmi` >= 30 ~ "Obesity"
    ),
    bp_category = case_when(
      `latest_blood_pressure` < 120 ~ "Normal",
      `latest_blood_pressure` >= 120 & `latest_blood_pressure` < 130 ~ "Elevated",
      `latest_blood_pressure` >= 130 ~ "Hypertension"
    )
  )

# =============================================================================
# 14. CLEAN DEMOGRAPHIC VARIABLES
# =============================================================================

# Clean up categorical variables
AMI_stroke_sample_grouped <- AMI_stroke_sample %>%
  mutate(
    race_group = case_when(
      grepl("^ASIAN", race, ignore.case = TRUE) ~ "ASIAN",
      grepl("^BLACK", race, ignore.case = TRUE) ~ "BLACK/AFRICAN",
      grepl("^HISPANIC|LATINO", race, ignore.case = TRUE) ~ "HISPANIC OR LATINO",
      grepl("^WHITE", race, ignore.case = TRUE) ~ "WHITE",
      TRUE ~ "OTHER/UNKNOWN"
    ),
    
    mortality = ifelse(is.na(deathtime), 0, 1),
    
    marital_status = fct_na_value_to_level(as.factor(marital_status), level = "Other/Unknown")
  )

dbWriteTable(con, "AMI_stroke_sample_grouped", AMI_stroke_sample_grouped)


library(dplyr)

AMI_stroke_sample_grouped %>%
  distinct(subject_id, mortality) %>%
  count(mortality)

## here there are 5679 patients - 4962 survived, 717 died

hyperlipidemia_mortality_count <- AMI_stroke_sample_grouped %>%
  filter(hyperlipidemia == 1, mortality == 1) %>%
  distinct(subject_id) %>%
  count()

print(hyperlipidemia_mortality_count)

## 80 hyperlipidemia patients died

write.csv(AMI_stroke_sample_grouped, "AMI_stroke_sample_grouped.csv", row.names = FALSE)

# =============================================================================
# 15. IDENTIFY COMORBIDITIES USING ICD CODES
# =============================================================================

# Ensure icd_code is character - these are ICD 10 and 9 codes
AMI_stroke_sample_grouped <- AMI_stroke_sample_grouped %>%
  mutate(icd_code = as.character(icd_code)) %>%
  mutate(
    # 1. Shock
    shock = as.integer(grepl("^785\\.5|^R57$", icd_code)),
    
    # 2. Diabetes with Complications
    diabetes_comp = as.integer(grepl("^250\\.([1-9])$|^E(1[0-4])\\.[0-8]$", icd_code)),
    
    # 3. Congestive Heart Failure
    chf = as.integer(grepl("^428|^I09\\.9$|^I11\\.0$|^I13\\.0$|^I13\\.2$|^I25\\.5$|^I42\\.0$|^I42\\.[5-9]$|^I43|^I50|^P29\\.0$", icd_code)),
    
    # 4. Cancer
    cancer = as.integer(grepl("^(14[0-9]|1[5-9][0-9]|20[0-8])\\.|^C(0[0-9]|[1-8][0-9]|9[0-7])", icd_code)),
    
    # 5. Cerebrovascular Disease
    cerebrovascular = as.integer(grepl("^43[0-8](\\..*)?$|^G45(\\..*)?$|^G46(\\..*)?$|^H34\\.0$|^I6[0-9](\\..*)?$", icd_code)),
    
    # 6. Pulmonary Edema
    pulmonary_edema = as.integer(grepl("^518\\.4$|^514(\\..*)?$|^J18\\.2$|^J81(\\..*)?$", icd_code)),
    
    # 7. Acute Renal Failure
    acute_rf = as.integer(grepl("^584(\\..*)?$|^586(\\..*)?$|^788\\.5$|^N17(\\..*)?$|^N19(\\..*)?$|^R34(\\..*)?$", icd_code)),
    
    # 8. Chronic Renal Failure
    chronic_rf = as.integer(grepl("^585(\\..*)?$|^403(\\..*)?$|^404(\\..*)?$|^996\\.7$|^V45\\.1$|^N18(\\..*)?$|^T82\\.4$|^Z49\\.2$|^Z99\\.2$", icd_code)),
    
    # 9. Cardiac Dysrhythmias
    dysrhythmias = as.integer(grepl("^427(\\..*)?$|^I44\\.[1-3]$|^I45\\.6$|^I45\\.9$|^I46(\\..*)?$|^I47(\\..*)?$|^I48(\\..*)?$|^I49(\\..*)?$|^R00\\.[018]$|^T82\\.1$|^Z45\\.0$|^Z95\\.0$", icd_code)),
    
    # 10. COPD
    COPD = as.integer(
      grepl("^J44", icd_code) | icd_code %in% c("49122", "49321", "49121", "49322", "49120", "49320", "496")
    ),
    
    # 11. Depression
    depression = as.integer(
      grepl("^F32|^F33", icd_code) | icd_code %in% c(
        "29621", "29622", "29623", "29624", "2980", "29625", "29626", "29682", "29620",
        "311", "29631", "29632", "29633", "29634", "29630", "29635", "29636", "29699"
      )
    )
  )

# =============================================================================
# 16. CREATE COMORBIDITY VARIABLES
# =============================================================================

# Step 1: Generate comorbidity flags per patient (subject_id)
comorbidity_flags <- AMI_stroke_sample_grouped %>%
  group_by(subject_id) %>%
  summarise(across(
    c(shock, diabetes_comp, chf, cancer, cerebrovascular, 
      pulmonary_edema, acute_rf, chronic_rf, dysrhythmias, COPD, depression),
    ~ as.integer(any(. == 1))
  ), .groups = "drop")

# Step 2: Remove existing flags from admissions-level data
AMI_stroke_sample_grouped <- AMI_stroke_sample_grouped %>%
  select(-c(shock, diabetes_comp, chf, cancer, cerebrovascular,
            pulmonary_edema, acute_rf, chronic_rf, dysrhythmias, COPD, depression))

# Step 3: Merge comorbidity flags back by subject_id
AMI_stroke_sample_grouped <- AMI_stroke_sample_grouped %>%
  left_join(comorbidity_flags, by = "subject_id")

# Step 4: Count comorbidities per admission (based on patient-level flags)
AMI_stroke_sample_grouped <- AMI_stroke_sample_grouped %>%
  mutate(
    num_comorbidities = rowSums(across(c(shock, diabetes_comp, chf, cancer, 
                                         cerebrovascular, pulmonary_edema, 
                                         acute_rf, chronic_rf, dysrhythmias, COPD, depression))),
    num_comorbidities_cat = cut(num_comorbidities, 
                                breaks = c(0, 1, 2, Inf),
                                labels = c("1", "2", "3+"))
  )

dbWriteTable(con, "AMI_stroke_sample_grouped", AMI_stroke_sample_grouped, overwrite = TRUE)

AMI_stroke_sample_grouped %>%
  distinct(subject_id, mortality) %>%
  count(mortality)

## here there are 5679 patients = 4962 did not die and 717 died

AMI_stroke_sample_grouped %>%
  filter(hyperlipidemia == 1, mortality == 1) %>%
  distinct(subject_id) %>%
  count()

## 80 hyperlipidemia patients who died

# =============================================================================
# 17. FILTER IN-HOSPITAL MORTALITY CASES
# =============================================================================

## Only keep the patients that died before or after discharge = in-hospital mortality
AMI_stroke_sample_grouped_filtered <- dbGetQuery(con, "
  SELECT *
  FROM AMI_stroke_sample_grouped
  WHERE deathtime IS NULL OR deathtime <= dischtime
")


AMI_stroke_sample_grouped_filtered %>%
  distinct(subject_id, mortality) %>%
  count(mortality)

## here there are 5679 patients = 4962 did not die and 661 died

AMI_stroke_sample_grouped_filtered %>%
  filter(hyperlipidemia == 1, mortality == 1) %>%
  distinct(subject_id) %>%
  count()

## 74 hyperlipidemia patients who died

write.csv(AMI_stroke_sample_grouped_filtered, "AMI_stroke_sample_grouped_filtered.csv", row.names = FALSE)

# =============================================================================
# 18. CREATE PATIENT-LEVEL ANALYTICAL DATASET
# =============================================================================

cleaned_data <- AMI_stroke_sample_grouped_filtered %>%
  group_by(subject_id) %>%
  summarise(
    icd_code = paste(unique(icd_code), collapse = ", "),
    
    marital_status = {
      vals <- unique(ifelse(as.character(marital_status) == "OTHER", "OTHER/UNKNOWN", as.character(marital_status)))
      vals <- vals[vals != "OTHER/UNKNOWN"]
      if (length(vals) > 0) vals[1] else "OTHER/UNKNOWN"
    },
    
    race_group = {
      vals <- unique(ifelse(as.character(race_group) == "OTHER", "OTHER/UNKNOWN", as.character(race_group)))
      vals <- vals[vals != "OTHER/UNKNOWN"]
      if (length(vals) > 0) vals[1] else "OTHER/UNKNOWN"
    },
    
    mortality = max(mortality, na.rm = TRUE),
    
    hyperlipidemia = max(hyperlipidemia, na.rm = TRUE),
    
    # Demographics
    gender = first(gender),
    anchor_age = first(anchor_age),
    bmi_category = first(bmi_category),
    bp_category = first(bp_category),
    
    # Comorbidities
    shock = max(shock, na.rm = TRUE),
    diabetes_comp = max(diabetes_comp, na.rm = TRUE),
    chf = max(chf, na.rm = TRUE),
    cancer = max(cancer, na.rm = TRUE),
    cerebrovascular = max(cerebrovascular, na.rm = TRUE),
    pulmonary_edema = max(pulmonary_edema, na.rm = TRUE),
    acute_rf = max(acute_rf, na.rm = TRUE),
    chronic_rf = max(chronic_rf, na.rm = TRUE),
    dysrhythmias = max(dysrhythmias, na.rm = TRUE),
    COPD = max(COPD, na.rm = TRUE),
    depression = max(depression, na.rm = TRUE),
    
    
    # Number of comorbidities
    num_comorbidities_cat = shock + diabetes_comp + chf + cancer + cerebrovascular +
      pulmonary_edema + acute_rf + chronic_rf + dysrhythmias, COPD, depression,
    
    .groups = "drop"
  )

dbWriteTable(con, "cleaned_data", cleaned_data, overwrite = TRUE)

write.csv(cleaned_data, "cleaned_data.csv", row.names = FALSE)


# Count how many people have mortality = 661
cleaned_data %>%
  filter(mortality == 1) %>%
  nrow()

# Count how many people with hyperlipidemia have died = 74
cleaned_data %>%
  filter(mortality == 1, hyperlipidemia == 1) %>%
  nrow()

# =============================================================================
# 19. GENERATE TABLE 1: BASELINE CHARACTERISTICS
# =============================================================================

install.packages("tableone")
library(tableone)

# Add comorbidities and the number of comorbidities variable
vars <- c(
  "gender", "anchor_age", "race_group", "marital_status", 
  "bmi_category", "bp_category", 
  "shock", "diabetes_comp", "chf", "cancer", "cerebrovascular", 
  "pulmonary_edema", "acute_rf", "chronic_rf", "dysrhythmias", "COPD", "depression",
  "num_comorbidities_cat", "hyperlipidemia", "mortality" # Add mortality to vars
)

# Ensure comorbidities and number of comorbidities are treated as factors
factorVars <- c(
  "shock", "diabetes_comp", "chf", "cancer", "cerebrovascular", 
  "pulmonary_edema", "acute_rf", "chronic_rf", "dysrhythmias", "COPD", "depression",
  "num_comorbidities_cat", "hyperlipidemia", "mortality" # Add mortality as factor
)

# Ensure 'mortality' and 'hyperlipidemia' are factors
cleaned_data$hyperlipidemia <- factor(cleaned_data$hyperlipidemia, levels = c(0, 1))
cleaned_data$mortality <- factor(cleaned_data$mortality, levels = c(0, 1), exclude = NULL)

# Create the table, stratifying by hyperlipidemia and grouping by mortality
table1_bmi_bp <- CreateTableOne(
  vars = vars,
  strata = "hyperlipidemia",  # Strata by hyperlipidemia
  data = cleaned_data,
  factorVars = factorVars,
  addOverall = TRUE
)

# Print Table 1
print(table1_bmi_bp, showAllLevels = TRUE, formatOptions = list(big.mark = ","), missing = TRUE)

# Viewable data frame
table1_df <- print(table1_bmi_bp, quote = FALSE, noSpaces = TRUE)

table1_df <- as.data.frame(print(table1_bmi_bp, quote = FALSE, noSpaces = TRUE))

table1_df$Variable <- rownames(table1_df)

table(cleaned_data$mortality)

library(dplyr)
library(tidyr)

summary_table <- cleaned_data %>%
  group_by(hyperlipidemia, mortality) %>%
  summarise(Count = n(), .groups = 'drop') %>%
  group_by(hyperlipidemia) %>%
  mutate(Percentage = round(100 * Count / sum(Count), 1)) %>%
  arrange(hyperlipidemia, mortality)

# Print the summary
print(summary_table)

# Install required packages if not already installed
install.packages("officer")
install.packages("flextable")

# Load the libraries
library(officer)
library(flextable)

# Convert table1_df to flextable
table1_flex <- flextable::flextable(table1_df)

# Create a new Word document and add the table
doc <- read_docx() %>%
  body_add_par("Table 1: Summary Statistics by Mortality", style = "heading 1") %>%
  body_add_flextable(table1_flex)

# Save the document
print(doc, target = "Table1_Mortality.docx")


cleaned_data <- read_csv("cleaned_data (2).csv")
dbWriteTable(con, "diagnoses_icd", diagnoses_icd, overwrite = TRUE)

# =============================================================================
# 20. SUMMARISE AGE DISTRIBUTION
# =============================================================================

# For age in table 1
# Load dplyr for summarisation
library(dplyr)

# Ensure 'hyperlipidemia' is a factor
cleaned_data$hyperlipidemia <- factor(cleaned_data$hyperlipidemia, levels = c(0, 1),
                                      labels = c("No Hyperlipidemia", "Hyperlipidemia"))

# Create summary table with Q1, Median, Q3
age_summary <- cleaned_data %>%
  group_by(hyperlipidemia) %>%
  summarise(
    Q1 = quantile(anchor_age, 0.25, na.rm = TRUE),
    Median = median(anchor_age, na.rm = TRUE),
    Q3 = quantile(anchor_age, 0.75, na.rm = TRUE)
  ) %>%
  ungroup()

# Add overall summary
overall_summary <- cleaned_data %>%
  summarise(
    Q1 = quantile(anchor_age, 0.25, na.rm = TRUE),
    Median = median(anchor_age, na.rm = TRUE),
    Q3 = quantile(anchor_age, 0.75, na.rm = TRUE)
  ) %>%
  mutate(hyperlipidemia = "Overall")

# Combine all summaries
full_summary <- bind_rows(overall_summary, age_summary) %>%
  select(hyperlipidemia, Q1, Median, Q3)

# View the summary
print(full_summary)

# Wilcoxon rank-sum test (non-parametric test for two independent groups)
p_value <- wilcox.test(anchor_age ~ hyperlipidemia, data = cleaned_data)$p.value

# Print the p-value
cat("P-value for difference in anchor_age by hyperlipidemia status:", round(p_value, 4), "\n")

# =============================================================================
# 21. ASSESS MULTICOLLINEARITY
# =============================================================================

# Check for correlations - multicollinearity
# Install and load required packages (run once)
install.packages(c("rstatix", "dplyr", "tidyr", "tibble"))
library(rstatix)
library(dplyr)
library(tidyr)
library(tibble)

# Define ID columns to exclude from analysis
id_columns <- c("subject_id", "participant_id")  # Adjust if needed

# Remove ID columns from your data
analysis_data <- cleaned_data %>% select(-one_of(id_columns))

# Split data into numeric and categorical variables
num_vars <- analysis_data %>% select(where(is.numeric))
cat_vars <- analysis_data %>% select(where(~ is.factor(.) || is.character(.)))

# 1. Numeric vs Numeric — Pearson correlation
num_num_corr <- cor(num_vars, use = "complete.obs") %>%
  round(2) %>%
  as.data.frame() %>%
  rownames_to_column("Var1") %>%
  pivot_longer(-Var1, names_to = "Var2", values_to = "Correlation") %>%
  mutate(Type = "Numeric-Numeric")

# 2. Categorical vs Categorical — Cramér's V
cat_names <- names(cat_vars)
cat_pairs <- combn(cat_names, 2, simplify = FALSE)

cat_cat_corr <- lapply(cat_pairs, function(pair) {
  vars <- analysis_data[, pair] %>% drop_na()
  if (nrow(vars) > 0) {
    crv <- tryCatch(cramer_v(vars[[1]], vars[[2]], ci = FALSE)$cramer_v, error = function(e) NA)
    data.frame(Var1 = pair[1], Var2 = pair[2], Correlation = crv, Type = "Categorical-Categorical")
  } else {
    NULL
  }
}) %>% bind_rows()

# 3. Numeric vs Categorical — ANOVA effect size (eta squared)
num_cat_corr <- expand.grid(Num = names(num_vars), Cat = names(cat_vars), stringsAsFactors = FALSE)

num_cat_results <- apply(num_cat_corr, 1, function(row) {
  df <- analysis_data[, c(row["Num"], row["Cat"])] %>% drop_na()
  if (nrow(df) > 2 && length(unique(df[[row["Cat"]]])) > 1) {
    formula <- as.formula(paste(row["Num"], "~", row["Cat"]))
    eta <- tryCatch({
      res <- anova_test(data = df, formula = formula)
      if ("effsize" %in% names(res)) {
        res$effsize$ges[1]
      } else {
        NA
      }
    }, error = function(e) NA)
    
    if (length(eta) == 1) {
      data.frame(
        Var1 = row["Num"],
        Var2 = row["Cat"],
        Correlation = eta,
        Type = "Numeric-Categorical"
      )
    } else {
      NULL
    }
  } else {
    NULL
  }
}) %>% bind_rows()

# Combine all correlation results
correlation_summary <- bind_rows(num_num_corr, cat_cat_corr, num_cat_results)

# Filter correlations with absolute value greater than 0.8
filtered_summary <- correlation_summary %>% 
  filter(!is.na(Correlation)) %>%
  filter(abs(Correlation) > 0.8)

# View filtered results
View(filtered_summary)

# =============================================================================
# 22. UNIVARIABLE LOGISTIC REGRESSION
# =============================================================================

## Logistic regression

# Univariable regression
uni_model <- glm(mortality ~ hyperlipidemia, data = cleaned_data, family = binomial)

summary(uni_model)

# Odds ratio and 95% CI
exp(cbind(OR = coef(uni_model), confint(model_chf)))

# =============================================================================
# 23. MULTIVARIABLE FIRTH'S LOGISTIC REGRESSION
# =============================================================================

factor_vars <- cleaned_data %>%
  select(where(~ is.factor(.) || is.character(.)))

sapply(factor_vars, function(x) levels(factor(x))[1])

# Load libraries
library(logistf)
library(dplyr)
library(flextable)
library(officer)

# Set reference levels
cleaned_data <- cleaned_data %>%
  mutate(
    race_group = relevel(factor(race_group), ref = "WHITE"),
    marital_status = relevel(factor(marital_status), ref = "MARRIED"),
    bp_category = relevel(factor(bp_category), ref = "Normal"),
    num_comorbidities_cat = relevel(factor( num_comorbidities_cat), ref = "0"),
    cancer = factor(cancer, levels = c(0, 1)),
    chf = factor(chf, levels = c(0, 1)),
    cerebrovascular = factor(cerebrovascular, levels = c(0, 1)),
    pulmonary_edema = factor(pulmonary_edema, levels = c(0, 1)),
    acute_rf = factor(acute_rf, levels = c(0, 1)),
    COPD = factor(COPD, levels = c(0, 1)),
    depression = factor(depression, levels = c(0, 1))
  )

# Fit Firth logistic regression
mod_firth <- logistf(
  mortality ~ hyperlipidemia +
    anchor_age +
    gender +
    race_group +
    marital_status +
    bmi_category +
    bp_category +
    num_comorbidities_cat,
  data = cleaned_data
)

summary(mod_firth)

# =============================================================================
# 24. EXPORT RESULTS
# =============================================================================

# Extract model results directly from mod_firth
results <- data.frame(
  term = names(mod_firth$coefficients),
  OR = exp(mod_firth$coefficients),
  `2.5 %` = exp(mod_firth$ci.lower),
  `97.5 %` = exp(mod_firth$ci.upper),
  p = mod_firth$prob
)

colnames(results) <- c("term", "OR", "2.5 %", "97.5 %", "p")

# Format to 2 decimals
results <- results %>%
  mutate(
    OR = sprintf("%.2f", OR),
    `2.5 %` = sprintf("%.2f", .data[["2.5 %"]]),
    `97.5 %` = sprintf("%.2f", .data[["97.5 %"]]),
    p = ifelse(is.na(p), "", sprintf("%.2f", p))
  )

# Add reference levels manually
factor_vars <- c("hyperlipidemia", "gender", "race_group", "marital_status", 
                 "bmi_category", "bp_category", "chf", "cancer", "cerebrovascular", 
                 "pulmonary_edema", "acute_rf", "COPD", "depression", "num_comorbidities_cat")

reference_rows <- lapply(factor_vars, function(var) {
  if (is.factor(cleaned_data[[var]])) {
    ref_level <- levels(cleaned_data[[var]])[1]
    data.frame(
      term = paste0(var, ref_level),
      OR = "1.00",
      `2.5 %` = "1.00",
      `97.5 %` = "1.00",
      p = ""
    )
  } else {
    NULL
  }
}) %>% bind_rows()

# Combine results and sort
final_model <- bind_rows(results, reference_rows) %>%
  arrange(term)

# Export to Word
ft <- flextable(final_model)
doc <- read_docx() %>%
  body_add_flextable(ft)
print(doc, target = "firth_model_results.docx")

# =============================================================================
# DISCONNECT DATABASE
# =============================================================================

dbDisconnect(con)
