# Customer Retention & Segmentation Analysis: Olist E-commerce

SQL (PostgreSQL) and Power BI analysis of ~96K customers of the Brazilian marketplace Olist. The project asks why so few customers buy again, whether service quality or product category explains it, and which customers actually generate the revenue.

## Executive summary

**Findings**

1. **Only ~2% of customers buy again within 180 days**, and this is flat across the 2017 and 2018 cohorts. Acquisition grew strongly in 2017 (the Nov 2017 cohort is the largest) but retention did not improve.
2. **Late delivery wrecks satisfaction but does not measurably change repurchase.** About half of late-delivery customers leave a 1-star review (vs ~6.5% when on time), yet the repeat-rate difference is 0.31 percentage points and not statistically significant (z = 1.4, 95% CI -0.09 to +0.72 pp).
3. **Value is concentrated in order size, not loyalty.** The two high-value one-time segments (~48% of customers) generate ~77% of revenue. Repeat buyers are the most valuable per head (~1.9x the average) but are only ~2% of customers and ~4% of revenue. <!-- VERIFY: rerun sql/05_rfm_segments.sql on the final window and update these numbers -->

**Recommendations**

1. Prioritise acquiring customers with large first orders and raising order value (bundling, free-shipping thresholds) over mass retention campaigns.
2. Run retention only where it has a chance: cross-sell after the first purchase in categories with above-average repeat rates (`bed_bath_table`, `sports_leisure`, `fashion_bags_accessories`).
3. Test win-back with an A/B pilot with a holdout group before investing: the best-case upside is about 1% of revenue (see assumptions below).

Better delivery is still worth fixing, but for reputation and review scores, not for retention.

## Business questions

| # | Question | Answered in |
|---|---|---|
| Q1 | How many customers come back, and when? | `sql/02_cohort_retention.sql` |
| Q2 | Do late delivery and low reviews explain the low repeat rate? | `sql/03_repeat_by_delivery_review.sql` |
| Q3 | Does the product category of the first order change repeat behaviour? | `sql/04_repeat_by_category.sql` |
| Q4 | Which customers generate the revenue, and is win-back worth it? | `sql/05_rfm_segments.sql` |

## Data and scope

- **Source:** [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) (Kaggle, CC BY-NC-SA 4.0). The raw data is **not** included in this repository; download it from Kaggle.
- **Scope:** delivered orders, Jan 2017 - Aug 2018 (2016 is too sparse; late 2018 is incomplete).
- **Customer identity:** `customer_unique_id`. In this dataset `customer_id` is unique per *order*, so using it makes every customer look like a one-time buyer.
- **Revenue / monetary:** total `payment_value` of delivered orders, in BRL, including freight.

**Definitions**

| Term | Definition |
|---|---|
| Repeat | Another order on a *later calendar day* within 180 days of the first order (same-day split orders do not count) |
| 180-day cohort | Customers whose first delivered order is between 2017-01-01 and 2018-02-28, so everyone has a full 180-day window |
| Late delivery | Delivered after the estimated delivery date |
| RFM scores | Quartiles (NTILE 4) of recency and monetary value; frequency is used as a repeat-buyer flag |

## Method

- **Cohort retention:** monthly cohorts by first purchase month; each cohort only has the month offsets that can be observed, so averages are not diluted by unobservable months.
- **Group comparisons:** two-proportion z-test (pooled) with a 95% confidence interval of the difference, computed in SQL so it can be reproduced.
- **Multiple comparisons:** 24 product categories are compared at once, so a Bonferroni-corrected threshold is used (alpha = 0.05 / 24, |z| >= 3.08).
- **Adapted RFM:** about 98% of customers buy only once, so a classic frequency score carries no information. Frequency is a binary repeat-buyer flag, and recency labels are *relative* (quartile ranks), not absolute business thresholds.

## Findings

### Q1: Retention is very low and does not improve
- Month-1 retention is below 1% for every cohort (about 0.5% weighted across 2017 cohorts) and decays further afterwards. <!-- VERIFY: month 3/6/12 values from sql/02 query 3 -->
- Later cohorts do not retain better than earlier ones. The largest cohort (Nov 2017, 7,060 customers, probably promotion-driven) retains no better than the others.

### Q2: Service quality explains almost nothing about repurchase
Cohort of 55,259 customers, 180-day repeat rate 1.98%.

| Group | Customers | Repeat rate |
|---|---|---|
| On time | 50,998 | 2.00% |
| Late | 4,261 | 1.69% |

- Difference 0.31 pp, z = 1.4, 95% CI -0.09 to +0.72 pp. The CI includes zero. Even at the upper end of the CI, fixing every late delivery would bring back only ~31 customers out of 55K (about 13 at the point estimate).
- Among on-time orders, score 5 vs below 5 gives 2.13% vs 1.81% (z of about 2.5): a small signal that would not survive a strict multiple-comparison correction.
- Late delivery strongly damages satisfaction: roughly 49% of late-delivery customers leave a 1-star review vs ~6.5% of on-time customers. <!-- VERIFY: sql/03 query 4 uses customers WITH a review as denominator; keep the denominator consistent with this sentence -->

Satisfaction is hit hard, but repurchase barely moves. A plausible explanation (a hypothesis, not tested here) is that marketplace shoppers buy per need or per seller rather than out of loyalty to the platform.

### Q3: Product category is the largest differentiator
24 categories with at least 300 customers (51,090 customers), average repeat rate 1.99%, range 0.93% - 3.27%.

- Above average and robust to the multiple-comparison correction: `bed_bath_table` (2.67%). Borderline: `sports_leisure` (2.63%) and `fashion_bags_accessories` (3.27%).
- Below average and robust: `cool_stuff` (1.09%).
- `pet_shop` (3.06%) does not pass the correction. Confidence intervals of the top categories overlap, so they are grouped (household / lifestyle high, gadgets / durables low) rather than ranked.

### Q4: A minority of customers produce most of the revenue <!-- VERIFY: all numbers in this section depend on the final date window -->

| Segment | % customers | % revenue | Avg monetary |
|---|---|---|---|
| Repeat buyer | 2.2% | 4.2% | 321 |
| Relatively recent & high value | 24.3% | 38.6% | 262 |
| Relatively lapsed & high value (win-back) | 23.7% | 38.1% | 265 |
| Relatively recent & low value | 24.3% | 9.3% | 63 |
| Relatively lapsed & low value | 25.4% | 9.8% | 64 |

**Win-back scenario (assumption, not data).** Segment 3 has about 22K customers. If a campaign reactivates 1-3% of them (anchored on the ~2% baseline repeat rate), that is 222 - 665 customers and 59K - 176K BRL, or **0.4% - 1.1% of total revenue**. The success rates are assumptions and should be validated with an A/B pilot.

## Methodology note: an early conclusion was reversed

The first pass used a repeat definition without a fixed time window and found that late delivery lowered repurchase significantly (difference 0.57 pp, z of about 3.3). That comparison was biased: late deliveries cluster in late 2017 and early 2018, so those customers had a shorter observation window. After switching to a uniform 180-day window and restricting the cohort to first orders up to Feb 2018, the difference shrank to 0.31 pp and became non-significant. A second inconsistency (repeat buyers 3.0% vs 2.16%) came from counting orders instead of distinct purchase days. `sql/06_reconciliation.sql` exists to catch this kind of drift between the analysis and the dashboard.

## Limitations

- Observational data: results are associations, not causal effects.
- `customer_unique_id` is not a perfect person identifier (one person may appear as several).
- Category is taken from the first item of the first order; multi-category orders are simplified.
- "Not significant" is not "no effect": the late-delivery CI is wide because only ~4.3K customers were late.
- RFM "recent / lapsed" labels are relative quartiles, not absolute business thresholds.
- Only categories with at least 300 customers are shown; the win-back scenario uses assumed success rates.

## Repository structure

```
.
├── README.md
├── sql/
│   ├── 01_data_checks.sql               import verification and scope decisions
│   ├── 02_cohort_retention.sql          Q1
│   ├── 03_repeat_by_delivery_review.sql Q2
│   ├── 04_repeat_by_category.sql        Q3
│   ├── 05_rfm_segments.sql              Q4
│   ├── 06_reconciliation.sql            analysis numbers = dashboard numbers
│   └── dashboard/                       views feeding Power BI (01-05)
├── data/                                small summary outputs only (no raw data)
└── dashboard/
    └── screenshots/
```

## How to reproduce

1. Download the Olist CSV files from Kaggle and load them into PostgreSQL (tables: `customers`, `orders`, `order_items`, `order_payments`, `order_reviews`, `products`, `product_category_name_translation`).
2. Run `sql/01_data_checks.sql` and compare row counts with the CSV files.
3. In **one database session**, run `sql/02` to `sql/05` (they create temporary tables and answer Q1-Q4).
4. Create the dashboard views with `sql/dashboard/01` to `05`.
5. Run `sql/06_reconciliation.sql` in the same session; every row should say `OK`.
6. In Power BI Desktop, connect to PostgreSQL and import the `vw_*` views.

## Dashboard

<!-- TODO: add screenshots of the three Power BI pages (Overview, Retention, Segmentation) and delete this comment; remove the whole section if the dashboard is not finished -->

## Tools

PostgreSQL (CTEs, window functions, `generate_series`), Power BI Desktop (DAX).

## Author

Muhammad Bilal Akmal